#!/usr/bin/env python3
"""Enable static linkage in the pinned Slippi FFI manifest, idempotently."""
from pathlib import Path
import re
import sys

def patch_corrosion_sdk(repo):
    """Do not propagate the iOS SDK to Rust's native macOS build scripts."""
    corrosion = repo / "Externals" / "corrosion" / "cmake" / "Corrosion.cmake"
    source = corrosion.read_text(encoding="utf-8")
    old = 'if(CMAKE_HOST_SYSTEM_NAME STREQUAL "Darwin" AND CMAKE_OSX_SYSROOT)\n        list(APPEND corrosion_cc_rs_flags "SDKROOT=' + '$' + '{CMAKE_OSX_SYSROOT}")'
    new = 'if(CMAKE_HOST_SYSTEM_NAME STREQUAL "Darwin" AND CMAKE_OSX_SYSROOT AND NOT IOS)\n        list(APPEND corrosion_cc_rs_flags "SDKROOT=' + '$' + '{CMAKE_OSX_SYSROOT}")'
    if new in source:
        return
    if source.count(old) != 1:
        raise SystemExit("Unexpected pinned Corrosion SDK setup; review source")
    corrosion.write_text(source.replace(old, new, 1), encoding="utf-8")
    print("Corrosion: iOS SDK no longer exported globally to Cargo")

def main():
    if len(sys.argv) != 2:
        raise SystemExit("usage: PrepareSlippiRust.py <repository-root>")
    repo = Path(sys.argv[1])
    patch_corrosion_sdk(repo)
    manifest = repo / "Externals" / "SlippiRustExtensions" / "ffi" / "Cargo.toml"
    if not manifest.is_file():
        raise SystemExit("Slippi FFI submodule missing; initialize the required git submodules")
    source = manifest.read_text(encoding="utf-8")
    old = 'crate-type = ["cdylib"]'
    new = 'crate-type = ["cdylib", "staticlib"]'
    lib = re.search(r"(?m)^\[lib\]\n(.*?)(?=^\[|\Z)", source, re.S)
    if not lib:
        raise SystemExit("Missing upstream [lib] section")
    if new in lib.group(1):
        return
    if old not in lib.group(1) or source.count(old) != 1:
        raise SystemExit("Unexpected upstream FFI manifest; review pinned source")
    manifest.write_text(source.replace(old, new, 1), encoding="utf-8")
    print("Slippi Rust FFI: staticlib enabled for iOS")

if __name__ == "__main__":
    main()
