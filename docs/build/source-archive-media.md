# Optional media in source ZIP/TAR archives

Colosseum's GitHub source ZIP and TAR omit selected large media so the source
is easier to download and inspect. Clone the repository for a full local build
or for tests that read the original artwork from disk.

## Universe artwork

The exact archive exclusions are listed in [`.gitattributes`](../../.gitattributes).
For an individual original, open its path in the [pinned GitHub artwork tree](https://github.com/kingoftheseas56/Colosseum/tree/2136dc856f076d48b774b598fd2656b958cf5b1b/assets/universes)
and choose **Download raw file**. Save it under the same path in the extracted
ZIP if you need it there.

For the published, optimized image, look up the repository-relative path
(starting with `assets/universes/`) in `assets` in the [live artwork manifest](https://colosseum-universe-art.colosseum-watchparty-relay.workers.dev/manifest.json).
Append that entry's `path` to the manifest's origin to download it. The entry
also provides the optimized file's SHA-256 and byte length.

## Documentation, presentation and capture media

The existing restorer's pinned files, lengths and SHA-256 checksums are recorded
in [`scripts/source_archive_media_manifest.json`](../../scripts/source_archive_media_manifest.json).
It retrieves those files from the GitHub commit recorded in that manifest.

To restore media from an extracted GitHub source ZIP using the network:

    python scripts/restore_source_archive_media.py

For one use case, run --scope docs, --scope release, --scope capture
or --scope lanista. The capture scope restores the CI video and
capture illustrations. The lanista scope restores signed-chronicle
artwork. JSON and signature files and functional test scripts are
never omitted from archives.

To restore entirely offline, supply a complete local Git checkout or
previously downloaded original files stored under the same paths:

    python scripts/restore_source_archive_media.py --offline --source-dir /path/to/clone

To confirm every optional media payload is present and correct:

    python scripts/restore_source_archive_media.py --verify-only

The restorer verifies the expected length and SHA-256 before atomically
installing each file. It refuses to overwrite a present file with a
different hash. Offline mode never contacts GitHub.

Application QML/C++, fonts, icons, wallpapers, Reader2 resources, test code,
test manifests, release manifests and signed metadata are included in the ZIP.

When running optional Lanista tests from the downloaded source ZIP,
restore their corresponding scope before executing those tests.
