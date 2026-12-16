#!/usr/bin/env bash
# Cross-build Colosseum's native Android dependencies with NDK r27c:
#
#   OpenSSL 3.5.9                   static + Qt runtime shared libraries
#   Boost 1.90.0                    headers + static filesystem (system is header-only)
#   libtorrent-rasterbar 2.1.3      static, C++20, OpenSSL-backed
#
# One install prefix per ABI: $OUT/<abi>/{include,lib,lib/cmake}. Pass that prefix to the
# Android configure via CMAKE_PREFIX_PATH/CMAKE_FIND_ROOT_PATH (scripts/android/build_apk.sh).
#
# Usage: scripts/android/build_deps.sh [abi...]      (default: arm64-v8a x86_64)
#
# Environment:
#   ANDROID_NDK_ROOT                 NDK 27.2.12479018 (required)
#   COLOSSEUM_ANDROID_DEPS           output root   (default: $HOME/colosseum-android/deps)
#   COLOSSEUM_ANDROID_SRC_CACHE      tarball cache (default: $HOME/colosseum-android/src-cache)
#   JOBS                             parallelism   (default: nproc)
#
# Sources are checksum-pinned. A finished ABI prefix carries a stamp keyed on this script's
# pins, so re-running is a no-op unless versions/flags change.
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

API=28
OPENSSL_VERSION=3.5.9
OPENSSL_SHA256=603f5602e2eef00d77fbd429d34dcd5822bb301757a1bc9cdb24c670f1eb859a
BOOST_VERSION=1.90.0
BOOST_SHA256=49551aff3b22cbc5c5a9ed3dbc92f0e23ea50a0f7325b0d198b705e8ee3fc305
LIBTORRENT_VERSION=2.1.3
LIBTORRENT_SHA256=de05681acc564651211b4351af7d633a7a225587f0604611d657729dec299ae6
NDK_VERSION=27.2.12479018

OUT="${COLOSSEUM_ANDROID_DEPS:-$HOME/colosseum-android/deps}"
SRC_CACHE="${COLOSSEUM_ANDROID_SRC_CACHE:-$HOME/colosseum-android/src-cache}"
JOBS="${JOBS:-$(nproc)}"
ABIS=("$@")
((${#ABIS[@]})) || ABIS=(arm64-v8a x86_64)

log() { printf '[android-deps] %s\n' "$*" >&2; }
die() { log "ERROR: $*"; exit 1; }

[[ -n "${ANDROID_NDK_ROOT:-}" && -f "$ANDROID_NDK_ROOT/source.properties" ]] \
    || die "ANDROID_NDK_ROOT must point at NDK $NDK_VERSION"
grep -Fxq "Pkg.Revision = $NDK_VERSION" "$ANDROID_NDK_ROOT/source.properties" \
    || die "NDK revision is not $NDK_VERSION"
TOOLCHAIN="$ANDROID_NDK_ROOT/toolchains/llvm/prebuilt/linux-x86_64"

fetch() {  # url sha256 -> path
    local url="$1" sha="$2" file="$SRC_CACHE/${1##*/}"
    mkdir -p "$SRC_CACHE"
    if [[ ! -f "$file" ]] || ! echo "$sha  $file" | sha256sum -c --status; then
        log "fetch ${url##*/}"
        curl -fsSL --retry 4 -o "$file.part" "$url"
        mv "$file.part" "$file"
    fi
    echo "$sha  $file" | sha256sum -c --status || die "checksum mismatch: $file"
    echo "$file"
}

abi_triple() {
    case "$1" in
        arm64-v8a) echo aarch64-linux-android ;;
        armeabi-v7a) echo armv7a-linux-androideabi ;;
        x86_64)    echo x86_64-linux-android ;;
        *) die "unsupported ABI: $1" ;;
    esac
}

build_openssl() {  # abi prefix work
    local abi="$1" prefix="$2" work="$3" target
    case "$abi" in arm64-v8a) target=android-arm64 ;; armeabi-v7a) target=android-arm ;; x86_64) target=android-x86_64 ;; esac
    log "$abi: OpenSSL $OPENSSL_VERSION"
    local OPENSSL_TGZ
    OPENSSL_TGZ=$(fetch "https://github.com/openssl/openssl/releases/download/openssl-$OPENSSL_VERSION/openssl-$OPENSSL_VERSION.tar.gz" "$OPENSSL_SHA256")
    tar xzf "$OPENSSL_TGZ" -C "$work"
    (
        cd "$work/openssl-$OPENSSL_VERSION"
        export PATH="$TOOLCHAIN/bin:$PATH"
        # Qt 6.5+ expects OpenSSL 3 Android runtimes with the _3 filename variant,
        # but the variant must be part of OpenSSL's own link step. This is the KDAB/Qt
        # contract: set shlib_variant before Configure and keep symbol-version tags
        # OPENSSL_* rather than OPENSSL_3_*.
        patch -p0 < "$REPO/scripts/android/openssl_3_qt_android.patch" \
            >"$work/openssl-qt-patch.log" 2>&1 || exit 1

        ./Configure "$target" -D__ANDROID_API__=$API shared no-tests no-docs no-apps \
            -Wl,-z,max-page-size=16384 -Wl,-z,common-page-size=16384 \
            --prefix="$prefix" --libdir=lib >"$work/openssl-configure.log" 2>&1 || exit 1
        make -j"$JOBS" SHLIB_VERSION_NUMBER= build_libs >"$work/openssl-build.log" 2>&1 || exit 1
        make SHLIB_VERSION_NUMBER= install_dev >"$work/openssl-install.log" 2>&1 || exit 1
        # Keep the static archives for libtorrent, and give Qt its own runtime
        # libraries instead of resolving Android's incompatible system OpenSSL.
        cp libcrypto_3.so "$prefix/lib/libcrypto_3.so" || exit 1
        cp libssl_3.so "$prefix/lib/libssl_3.so" || exit 1
        bash "$REPO/scripts/android/verify_openssl_runtime_pair.sh" "$prefix/lib" || exit 1
    ) || { tail -40 "$work"/openssl-*.log >&2; die "$abi: OpenSSL failed"; }
}

build_boost() {  # abi prefix work
    local abi="$1" prefix="$2" work="$3" triple arch abiflag address_model=64
    triple=$(abi_triple "$abi")
    case "$abi" in
        arm64-v8a) arch=arm; abiflag=aapcs ;;
        armeabi-v7a) arch=arm; abiflag=aapcs; address_model=32 ;;
        x86_64)    arch=x86; abiflag=sysv ;;
    esac
    log "$abi: Boost $BOOST_VERSION (headers + filesystem)"
    local BOOST_TBZ
    BOOST_TBZ=$(fetch "https://archives.boost.io/release/$BOOST_VERSION/source/boost_${BOOST_VERSION//./_}.tar.bz2" "$BOOST_SHA256")
    tar xjf "$BOOST_TBZ" -C "$work"
    local src="$work/boost_${BOOST_VERSION//./_}"
    (
        cd "$src"
        ./bootstrap.sh --with-toolset=gcc >"$work/boost-bootstrap.log" 2>&1
        cat > "$work/user-config.jam" <<EOF
using clang : android : $TOOLCHAIN/bin/${triple}${API}-clang++ :
    <archiver>$TOOLCHAIN/bin/llvm-ar
    <ranlib>$TOOLCHAIN/bin/llvm-ranlib ;
EOF
        ./b2 -j"$JOBS" -q --user-config="$work/user-config.jam" \
            toolset=clang-android target-os=android architecture="$arch" address-model="$address_model" \
            abi="$abiflag" binary-format=elf \
            link=static runtime-link=shared threading=multi variant=release \
            cxxstd=20 cxxflags="-fPIC" \
            --with-filesystem --with-system \
            --prefix="$prefix" --build-dir="$work/boost-build" \
            install >"$work/boost-build.log" 2>&1
    ) || { tail -40 "$work"/boost-*.log >&2; die "$abi: Boost failed"; }
}

build_libtorrent() {  # abi prefix work
    local abi="$1" prefix="$2" work="$3"
    log "$abi: libtorrent-rasterbar $LIBTORRENT_VERSION"
    local LIBTORRENT_TGZ
    LIBTORRENT_TGZ=$(fetch "https://github.com/arvidn/libtorrent/releases/download/v$LIBTORRENT_VERSION/libtorrent-rasterbar-$LIBTORRENT_VERSION.tar.gz" "$LIBTORRENT_SHA256")
    tar xzf "$LIBTORRENT_TGZ" -C "$work"
    (
        cmake -S "$work/libtorrent-rasterbar-$LIBTORRENT_VERSION" -B "$work/libtorrent-build" -G Ninja \
            -DCMAKE_TOOLCHAIN_FILE="$ANDROID_NDK_ROOT/build/cmake/android.toolchain.cmake" \
            -DANDROID_ABI="$abi" -DANDROID_PLATFORM="android-$API" -DANDROID_STL=c++_shared \
            -DCMAKE_BUILD_TYPE=Release -DCMAKE_CXX_STANDARD=20 -DCMAKE_CXX_STANDARD_REQUIRED=ON \
            -DCMAKE_POSITION_INDEPENDENT_CODE=ON \
            -DBUILD_SHARED_LIBS=OFF -Dbuild_tests=OFF -Dbuild_examples=OFF -Dbuild_tools=OFF \
            -Dpython-bindings=OFF -Dwebtorrent=OFF -Ddeprecated-functions=ON \
            -DCMAKE_INSTALL_PREFIX="$prefix" -DCMAKE_PREFIX_PATH="$components/openssl;$components/boost" \
            -DCMAKE_FIND_ROOT_PATH="$components/openssl;$components/boost" \
            -DOPENSSL_ROOT_DIR="$components/openssl" -DOPENSSL_USE_STATIC_LIBS=ON \
            -DBoost_ROOT="$components/boost" \
            >"$work/libtorrent-configure.log" 2>&1 || exit 1
        cmake --build "$work/libtorrent-build" --parallel "$JOBS" >"$work/libtorrent-build.log" 2>&1 || exit 1
        cmake --install "$work/libtorrent-build" >"$work/libtorrent-install.log" 2>&1
    ) || { grep -iE 'error|fatal' "$work"/libtorrent-*.log | head -40 >&2; die "$abi: libtorrent failed"; }
}

# Include the recipe as well as the source pin. A change to either input
# library invalidates the consumer, never the other input library.
fingerprint() { printf '%s\0' "$@" | sha256sum | cut -d' ' -f1; }

component_keys() {
    local base="android-v2-$1-ndk$NDK_VERSION-api$API"
    local patch
    patch=$(sha256sum < "$REPO/scripts/android/openssl_3_qt_android.patch")
    openssl_key="$base-openssl-$(fingerprint "$OPENSSL_VERSION" "$OPENSSL_SHA256" "$patch" "$(declare -f build_openssl)")"
    boost_key="$base-boost-$(fingerprint "$BOOST_VERSION" "$BOOST_SHA256" "$(declare -f abi_triple build_boost)")"
    libtorrent_key="$base-libtorrent-$(fingerprint "$LIBTORRENT_VERSION" "$LIBTORRENT_SHA256" "$openssl_key" "$boost_key" "$(declare -f build_libtorrent)")"
}

ensure_component() {
    local name="$1" key="$2" folder="$components/$1" work file
    shift 2
    local valid=true
    for file in "$@"; do
        [[ -s "$folder/$file" ]] || valid=false
        [[ -s "$prefix/$file" ]] || assemble=true
    done
    if [[ "$valid" == true && -f "$folder/.stamp" && "$(<"$folder/.stamp")" == "$key" ]]; then
        log "$abi: reuse $name"
        return
    fi
    assemble=true
    work=$(mktemp -d "${TMPDIR:-/tmp}/colosseum-android-$name-$abi.XXXXXX")
    rm -rf -- "$folder"
    mkdir -p "$folder"
    "build_$name" "$abi" "$folder" "$work"
    for file in "$@"; do
        [[ -s "$folder/$file" ]] || die "$abi: missing $folder/$file"
    done
    rm -rf -- "$work"
    printf '%s\n' "$key" > "$folder/.stamp"
}

if [[ "${1:-}" == --cache-keys ]]; then
    abi_triple "$2" >/dev/null
    component_keys "$2"
    printf 'openssl=%s\nboost=%s\nlibtorrent=%s\n' "$openssl_key" "$boost_key" "$libtorrent_key"
    exit 0
fi

for abi in "${ABIS[@]}"; do
    abi_triple "$abi" >/dev/null
    component_keys "$abi"
    components="$OUT/components/$abi"
    prefix="$OUT/$abi"
    assemble=false
    ensure_component openssl "$openssl_key" include/openssl/ssl.h lib/libssl.a lib/libcrypto.a lib/libssl_3.so lib/libcrypto_3.so
    ensure_component boost "$boost_key" include/boost/version.hpp lib/libboost_filesystem.a
    ensure_component libtorrent "$libtorrent_key" include/libtorrent/version.hpp lib/libtorrent-rasterbar.a \
        lib/cmake/LibtorrentRasterbar/LibtorrentRasterbarConfig.cmake

    # Preserve the single prefix consumed by Qt and build_apk.sh. Never mix
    # stale headers from a previous install with newly restored archives.
    stamp="$prefix/.colosseum-deps-stamp"
    if [[ "$assemble" == false && -f "$stamp" && "$(<"$stamp")" == "$libtorrent_key" ]]; then
        log "$abi: up to date ($prefix)"
        continue
    fi
    stage=$(mktemp -d "$OUT/.assemble-$abi.XXXXXX")
    for name in openssl boost libtorrent; do
        cp -a "$components/$name/." "$stage/"
    done
    rm -f "$stage/.stamp"
    bash "$REPO/scripts/android/verify_openssl_runtime_pair.sh" "$stage/lib"
    printf '%s\n' "$libtorrent_key" > "$stage/.colosseum-deps-stamp"
    rm -rf -- "$prefix"
    mv "$stage" "$prefix"
    log "$abi: done ($prefix)"
done
