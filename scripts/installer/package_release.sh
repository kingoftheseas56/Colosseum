#!/usr/bin/env bash
# package_release.sh — assemble a self-contained Colosseum Windows installer from the
# CURRENT build (today's native\build-msvc), NOT a git-tag rebuild.
#
# WHY THIS EXISTS: v0.1 was staged by hand and its streaming engine was left out of the
# payload. This script encodes the staging, and refuses a build without the engine
# (colosseum-stream.exe), so that can never happen silently again.
#
# Usage:  bash scripts/installer/package_release.sh [VERSION]
#   VERSION defaults to 0.1. FFMPEG_SRC=<dir> is required and must name a verified payload.
set -euo pipefail

VERSION="${1:-0.1}"
if [[ ! "$VERSION" =~ ^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]]; then
  echo "version must be canonical X.Y.Z: $VERSION"
  exit 1
fi
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# Release integrity (1.0 lesson): the daily build dir can contain uncommitted WIP compiled
# in. Point BUILD_DIR at a clean sandbox build of committed HEAD (git archive -> cmake)
# so the shipped exe is reproducible from the release tag. Defaults to the daily dir for
# local smoke-packaging only.
BUILD_DIR="${BUILD_DIR:-$REPO/native/build-msvc}"
if [[ -e "$BUILD_DIR/colosseum-developer.exe" ]] || grep -q '^COLOSSEUM_DEVELOPER_EDITION:BOOL=ON' "$BUILD_DIR/CMakeCache.txt"; then
  echo "Refusing to stage a Developer Edition build in a consumer installer" >&2
  exit 1
fi
FFMPEG_SRC="${FFMPEG_SRC:-}"
MAKENSIS="/c/Program Files (x86)/NSIS/makensis.exe"
DIST="$REPO/dist"
STAGE="$DIST/stage"
OUT="$DIST/Colosseum-$VERSION-setup.exe"

if [ -n "$(git -C "$REPO" status --porcelain --untracked-files=all)" ]; then
  echo "refusing to package dirty source tree"
  exit 1
fi
EXPECTED_TAG="v$VERSION"
SOURCE_COMMIT="$(git -C "$REPO" rev-parse HEAD)"
HEAD_TAG="$(git -C "$REPO" describe --exact-match --tags "$SOURCE_COMMIT" 2>/dev/null || true)"
if [ "$HEAD_TAG" != "$EXPECTED_TAG" ]; then
  echo "refusing tag mismatch: HEAD=$HEAD_TAG expected=$EXPECTED_TAG"
  exit 1
fi

[ -n "$FFMPEG_SRC" ] || { echo "FFMPEG_SRC must point to a verified FFmpeg payload"; exit 1; }
[ -x "$MAKENSIS" ] || { echo "makensis not found at $MAKENSIS"; exit 1; }
[ -f "$FFMPEG_SRC/ffmpeg.exe" ] || { echo "FFmpeg missing: $FFMPEG_SRC"; exit 1; }
[ -f "$BUILD_DIR/colosseum-stream.exe" ] || { echo "streaming engine missing: $BUILD_DIR/colosseum-stream.exe"; exit 1; }
[ -f "$BUILD_DIR/colosseum.exe" ] || { echo "build missing: $BUILD_DIR/colosseum.exe"; exit 1; }
[ -f "$BUILD_DIR/colosseum-nuvio-host.exe" ] || { echo "Nuvio host missing: $BUILD_DIR/colosseum-nuvio-host.exe"; exit 1; }
[ -f "$BUILD_DIR/CMakeCache.txt" ] || { echo "clean CMake build cache missing: $BUILD_DIR/CMakeCache.txt"; exit 1; }
grep -Eq '^CMAKE_BUILD_TYPE:STRING=Release$' "$BUILD_DIR/CMakeCache.txt" \
  || { echo "BUILD_DIR is not a Release build: $BUILD_DIR"; exit 1; }

# The test-key updater build is intentionally not shippable.  Check the cache
# before archiving or stripping the build so a release can never embed the
# Lanista-only trust root by accident.
if [ -f "$BUILD_DIR/CMakeCache.txt" ] \
  && grep -Eq '^COLOSSEUM_UPDATE_TESTING:BOOL=ON$' "$BUILD_DIR/CMakeCache.txt"; then
  echo "refusing to package COLOSSEUM_UPDATE_TESTING=ON build"
  exit 1
fi

# Qualification builds must never ship development-only gates or synthetic fixtures.
for option in COLOSSEUM_ENABLE_VINYL_QUALIFICATION COLOSSEUM_ENABLE_VINYL_TEST_FIXTURES; do
  if grep -Eq "^${option}:BOOL=ON$" "$BUILD_DIR/CMakeCache.txt"; then
    echo "refusing to package ${option}=ON build"
    exit 1
  fi
done

# Standard releases ship the qualified online catalogues in the accounts-capable edition.
# Reject an unconfigured/staging build before assembling any release payload.
if [[ "$VERSION" = 1.1.9 || "$VERSION" = 1.1.10 || "$VERSION" = 1.2.0 || "$VERSION" = 1.3.0 ||
      "$VERSION" = 1.4.0 || "$VERSION" = 1.5.0 || "$VERSION" = 1.5.1 ]]; then
  grep -Fxq 'COLOSSEUM_CONTENT_API_URL:STRING=https://colosseum-content-api.colosseum-watchparty-relay.workers.dev' "$BUILD_DIR/CMakeCache.txt" \
    || { echo "refusing $VERSION without its qualified production content API"; exit 1; }
  grep -Fxq 'COLOSSEUM_NO_ACCOUNT_EDITION:BOOL=OFF' "$BUILD_DIR/CMakeCache.txt" \
    || { echo "refusing $VERSION without the standard accounts-capable edition"; exit 1; }
fi
if [ "$VERSION" = "1.1.10" ]; then
  grep -Fxq 'COLOSSEUM_VINYL_IN_APP:BOOL=OFF' "$BUILD_DIR/CMakeCache.txt" \
    || { echo "refusing 1.1.10 with Vinyl enabled or unspecified"; exit 1; }
fi

if [[ "$VERSION" = 1.2.0 || "$VERSION" = 1.3.0 || "$VERSION" = 1.4.0 ||
      "$VERSION" = 1.5.0 || "$VERSION" = 1.5.1 ]]; then
  for option in COLOSSEUM_VINYL_IN_APP COLOSSEUM_FERIA_IN_APP; do
    grep -Fxq "${option}:BOOL=OFF" "$BUILD_DIR/CMakeCache.txt" \
      || { echo "refusing $VERSION with ${option} enabled or unspecified"; exit 1; }
  done
fi

if [[ "$VERSION" = 1.9.0 ]]; then
  grep -Fxq 'COLOSSEUM_FERIA_IN_APP:BOOL=OFF' "$BUILD_DIR/CMakeCache.txt" \
    || { echo "refusing $VERSION with Feria enabled or unspecified"; exit 1; }
  grep -Fxq 'COLOSSEUM_VINYL_IN_APP:BOOL=ON' "$BUILD_DIR/CMakeCache.txt" \
    || { echo "refusing $VERSION without Vinyl"; exit 1; }
fi

# API builds use semantic queries and never download whole catalogues. The
# checksummed staging step below also removes the delivered tribute artwork.

echo "[1/6] clean stage -> $STAGE"
rm -rf "$STAGE"; mkdir -p "$STAGE"

echo "[2/6] source tree at HEAD (tracked files)"
# The same-named WebP overrides are build inputs for Android only.
git -C "$REPO" archive --format=tar "$SOURCE_COMMIT" | tar -x -C "$STAGE" --exclude=packaging/android/asset-overrides --exclude=tools/developer-edition --exclude=tools/colosseum-harness/harness/installed.py
# Fill the gaps left by the source ZIP exclusions. Keep files already staged
# from the root archive, which applies the root's line-ending attributes.
git -C "$REPO" archive --format=tar --prefix=assets/universes/ "$SOURCE_COMMIT:assets/universes" \
  | tar -x --skip-old-files -C "$STAGE"

echo "[3/6] overlay windeployqt runtime from $BUILD_DIR"
mkdir -p "$STAGE/native/build-msvc"
cp -r "$BUILD_DIR/." "$STAGE/native/build-msvc/"

echo "[3a] stage Nuvio runtime notices"
QUICKJS_LICENSE="$STAGE/native/nuvio/vendor/quickjs/LICENSE"
JS_LICENSES="$STAGE/native/nuvio/vendor/js/licenses"
NUVIO_LICENSES="$STAGE/licenses/Nuvio"
[ -f "$QUICKJS_LICENSE" ] || { echo "QuickJS license missing: $QUICKJS_LICENSE"; exit 1; }
[ -d "$JS_LICENSES" ] || { echo "JavaScript runtime licenses missing: $JS_LICENSES"; exit 1; }
mkdir -p "$NUVIO_LICENSES/QuickJS" "$NUVIO_LICENSES/JS"
cp "$QUICKJS_LICENSE" "$NUVIO_LICENSES/QuickJS/LICENSE"
cp -r "$JS_LICENSES/." "$NUVIO_LICENSES/JS/"
[ -n "$(find "$NUVIO_LICENSES/JS" -type f -print -quit)" ] || { echo "JavaScript runtime license directory is empty"; exit 1; }

# Felt-speed runtime sentinels: an installer without these files is not shippable.
for sentinel in \
  "$STAGE/native/build-msvc/colosseum.exe" \
  "$STAGE/native/build-msvc/colosseum-nuvio-host.exe" \
  "$STAGE/native/build-msvc/colosseum-stream.exe" \
  "$STAGE/native/build-msvc/qml-build.manifest" \
  "$STAGE/native/build-msvc/imageformats/qwebp.dll" \
  "$STAGE/native/build-msvc/platforms/qwindows.dll" \
  "$STAGE/native/build-msvc/Qt6Core.dll" \
  "$NUVIO_LICENSES/QuickJS/LICENSE"; do
  [ -f "$sentinel" ] || { echo "runtime sentinel missing: $sentinel"; exit 1; }
done

# Every package ships the curated Universe data and the pinned artwork index.
python "$REPO/scripts/stage_api_content.py" --stage "$STAGE" --apply --packaged-universe-art
# The main catalogue API replaces whole catalogue databases.
if grep -Eq '^COLOSSEUM_CONTENT_API_URL:STRING=https://' "$BUILD_DIR/CMakeCache.txt"; then
  python "$REPO/scripts/stage_api_content.py" --stage "$STAGE" --apply
fi

# This shared control texture is required offline even when Hall artwork is served remotely.
texture="assets/universes/hall/sherlock-holmes/leather.webp"
mkdir -p "$STAGE/$(dirname "$texture")"
git -C "$REPO" show "$SOURCE_COMMIT:$texture" > "$STAGE/$texture"

# Function 0001 bootstrap integrity: the executable's build manifest must describe
# the exact qml/ tree staged from the release tag. This catches a clean native build
# accidentally packaged with QML from a different commit before NSIS can ship it.
STAGE_QML_MANIFEST="$STAGE/.qml-stage.manifest"
cmake "-DQML_ROOT=$STAGE/qml" \
      "-DOUTPUT_FILE=$STAGE_QML_MANIFEST" \
      -P "$STAGE/native/bootstrap/write_qml_build_manifest.cmake"
if ! cmp -s "$STAGE/native/build-msvc/qml-build.manifest" "$STAGE_QML_MANIFEST"; then
  echo "refusing native/QML build mismatch: qml-build.manifest does not match staged qml/"
  diff -u "$STAGE/native/build-msvc/qml-build.manifest" "$STAGE_QML_MANIFEST" || true
  exit 1
fi
rm -f "$STAGE_QML_MANIFEST"

echo "[4/6] strip build intermediates (keeps ALL runtime: dlls, platforms/, imageformats/, tls/, translations/, resources/, qml/, tools/, QtWebEngineProcess.exe)"
( cd "$STAGE/native/build-msvc"
  # CTest targets place their intermediates in build/tests as well as the root.
  # A combined qualification build must not ship those object files and fixtures.
  rm -rf CMakeFiles Testing artifacts tests nuvio
  rm -rf ./*_autogen
  rm -f ./*_harness.exe ./*harness*.exe tst_*.exe ./*_test*.exe colosseum-capture.exe colosseum-prev-live.exe
  rm -f ./_a0_* ./_slice* ./_engine_harness* ./*.log
  rm -f ./*.ninja_log ./*.ninja_deps ./*.ninja*
  rm -f ./*.obj ./*.ilk ./*.pdb ./*.lib ./*.exp CMakeCache.txt cmake_install.cmake ./*.cmake Makefile CTestTestfile.cmake 2>/dev/null || true )
RUNTIME="$STAGE/native/build-msvc"
python "$REPO/scripts/installer/prune_windows_build.py" "$RUNTIME"
[ -f "$STAGE/native/build-msvc/colosseum-nuvio-host.exe" ] \
  || { echo "Nuvio host missing after runtime pruning"; exit 1; }
[ -f "$STAGE/native/build-msvc/colosseum-stream.exe" ] \
  || { echo "streaming engine missing after runtime pruning"; exit 1; }

for asset in Qt6Xml.dll Reader4/{ReaderPlugin.dll,qmldir,NativeReader.qml,PaperBook.qml,icu/icudt78l.dat,fontconfig/fonts.conf,english.dict,english.idx,english.ifo,paper.frag.qsb,contents.frag.qsb,leather.frag.qsb,grain.png} readalong/{cavaalign.onnx,onnxruntime.dll} cinematic/{panels.onnx,bubbles.onnx,words.onnx,words.txt,sounds.onnx,NOTICE.txt,Apache-2.0.txt}; do
  [ -s "$RUNTIME/$asset" ] || { echo "Missing Windows reader runtime: $asset"; exit 1; }
done
# Cinematic Reading runs on Read Along's runtime, so its own copy stays out of the installer.
rm -f "$RUNTIME"/cinematic/onnxruntime{.dll,_c_api.h}
rm -f "$RUNTIME/readalong/onnxruntime_c_api.h" "$RUNTIME/ReaderPlugin.moc"

echo "[4b/6] prune source-tree dirs the installed app never reads at runtime"
# The installed exe's own resource root is $STAGE itself (main.cpp cdUp()s twice off
# applicationDirPath to native/build-msvc/../.. and treats that as cwd for qml/, data/).
# Grepped native/*.cpp + qml/**/*.qml,js for hardcoded "tests/", "docs/", "agents/",
# "scripts/comics_brain", "release/presentation" references: the only hits are in
# native/tools/lanista.cpp (the standalone `lanista` dev CLI, never linked into the
# `colosseum` target — see native/CMakeLists.txt) and a doc-comment string literal in
# VaultForensics.cpp that is never opened as a path. Nothing in the shipped app reads
# these trees at runtime, so they are safe to drop from the stage.
rm -rf "$STAGE/tests" "$STAGE/docs" "$STAGE/agents" \
       "$STAGE/scripts/comics_brain" "$STAGE/release/presentation" "$STAGE/native/nuvio"

echo "[5/6] bundle FFmpeg (Read Along, clips, Vault durations)"
DEST="$STAGE/native/build-msvc/tools"
mkdir -p "$DEST"
for f in ffmpeg.exe ffprobe.exe \
         avcodec-58.dll avdevice-58.dll avfilter-7.dll avformat-58.dll avutil-56.dll \
         postproc-55.dll swresample-3.dll swscale-5.dll; do
  cp "$FFMPEG_SRC/$f" "$DEST/$f"
done
cp "$FFMPEG_SRC/LICENSE.md" "$DEST/FFMPEG-LICENSE.md"
cat > "$DEST/FFMPEG-NOTICE.txt" <<'EOF'
FFmpeg (ffmpeg.exe, ffprobe.exe and their DLLs) is redistributed under the GPL — see
FFMPEG-LICENSE.md. Corresponding source: https://ffmpeg.org/releases/
Colosseum (GPL-3.0-or-later) runs these as separate programs.
EOF

echo "[5b/6] stage weight (top-level, before makensis) -- watch this for future bloat"
du -sh "$STAGE"/*/ "$STAGE"/* 2>/dev/null | sort -rh | head -20 || true

# Reject build outputs before either the delta inventory or NSIS can include them.
python "$REPO/scripts/installer/prune_windows_build.py" --check "$RUNTIME"
DELTA_HELPER_ARGS=()
if python -c 'import sys; sys.exit(tuple(map(int,sys.argv[1].split("."))) < (1,7,0))' "$VERSION"; then
  [ -f "$RUNTIME/colosseum-update.exe" ] || { echo "Windows delta launcher missing"; exit 1; }
  UPDATER_STAGE="$(mktemp -d "$DIST/windows-updater.XXXXXX")"
  trap 'if [[ "$UPDATER_STAGE" == "$DIST/windows-updater."* ]]; then rm -rf -- "$UPDATER_STAGE"; fi' EXIT
  mv "$RUNTIME/colosseum-update.exe" "$UPDATER_STAGE/"
  for dll in "$RUNTIME"/Qt6Core.dll "$RUNTIME"/libcrypto-3*.dll "$RUNTIME"/msvcp*.dll \
             "$RUNTIME"/vcruntime*.dll "$RUNTIME"/concrt*.dll "$RUNTIME"/icu*.dll; do
    if [[ -f "$dll" ]]; then cp "$dll" "$UPDATER_STAGE/"; fi
  done
  python "$REPO/scripts/update/generate_windows_delta.py" inventory --stage "$STAGE" --version "$VERSION"
  DELTA_HELPER_ARGS+=("/DDELTA_HELPER_STAGE=$(cygpath -w "$UPDATER_STAGE")")
fi

echo "[6/6] makensis -> $OUT"
# MSYS_NO_PATHCONV: stop Git Bash from rewriting the /D... define flags into bogus paths.
MSYS_NO_PATHCONV=1 "$MAKENSIS" \
    "/DSTAGE=$(cygpath -w "$STAGE")" "/DVERSION=$VERSION" \
    "/DOUTFILE=$(cygpath -w "$OUT")" "${DELTA_HELPER_ARGS[@]}" \
    "$(cygpath -w "$REPO/scripts/installer/colosseum.nsi")"

echo "DONE -> $OUT"
EXPECTED_NAME="Colosseum-$VERSION-setup.exe"
[ "$(basename "$OUT")" = "$EXPECTED_NAME" ] || { echo "installer filename drift: $OUT"; exit 1; }
[ -f "$OUT" ] || { echo "installer output missing: $OUT"; exit 1; }
INSTALLER_BYTES="$(wc -c < "$OUT" | tr -d '[:space:]')"
# Size gate (1.1.2 lesson): that release shipped 647MB of build garbage vs 1.1.1's 211MB.
# Refuse loudly rather than publish a bloated installer nobody eyeballed.
MAX_INSTALLER_BYTES=$((300 * 1024 * 1024))
# The integrated 1.1.9 desktop runtime has a 350 MiB ceiling. Published
# artwork is stripped above; retain the historical limit for other versions.
if [ "$VERSION" = "1.1.9" ]; then
  MAX_INSTALLER_BYTES=$((350 * 1024 * 1024))
fi
if [ "$INSTALLER_BYTES" -gt "$MAX_INSTALLER_BYTES" ]; then
  echo "refusing oversized installer: $INSTALLER_BYTES bytes (limit $MAX_INSTALLER_BYTES)"
  exit 1
fi
INSTALLER_SHA256="$(sha256sum "$OUT" | awk '{print $1}')"
printf 'INSTALLER_PATH=%s\nINSTALLER_BYTES=%s\nINSTALLER_SHA256=%s\n' \
  "$OUT" "$INSTALLER_BYTES" "$INSTALLER_SHA256"
