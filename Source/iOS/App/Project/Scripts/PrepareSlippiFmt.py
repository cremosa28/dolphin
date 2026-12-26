#!/usr/bin/env python3
"""Work around the pinned fmt chrono consteval failure with recent iOS Clang."""
from pathlib import Path
import sys


def main():
    if len(sys.argv) != 2:
        raise SystemExit("usage: PrepareSlippiFmt.py <repository-root>")
    header = Path(sys.argv[1]) / "Externals/fmt/fmt/include/fmt/chrono.h"
    source = header.read_text(encoding="utf-8")
    old = 'fmt::format_to(std::back_inserter(buf), FMT_STRING("{:.{}f}"),'
    new = 'fmt::format_to(std::back_inserter(buf), fmt::runtime("{:.{}f}"),'
    if source.count(new) == 1 and old not in source:
        print("fmt chrono compatibility patch already applied")
        return
    if source.count(old) != 1 or new in source:
        raise SystemExit("Unexpected pinned fmt chrono implementation; review the patch")
    header.write_text(source.replace(old, new, 1), encoding="utf-8")
    print("fmt chrono: targeted runtime format workaround applied")


if __name__ == "__main__":
    main()
