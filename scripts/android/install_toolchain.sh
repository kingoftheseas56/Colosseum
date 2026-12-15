#!/usr/bin/env bash
# Install the pinned Colosseum Android toolchain on a Linux x86_64 host.
#
#   Qt 6.11.1 (aqtinstall): host linux_gcc_64 + android_arm64_v8a + android_x86_64
#   Android SDK: cmdline-tools, platform-tools, platforms;android-36, build-tools;36.0.0
#   Android NDK: 27.2.12479018 (r27c)
#
# JDK 21 must already be on PATH (CI uses actions/setup-java).
# Nothing is written inside the repository. Idempotent: finished components are skipped.
#
# Environment (all optional):
#   COLOSSEUM_ANDROID_TOOLCHAIN  root for everything below   (default: $HOME/colosseum-android)
#   QT_VERSION                   Qt version                  (default: 6.11.1)
#   QT_ROOT                      aqt output dir              (default: $TOOLCHAIN/Qt)
#   ANDROID_SDK_ROOT             SDK dir                     (default: $TOOLCHAIN/android-sdk)
#   SKIP_QT=1 / SKIP_SDK=1       skip a component
#   COLOSSEUM_ANDROID_QT_ARCHS    space-separated target kits (default: existing arm64/x86_64)
#
# Prints shell exports on success (also written to $TOOLCHAIN/env.sh).
set -euo pipefail

TOOLCHAIN="${COLOSSEUM_ANDROID_TOOLCHAIN:-$HOME/colosseum-android}"
QT_VERSION="${QT_VERSION:-6.11.1}"
QT_ROOT="${QT_ROOT:-$TOOLCHAIN/Qt}"
ANDROID_SDK_ROOT="${ANDROID_SDK_ROOT:-$TOOLCHAIN/android-sdk}"
NDK_VERSION="27.2.12479018"
PLATFORM="android-36"
BUILD_TOOLS="36.0.0"
CMDLINE_TOOLS_ZIP="commandlinetools-linux-13114758_latest.zip"
# The staged Dexter scene imports QtQuick3D/Helpers. Keep its runtime and shader
# tooling in both host-preflight and Android kits; do not hide a reachable page
# from the QML compile gate to compensate for an incomplete toolchain.
QT_MODULES=(qtwebsockets qtimageformats qtshadertools qtquick3d qtquicktimeline)

mkdir -p "$TOOLCHAIN"
log() { printf '[android-toolchain] %s\n' "$*" >&2; }

missing_qt_modules() {
    local kit=$1
    local cmake_dir="$kit/lib/cmake"
    [[ -f "$cmake_dir/Qt6WebSockets/Qt6WebSocketsConfig.cmake" ]] || echo qtwebsockets
    compgen -G "$kit/plugins/imageformats/*qwebp*.so" >/dev/null || echo qtimageformats
    [[ -f "$cmake_dir/Qt6ShaderTools/Qt6ShaderToolsConfig.cmake" ]] || echo qtshadertools
    [[ -f "$cmake_dir/Qt6QuickTimeline/Qt6QuickTimelineConfig.cmake" ]] || echo qtquicktimeline
    if [[ ! -f "$cmake_dir/Qt6Quick3D/Qt6Quick3DConfig.cmake" ||
          ! -f "$kit/qml/QtQuick3D/qmldir" ||
          ! -f "$kit/qml/QtQuick3D/Helpers/qmldir" ||
          ! -f "$kit/qml/QtQuick3D/Helpers/impl/qmldir" ]]; then
        echo qtquick3d
    fi
}

# Qt 6.11.1's all_os ARMv7 archive is built on Windows but includes
# host-neutral target libraries and Unix launchers. Its qtbase archive records
# the shell launchers as 0644 (including qt-cmake and Gradle's gradlew).
# aqt repairs qmake/qtpaths but not these launchers. Restore only the known
# shell scripts, not native binaries or arbitrary files in the Qt tree.
repair_armv7_launchers() {
    local kit=$1 launcher
    for launcher in bin/qt-cmake bin/qt-cmake-create bin/qt-configure-module \
        libexec/qt-cmake-private libexec/qt-cmake-standalone-test src/3rdparty/gradle/gradlew; do
        if [[ -f "$kit/$launcher" ]]; then
            [[ "$(head -c 2 "$kit/$launcher")" == '#!' ]] || {
                log "ARMv7 launcher is not a shell script: $kit/$launcher"
                return 1
            }
            chmod a+x "$kit/$launcher"
        fi
    done
}

install_qt_kit() {
    local host=$1 target=$2 arch=$3 kit_dir=$4 base_tool=$5
    local kit="$QT_ROOT/$QT_VERSION/$kit_dir"
    local -a install_args=() modules=("${QT_MODULES[@]}")
    if [[ "$arch" == android_armv7 ]]; then
        repair_armv7_launchers "$kit"
    fi
    if [[ -x "$kit/$base_tool" ]]; then
        # Add missing packages to older caches without reinstalling Qt base.
        install_args+=(--noarchives)
        mapfile -t modules < <(missing_qt_modules "$kit")
    fi
    if ((${#modules[@]})); then
        log "Qt $QT_VERSION $arch: ${modules[*]}"
        aqt install-qt "$host" "$target" "$QT_VERSION" "$arch" \
            -O "$QT_ROOT" "${install_args[@]}" -m "${modules[@]}" >&2
    fi
    if [[ "$arch" == android_armv7 ]]; then
        repair_armv7_launchers "$kit"
        [[ -f "$kit/lib/cmake/Qt6/qt.toolchain.cmake" && -x "$kit/src/3rdparty/gradle/gradlew" ]] || {
            log "ARMv7 Qt kit lacks toolchain or executable Gradle launcher"
            exit 1
        }
        if [[ -x "$kit/$base_tool" ]]; then
            "$kit/$base_tool" --version >&2
        fi
    fi
    mapfile -t modules < <(missing_qt_modules "$kit")
    if [[ ! -x "$kit/$base_tool" ]] || ((${#modules[@]})); then
        log "Qt $arch kit is incomplete after installation: ${modules[*]:-missing $base_tool}"
        exit 1
    fi
}

java_major=$(java -version 2>&1 | sed -nE 's/.*version "([0-9]+).*/\1/p' | head -1)
if [[ -z "$java_major" || "$java_major" -lt 21 ]]; then
    log "JDK 21+ required on PATH (found: ${java_major:-none})"
    exit 1
fi

if [[ "${SKIP_QT:-0}" != 1 ]]; then
    if ! command -v aqt >/dev/null 2>&1; then
        python3 -m pip install --quiet "aqtinstall==3.3.0"
    fi
    install_qt_kit linux desktop linux_gcc_64 gcc_64 bin/qmake
    read -r -a target_archs <<< "${COLOSSEUM_ANDROID_QT_ARCHS:-android_arm64_v8a android_x86_64}"
    for arch in "${target_archs[@]}"; do
        case "$arch" in android_arm64_v8a|android_x86_64|android_armv7) ;; *) log "unsupported Qt target: $arch"; exit 2 ;; esac
        install_qt_kit all_os android "$arch" "$arch" bin/qt-cmake
    done
fi

if [[ "${SKIP_SDK:-0}" != 1 ]]; then
    sdkmanager="$ANDROID_SDK_ROOT/cmdline-tools/latest/bin/sdkmanager"
    if [[ ! -x "$sdkmanager" ]]; then
        log "Android cmdline-tools"
        tmp=$(mktemp -d)
        curl -fsSL -o "$tmp/cmdline-tools.zip" \
            "https://dl.google.com/android/repository/$CMDLINE_TOOLS_ZIP"
        unzip -q "$tmp/cmdline-tools.zip" -d "$tmp"
        mkdir -p "$ANDROID_SDK_ROOT/cmdline-tools"
        rm -rf "$ANDROID_SDK_ROOT/cmdline-tools/latest"
        mv "$tmp/cmdline-tools" "$ANDROID_SDK_ROOT/cmdline-tools/latest"
        rm -rf "$tmp"
    fi
    need=()
    [[ -d "$ANDROID_SDK_ROOT/platform-tools" ]] || need+=("platform-tools")
    [[ -d "$ANDROID_SDK_ROOT/platforms/$PLATFORM" ]] || need+=("platforms;$PLATFORM")
    [[ -d "$ANDROID_SDK_ROOT/build-tools/$BUILD_TOOLS" ]] || need+=("build-tools;$BUILD_TOOLS")
    [[ -f "$ANDROID_SDK_ROOT/ndk/$NDK_VERSION/source.properties" ]] || need+=("ndk;$NDK_VERSION")
    if ((${#need[@]})); then
        log "sdkmanager: ${need[*]}"
        yes | "$sdkmanager" --sdk_root="$ANDROID_SDK_ROOT" --licenses >/dev/null 2>&1 || true
        "$sdkmanager" --sdk_root="$ANDROID_SDK_ROOT" "${need[@]}" >/dev/null
    fi
fi

cat > "$TOOLCHAIN/env.sh" <<EOF
export COLOSSEUM_ANDROID_TOOLCHAIN="$TOOLCHAIN"
export QT_VERSION="$QT_VERSION"
export COLOSSEUM_QT_HOST_ROOT="$QT_ROOT/$QT_VERSION/gcc_64"
export ANDROID_SDK_ROOT="$ANDROID_SDK_ROOT"
export ANDROID_HOME="$ANDROID_SDK_ROOT"
export ANDROID_NDK_ROOT="$ANDROID_SDK_ROOT/ndk/$NDK_VERSION"
EOF
log "toolchain ready: $TOOLCHAIN (source $TOOLCHAIN/env.sh)"
cat "$TOOLCHAIN/env.sh"
