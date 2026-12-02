import hashlib
import importlib.util
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
from PIL import Image

SPEC = importlib.util.spec_from_file_location("content_publisher", Path(__file__).resolve().parents[1] / "projection/publish_content.py")
publisher = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(publisher)


class ContentPublisherTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        self.native = self.root / "native-source"
        (self.native / "qml").mkdir(parents=True)
        (self.native / "assets/universes").mkdir(parents=True)
        self.documents = {"universes-roster": {"wallpaper": "../assets/wallpaper/sagas/story.jpg"}}
        wallpaper = self.native / "assets/wallpaper/sagas/story.jpg"
        wallpaper.parent.mkdir(parents=True)
        Image.new("RGB", (64, 32), "blue").save(wallpaper)
        for name in ["a.png", "b.png"]:
            Image.new("RGB", (32, 24), "red").save(self.native / "assets/universes" / name)
        (self.native / "assets/universes/source.json").write_text("{}")

    def export(self, command, **kwargs):
        destination = Path(command[-1])
        for name, data in self.documents.items():
            revision = hashlib.sha256(json.dumps(data).encode()).hexdigest()
            (destination / (name + ".json")).write_text(json.dumps({"schemaVersion": 1, "revision": revision, "data": data}), encoding="utf-8")

    def build(self, previous=None):
        with patch.object(publisher.subprocess, "run", side_effect=self.export):
            return publisher.build(self.native, self.root / "output", self.root / "starter/bundle.json", previous)

    def test_declared_wallpaper_deduplicated_art_and_metadata_starter_preserve_sources(self):
        before = {p.relative_to(self.native): p.read_bytes() for p in self.native.rglob("*") if p.is_file()}
        result = self.build()
        bundle = json.loads((self.root / "starter/bundle.json").read_text())
        served = json.loads((self.root / "output/internal/content/rpc-bundle.json").read_text())
        self.assertEqual(bundle, served["result"])
        assets = bundle["manifest"]["assets"]
        self.assertEqual(result["artworkMappings"], 3)
        self.assertIn("assets/wallpaper/sagas/story.jpg", assets)
        self.assertEqual(assets["assets/universes/a.png"]["path"], assets["assets/universes/b.png"]["path"])
        self.assertNotIn("assets/universes/source.json", assets)
        self.assertEqual(len(list((self.root / "output/assets/content").iterdir())), 2)
        for relative, description in assets.items():
            raw = (self.root / "output" / description["path"].lstrip("/")).read_bytes()
            self.assertEqual(hashlib.sha256(raw).hexdigest(), description["sha256"])
            self.assertEqual(description["sourceSha256"], hashlib.sha256((self.native / relative).read_bytes()).hexdigest())
        raw = bundle["documents"]["universes-roster"].encode()
        self.assertEqual(hashlib.sha256(raw).hexdigest(), bundle["manifest"]["documents"]["universes-roster"]["sha256"])
        self.assertEqual(before, {p.relative_to(self.native): p.read_bytes() for p in self.native.rglob("*") if p.is_file()})

    def test_provider_candidate_checks_exact_role_and_source_hash(self):
        url = "https://images.metahub.space/poster/small/tt0087544/img"
        entry = {"provenance": {"recordedSha256": "sha", "urls": [url]}, "referencedBy": [
            {"role": "cover", "identity": {"id": "tt0087544"}}
        ]}
        mapping = {"sourceSha256": "sha"}
        self.assertEqual(publisher.exact_provider_url(entry, mapping), url)
        entry["referencedBy"][0]["identity"]["requestedSeason"] = 1
        self.assertEqual(publisher.exact_provider_url(entry, mapping), "")
        entry["referencedBy"][0]["identity"] = {"id": "tt0087545"}
        self.assertEqual(publisher.exact_provider_url(entry, mapping), "")
        entry["referencedBy"][0]["identity"] = {"id": "tt0087544"}
        self.assertEqual(publisher.exact_provider_url(entry, {"sourceSha256": "changed"}), "")

    def test_asset_only_stage_uses_verified_objects_and_excludes_catalogue_payloads(self):
        self.build()
        content_stage = self.root / "output"
        manifest = json.loads((content_stage / "internal/content/manifest.json").read_text(encoding="utf8"))
        assets = {key: {"hosted": {"status": "verified", "path": mapping["path"], "bytes": mapping["bytes"]},
                        "referencedBy": [{"world": "Example"}]}
                  for key, mapping in manifest["assets"].items() if key.startswith("assets/universes/")}
        inventory = self.root / "inventory.json"
        inventory.write_text(json.dumps({"schemaVersion": 1, "assets": assets,
            "summary": {"externalReferences": 1, "blankCoverFields": 2}}), encoding="utf8")
        output = self.root / "artwork-only"
        provider = "https://example.test/exact-cover.png"
        inventory_data = json.loads(inventory.read_text(encoding="utf8"))
        inventory_data["externalReferences"] = [{"url": provider, "world": "Example"}]
        inventory.write_text(json.dumps(inventory_data), encoding="utf8")
        external_file = self.root / "provider.png"
        Image.new("RGB", (16, 16), "orange").save(external_file)
        original = external_file.read_bytes()
        digest = hashlib.sha256(original).hexdigest()
        exact = external_file.with_name(digest + ".png")
        external_file.rename(exact)
        evidence = self.root / "provider-evidence.json"
        evidence.write_text(json.dumps({"external": [{"url": provider, "status": "decoded", "path": exact.name,
            "sha256": digest, "bytes": len(original)}]}), encoding="utf8")
        supplement = self.root / "supplement.json"
        volume_key = "assets/universes/catalogue/mal/651/volume-2.jpg"
        supplement_row = {"key": volume_key, "catalogueIdentity": {"malId": 651, "volumeNumber": 2},
            "world": "Example", "source": "https://example.test/edition-2", "primaryUrl": provider,
            "sha256": digest, "path": exact.name, "bytes": len(original)}
        supplement.write_text(json.dumps([supplement_row]), encoding="utf8")
        result = publisher.stage_universe_artwork(content_stage, inventory, output,
            external_evidence=evidence, supplemental_evidence=supplement)
        published = json.loads((output / "manifest.json").read_text(encoding="utf8"))
        self.assertEqual(set(published["assets"]), {*assets, volume_key})
        self.assertEqual(published["assets"][volume_key]["catalogueIdentity"], {"malId": 651, "volumeNumber": 2})
        self.assertEqual(published["groups"], {"Example": sorted([*assets, provider, volume_key])})
        self.assertEqual(result["supplementalArtworkObjects"], 1)
        self.assertEqual(published["external"][provider]["sha256"], digest)
        self.assertFalse((output / "internal").exists())
        self.assertEqual(len(list((output / "assets/content").iterdir())), 2)
        self.assertEqual(result["qualifiedExternalObjects"], 1)
        self.assertEqual(result["unqualifiedExternalReferences"], 0)
        self.assertEqual(result["blankCoverFields"], 2)

        supplement_row["catalogueIdentity"]["volumeNumber"] = 3
        supplement.write_text(json.dumps([supplement_row]), encoding="utf8")
        mismatched_output = self.root / "wrong-volume"
        with self.assertRaisesRegex(ValueError, "Invalid supplemental artwork identity"):
            publisher.stage_universe_artwork(content_stage, inventory, mismatched_output,
                supplemental_evidence=supplement)
        self.assertFalse((mismatched_output / "manifest.json").exists())

        first_remote = next(iter(published["assets"].values()))["path"]
        (content_stage / first_remote.lstrip("/")).write_bytes(b"corrupt")
        failed_output = self.root / "rejected"
        with self.assertRaisesRegex(ValueError, "Artwork delivery changed"):
            publisher.stage_universe_artwork(content_stage, inventory, failed_output)
        self.assertFalse((failed_output / "manifest.json").exists())

    def test_asset_only_stage_preserves_existing_mappings_groups_and_retired_assets(self):
        self.build()
        content_stage = self.root / "output"
        manifest = json.loads((content_stage / "internal/content/manifest.json").read_bytes())
        interior = {key: {"hosted": {"status": "verified", "path": mapping["path"], "bytes": mapping["bytes"]},
                          "referencedBy": [{"world": "Example"}]}
                    for key, mapping in manifest["assets"].items() if key.startswith("assets/universes/")}
        inventory = self.root / "inventory.json"
        inventory.write_text(json.dumps({"schemaVersion": 1, "assets": interior, "summary": {
            "externalReferences": 0, "blankCoverFields": 0}}), encoding="utf8")

        baseline = self.root / "live"
        objects = baseline / "assets/content"
        objects.mkdir(parents=True)
        hall = "assets/universes/hall/example/spine.png"
        raw = b"existing hall artwork"
        digest = hashlib.sha256(raw).hexdigest()
        existing = {"path": "/assets/content/" + digest + ".png", "sha256": digest, "bytes": len(raw)}
        (objects / (digest + ".png")).write_bytes(raw)
        retired = b"old immutable artwork still referenced by installed clients"
        retired_file = objects / (hashlib.sha256(retired).hexdigest() + ".png")
        retired_file.write_bytes(retired)
        initial = {"schemaVersion": 1, "assets": {hall: existing}, "external": {},
                   "groups": {"@universes": [hall], "Example": [hall]}}
        baseline_manifest = baseline / "manifest.json"
        baseline_manifest.write_text(json.dumps(initial), encoding="utf8")

        output = self.root / "artwork-only"
        result = publisher.stage_universe_artwork(content_stage, inventory, output, add_to=baseline)
        merged = json.loads((output / "manifest.json").read_bytes())
        self.assertEqual(merged["assets"][hall], existing)
        self.assertEqual(merged["groups"]["@universes"], [hall])
        self.assertEqual(merged["groups"]["Example"], sorted([hall, *interior]))
        self.assertEqual((output / retired_file.relative_to(baseline)).read_bytes(), retired)
        self.assertEqual(result["retainedArtworkFiles"], 2)

        initial["assets"][next(iter(interior))] = existing
        baseline_manifest.write_text(json.dumps(initial), encoding="utf8")
        rejected = self.root / "rejected"
        with self.assertRaisesRegex(ValueError, "Existing artwork mapping changed"):
            publisher.stage_universe_artwork(content_stage, inventory, rejected, add_to=baseline)
        self.assertFalse((rejected / "manifest.json").exists())

    def test_missing_declared_art_is_rejected(self):
        self.documents["universes-roster"]["wallpaper"] = "../assets/missing.jpg"
        with self.assertRaisesRegex(ValueError, "missing or outside"):
            self.build()

    def test_default_and_colosseum_wallpapers_are_published_without_unrelated_local_art(self):
        wallpapers = {"assets/wallpaper/cold-ripple.jpg": (40, 24)}
        for name in ("silk", "folds", "tide"):
            wallpapers[f"assets/wallpaper/colosseum-{name}.jpg"] = (3840, 2160)
            wallpapers[f"assets/wallpaper/colosseum-{name}-thumb.jpg"] = (480, 270)
        for relative, dimensions in wallpapers.items():
            Image.new("RGB", dimensions, "green").save(self.native / relative)
        private = self.native / "assets/wallpaper/colosseum-unrelated-local.jpg"
        Image.new("RGB", (40, 24), "yellow").save(private)
        self.build()
        assets = json.loads((self.root / "starter/bundle.json").read_text())["manifest"]["assets"]
        self.assertEqual({key for key in assets if key.startswith("assets/wallpaper/")},
                         set(wallpapers) | {"assets/wallpaper/sagas/story.jpg"})
        for relative, dimensions in wallpapers.items():
            asset = assets[relative]
            self.assertEqual((asset["width"], asset["height"]), dimensions)
            self.assertEqual(asset["sourceSha256"], hashlib.sha256((self.native / relative).read_bytes()).hexdigest())
            delivered = (self.root / "output" / asset["path"].lstrip("/")).read_bytes()
            self.assertEqual(hashlib.sha256(delivered).hexdigest(), asset["sha256"])

    def test_declared_traversal_is_rejected(self):
        (self.native / "private.png").write_bytes(b"private")
        self.documents["universes-roster"]["wallpaper"] = "../assets/../private.png"
        with self.assertRaisesRegex(ValueError, "missing or outside"):
            self.build()
        self.assertEqual((self.native / "private.png").read_bytes(), b"private")

    def test_atlas_and_transparent_badges_preserve_pixels_and_dimensions(self):
        for name, mode, color in [("voyage-atlas.png", "RGB", "green"), ("badge.png", "RGBA", (255, 0, 0, 64))]:
            source = self.native / "assets/universes" / name
            Image.new(mode, (2048, 24), color).save(source)
        self.build()
        assets = json.loads((self.root / "starter/bundle.json").read_text())["manifest"]["assets"]
        for name in ["voyage-atlas.png", "badge.png"]:
            asset = assets["assets/universes/" + name]
            self.assertTrue(asset["lossless"])
            with Image.open(self.native / "assets/universes" / name) as original, Image.open(self.root / "output" / asset["path"].lstrip("/")) as delivered:
                self.assertEqual(delivered.size, original.size)
                self.assertEqual(delivered.convert("RGBA").tobytes(), original.convert("RGBA").tobytes())

    def test_large_hero_delivery_is_bounded_and_original_remains_unchanged(self):
        source = self.native / "assets/universes/hero.png"
        Image.new("RGB", (2400, 1600), "purple").save(source)
        original = source.read_bytes()
        self.build()
        asset = json.loads((self.root / "starter/bundle.json").read_text())["manifest"]["assets"]["assets/universes/hero.png"]
        self.assertEqual((asset["width"], asset["height"]), (1920, 1280))
        self.assertFalse(asset["lossless"])
        self.assertEqual(source.read_bytes(), original)
        self.assertEqual(asset["sourceSha256"], hashlib.sha256(original).hexdigest())

    def test_library_material_channel_values_are_lossless(self):
        source = self.native / "assets/universes/library/walnut_nor_gl.jpg"
        source.parent.mkdir(parents=True)
        Image.linear_gradient("L").convert("RGB").save(source)
        self.build()
        assets = json.loads((self.root / "starter/bundle.json").read_text())["manifest"]["assets"]
        material = assets["assets/universes/library/walnut_nor_gl.jpg"]
        with Image.open(source) as original, Image.open(self.root / "output" / material["path"].lstrip("/")) as delivered:
            self.assertTrue(material["lossless"])
            self.assertEqual(delivered.size, original.size)
            self.assertEqual(delivered.convert("RGB").tobytes(), original.convert("RGB").tobytes())

    def test_scene_artwork_warms_with_its_world(self):
        for path, group in (
                ("dcau/environments/gotham-v11-bg.png", "DC Animated Universe"),
                ("one-piece/final-sea/final-sea-map.png", "One Piece"),
                ("library/walnut_nor_gl.jpg", "@library")):
            self.assertEqual(list(publisher.intrinsic_artwork_groups("assets/universes/" + path)), [group])

    def test_free_static_asset_size_cap_is_enforced(self):
        with (self.native / "assets/universes/oversized.png").open("wb") as stream:
            stream.truncate(25 * 1024 * 1024 + 1)
        with self.assertRaisesRegex(ValueError, "free static asset limit"):
            self.build()

    def test_existing_output_is_never_overwritten(self):
        (self.root / "output").mkdir()
        marker = self.root / "output/keep"
        marker.write_bytes(b"keep")
        with self.assertRaisesRegex(ValueError, "fresh output"):
            self.build()
        self.assertEqual(marker.read_bytes(), b"keep")

    def test_previous_immutable_assets_are_retained_for_running_clients(self):
        previous = self.root / "previous"
        raw = b"prior delivered art"
        old = previous / "assets/content" / (hashlib.sha256(raw).hexdigest() + ".png")
        old.parent.mkdir(parents=True)
        old.write_bytes(raw)
        result = self.build(previous)
        self.assertEqual(result["retainedArtworkFiles"], 1)
        self.assertEqual((self.root / "output/assets/content" / old.name).read_bytes(), raw)
        self.assertEqual(old.read_bytes(), raw)

    def test_corrupted_previous_asset_is_rejected(self):
        previous = self.root / "previous"
        old = previous / "assets/content" / ("a" * 64 + ".png")
        old.parent.mkdir(parents=True)
        old.write_bytes(b"wrong checksum")
        with self.assertRaisesRegex(ValueError, "checksum"):
            self.build(previous)


if __name__ == "__main__":
    unittest.main()
