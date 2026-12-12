"""Disposable CMake metadata for Harness tests. No configure or build is needed."""

import sys


def write_cache(root, build, *, configuration="Release", configurations=None):
    source = root / "native"
    source.mkdir(parents=True, exist_ok=True)
    build.mkdir(parents=True, exist_ok=True)
    cache = build / "CMakeCache.txt"
    cache.write_text(
        f"CMAKE_HOME_DIRECTORY:INTERNAL={source.as_posix()}\n"
        f"CMAKE_CACHEFILE_DIR:INTERNAL={build.as_posix()}\n"
        f"CMAKE_CTEST_COMMAND:INTERNAL={sys.executable}\n"
        f"CMAKE_COMMAND:INTERNAL={sys.executable}\n"
        "BUILD_TESTING:BOOL=ON\n"
        + (f"CMAKE_CONFIGURATION_TYPES:STRING={';'.join(configurations)}\n" if configurations
           else f"CMAKE_BUILD_TYPE:STRING={configuration}\n"),
        encoding="utf-8",
    )
    return cache
