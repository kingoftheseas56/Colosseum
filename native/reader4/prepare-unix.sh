#!/usr/bin/env bash
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$1"
cd "$1"
case "$(uname -sm)" in
  'Linux x86_64') arch=linux-x64; digest=1fa4dcaef22f6f7d5cd81b28c2800414350c10116f5fdd46a2160082551c5f9b ;;
  'Darwin arm64') arch=osx-arm64; digest=b4d513ab2b26f088c66891dbbc1408166708773d7cc4163de7bdca0e9bbb7856 ;;
  *) echo "Unsupported Reader 4 host" >&2; exit 1 ;;
esac
fetch() {
    curl -fsSL --retry 3 "$1" -o "$2"
    echo "$3  $2" | shasum -a 256 -c -
}
model=https://huggingface.co/cava-reader/cavaalign-v1/resolve/8f8b0fafe5800d4d259feaf4af16eb7efd2a3d66
fetch "$model/cavaalign.onnx" cavaalign.onnx 79b0aeafd305ba663a399251e61b3f98be608f16edefa40b73b6e67eddc548be
fetch "$model/LICENSE" CavaAlign-LICENSE.txt d8a6cc31abc16b6748c7a21f21611f5a1ec33f67d22ca23d7da1c19b95496bee
fetch "https://github.com/microsoft/onnxruntime/releases/download/v1.23.2/onnxruntime-$arch-1.23.2.tgz" ort.tar.gz "$digest"
# The Darwin tarball prefixes its top-level directory with ./.
tar -xzf ort.tar.gz
ln -sfn "onnxruntime-$arch-1.23.2" ort
bash "$here/../../scripts/prepare_cinematic.sh" cinematic
python3 -m venv venv
venv/bin/python -m pip install meson numpy pillow
venv/bin/python "$here/grain.py" grain.png
venv/bin/python "$here/wordnet.py" .
revision=a84dba6b92466a5aaae00ab375753333e8503d4d
mkdir -p pb
git -C pb init -q
git -C pb fetch --depth 1 https://github.com/plutoprint/plutobook.git "$revision"
git -C pb archive "$revision" | tar -x -C pb
git -C pb apply "$here/plutobook-0.21.patch"
mkdir -p notices/PlutoBook notices/ONNX
cp -R pb/LICENSE pb/CREDITS pb/licenses notices/PlutoBook/
cp ort/LICENSE ort/ThirdPartyNotices.txt notices/ONNX/
cp CavaAlign-LICENSE.txt WordNet-LICENSE.txt notices/
venv/bin/meson setup build pb --buildtype=release --default-library=static --wrap-mode=nofallback \
    -Dcurl=disabled -Dturbojpeg=disabled -Dwebp=disabled -Dexamples=disabled -Dtests=disabled -Dtools=disabled
venv/bin/meson compile -C build -j 3
