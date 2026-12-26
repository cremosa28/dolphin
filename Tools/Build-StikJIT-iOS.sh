#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-or-later
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
revision=b3e01a30ded4cd0b27cf1b6bd42f123bbdf49c3a
checkout="$root/.codemagic-build/stikjit-source"
output="$root/Externals/StikJIT-iOS/StikJIT.xcframework"
test ! -e "$checkout"
test ! -e "$output"
mkdir -p "$checkout" "$(dirname "$output")"
git -C "$checkout" init
git -C "$checkout" -c fetch.recurseSubmodules=false fetch --depth 1 --no-tags https://github.com/StikDebug/StikJIT.git "$revision"
git -C "$checkout" checkout --detach FETCH_HEAD
test "$(git -C "$checkout" rev-parse HEAD)" = "$revision"
cd "$checkout"
xcodegen generate
xcodebuild archive -project StikJIT.xcodeproj -scheme StikJIT -configuration Release \
  -destination 'generic/platform=iOS' -archivePath "$checkout/build/StikJIT-iOS" \
  SKIP_INSTALL=NO BUILD_LIBRARY_FOR_DISTRIBUTION=YES CODE_SIGNING_ALLOWED=NO
xcodebuild -create-xcframework \
  -framework "$checkout/build/StikJIT-iOS.xcarchive/Products/Library/Frameworks/StikJIT.framework" \
  -output "$output"
framework="$output/ios-arm64/StikJIT.framework"
test -s "$framework/StikJIT"
test -s "$framework/legacy.js"
plutil -lint "$framework/Info.plist"
lipo -archs "$framework/StikJIT" | grep -qw arm64
cp "$checkout/LICENSE" "$root/Externals/StikJIT-iOS/LICENSE"
