#!/usr/bin/env python3
"""Remove compiler and build-system outputs from staged Windows runtime files."""

from __future__ import annotations

import argparse
from collections.abc import Iterator
from pathlib import Path
import shutil
import stat


BUILD_NAMES = {
    ".ninja_deps", ".ninja_log", "build.ninja", "rules.ninja",
    "cmakecache.txt", "cmake_install.cmake", "ctesttestfile.cmake",
    "compile_commands.json",
}
BUILD_SUFFIXES = {".exp", ".ilk", ".lib", ".pdb"}


def build_debris(directory: Path) -> Iterator[Path]:
    # Lexbor is statically linked. Keep the upstream license and attribution in
    # place without shipping its FetchContent archive, source or test fixtures.
    lexbor_source = directory.parts[-2:] == ("_deps", "colosseum_lexbor_src-src")
    for path in sorted(directory.iterdir()):
        info = path.lstat()
        name = path.name.casefold()
        if stat.S_ISLNK(info.st_mode) or getattr(info, "st_file_attributes", 0) & 0x400:
            raise ValueError(f"linked path in staged Windows runtime: {path}")
        if lexbor_source:
            if name not in {"license", "notice"}:
                yield path
        elif directory.name == "_deps" and name in {"colosseum_lexbor_src-build", "colosseum_lexbor_src-subbuild"}:
            yield path
        elif stat.S_ISDIR(info.st_mode):
            if name == "cmakefiles" or name.endswith("_autogen"):
                yield path
            else:
                yield from build_debris(path)
        elif name in BUILD_NAMES or path.suffix.casefold() in BUILD_SUFFIXES:
            yield path


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("runtime", type=Path)
    parser.add_argument("--check", action="store_true", help="fail if build outputs remain")
    args = parser.parse_args()
    runtime = args.runtime.absolute()
    if not runtime.is_dir() or runtime.resolve() != runtime:
        parser.error(f"expected an ordinary staged runtime directory: {runtime}")

    # Objects under CMakeFiles are removed with their target directory. Loose
    # .obj files may be Wavefront geometry, so do not match that suffix here.
    paths = list(build_debris(runtime))
    if args.check:
        if paths:
            remaining = "\n".join(path.relative_to(runtime).as_posix() for path in paths)
            parser.exit(1, f"Windows runtime contains build outputs:\n{remaining}\n")
        return

    for path in paths:
        if path.is_dir():
            if not path.resolve().is_relative_to(runtime):
                raise ValueError(f"build output escapes staged Windows runtime: {path}")
            shutil.rmtree(path)
        else:
            path.unlink()
    print(f"Removed {len(paths)} generated Windows build paths")


if __name__ == "__main__":
    main()
