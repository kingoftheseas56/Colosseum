"""Strip delivered catalogue data and explicitly migrated artwork from package staging.

Never run on a checkout or a user installation. Each artwork removal requires
an exact path and source checksum from the applicable staging inventory.
"""
import argparse
import hashlib
import json
import re
from pathlib import Path


_ARTWORK_EXTENSIONS = {".avif", ".bmp", ".gif", ".ico", ".jpeg", ".jpg", ".png", ".svg", ".webp"}
_HASH = re.compile(r"[0-9a-f]{64}")
_ORIGIN = re.compile(r"https://[A-Za-z0-9.-]+(?::[0-9]+)?")


def _runtime_stage(stage):
    stage = Path(stage).resolve(strict=True)
    if (stage / ".git").exists() or not (stage / "qml/Main.qml").is_file():
        raise ValueError("Expected an assembled package, not a Git checkout")
    return stage


def _sha256(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def stage_api_content(stage, apply=False):
    stage = _runtime_stage(stage)
    if not any((stage / path).is_file() for path in
               ("native/build-msvc/colosseum.exe", "usr/bin/colosseum")):
        raise ValueError("Staged runtime missing")
    starter = stage / "assets/content-starter/bundle.json"
    bundle = json.loads(starter.read_text(encoding="utf-8"))
    if len(bundle["manifest"]["documents"]) < 10:
        raise ValueError("Complete metadata starter missing")
    targets = []
    for relative, asset in bundle["manifest"]["assets"].items():
        path = (stage / relative).resolve()
        if not path.is_relative_to(stage / "assets") or path.suffix.lower() == ".json":
            raise ValueError("Asset manifest target outside artwork")
        if path.is_relative_to(stage / "assets/universes") and path.name.lower() == "sources.txt":
            continue  # Older starters also indexed Universe provenance text.
        if path.is_file():
            if _sha256(path) != asset.get("sourceSha256", asset["sha256"]):
                raise ValueError("Staged artwork differs from served manifest: " + relative)
            targets.append(path)
    for name in ("mal", "imdb", "comics", "tankoban"):
        path = stage / "data" / (name + "_catalog.db")
        if path.is_file():
            targets.append(path)
    result = {"files": len(targets), "bytes": sum(path.stat().st_size for path in targets),
              "applied": apply, "metadataStarter": True}
    if apply:
        for path in targets:
            path.unlink()
    return result


def configured_artwork_origin(build_cache):
    prefix = "COLOSSEUM_UNIVERSE_ART_URL:STRING="
    with Path(build_cache).open(encoding="utf-8") as stream:
        return next((line[len(prefix):].rstrip("\r\n") for line in stream if line.startswith(prefix)), "")


def prune_universe_art(stage, manifest, origin, apply=False, *, retain_variants=False):
    """Prune only audited interior artwork whose staged bytes match the inventory."""
    stage = _runtime_stage(stage)
    if not _ORIGIN.fullmatch(origin):
        raise ValueError("Universe artwork pruning requires a configured HTTPS Worker origin")
    inventory = json.loads(Path(manifest).read_text(encoding="utf-8"))
    if (not isinstance(inventory, dict) or inventory.get("schemaVersion") != 1 or inventory.get("origin") != origin
            or not isinstance(inventory.get("assets"), dict) or not inventory["assets"]):
        raise ValueError("Universe artwork inventory does not match the configured Worker origin")

    root = stage / "assets/universes"
    targets = []
    retained = []
    for relative, mapping in inventory["assets"].items():
        parts = relative.split("/")
        asset = stage / relative
        if (parts[:2] != ["assets", "universes"] or len(parts) < 3 or parts[2].lower() == "hall"
                or any(part in ("", ".", "..") for part in parts) or "\\" in relative or ":" in relative
                or asset.suffix.lower() not in _ARTWORK_EXTENSIONS
                or asset.resolve() != asset or not asset.is_relative_to(root)):
            raise ValueError("Inventory target outside interior Universe artwork: " + relative)
        if not isinstance(mapping, dict):
            raise ValueError("Invalid Universe artwork mapping: " + relative)
        source_sha = mapping.get("sourceSha256", "")
        served_sha = mapping.get("sha256", "")
        served_path = mapping.get("path", "")
        if (not all(isinstance(value, str) for value in (source_sha, served_sha, served_path))
                or not _HASH.fullmatch(source_sha) or not _HASH.fullmatch(served_sha)
                or not re.fullmatch(r"/assets/content/" + served_sha + r"\.[a-z0-9]+", served_path)
                or Path(served_path).suffix not in _ARTWORK_EXTENSIONS):
            raise ValueError("Invalid Universe artwork mapping: " + relative)
        android_sha = mapping.get("androidSourceSha256")
        if "androidSourceSha256" in mapping and (not isinstance(android_sha, str) or not _HASH.fullmatch(android_sha)):
            raise ValueError("Invalid Android artwork source checksum: " + relative)
        archive_sha = mapping.get("archiveSourceSha256")
        if "archiveSourceSha256" in mapping and (not isinstance(archive_sha, str) or not _HASH.fullmatch(archive_sha)):
            raise ValueError("Invalid archive artwork source checksum: " + relative)
        if asset.is_file():
            staged_sha = _sha256(asset)
            if staged_sha in (source_sha, archive_sha) or (retain_variants and staged_sha == android_sha):
                targets.append(asset)
            elif retain_variants:
                retained.append(relative)
            else:
                raise ValueError("Staged artwork differs from Universe artwork inventory: " + relative)

    result = {"files": len(targets), "bytes": sum(path.stat().st_size for path in targets),
              "applied": apply, "retainedVariants": retained}
    if apply:
        for path in targets:
            path.unlink()
    return result


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--stage", required=True)
    parser.add_argument("--apply", action="store_true")
    parser.add_argument("--universe-art-manifest", type=Path)
    origin_args = parser.add_mutually_exclusive_group()
    origin_args.add_argument("--universe-art-origin")
    origin_args.add_argument("--build-cache", type=Path)
    parser.add_argument("--retain-artwork-variants", action="store_true")
    args = parser.parse_args()
    if args.universe_art_manifest is None:
        if args.universe_art_origin or args.build_cache or args.retain_artwork_variants:
            parser.error("Universe artwork options require --universe-art-manifest")
        result = stage_api_content(args.stage, args.apply)
    else:
        origin = configured_artwork_origin(args.build_cache) if args.build_cache else args.universe_art_origin or ""
        result = prune_universe_art(args.stage, args.universe_art_manifest, origin, args.apply,
                                    retain_variants=args.retain_artwork_variants)
    print(json.dumps(result))
