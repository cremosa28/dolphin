#!/usr/bin/env python3
"""Enable static linkage in the pinned Slippi FFI manifest, idempotently."""
from pathlib import Path
import re
import sys

def main():
    if len(sys.argv) != 2:
        raise SystemExit("usage: PrepareSlippiRust.py <repository-root>")
    manifest = Path(sys.argv[1]) / "Externals" / "SlippiRustExtensions" / "ffi" / "Cargo.toml"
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
