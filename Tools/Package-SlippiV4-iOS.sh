#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-or-later
set -euo pipefail
trap 'rc=$?; echo "Packaging failed at line $LINENO (status $rc): $BASH_COMMAND" >&2; exit "$rc"' ERR
shopt -s nullglob
die() { echo "Packaging error: $*" >&2; exit 1; }
apps=(SlippiIOS.xcarchive/Products/Applications/*.app)
if [ "${#apps[@]}" -ne 1 ]; then
  find SlippiIOS.xcarchive/Products -maxdepth 4 -type d -name '*.app' -print || true
  die "Expected exactly one iOS application, found ${#apps[@]}."
fi
app="${apps[0]}"
echo "Archived app: $app"
exe=$(/usr/libexec/PlistBuddy -c 'Print CFBundleExecutable' "$app/Info.plist")
archs=$(lipo -archs "$app/$exe")
echo "App architectures: $archs"
grep -qw arm64 <<< "$archs" || die "App has no arm64 slice."
# Keep the ExtensionKit layout; do not move a misembedded .appex after the fact.
echo "Archive extension and framework inventory:"
find SlippiIOS.xcarchive/Products -maxdepth 8 -type d \( -name '*.appex' -o -name 'StikJIT.framework' \) -print
helper="$app/Extensions/JITEnabler.appex"
[ -d "$helper" ] || die "Missing embedded ExtensionKit helper at $helper. Verify Xcode EXTENSIONS_FOLDER_PATH and the Embed ExtensionKit Extensions phase."
plutil -lint "$helper/Info.plist"
# Xcode may emit different extension-point filenames; inventory the actual archive.
# This is a study IPA: missing registration metadata is reported, not concealed.
definition_paths=$(find "$app" -maxdepth 3 \( -iname "*.appext" -o -iname "*.appexpt" \) -print)
if [ -z "$definition_paths" ]; then
  echo "WARNING: No extension point definition found; helper registration is not validated." >&2
  definition_paths="NOT FOUND (.appext or .appexpt)"
fi
appid=$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$app/Info.plist")
helperid=$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$helper/Info.plist")
[ "$appid" = "${SLIPPI_EXPECTED_HOST_ID:?Missing expected signed host}" ] || die "Archive host identifier does not match expected signing identity: $appid."
[ "$helperid" = "$appid.JITEnabler" ] || die "Unexpected helper bundle identifier: $helperid (host: $appid)."
{
  printf "V4.4 neutral unsigned archive\nUnsigned host: %s\nUnsigned helper: %s\nExpected signed host: %s\nExtension point inventory:\n%s\n" "$appid" "$helperid" "${SLIPPI_EXPECTED_HOST_ID:?Missing expected signed host}" "$definition_paths"
  echo "Generated extension attributes (if available):"
  plutil -extract EXAppExtensionAttributes xml1 -o - "$helper/Info.plist" || echo "Not available under EXAppExtensionAttributes"
  echo "Generated definition metadata (when readable as a plist):"
  while IFS= read -r definition; do
    if [ -f "$definition" ]; then
      plutil -p "$definition" || echo "Definition is not a readable plist."
    fi
  done <<< "$definition_paths"
  echo "Unsigned metadata only; the OS must confirm registration after signing."
} | tee extension-installation-report.txt
# Verify Xcode-generated definitions and bindings exactly, without changing either plist.
python3 - "$app" "$helper" "$appid" <<'PY' | tee -a extension-installation-report.txt
import pathlib, plistlib, sys
app, helper = map(pathlib.Path, sys.argv[1:3])
host = sys.argv[3]
point = host + ".SlippiJITHelper"
with (helper / "Info.plist").open("rb") as file:
    attributes = plistlib.load(file).get("EXAppExtensionAttributes", {})
binding = attributes.get("EXExtensionPointIdentifier")
definitions = []
for directory in (app, app / "Extensions"):
    for path in directory.iterdir():
        if path.is_file() and path.suffix.lower() in {".appext", ".appexpt"}:
            with path.open("rb") as file:
                data = plistlib.load(file)
            if point in data and data[point].get("EXExtensionPointName") == "SlippiJITHelper":
                definitions.append(path.name)
if binding != point or len(definitions) != 1:
    raise SystemExit("ExtensionKit metadata mismatch: expected exactly one matching host definition and helper binding.")
print("Exact ExtensionKit metadata match: yes (" + point + ")")
print("Registration and JIT are not validated until tested on device.")
PY
helperexe=$(/usr/libexec/PlistBuddy -c 'Print CFBundleExecutable' "$helper/Info.plist")
helperarchs=$(lipo -archs "$helper/$helperexe")
echo "Helper architectures: $helperarchs"
grep -qw arm64 <<< "$helperarchs" || die "Helper has no arm64 slice."
[ ! -e "$helper/Frameworks/StikJIT.framework" ] || die "Neutral helper must not embed StikJIT."
linked_libs=$(otool -L "$helper/$helperexe")
if grep -qi StikJIT <<< "$linked_libs"; then
  die "Neutral helper must not link StikJIT."
fi
echo "Neutral helper has no StikJIT dependency." | tee -a extension-installation-report.txt
[ ! -e Payload ] || die "Payload already exists; refusing to mix stale app files."
mkdir Payload
cp -R "$app" Payload/
ipa=Slippi-iOS-V4.4-neutral-study-unsigned.ipa
ditto -c -k --keepParent Payload "$ipa"
unzip -tq "$ipa"
echo "IPA packaged successfully: $ipa"
