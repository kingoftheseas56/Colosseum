from __future__ import annotations

import hashlib
import os
import re
import shutil
from collections import defaultdict
from dataclasses import dataclass
from functools import cached_property
from pathlib import Path

from .repo import HarnessError


@dataclass(frozen=True)
class CTestEntry:
    name: str
    command: str
    directory: Path


_CMAKE_ARGUMENT = r'(?:"((?:\\.|[^"\\])*)"|\[=*\[(.*?)\]=*\]|([^\s)]+))'
_ADD_TEST = re.compile(r'^\s*add_test\(\s*(?:NAME\s+)?' + _CMAKE_ARGUMENT
                       + r'(?:\s+' + _CMAKE_ARGUMENT + r')?', re.I)
_SUBDIR = re.compile(r'^\s*subdirs\(\s*' + _CMAKE_ARGUMENT + r'\s*\)', re.I)
_CONFIG_MATCH = re.compile(r'^(?:if|elseif)\(CTEST_CONFIGURATION_TYPE MATCHES "([^"]+)"\)$', re.I)
_TARGET = re.compile(r"^[A-Za-z0-9_][A-Za-z0-9_.+-]*$")
APP_EXECUTABLE_NAMES = ("colosseum.exe", "colosseum-developer.exe")
_DEFAULT_DIRS = ("native/build-msvc", "native/build", "build")
_UNSCOPED_TARGETS = {"all", "all_build", "clean", "edit_cache", "install", "package",
                     "package_source", "rebuild_cache", "run_tests", "test", "zero_check"}


def _argument(parts: tuple[str | None, ...]) -> str:
    value = next((value for value in parts if value is not None), "")
    return value.replace(r'\"', '"').replace(r"\\", "\\")


def _cache_location(value: str) -> Path | None:
    candidate = Path(value)
    return candidate.resolve() if candidate.is_absolute() else None


def file_hash(path: Path) -> str:
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


@dataclass(frozen=True)
class BuildTree:
    root: Path
    directory: Path
    source: Path
    cache: Path
    cache_sha256: str
    settings: dict[str, str]
    configuration: str | None
    multi_config: bool

    def executable(self, name: str) -> Path:
        directory = self.directory / self.configuration if self.multi_config else self.directory
        path = (directory / name).resolve()
        if not path.is_relative_to(self.directory):
            raise HarnessError("BUILD_OUTPUT_OUTSIDE_TREE", f"Build output resolves outside {self.directory}: {path}")
        return path

    def app_executable(self) -> Path:
        edition = self.settings.get("COLOSSEUM_DEVELOPER_EDITION", "").upper()
        consumer = edition in {"", "0", "OFF", "NO", "FALSE", "N", "IGNORE", "NOTFOUND"} or edition.endswith("-NOTFOUND")
        return self.executable(APP_EXECUTABLE_NAMES[0] if consumer else APP_EXECUTABLE_NAMES[1])

    def command(self, key: str, default: str) -> str | None:
        cached = _cache_location(self.settings.get(key, ""))
        return str(cached) if cached is not None and cached.is_file() else shutil.which(default)

    @cached_property
    def targets(self) -> set[str]:
        try:
            rows = (self.directory / "CMakeFiles" / "TargetDirectories.txt").read_text(encoding="utf-8").splitlines()
        except (OSError, UnicodeError):
            return set()
        return {
            path.name.removesuffix(".dir") for row in rows
            if (path := Path(row)).is_absolute() and path.is_relative_to(self.directory)
            and path.parent.name == "CMakeFiles" and path.name.endswith(".dir")
            and _TARGET.fullmatch(path.name.removesuffix(".dir"))
            and path.stem.casefold() not in _UNSCOPED_TARGETS
            and not path.stem.startswith(("Continuous", "Experimental", "Nightly"))
        }

    @cached_property
    def registry(self) -> tuple[dict[str, list[CTestEntry]], dict[Path, str]]:
        """Read CMake's generated registration, following only reachable test files."""
        entries: dict[str, list[CTestEntry]] = defaultdict(list)
        files: dict[Path, str] = {}
        pending = [self.directory / "CTestTestfile.cmake"]
        while pending:
            path = pending.pop().resolve()
            if not path.is_relative_to(self.directory):
                raise HarnessError("TEST_REGISTRY_FOREIGN", f"CTest file is outside the configured build: {path}")
            if path in files or not path.is_file():
                continue
            try:
                raw = path.read_bytes()
                lines = raw.decode("utf-8").splitlines()
            except (OSError, UnicodeError) as exc:
                raise HarnessError("TEST_REGISTRY_UNREADABLE", f"Cannot read CTest registration: {path}") from exc
            files[path] = hashlib.sha256(raw).hexdigest()
            # Stock CMake records both locations in each generated file. Detect a
            # copied registry even when the surrounding directory has a local cache.
            for line in lines[:6]:
                if line.startswith("# Build directory: ") and _cache_location(line[19:]) != path.parent:
                    raise HarnessError("TEST_REGISTRY_FOREIGN", f"CTest registration belongs to a different build: {path}")
                if line.startswith("# Source directory: "):
                    source = _cache_location(line[20:])
                    if source is None or not (source.is_relative_to(self.root) or source.is_relative_to(self.directory)):
                        raise HarnessError("TEST_REGISTRY_FOREIGN", f"CTest registration belongs to another source tree: {path}")

            config_matches = False
            active = True
            for line in lines:
                line = line.strip()
                if match := _CONFIG_MATCH.fullmatch(line):
                    if line.lower().startswith("if("):
                        config_matches = False
                    active = not config_matches and bool(re.search(match.group(1), self.configuration or ""))
                    config_matches |= active
                elif line.lower() == "else()":
                    active = not config_matches
                elif line.lower() == "endif()":
                    active = True
                elif active and (match := _SUBDIR.match(line)):
                    pending.append(path.parent / _argument(match.groups()) / path.name)
                elif active and (match := _ADD_TEST.match(line)):
                    name, command = _argument(match.groups()[:3]), _argument(match.groups()[3:])
                    if name and "$" not in name:
                        entries[name.casefold()].append(CTestEntry(name, command, path.parent))
        return dict(entries), dict(sorted(files.items()))

    def test_executable(self, entry: CTestEntry) -> tuple[Path | None, HarnessError | None]:
        command = entry.command
        if not command or command == "NOT_AVAILABLE":
            return None, HarnessError("TEST_CONFIGURATION_UNAVAILABLE",
                                      "CTest has no command for the selected configuration.")
        candidate = Path(command)
        local = entry.directory / candidate
        origin = local
        if not candidate.is_absolute() and len(candidate.parts) == 1 and not local.is_file():
            if runner := shutil.which(command):
                origin = Path(runner)
        path = origin.resolve()
        if not path.is_relative_to(self.directory):
            # Imported SDK tools and interpreters live outside the build.
            # A CMake output from a different build must not be executed.
            if any((parent / "CMakeCache.txt").is_file() or
                   (parent != self.root and (parent / ".git").exists())
                   for parent in path.parents if not self.root.is_relative_to(parent)):
                return path, HarnessError("TEST_EXECUTABLE_FOREIGN", f"CTest command belongs to a different build or checkout: {path}")
            if origin.is_relative_to(self.directory) or (not candidate.is_absolute() and len(candidate.parts) > 1):
                return path, HarnessError("TEST_EXECUTABLE_FOREIGN", f"CTest command escapes the configured build: {path}")
        if not path.is_file():
            return path, HarnessError("TEST_EXECUTABLE_MISSING", f"Registered test executable is missing: {path}")
        return path, None


def validate_build(root: Path, directory: Path, *, configuration: str | None = None) -> BuildTree:
    configuration = configuration or None
    root = root.resolve()
    directory = directory.resolve()
    cache = directory / "CMakeCache.txt"
    details = {"buildDirectory": str(directory), "expectedSource": str(root / "native")}
    if not cache.is_file():
        raise HarnessError("BUILD_DIRECTORY_UNCONFIGURED", f"No CMake cache at {directory}.", details)
    try:
        if cache.resolve().parent != directory:
            raise HarnessError("BUILD_DIRECTORY_UNPROVEN", f"CMake cache is redirected outside {directory}.", details)
        raw = cache.read_bytes()
        settings = dict(re.findall(r"^([A-Za-z0-9_]+):[^=\r\n]+=([^\r\n]*)", raw.decode("utf-8"), re.M))
        source = _cache_location(settings.get("CMAKE_HOME_DIRECTORY", ""))
        cached_dir = _cache_location(settings.get("CMAKE_CACHEFILE_DIR", ""))
    except (OSError, UnicodeError, ValueError) as exc:
        raise HarnessError("BUILD_DIRECTORY_UNPROVEN", f"Cannot read the CMake identity of {directory}.", details) from exc
    if source is None or cached_dir is None:
        raise HarnessError("BUILD_DIRECTORY_UNPROVEN", f"CMake cache has no absolute source or build directory: {cache}", details)
    if source != (root / "native").resolve() or not source.is_relative_to(root):
        raise HarnessError("BUILD_DIRECTORY_FOREIGN", f"CMake cache belongs to another source tree: {source}", details)
    if cached_dir != directory:
        raise HarnessError("BUILD_DIRECTORY_RELOCATED", f"CMake cache was generated in a different directory: {cached_dir}", details)
    configurations = [value for value in settings.get("CMAKE_CONFIGURATION_TYPES", "").split(";") if value]
    single = settings.get("CMAKE_BUILD_TYPE") or None
    if configurations:
        matches = [value for value in configurations if configuration and value.casefold() == configuration.casefold()]
        if len(matches) != 1:
            code = "BUILD_CONFIGURATION_REQUIRED" if configuration is None else "BUILD_CONFIGURATION_INVALID"
            raise HarnessError(code, "Choose a configuration from the CMake cache with COLOSSEUM_BUILD_CONFIG.",
                               {**details, "configurations": configurations, "requested": configuration})
        configuration = matches[0]
    elif configuration and (single is None or configuration.casefold() != single.casefold()):
        raise HarnessError("BUILD_CONFIGURATION_INVALID", "The requested configuration differs from CMAKE_BUILD_TYPE.",
                           {**details, "configurations": [single] if single else [], "requested": configuration})
    return BuildTree(root, directory, source, cache, hashlib.sha256(raw).hexdigest(),
                     settings, configuration if configurations else single, bool(configurations))


def select_build(root: Path, build_dir: str | Path | None = None, *, configuration: str | None = None) -> BuildTree:
    explicit = build_dir or os.environ.get("COLOSSEUM_BUILD_DIR")
    if explicit:
        directory = (root / Path(explicit).expanduser()).resolve()
    else:
        candidates = [root / rel for rel in _DEFAULT_DIRS]
        configured = sorted({p.resolve() for p in candidates
                             if (p / "CMakeCache.txt").is_file() or (p / "CTestTestfile.cmake").is_file()})
        if len(configured) > 1:
            raise HarnessError("BUILD_DIRECTORY_AMBIGUOUS",
                               "Multiple CMake trees found. Select the checkout's build with --build-dir or COLOSSEUM_BUILD_DIR.",
                               {"candidates": [str(p) for p in configured]})
        directory = configured[0] if configured else candidates[0 if os.name == "nt" else 2]
    return validate_build(root, directory, configuration=configuration or os.environ.get("COLOSSEUM_BUILD_CONFIG"))


def validate_app_executable(root: Path, exe: Path) -> BuildTree:
    """Recover the configured tree and configuration from the concrete app path."""
    exe = exe.resolve()
    multi = not (exe.parent / "CMakeCache.txt").is_file() and (exe.parent.parent / "CMakeCache.txt").is_file()
    tree = validate_build(root, exe.parent.parent if multi else exe.parent,
                          configuration=exe.parent.name if multi else None)
    if tree.app_executable() != exe:
        raise HarnessError("BUILD_OUTPUT_OUTSIDE_TREE", f"Application path differs from its configured build output: {exe}")
    return tree
