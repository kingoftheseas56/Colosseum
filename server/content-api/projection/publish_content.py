"""Build immutable artwork URLs and versioned metadata, without uploading anything.

Publish universe artwork, declared references, and application wallpapers.
Inputs remain untouched.
The metadata-only starter has the identical checksums as the served generation.
"""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess
import shutil
import re
from io import BytesIO
from urllib.parse import urlsplit


def delivery_copy(path, max_size=1920):
    """Encode authorized delivery copies; originals and atlas pixels stay untouched."""
    if path.suffix.lower() not in (".png", ".jpg", ".jpeg"):
        return path.read_bytes(), path.suffix.lower().removeprefix("."), None
    from PIL import Image, features
    if not features.check("webp"):
        raise ValueError("WebP encoder is required for artwork publication")
    with Image.open(path) as original:
        if getattr(original, "is_animated", False):
            raise ValueError("Animated artwork needs an explicit delivery policy")
        image = original.convert("RGBA")
        atlas = any(word in path.stem.lower() for word in ("atlas", "map"))
        transparent = image.getchannel("A").getextrema()[0] < 255
        badge = "badge" in path.stem.lower() or any(part in ("badges", "marks") or part.endswith("markers") for part in path.parts)
        # Material channels are data as well as color. A lossy encoding changes surface
        # normals and roughness even when the result looks similar as a 2D image.
        material = path.parent.name == "library" and path.stem.startswith("walnut_")
        lossless = atlas or material or (transparent and (badge or max(image.size) <= 512))
        if not lossless:
            image.thumbnail((max_size, max_size), Image.Resampling.LANCZOS)
            if not transparent:
                image = image.convert("RGB")
        output = BytesIO()
        image.save(output, "WEBP", lossless=lossless, quality=85, method=4, exact=True)
        return output.getvalue(), "webp", {"width": image.width, "height": image.height, "lossless": lossless}


def encode(value):
    return json.dumps(value, ensure_ascii=False, separators=(",", ":"), allow_nan=False)


def retain_immutable_artwork(previous, output, verify_only=False):
    """The existing cumulative retention policy, shared with static publication."""
    previous_art = (Path(previous).resolve() / "assets/content").resolve(strict=True)
    output = Path(output).resolve()
    retained, entries = 0, []
    for path in sorted(previous_art.iterdir()):
        if not path.is_file():
            continue
        if path.is_symlink() or not path.resolve().is_relative_to(previous_art) or not re.fullmatch(r"[a-f0-9]{64}\.[a-z0-9]+", path.name):
            raise ValueError("Unsafe previous immutable asset")
        with path.open("rb") as stream:
            actual = hashlib.file_digest(stream, "sha256").hexdigest()
        size = path.stat().st_size
        if actual != path.stem or size > 25 * 1024 * 1024:
            raise ValueError("Previous immutable asset checksum or size mismatch")
        relative = "/assets/content/" + path.name
        target = output / relative.lstrip("/")
        if not target.exists():
            if verify_only:
                raise ValueError("IMMUTABLE_ARTWORK_DROPPED: " + relative)
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(path, target)
            retained += 1
        if target.is_symlink() or not target.resolve().is_relative_to(output):
            raise ValueError("Unsafe retained immutable asset")
        with target.open("rb") as stream:
            if target.stat().st_size != size or hashlib.file_digest(stream, "sha256").hexdigest() != actual:
                raise ValueError("Retained immutable asset checksum mismatch")
        entries.append({"path": relative, "sha256": actual, "bytes": size})
    return {"requiredFiles": len(entries), "copiedFiles": retained, "entries": entries}


def build(native_source, output, starter=None, previous=None):
    native_source, output = Path(native_source).resolve(), Path(output).resolve()
    if output.exists():
        raise ValueError("Use a fresh output directory")
    documents_dir = output / "internal/content/documents"
    documents_dir.mkdir(parents=True)
    subprocess.run(["node", str(native_source / "scripts/export_universe_content.cjs"), str(documents_dir)],
                   check=True, capture_output=True, text=True, encoding="utf-8")
    descriptions, texts = {}, {}
    for path in sorted(documents_dir.glob("*.json")):
        raw = path.read_bytes()
        value = json.loads(raw)
        if len(raw) > 512 * 1024 or value["schemaVersion"] != 1:
            raise ValueError("Content envelope exceeds contract")
        descriptions[path.stem] = {"revision": value["revision"], "sha256": hashlib.sha256(raw).hexdigest()}
        texts[path.stem] = raw.decode("utf-8")
    if not descriptions:
        raise ValueError("No content documents")
    assets = {}
    asset_root = native_source / "assets/universes"
    artwork = set(path for path in asset_root.rglob("*") if path.is_file() and path.suffix.lower() != ".json")
    # Keep add-on artwork, UI glyphs and unrelated local files out.
    wallpaper_root = native_source / "assets/wallpaper"
    originals = {wallpaper_root / f"colosseum-{name}.jpg" for name in ("silk", "folds", "tide")}
    thumbnails = {path.with_name(path.stem + "-thumb.jpg") for path in originals}
    for background in originals | thumbnails | {wallpaper_root / "cold-ripple.jpg"}:
        if background.is_file():
            if background.is_symlink() or not background.resolve().is_relative_to(native_source / "assets"):
                raise ValueError("Native background is outside assets: " + str(background.relative_to(native_source)))
            artwork.add(background)
    # Saga wallpapers are outside the tribute folder. Collect declared file
    # references too; directory prefixes are resolved by exported artByArc data.
    def references(value):
        if isinstance(value, dict):
            for item in value.values(): references(item)
        elif isinstance(value, list):
            for item in value: references(item)
        elif isinstance(value, str) and value.startswith("../assets/") and not value.endswith("/"):
            path = (native_source / "qml" / value).resolve()
            if not path.is_relative_to(native_source / "assets") or not path.is_file():
                raise ValueError("Declared artwork is missing or outside assets: " + value)
            artwork.add(path)
    for raw in texts.values(): references(json.loads(raw)["data"])
    for path in sorted(artwork):
        if not path.is_file() or path.suffix.lower() == ".json":
            continue
        size = path.stat().st_size
        if size > 25 * 1024 * 1024:
            raise ValueError("Artwork exceeds free static asset limit")
        with path.open("rb") as stream:
            source_hash = hashlib.file_digest(stream, "sha256").hexdigest()
        delivered, suffix, dimensions = delivery_copy(path, max_size=3840 if path in originals else 1920)
        raw_hash = hashlib.sha256(delivered).hexdigest()
        if len(delivered) > 25 * 1024 * 1024:
            raise ValueError("Artwork exceeds free static asset limit")
        if not suffix.isalnum():
            raise ValueError("Unsupported artwork extension")
        remote = "/assets/content/" + raw_hash + "." + suffix
        target = output / remote.lstrip("/")
        target.parent.mkdir(parents=True, exist_ok=True)
        if not target.exists():
            target.write_bytes(delivered)
        asset = {"path": remote, "sha256": raw_hash, "bytes": len(delivered), "sourceSha256": source_hash, "sourceBytes": size}
        if dimensions:
            asset.update(dimensions)
        assets[path.relative_to(native_source).as_posix()] = asset
    retained = 0
    if previous:
        retained = retain_immutable_artwork(previous, output)["copiedFiles"]
    manifest = {"schemaVersion": 1, "documents": descriptions, "assets": assets}
    manifest["revision"] = hashlib.sha256(encode(manifest).encode()).hexdigest()
    bundle = {"manifest": manifest, "documents": texts}
    content = output / "internal/content"
    (content / "manifest.json").write_text(encode(manifest), encoding="utf-8")
    (content / "rpc-bundle.json").write_text(encode({"apiVersion": 1, "revision": manifest["revision"],
                                                  "method": "bundle", "result": bundle}), encoding="utf-8")
    if starter:
        starter = Path(starter)
        starter.parent.mkdir(parents=True, exist_ok=True)
        starter.write_text(encode(bundle), encoding="utf-8")
    (output / "_headers").write_text("/assets/content/*\n  Cache-Control: public, max-age=31536000, immutable\n"
                                       "  X-Content-Type-Options: nosniff\n", encoding="utf-8")
    files = list(output.rglob("*"))
    count = sum(path.is_file() for path in files)
    if count > 20000:
        raise ValueError("Too many free static asset files")
    return {"revision": manifest["revision"], "documents": len(texts), "artworkMappings": len(assets),
            "files": count, "bytes": sum(path.stat().st_size for path in files if path.is_file()),
            "sourceArtworkBytes": sum(asset["sourceBytes"] for asset in assets.values()),
            "deliveredArtworkBytes": sum(asset["bytes"] for asset in assets.values()), "retainedArtworkFiles": retained}


def exact_provider_url(entry, mapping):
    provenance = entry.get("provenance") or {}
    # Only promote an original's recorded source when the reviewed artwork still
    # matches its digest. The identity and visual role must also match.
    if not provenance.get("recordedSha256") or provenance["recordedSha256"] != mapping["sourceSha256"]:
        return ""
    for candidate in provenance["urls"]:
        url = urlsplit(candidate)
        if url.scheme != "https" or not url.hostname or url.username or url.password or url.fragment:
            continue
        host = url.hostname
        for reference in entry["referencedBy"]:
            identity = reference["identity"]
            role = reference["role"]
            if host == "c.bookwalker.jp" and role == "cover" and ".volumes." in reference.get("fieldPath", ""):
                if identity.get("malId") and identity.get("requestedVolumeNumber") and url.path.endswith(".jpg"):
                    return candidate
            if host.endswith(".mzstatic.com") and role in ("cover", "shelfCover"):
                if identity.get("appleId") or (identity.get("ratingSource") == "Apple Books"
                                              and str(identity.get("id", "")).isdigit()):
                    return candidate
            if host in ("images.metahub.space", "live.metahub.space") and not identity.get("requestedSeason"):
                visual_kind = "poster" if role == "cover" else "background" if role in ("art", "backdrop") else ""
                title = identity.get("seriesId") or identity.get("id") or ""
                if visual_kind and re.fullmatch(r"tt[0-9]{7,}", str(title)) and re.fullmatch(
                        "/" + visual_kind + r"/(?:small|medium|large)/" + str(title) + r"/img", url.path):
                    return candidate
    return ""


def intrinsic_artwork_groups(key):
    """Account for artwork referenced by scene bindings and path prefixes."""
    folders = {
        "dcau/": "DC Animated Universe",
        "information/": "@universes",
        "library/": "@library",
        "marks/": "@universes",
        "one-piece/": "One Piece",
        "wizarding-world/": "Harry Potter",
    }
    for folder, group in folders.items():
        if key.startswith("assets/universes/" + folder):
            yield group
    if key in ("assets/universes/wizarding-world/cinema-wall.png",
               "assets/universes/wizarding-world/cinema-wall-compact.png"):
        yield from ("Attack on Titan", "Avatar: The Last Airbender", "DC Animated Universe", "Dexter")


def merge_artwork_baseline(baseline, output, assets, external, groups):
    """Preserve the visible mappings and immutable bytes of an asset-only publication."""
    baseline = Path(baseline).resolve(strict=True)
    manifest = json.loads((baseline / "manifest.json").read_bytes())
    if manifest.get("schemaVersion") != 1 or any(
            not isinstance(manifest.get(field), dict) for field in ("assets", "external", "groups")):
        raise ValueError("Unsupported existing artwork manifest")

    for name, staged in (("assets", assets), ("external", external)):
        for key, published in manifest[name].items():
            if key in staged and staged[key] != published:
                raise ValueError("Existing artwork mapping changed: " + key)
    retained = retain_immutable_artwork(baseline, output)
    files = {entry["path"]: entry for entry in retained["entries"]}
    for name, staged in (("assets", assets), ("external", external)):
        for key, published in manifest[name].items():
            delivery = files.get(published["path"])
            if not delivery or delivery["sha256"] != published["sha256"] or delivery["bytes"] != published["bytes"]:
                raise ValueError("Existing artwork manifest is missing verified bytes: " + key)
            staged[key] = published
    for world, keys in manifest["groups"].items():
        if not isinstance(keys, list) or any(key not in assets and key not in external for key in keys):
            raise ValueError("Existing artwork group contains an unknown key: " + world)
        groups.setdefault(world, set()).update(keys)
    return retained["copiedFiles"]


def stage_universe_artwork(content_stage, inventory_path, output, previous=None, external_evidence=None,
                           supplemental_evidence=None, add_to=None):
    """Stage an asset-only graph from already encoded and inventoried artwork."""
    content_stage = Path(content_stage).resolve(strict=True)
    output = Path(output).resolve()
    if output.exists():
        raise ValueError("Use a fresh output directory")
    content_manifest = json.loads((content_stage / "internal/content/manifest.json").read_bytes())
    inventory = json.loads(Path(inventory_path).read_bytes())
    if inventory.get("schemaVersion") != 1:
        raise ValueError("Unsupported artwork inventory")

    assets, groups = {}, {}
    for key, entry in sorted(inventory["assets"].items()):
        if not key.startswith("assets/universes/") or ".." in key.split("/") or "\\" in key:
            raise ValueError("Invalid universe artwork key")
        if entry["hosted"]["status"] != "verified":
            raise ValueError("Artwork inventory lacks verified delivery: " + key)
        mapping = content_manifest["assets"][key]
        if entry["hosted"]["path"] != mapping["path"] or entry["hosted"]["bytes"] != mapping["bytes"]:
            raise ValueError("Artwork inventory differs from delivery manifest: " + key)
        remote = mapping["path"]
        if not re.fullmatch(r"/assets/content/[a-f0-9]{64}\.[a-z0-9]+", remote):
            raise ValueError("Invalid immutable asset path")
        source = (content_stage / remote.lstrip("/")).resolve(strict=True)
        if not source.is_relative_to(content_stage / "assets/content"):
            raise ValueError("Artwork source outside content stage")
        data = source.read_bytes()
        if len(data) != mapping["bytes"] or len(data) > 25 * 1024 * 1024 or (
                hashlib.sha256(data).hexdigest() != source.stem or source.stem != mapping["sha256"]):
            raise ValueError("Artwork delivery changed: " + key)
        target = output / remote.lstrip("/")
        target.parent.mkdir(parents=True, exist_ok=True)
        if not target.exists():
            target.write_bytes(data)
        primary = exact_provider_url(entry, mapping)
        assets[key] = {**mapping, "primaryUrl": primary} if primary else mapping
        for reference in entry["referencedBy"]:
            world = reference.get("world")
            if world:
                groups.setdefault(world, set()).add(key)
            if reference.get("source") == "universes-roster" and reference.get("role") in ("banner", "logo"):
                groups.setdefault("@universes", set()).add(key)
        for world in intrinsic_artwork_groups(key):
            groups.setdefault(world, set()).add(key)
    if not assets:
        raise ValueError("No universe artwork")

    external = {}
    references = inventory.get("externalReferences", [])
    if external_evidence:
        evidence_file = Path(external_evidence).resolve(strict=True)
        evidence = json.loads(evidence_file.read_bytes())
        sources = {row["url"]: row for row in evidence["external"] if row.get("status") == "decoded"}
        for reference in references:
            url = reference["url"]
            if url not in sources:
                continue
            if url not in external:
                external[url] = stage_external_artwork(evidence_file.parent, output, sources[url])
            world = reference.get("world")
            if world:
                groups.setdefault(world, set()).add(url)
            if reference.get("source") == "universes-roster" and reference.get("role") in ("banner", "logo"):
                groups.setdefault("@universes", set()).add(url)

    supplements = 0
    if supplemental_evidence:
        evidence_file = Path(supplemental_evidence).resolve(strict=True)
        for row in json.loads(evidence_file.read_bytes()):
            key = row["key"]
            identity = row["catalogueIdentity"]
            apple = str(identity.get("appleId", ""))
            mal = str(identity.get("malId", ""))
            volume = str(identity.get("volumeNumber", ""))
            imdb = str(identity.get("imdbId", ""))
            post = str(identity.get("getComicsPostId", ""))
            series = str(identity.get("gcdSeriesId", ""))
            valid_key = (apple.isdigit() and key == f"assets/universes/catalogue/apple-books/{apple}.jpg"
                         or mal.isdigit() and volume.isdigit()
                         and key == f"assets/universes/catalogue/mal/{mal}/volume-{volume}.jpg"
                         or re.fullmatch(r"tt[0-9]{7,}", imdb)
                         and key == f"assets/universes/catalogue/cinemeta/{imdb}.jpg"
                         or post.isdigit() and key == f"assets/universes/catalogue/getcomics/posts-{post}.jpg"
                         or series.isdigit() and key == f"assets/universes/catalogue/gcd/series-{series}.jpg")
            primary = urlsplit(row["primaryUrl"])
            source = urlsplit(row["source"])
            if not valid_key or key in assets or not row["world"] or any(
                    url.scheme != "https" or not url.hostname or url.username or url.password or url.fragment
                    for url in (primary, source)):
                raise ValueError("Invalid supplemental artwork identity")
            assets[key] = {**stage_external_artwork(evidence_file.parent, output, row),
                           "primaryUrl": row["primaryUrl"], "catalogueIdentity": identity}
            groups.setdefault(row["world"], set()).add(key)
            supplements += 1

    retained = retain_immutable_artwork(previous, output)["copiedFiles"] if previous else 0
    if add_to:
        retained += merge_artwork_baseline(add_to, output, assets, external, groups)
    # The order from the live manifest and the order from the inventory must not change the revision.
    assets = dict(sorted(assets.items()))
    external = dict(sorted(external.items()))
    manifest = {"schemaVersion": 1, "assets": assets, "external": external,
                "groups": {world: sorted(keys) for world, keys in sorted(groups.items())}}
    manifest["revision"] = hashlib.sha256(encode(manifest).encode()).hexdigest()
    headers = ("/manifest.json\n  Cache-Control: no-cache\n"
               "/assets/content/*\n  Cache-Control: public, max-age=31536000, immutable\n"
               "  X-Content-Type-Options: nosniff\n")
    (output / "_headers").write_text(headers, encoding="utf8")
    files = [file for file in output.rglob("*") if file.is_file()]
    if len(files) + 1 > 20000:
        raise ValueError("Too many free static asset files")
    payload = encode(manifest).encode("utf8")
    if len(payload) > 4 * 1024 * 1024:
        raise ValueError("Artwork manifest exceeds the client size limit")
    # Write the current pointer after all referenced bytes have passed validation.
    (output / "manifest.json").write_bytes(payload)
    return {"revision": manifest["revision"], "files": len(files) + 1,
            "bytes": sum(file.stat().st_size for file in files) + len(payload),
            "assetMappings": len(assets), "groups": len(groups), "manifestBytes": len(payload),
            "exactProviderArtwork": sum("primaryUrl" in value for value in assets.values()),
            "retainedArtworkFiles": retained,
            "qualifiedExternalObjects": len(external), "supplementalArtworkObjects": supplements,
            "unqualifiedExternalReferences": inventory["summary"]["externalReferences"] -
            sum(reference["url"] in external for reference in references),
            "blankCoverFields": inventory["summary"]["blankCoverFields"]}


def stage_external_artwork(evidence_root, output, row):
    sha256 = row["sha256"]
    if not re.fullmatch(r"[a-f0-9]{64}", sha256) or not re.fullmatch(
            sha256 + r"\.(?:avif|bmp|gif|ico|jpg|png|svg|webp)", row["path"]):
        raise ValueError("Invalid verified provider artwork pathname")
    source = (evidence_root / row["path"]).resolve(strict=True)
    if source.parent != evidence_root:
        raise ValueError("Provider artwork outside evidence root")
    data = source.read_bytes()
    if len(data) != row["bytes"] or len(data) > 25 * 1024 * 1024 or hashlib.sha256(data).hexdigest() != sha256:
        raise ValueError("Provider artwork bytes do not match evidence")
    remote = "/assets/content/" + source.name
    target = output / remote.lstrip("/")
    target.parent.mkdir(parents=True, exist_ok=True)
    if not target.exists():
        target.write_bytes(data)
    return {"path": remote, "sha256": sha256, "bytes": len(data)}


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--native-source")
    parser.add_argument("--output", required=True)
    parser.add_argument("--starter")
    parser.add_argument("--verified-content-stage")
    parser.add_argument("--artwork-inventory")
    parser.add_argument("--external-artwork-evidence")
    parser.add_argument("--supplemental-artwork-evidence")
    parser.add_argument("--add-artwork-to", help="Preserve every mapping, group, and immutable object from this artwork root")
    parser.add_argument("--retain-assets-from", help="Previous publication root whose immutable artwork URLs remain valid")
    action = parser.add_mutually_exclusive_group()
    action.add_argument("--retain-only", action="store_true")
    action.add_argument("--verify-retained", action="store_true")
    args = parser.parse_args()
    if args.retain_only or args.verify_retained:
        if not args.retain_assets_from:
            parser.error("--retain-assets-from is required for retention")
        print(encode(retain_immutable_artwork(args.retain_assets_from, args.output, args.verify_retained)))
    elif args.verified_content_stage or args.artwork_inventory or args.add_artwork_to:
        if not args.verified_content_stage or not args.artwork_inventory:
            parser.error("--verified-content-stage and --artwork-inventory are both required")
        print(encode(stage_universe_artwork(args.verified_content_stage, args.artwork_inventory,
                                           args.output, args.retain_assets_from, args.external_artwork_evidence,
                                           args.supplemental_artwork_evidence, args.add_artwork_to)))
    else:
        if not args.native_source:
            parser.error("--native-source is required to build content")
        print(encode(build(args.native_source, args.output, args.starter, args.retain_assets_from)))
