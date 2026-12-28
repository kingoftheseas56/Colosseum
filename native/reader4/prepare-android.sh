#!/usr/bin/env bash
# Produce the ARM64 reader and narration inputs expected by android.cmake.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$1"
cd "$1"
model=https://huggingface.co/cava-reader/cavaalign-v1/resolve/8f8b0fafe5800d4d259feaf4af16eb7efd2a3d66
curl -fsSL --retry 4 "$model/cavaalign.onnx" -o cavaalign.onnx
python "$here/../../scripts/android/prepare_readalong.py" cavaalign.onnx readalong
bash "$here/../../scripts/prepare_cinematic.sh" cinematic
python "$here/wordnet.py" .
python -m pip install meson numpy pillow

revision=a84dba6b92466a5aaae00ab375753333e8503d4d
mkdir pb
git -C pb init -q
git -C pb fetch --depth 1 https://github.com/plutoprint/plutobook.git "$revision"
git -C pb archive "$revision" | tar -x -C pb
git -C pb apply "$here/plutobook-0.21.patch"
# Reader 4 loads icudt78l.dat from the APK. Link the ICU stub, not a second embedded copy.
sed -i "/plutobook_deps += dependency('icu-data').as_link_whole()/d" pb/meson.build
tools="$ANDROID_NDK_ROOT/toolchains/llvm/prebuilt/linux-x86_64/bin"
cat > android.ini <<EOF
[binaries]
c = '$tools/aarch64-linux-android28-clang'
cpp = '$tools/aarch64-linux-android28-clang++'
ar = '$tools/llvm-ar'
strip = '$tools/llvm-strip'
[properties]
needs_exe_wrapper = true
[host_machine]
system = 'android'
cpu_family = 'aarch64'
cpu = 'armv8-a'
endian = 'little'
EOF
meson setup build pb --cross-file android.ini --buildtype=release --default-library=static \
  --wrap-mode=forcefallback -Dcurl=disabled -Dturbojpeg=disabled -Dwebp=disabled \
  -Dexamples=disabled -Dtests=disabled -Dtools=disabled \
  -Dfreetype2:brotli=disabled -Dfreetype2:bzip2=disabled
ninja -C build -j 3 libplutobook.a subprojects/icu/source/stubdata/libsicudata.a \
  subprojects/icu/source/common/libsicuuc.a subprojects/icu/source/i18n/libsicui18n.a \
  subprojects/cairo-1.18.4/src/libcairo.a subprojects/pixman-0.43.4/pixman/libpixman-1.a \
  subprojects/pixman-0.43.4/pixman/libpixman-arm-neon.a subprojects/fontconfig-2.18.3/libfontconfig.a \
  subprojects/freetype-2.15.0/libfreetype.a subprojects/harfbuzz-13.0.1/src/libharfbuzz.a \
  subprojects/expat-2.8.5/libexpat.a subprojects/libpng-1.6.55/libpng16.a subprojects/zlib-1.3.2/libz.a
