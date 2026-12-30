#!/usr/bin/env python3
"""Prepare unsigned input for a signer that appends the Apple team suffix.

Only two CFBundleIdentifier keys in the unsigned archive are changed.
The compiled host definition and extension binding stay at the expected
post-signing identity. No certificates, profiles or entitlements are made.
"""
import argparse
import hashlib
import pathlib
import plistlib
import re
import zipfile


def require(condition, message):
    if not condition:
        raise ValueError(message)


def prepare(src, dst, final):
    base = "org.local.slippiios.DolphiniOS-njb"
    require(re.fullmatch(re.escape(base) + r"\.[A-Z0-9]{10}", final),
            "Expected exactly one team suffix for the iLoader input")
    require(not dst.exists(), "Refusing to overwrite destination")
    tmp = dst.with_suffix(dst.suffix + ".tmp")
    require(not tmp.exists(), "Temporary output already exists")
    point = final + ".SlippiJITHelper"
    try:
        with zipfile.ZipFile(src) as original:
            names = original.namelist()
            require(len(names) == len(set(names)), "Duplicate ZIP entries")
            require(not any(n.endswith("embedded.mobileprovision") or
                            n.endswith("_CodeSignature/CodeResources") for n in names),
                    "Expected an unsigned input archive")
            roots = [n for n in names if re.fullmatch(r"Payload/[^/]+\.app/Info\.plist", n)]
            require(len(roots) == 1, "Expected exactly one application")
            app = roots[0].removesuffix("Info.plist")
            helper = app + "Extensions/JITEnabler.appex/Info.plist"
            targets = {roots[0]: (final, base),
                       helper: (final + ".JITEnabler", base + ".JITEnabler")}
            require(all(n in names for n in targets), "Missing app or helper plist")
            definitions = [n for n in names if n.startswith(app) and
                           n.lower().endswith((".appexpt", ".appext")) and
                           point in plistlib.loads(original.read(n))]
            require(len(definitions) == 1, "Expected one compiled extension definition")
            require(plistlib.loads(original.read(helper)).get("EXAppExtensionAttributes", {})
                    .get("EXExtensionPointIdentifier") == point, "Helper binding mismatch")
            with zipfile.ZipFile(tmp, "x") as output:
                for entry in original.infolist():
                    data = original.read(entry)
                    if entry.filename in targets:
                        expected, replacement = targets[entry.filename]
                        plist = plistlib.loads(data)
                        require(plist.get("CFBundleIdentifier") == expected, "Unexpected input identity")
                        plist["CFBundleIdentifier"] = replacement
                        data = plistlib.dumps(plist, fmt=plistlib.FMT_BINARY
                                              if data.startswith(b"bplist") else plistlib.FMT_XML,
                                              sort_keys=False)
                    output.writestr(entry, data)
        with zipfile.ZipFile(src) as original, zipfile.ZipFile(tmp) as output:
            require(output.testzip() is None, "ZIP verification failed")
            require(original.namelist() == output.namelist(), "ZIP inventory changed")
            changed = {n for n in original.namelist()
                       if hashlib.sha256(original.read(n)).digest() !=
                       hashlib.sha256(output.read(n)).digest()}
            require(changed == set(targets), "Unexpected entries changed")
            for n, (_, value) in targets.items():
                expected = plistlib.loads(original.read(n))
                expected["CFBundleIdentifier"] = value
                require(expected == plistlib.loads(output.read(n)), "Unexpected plist change")
        tmp.rename(dst)
        print("iLoader unsigned input verified: " + str(dst))
        print("Expected installed host: " + final + "; independent extension profile required.")
    finally:
        if tmp.exists():
            tmp.unlink()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=pathlib.Path)
    parser.add_argument("destination", type=pathlib.Path)
    parser.add_argument("expected_host")
    args = parser.parse_args()
    prepare(args.source, args.destination, args.expected_host)
