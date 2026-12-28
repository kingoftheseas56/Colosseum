#!/usr/bin/env bash
# The same immutable CPU models as the Windows installer. The optional second
# argument lets offline builds use an already downloaded, verified archive.
set -euo pipefail
destination=$1
archive=${2:-"$destination.zip"}
if [[ $# == 1 ]]; then
    curl -fsSL --retry 4 -o "$archive" \
        https://github.com/kingoftheseas56/Colosseum/releases/download/v1.9.0/Colosseum-1.9.0-Cinematic-models.zip
fi
echo "fd425dd7bf25f748939447169b7abf7d450904c2a7d4def905b54a0cfbccf7f1  $archive" | shasum -a 256 -c -
python3 - "$archive" "$destination" <<'PY'
from sys import argv
from zipfile import ZipFile

with ZipFile(argv[1]) as archive:
    for name in ("panels.onnx", "bubbles.onnx", "words.onnx", "sounds.onnx", "words.txt",
                 "NOTICE.txt", "Apache-2.0.txt"):
        archive.extract(name, argv[2])
PY
