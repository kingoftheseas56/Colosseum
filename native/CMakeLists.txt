cmake_minimum_required(VERSION 3.16)
# C = the vendored third_party/miniz/miniz.c (gunzip for the Jikan Accept-Encoding workaround).
# RC = compile the Windows .rc that carries the app/exe icon. Windows-only: enabled below via
# enable_language(RC) once WIN32 is known, instead of unconditionally in the base project()
# declaration (arc-17 Linux port, first configure pass).
project(colosseum VERSION 1.9.1 LANGUAGES C CXX)
set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
if(WIN32)
    enable_language(RC)
endif()

# Arc 81: build the same pure Qt Core library/tests without the desktop engine stack.
option(COLOSSEUM_STREAM_PICKER_TESTS_ONLY "Configure only the source-picker library and tests" OFF)
if(COLOSSEUM_STREAM_PICKER_TESTS_ONLY)
    find_package(Qt6 REQUIRED COMPONENTS Core)
    include(CTest)
    add_subdirectory(stream)
    if(BUILD_TESTING)
        add_subdirectory("${CMAKE_CURRENT_SOURCE_DIR}/../tests/stream" stream-tests)
    endif()
    return()
endif()

option(COLOSSEUM_NUVIO_ANDROID "Enable the private Android Nuvio plugin service" ON)
option(COLOSSEUM_NUVIO_ANDROID_PROOF "Enable the emulator-only Nuvio fault/proof harness" OFF)
if(COLOSSEUM_NUVIO_ANDROID_PROOF AND (NOT ANDROID OR NOT COLOSSEUM_NUVIO_ANDROID))
    message(FATAL_ERROR "Nuvio Android proof requires the Android plugin service")
endif()

option(COLOSSEUM_UPDATE_TESTING
    "Use the test-only update public key for isolated fixture builds"
    OFF)
set(COLOSSEUM_UPDATE_TEST_FEED_URL "" CACHE STRING "HTTPS stable JSON URL for updater fixture builds")
if(COLOSSEUM_UPDATE_TEST_FEED_URL AND (NOT COLOSSEUM_UPDATE_TESTING
   OR NOT COLOSSEUM_UPDATE_TEST_FEED_URL MATCHES "^https://[A-Za-z0-9.-]+(:[0-9]+)?/[A-Za-z0-9._/-]+$"))
    message(FATAL_ERROR "An HTTPS update test feed requires COLOSSEUM_UPDATE_TESTING")
endif()

# Minimal focused-test project for the opt-in Android Nuvio playback backend:
# returns before every unrelated desktop dependency while still compiling the
# PRODUCTION adapter sources (shared list in cmake/NuvioBackendTests.cmake).
option(COLOSSEUM_NUVIO_BACKEND_TESTS_ONLY
    "Configure only the focused Nuvio stream backend tests and stop"
    OFF)
if(COLOSSEUM_NUVIO_BACKEND_TESTS_ONLY)
    find_package(Qt6 REQUIRED COMPONENTS Core Test)
    set(CMAKE_AUTOMOC ON)
    include(CTest)
    set(COLOSSEUM_NATIVE_DIR "${CMAKE_CURRENT_SOURCE_DIR}")
    include("${CMAKE_CURRENT_SOURCE_DIR}/cmake/NuvioBackendTests.cmake")
    colosseum_add_nuvio_backend_tests()
    include("${CMAKE_CURRENT_SOURCE_DIR}/cmake/AndroidIntegrationTests.cmake")
    colosseum_add_android_integration_tests()
    return()
endif()

include("${CMAKE_CURRENT_SOURCE_DIR}/cmake/NuvioBackend.cmake")
include("${CMAKE_CURRENT_SOURCE_DIR}/cmake/ColosseumLexbor.cmake")

# Legacy local-only qualification switch. Shipping uses one standard,
# accounts-capable edition with optional local use; this must remain OFF.
# ON: account sign-in,
# registration and account-sync entry points are hidden, no account-service
# traffic can be constructed (the endpoint resolves to nothing, remembered
# sessions are never restored), and startup settles straight into the
# local-only profile. AccountRuntime and every local store it owns stay
# intact for isolated regression fixtures; application identity (name/org/
# version) is unchanged so existing local profiles carry over untouched.
option(COLOSSEUM_NO_ACCOUNT_EDITION
    "Build the no-account edition: account features hidden and inert, local-only profiles only"
    OFF)
# This is an availability gate, not source removal. Keep Vinyl available in
# ordinary development builds; the 1.1.10 shipping configurations set it OFF.
option(COLOSSEUM_VINYL_IN_APP
    "Enable the Vinyl world in the application"
    ON)
option(COLOSSEUM_FERIA_IN_APP
    "Enable the Feria world in the application"
    ON)
# General configurations opt into semantic catalogue delivery through
# -DCOLOSSEUM_CONTENT_API_URL. The named Android QA package uses the same
# production origin as the release recipes when its cache is empty.

set(COLOSSEUM_CONTENT_API_URL "" CACHE STRING
    "Qualified HTTPS semantic catalogue endpoint; empty disables remote enrichment")
option(COLOSSEUM_ENABLE_VINYL_QUALIFICATION
    "Restrict Vinyl to an environment opt-in in non-shipping qualification builds" OFF)
option(COLOSSEUM_ENABLE_VINYL_TEST_FIXTURES
    "Enable isolated synthetic Vinyl lifecycle fixtures; never production default" OFF)

option(COLOSSEUM_ENABLE_COLLECTIONS_TEST_FIXTURES
    "Enable isolated synthetic Collections profile checks; never production default" OFF)

option(COLOSSEUM_RATINGS_REVIEWS_TESTING
    "Enable the isolated Arc 49 Ratings & Reviews joined fixture"
    OFF)

# Optional build-time override. AccountServiceEndpoint reads the environment
# first, then this define, then the app-owned production endpoint. This keeps
# local/test routing explicit without making ordinary launches depend on an
# inherited process environment.
set(COLOSSEUM_ACCOUNT_SERVICE_URL "" CACHE STRING
    "Optional account service base URL compiled into this build; empty uses the app-owned production endpoint")

# SIMKL AUTH V2 uses a public client identifier for desktop/device clients.
# It is safe to ship, but the provider remains fail-closed when this value is
# absent so an unregistered build can never present a false Connect action.
# The default is Colosseum's own public SIMKL client ID; set it to "" to build
# without SIMKL.
set(COLOSSEUM_SIMKL_CLIENT_ID "eb9f0eeabf3c5a9cbca24b9b7d479ffb34d365a0e2dcc245878761a7578ab35d" CACHE STRING
    "Public SIMKL AUTH V2 client_id for Colosseum; empty keeps SIMKL unavailable")

# MyAnimeList desktop OAuth. Prefer an app registration with no client secret.
# A confidential client must use COLOSSEUM_MAL_TOKEN_BROKER_URL; never compile
# a MAL client_secret into Colosseum.
# The defaults are Colosseum's own secretless ("other" type) MAL registration:
# a public identifier that is meant to ship. Set both to "" to build without MAL.
set(COLOSSEUM_MAL_CLIENT_ID "6bd232aab8b5ff253b75b32332a6d6d2" CACHE STRING
    "Public MyAnimeList client_id; empty keeps MAL unavailable")
set(COLOSSEUM_MAL_REDIRECT_URI "http://127.0.0.1:38191/oauth/mal/callback" CACHE STRING
    "Registered fixed loopback redirect URI")
set(COLOSSEUM_MAL_TOKEN_BROKER_URL "" CACHE STRING
    "Optional HTTPS Colosseum-owned confidential-client token broker")

# AniList desktop sign-in uses the no-secret implicit grant: the app never holds
# a client secret and never compiles one in. Set both to "" to build without
# AniList.
set(COLOSSEUM_ANILIST_CLIENT_ID "55437" CACHE STRING
    "Public AniList client id; empty keeps AniList unavailable")
set(COLOSSEUM_ANILIST_REDIRECT_URI "http://127.0.0.1:47823/anilist/callback" CACHE STRING
    "Registered fixed loopback redirect URI")

# Trakt device OAuth requires Colosseum's own public registration and HTTPS
# broker; confidential provider credentials remain on the broker.
# The defaults are Colosseum's own public Trakt client ID and its hosted token
# broker; both are meant to ship. Set both to "" to build without direct Trakt.
set(COLOSSEUM_TRAKT_CLIENT_ID "AZQUUtagNQxy1B1TmvY2Qo3FjxqR31iYLwIxi0OORyo" CACHE STRING
    "Public Trakt client_id; empty keeps direct Trakt unavailable")
set(COLOSSEUM_TRAKT_TOKEN_BROKER_URL "https://colosseum-tj1t.onrender.com" CACHE STRING
    "HTTPS Colosseum-owned Trakt token broker; empty keeps direct Trakt unavailable")

set(CMAKE_AUTOMOC ON)
set(CMAKE_AUTORCC ON)   # compile app_resources.qrc (embeds the .ico for setWindowIcon)
set(CMAKE_EXPORT_COMPILE_COMMANDS ON)

option(COLOSSEUM_NO_COMPILER_CACHE
    "Disable automatic compiler-cache launcher discovery"
    OFF)
if(NOT COLOSSEUM_NO_COMPILER_CACHE)
    find_program(SCCACHE_PROGRAM NAMES sccache)
    if(SCCACHE_PROGRAM AND EXISTS "${SCCACHE_PROGRAM}")
        set(CMAKE_C_COMPILER_LAUNCHER "${SCCACHE_PROGRAM}")
        set(CMAKE_CXX_COMPILER_LAUNCHER "${SCCACHE_PROGRAM}")
        message(STATUS "Compiler cache: sccache (${SCCACHE_PROGRAM})")
        # sccache runs every cl.exe as its own short-lived process, so the mspdbsrv
        # coordination behind /FS breaks and parallel compiles collide writing the one
        # vc140.pdb that /Zi emits (fatal error C1041). Embed debug info in each object
        # with /Z7 instead: there is no shared PDB to contend for, and sccache can only
        # cache debug-info builds when the info lives in the object (a /Zi compile is
        # uncacheable). Release has no /Zi, so this only touches Debug/RelWithDebInfo.
        if(MSVC)
            foreach(_dbg_flags
                    CMAKE_C_FLAGS_DEBUG CMAKE_C_FLAGS_RELWITHDEBINFO
                    CMAKE_CXX_FLAGS_DEBUG CMAKE_CXX_FLAGS_RELWITHDEBINFO)
                if(${_dbg_flags} MATCHES "/Z[iI]")
                    string(REGEX REPLACE "/Z[iI]" "/Z7" ${_dbg_flags} "${${_dbg_flags}}")
                endif()
            endforeach()
        endif()
    else()
        message(STATUS "Compiler cache: sccache not found; building without compiler cache")
    endif()
else()
    message(STATUS "Compiler cache: disabled by COLOSSEUM_NO_COMPILER_CACHE=ON")
endif()

find_package(Qt6 REQUIRED COMPONENTS Quick Network Qml Gui Sql WebSockets Concurrent)
add_subdirectory(stream)
option(COLOSSEUM_DEVELOPER_EDITION "Build the separate Windows Developer Edition" ${WIN32})
add_subdirectory(account/credentials)
add_subdirectory(homeserver)
if(NOT ANDROID)
    find_package(Qt6 REQUIRED COMPONENTS WebEngineQuick WebChannel)
endif()
# Cover-delivery fixture does not add Qt Test to the product requirements.
find_package(Qt6 QUIET COMPONENTS Test)

if(NOT ANDROID)
# --- video player: KDE mpvqt (libmpv-in-QtQuick) + libmpv ---
# Consumes the PROVEN feasibility build (don't rebuild — see kindled-reel recap).
# Toolchain-aware: MSVC (Qt WebEngine path, homeward-foundry) consumes the msvc
# MpvQt build + mpv.lib; MinGW the original build + libmpv.dll.a. Same source tree
# builds under either kit. Override MPVQT_PREFIX on the command line to vendor later.
if(WIN32)
    if(MSVC)
        set(_MPVQT_DEFAULT "C:/tools/mpvqt-feasibility/mpvqt-msvc-install")
        set(_LIBMPV_IMPLIB "mpv.lib")
    else()
        set(_MPVQT_DEFAULT "C:/tools/mpvqt-feasibility/mpvqt-install")
        set(_LIBMPV_IMPLIB "libmpv.dll.a")
    endif()
    set(MPVQT_PREFIX  "${_MPVQT_DEFAULT}" CACHE PATH "MpvQt install prefix")
    set(LIBMPV_PREFIX "C:/tools/mpvqt-feasibility/libmpv-prefix" CACHE PATH "libmpv dev prefix")
    list(PREPEND CMAKE_PREFIX_PATH "${MPVQT_PREFIX}")
    # Pre-seed libmpv so MpvQt's bundled FindLibmpv (pkg-config based) succeeds on Windows.
    set(Libmpv_INCLUDE_DIRS "${LIBMPV_PREFIX}/include" CACHE PATH "" FORCE)
    set(Libmpv_LIBRARIES    "${LIBMPV_PREFIX}/lib/${_LIBMPV_IMPLIB}" CACHE FILEPATH "" FORCE)
else()
    # Linux (arc-17 WSL-first build): no libmpvqt-dev apt candidate, so MpvQt is source-built
    # into a controlled prefix (see Preflight-Architect/arcs/17-linux-build/guides/WSL-FIRST-BUILD.md).
    # Default matches that guide's prefix; override MPVQT_PREFIX on the command line if vendored
    # elsewhere. Ubuntu's libmpv-dev provides real pkg-config metadata, so no Libmpv_* pre-seed
    # is needed here — MpvQt's bundled FindLibmpv.cmake resolves it directly via pkg-config.
    set(MPVQT_PREFIX "$ENV{HOME}/.local/colosseum-deps" CACHE PATH "MpvQt install prefix (Linux)")
    if(MPVQT_PREFIX)
        list(PREPEND CMAKE_PREFIX_PATH "${MPVQT_PREFIX}")
    endif()
endif()
find_package(MpvQt REQUIRED)
if(NOT WIN32 AND (NOT Libmpv_LIBRARIES OR NOT Libmpv_INCLUDE_DIRS))
    # MpvQt's own FindLibmpv already populated these when it found libmpv-dev; fall back to a
    # direct pkg-config probe only if that didn't happen, so MediaAdmissionProbe.cpp's raw
    # <mpv/client.h> include/link (below) still resolves.
    find_package(PkgConfig REQUIRED)
    pkg_check_modules(Libmpv REQUIRED IMPORTED_TARGET mpv)
    set(Libmpv_LIBRARIES PkgConfig::Libmpv)
endif()

# MpvQt's FindLibmpv discovers <client.h> inside include/mpv, while our raw
# libmpv consumers include <mpv/client.h>. Keep both include forms usable when
# libmpv lives outside the compiler's default system include directory.
foreach(_libmpv_include IN LISTS Libmpv_INCLUDE_DIRS)
    if(EXISTS "${_libmpv_include}/client.h" AND NOT EXISTS "${_libmpv_include}/mpv/client.h")
        get_filename_component(_libmpv_include_parent "${_libmpv_include}" DIRECTORY)
        list(APPEND Libmpv_INCLUDE_DIRS "${_libmpv_include_parent}")
    endif()
endforeach()

# ── libtorrent-rasterbar (tankorent engine core) ─────────────────────────────
# Ported from TB2 CMakeLists.txt (TANKORENT_DOWNLOAD_FLOW_FIX lineage):
# find_package CONFIG first, hardcoded C:/tools fallback second. Wrapped in an
# INTERFACE target so the app and the engine harnesses share ONE definition.
# Colosseum adaptation (justified): missing libtorrent is FATAL here, not a
# soft-disable — Colosseum has no stub lane; the engine is a commissioned organ
# (spec 2026-07-13) and a silent stub would violate source-honesty doctrine.
endif()

add_library(colosseum_libtorrent INTERFACE)
find_package(LibtorrentRasterbar CONFIG QUIET)
if(ANDROID)
    # Boost 1.90's system library is header-only; b2 need not install a component package.
    find_package(Boost CONFIG QUIET COMPONENTS filesystem OPTIONAL_COMPONENTS system)
else()
    find_package(Boost CONFIG QUIET COMPONENTS system filesystem)
endif()
find_package(OpenSSL QUIET)
# libtorrent may already have loaded OpenSSL's config package. Its exported targets
# remain authoritative if a later FindOpenSSL module reports a different FOUND flag.
if(LibtorrentRasterbar_FOUND AND Boost_FOUND AND TARGET OpenSSL::SSL AND TARGET OpenSSL::Crypto)
    message(STATUS "libtorrent + Boost + OpenSSL found via find_package")
    target_link_libraries(colosseum_libtorrent INTERFACE
        LibtorrentRasterbar::torrent-rasterbar Boost::filesystem
        OpenSSL::SSL OpenSSL::Crypto)
    if(TARGET Boost::system)
        # Boost::system is a real compiled-library target on the Windows Boost 1.84 install this
        # project was built against. Ubuntu 26.04 packages Boost 1.90, where boost_system has been
        # header-only (no compiled library, no CMake component target) since ~1.85; guard instead
        # of hard-requiring the target so the Linux configure does not fail on an artifact that
        # version no longer ships (arc-17 Linux port, first-configure discovery).
        target_link_libraries(colosseum_libtorrent INTERFACE Boost::system)
    endif()
    if(WIN32)
        # WinSock/crypto system libs and the Windows-targeted _WIN32_WINNT/BOOST_ALL_NO_LIB
        # defines are Windows-only; Linux's apt libtorrent-rasterbar-dev/libboost-all-dev/
        # libssl-dev need neither (arc-17 Linux port).
        target_compile_definitions(colosseum_libtorrent INTERFACE
            HAS_LIBTORRENT=1 TORRENT_USE_OPENSSL BOOST_ALL_NO_LIB _WIN32_WINNT=0x0A00)
        target_link_libraries(colosseum_libtorrent INTERFACE
            ws2_32 mswsock crypt32 iphlpapi bcrypt)
    else()
        target_compile_definitions(colosseum_libtorrent INTERFACE
            HAS_LIBTORRENT=1 TORRENT_USE_OPENSSL)
    endif()
elseif(WIN32)
    set(LIBTORRENT_ROOT "C:/tools/libtorrent-2.1.3-msvc" CACHE PATH "libtorrent MSVC install")
    # find_path/find_library cache absolute paths independently of the prefix.
    if(DEFINED COLOSSEUM_LAST_LT_ROOT AND NOT COLOSSEUM_LAST_LT_ROOT STREQUAL LIBTORRENT_ROOT)
        unset(LIBTORRENT_INCLUDE_DIR CACHE)
        unset(LIBTORRENT_LIBRARY CACHE)
    endif()
    set(COLOSSEUM_LAST_LT_ROOT "${LIBTORRENT_ROOT}" CACHE INTERNAL "Last MSVC libtorrent prefix")
    # The prebuilt library and the Boost headers must be the same Boost release.
    # Boost.Asio is header-only, so its inline code is compiled into both the
    # library and the app and the linker keeps one copy: with 1.84 headers
    # against the library's 1.90 build, an io_context laid out by one was
    # destroyed by the other and the app faulted in ~execution_context at exit.
    set(COLOSSEUM_LIBTORRENT_BOOST "1_90")
    # A build directory configured before this check still names the old default.
    if(BOOST_ROOT STREQUAL "C:/tools/boost-1.84.0")
        unset(BOOST_ROOT CACHE)
        unset(BOOST_INCLUDE_DIR CACHE)
    endif()
    set(BOOST_ROOT "C:/tools/boost-1.90.0" CACHE PATH "Boost headers matching the prebuilt libtorrent")
    set(OPENSSL_MSVC_ROOT "C:/tools/openssl-msvc" CACHE PATH "OpenSSL MSVC install")
    find_path(LIBTORRENT_INCLUDE_DIR libtorrent/session.hpp HINTS "${LIBTORRENT_ROOT}/include")
    find_library(LIBTORRENT_LIBRARY torrent-rasterbar HINTS "${LIBTORRENT_ROOT}/lib")
    find_path(BOOST_INCLUDE_DIR boost/version.hpp HINTS "${BOOST_ROOT}")
    if(BOOST_INCLUDE_DIR)
        file(STRINGS "${BOOST_INCLUDE_DIR}/boost/version.hpp" _colosseum_boost_version
             REGEX "define BOOST_LIB_VERSION")
        if(NOT _colosseum_boost_version MATCHES "\"${COLOSSEUM_LIBTORRENT_BOOST}\"")
            message(FATAL_ERROR "Boost headers at ${BOOST_INCLUDE_DIR} are not the ${COLOSSEUM_LIBTORRENT_BOOST} release the prebuilt libtorrent was built with (${_colosseum_boost_version}). Point BOOST_ROOT at the matching headers and clear BOOST_INCLUDE_DIR.")
        endif()
    endif()
    if(LIBTORRENT_INCLUDE_DIR AND LIBTORRENT_LIBRARY AND BOOST_INCLUDE_DIR)
        message(STATUS "libtorrent found via C:/tools fallback: ${LIBTORRENT_LIBRARY}")
        # Header-only Boost installations may lack BoostConfig.cmake. Read
        # the static build's ABI switches even on this manual link path.
        set(_lt_defines TORRENT_USE_OPENSSL BOOST_ALL_NO_LIB _WIN32_WINNT=0x0A00)
        get_filename_component(_lt_libdir "${LIBTORRENT_LIBRARY}" DIRECTORY)
        set(_lt_targets "${_lt_libdir}/cmake/LibtorrentRasterbar/LibtorrentRasterbarTargets.cmake")
        if(EXISTS "${_lt_targets}" AND NOT TARGET LibtorrentRasterbar::torrent-rasterbar)
            include("${_lt_targets}")
            get_target_property(_lt_exported LibtorrentRasterbar::torrent-rasterbar INTERFACE_COMPILE_DEFINITIONS)
            list(FILTER _lt_exported INCLUDE REGEX "^(BOOST_|TORRENT_)")
            list(APPEND _lt_defines ${_lt_exported})
            list(REMOVE_DUPLICATES _lt_defines)
        endif()
        target_include_directories(colosseum_libtorrent INTERFACE
            "${LIBTORRENT_INCLUDE_DIR}" "${BOOST_INCLUDE_DIR}" "${OPENSSL_MSVC_ROOT}/include")
        target_compile_definitions(colosseum_libtorrent INTERFACE HAS_LIBTORRENT=1 ${_lt_defines})
        target_link_libraries(colosseum_libtorrent INTERFACE
            "${LIBTORRENT_LIBRARY}"
            "${OPENSSL_MSVC_ROOT}/lib/libssl.lib"
            "${OPENSSL_MSVC_ROOT}/lib/libcrypto.lib"
            ws2_32 mswsock crypt32 iphlpapi bcrypt)
        # Header-only Asio symbols can override those in the static library.
        # A mismatched Boost build may link successfully and crash on shutdown.
        set(_colosseum_abi_includes
            "${LIBTORRENT_INCLUDE_DIR}" "${BOOST_INCLUDE_DIR}" "${OPENSSL_MSVC_ROOT}/include")
        set(_colosseum_abi_libraries
            "${LIBTORRENT_LIBRARY}"
            "${OPENSSL_MSVC_ROOT}/lib/libssl.lib" "${OPENSSL_MSVC_ROOT}/lib/libcrypto.lib"
            ws2_32 mswsock crypt32 iphlpapi bcrypt user32 advapi32)
        include("${CMAKE_CURRENT_SOURCE_DIR}/cmake/CheckLibtorrentAbi.cmake")
    else()
        message(FATAL_ERROR "libtorrent not found via find_package or ${LIBTORRENT_ROOT}. Set LIBTORRENT_ROOT to the MSVC installation.")
    endif()
elseif(ANDROID)
    message(FATAL_ERROR
        "libtorrent + Boost + OpenSSL NOT found for Android. Provide Android-ABI CMake packages "
        "through CMAKE_PREFIX_PATH; Colosseum keeps TorrentEngine and the Aqueduct-ready core in the Android build. "
        "Found: libtorrent=${LibtorrentRasterbar_FOUND}, Boost=${Boost_FOUND}, OpenSSL=${OpenSSL_FOUND}.")
else()
    # Linux: no C:/tools fallback exists off Windows. apt's libtorrent-rasterbar-dev/
    # libboost-all-dev/libssl-dev should satisfy find_package above; a failure here is a
    # genuine missing-dependency on this machine, not a build-system gap (arc-17 Linux port).
    message(FATAL_ERROR "libtorrent + Boost + OpenSSL NOT found via find_package on this platform — install libtorrent-rasterbar-dev, libboost-all-dev and libssl-dev (see guides/WSL-FIRST-BUILD.md).")
endif()

add_library(colosseum_update_crypto INTERFACE)
if(TARGET OpenSSL::Crypto)
    target_link_libraries(colosseum_update_crypto INTERFACE OpenSSL::Crypto)
elseif(OPENSSL_MSVC_ROOT AND EXISTS "${OPENSSL_MSVC_ROOT}/include" AND
       EXISTS "${OPENSSL_MSVC_ROOT}/lib/libcrypto.lib")
    target_include_directories(colosseum_update_crypto INTERFACE "${OPENSSL_MSVC_ROOT}/include")
    target_link_libraries(colosseum_update_crypto INTERFACE
        "${OPENSSL_MSVC_ROOT}/lib/libcrypto.lib" ws2_32 crypt32)
else()
    message(FATAL_ERROR "OpenSSL crypto is required for Colosseum update manifest verification")
endif()

set(COLOSSEUM_THEATRE_ACCOUNT_SOURCES
    "${CMAKE_CURRENT_SOURCE_DIR}/account/AccountRuntimeTheatreAccounts.cpp"
    "${CMAKE_CURRENT_SOURCE_DIR}/account/NuvioAccount.cpp"
    "${CMAKE_CURRENT_SOURCE_DIR}/account/NuvioAccount.h"
    "${CMAKE_CURRENT_SOURCE_DIR}/account/NuvioApi.cpp"
    "${CMAKE_CURRENT_SOURCE_DIR}/account/NuvioApi.h"
    "${CMAKE_CURRENT_SOURCE_DIR}/account/NuvioNextUp.cpp"
    "${CMAKE_CURRENT_SOURCE_DIR}/account/NuvioNextUp.h"
    "${CMAKE_CURRENT_SOURCE_DIR}/account/NuvioTheatreData.cpp"
    "${CMAKE_CURRENT_SOURCE_DIR}/account/NuvioTheatreData.h"
    "${CMAKE_CURRENT_SOURCE_DIR}/account/TheatreAccountImport.cpp"
    "${CMAKE_CURRENT_SOURCE_DIR}/account/TheatreAccountImport.h")

set(COLOSSEUM_AUDIOBOOK_DOWNLOAD_SOURCES
    engine/AudiobookDownloader.cpp
    engine/AudiobookDownloader.h
    engine/BiblioMatching.cpp
    engine/BiblioMatching.h
    engine/AudiobookRecordingMatch.cpp
    engine/AudiobookRecordingMatch.h
    engine/AudiobookTorrentTransport.cpp
    engine/AudiobookTorrentTransport.h
    engine/AudiobookTorrentEngineAdapter.h)

qt_add_executable(colosseum
    feedback/FeedbackRequestService.cpp
    feedback/FeedbackRequestService.h
    ${COLOSSEUM_THEATRE_ACCOUNT_SOURCES}
    engine/TankoyomiSeriesMatcher.cpp
    engine/TankoyomiSeriesMatcher.h
    engine/TankoyomiNetworkPolicy.cpp
    engine/TankoyomiNetworkPolicy.h
    main.cpp
    bootstrap/InstanceLock.cpp
    bootstrap/InstanceLock.h
    # Bundle 8C account + cloud-sync runtime (adopted 2026-08-16)
    account/AccountAttachmentCoordinator.cpp
    account/AccountAttachmentReceipt.cpp
    account/AccountBootstrapStore.cpp
    account/AccountClient.cpp
    account/AccountController.cpp
    account/AccountLifecycleCoordinator.cpp
    account/AccountDeviceIdentity.cpp
    account/AccountCredentialStoreFactory.cpp
    account/AccountHttpTransport.cpp
    account/AccountRecoveryKeyPresenter.cpp
    account/AccountRuntime.cpp
    account/AccountRuntimeDownloads.cpp
    account/AccountServiceEndpoint.cpp
    # Slice D1: native ActivityProjector (JS-oracle golden parity port).
    account/ActivityProjector.cpp
    # Slice D2: profile-owned SQLite ActivityStore (durable ledger writer).
    account/ActivityStore.cpp
    account/ActivitySyncAdapter.cpp
    # Slice D3: transient ActivityPlaybackTracker (not QML-registered this slice).
    account/ActivityPlaybackTracker.cpp
    account/CollectionSyncAdapter.cpp
    account/DownloadIntentStore.cpp
    account/DownloadIntentSyncAdapter.cpp
    account/CoreStateSyncProjection.cpp
    account/FirstAccountProfileCoordinator.cpp
    account/HistoryStore.cpp
    account/HistorySyncAdapter.cpp
    account/LegacyPersonalStateStorage.cpp
    account/RatingsReviewsStore.cpp
    account/RatingsReviewsSyncAdapter.cpp
    account/RatingsReviewsController.cpp
    account/RatingsReviewsDelivery.cpp
    account/RatingsReviewsDeliveryOutbox.cpp
    account/RatingsReviewsDeliveryReceiptStore.cpp
    account/RatingsReviewsDeliveryTypes.cpp
    account/RatingsReviewsProviderMappingStore.cpp
    engine/ColosseumTitleIdentityRegistry.cpp
    engine/RatingsReviewsProviderReadProjection.cpp
    account/ProfileAdoption.cpp
    account/ProfileContext.cpp
    account/ProfilePaths.cpp
    account/ProfilePreferencesStore.cpp
    account/RatingsReviewsConversionMap.cpp
    account/RatingsReviewsConversionSyncAdapter.cpp
    account/ProfilePreferencesSyncAdapter.cpp
    account/StremioLinkSyncAdapter.cpp
    NamedCollectionsStore.cpp
    NamedCollectionsStore.h
    account/ProfileStoreRuntime.cpp
    account/ConsumptionHistoryBridge.cpp
    account/ProgressSyncAdapter.cpp
    account/WatchStateSyncAdapter.cpp
    account/SharedPcProfileCoordinator.cpp
    account/SyncAdapterRegistry.cpp
    account/SyncEngine.cpp
    account/SyncHybridClock.cpp
    account/SyncOwnershipInventory.cpp
    account/SyncPayloadFirewall.cpp
    account/SyncProtocol.cpp
    account/SyncStateStore.cpp
    account/TankobanReaderPreferencesCodec.cpp
    account/TankobanReaderPreferencesSyncAdapter.cpp
    trackers/TrackerTypes.cpp
    trackers/TrackerConnectionStore.cpp
    trackers/TrackerConnectionService.cpp
    trackers/TrackerRuntime.cpp
    trackers/TrackerLifecycleCoordinator.cpp
    trackers/TrackerCredentialVault.cpp
    trackers/SimklAuth.cpp
    trackers/SimklHttpTransport.cpp
    trackers/SimklConnectionController.cpp
    trackers/SimklApiClient.cpp
    trackers/SimklSyncRuntime.cpp
    trackers/MalProtocol.cpp
    trackers/MalLoopbackServer.cpp
    trackers/MalHttpTransport.cpp
    trackers/MalApiClient.cpp
    trackers/MalListStateStore.cpp
    trackers/MalConnectionController.cpp
    trackers/MalSyncRuntime.cpp
    trackers/AniListProtocol.cpp
    trackers/AniListHttpTransport.cpp
    trackers/AniListApiClient.cpp
    trackers/AniListLoopbackServer.cpp
    trackers/AniListConnectionController.cpp
    trackers/AniListSyncRuntime.cpp
    trackers/TraktAuth.cpp
    trackers/TraktCodec.cpp
    trackers/TraktHttpTransport.cpp
    trackers/TraktApiClient.cpp
    trackers/TraktConnectionController.cpp
    trackers/TraktSyncRuntime.cpp
    trackers/TrackerConnectionRouter.cpp
    trackers/TrackerMappingStore.cpp
    trackers/TrackerHistoryEvidenceStore.cpp
    trackers/TrackerImportStore.cpp
    trackers/TrackerProgressImportOwner.cpp
    trackers/TrackerDeliveryStore.cpp
    trackers/TrackerScrobbleStore.cpp
    trackers/TrackerScrobbleRuntime.cpp
    trackers/TrackerCanonicalDeliverySource.cpp
    trackers/TrackerDeliveryRuntime.cpp
    trackers/TrackerSyncSettingsStore.cpp
    trackers/TrackerSyncCenterModel.cpp
    stremio/StremioCodec.cpp
    stremio/StremioTheatreImporter.cpp
    stremio/StremioState.cpp
    stremio/StremioSync.cpp
    account/AccountAttachmentReceipt.h
    account/AccountAttachmentCoordinator.h
    account/AccountBootstrapStore.h
    account/AccountClient.h
    account/AccountController.h
    account/AccountLifecycleCoordinator.h
    account/AccountCredentialStore.h
    account/AccountDeviceIdentity.h
    account/AccountCredentialStoreFactory.h
    account/AccountHttpTransport.h
    account/AccountOneTimeSecretSink.h
    account/AccountProfileCoordinator.h
    account/AccountRecoveryKeyPresenter.h
    account/AccountRuntime.h
    account/AccountSensitiveClipboard.h
    account/AccountServiceEndpoint.h
    account/AccountTransport.h
    # Slice D2: profile-owned SQLite ActivityStore (Q_OBJECT — moc needs the header listed).
    account/ActivityStore.h
    account/ActivitySyncAdapter.h
    # Slice D3: transient ActivityPlaybackTracker (Q_OBJECT — moc needs the header listed).
    account/ActivityPlaybackTracker.h
    account/CollectionSyncAdapter.h
    account/DownloadIntentStore.h
    account/DownloadIntentSyncAdapter.h
    account/CoreStateSyncProjection.h
    account/FirstAccountProfileCoordinator.h
    account/HistoryStore.h
    account/HistorySyncAdapter.h
    account/LegacyPersonalStateStorage.h
    account/RatingsReviewsStore.h
    account/RatingsReviewsSyncAdapter.h
    account/RatingsReviewsController.h
    account/RatingsReviewsDelivery.h
    account/RatingsReviewsDeliveryOutbox.h
    account/RatingsReviewsDeliveryReceiptStore.h
    account/RatingsReviewsDeliveryTypes.h
    account/RatingsReviewsProviderMappingStore.h
    engine/ColosseumTitleIdentityRegistry.h
    engine/RatingsReviewsProviderReadProjection.h
    account/ProfileAdoption.h
    account/ProfileContext.h
    account/ProfilePaths.h
    account/ProfilePreferencesStore.h
    account/ProfilePreferencesSyncAdapter.h
    account/StremioLinkSyncAdapter.h
    account/ProfileStoreRuntime.h
    account/ConsumptionHistoryBridge.h
    account/ProgressSyncAdapter.h
    account/WatchStateSyncAdapter.h
    account/SharedPcProfileCoordinator.h
    account/SyncAdapter.h
    account/SyncAdapterRegistry.h
    account/SyncEngine.h
    account/SyncHybridClock.h
    account/SyncOwnershipInventory.h
    account/SyncPayloadFirewall.h
    account/SyncProtocol.h
    account/SyncStateStore.h
    account/TankobanReaderPreferencesCodec.h
    account/TankobanReaderPreferencesOwner.h
    account/TankobanReaderPreferencesSyncAdapter.h
    trackers/TrackerTypes.h
    trackers/TrackerConnectionStore.h
    trackers/TrackerConnectionService.h
    trackers/TrackerRuntime.h
    trackers/TrackerLifecycleCoordinator.h
    trackers/TrackerCredentialVault.h
    trackers/SimklAuth.h
    trackers/TrackerMappingStore.h
    trackers/TrackerHistoryEvidenceStore.h
    trackers/TrackerImportStore.h
    trackers/TrackerProgressImportOwner.h
    trackers/TrackerDeliveryStore.h
    trackers/TrackerScrobbleStore.h
    trackers/TrackerScrobbleRuntime.h
    trackers/SimklApiClient.h
    trackers/SimklSyncRuntime.h
    trackers/MalProtocol.h
    trackers/MalLoopbackServer.h
    trackers/MalHttpTransport.h
    trackers/MalApiClient.h
    trackers/MalListStateStore.h
    trackers/MalConnectionController.h
    trackers/MalSyncRuntime.h
    trackers/AniListProtocol.h
    trackers/AniListHttpTransport.h
    trackers/AniListApiClient.h
    trackers/AniListLoopbackServer.h
    trackers/AniListConnectionController.h
    trackers/AniListSyncRuntime.h
    trackers/TraktAuth.h
    trackers/TraktCodec.h
    trackers/TraktHttpTransport.h
    trackers/TraktApiClient.h
    trackers/TraktConnectionController.h
    trackers/TraktSyncRuntime.h
    trackers/TrackerConnectionRouter.h
    trackers/TrackerCanonicalDeliverySource.h
    trackers/TrackerDeliveryRuntime.h
    trackers/TrackerSyncSettingsStore.h
    trackers/TrackerSyncCenterModel.h
    stremio/StremioCodec.h
    stremio/StremioTheatreImporter.h
    stremio/StremioState.h
    stremio/StremioSync.h
    app_resources.qrc        # embeds colosseum.ico for QGuiApplication::setWindowIcon
    ClipboardHelper.h
    GuiStallProbe.h           # Q_OBJECT QML-facing diagnostic context bridge
    FrameTimingProbe.h        # opt-in frameSwapped interval capture
    MangaEngine.h
    ProgressStore.h
    CollectionStore.h
    SearchHistoryStore.h
    SessionStore.h
    AudioPairingStore.h
    work/BackgroundWorkCoordinator.cpp
    work/BackgroundWorkCoordinator.h
    work/ForegroundPriorityGovernor.cpp
    work/ForegroundPriorityGovernor.h
    work/BackgroundActivityRegistry.cpp
    work/BackgroundActivityRegistry.h
    platform/PlatformKind.cpp
    platform/PlatformKind.h
    platform/PlatformRuntime.cpp
    platform/PlatformRuntime.h
    platform/BackgroundDownloadBridge.cpp
    platform/BackgroundDownloadBridge.h
    platform/BackgroundDownloadPolicy.h
    bootstrap/AppDataMigration.cpp
    bootstrap/AppDataMigration.h
    bootstrap/StartupLayout.cpp
    bootstrap/StartupLayout.h
    net/Ipv4PinStore.cpp
    net/Ipv4PinStore.h
    net/LoopbackPinProxy.cpp       # instant posters: pin the connection, keep the hostname (HTTP/2)
    net/LoopbackPinProxy.h
    net/PinProxyFactory.h
    net/PosterScoreboard.cpp       # felt-speed Stage 0: arrived/failed/undecodable per host
    net/PosterScoreboard.h
    net/PosterTimingProbe.cpp # opt-in network/decode/visible-paint timing
    net/PosterTimingProbe.h
    net/BiblioImageDiag.cpp        # per-URL image diagnostics (Lanista biblio.imageDiag probe)
    net/BiblioImageDiag.h
    net/CachingNam.cpp             # the QML image/XHR NAM owner (extracted from main.cpp for real harness tests)
    net/CachingNam.h
    net/CoverDelivery.cpp          # app-wide cover admission cap + durable Retry-After ledger
    net/CoverDelivery.h
    third_party/miniz/miniz.c      # gunzip for the Jikan Accept-Encoding workaround (needs C, enabled below)
    engine/AppLog.cpp              # always-on rolling log -> <AppData>/logs/colosseum.log
    engine/AppLog.h
    engine/WeebCentralScraper.cpp
    engine/WeebCentralScraper.h
    engine/TankoyomiChapterService.cpp
    engine/TankoyomiChapterService.h
    engine/TankoyomiConfigurationStore.cpp
    engine/TankoyomiConfigurationStore.h
    engine/TankoyomiScriptProvider.cpp
    engine/TankoyomiScriptProvider.h
    engine/TankoyomiProviderRegistry.cpp
    engine/TankoyomiProviderRegistry.h
    engine/TankoyomiIdentity.cpp
    engine/TankoyomiIdentity.h
    engine/MangaScraper.h
    engine/MangaResult.h
    engine/MangaSeriesDetail.h
    engine/ComickVolumeGrouper.cpp
    engine/ComickVolumeGrouper.h
    engine/ComickCatalogClient.cpp
    engine/ComickCatalogClient.h
    engine/MangaDownloader.cpp
    engine/MangaDownloader.h
    engine/MangaPageTransport.cpp
    engine/MangaPageTransport.h
    engine/MangaImageHostResolver.cpp
    engine/MangaImageHostResolver.h
    engine/BookDownloader.cpp
    engine/BookDownloader.h
    ${COLOSSEUM_AUDIOBOOK_DOWNLOAD_SOURCES}
    engine/AudiobookTorrentEngineAdapter.cpp
    engine/ComicDownloader.cpp
    engine/ComicDownloader.h
    engine/ComicCoverProvider.cpp  # image://comiccover/ -- stateless cover decode for archive-shaped rows
    engine/ComicCoverProvider.h
    engine/ComicCoverId.cpp        # id build/parse, Core-only (shared with ComicDownloader.cpp)
    engine/ComicCoverId.h
    engine/ComicDlsParse.cpp
    engine/ComicDlsParse.h
    engine/ComicsCatalog.cpp
    engine/ComicsCatalog.h
    engine/MalCatalog.cpp
    engine/MalCatalog.h
    engine/TankobanCatalog.cpp     # baked Tankoban volume catalogue (catalogue-independence Slice 1)
    engine/TankobanCatalog.h
    engine/TankobanChapterMigration.cpp  # one-time WC-era chapter purge (catalogue-independence Slice 5)
    engine/TankobanChapterMigration.h
    engine/MediaTitleNormalization.h
    engine/ImdbCatalog.cpp
    engine/ImdbCatalog.h
    engine/AudiobookCatalog.cpp
    engine/AudiobookCatalog.h
    engine/SourceContentStore.cpp
    engine/SourceContentStore.h
    engine/UniverseArtworkCache.cpp
    engine/UniverseArtworkCache.h
    engine/UniverseArtworkImageProvider.cpp
    engine/UniverseArtworkImageProvider.h
    engine/CatalogRemote.cpp
    engine/CatalogRemote.h
    engine/StaticCatalogueResolver.cpp
    engine/StaticCatalogueResolver.h
    engine/CatalogVaultClient.cpp  # data-vault adoption, Slice 1/2 (2026-08-22)
    engine/CatalogVaultClient.h
    engine/DownloadPanel.cpp
    engine/DownloadPanel.h
    engine/TransferJournal.h
    engine/LocalDownloads.cpp
    engine/DownloadLocation.cpp
    engine/DownloadMoveController.cpp
    engine/DownloadMoveController.h
    engine/LocalDownloads.h
    engine/LocalDownloadsProjection.cpp
    engine/LocalDownloadsProjection.h
    engine/ExtensionsStore.cpp
    engine/ExtensionsStore.h
    # ── devtools: the lanista dev-control bridge (always on, reads only) ──
    devtools/LanistaServer.cpp
    devtools/LanistaServer.h
    devtools/LanistaEventLog.cpp
    devtools/LanistaEventLog.h
    reader/BookStores.cpp
    reader/BookStores.h
    reader2/Reader2Bridge.cpp
    reader2/Reader2Bridge.h
    tts/EdgeTtsClient.cpp
    tts/EdgeTtsClient.h
    tts/EdgeTtsWorker.cpp
    tts/EdgeTtsWorker.h
    player/subsync/ReferenceSync.cpp
    player/subsync/ReferenceSync.h
    player/caststore.cpp
    player/caststore.h
    player/downloadstore.cpp
    player/downloadstore.h
    player/roomstore.cpp
    player/roomstore.h
    player/windowmodestore.cpp
    player/windowmodestore.h
    player/windowstatepolicy.cpp
    player/windowstatepolicy.h
    # Watch Party cumulative Slices 1-6: isolated room core, credential-free
    # source eligibility, narrow Player 1 timeline sync policy, repo-local
    # transport/service boundary, account-owned identity/invite seam, and the
    # QML-facing room/UI coordinator. Concrete account/cloud binding and
    # room-service deployment remain external adoption prerequisites.
    watchparty/WatchPartyTypes.cpp
    watchparty/WatchPartyTypes.h
    watchparty/WatchPartyProtocol.cpp
    watchparty/WatchPartyProtocol.h
    watchparty/WatchPartySource.cpp
    watchparty/WatchPartySource.h
    watchparty/WatchPartyServiceEndpoint.cpp
    watchparty/WatchPartyServiceEndpoint.h
    watchparty/WatchPartyPlayerSync.cpp
    watchparty/WatchPartyPlayerSync.h
    watchparty/WatchPartyTransport.cpp
    watchparty/WatchPartyTransport.h
    watchparty/WatchPartySocket.h
    watchparty/QtWatchPartySocket.cpp
    watchparty/QtWatchPartySocket.h
    watchparty/WebSocketWatchPartyTransport.cpp
    watchparty/WebSocketWatchPartyTransport.h
    watchparty/FakeWatchPartyTransport.cpp
    watchparty/FakeWatchPartyTransport.h
    watchparty/WatchPartyRoomServiceClient.cpp
    watchparty/WatchPartyRoomServiceClient.h
    watchparty/WatchPartyIdentity.cpp
    watchparty/WatchPartyIdentity.h
    watchparty/WatchPartyUiController.cpp
    watchparty/WatchPartyUiController.h
    watchparty/WatchPartyRoomController.cpp
    watchparty/WatchPartyRoomController.h
    torrent/TorrentResult.h
    torrent/TorrentIndexer.cpp
    torrent/TorrentIndexer.h
    torrent/TankorentSearchService.cpp
    torrent/TankorentSite.cpp
    torrent/TankorentHtml.cpp
    torrent/TankorentHtml.h
    torrent/TankorentSiteResolver.cpp
    torrent/TankorentSiteResolver.h
    torrent/TankorentSiteBridge.cpp
    torrent/TankorentSiteBridge.h
    torrent/TankorentSite.h
    torrent/TankorentSiteIndexer.cpp
    torrent/TankorentSiteIndexer.h
    torrent/TankorentSiteSync.cpp
    torrent/TankorentSiteSync.h
    torrent/TankorentSearchService.h
    torrent/TankorentWorkerIndexer.cpp
    torrent/TankorentWorkerIndexer.h
    torrent/BookTorrentRanker.cpp
    torrent/BookTorrentRanker.h
    torrent/BookTorrentFilePicker.cpp
    torrent/BookTorrentFilePicker.h
    torrent/BookTorrentMagnet.h
    torrent/BookTorrentDownloader.cpp
    torrent/BookTorrentDownloader.h
    torrent/BookTorrents.cpp
    torrent/BookTorrents.h
    torrent/AudiobookTorrents.cpp
    torrent/AudiobookTorrents.h
    vinyl/VinylAlbumTorrents.cpp
    vinyl/VinylAlbumTorrents.h
    torrent/ComicTorrentRanker.cpp
    torrent/ComicTorrentRanker.h
    torrent/ComicEditionIdentity.cpp
    torrent/ComicEditionIdentity.h
    torrent/ComicCoverage.cpp
    torrent/ComicCoverage.h
    torrent/ComicUploaderTrust.cpp
    torrent/ComicUploaderTrust.h
    torrent/ComicTorrentQueryPlanner.cpp
    torrent/ComicTorrentQueryPlanner.h
    torrent/ComicTorrentFilePicker.cpp
    torrent/ComicTorrentFilePicker.h
    torrent/ComicTorrentMagnet.h
    torrent/ComicTorrentDownloader.cpp
    torrent/ComicTorrentDownloader.h
    torrent/ComicEditionFileSelector.cpp
    torrent/ComicEditionFileSelector.h
    torrent/ComicRequestLedger.cpp
    torrent/ComicRequestLedger.h
    engine/ComicEditionAssembler.cpp
    engine/ComicEditionAssembler.h
    torrent/ComicTorrents.cpp
    torrent/ComicTorrents.h
    torrent/engine/TorrentEngine.cpp
    torrent/engine/TorrentEngine.h
    torrent/engine/TorrentRow.h
    torrent/engine/TorrentRepository.cpp
    torrent/engine/TorrentRepository.h
    torrent/engine/DebugLogBuffer.cpp
    torrent/engine/DebugLogBuffer.h
    # ── Tankoban volume mode (Tasks 1–8): now shipped in the app, not just harnesses ──
    engine/MangaTankobanTypes.h
    engine/MangaTankobanLogic.cpp
    engine/MangaTankobanLogic.h
    torrent/MangaNyaaSource.cpp
    torrent/MangaNyaaSource.h
    engine/MangaSynopsisEnricher.cpp
    engine/MangaSynopsisEnricher.h
    torrent/MangaVolumeIdentity.cpp
    torrent/MangaVolumeIdentity.h
    # ── Arc 18 (2026-08-23): Torrentio-style volume identity + durable index ──
    torrent/MangaTorrentDiscovery.cpp
    torrent/MangaTorrentDiscovery.h
    torrent/IMangaTorrentMetainfoResolver.h
    torrent/MangaTorrentMetainfoResolver.cpp
    torrent/MangaTorrentMetainfoResolver.h
    torrent/MangaTorrentIndex.cpp
    torrent/MangaTorrentIndex.h
    torrent/MangaTorrentIndexer.cpp
    torrent/MangaTorrentIndexer.h
    torrent/MangaVolumeFilePicker.cpp
    torrent/MangaVolumeFilePicker.h
    engine/MangaVolumeIndex.cpp
    engine/MangaVolumeIndex.h
    engine/CbzArchive.cpp
    engine/CbzArchive.h
    engine/MangaVolumeArchiveIngestor.cpp
    engine/MangaVolumeArchiveIngestor.h
    torrent/MangaVolumeTorrentDownloader.cpp
    torrent/MangaVolumeTorrentDownloader.h
    torrent/MangaVolumeRequestLedger.cpp
    torrent/MangaVolumeRequestLedger.h
    engine/MangaVolumePacker.cpp
    engine/MangaVolumePacker.h
    engine/MangaTankobanService.cpp
    engine/MangaTankobanService.h
    # ── Keyless anime ordering (spec 2026-07-15) ──
    anime/AnimeOrderIndex.cpp
    anime/AnimeOrderIndex.h
    anime/AnimeOrderService.cpp
    anime/AnimeOrderService.h
    # ── Comic Reader (Agent 1, plan 2026-07-23): from-scratch native reader.
    #    ComicReaderCore is the app-facing backend (QML `ComicReaderCore` context
    #    property, registered in main.cpp) orchestrating the five pure engine
    #    units; ComicReaderProvider is the read-only image://comicreader/ seam. ──
    comicreader/ComicReaderTypes.cpp
    comicreader/ComicReaderTypes.h
    comicreader/ComicReaderPairing.cpp
    comicreader/ComicReaderPairing.h
    comicreader/ComicReaderCoupling.cpp
    comicreader/ComicReaderCoupling.h
    comicreader/ComicReaderPageCache.cpp
    comicreader/ComicReaderPageCache.h
    comicreader/ComicReaderScaleCache.cpp
    comicreader/ComicReaderScaleCache.h
    comicreader/ComicReaderRenderProfile.cpp
    comicreader/ComicReaderRenderProfile.h
    comicreader/ComicReaderDecode.cpp
    comicreader/ComicReaderDecode.h
    comicreader/ComicReaderStripModel.cpp
    comicreader/ComicReaderStripModel.h
    comicreader/ComicReaderProvider.cpp
    comicreader/ComicReaderProvider.h
    comicreader/ComicReaderImageResponse.cpp
    comicreader/ComicReaderImageResponse.h
    comicreader/ComicReaderCore.cpp
    comicreader/ComicReaderCore.h
    # ── BiblioCatalog Discover/Explore (plan 2026-08-03, Tasks 1–4): the native
    #    catalogue engine wired into the real app for the first time here —
    #    Tasks 1–3 only ever built their own standalone harnesses. BiblioCatalog
    #    (Task 4) is the sole consumer that pulls the whole chain (taxonomy,
    #    ranking, providers, canonicalizer, SQLite store) into the colosseum
    #    executable. ──
    engine/BiblioCatalogTypes.h
    engine/BiblioTaxonomy.cpp
    engine/BiblioTaxonomy.h
    engine/BiblioRanking.cpp
    engine/BiblioRanking.h
    engine/BiblioArtworkUrl.h
    engine/BiblioProviders.cpp
    engine/BiblioProviders.h
    engine/BiblioCanonicalizer.cpp
    engine/BiblioCanonicalizer.h
    engine/BiblioCatalogStore.cpp
    engine/BiblioCatalogStore.h
    engine/BiblioCatalog.cpp
    engine/BiblioCatalog.h
)

# Provider updates reuse the existing Ed25519 verifier and OpenSSL owner.
add_library(tankoyomi_addon_store STATIC
    engine/TankoyomiAddonStore.cpp engine/TankoyomiAddonStore.h
    engine/TankoyomiAddonPublicKey.h)
target_include_directories(tankoyomi_addon_store PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(tankoyomi_addon_store PRIVATE Qt6::Core Qt6::Network colosseum_update_crypto)
target_link_libraries(colosseum PRIVATE tankoyomi_addon_store colosseum_stream_picker)
target_link_libraries(colosseum PRIVATE colosseum_lexbor)

option(COLOSSEUM_SCENE_RECOGNITION "Build local Theatre face matching" OFF)
if(COLOSSEUM_SCENE_RECOGNITION)
    find_package(OpenCV 4.8 REQUIRED COMPONENTS core imgproc objdetect dnn)
    find_package(Threads REQUIRED)
    add_library(theatre_scene STATIC
        player/scene/SceneRecognition.h
        player/scene/SceneRecognition.cpp
        player/scene/OpenCvFaces.cpp)
    target_include_directories(theatre_scene PUBLIC player/scene PRIVATE ${OpenCV_INCLUDE_DIRS})
    target_link_libraries(theatre_scene PRIVATE Threads::Threads ${OpenCV_LIBS})
endif()

if(NOT ANDROID)
    # Keep the optional inference SDK off the application's public include path.
    # The same scene, audio and facts owners are exercised by the focused tests.
    add_library(theatre_scene_services STATIC
        player/scene/SceneCredits.cpp player/scene/SceneCredits.h
        player/scene/ScenePeople.cpp player/scene/ScenePeople.h
        player/scene/SceneSoundtrack.cpp player/scene/SceneSoundtrack.h
        player/scene/SceneVisual.cpp player/scene/SceneVisual.h
        player/scene/SceneAudio.cpp player/scene/SceneAudio.h
        player/scene/SceneFacts.cpp player/scene/SceneFacts.h)
    target_link_libraries(theatre_scene_services PRIVATE Qt6::Core Qt6::Gui Qt6::Concurrent Qt6::Network)
    if(TARGET theatre_scene)
        target_link_libraries(theatre_scene_services PRIVATE theatre_scene)
        target_compile_definitions(theatre_scene_services PRIVATE COLOSSEUM_SCENE_RECOGNITION=1)
    endif()
    target_link_libraries(colosseum PRIVATE theatre_scene_services)
    target_sources(colosseum PRIVATE player/scene/SceneCoordinator.h player/scene/SceneCoordinator.cpp)
endif()

# Biblio PDFs in the comic reader: PDF pages render through the platform backend.
target_sources(colosseum PRIVATE comicreader/ComicReaderPdf.h)
if(ANDROID)
    target_sources(colosseum PRIVATE comicreader/ComicReaderPdf_android.cpp)
else()
    find_package(Qt6 REQUIRED COMPONENTS Pdf)
    target_sources(colosseum PRIVATE comicreader/ComicReaderPdf_desktop.cpp)
    target_link_libraries(colosseum PRIVATE Qt6::Pdf)
endif()
target_sources(colosseum PRIVATE stream/SmartPlayBridge.cpp stream/SmartPlayBridge.h)
if(WIN32 OR CMAKE_SYSTEM_NAME STREQUAL "Linux" OR (ANDROID AND COLOSSEUM_NUVIO_ANDROID))
    add_subdirectory(nuvio)
    set_property(SOURCE main.cpp APPEND PROPERTY COMPILE_DEFINITIONS COLOSSEUM_NUVIO_PLUGINS)
    add_dependencies(colosseum colosseum-nuvio-host)
    if(ANDROID)
        # Desktop links this below with its harness estate, which Android skips.
        target_link_libraries(colosseum PRIVATE colosseum_nuvio)
        set_property(TARGET colosseum APPEND PROPERTY QT_ANDROID_EXTRA_LIBS
            "${CMAKE_CURRENT_BINARY_DIR}/nuvio/libcolosseum_nuvio_host_${ANDROID_ABI}.so")
        if(COLOSSEUM_NUVIO_ANDROID_PROOF)
            target_sources(colosseum PRIVATE nuvio/AndroidProof.cpp nuvio/AndroidProof.h)
            target_compile_definitions(colosseum PRIVATE COLOSSEUM_NUVIO_ANDROID_PROOF)
        endif()
    endif()
endif()
target_sources(colosseum PRIVATE
    update/UpdateVersion.cpp
    update/UpdateVersion.h
    update/UpdateManifest.cpp
    update/UpdateManifest.h
    update/WindowsDelta.cpp
    update/WindowsDelta.h
    update/UpdateTrust.cpp
    update/UpdateTrust.h
    update/UpdatePublicKey.h
    update/UpdateTestPublicKey.h
    update/InstalledChronicle.cpp
    update/InstalledChronicle.h
    update/UpdateCache.cpp
    update/UpdateCache.h
    update/UpdateDownload.cpp
    update/UpdateDownload.h
    update/UpdateReleaseClient.cpp
    update/UpdateReleaseClient.h
    update/UpdateService.cpp
    update/UpdateService.h
)
target_link_libraries(colosseum PRIVATE colosseum_update_crypto)
if(COLOSSEUM_DEVELOPER_EDITION)
    if(NOT WIN32)
        message(FATAL_ERROR "Developer Edition currently requires Windows")
    endif()
    target_compile_definitions(colosseum_account_credentials PRIVATE COLOSSEUM_DEVELOPER_EDITION=1)
    target_compile_definitions(colosseum PRIVATE COLOSSEUM_DEVELOPER_EDITION=1)
    set_target_properties(colosseum PROPERTIES OUTPUT_NAME "colosseum-developer")
    if(NOT COLOSSEUM_CONTENT_API_URL)
        set_property(SOURCE main.cpp APPEND PROPERTY COMPILE_DEFINITIONS
            COLOSSEUM_CONTENT_API_URL="https://colosseum-content-api.colosseum-watchparty-relay.workers.dev")
    endif()
endif()


if(WIN32)
    target_sources(colosseum PRIVATE update/UpdateInstallBridge.cpp update/UpdateInstallBridge.h)

    add_executable(colosseum-update WIN32
        update/WindowsDeltaMain.cpp update/WindowsDelta.cpp update/UpdateVersion.cpp
        update/UpdateTrust.cpp update/UpdateManifest.cpp third_party/miniz/miniz.c)
    target_include_directories(colosseum-update PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}")
    target_link_libraries(colosseum-update PRIVATE Qt6::Core colosseum_update_crypto)
    target_compile_definitions(colosseum-update PRIVATE NOMINMAX WIN32_LEAN_AND_MEAN)
    set(COLOSSEUM_UPDATE_TEST_PUBLIC_KEY_HEX "" CACHE STRING "Ephemeral public key for updater test builds")
    if(COLOSSEUM_UPDATE_TEST_PUBLIC_KEY_HEX AND NOT COLOSSEUM_UPDATE_TESTING)
        message(FATAL_ERROR "The updater fixture key requires COLOSSEUM_UPDATE_TESTING")
    endif()
    if(COLOSSEUM_UPDATE_TESTING)
        target_compile_definitions(colosseum-update PRIVATE COLOSSEUM_UPDATE_TESTING=1)
        if(COLOSSEUM_UPDATE_TEST_PUBLIC_KEY_HEX)
            string(LENGTH "${COLOSSEUM_UPDATE_TEST_PUBLIC_KEY_HEX}" _update_key_length)
            if(NOT _update_key_length EQUAL 64 OR COLOSSEUM_UPDATE_TEST_PUBLIC_KEY_HEX MATCHES "[^a-fA-F0-9]")
                message(FATAL_ERROR "Updater fixture key must be exactly 32 hex-encoded bytes")
            endif()
            target_compile_definitions(colosseum-update PRIVATE
                COLOSSEUM_UPDATE_TEST_PUBLIC_KEY_HEX="${COLOSSEUM_UPDATE_TEST_PUBLIC_KEY_HEX}")
            target_compile_definitions(colosseum PRIVATE
                COLOSSEUM_UPDATE_TEST_PUBLIC_KEY_HEX="${COLOSSEUM_UPDATE_TEST_PUBLIC_KEY_HEX}")
        endif()
    endif()
    add_dependencies(colosseum colosseum-update)
endif()

if(NOT COLOSSEUM_ANDROID_NUVIO_BACKEND)
    # StreamServer runs our own engine. Only the uTP transport comes from libtorrent.
    include(cmake/StreamEngine.cmake)
    add_executable(colosseum-stream streamengine/main.cpp)
    # The Mac app embeds this command-line helper beside its main executable.
    set_target_properties(colosseum-stream PROPERTIES MACOSX_BUNDLE FALSE)
    colosseum_stream_engine(colosseum-stream)
    if(ANDROID)
        # Like Vinyl's Python, install the PIE in nativeLibraryDir. Android will
        # not execute code extracted into the writable application directory.
        set_target_properties(colosseum-stream PROPERTIES
            OUTPUT_NAME libcolosseum_stream SUFFIX ".so"
            RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/android-package/libs/${ANDROID_ABI}")
        # This is an isolated process, outside Qt's library namespace. The
        # Android native bridge can discard LD_LIBRARY_PATH on exec.
        target_link_options(colosseum-stream PRIVATE -static-libstdc++ "-Wl,-z,max-page-size=16384" "$<$<CONFIG:Release>:-Wl,--strip-all>")
    endif()
    add_dependencies(colosseum colosseum-stream)
    target_sources(colosseum PRIVATE player/streamserver.cpp player/streamserver.h
        engine/AudiobookStream.cpp engine/AudiobookStream.h engine/BookStream.cpp engine/BookStream.h)
endif()

# Vault engine: built on every platform (Android reads real folder paths after All files access).
target_sources(colosseum PRIVATE
        engine/VaultBookCoverProvider.cpp # image://vaultbookcover/ -- stateless EPUB cover decode
        engine/VaultBookCoverProvider.h
        # ── Vault: local-media engine organs wired into the app (execution plan Slice 8) ──
        engine/VaultKit.cpp            # shared classifier / SxxExx grammar / walker (Slice 1)
        engine/VaultKit.h
        engine/VaultLocation.h          # content:// identity-safe path normalization (Android)
        engine/VaultStoreIo.h          # header-only atomic save/load w/ .bak (Slice 2)
        engine/VaultIdentity.cpp       # content-addressed id — LocalLaunch::route keys progress to it (Slice 2)
        engine/VaultIdentity.h
        engine/VaultRecent.cpp         # Open Media recent-files store (Slice 9)
        engine/VaultRecent.h
        engine/LocalLaunch.cpp         # launch router + QML open() orchestration (Slice 7/8/9)
        engine/LocalLaunch.h
        engine/VaultPageStore.cpp      # ComicReaderShell injected-store adapter for local CBZ (Slice 7)
        engine/VaultPageStore.h
        engine/VaultIndex.cpp          # rebuildable scan product — the queryable index (Slice 3), app-wired for the read-model (Slice 10)
        engine/VaultIndex.h
        engine/VaultConfig.cpp         # user-intent store: roots + kind overrides (Slice 2), app-wired for scan/confirm (Slice 11)
        engine/VaultConfig.h
        engine/VaultScanner.cpp        # cancellable off-thread census + aggregate publish (Slice 4/11)
        engine/VaultScanner.h
        engine/VaultInterpretation.cpp
        engine/VaultInterpretation.h
        engine/VaultLibrary.cpp        # thin QML read-model over VaultIndex — the Vault presentation seam (Slice 10)
        engine/VaultEpisodeMatcher.cpp
        engine/VaultLibrary.h
        engine/VaultBrowseAway.cpp     # browse-projection away propagation + offline fallback (browse-face execution plan Slice 6)
        engine/VaultBrowseAway.h
        engine/VaultBrowseDetail.cpp   # the detail sheet's ONE projection: copies/companions/extras/evidence (browse-face execution plan Slice 7)
        engine/VaultBrowseDetail.h
        engine/VaultBrowseEmpty.cpp    # the grid's empty-cause classification: no-roots/empty-folder/all-away (browse-face execution plan Slice 9)
        engine/VaultBrowseEmpty.h
        engine/VaultIdentifier.cpp
        engine/VaultIdentifier.h
        engine/VaultWatcher.cpp        # live-shelf arrivals: per-root QFileSystemWatcher + debounce + law-checked upsert (Slice 15)
        engine/VaultWatcher.h
        engine/VaultDownloadsRoot.cpp  # synthetic downloads root — derives FileRows from backbones (Slice 18)
        engine/VaultDownloadsRoot.h
        engine/VaultEnricher.cpp       # cover/duration enrichment
        engine/VaultShelfEnrichment.cpp # progressive EPUB and video artwork
        engine/VaultEnricher.h
        # ── Vault browse artwork (browse-artwork execution plan, Slices 1-3, 2026-08-13): the
        # resolver ladder VaultLibrary now composes for browseAt()/items()/series() cover projection ──
        engine/VaultCacheKey.h         # shared (path,size,mtimeMs) cache-key derivation (Slice 1)
        engine/VaultThumbnailer.h
        engine/VaultPosterFetcher.cpp  # canonical poster fetcher + cache, QNetworkAccessManager (Slice 2)
        engine/VaultPosterFetcher.h
        engine/VaultArtworkResolver.cpp # the fixed-priority ladder core VaultLibrary calls per row (Slice 3)
        engine/VaultArtworkResolver.h
        engine/VaultBookStateMigrator.cpp # Reader 2 path-key migration at the Vault identity boundary (Slice 16)
        engine/VaultBookStateMigrator.h
        engine/VaultForensics.cpp      # bounded read-only Vault projection over VaultLibrary (Agent Visibility Phase 2, F1-Core/F1-Bridge)
        engine/VaultForensics.h
)
if(ANDROID)
    # Android has no ffmpeg to shell out to; JNI to VaultMediaProbe instead.
    target_sources(colosseum PRIVATE engine/VaultThumbnailer_android.cpp)
else()
    target_sources(colosseum PRIVATE engine/VaultThumbnailer.cpp)
endif()

if(NOT ANDROID)
    # Desktop-only shipping organs: preserved for Windows/Linux, absent from the Android target graph.
    target_sources(colosseum PRIVATE
        account/WindowsAccountSensitiveClipboard.cpp
        account/WindowsAccountCredentialStore.h
        account/WindowsAccountSensitiveClipboard.h
        installed_chronicle.qrc
        player/MediaAdmissionProbe.cpp
        player/MediaAdmissionProbe.h
        player/livestore.cpp
        player/livestore.h
        player/mpvitem.cpp
        player/mpvitem.h
        player/subtitlesidecar.cpp
        player/seekthumbnailer.cpp
        player/seekthumbnailer.h
        player/mpvproperties.h
        player/powerstore.cpp
        player/powerstore.h
        # ── DLNA MediaServer (Arc 71): the library projection + the pupnp server behind the
        #    top-bar `dlnaSharing` door. Gated on the optional pupnp dependency below
        #    (COLOSSEUM_HAVE_DLNA); DlnaLibrary/DlnaSnapshot compile in either case so the
        #    projection stays testable without pupnp. ──
        dlna/DlnaLibrary.cpp
        dlna/DlnaLibrary.h
        dlna/DlnaSnapshot.h
    )
    # Optional pupnp (libupnp) 22.x — built by scripts/deps/build-pupnp.ps1. Without it the
    # DLNA server compiles out entirely (QML already tolerates a missing `dlnaSharing`).
    set(UPNP_ROOT "C:/tools/pupnp-22.1.9-msvc" CACHE PATH "pupnp install prefix (DLNA MediaServer)")
    if(UPNP_ROOT AND EXISTS "${UPNP_ROOT}")
        list(PREPEND CMAKE_PREFIX_PATH "${UPNP_ROOT}")
    endif()
    find_package(UPNP CONFIG QUIET COMPONENTS Static)
    if(TARGET UPNP::Static)
        message(STATUS "DLNA sharing enabled: pupnp found at ${UPNP_ROOT}")
        target_sources(colosseum PRIVATE
            dlna/DlnaNetwork.cpp
            dlna/DlnaNetwork.h
            dlna/DlnaContentDirectory.cpp
            dlna/DlnaContentDirectory.h
            dlna/DlnaMediaFiles.cpp
            dlna/DlnaMediaFiles.h
            dlna/DlnaServer.cpp
            dlna/DlnaServer.h
            dlna/DlnaServerCore.h
            dlna/dlna_icons.qrc)
        target_compile_definitions(colosseum PRIVATE COLOSSEUM_HAVE_DLNA=1 UPNP_STATIC_LIB)
        target_link_libraries(colosseum PRIVATE UPNP::Static)
    else()
        message(STATUS "DLNA sharing compiled out: pupnp not found (build it with scripts/deps/build-pupnp.ps1)")
    endif()
endif()

if(ANDROID)
    # Dexter loads Quick 3D through QML. Link the runtime without applying its C++
    # compile flags to the app. androiddeployqt scans the staged tree for the plugins.
    find_package(Qt6 REQUIRED COMPONENTS Quick3D)
    target_link_libraries(colosseum PRIVATE "$<TARGET_FILE:Qt6::Quick3D>")
    include("${CMAKE_CURRENT_SOURCE_DIR}/cmake/android.cmake")
    include("${CMAKE_CURRENT_SOURCE_DIR}/reader4/android.cmake")
elseif((APPLE OR CMAKE_SYSTEM_NAME STREQUAL "Linux") AND COLOSSEUM_READER_PACK)
    include("${CMAKE_CURRENT_SOURCE_DIR}/reader4/unix.cmake")
endif()
file(GLOB_RECURSE TANKOYOMI_RESOURCE_FILES CONFIGURE_DEPENDS
    "${CMAKE_CURRENT_SOURCE_DIR}/../extensions/tankoyomi/*")
qt_add_resources(colosseum "tankoyomi_resources"
    PREFIX "/"
    BASE "${CMAKE_CURRENT_SOURCE_DIR}/../extensions"
    FILES "${CMAKE_CURRENT_SOURCE_DIR}/../extensions/tankoyomi/manifest.json"
          "${CMAKE_CURRENT_SOURCE_DIR}/../extensions/tankoyomi-comics/manifest.json"
          "${CMAKE_CURRENT_SOURCE_DIR}/../extensions/tankoyomi-comics/readcomicsonline.js"
          "${CMAKE_CURRENT_SOURCE_DIR}/../extensions/tankoyomi-comics/readfreecomicsonline.js"
          "${CMAKE_CURRENT_SOURCE_DIR}/../extensions/tankoyomi-comics/xoxocomic.js")
target_include_directories(colosseum PRIVATE ${CMAKE_CURRENT_SOURCE_DIR} engine player torrent)
# Optional desktop model pack. Only the C API header is needed at build time.
if(WIN32 AND EXISTS "${CMAKE_CURRENT_BINARY_DIR}/readalong/onnxruntime_c_api.h")
    target_sources(colosseum PRIVATE alignment/PlutoPaper.cpp alignment/LiveNarration.cpp alignment/LiveNarration.h
        alignment/EpubTextIndexer.cpp alignment/EpubTextIndexer.h)
    set_property(SOURCE main.cpp APPEND PROPERTY COMPILE_DEFINITIONS COLOSSEUM_CAVAALIGN)
    set_property(SOURCE alignment/LiveNarration.cpp APPEND PROPERTY INCLUDE_DIRECTORIES "${CMAKE_CURRENT_BINARY_DIR}/readalong")
    add_executable(readalong_check EXCLUDE_FROM_ALL
        ../tests/readalong_check.cpp alignment/LiveNarration.cpp alignment/LiveNarration.h
        alignment/EpubTextIndexer.cpp third_party/miniz/miniz.c)
    target_include_directories(readalong_check PRIVATE . alignment)
    target_link_libraries(readalong_check PRIVATE Qt6::Core Qt6::Concurrent)
endif()
# Cinematic Reading shares Read Along's ONNX runtime. The release reader packs
# include all four networks, the alphabet and the redistribution notices.
if(WIN32)
    find_path(COLOSSEUM_ONNX_HEADER onnxruntime_c_api.h NO_DEFAULT_PATH
        PATHS "${CMAKE_CURRENT_BINARY_DIR}/readalong" "${CMAKE_CURRENT_BINARY_DIR}/cinematic")
elseif(ANDROID AND COLOSSEUM_ANDROID_READALONG_DIR)
    set(COLOSSEUM_ONNX_HEADER "${COLOSSEUM_ANDROID_READALONG_DIR}/headers")
    set(cinematic_models "${COLOSSEUM_ANDROID_READALONG_DIR}/../cinematic")
    set(cinematic_destination "${COLOSSEUM_ANDROID_PACKAGE_DIR}/assets/cinematic")
elseif((APPLE OR CMAKE_SYSTEM_NAME STREQUAL "Linux") AND COLOSSEUM_READER_PACK)
    set(COLOSSEUM_ONNX_HEADER "${COLOSSEUM_READER_PACK}/ort/include")
    set(cinematic_models "${COLOSSEUM_READER_PACK}/cinematic")
    set(cinematic_destination "${CMAKE_CURRENT_BINARY_DIR}/cinematic")
endif()
if(cinematic_models)
    foreach(file panels.onnx bubbles.onnx words.onnx sounds.onnx words.txt NOTICE.txt Apache-2.0.txt)
        configure_file("${cinematic_models}/${file}" "${cinematic_destination}/${file}" COPYONLY)
    endforeach()
endif()
if(COLOSSEUM_ONNX_HEADER)
    target_sources(colosseum PRIVATE
        comicreader/CinematicReader.cpp comicreader/CinematicReader.h
        comicreader/GuidedAnalyzer.cpp comicreader/GuidedAnalyzer.h)
    set_property(SOURCE main.cpp APPEND PROPERTY COMPILE_DEFINITIONS COLOSSEUM_CINEMATIC)
    set_property(SOURCE comicreader/GuidedAnalyzer.cpp APPEND PROPERTY INCLUDE_DIRECTORIES "${COLOSSEUM_ONNX_HEADER}")
endif()
if(COLOSSEUM_ONNX_HEADER AND NOT COLOSSEUM_ANDROID_NUVIO_BACKEND)
    target_sources(colosseum PRIVATE engine/MangaVolumeStream.cpp engine/MangaVolumeStream.h)
endif()
if(COLOSSEUM_ONNX_HEADER AND NOT ANDROID)
    add_executable(comicreader_guided_harness EXCLUDE_FROM_ALL
        ../tests/comicreader_guided_harness.cpp comicreader/GuidedAnalyzer.cpp comicreader/GuidedAnalyzer.h)
    target_include_directories(comicreader_guided_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
    target_link_libraries(comicreader_guided_harness PRIVATE Qt6::Core Qt6::Gui)
    # Run it with tests/manga_volume_stream.py.
    add_executable(manga_volume_stream_harness EXCLUDE_FROM_ALL
        ../tests/manga_volume_stream_harness.cpp engine/MangaVolumeStream.cpp engine/MangaVolumeStream.h
        engine/CbzArchive.cpp torrent/MangaVolumeFilePicker.cpp torrent/MangaVolumeIdentity.cpp player/streamserver.cpp player/streamserver.h
        third_party/miniz/miniz.c)
    target_include_directories(manga_volume_stream_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
    target_link_libraries(manga_volume_stream_harness PRIVATE Qt6::Core Qt6::Network)
    add_executable(comicreader_cinematic_harness EXCLUDE_FROM_ALL
        ../tests/comicreader_cinematic_harness.cpp
        comicreader/CinematicReader.cpp comicreader/CinematicReader.h
        comicreader/GuidedAnalyzer.cpp comicreader/GuidedAnalyzer.h
        comicreader/ComicReaderPairing.cpp comicreader/ComicReaderTypes.cpp
        engine/CbzArchive.cpp third_party/miniz/miniz.c)
    target_include_directories(comicreader_cinematic_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
    target_link_libraries(comicreader_cinematic_harness PRIVATE Qt6::Core Qt6::Gui Qt6::Qml Qt6::Quick)
    if(NOT WIN32)
        foreach(target comicreader_guided_harness comicreader_cinematic_harness)
            target_link_libraries(${target} PRIVATE "${COLOSSEUM_READER_PACK}/ort/lib/libonnxruntime${CMAKE_SHARED_LIBRARY_SUFFIX}")
        endforeach()
    endif()
endif()
if(NOT ANDROID)
    # Run it with tests/audiobook_stream.py.
    add_executable(audiobook_stream_harness EXCLUDE_FROM_ALL
        ../tests/audiobook_stream_harness.cpp engine/AudiobookStream.cpp engine/AudiobookStream.h
        player/streamserver.cpp player/streamserver.h)
    target_include_directories(audiobook_stream_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
    target_link_libraries(audiobook_stream_harness PRIVATE Qt6::Core Qt6::Network)
    # Run it with tests/book_stream.py.
    add_executable(book_stream_harness EXCLUDE_FROM_ALL
        ../tests/book_stream_harness.cpp engine/BookStream.cpp engine/BookStream.h
        engine/BookDownloader.cpp engine/BookDownloader.h torrent/BookTorrentFilePicker.cpp
        player/streamserver.cpp player/streamserver.h third_party/miniz/miniz.c)
    target_include_directories(book_stream_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
    target_link_libraries(book_stream_harness PRIVATE Qt6::Core Qt6::Network)
    # MediaAdmissionProbe.cpp uses the raw <mpv/client.h> C API only on desktop.
    target_include_directories(colosseum PRIVATE ${Libmpv_INCLUDE_DIRS})
endif()
target_compile_definitions(colosseum PRIVATE COLOSSEUM_VERSION="${PROJECT_VERSION}")
target_compile_definitions(colosseum PRIVATE COLOSSEUM_READER2_PROFILE_RUNTIME=1)
if(COLOSSEUM_VINYL_IN_APP)
    set_property(SOURCE main.cpp APPEND PROPERTY COMPILE_DEFINITIONS COLOSSEUM_VINYL_IN_APP=1)
else()
    set_property(SOURCE main.cpp APPEND PROPERTY COMPILE_DEFINITIONS COLOSSEUM_VINYL_IN_APP=0)
endif()
if(COLOSSEUM_FERIA_IN_APP)
    set_property(SOURCE main.cpp APPEND PROPERTY COMPILE_DEFINITIONS COLOSSEUM_FERIA_IN_APP=1)
else()
    set_property(SOURCE main.cpp APPEND PROPERTY COMPILE_DEFINITIONS COLOSSEUM_FERIA_IN_APP=0)
endif()
if(COLOSSEUM_ENABLE_VINYL_QUALIFICATION AND NOT ANDROID)
    target_compile_definitions(colosseum PRIVATE COLOSSEUM_ENABLE_VINYL_QUALIFICATION=1)
endif()
if(COLOSSEUM_ENABLE_VINYL_TEST_FIXTURES AND NOT ANDROID)
    target_compile_definitions(colosseum PRIVATE COLOSSEUM_ENABLE_VINYL_TEST_FIXTURES=1)
endif()

if(COLOSSEUM_SIMKL_CLIENT_ID)
    string(STRIP "${COLOSSEUM_SIMKL_CLIENT_ID}" colosseum_simkl_client_id)
    if(NOT colosseum_simkl_client_id STREQUAL COLOSSEUM_SIMKL_CLIENT_ID
       OR colosseum_simkl_client_id MATCHES "[\"\\\\]"
       OR colosseum_simkl_client_id STREQUAL "")
        message(FATAL_ERROR "COLOSSEUM_SIMKL_CLIENT_ID is malformed")
    endif()
    target_compile_definitions(colosseum PRIVATE
        COLOSSEUM_SIMKL_CLIENT_ID="${colosseum_simkl_client_id}")
    message(STATUS "SIMKL AUTH V2 enabled for this build")
else()
    message(STATUS "SIMKL AUTH V2 disabled: COLOSSEUM_SIMKL_CLIENT_ID is empty")
endif()
if(COLOSSEUM_MAL_CLIENT_ID OR COLOSSEUM_MAL_REDIRECT_URI OR COLOSSEUM_MAL_TOKEN_BROKER_URL)
    string(STRIP "${COLOSSEUM_MAL_CLIENT_ID}" colosseum_mal_client_id)
    string(STRIP "${COLOSSEUM_MAL_REDIRECT_URI}" colosseum_mal_redirect_uri)
    string(STRIP "${COLOSSEUM_MAL_TOKEN_BROKER_URL}" colosseum_mal_token_broker_url)

    if(colosseum_mal_client_id STREQUAL "" OR colosseum_mal_redirect_uri STREQUAL "")
        message(FATAL_ERROR "MAL requires both COLOSSEUM_MAL_CLIENT_ID and COLOSSEUM_MAL_REDIRECT_URI")
    endif()
    if(colosseum_mal_client_id MATCHES "[\"\\\\]"
       OR colosseum_mal_redirect_uri MATCHES "[\"\\\\]"
       OR colosseum_mal_token_broker_url MATCHES "[\"\\\\]")
        message(FATAL_ERROR "MAL build configuration contains unsafe quoting")
    endif()
    if(NOT colosseum_mal_redirect_uri MATCHES "^http://(localhost|127[.]0[.]0[.]1|\\[::1\\]):[0-9]+/")
        message(FATAL_ERROR "COLOSSEUM_MAL_REDIRECT_URI must be a fixed loopback HTTP URI with a port")
    endif()
    if(NOT colosseum_mal_token_broker_url STREQUAL ""
       AND NOT colosseum_mal_token_broker_url MATCHES "^https://")
        message(FATAL_ERROR "COLOSSEUM_MAL_TOKEN_BROKER_URL must be HTTPS")
    endif()

    target_compile_definitions(colosseum PRIVATE
        COLOSSEUM_MAL_CLIENT_ID="${colosseum_mal_client_id}"
        COLOSSEUM_MAL_REDIRECT_URI="${colosseum_mal_redirect_uri}")
    if(NOT colosseum_mal_token_broker_url STREQUAL "")
        target_compile_definitions(colosseum PRIVATE
            COLOSSEUM_MAL_TOKEN_BROKER_URL="${colosseum_mal_token_broker_url}")
    endif()
    message(STATUS "MyAnimeList tracker enabled for this build")
else()
    message(STATUS "MyAnimeList tracker disabled: registration is not configured")
endif()
if(COLOSSEUM_ANILIST_CLIENT_ID OR COLOSSEUM_ANILIST_REDIRECT_URI)
    string(STRIP "${COLOSSEUM_ANILIST_CLIENT_ID}" colosseum_anilist_client_id)
    string(STRIP "${COLOSSEUM_ANILIST_REDIRECT_URI}" colosseum_anilist_redirect_uri)

    if(colosseum_anilist_client_id STREQUAL "" OR colosseum_anilist_redirect_uri STREQUAL "")
        message(FATAL_ERROR "AniList requires both COLOSSEUM_ANILIST_CLIENT_ID and COLOSSEUM_ANILIST_REDIRECT_URI")
    endif()
    if(colosseum_anilist_client_id MATCHES "[\"\\\\]"
       OR colosseum_anilist_redirect_uri MATCHES "[\"\\\\]")
        message(FATAL_ERROR "AniList build configuration contains unsafe quoting")
    endif()
    if(NOT colosseum_anilist_redirect_uri MATCHES "^http://(localhost|127[.]0[.]0[.]1|\\[::1\\]):[0-9]+/")
        message(FATAL_ERROR "COLOSSEUM_ANILIST_REDIRECT_URI must be a fixed loopback HTTP URI with a port")
    endif()

    target_compile_definitions(colosseum PRIVATE
        COLOSSEUM_ANILIST_CLIENT_ID="${colosseum_anilist_client_id}"
        COLOSSEUM_ANILIST_REDIRECT_URI="${colosseum_anilist_redirect_uri}")
    message(STATUS "AniList tracker enabled for this build")
else()
    message(STATUS "AniList tracker disabled: registration is not configured")
endif()
if(COLOSSEUM_TRAKT_CLIENT_ID OR COLOSSEUM_TRAKT_TOKEN_BROKER_URL)
    if(NOT COLOSSEUM_TRAKT_CLIENT_ID MATCHES "^[A-Za-z0-9_-]+$"
       OR NOT COLOSSEUM_TRAKT_TOKEN_BROKER_URL MATCHES "^https://[^/?#@ ]+"
       OR COLOSSEUM_TRAKT_TOKEN_BROKER_URL MATCHES "[\"\\\\; \t\r\n?#@]")
        message(FATAL_ERROR "Direct Trakt requires a public client_id and a valid HTTPS token broker URL")
    endif()
    target_compile_definitions(colosseum PRIVATE
        COLOSSEUM_TRAKT_CLIENT_ID="${COLOSSEUM_TRAKT_CLIENT_ID}"
        COLOSSEUM_TRAKT_TOKEN_BROKER_URL="${COLOSSEUM_TRAKT_TOKEN_BROKER_URL}")
    message(STATUS "Direct Trakt enabled for this build")
else()
    message(STATUS "Direct Trakt disabled: registration and token broker are not configured")
endif()
if(COLOSSEUM_UPDATE_TESTING)
    target_compile_definitions(colosseum PRIVATE COLOSSEUM_UPDATE_TESTING=1)
    if(COLOSSEUM_UPDATE_TEST_FEED_URL)
        target_compile_definitions(colosseum PRIVATE
            COLOSSEUM_UPDATE_TEST_FEED_URL="${COLOSSEUM_UPDATE_TEST_FEED_URL}")
    endif()
endif()
# The standalone QA launchers configure this project directly, including when
# reusing an older cache with an empty origin. Match the release catalogue.
if(ANDROID AND COLOSSEUM_ANDROID_APPLICATION_ID STREQUAL "world.getcolosseum.app.v160qa"
   AND COLOSSEUM_CONTENT_API_URL STREQUAL "")
    set(COLOSSEUM_CONTENT_API_URL "https://colosseum-content-api.colosseum-watchparty-relay.workers.dev"
        CACHE STRING "Colosseum content API HTTPS origin" FORCE)
endif()
if(COLOSSEUM_CONTENT_API_URL)
    if(NOT COLOSSEUM_CONTENT_API_URL MATCHES "^https://[A-Za-z0-9.-]+(:[0-9]+)?$")
        message(FATAL_ERROR "COLOSSEUM_CONTENT_API_URL must be an HTTPS origin without credentials or path")
    endif()
    target_compile_definitions(colosseum PRIVATE COLOSSEUM_CONTENT_API_URL="${COLOSSEUM_CONTENT_API_URL}")
endif()
if(COLOSSEUM_ENABLE_COLLECTIONS_TEST_FIXTURES AND NOT ANDROID)
    target_compile_definitions(colosseum PRIVATE COLOSSEUM_ENABLE_COLLECTIONS_TEST_FIXTURES=1)
endif()
if(COLOSSEUM_RATINGS_REVIEWS_TESTING)
    target_compile_definitions(colosseum PRIVATE COLOSSEUM_RATINGS_REVIEWS_TESTING=1)
    target_sources(colosseum PRIVATE
        "${CMAKE_CURRENT_SOURCE_DIR}/../tests/fixtures/ratings_reviews/ratings_reviews_test_resources.qrc")
endif()
if(COLOSSEUM_NO_ACCOUNT_EDITION)
    target_compile_definitions(colosseum PRIVATE COLOSSEUM_NO_ACCOUNT_EDITION=1)
endif()
if(COLOSSEUM_ACCOUNT_SERVICE_URL)
    # AccountHttpTransport::isAllowedBaseUrl accepts https anywhere but http only
    # on loopback. Anything else compiles fine and then fails every account
    # request at runtime with "The account service configuration is invalid",
    # which is exactly the shipped-1.1.4 failure this seam exists to end — so
    # reject it here rather than baking an unusable endpoint into a release.
    if(COLOSSEUM_ACCOUNT_SERVICE_URL MATCHES "^https://[^/:]")
        set(colosseum_account_url_usable TRUE)
    elseif(COLOSSEUM_ACCOUNT_SERVICE_URL MATCHES
           "^http://(localhost|127[.]0[.]0[.]1|\\[::1\\])([:/]|$)")
        set(colosseum_account_url_usable TRUE)
    else()
        set(colosseum_account_url_usable FALSE)
    endif()
    if(NOT colosseum_account_url_usable)
        message(FATAL_ERROR
            "COLOSSEUM_ACCOUNT_SERVICE_URL=\"${COLOSSEUM_ACCOUNT_SERVICE_URL}\" is not a usable "
            "account endpoint. Use https://<host>, or http:// on localhost/127.0.0.1/[::1] for "
            "local runs against tests/mock-account-service.")
    endif()
    target_compile_definitions(colosseum PRIVATE
        COLOSSEUM_ACCOUNT_SERVICE_URL="${COLOSSEUM_ACCOUNT_SERVICE_URL}")
    message(STATUS "Account service baked in: ${COLOSSEUM_ACCOUNT_SERVICE_URL}")
endif()
target_link_libraries(colosseum PRIVATE colosseum_home_servers colosseum_account_credentials
    Qt6::Quick Qt6::Network Qt6::Qml Qt6::Gui Qt6::Sql Qt6::Concurrent
    Qt6::WebSockets colosseum_libtorrent
)
if(NOT ANDROID)
    # Desktop-only links: the Android Qt kit ships no WebEngine/MpvQt. MediaAdmissionProbe
    # links libmpv directly, not via MpvQt (Slice 8); Feria (Portico/WebEngineQuick) is
    # desktop-only too, so its target stays off the Android graph. Qt WebEngine is
    # Feria's only engine (Hemanth, 2026-12-06: "webview2 goes, qtwebengine only").
    target_link_libraries(colosseum PRIVATE MpvQt::MpvQt
        Qt6::WebEngineQuick Qt6::WebChannel
        ${Libmpv_LIBRARIES})

    if(CMAKE_SYSTEM_NAME STREQUAL "Linux")
        find_package(X11 QUIET)
        if(TARGET X11::xcb)
            target_link_libraries(colosseum PRIVATE X11::xcb)
            target_compile_definitions(colosseum PRIVATE COLOSSEUM_MPV_X11)
        endif()
    endif()

    add_subdirectory(feria)
    target_link_libraries(colosseum PRIVATE feria_discovery)
endif()
# Function 0001 bootstrap contract: bind the native executable to the exact QML
# tree present when it was built. Normal startup refuses a live QML tree whose
# fingerprint differs; explicit dev/test QML overrides bypass this production gate.
add_custom_command(TARGET colosseum POST_BUILD
    COMMAND ${CMAKE_COMMAND}
            "-DQML_ROOT=${CMAKE_CURRENT_SOURCE_DIR}/../qml"
            "-DOUTPUT_FILE=$<TARGET_FILE_DIR:colosseum>/qml-build.manifest"
            -P "${CMAKE_CURRENT_SOURCE_DIR}/bootstrap/write_qml_build_manifest.cmake"
    VERBATIM)
# Source-tree launchers need the manifest refreshed even when only runtime QML
# changed and the native executable itself is already up to date. This target
# remains always out-of-date, but runs only after the native target succeeds.
add_custom_target(colosseum_runtime_ready
    COMMAND ${CMAKE_COMMAND} -E make_directory "$<TARGET_FILE_DIR:colosseum>/scripts/vinyl"
    COMMAND ${CMAKE_COMMAND} -E copy_if_different "${CMAKE_CURRENT_SOURCE_DIR}/../scripts/vinyl/provider.py" "$<TARGET_FILE_DIR:colosseum>/scripts/vinyl/provider.py"
    COMMAND ${CMAKE_COMMAND}
            "-DQML_ROOT=${CMAKE_CURRENT_SOURCE_DIR}/../qml"
            "-DOUTPUT_FILE=$<TARGET_FILE_DIR:colosseum>/qml-build.manifest"
            -P "${CMAKE_CURRENT_SOURCE_DIR}/bootstrap/write_qml_build_manifest.cmake"
    DEPENDS colosseum
    VERBATIM)
if(WIN32)
    # Windows exe/taskbar icon (colosseum.ico) + Windows-only system libs (arc-17 Linux port:
    # both are meaningless off Windows, so they move here instead of the shared source/link list).
    target_sources(colosseum PRIVATE app_icon.rc
        devtools/DockScreenshot.cpp devtools/DockScreenshot.h
        devtools/DockVideoRecorder.cpp devtools/DockVideoRecorder.h
        devtools/ProcessLoopbackAudio.cpp devtools/ProcessLoopbackAudio.h)
    target_link_libraries(colosseum PRIVATE advapi32 user32 ole32 mmdevapi)
    set_target_properties(colosseum PROPERTIES WIN32_EXECUTABLE TRUE)
endif()


# Vinyl local files use Vault identity; the optional catalogue helper has an
# app-owned runtime. A missing online dependency never disables local listening.
# Music acquisition reuses the existing scoped StreamServer transport.
target_sources(colosseum PRIVATE
    vinyl/VinylLocalSource.h vinyl/VinylLocalSource.cpp
    vinyl/VinylMusicMetadata.h vinyl/VinylMusicMetadata.cpp
    vinyl/VinylCatalogueSource.h vinyl/VinylCatalogueSource.cpp
    vinyl/VinylProvider.h
    vinyl/VinylResolverAddon.h vinyl/VinylResolverAddon.cpp
    torrent/MusicTorrentQueryPlanner.h torrent/MusicTorrentQueryPlanner.cpp)
if(NOT COLOSSEUM_ANDROID_NUVIO_BACKEND)
    target_sources(colosseum PRIVATE vinyl/VinylTorrentProvider.h vinyl/VinylTorrentProvider.cpp)
endif()
include("${CMAKE_CURRENT_SOURCE_DIR}/vinyl/backend/CMakeLists.txt")
target_sources(colosseum_vinyl_backend PRIVATE vinyl/VinylSourcePool.cpp
    torrent/MusicTorrentMatcher.h torrent/MusicTorrentMatcher.cpp)
add_library(colosseum_vinyl_app STATIC
    vinyl/VinylGeniusService.h vinyl/VinylGeniusService.cpp
    vinyl/VinylLyricsService.h vinyl/VinylLyricsService.cpp
    vinyl/VinylRecommendationService.h vinyl/VinylRecommendationService.cpp vinyl/VinylRecommendationHome.cpp
    vinyl/VinylHomeListening.h vinyl/VinylHomeListening.cpp
    vinyl/VinylRecommendationHistory.h vinyl/VinylRecommendationHistory.cpp
    vinyl/VinylBackendSession.h vinyl/VinylBackendSession.cpp)
target_include_directories(colosseum_vinyl_app PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}")
target_link_libraries(colosseum_vinyl_app PUBLIC colosseum_vinyl_backend PRIVATE
    Qt6::Core Qt6::Gui Qt6::Network Qt6::Qml Qt6::Quick Qt6::Sql)
if(NOT ANDROID)
    target_link_libraries(colosseum_vinyl_app PRIVATE MpvQt::MpvQt)
endif()
if(MSVC)
    target_compile_options(colosseum_vinyl_app PRIVATE /utf-8)
endif()
target_link_libraries(colosseum PRIVATE colosseum_vinyl_app)
if(TARGET colosseum_nuvio)
    target_link_libraries(colosseum PRIVATE colosseum_nuvio)
endif()

if(NOT ANDROID)
# Desktop-only harness and Player 2 estate: none of this is configured for Android.
add_executable(platform_services_harness
    ../tests/platform_services_harness.cpp
    account/AccountCredentialStoreFactory.cpp
    account/AccountCredentialStoreFactory.h
    account/AndroidAccountCredentialStore.cpp
    account/AndroidAccountCredentialStore.h
    account/AndroidJniSecureStorageBackend.cpp
    account/AndroidJniSecureStorageBackend.h
    account/AndroidSecureStorageBackend.h
    account/AccountDeviceIdentity.cpp
    account/AccountDeviceIdentity.h
    platform/AndroidWindowModeAdapter.cpp
    platform/AndroidWindowModeAdapter.h
    platform/PlatformKind.cpp
    platform/PlatformKind.h
    platform/PlatformRuntime.cpp
    platform/PlatformRuntime.h
    platform/BackgroundDownloadPolicy.h)
target_include_directories(platform_services_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(platform_services_harness PRIVATE colosseum_account_credentials Qt6::Core Qt6::Gui Qt6::Quick)
if(WIN32)
    target_sources(platform_services_harness PRIVATE
        account/WindowsAccountCredentialStore.h
        account/WindowsAccountSensitiveClipboard.cpp
        account/WindowsAccountSensitiveClipboard.h)
    target_link_libraries(platform_services_harness PRIVATE advapi32)
endif()
add_executable(tankoyomi_script_provider_transport_harness
    engine/TankoyomiNetworkPolicy.cpp
    engine/TankoyomiNetworkPolicy.h
    engine/TankoyomiScriptProvider.cpp
    ../tests/tankoyomi_script_provider_transport_harness.cpp
    engine/TankoyomiScriptProvider.h
    engine/MangaImageHostResolver.cpp
    engine/MangaImageHostResolver.h
)
target_include_directories(tankoyomi_script_provider_transport_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(tankoyomi_script_provider_transport_harness PRIVATE Qt6::Core Qt6::Network Qt6::Qml)

add_executable(tankoyomi_series_matcher_harness
    engine/TankoyomiSeriesMatcher.cpp
    engine/TankoyomiSeriesMatcher.h
    ../tests/tankoyomi_series_matcher_harness.cpp)
target_include_directories(tankoyomi_series_matcher_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(tankoyomi_series_matcher_harness PRIVATE Qt6::Core)

add_executable(tankoyomi_worker_transport_harness
    ../tests/tankoyomi_worker_transport_harness.cpp
    engine/TankoyomiScriptProvider.cpp
    engine/TankoyomiScriptProvider.h
    engine/MangaImageHostResolver.cpp
    engine/MangaImageHostResolver.h
    engine/TankoyomiNetworkPolicy.cpp)
target_include_directories(tankoyomi_worker_transport_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(tankoyomi_worker_transport_harness PRIVATE Qt6::Core Qt6::Network Qt6::Qml)

add_executable(tankoyomi_network_policy_harness
    engine/TankoyomiNetworkPolicy.cpp
    engine/TankoyomiNetworkPolicy.h
    ../tests/tankoyomi_network_policy_harness.cpp)
target_include_directories(tankoyomi_network_policy_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(tankoyomi_network_policy_harness PRIVATE Qt6::Core Qt6::Network)

add_executable(tankoyomi_provider_registry_harness
    ../tests/tankoyomi_provider_registry_harness.cpp
    engine/TankoyomiProviderRegistry.cpp
    engine/TankoyomiProviderRegistry.h)
target_include_directories(tankoyomi_provider_registry_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(tankoyomi_provider_registry_harness PRIVATE Qt6::Core)

add_executable(tankoyomi_configuration_store_harness
    ../tests/tankoyomi_configuration_store_harness.cpp
    engine/TankoyomiConfigurationStore.cpp
    engine/TankoyomiConfigurationStore.h
    engine/TankoyomiProviderRegistry.cpp
    engine/TankoyomiProviderRegistry.h)
target_include_directories(tankoyomi_configuration_store_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(tankoyomi_configuration_store_harness PRIVATE Qt6::Core)

add_executable(tankoyomi_identity_harness
    ../tests/tankoyomi_identity_harness.cpp
    engine/TankoyomiIdentity.cpp
    engine/TankoyomiIdentity.h)
target_include_directories(tankoyomi_identity_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(tankoyomi_identity_harness PRIVATE Qt6::Core)

add_executable(tankoyomi_service_runtime_harness
    engine/TankoyomiSeriesMatcher.cpp
    engine/TankoyomiSeriesMatcher.h
    engine/TankoyomiNetworkPolicy.cpp
    engine/TankoyomiNetworkPolicy.h
    ../tests/tankoyomi_service_runtime_harness.cpp
    engine/MangaPageTransport.cpp
    engine/MangaPageTransport.h
    engine/TankoyomiChapterService.cpp
    engine/TankoyomiChapterService.h
    engine/TankoyomiConfigurationStore.cpp
    engine/TankoyomiConfigurationStore.h
    engine/TankoyomiIdentity.cpp
    engine/TankoyomiIdentity.h
    engine/TankoyomiProviderRegistry.cpp
    engine/TankoyomiProviderRegistry.h
    engine/TankoyomiScriptProvider.cpp
    engine/TankoyomiScriptProvider.h
    engine/MangaImageHostResolver.cpp
    engine/MangaImageHostResolver.h
)
target_include_directories(tankoyomi_service_runtime_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(tankoyomi_service_runtime_harness PRIVATE Qt6::Core Qt6::Network Qt6::Qml)
qt_add_resources(tankoyomi_service_runtime_harness "tankoyomi_service_runtime_resources"
    PREFIX "/"
    BASE "${CMAKE_CURRENT_SOURCE_DIR}/../extensions"
    FILES ${TANKOYOMI_RESOURCE_FILES})

add_executable(tankoyomi_service_configuration_harness
    engine/TankoyomiSeriesMatcher.cpp
    engine/TankoyomiSeriesMatcher.h
    engine/TankoyomiNetworkPolicy.cpp
    engine/TankoyomiNetworkPolicy.h
    ../tests/tankoyomi_service_configuration_harness.cpp
    engine/TankoyomiChapterService.cpp
    engine/TankoyomiChapterService.h
    engine/TankoyomiConfigurationStore.cpp
    engine/TankoyomiConfigurationStore.h
    engine/TankoyomiIdentity.cpp
    engine/TankoyomiIdentity.h
    engine/TankoyomiProviderRegistry.cpp
    engine/TankoyomiProviderRegistry.h
    engine/TankoyomiScriptProvider.cpp
    engine/TankoyomiScriptProvider.h
    engine/MangaImageHostResolver.cpp
    engine/MangaImageHostResolver.h
)
target_include_directories(tankoyomi_service_configuration_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(tankoyomi_service_configuration_harness PRIVATE Qt6::Core Qt6::Network Qt6::Qml)
qt_add_resources(tankoyomi_service_configuration_harness "tankoyomi_service_configuration_resources"
    PREFIX "/"
    BASE "${CMAKE_CURRENT_SOURCE_DIR}/../extensions"
    FILES ${TANKOYOMI_RESOURCE_FILES})
add_executable(tankoyomi_provider_attempt_timeout_harness
    engine/TankoyomiSeriesMatcher.cpp
    engine/TankoyomiSeriesMatcher.h
    engine/TankoyomiNetworkPolicy.cpp
    engine/TankoyomiNetworkPolicy.h
    ../tests/tankoyomi_provider_attempt_timeout_harness.cpp
    engine/TankoyomiChapterService.cpp
    engine/TankoyomiChapterService.h
    engine/TankoyomiConfigurationStore.cpp
    engine/TankoyomiConfigurationStore.h
    engine/TankoyomiIdentity.cpp
    engine/TankoyomiIdentity.h
    engine/TankoyomiProviderRegistry.cpp
    engine/TankoyomiProviderRegistry.h
    engine/TankoyomiScriptProvider.cpp
    engine/TankoyomiScriptProvider.h
    engine/MangaImageHostResolver.cpp
    engine/MangaImageHostResolver.h
)
target_include_directories(tankoyomi_provider_attempt_timeout_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(tankoyomi_provider_attempt_timeout_harness PRIVATE Qt6::Core Qt6::Network Qt6::Qml)
qt_add_resources(tankoyomi_provider_attempt_timeout_harness "tankoyomi_attempt_timeout_resources"
    PREFIX "/tankoyomi"
    BASE "${CMAKE_CURRENT_SOURCE_DIR}/../tests/fixtures/tankoyomi/attempt-timeout"
    FILES
        "${CMAKE_CURRENT_SOURCE_DIR}/../tests/fixtures/tankoyomi/attempt-timeout/manifest.json"
        "${CMAKE_CURRENT_SOURCE_DIR}/../tests/fixtures/tankoyomi/attempt-timeout/languages/es/first.js"
        "${CMAKE_CURRENT_SOURCE_DIR}/../tests/fixtures/tankoyomi/attempt-timeout/languages/es/second.js"
        "${CMAKE_CURRENT_SOURCE_DIR}/../tests/fixtures/tankoyomi/attempt-timeout/languages/en/english.js"
)

add_executable(tankoyomi_provider_live_harness
    engine/TankoyomiSeriesMatcher.cpp
    engine/TankoyomiSeriesMatcher.h
    engine/TankoyomiNetworkPolicy.cpp
    engine/TankoyomiNetworkPolicy.h
    ../tests/tankoyomi_provider_live_harness.cpp
    engine/TankoyomiProviderRegistry.cpp
    engine/TankoyomiProviderRegistry.h
    engine/TankoyomiScriptProvider.cpp
    engine/TankoyomiScriptProvider.h
    engine/MangaImageHostResolver.cpp
    engine/MangaImageHostResolver.h
    engine/MangaPageTransport.cpp
    engine/MangaPageTransport.h
    engine/TankoyomiIdentity.cpp
    engine/TankoyomiIdentity.h
    engine/TankoyomiChapterService.cpp
    engine/TankoyomiChapterService.h
    engine/TankoyomiConfigurationStore.cpp
    engine/TankoyomiConfigurationStore.h
)
target_include_directories(tankoyomi_provider_live_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(tankoyomi_provider_live_harness PRIVATE Qt6::Core Qt6::Network Qt6::Qml)
qt_add_resources(tankoyomi_provider_live_harness "tankoyomi_provider_live_resources"
    PREFIX "/"
    BASE "${CMAKE_CURRENT_SOURCE_DIR}/../extensions"
    FILES ${TANKOYOMI_RESOURCE_FILES})
add_executable(update_version_harness
    ../tests/update_version_harness.cpp
    update/UpdateVersion.cpp
    update/UpdateVersion.h
)
target_include_directories(update_version_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(update_version_harness PRIVATE Qt6::Core)

add_executable(update_manifest_trust_harness
    ../tests/update_manifest_trust_harness.cpp
    update/UpdateVersion.cpp
    update/UpdateVersion.h
    update/UpdateManifest.cpp
    update/UpdateManifest.h
    update/WindowsDelta.cpp
    update/WindowsDelta.h
    update/UpdateTrust.cpp
    update/UpdateTrust.h
    update/UpdatePublicKey.h
    update/UpdateTestPublicKey.h
)
target_include_directories(update_manifest_trust_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_compile_definitions(update_manifest_trust_harness PRIVATE COLOSSEUM_UPDATE_TESTING=1)
target_link_libraries(update_manifest_trust_harness PRIVATE Qt6::Core colosseum_update_crypto)

add_executable(update_release_client_harness
    ../tests/update_release_client_harness.cpp
    update/UpdateVersion.cpp
    update/UpdateVersion.h
    update/UpdateManifest.cpp
    update/UpdateManifest.h
    update/WindowsDelta.cpp
    update/WindowsDelta.h
    update/UpdateTrust.cpp
    update/UpdateTrust.h
    update/UpdatePublicKey.h
    update/UpdateTestPublicKey.h
    update/UpdateReleaseClient.cpp
    update/UpdateReleaseClient.h
)
target_include_directories(update_release_client_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_compile_definitions(update_release_client_harness PRIVATE COLOSSEUM_UPDATE_TESTING=1)
target_link_libraries(update_release_client_harness PRIVATE Qt6::Core Qt6::Network colosseum_update_crypto)

# CatalogVaultClient (data-vault adoption, Slice 1, 2026-08-22): keeps the four
# Colosseum-Data catalogue dbs fresh in AppData. Local QTcpServer fixture, no live network.
add_executable(catalog_vault_client_harness
    ../tests/catalog_vault_client_harness.cpp
    engine/CatalogVaultClient.cpp
    engine/CatalogVaultClient.h
)
target_include_directories(catalog_vault_client_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(catalog_vault_client_harness PRIVATE Qt6::Core Qt6::Network)

add_executable(update_download_harness
    ../tests/update_download_harness.cpp
    update/UpdateVersion.cpp
    update/UpdateVersion.h
    update/UpdateCache.cpp
    update/UpdateCache.h
    update/UpdateDownload.cpp
    update/UpdateDownload.h
)
target_include_directories(update_download_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(update_download_harness PRIVATE Qt6::Core Qt6::Network Qt6::Concurrent)

add_executable(update_service_harness
    ../tests/update_service_harness.cpp
    update/UpdateVersion.cpp
    update/UpdateVersion.h
    update/UpdateManifest.cpp
    update/UpdateManifest.h
    update/WindowsDelta.cpp
    update/WindowsDelta.h
    update/UpdateTrust.cpp
    update/UpdateTrust.h
    update/UpdatePublicKey.h
    update/UpdateTestPublicKey.h
    update/InstalledChronicle.cpp
    update/InstalledChronicle.h
    update/UpdateReleaseClient.cpp
    update/UpdateReleaseClient.h
    update/UpdateCache.cpp
    update/UpdateCache.h
    update/UpdateDownload.cpp
    update/UpdateDownload.h
    update/UpdateService.cpp
    update/UpdateService.h
)
target_include_directories(update_service_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_compile_definitions(update_service_harness PRIVATE
    COLOSSEUM_UPDATE_TESTING=1
    COLOSSEUM_UPDATE_FIXTURES_DIR="${CMAKE_CURRENT_SOURCE_DIR}/../tests/lanista_fixtures")
target_link_libraries(update_service_harness PRIVATE Qt6::Core Qt6::Network Qt6::Concurrent colosseum_update_crypto)

add_executable(update_install_bridge_harness
    ../tests/update_install_bridge_harness.cpp
    update/WindowsDelta.cpp
    update/UpdateTrust.cpp
    update/UpdateInstallBridge.cpp
    update/UpdateInstallBridge.h
    update/UpdateCache.cpp
    update/UpdateCache.h
    update/UpdateVersion.cpp
    update/UpdateVersion.h
)
target_include_directories(update_install_bridge_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(update_install_bridge_harness PRIVATE Qt6::Core Qt6::Network colosseum_update_crypto)


add_executable(search_history_store_harness
    ../tests/search_history_store_harness.cpp
    SearchHistoryStore.h
)
target_include_directories(search_history_store_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(search_history_store_harness PRIVATE Qt6::Core)

add_executable(session_store_harness
    ../tests/session_store_harness.cpp
    SessionStore.h
)
target_include_directories(session_store_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(session_store_harness PRIVATE Qt6::Core feria_discovery)

add_executable(background_work_coordinator_harness
    ../tests/background_work_coordinator_harness.cpp
    work/BackgroundWorkCoordinator.cpp
    work/BackgroundWorkCoordinator.h)
target_include_directories(background_work_coordinator_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(background_work_coordinator_harness PRIVATE Qt6::Core)

add_executable(foreground_priority_governor_harness
    ../tests/foreground_priority_governor_harness.cpp
    work/ForegroundPriorityGovernor.cpp
    work/ForegroundPriorityGovernor.h)
target_include_directories(foreground_priority_governor_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(foreground_priority_governor_harness PRIVATE Qt6::Core Qt6::Gui)

add_executable(background_activity_registry_harness
    ../tests/background_activity_registry_harness.cpp
    work/BackgroundActivityRegistry.cpp
    work/BackgroundActivityRegistry.h
    work/BackgroundWorkCoordinator.cpp
    work/BackgroundWorkCoordinator.h)
target_include_directories(background_activity_registry_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(background_activity_registry_harness PRIVATE Qt6::Core)

add_executable(background_work_composition_harness
    ../tests/background_work_composition_harness.cpp
    work/BackgroundActivityRegistry.cpp
    work/BackgroundActivityRegistry.h
    work/BackgroundWorkCoordinator.cpp
    work/BackgroundWorkCoordinator.h)
target_include_directories(background_work_composition_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(background_work_composition_harness PRIVATE Qt6::Core Qt6::Qml)

add_executable(model_manifest_harness
    ../tests/model_manifest_harness.cpp
    models/ModelManifest.cpp
    models/ModelManifest.h)
target_include_directories(model_manifest_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(model_manifest_harness PRIVATE Qt6::Core)

add_executable(reader2_stores_harness
    ../tests/reader2_stores_harness.cpp
    reader/BookStores.cpp
    reader/BookStores.h
)
target_include_directories(reader2_stores_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(reader2_stores_harness PRIVATE Qt6::Core)

add_executable(reader2_bridge_harness
    ../tests/reader2_bridge_harness.cpp
    reader2/Reader2Bridge.cpp
    reader2/Reader2Bridge.h
    reader/BookStores.cpp
    reader/BookStores.h
)
target_include_directories(reader2_bridge_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(reader2_bridge_harness PRIVATE Qt6::Core Qt6::Network)

# F19: Reader2 personal-state isolation. Disposable profile roots prove the
# A -> sealed -> B -> local -> A route and generation-rejected late writes.
add_executable(reader2_profile_privacy_harness
    ../tests/reader2_profile_privacy_harness.cpp
    reader2/Reader2Bridge.cpp
    reader2/Reader2Bridge.h
    reader/BookStores.cpp
    reader/BookStores.h
)
target_include_directories(reader2_profile_privacy_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(reader2_profile_privacy_harness PRIVATE Qt6::Core Qt6::Network)

# F19 companion proof: the production Reader2Bridge binding is compiled in and
# driven by the real ProfileStoreRuntime signals. Keep the explicit-route
# harness above lightweight; this target covers runtime-owned path selection,
# about-to-change ordering, and sealing on runtime loss.
add_executable(reader2_profile_runtime_harness
    ../tests/reader2_profile_runtime_harness.cpp
    reader2/Reader2Bridge.cpp
    reader2/Reader2Bridge.h
    reader/BookStores.cpp
    reader/BookStores.h
    account/ActivityStore.cpp
    account/ActivityStore.h
    account/ActivityProjector.cpp
    account/ActivityProjector.h
    account/ConsumptionHistoryBridge.cpp
    account/ConsumptionHistoryBridge.h
    account/HistoryStore.cpp
    account/HistoryStore.h
    account/SyncOwnershipInventory.cpp
    account/SyncOwnershipInventory.h
    account/SyncPayloadFirewall.cpp
    account/SyncPayloadFirewall.h
    account/LegacyPersonalStateStorage.cpp
    account/LegacyPersonalStateStorage.h
    account/ProfileContext.cpp
    account/ProfileContext.h
    account/ProfilePaths.cpp
    account/ProfilePaths.h
    account/ProfilePreferencesStore.cpp
    account/ProfilePreferencesStore.h
    account/RatingsReviewsConversionMap.cpp
    account/RatingsReviewsConversionMap.h
    NamedCollectionsStore.cpp
    NamedCollectionsStore.h
    account/ProfileStoreRuntime.cpp
    account/ProfileStoreRuntime.h
    ProgressStore.h
    CollectionStore.h
    SearchHistoryStore.h
    AudioPairingStore.h
)
target_sources(reader2_profile_runtime_harness PRIVATE
    account/RatingsReviewsStore.cpp
    account/RatingsReviewsStore.h)
target_include_directories(reader2_profile_runtime_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_sources(reader2_profile_runtime_harness PRIVATE
    account/RatingsReviewsStore.cpp
    account/RatingsReviewsStore.h)
target_compile_definitions(reader2_profile_runtime_harness PRIVATE
    COLOSSEUM_READER2_PROFILE_RUNTIME=1)
target_link_libraries(reader2_profile_runtime_harness PRIVATE
    Qt6::Core Qt6::Gui Qt6::Network Qt6::Qml Qt6::Sql)

# Task 12: audiobook auto-attach on download completion. Offline/deterministic —
# StreamServer is passed nullptr (its .cpp is only Qt Core/Network: QProcess + NAM,
# no libtorrent), so the attach logic is proven without a live download.
add_executable(reader2_autoattach_harness
    ../tests/reader2_autoattach_harness.cpp
    ${COLOSSEUM_AUDIOBOOK_DOWNLOAD_SOURCES}
    AudioPairingStore.h
    player/streamserver.cpp
    player/streamserver.h
    reader/BookStores.cpp
    reader/BookStores.h
)
target_include_directories(reader2_autoattach_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(reader2_autoattach_harness PRIVATE Qt6::Core Qt6::Network)

# Function 0007: focused Reader 2 harness builds must be runnable without first
# building/deploying the full app. Stage their exact Qt runtime dependencies.
if(WIN32)
    add_custom_command(TARGET reader2_stores_harness POST_BUILD
        COMMAND ${CMAKE_COMMAND} -E copy_if_different
                "$<TARGET_FILE:Qt6::Core>"
                "$<TARGET_FILE_DIR:reader2_stores_harness>"
        VERBATIM)
    add_custom_command(TARGET reader2_bridge_harness POST_BUILD
        COMMAND ${CMAKE_COMMAND} -E copy_if_different
                "$<TARGET_FILE:Qt6::Core>"
                "$<TARGET_FILE:Qt6::Network>"
                "$<TARGET_FILE_DIR:reader2_bridge_harness>"
        VERBATIM)
    add_custom_command(TARGET reader2_profile_privacy_harness POST_BUILD
        COMMAND ${CMAKE_COMMAND} -E copy_if_different
                "$<TARGET_FILE:Qt6::Core>"
                "$<TARGET_FILE:Qt6::Network>"
                "$<TARGET_FILE_DIR:reader2_profile_privacy_harness>"
        VERBATIM)
    add_custom_command(TARGET reader2_profile_runtime_harness POST_BUILD
        COMMAND ${CMAKE_COMMAND} -E copy_if_different
                "$<TARGET_FILE:Qt6::Core>"
                "$<TARGET_FILE:Qt6::Network>"
                "$<TARGET_FILE:Qt6::Gui>"
                "$<TARGET_FILE:Qt6::Qml>"
                "$<TARGET_FILE:Qt6::Sql>"
                "$<TARGET_FILE_DIR:reader2_profile_runtime_harness>"
        VERBATIM)
    add_custom_command(TARGET reader2_autoattach_harness POST_BUILD
        COMMAND ${CMAKE_COMMAND} -E copy_if_different
                "$<TARGET_FILE:Qt6::Core>"
                "$<TARGET_FILE:Qt6::Network>"
                "$<TARGET_FILE_DIR:reader2_autoattach_harness>"
        VERBATIM)
endif()

add_executable(progress_store_harness
    ../tests/progress_store_harness.cpp
    ProgressStore.h
)
target_include_directories(progress_store_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(progress_store_harness PRIVATE Qt6::Core)

add_executable(progress_watched_override_harness
    ../tests/progress_watched_override_harness.cpp
    ProgressStore.h
)
target_include_directories(progress_watched_override_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(progress_watched_override_harness PRIVATE Qt6::Core)

add_executable(collection_store_harness
    ../tests/collection_store_harness.cpp
    CollectionStore.h
)
target_include_directories(collection_store_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(collection_store_harness PRIVATE Qt6::Core)

add_executable(loopback_pin_proxy_harness
    ../tests/loopback_pin_proxy_harness.cpp
    net/Ipv4PinStore.cpp
    net/Ipv4PinStore.h
    net/LoopbackPinProxy.cpp
    net/LoopbackPinProxy.h
)
target_include_directories(loopback_pin_proxy_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(loopback_pin_proxy_harness PRIVATE Qt6::Core Qt6::Network)

add_executable(pin_proxy_factory_harness
    ../tests/pin_proxy_factory_harness.cpp
    net/Ipv4PinStore.cpp
    net/Ipv4PinStore.h
    net/PinProxyFactory.h
)
target_include_directories(pin_proxy_factory_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(pin_proxy_factory_harness PRIVATE Qt6::Core Qt6::Network)

add_executable(startup_layout_harness
    ../tests/startup_layout_harness.cpp
    bootstrap/StartupLayout.cpp
    bootstrap/StartupLayout.h
)
target_include_directories(startup_layout_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(startup_layout_harness PRIVATE Qt6::Core)

add_executable(instance_lock_harness
    ../tests/instance_lock_harness.cpp
    bootstrap/InstanceLock.cpp
    bootstrap/InstanceLock.h
)
target_include_directories(instance_lock_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(instance_lock_harness PRIVATE Qt6::Core)

add_executable(app_data_migration_harness
    ../tests/app_data_migration_harness.cpp
    bootstrap/AppDataMigration.cpp
    bootstrap/AppDataMigration.h
)
target_include_directories(app_data_migration_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(app_data_migration_harness PRIVATE Qt6::Core)

add_executable(ipv4_pin_store_harness
    ../tests/ipv4_pin_store_harness.cpp
    net/Ipv4PinStore.cpp
    net/Ipv4PinStore.h
)
target_include_directories(ipv4_pin_store_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(ipv4_pin_store_harness PRIVATE Qt6::Core Qt6::Network)

add_executable(poster_scoreboard_harness
    ../tests/poster_scoreboard_harness.cpp
    net/PosterScoreboard.cpp
    net/PosterScoreboard.h
)
target_include_directories(poster_scoreboard_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(poster_scoreboard_harness PRIVATE Qt6::Core)

# Real CachingNam/CoverDelivery fixture: loopback-only, drives the actual
# createRequest path (admission cap, FIFO queues, 429 ledger, redirect hops).
if(TARGET Qt6::Test)
add_executable(cover_delivery_harness
    ../tests/cover_delivery_harness.cpp
    net/CachingNam.cpp
    net/CachingNam.h
    net/CoverDelivery.cpp
    net/CoverDelivery.h
    net/Ipv4PinStore.cpp
    net/Ipv4PinStore.h
    net/PosterScoreboard.cpp
    net/PosterScoreboard.h
    net/PosterTimingProbe.cpp
    net/PosterTimingProbe.h
    net/BiblioImageDiag.cpp
    net/BiblioImageDiag.h
    third_party/miniz/miniz.c
)
target_include_directories(cover_delivery_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(cover_delivery_harness PRIVATE Qt6::Core Qt6::Network Qt6::Test Qt6::Qml Qt6::Quick)
endif()

add_executable(comic_dls_parse_harness
    ../tests/comic_dls_parse_harness.cpp
    torrent/TankorentHtml.cpp
    torrent/TankorentSite.cpp
    engine/ComicDlsParse.cpp
)
target_include_directories(comic_dls_parse_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(comic_dls_parse_harness PRIVATE Qt6::Core colosseum_lexbor)
target_compile_definitions(comic_dls_parse_harness PRIVATE
    TEST_SITES_DIR="${CMAKE_CURRENT_SOURCE_DIR}/../server/tankorent-worker/sites")

add_executable(book_torrent_ranker_harness
    ../tests/book_torrent_ranker_harness.cpp
    torrent/BookTorrentRanker.cpp
    torrent/BookTorrentRanker.h
)
target_include_directories(book_torrent_ranker_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(book_torrent_ranker_harness PRIVATE Qt6::Core)

# audiobook_torrents_harness -- AudiobookTorrents contract (audio-only rows, ranking,
# stale-handle guard, all-indexers-off) over a mock-indexer search service; no network.
add_executable(audiobook_torrents_harness
    ../tests/audiobook_torrents_harness.cpp
    torrent/AudiobookTorrents.cpp
    torrent/AudiobookTorrents.h
    torrent/BookTorrentRanker.cpp
    torrent/BookTorrentRanker.h
    torrent/TankorentSearchService.cpp
    torrent/TankorentSite.cpp
    torrent/TankorentHtml.cpp
    torrent/TankorentHtml.h
    torrent/TankorentSiteResolver.cpp
    torrent/TankorentSiteResolver.h
    torrent/TankorentSite.h
    torrent/TankorentSiteIndexer.cpp
    torrent/TankorentSiteIndexer.h
    torrent/TankorentSiteSync.cpp
    torrent/TankorentSiteSync.h
    torrent/TankorentSearchService.h
    torrent/TankorentWorkerIndexer.cpp
    torrent/TankorentWorkerIndexer.h
    torrent/TorrentIndexer.cpp
    torrent/TorrentIndexer.h
)
target_link_libraries(audiobook_torrents_harness PRIVATE colosseum_lexbor)
target_include_directories(audiobook_torrents_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(audiobook_torrents_harness PRIVATE Qt6::Core Qt6::Network)

add_executable(book_torrent_filepicker_harness
    ../tests/book_torrent_filepicker_harness.cpp
    torrent/BookTorrentFilePicker.cpp
    torrent/BookTorrentFilePicker.h
)
target_include_directories(book_torrent_filepicker_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(book_torrent_filepicker_harness PRIVATE Qt6::Core)

add_executable(comic_torrent_filepicker_harness
    ../tests/comic_torrent_filepicker_harness.cpp
    torrent/ComicTorrentFilePicker.cpp
    torrent/ComicTorrentFilePicker.h
)
target_include_directories(comic_torrent_filepicker_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(comic_torrent_filepicker_harness PRIVATE Qt6::Core)

add_executable(comic_torrent_ranker_harness
    ../tests/comic_torrent_ranker_harness.cpp
    torrent/ComicTorrentRanker.cpp
    torrent/ComicTorrentRanker.h
    torrent/ComicEditionIdentity.cpp
    torrent/ComicEditionIdentity.h
    torrent/ComicCoverage.cpp
    torrent/ComicCoverage.h
    torrent/ComicUploaderTrust.cpp
    torrent/ComicUploaderTrust.h
    app_resources.qrc
)
target_include_directories(comic_torrent_ranker_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(comic_torrent_ranker_harness PRIVATE Qt6::Core)

add_executable(comic_torrent_query_planner_harness
    ../tests/comic_torrent_query_planner_harness.cpp
    torrent/ComicTorrentQueryPlanner.cpp
    torrent/ComicTorrentQueryPlanner.h
)
target_include_directories(comic_torrent_query_planner_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(comic_torrent_query_planner_harness PRIVATE Qt6::Core)

add_executable(comic_edition_identity_harness
    ../tests/comic_edition_identity_harness.cpp
    torrent/ComicEditionIdentity.cpp
    torrent/ComicEditionIdentity.h
)
target_include_directories(comic_edition_identity_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(comic_edition_identity_harness PRIVATE Qt6::Core)

# Manifest-selection decision: safe payload isolation inside a chosen pack
# (spec 2026-07-15 "Manifest selection").
add_executable(comic_edition_file_selector_harness
    ../tests/comic_edition_file_selector_harness.cpp
    torrent/ComicEditionFileSelector.cpp
    torrent/ComicEditionFileSelector.h
    torrent/ComicEditionIdentity.cpp
    torrent/ComicEditionIdentity.h
    torrent/ComicCoverage.cpp
    torrent/ComicCoverage.h
)
target_include_directories(comic_edition_file_selector_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(comic_edition_file_selector_harness PRIVATE Qt6::Core)

# Restart-safe collected-edition request ledger (spec 2026-07-15 "Durable
# shared-infohash transport" -> ComicRequestLedger). Pure QSaveFile/QJson
# persistence, ported from the proven MangaVolumeRequestLedger discipline.
add_executable(comic_request_ledger_harness
    ../tests/comic_request_ledger_harness.cpp
    torrent/ComicRequestLedger.cpp
    torrent/ComicRequestLedger.h
    torrent/ComicEditionIdentity.cpp
    torrent/ComicEditionIdentity.h
)
target_include_directories(comic_request_ledger_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(comic_request_ledger_harness PRIVATE Qt6::Core)

# Assembly: selected payload (single archive / issue-archive set / loose-image
# subtree / confirmed combined archive) -> one validated page staging dir,
# never publishing partial output (spec 2026-07-15 "Assembly and
# publication"). Only needs ComicEditionFileSelector.h's POD types (enum +
# struct) — no linkage against ComicEditionFileSelector.cpp/ComicEditionIdentity
# is required since this harness never calls into that selection logic.
add_executable(comic_edition_assembler_harness
    ../tests/comic_edition_assembler_harness.cpp
    engine/ComicEditionAssembler.cpp
    engine/ComicEditionAssembler.h
)
target_include_directories(comic_edition_assembler_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_compile_definitions(comic_edition_assembler_harness PRIVATE
    COMICS_PACK_FIXTURES_DIR="${CMAKE_CURRENT_SOURCE_DIR}/../tests/fixtures/comics-pack")
target_link_libraries(comic_edition_assembler_harness PRIVATE Qt6::Core)

# Coverage grammar + uploader trust reader (spec 2026-07-15 "Coverage and
# trust"). app_resources.qrc is listed as a source so AUTORCC compiles the
# bundled comics_uploader_trust.json into THIS harness too — otherwise
# ComicUploaderTrust::load() would find no ":/tankorent/..." resource here.
add_executable(comic_coverage_trust_harness
    ../tests/comic_coverage_trust_harness.cpp
    torrent/ComicCoverage.cpp
    torrent/ComicCoverage.h
    torrent/ComicEditionIdentity.cpp
    torrent/ComicEditionIdentity.h
    torrent/ComicUploaderTrust.cpp
    torrent/ComicUploaderTrust.h
    app_resources.qrc
)
target_include_directories(comic_coverage_trust_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(comic_coverage_trust_harness PRIVATE Qt6::Core)

add_executable(comic_torrent_magnet_harness
    ../tests/comic_torrent_magnet_harness.cpp
    torrent/ComicTorrentMagnet.h
)
target_include_directories(comic_torrent_magnet_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(comic_torrent_magnet_harness PRIVATE Qt6::Core)

add_executable(comic_torrent_seed_harness
    ../tests/comic_torrent_seed_harness.cpp
)
target_include_directories(comic_torrent_seed_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(comic_torrent_seed_harness PRIVATE Qt6::Core colosseum_libtorrent)

# Task 11 (real-engine DLTEST gate): a legal loopback seeder for the
# select->download->assemble->publish->restart chain's Compendium/issue-set/
# shared-infohash/restart-replay scenarios. Needs libtorrent — same
# colosseum_libtorrent INTERFACE target as its single-file sibling above
# (this build FATAL_ERRORs already if libtorrent is missing, so there is no
# separate CMake-level HAS_LIBTORRENT branch to gate; the .cpp itself carries
# no #ifdef because it always builds alongside the rest of this torrent code).
add_executable(comic_torrent_pack_seed_harness
    ../tests/comic_torrent_pack_seed_harness.cpp
)
target_include_directories(comic_torrent_pack_seed_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(comic_torrent_pack_seed_harness PRIVATE Qt6::Core colosseum_libtorrent)

# Task 2 (CBZ-in-place plan): Entry::archive, atomic saveIndex(), fixed
# loadIndex() prune. Links the same comics stack as comic_downloader_ingest_
# harness for the same reason (ComicDownloader.cpp transitively requires
# ComicTorrents.cpp -> TorrentEngine.cpp/colosseum_libtorrent to link).
add_executable(comic_downloader_archive_ingest_harness
    ../tests/comic_downloader_archive_ingest_harness.cpp
    engine/ComicDownloader.cpp
    engine/ComicDownloader.h
    engine/ComicCoverId.cpp        # downloadedIssues() calls buildComicCoverId() -- Core-only, Task 3
    engine/ComicCoverId.h
    engine/CbzArchive.cpp          # ComicDownloader.cpp calls probe()/writeImagesAtomic() directly, Task 4
    engine/CbzArchive.h
    third_party/miniz/miniz.c
    engine/ComicDlsParse.cpp
    engine/ComicDlsParse.h
    engine/ComicEditionAssembler.cpp
    engine/ComicEditionAssembler.h
    torrent/ComicTorrents.cpp
    torrent/ComicTorrents.h
    torrent/ComicTorrentDownloader.cpp
    torrent/ComicTorrentDownloader.h
    torrent/ComicEditionFileSelector.cpp
    torrent/ComicEditionFileSelector.h
    torrent/ComicRequestLedger.cpp
    torrent/ComicRequestLedger.h
    torrent/ComicTorrentFilePicker.cpp
    torrent/ComicTorrentFilePicker.h
    torrent/ComicTorrentRanker.cpp
    torrent/ComicTorrentRanker.h
    torrent/ComicEditionIdentity.cpp
    torrent/ComicEditionIdentity.h
    torrent/ComicCoverage.cpp
    torrent/ComicCoverage.h
    torrent/ComicUploaderTrust.cpp
    torrent/ComicUploaderTrust.h
    torrent/ComicTorrentQueryPlanner.cpp
    torrent/ComicTorrentQueryPlanner.h
    torrent/TankorentSearchService.cpp
    torrent/TankorentSite.cpp
    torrent/TankorentHtml.cpp
    torrent/TankorentHtml.h
    torrent/TankorentSiteResolver.cpp
    torrent/TankorentSiteResolver.h
    torrent/TankorentSite.h
    torrent/TankorentSiteIndexer.cpp
    torrent/TankorentSiteIndexer.h
    torrent/TankorentSiteSync.cpp
    torrent/TankorentSiteSync.h
    torrent/TankorentSearchService.h
    torrent/TankorentWorkerIndexer.cpp
    torrent/TankorentWorkerIndexer.h
    torrent/TorrentIndexer.cpp
    torrent/TorrentIndexer.h
    torrent/engine/TorrentEngine.cpp
    torrent/engine/TorrentEngine.h
    torrent/engine/DebugLogBuffer.cpp
    torrent/engine/DebugLogBuffer.h
    app_resources.qrc
)
target_link_libraries(comic_downloader_archive_ingest_harness PRIVATE colosseum_lexbor)
target_compile_definitions(comic_downloader_archive_ingest_harness PRIVATE
    TEST_SITES_DIR="${CMAKE_CURRENT_SOURCE_DIR}/../server/tankorent-worker/sites")
target_include_directories(comic_downloader_archive_ingest_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(comic_downloader_archive_ingest_harness PRIVATE Qt6::Core Qt6::Network Qt6::Concurrent Qt6::Gui colosseum_libtorrent)

# Task 7 (CBZ-in-place plan): boot-time legacy migration -- migrateLegacyComics
# InPlace() runs from loadIndex(). Same comics-stack source list + links as the
# archive-ingest harness (ComicDownloader.cpp transitively requires
# ComicTorrents.cpp -> TorrentEngine.cpp/colosseum_libtorrent to link).
add_executable(comic_downloader_legacy_migration_harness
    ../tests/comic_downloader_legacy_migration_harness.cpp
    engine/ComicDownloader.cpp
    engine/ComicDownloader.h
    engine/ComicCoverId.cpp        # downloadedIssues() calls buildComicCoverId() -- Core-only, Task 3
    engine/ComicCoverId.h
    engine/CbzArchive.cpp          # ComicDownloader.cpp calls probe()/writeImagesAtomic() directly, Task 4
    engine/CbzArchive.h
    third_party/miniz/miniz.c
    engine/ComicDlsParse.cpp
    engine/ComicDlsParse.h
    engine/ComicEditionAssembler.cpp
    engine/ComicEditionAssembler.h
    torrent/ComicTorrents.cpp
    torrent/ComicTorrents.h
    torrent/ComicTorrentDownloader.cpp
    torrent/ComicTorrentDownloader.h
    torrent/ComicEditionFileSelector.cpp
    torrent/ComicEditionFileSelector.h
    torrent/ComicRequestLedger.cpp
    torrent/ComicRequestLedger.h
    torrent/ComicTorrentFilePicker.cpp
    torrent/ComicTorrentFilePicker.h
    torrent/ComicTorrentRanker.cpp
    torrent/ComicTorrentRanker.h
    torrent/ComicEditionIdentity.cpp
    torrent/ComicEditionIdentity.h
    torrent/ComicCoverage.cpp
    torrent/ComicCoverage.h
    torrent/ComicUploaderTrust.cpp
    torrent/ComicUploaderTrust.h
    torrent/ComicTorrentQueryPlanner.cpp
    torrent/ComicTorrentQueryPlanner.h
    torrent/TankorentSearchService.cpp
    torrent/TankorentSite.cpp
    torrent/TankorentHtml.cpp
    torrent/TankorentHtml.h
    torrent/TankorentSiteResolver.cpp
    torrent/TankorentSiteResolver.h
    torrent/TankorentSite.h
    torrent/TankorentSiteIndexer.cpp
    torrent/TankorentSiteIndexer.h
    torrent/TankorentSiteSync.cpp
    torrent/TankorentSiteSync.h
    torrent/TankorentSearchService.h
    torrent/TankorentWorkerIndexer.cpp
    torrent/TankorentWorkerIndexer.h
    torrent/TorrentIndexer.cpp
    torrent/TorrentIndexer.h
    torrent/engine/TorrentEngine.cpp
    torrent/engine/TorrentEngine.h
    torrent/engine/DebugLogBuffer.cpp
    torrent/engine/DebugLogBuffer.h
    app_resources.qrc
)
target_link_libraries(comic_downloader_legacy_migration_harness PRIVATE colosseum_lexbor)
target_include_directories(comic_downloader_legacy_migration_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(comic_downloader_legacy_migration_harness PRIVATE Qt6::Core Qt6::Network Qt6::Concurrent Qt6::Gui colosseum_libtorrent)

add_executable(comic_downloader_ingest_harness
    ../tests/comic_downloader_ingest_harness.cpp
    engine/ComicDownloader.cpp
    engine/ComicDownloader.h
    engine/ComicCoverId.cpp        # downloadedIssues() calls buildComicCoverId() -- Core-only, Task 3
    engine/ComicCoverId.h
    engine/CbzArchive.cpp          # ComicDownloader.cpp calls probe()/writeImagesAtomic() directly, Task 4
    engine/CbzArchive.h
    third_party/miniz/miniz.c
    engine/ComicDlsParse.cpp
    engine/ComicDlsParse.h
    engine/ComicEditionAssembler.cpp
    engine/ComicEditionAssembler.h
    torrent/ComicTorrents.cpp
    torrent/ComicTorrents.h
    torrent/ComicTorrentDownloader.cpp
    torrent/ComicTorrentDownloader.h
    torrent/ComicEditionFileSelector.cpp
    torrent/ComicEditionFileSelector.h
    torrent/ComicRequestLedger.cpp
    torrent/ComicRequestLedger.h
    torrent/ComicTorrentFilePicker.cpp
    torrent/ComicTorrentFilePicker.h
    torrent/ComicTorrentRanker.cpp
    torrent/ComicTorrentRanker.h
    torrent/ComicEditionIdentity.cpp
    torrent/ComicEditionIdentity.h
    torrent/ComicCoverage.cpp
    torrent/ComicCoverage.h
    torrent/ComicUploaderTrust.cpp
    torrent/ComicUploaderTrust.h
    torrent/ComicTorrentQueryPlanner.cpp
    torrent/ComicTorrentQueryPlanner.h
    torrent/TankorentSearchService.cpp
    torrent/TankorentSite.cpp
    torrent/TankorentHtml.cpp
    torrent/TankorentHtml.h
    torrent/TankorentSiteResolver.cpp
    torrent/TankorentSiteResolver.h
    torrent/TankorentSite.h
    torrent/TankorentSiteIndexer.cpp
    torrent/TankorentSiteIndexer.h
    torrent/TankorentSiteSync.cpp
    torrent/TankorentSiteSync.h
    torrent/TankorentSearchService.h
    torrent/TankorentWorkerIndexer.cpp
    torrent/TankorentWorkerIndexer.h
    torrent/TorrentIndexer.cpp
    torrent/TorrentIndexer.h
    torrent/engine/TorrentEngine.cpp
    torrent/engine/TorrentEngine.h
    torrent/engine/DebugLogBuffer.cpp
    torrent/engine/DebugLogBuffer.h
    app_resources.qrc
)
target_link_libraries(comic_downloader_ingest_harness PRIVATE colosseum_lexbor)
target_compile_definitions(comic_downloader_ingest_harness PRIVATE
    TEST_SITES_DIR="${CMAKE_CURRENT_SOURCE_DIR}/../server/tankorent-worker/sites")
target_include_directories(comic_downloader_ingest_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(comic_downloader_ingest_harness PRIVATE Qt6::Core Qt6::Network Qt6::Concurrent Qt6::Gui colosseum_libtorrent)

# Multi-volume pack demux harness (Slice 1, 2026-08-06 — see
# docs/superpowers/plans/2026-08-06-comics-multivolume-pack-demux.md).
# At Slice 1 this exercises the volume label parser (engine/ComicPackLabels.h)
# directly + the index Entry round-trip through the REAL loadIndex()/saveIndex()
# (declared on agents/chat.md before this edit landed). The source list mirrors
# comic_downloader_ingest_harness because it drives the same ComicDownloader
# stack; the harness compiles ComicPackLabels.h inline (pure-function header).
add_executable(comic_downloader_pack_demux_harness
    ../tests/comic_downloader_pack_demux_harness.cpp
    engine/ComicDownloader.cpp
    engine/ComicDownloader.h
    engine/ComicCoverId.cpp        # downloadedIssues() calls buildComicCoverId()
    engine/ComicCoverId.h
    engine/CbzArchive.cpp          # ComicDownloader.cpp calls probe()/writeImagesAtomic()
    engine/CbzArchive.h
    third_party/miniz/miniz.c
    engine/ComicDlsParse.cpp
    engine/ComicDlsParse.h
    engine/ComicEditionAssembler.cpp
    engine/ComicEditionAssembler.h
    torrent/ComicTorrents.cpp
    torrent/ComicTorrents.h
    torrent/ComicTorrentDownloader.cpp
    torrent/ComicTorrentDownloader.h
    torrent/ComicEditionFileSelector.cpp
    torrent/ComicEditionFileSelector.h
    torrent/ComicRequestLedger.cpp
    torrent/ComicRequestLedger.h
    torrent/ComicTorrentFilePicker.cpp
    torrent/ComicTorrentFilePicker.h
    torrent/ComicTorrentRanker.cpp
    torrent/ComicTorrentRanker.h
    torrent/ComicEditionIdentity.cpp
    torrent/ComicEditionIdentity.h
    torrent/ComicCoverage.cpp
    torrent/ComicCoverage.h
    torrent/ComicUploaderTrust.cpp
    torrent/ComicUploaderTrust.h
    torrent/ComicTorrentQueryPlanner.cpp
    torrent/ComicTorrentQueryPlanner.h
    torrent/TankorentSearchService.cpp
    torrent/TankorentSite.cpp
    torrent/TankorentHtml.cpp
    torrent/TankorentHtml.h
    torrent/TankorentSiteResolver.cpp
    torrent/TankorentSiteResolver.h
    torrent/TankorentSite.h
    torrent/TankorentSiteIndexer.cpp
    torrent/TankorentSiteIndexer.h
    torrent/TankorentSiteSync.cpp
    torrent/TankorentSiteSync.h
    torrent/TankorentSearchService.h
    torrent/TankorentWorkerIndexer.cpp
    torrent/TankorentWorkerIndexer.h
    torrent/TorrentIndexer.cpp
    torrent/TorrentIndexer.h
    torrent/engine/TorrentEngine.cpp
    torrent/engine/TorrentEngine.h
    torrent/engine/DebugLogBuffer.cpp
    torrent/engine/DebugLogBuffer.h
    app_resources.qrc
)
target_include_directories(comic_downloader_pack_demux_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(comic_downloader_pack_demux_harness PRIVATE Qt6::Core Qt6::Network Qt6::Concurrent Qt6::Gui colosseum_libtorrent)
target_link_libraries(comic_downloader_pack_demux_harness PRIVATE colosseum_lexbor)

add_executable(comic_torrents_search_harness
    ../tests/comic_torrents_search_harness.cpp
    engine/ComicDownloader.cpp
    engine/ComicDownloader.h
    engine/ComicCoverId.cpp        # downloadedIssues() calls buildComicCoverId() -- Core-only, Task 3
    engine/ComicCoverId.h
    engine/CbzArchive.cpp          # ComicDownloader.cpp calls probe()/writeImagesAtomic() directly, Task 4
    engine/CbzArchive.h
    third_party/miniz/miniz.c
    engine/ComicDlsParse.cpp
    engine/ComicDlsParse.h
    engine/ComicEditionAssembler.cpp
    engine/ComicEditionAssembler.h
    torrent/ComicTorrents.cpp
    torrent/ComicTorrents.h
    torrent/ComicTorrentDownloader.cpp
    torrent/ComicTorrentDownloader.h
    torrent/ComicEditionFileSelector.cpp
    torrent/ComicEditionFileSelector.h
    torrent/ComicRequestLedger.cpp
    torrent/ComicRequestLedger.h
    torrent/ComicTorrentFilePicker.cpp
    torrent/ComicTorrentFilePicker.h
    torrent/ComicTorrentRanker.cpp
    torrent/ComicTorrentRanker.h
    torrent/ComicEditionIdentity.cpp
    torrent/ComicEditionIdentity.h
    torrent/ComicCoverage.cpp
    torrent/ComicCoverage.h
    torrent/ComicUploaderTrust.cpp
    torrent/ComicUploaderTrust.h
    torrent/ComicTorrentQueryPlanner.cpp
    torrent/ComicTorrentQueryPlanner.h
    torrent/TankorentSearchService.cpp
    torrent/TankorentSite.cpp
    torrent/TankorentHtml.cpp
    torrent/TankorentHtml.h
    torrent/TankorentSiteResolver.cpp
    torrent/TankorentSiteResolver.h
    torrent/TankorentSite.h
    torrent/TankorentSiteIndexer.cpp
    torrent/TankorentSiteIndexer.h
    torrent/TankorentSiteSync.cpp
    torrent/TankorentSiteSync.h
    torrent/TankorentSearchService.h
    torrent/TankorentWorkerIndexer.cpp
    torrent/TankorentWorkerIndexer.h
    torrent/TorrentIndexer.cpp
    torrent/TorrentIndexer.h
    torrent/engine/TorrentEngine.cpp
    torrent/engine/TorrentEngine.h
    torrent/engine/DebugLogBuffer.cpp
    torrent/engine/DebugLogBuffer.h
    app_resources.qrc
)
target_link_libraries(comic_torrents_search_harness PRIVATE colosseum_lexbor)
target_include_directories(comic_torrents_search_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(comic_torrents_search_harness PRIVATE Qt6::Core Qt6::Network Qt6::Concurrent colosseum_libtorrent)

# Task 9 (spec 2026-07-15 "Durable shared-infohash transport"): drives
# ComicTorrentDownloader's edition pack transport through a FAKE
# IComicTorrentEngine (no real libtorrent session touched at runtime) plus a
# REAL ComicEditionAssembler + REAL ComicDownloader ingest target (both are
# already-proven synchronous/local components — see comic_edition_assembler_
# harness and comic_downloader_ingest_harness). Links the same comics stack as
# comic_downloader_ingest_harness because ComicDownloader.cpp transitively
# requires ComicTorrents.cpp -> TorrentEngine.cpp/colosseum_libtorrent to
# link, even though this harness's own ComicTorrentDownloader instances are
# always constructed over the fake engine, never the real adapter.
add_executable(comic_torrent_pack_transport_harness
    ../tests/comic_torrent_pack_transport_harness.cpp
    engine/ComicDownloader.cpp
    engine/ComicDownloader.h
    engine/ComicCoverId.cpp        # downloadedIssues() calls buildComicCoverId() -- Core-only, Task 3
    engine/ComicCoverId.h
    engine/CbzArchive.cpp          # ComicDownloader.cpp calls probe()/writeImagesAtomic() directly, Task 4
    engine/CbzArchive.h
    third_party/miniz/miniz.c
    engine/ComicDlsParse.cpp
    engine/ComicDlsParse.h
    engine/ComicEditionAssembler.cpp
    engine/ComicEditionAssembler.h
    torrent/ComicTorrents.cpp
    torrent/ComicTorrents.h
    torrent/ComicTorrentDownloader.cpp
    torrent/ComicTorrentDownloader.h
    torrent/ComicEditionFileSelector.cpp
    torrent/ComicEditionFileSelector.h
    torrent/ComicRequestLedger.cpp
    torrent/ComicRequestLedger.h
    torrent/ComicEditionIdentity.cpp
    torrent/ComicEditionIdentity.h
    torrent/ComicCoverage.cpp
    torrent/ComicCoverage.h
    torrent/ComicUploaderTrust.cpp
    torrent/ComicUploaderTrust.h
    torrent/ComicTorrentFilePicker.cpp
    torrent/ComicTorrentFilePicker.h
    torrent/ComicTorrentRanker.cpp
    torrent/ComicTorrentRanker.h
    torrent/ComicTorrentQueryPlanner.cpp
    torrent/ComicTorrentQueryPlanner.h
    torrent/TankorentSearchService.cpp
    torrent/TankorentSite.cpp
    torrent/TankorentHtml.cpp
    torrent/TankorentHtml.h
    torrent/TankorentSiteResolver.cpp
    torrent/TankorentSiteResolver.h
    torrent/TankorentSite.h
    torrent/TankorentSiteIndexer.cpp
    torrent/TankorentSiteIndexer.h
    torrent/TankorentSiteSync.cpp
    torrent/TankorentSiteSync.h
    torrent/TankorentSearchService.h
    torrent/TankorentWorkerIndexer.cpp
    torrent/TankorentWorkerIndexer.h
    torrent/TorrentIndexer.cpp
    torrent/TorrentIndexer.h
    torrent/engine/TorrentEngine.cpp
    torrent/engine/TorrentEngine.h
    torrent/engine/DebugLogBuffer.cpp
    torrent/engine/DebugLogBuffer.h
    app_resources.qrc
)
target_link_libraries(comic_torrent_pack_transport_harness PRIVATE colosseum_lexbor)
target_include_directories(comic_torrent_pack_transport_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(comic_torrent_pack_transport_harness PRIVATE Qt6::Core Qt6::Network Qt6::Concurrent colosseum_libtorrent)

add_executable(book_torrent_magnet_harness
    ../tests/book_torrent_magnet_harness.cpp
)
target_include_directories(book_torrent_magnet_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(book_torrent_magnet_harness PRIVATE Qt6::Core)

# Arc 18 M1 — the ONE shared volume-identity grammar every search/runtime path
# must call instead of a private regex (contract: VOLUME-IDENTITY-AND-INDEX-
# CONTRACT §2). Pure Qt Core: canonical decimal strings, never int/double.
add_executable(manga_volume_identity_harness
    ../tests/manga_volume_identity_harness.cpp
    torrent/MangaVolumeIdentity.cpp
    torrent/MangaVolumeIdentity.h
)
target_include_directories(manga_volume_identity_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(manga_volume_identity_harness PRIVATE Qt6::Core)

# Deterministic runtime proof for MangaDownloader's lazy CDN host resolution.
# The resolver is injected with a delayed callback so the harness can prove
# coalescing, retry-token preservation, fallback, cancellation, and exactly-once
# completion without live DNS or the application process.
add_executable(manga_image_host_resolver_harness
    ../tests/manga_image_host_resolver_harness.cpp
    engine/MangaImageHostResolver.cpp
    engine/MangaImageHostResolver.h
)
target_include_directories(manga_image_host_resolver_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(manga_image_host_resolver_harness PRIVATE Qt6::Core Qt6::Network)

# Deterministic runtime proof for MangaDownloader cancellation cleanup. The
# harness injects only the recursive-delete callback so it can hold the worker
# at the filesystem boundary and assert lifetime/signal ordering without live
# network or production data.
add_executable(manga_downloader_cancel_harness
    engine/TankoyomiSeriesMatcher.cpp
    engine/TankoyomiSeriesMatcher.h
    engine/TankoyomiNetworkPolicy.cpp
    engine/TankoyomiNetworkPolicy.h
    ../tests/manga_downloader_cancel_harness.cpp
    # unity-compiled into the harness TU (see its include note): engine/MangaDownloader.cpp
    engine/MangaDownloader.h
    engine/CbzArchive.cpp
    engine/ComicCoverId.cpp
    third_party/miniz/miniz.c
    engine/MangaPageTransport.cpp
    engine/MangaPageTransport.h
    engine/DownloadFileOps.h
    engine/WeebCentralScraper.cpp
    engine/WeebCentralScraper.h
    engine/MangaScraper.h
    engine/MangaImageHostResolver.cpp
    engine/MangaImageHostResolver.h
    engine/TankoyomiChapterService.cpp
    engine/TankoyomiChapterService.h
    engine/TankoyomiConfigurationStore.cpp
    engine/TankoyomiConfigurationStore.h
    engine/TankoyomiIdentity.cpp
    engine/TankoyomiIdentity.h
    engine/TankoyomiProviderRegistry.cpp
    engine/TankoyomiProviderRegistry.h
    engine/TankoyomiScriptProvider.cpp
    engine/TankoyomiScriptProvider.h
)
target_include_directories(manga_downloader_cancel_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(manga_downloader_cancel_harness PRIVATE Qt6::Core Qt6::Gui Qt6::Network Qt6::Concurrent Qt6::Qml)

# The live fixture exercises the same acquisition/crypto owners, not a second transport.
get_target_property(MANGA_LIVE_TEST_SOURCES manga_downloader_cancel_harness SOURCES)
list(REMOVE_ITEM MANGA_LIVE_TEST_SOURCES ../tests/manga_downloader_cancel_harness.cpp)
add_executable(manga_live_reading_harness
    ../tests/manga_live_reading_harness.cpp engine/MangaDownloader.cpp ${MANGA_LIVE_TEST_SOURCES})
target_include_directories(manga_live_reading_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(manga_live_reading_harness PRIVATE Qt6::Core Qt6::Gui Qt6::Network Qt6::Concurrent Qt6::Qml)


add_executable(tankoyomi_page_security_harness
    engine/TankoyomiSeriesMatcher.cpp
    engine/TankoyomiSeriesMatcher.h
    engine/TankoyomiNetworkPolicy.cpp
    engine/TankoyomiNetworkPolicy.h
    ../tests/tankoyomi_page_security_harness.cpp
    # unity-compiled into the harness TU (see its include note): engine/MangaDownloader.cpp
    engine/MangaDownloader.h
    engine/CbzArchive.cpp
    engine/ComicCoverId.cpp
    third_party/miniz/miniz.c
    engine/MangaPageTransport.cpp
    engine/MangaPageTransport.h
    engine/DownloadFileOps.h
    engine/WeebCentralScraper.cpp
    engine/WeebCentralScraper.h
    engine/MangaScraper.h
    engine/MangaImageHostResolver.cpp
    engine/MangaImageHostResolver.h
    engine/TankoyomiChapterService.cpp
    engine/TankoyomiChapterService.h
    engine/TankoyomiConfigurationStore.cpp
    engine/TankoyomiConfigurationStore.h
    engine/TankoyomiIdentity.cpp
    engine/TankoyomiIdentity.h
    engine/TankoyomiProviderRegistry.cpp
    engine/TankoyomiProviderRegistry.h
    engine/TankoyomiScriptProvider.cpp
    engine/TankoyomiScriptProvider.h
)
target_include_directories(tankoyomi_page_security_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(tankoyomi_page_security_harness PRIVATE Qt6::Core Qt6::Gui Qt6::Network Qt6::Concurrent Qt6::Qml)

qt_add_resources(tankoyomi_page_security_harness "tankoyomi_page_security_resources"
    PREFIX "/"
    BASE "${CMAKE_CURRENT_SOURCE_DIR}/../extensions"
    FILES ${TANKOYOMI_RESOURCE_FILES})

add_executable(manga_volume_filepicker_harness
    ../tests/manga_volume_filepicker_harness.cpp
    torrent/MangaVolumeFilePicker.cpp
    torrent/MangaVolumeIdentity.cpp
    torrent/MangaVolumeIdentity.h
)
target_include_directories(manga_volume_filepicker_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(manga_volume_filepicker_harness PRIVATE Qt6::Core)

add_executable(manga_tankoban_logic_harness
    ../tests/manga_tankoban_logic_harness.cpp
    engine/MangaTankobanLogic.cpp
    engine/MangaSynopsisEnricher.cpp
    torrent/MangaNyaaSource.cpp
    torrent/TankorentSite.cpp
    torrent/TankorentHtml.cpp
    torrent/TankorentHtml.h
    torrent/TankorentSiteResolver.cpp
    torrent/TankorentSiteResolver.h
    torrent/MangaVolumeIdentity.cpp
    torrent/MangaVolumeIdentity.h
    torrent/MangaTorrentDiscovery.cpp
    torrent/MangaTorrentDiscovery.h
    torrent/TankorentSiteIndexer.cpp
    torrent/TorrentIndexer.cpp
    torrent/TankorentSiteIndexer.h
    torrent/TorrentIndexer.h
)
target_link_libraries(manga_tankoban_logic_harness PRIVATE colosseum_lexbor)
target_include_directories(manga_tankoban_logic_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_compile_definitions(manga_tankoban_logic_harness PRIVATE
    COLOSSEUM_TANKORENT_TEST_SITES_DIR="${CMAKE_CURRENT_SOURCE_DIR}/../server/tankorent-worker/sites")
target_compile_definitions(manga_tankoban_logic_harness PRIVATE
    TANKOBAN_FIXTURES_DIR="${CMAKE_CURRENT_SOURCE_DIR}/../tests/fixtures/tankoban")
target_link_libraries(manga_tankoban_logic_harness PRIVATE Qt6::Core Qt6::Network)

# Focused native Nyaa RSS/metainfo transport coverage; local query planning,
# trust, volume matching, ranking and candidate derivation stay in MangaNyaaSource.
add_executable(manga_nyaa_worker_harness
    ../tests/manga_nyaa_worker_harness.cpp
    engine/CbzArchive.cpp
    engine/MangaTankobanService.cpp
    engine/MangaTankobanService.h
    engine/MangaTankobanLogic.cpp
    engine/MangaSynopsisEnricher.cpp
    engine/MangaVolumeIndex.cpp
    engine/ComicCoverId.cpp
    engine/MangaVolumeArchiveIngestor.cpp
    engine/MangaVolumePacker.cpp
    engine/MangaScraper.h
    torrent/MangaNyaaSource.cpp
    torrent/TankorentSite.cpp
    torrent/TankorentHtml.cpp
    torrent/TankorentHtml.h
    torrent/TankorentSiteResolver.cpp
    torrent/TankorentSiteResolver.h
    torrent/MangaTorrentDiscovery.cpp
    torrent/MangaVolumeIdentity.cpp
    torrent/MangaVolumeTorrentDownloader.cpp
    torrent/MangaVolumeRequestLedger.cpp
    torrent/MangaVolumeFilePicker.cpp
    torrent/MangaTorrentIndex.cpp
    torrent/MangaTorrentIndexer.cpp
    third_party/miniz/miniz.c
    torrent/TankorentSiteIndexer.cpp
    torrent/TorrentIndexer.cpp
    torrent/TankorentSiteIndexer.h
    torrent/TorrentIndexer.h
)
target_link_libraries(manga_nyaa_worker_harness PRIVATE colosseum_lexbor)
target_include_directories(manga_nyaa_worker_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_compile_definitions(manga_nyaa_worker_harness PRIVATE
    COLOSSEUM_TANKORENT_TEST_SITES_DIR="${CMAKE_CURRENT_SOURCE_DIR}/../server/tankorent-worker/sites")
target_compile_definitions(manga_nyaa_worker_harness PRIVATE
    COLOSSEUM_MANGA_NYAA_TESTING=1
    TANKOBAN_FIXTURES_DIR="${CMAKE_CURRENT_SOURCE_DIR}/../tests/fixtures/tankoban")
target_link_libraries(manga_nyaa_worker_harness PRIVATE
    Qt6::Core Qt6::Network Qt6::Sql Qt6::Concurrent)

# tankorent_worker_transport_harness — mocked QNAM coverage for the native
# source-agnostic Worker adapter, response validation, routing, and cancellation.
add_executable(tankorent_site_engine_harness
    ../tests/tankorent_site_engine_harness.cpp
    torrent/TankorentSearchService.cpp
    torrent/TankorentSearchService.h
    torrent/TankorentSite.cpp
    torrent/TankorentHtml.cpp
    torrent/TankorentHtml.h
    torrent/TankorentSiteResolver.cpp
    torrent/TankorentSiteResolver.h
    torrent/TankorentSite.h
    torrent/TankorentSiteIndexer.cpp
    torrent/TankorentSiteIndexer.h
    torrent/TankorentSiteBridge.cpp
    torrent/TankorentSiteBridge.h
    torrent/TankorentSiteSync.cpp
    torrent/TankorentSiteSync.h
    torrent/TankorentWorkerIndexer.cpp
    torrent/TankorentWorkerIndexer.h
    torrent/TorrentIndexer.cpp
    torrent/TorrentIndexer.h
)
target_link_libraries(tankorent_site_engine_harness PRIVATE colosseum_lexbor Qt6::Qml)
target_include_directories(tankorent_site_engine_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(tankorent_site_engine_harness PRIVATE Qt6::Core Qt6::Network)

add_executable(tankorent_worker_transport_harness
    ../tests/tankorent_worker_transport_harness.cpp
    torrent/TankorentSearchService.cpp
    torrent/TankorentSite.cpp
    torrent/TankorentHtml.cpp
    torrent/TankorentHtml.h
    torrent/TankorentSiteResolver.cpp
    torrent/TankorentSiteResolver.h
    torrent/TankorentSite.h
    torrent/TankorentSiteIndexer.cpp
    torrent/TankorentSiteIndexer.h
    torrent/TankorentSiteSync.cpp
    torrent/TankorentSiteSync.h
    torrent/TankorentSearchService.h
    torrent/TankorentWorkerIndexer.cpp
    torrent/TankorentWorkerIndexer.h
    torrent/TorrentIndexer.cpp
    torrent/TorrentIndexer.h
)
target_link_libraries(tankorent_worker_transport_harness PRIVATE colosseum_lexbor)
target_include_directories(tankorent_worker_transport_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(tankorent_worker_transport_harness PRIVATE Qt6::Core Qt6::Network)

add_executable(manga_volume_index_harness
    ../tests/manga_volume_index_harness.cpp
    engine/CbzArchive.cpp
    engine/MangaVolumeIndex.cpp
    engine/ComicCoverId.cpp
    engine/MangaVolumeArchiveIngestor.cpp
    engine/MangaTankobanLogic.cpp
    third_party/miniz/miniz.c
)
target_include_directories(manga_volume_index_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_compile_definitions(manga_volume_index_harness PRIVATE
    TANKOBAN_FIXTURES_DIR="${CMAKE_CURRENT_SOURCE_DIR}/../tests/fixtures/tankoban")
target_link_libraries(manga_volume_index_harness PRIVATE Qt6::Core Qt6::Concurrent)

add_executable(cbz_archive_harness
    ../tests/cbz_archive_harness.cpp
    ../tests/cbz_archive_fixture.qrc
    engine/CbzArchive.cpp
    engine/CbzArchive.h
    third_party/miniz/miniz.c
)
target_include_directories(cbz_archive_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(cbz_archive_harness PRIVATE Qt6::Core)

add_executable(cbz_archive_probe_harness
    ../tests/cbz_archive_probe_harness.cpp
    engine/CbzArchive.cpp
    engine/CbzArchive.h
    third_party/miniz/miniz.c
)
target_include_directories(cbz_archive_probe_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(cbz_archive_probe_harness PRIVATE Qt6::Core)

add_executable(comic_cover_provider_harness
    ../tests/comic_cover_provider_harness.cpp
    engine/ComicCoverProvider.cpp
    engine/ComicCoverProvider.h
    engine/ComicCoverId.cpp
    engine/ComicCoverId.h
    engine/CbzArchive.cpp
    engine/CbzArchive.h
    third_party/miniz/miniz.c
)
target_include_directories(comic_cover_provider_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(comic_cover_provider_harness PRIVATE Qt6::Core Qt6::Gui Qt6::Quick)

add_executable(manga_volume_packer_harness
    ../tests/manga_volume_packer_harness.cpp
    engine/CbzArchive.cpp
    engine/MangaVolumePacker.cpp
    engine/MangaScraper.h
    engine/MangaVolumeIndex.cpp
    engine/ComicCoverId.cpp
    engine/MangaVolumeArchiveIngestor.cpp
    engine/MangaTankobanLogic.cpp
    third_party/miniz/miniz.c
)
target_include_directories(manga_volume_packer_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_compile_definitions(manga_volume_packer_harness PRIVATE
    TANKOBAN_FIXTURES_DIR="${CMAKE_CURRENT_SOURCE_DIR}/../tests/fixtures/tankoban")
target_link_libraries(manga_volume_packer_harness PRIVATE Qt6::Core Qt6::Network Qt6::Concurrent)

add_executable(manga_volume_torrent_harness
    ../tests/manga_volume_torrent_harness.cpp
    torrent/MangaVolumeTorrentDownloader.cpp
    torrent/MangaVolumeRequestLedger.cpp
    torrent/MangaVolumeFilePicker.cpp
    torrent/MangaVolumeIdentity.cpp
    torrent/MangaVolumeIdentity.h
)
target_include_directories(manga_volume_torrent_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(manga_volume_torrent_harness PRIVATE Qt6::Core)

add_executable(torrent_engine_link_harness
    ../tests/torrent_engine_link_harness.cpp
)
target_link_libraries(torrent_engine_link_harness PRIVATE colosseum_libtorrent)

# The façade harness composes the whole pipeline with a FAKE torrent engine +
# FAKE Nyaa search, so it must NOT link colosseum_libtorrent. With HAS_LIBTORRENT
# undefined here, MangaTankobanService's real TorrentEngine adapter + production
# ctor compile out, and the DI ctor drives the real index/ingestor/enricher.
add_executable(manga_tankoban_service_harness
    ../tests/manga_tankoban_service_harness.cpp
    engine/CbzArchive.cpp
    engine/MangaTankobanService.cpp
    engine/MangaTankobanService.h
    engine/MangaTankobanLogic.cpp
    engine/MangaSynopsisEnricher.cpp
    engine/MangaVolumeIndex.cpp
    engine/ComicCoverId.cpp
    engine/MangaVolumeArchiveIngestor.cpp
    engine/MangaVolumePacker.cpp
    engine/MangaScraper.h
    torrent/MangaNyaaSource.cpp
    torrent/TankorentSite.cpp
    torrent/TankorentHtml.cpp
    torrent/TankorentHtml.h
    torrent/TankorentSiteResolver.cpp
    torrent/TankorentSiteResolver.h
    torrent/MangaTorrentDiscovery.cpp
    torrent/MangaTorrentDiscovery.h
    torrent/MangaVolumeTorrentDownloader.cpp
    torrent/MangaVolumeRequestLedger.cpp
    torrent/MangaVolumeFilePicker.cpp
    torrent/MangaVolumeIdentity.cpp
    torrent/MangaVolumeIdentity.h
    torrent/MangaTorrentIndex.cpp
    torrent/MangaTorrentIndex.h
    torrent/MangaTorrentIndexer.cpp
    torrent/MangaTorrentIndexer.h
    torrent/IMangaTorrentMetainfoResolver.h
    third_party/miniz/miniz.c
    torrent/TankorentSiteIndexer.cpp
    torrent/TorrentIndexer.cpp
    torrent/TankorentSiteIndexer.h
    torrent/TorrentIndexer.h
)
target_link_libraries(manga_tankoban_service_harness PRIVATE colosseum_lexbor)
target_include_directories(manga_tankoban_service_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_compile_definitions(manga_tankoban_service_harness PRIVATE
    COLOSSEUM_TANKORENT_TEST_SITES_DIR="${CMAKE_CURRENT_SOURCE_DIR}/../server/tankorent-worker/sites")
target_compile_definitions(manga_tankoban_service_harness PRIVATE
    TANKOBAN_FIXTURES_DIR="${CMAKE_CURRENT_SOURCE_DIR}/../tests/fixtures/tankoban")
target_link_libraries(manga_tankoban_service_harness PRIVATE Qt6::Core Qt6::Network Qt6::Sql Qt6::Concurrent)

# Arc 18 M2 — production metainfo resolver harness. Builds a REAL .torrent
# offline via libtorrent's create_torrent, then proves enumeration-without-
# payload, raw-index parity with the engine's metadata JSON, and the fail-closed
# candidate↔metainfo infoHash bridge. Needs colosseum_libtorrent — the same
# single engine dependency TorrentEngine uses.
add_executable(manga_torrent_metainfo_resolver_harness
    ../tests/manga_torrent_metainfo_resolver_harness.cpp
    torrent/MangaTorrentMetainfoResolver.cpp
    torrent/MangaTorrentMetainfoResolver.h
    torrent/IMangaTorrentMetainfoResolver.h
)
target_include_directories(manga_torrent_metainfo_resolver_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(manga_torrent_metainfo_resolver_harness PRIVATE Qt6::Core colosseum_libtorrent)

# Arc 18 M3 — durable identity store harness. Pure QtSql, fully offline: a
# warm store persists pack/file/mapping rows, a COLD second instance rereads
# them, and outage/error paths prove identity survives while availability
# stales. No libtorrent — the store never touches torrents, only rows.
add_executable(manga_torrent_index_harness
    ../tests/manga_torrent_index_harness.cpp
    torrent/MangaTorrentIndex.cpp
    torrent/MangaTorrentIndex.h
)
target_include_directories(manga_torrent_index_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(manga_torrent_index_harness PRIVATE Qt6::Core Qt6::Sql)

# Arc 18 M4 — indexing-coordinator harness. Real libtorrent-built .torrents
# through the REAL resolver + REAL SQLite store, fully offline: one pack → many
# verified mappings, combined/ambiguous/title-claim/named refusals, infoHash
# mismatch fail-closed and the same work identity used by Nyaa discovery.
add_executable(manga_torrent_indexer_harness
    ../tests/manga_torrent_indexer_harness.cpp
    torrent/MangaTorrentIndexer.cpp
    torrent/MangaTorrentIndex.cpp
    torrent/MangaTorrentMetainfoResolver.cpp
    torrent/MangaNyaaSource.cpp
    torrent/TankorentSite.cpp
    torrent/TankorentHtml.cpp
    torrent/TankorentHtml.h
    torrent/TankorentSiteResolver.cpp
    torrent/TankorentSiteResolver.h
    torrent/MangaTorrentDiscovery.cpp
    torrent/MangaVolumeFilePicker.cpp
    torrent/MangaVolumeIdentity.cpp
    engine/MangaTankobanLogic.cpp
    torrent/TankorentSiteIndexer.cpp
    torrent/TorrentIndexer.cpp
    torrent/TankorentSiteIndexer.h
    torrent/TorrentIndexer.h
)
target_link_libraries(manga_torrent_indexer_harness PRIVATE colosseum_lexbor)
target_include_directories(manga_torrent_indexer_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_compile_definitions(manga_torrent_indexer_harness PRIVATE
    COLOSSEUM_TANKORENT_TEST_SITES_DIR="${CMAKE_CURRENT_SOURCE_DIR}/../server/tankorent-worker/sites")
target_link_libraries(manga_torrent_indexer_harness PRIVATE
    Qt6::Core Qt6::Network Qt6::Sql colosseum_libtorrent)

# ── lanista bridge harness ─────────────────────────────────────────────────
# Boots a real QQmlApplicationEngine over tests/lanista_harness_scene.qml,
# serves LanistaServer on the TEST pipe, and either self-checks (default,
# sentinel LANISTA_OK) or stays alive under --serve for CLI/scenario tests.
#
# F1-Bridge (2026-08-13) additive note: the harness now also builds a REAL VaultLibrary
# fixture (tests/lanista_harness.cpp) to exercise the "vault-forensics" bridge command
# end-to-end, so it needs VaultForensics plus the same full VaultLibrary link closure
# tst_vault_forensics already pays for above (F0 names VaultLibrary itself, not a lower
# helper module, as the seam a forensic projection composes) — Qt6::Sql/Qt6::Concurrent
# added to target_link_libraries below for exactly that reason.
# Browse-artwork execution plan, Slice 3 part 2 (2026-08-13) additive note: VaultLibrary.cpp now
# constructs VaultThumbnailer/VaultPosterFetcher/VaultArtworkResolver directly, so this harness
# needs the same three organs it already needs VaultLibrary itself for — Qt6::Network below
# was already linked (VaultForensics/VaultLibrary's own transitive needs), so no new link lib.
#
# Ground-truthed live (2026-08-14): a clean build of this closure fails without MpvQt —
# VaultThumbnailer.cpp calls MpvItem::findFfmpeg() (native/player/mpvitem.cpp), so the real
# MpvItem TU and MpvQt::MpvQt must both be linked in, same shape as tst_window_set_state
# (tests/CMakeLists.txt) — mpvitem.cpp + mpvproperties.h + http_header_fields.h, MpvQt::MpvQt.
# No MpvItem is ever constructed by any case here — findFfmpeg() is a static PATH lookup
# nothing in this harness calls — but the SYMBOL still has to resolve at link time.
add_executable(lanista_harness
    ../tests/lanista_harness.cpp
    devtools/LanistaServer.cpp
    devtools/LanistaServer.h
    devtools/LanistaEventLog.cpp
    devtools/LanistaEventLog.h
    player/mpvitem.cpp
    player/mpvitem.h
    player/mpvproperties.h
    player/http_header_fields.h
    engine/VaultForensics.cpp
    engine/VaultForensics.h
    engine/VaultLibrary.cpp
    engine/VaultEpisodeMatcher.cpp
    engine/VaultLibrary.h
    engine/VaultCacheKey.h
    engine/VaultThumbnailer.cpp
    engine/VaultThumbnailer.h
    engine/VaultPosterFetcher.cpp
    engine/VaultPosterFetcher.h
    engine/VaultArtworkResolver.cpp
    engine/VaultArtworkResolver.h
    engine/VaultIndex.cpp
    engine/VaultIndex.h
    engine/VaultScanner.cpp
    engine/VaultScanner.h
    engine/VaultInterpretation.cpp
    engine/VaultInterpretation.h
    engine/VaultConfig.cpp
    engine/VaultConfig.h
    engine/VaultIdentity.cpp
    engine/VaultIdentity.h
    engine/VaultWatcher.cpp
    engine/VaultWatcher.h
    engine/VaultDownloadsRoot.cpp
    engine/VaultDownloadsRoot.h
    engine/VaultIdentifier.cpp
    engine/VaultIdentifier.h
    engine/ComicCoverId.cpp
    engine/ComicCoverId.h
    engine/VaultKit.cpp
    engine/VaultKit.h
    engine/VaultBrowseAway.cpp
    engine/VaultBrowseAway.h
    engine/VaultBrowseDetail.cpp
    engine/VaultBrowseDetail.h
    engine/VaultBrowseEmpty.cpp
    engine/VaultBrowseEmpty.h
    engine/VaultBookStateMigrator.cpp
    engine/VaultBookStateMigrator.h
    engine/VaultStoreIo.h
    engine/ComicsCatalog.cpp
    engine/ComicsCatalog.h
    engine/ImdbCatalog.cpp
    engine/ImdbCatalog.h
    engine/MalCatalog.cpp
    engine/MalCatalog.h
    reader/BookStores.cpp
    reader/BookStores.h

    engine/CatalogRemote.cpp
    engine/CatalogRemote.h)
target_include_directories(lanista_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR}
    ${CMAKE_CURRENT_SOURCE_DIR}/player)
# The windeployqt'd platforms/ dir beside the exe carries ONLY qwindows.dll and
# shadows the Qt install's plugin dir, so an offscreen run cannot find qoffscreen
# (documented trap: tests/window_shell_gui_harness.cpp). Bake the real platforms
# path in at configure time (house pattern: TANKOBAN_FIXTURES_DIR); the harness
# applies it only when QT_QPA_PLATFORM_PLUGIN_PATH is unset.
get_target_property(_lanista_qmake Qt6::qmake IMPORTED_LOCATION)
get_filename_component(_lanista_qtbin "${_lanista_qmake}" DIRECTORY)
get_filename_component(_lanista_qtprefix "${_lanista_qtbin}" DIRECTORY)
# The scene path is baked in too: __FILE__ is absolute for THIS generator but
# that is not guaranteed, and a relative __FILE__ would resolve against the CWD.
get_filename_component(_lanista_tests_dir "${CMAKE_CURRENT_SOURCE_DIR}/../tests" ABSOLUTE)
target_compile_definitions(lanista_harness PRIVATE
    LANISTA_QT_PLATFORMS_DIR="${_lanista_qtprefix}/plugins/platforms"
    LANISTA_SCENE_DIR="${_lanista_tests_dir}")
target_link_libraries(lanista_harness PRIVATE
    Qt6::Core Qt6::Gui Qt6::Network Qt6::Qml Qt6::Quick Qt6::Sql Qt6::Concurrent MpvQt::MpvQt)

# ── lanista CLI (tankoctl's sibling) ───────────────────────────────────────
add_executable(lanista
    tools/lanista.cpp
    tools/LanistaHash.cpp
    tools/LanistaHash.h
)
target_include_directories(lanista PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(lanista PRIVATE Qt6::Core Qt6::Gui Qt6::Network)
if(COLOSSEUM_DEVELOPER_EDITION)
    target_compile_definitions(lanista PRIVATE COLOSSEUM_DEVELOPER_EDITION=1)
endif()

# Pure-logic contract for Comick grouping + the tankoban completeness gate:
# mirrors colosseum-volume-db's volume_builder tests case-for-case.
add_executable(comick_volume_grouper_harness
    ../tests/comick_volume_grouper_harness.cpp
    engine/ComickVolumeGrouper.cpp
    engine/ComickVolumeGrouper.h
)
target_include_directories(comick_volume_grouper_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(comick_volume_grouper_harness PRIVATE Qt6::Core)

# Pure-parse contract for the Comick catalog client (DB record + live chapters).
add_executable(comick_catalog_parse_harness
    ../tests/comick_catalog_parse_harness.cpp
    engine/ComickCatalogClient.cpp
    engine/ComickCatalogClient.h
    engine/ComickVolumeGrouper.cpp
    engine/ComickVolumeGrouper.h
)
target_include_directories(comick_catalog_parse_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(comick_catalog_parse_harness PRIVATE Qt6::Core Qt6::Network)

add_executable(torrent_engine_download_harness
    ../tests/torrent_engine_download_harness.cpp
    torrent/engine/TorrentEngine.cpp
    torrent/engine/TorrentEngine.h
    torrent/engine/DebugLogBuffer.cpp
    torrent/engine/DebugLogBuffer.h
)
target_include_directories(torrent_engine_download_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
# Qt6::Network: TorrentEngine.cpp line 28 has a vestigial <QHostAddress> include
# (TB2-ism, never referenced) — Network's include dirs are required to compile it.
# Do NOT delete the include; that breaks byte-diffability with TB2 (review I1, 2026-07-13).
target_link_libraries(torrent_engine_download_harness PRIVATE Qt6::Core Qt6::Network colosseum_libtorrent)

# ── Keyless anime ordering (spec 2026-07-15): pure parser/resolver harness ──
add_executable(anime_order_index_harness
    ../tests/anime_order_index_harness.cpp
    anime/AnimeOrderIndex.cpp
    anime/AnimeOrderIndex.h)
target_include_directories(anime_order_index_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(anime_order_index_harness PRIVATE Qt6::Core)

# ── Anime ordering cache/refresh service harness (local HTTP server, no net) ──
add_executable(anime_order_service_harness
    ../tests/anime_order_service_harness.cpp
    anime/AnimeOrderIndex.cpp
    anime/AnimeOrderService.cpp)
target_include_directories(anime_order_service_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(anime_order_service_harness PRIVATE Qt6::Core Qt6::Network Qt6::Concurrent)

# ── Secret windowed developer mode (spec 2026-07-15): pure geometry policy +
#    persisted shell-state harness (extended in Task 2 to link Gui/Quick) ──
add_executable(window_state_policy_harness
    ../tests/window_state_policy_harness.cpp
    player/windowstatepolicy.cpp
    player/windowstatepolicy.h
    player/windowmodestore.cpp
    player/windowmodestore.h)
target_include_directories(window_state_policy_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(window_state_policy_harness PRIVATE Qt6::Core Qt6::Gui Qt6::Quick)

# GUI harness (offscreen QPA): PiP round-trips + live-reload re-attach on a real QQuickWindow.
add_executable(window_shell_gui_harness
    ../tests/window_shell_gui_harness.cpp
    player/windowstatepolicy.cpp
    player/windowstatepolicy.h
    player/windowmodestore.cpp
    player/windowmodestore.h)
target_include_directories(window_shell_gui_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(window_shell_gui_harness PRIVATE Qt6::Core Qt6::Gui Qt6::Quick)

if(WIN32)
    get_target_property(_qt_qmake Qt6::qmake IMPORTED_LOCATION)
    get_filename_component(_qt_bin_dir "${_qt_qmake}" DIRECTORY)
    add_custom_command(TARGET colosseum POST_BUILD
        COMMAND "${CMAKE_COMMAND}" -E make_directory "$<TARGET_FILE_DIR:colosseum>/sqldrivers"
        COMMAND "${CMAKE_COMMAND}" -E copy_if_different
            "${_qt_bin_dir}/Qt6Sql.dll"
            "$<TARGET_FILE_DIR:colosseum>/Qt6Sql.dll"
        COMMAND "${CMAKE_COMMAND}" -E copy_if_different
            "${_qt_bin_dir}/../plugins/sqldrivers/qsqlite.dll"
            "$<TARGET_FILE_DIR:colosseum>/sqldrivers/qsqlite.dll"
        VERBATIM)
endif()

add_executable(comics_catalog_engine_harness
    ../tests/comics_catalog_engine_harness.cpp
    engine/ComicsCatalog.cpp
    engine/ComicsCatalog.h
    engine/CatalogRemote.cpp
    engine/CatalogRemote.h)
target_include_directories(comics_catalog_engine_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(comics_catalog_engine_harness PRIVATE Qt6::Core Qt6::Sql Qt6::Network)

# Arc 21 comics catalogue intelligence (curated_source/coverage layer, 2026-08-23):
# curated acquisition/coverage reads, format+availability discover facets, four new
# coverage catalogues in discoverPage, and stale-db (pre-Arc-21) degradation.
add_executable(comics_catalog_arc21_harness
    ../tests/comics_catalog_arc21_harness.cpp
    engine/ComicsCatalog.cpp
    engine/ComicsCatalog.h
    engine/CatalogRemote.cpp
    engine/CatalogRemote.h)
target_include_directories(comics_catalog_arc21_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(comics_catalog_arc21_harness PRIVATE Qt6::Core Qt6::Sql Qt6::Network)

# ── Deep Theatre catalogue (spec 2026-08-01): paged offline anime query contract ──
add_executable(mal_catalog_rows_harness
    ../tests/mal_catalog_rows_harness.cpp
    engine/MalCatalog.cpp
    engine/MalCatalog.h
    engine/VaultKit.cpp
    engine/VaultKit.h
    engine/CatalogRemote.cpp
    engine/CatalogRemote.h)
target_include_directories(mal_catalog_rows_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(mal_catalog_rows_harness PRIVATE Qt6::Core Qt6::Sql Qt6::Concurrent Qt6::Network)

# ── Deep Theatre catalogue (spec 2026-08-02): imdb index query contract ──
add_executable(imdb_catalog_harness
    ../tests/imdb_catalog_harness.cpp
    engine/ImdbCatalog.cpp
    engine/ImdbCatalog.h
    engine/VaultKit.cpp
    engine/VaultKit.h
    engine/CatalogRemote.cpp
    engine/CatalogRemote.h)
target_include_directories(imdb_catalog_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(imdb_catalog_harness PRIVATE Qt6::Core Qt6::Sql Qt6::Network)

# ── Tankoban Discover (spec 2026-08-01): paged offline MANGA discovery contract ──
add_executable(mal_catalog_discover_harness
    ../tests/mal_catalog_discover_harness.cpp
    engine/MalCatalog.cpp
    engine/MalCatalog.h
    engine/VaultKit.cpp
    engine/VaultKit.h
    engine/CatalogRemote.cpp
    engine/CatalogRemote.h)
target_include_directories(mal_catalog_discover_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(mal_catalog_discover_harness PRIVATE Qt6::Core Qt6::Sql Qt6::Concurrent Qt6::Network)

# Live triage probe (2026-07-18): the audiobook delivery chain end-to-end —
# real AudiobookDownloader + StreamServer, network-dependent, NOT in the suite.
add_executable(audiobook_engine_probe
    ../tests/audiobook_engine_probe.cpp
    ${COLOSSEUM_AUDIOBOOK_DOWNLOAD_SOURCES}
    AudioPairingStore.h
    player/streamserver.cpp
    player/streamserver.h
)
target_include_directories(audiobook_engine_probe PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(audiobook_engine_probe PRIVATE Qt6::Core Qt6::Network)

option(COLOSSEUM_BUILD_PLAYER2 "Build the isolated Player 2 laboratory" OFF)
if(COLOSSEUM_BUILD_PLAYER2 AND NOT WIN32)
    message(FATAL_ERROR "COLOSSEUM_BUILD_PLAYER2 is Windows-only (D3D11/WASAPI) — Player 2 is not ported to Linux (arc-17). Leave it OFF on this platform.")
endif()
if(COLOSSEUM_BUILD_PLAYER2 AND WIN32)
    add_subdirectory(player2)
endif()

# ── Player 2 in-app backend (Task 17/18, spec 2026-07-21-colosseum-player2) ──
# ON by default as of TASK 18, the default flip (Hemanth's explicit go, 2026-07-26). The app now
# SHIPS the new video engine and boots it by default; the old mpv player remains linked and one
# environment variable (COLOSSEUM_PLAYER1=1) or one Desktop launcher away.
# Deliberately still a SECOND target_link_libraries call rather than an edit to the shared link line
# above, so this cannot collide with another agent's change there.
#
# ⚠ PACKAGING GATE: with this ON, a release build depends on the FFmpeg DLLs. The lab used a GPL
# build; a shipped Colosseum wants the LGPL drop-in (Player 2 never encodes). Settle that before
# cutting an installer - flagged 2026-07-25, still open.
# OFF by Hemanth's ruling 2026-08-09: "player 2 has been largely discontinued, it has no reason to
# exist inside the main build." Player 1 (MpvItem) is the only shipped player; the player2 lab and
# its CTest suite stay in the tree, opt-in, for the day player 1 hits a wall it cannot solve.
# Flipping this ON restores the old wiring intact (link + COLOSSEUM_PLAYER2 def + FFmpeg-62 copies).
option(COLOSSEUM_PLAYER2_IN_APP "Link the Player 2 backend into the app (default engine)" OFF)
if(COLOSSEUM_PLAYER2_IN_APP AND NOT WIN32)
    message(FATAL_ERROR "COLOSSEUM_PLAYER2_IN_APP is Windows-only (D3D11/WASAPI) — Player 2 is not ported to Linux (arc-17). Player 1/MpvQt is the Linux player. Leave it OFF on this platform.")
endif()
if(COLOSSEUM_PLAYER2_IN_APP AND WIN32)
    if(NOT TARGET player2_core)
        add_subdirectory(player2)
    endif()
    target_link_libraries(colosseum PRIVATE player2_core)
    target_compile_definitions(colosseum PRIVATE COLOSSEUM_PLAYER2=1)
    # Put the FFmpeg runtime NEXT TO the exe. Windows searches the executable's own directory before
    # PATH, so this makes the app launchable from anywhere - a Desktop shortcut, Explorer, the Start
    # menu - instead of only from a shell that happens to have FFmpeg on PATH.
    #
    # This is not a nicety. The moment Task 18 made Player 2 the default, the exe began REQUIRING
    # these DLLs at load time, so every launcher without FFmpeg on PATH stopped opening the app at
    # all - "avutil-60.dll was not found" before a single window appeared. Hemanth hit that on his own
    # shortcut within minutes of the flip, because the flip had only ever been verified from a shell
    # that had already exported the path. Verify launches the way HE launches, not the way you do.
    set(_player2_runtime_dlls avcodec-62 avdevice-62 avfilter-11 avformat-62 avutil-60
        swresample-6 swscale-9)
    foreach(_dll IN LISTS _player2_runtime_dlls)
        if(EXISTS "${FFMPEG_ROOT}/bin/${_dll}.dll")
            add_custom_command(TARGET colosseum POST_BUILD
                COMMAND ${CMAKE_COMMAND} -E copy_if_different
                        "${FFMPEG_ROOT}/bin/${_dll}.dll" "$<TARGET_FILE_DIR:colosseum>"
                COMMENT "Staging ${_dll}.dll beside colosseum.exe")
        endif()
    endforeach()
endif()

# --- Comic Reader (Agent 1, plan 2026-07-23): engine + backend harnesses ---
# ── Comic Reader (Agent 1, plan 2026-07-23): pure canonical pairing + typed model.
#    The from-scratch reader's combinatorial core — no Qt GUI, no decode, no cache,
#    no I/O. Every comicreader/ unit builds on these value types + the pairing walk.
#    QString/QVector/QSize/QVariantMap all live in Qt6::Core, so Core alone links. ──
add_executable(comicreader_pairing_harness
    ../tests/comicreader_pairing_harness.cpp
    comicreader/ComicReaderTypes.cpp comicreader/ComicReaderTypes.h
    comicreader/ComicReaderPairing.cpp comicreader/ComicReaderPairing.h)
target_include_directories(comicreader_pairing_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(comicreader_pairing_harness PRIVATE Qt6::Core)

# ── Comic Reader (Agent 1, plan 2026-07-23): pinned, budgeted LRU page cache.
#    Keyed by (generation, page); a mutex-guarded QHash + LRU list, never held
#    while doing image work. Depends only on QImage (Gui) — no other
#    comicreader/ unit, no decode, no I/O. ──
add_executable(comicreader_cache_harness
    ../tests/comicreader_cache_harness.cpp
    comicreader/ComicReaderPageCache.cpp comicreader/ComicReaderPageCache.h
    comicreader/ComicReaderScaleCache.cpp comicreader/ComicReaderScaleCache.h)
target_include_directories(comicreader_cache_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(comicreader_cache_harness PRIVATE Qt6::Core Qt6::Gui)

# ── Comic Reader (Agent 1, plan 2026-07-23): generation-safe decode coordinator.
#    The concurrency crux — a QThreadPool (max 2) decodes off-thread with
#    QImageReader; every result is re-checked against the live generation on the
#    owning thread before it can touch the cache or fire a signal, so a fast
#    entry switch never paints a stale page. QThreadPool/QRunnable are Core;
#    QImage/QImageReader are Gui. Depends on the types + page cache units. ──
add_executable(comicreader_decode_harness
    ../tests/comicreader_decode_harness.cpp
    comicreader/ComicReaderDecode.cpp comicreader/ComicReaderDecode.h
    comicreader/ComicReaderPageCache.cpp comicreader/ComicReaderPageCache.h
    comicreader/ComicReaderTypes.cpp comicreader/ComicReaderTypes.h
    engine/CbzArchive.cpp engine/CbzArchive.h
    third_party/miniz/miniz.c)
target_include_directories(comicreader_decode_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(comicreader_decode_harness PRIVATE Qt6::Core Qt6::Gui)

# ── Comic Reader (Agent 1, plan 2026-07-23): auto-coupling probe (Task 5).
#    Pure scoring + decision: edgeContinuityCost samples the touching inner
#    edges of a displayed pair (8x96 luminance strip); chooseCouplingPhase picks
#    Normal vs Shifted from the summed per-pair costs under each phase. Depends
#    only on QImage (Gui) + Task 1's CouplingPhase enum — no other comicreader/
#    unit, no decode, no I/O. ──
add_executable(comicreader_coupling_harness
    ../tests/comicreader_coupling_harness.cpp
    comicreader/ComicReaderCoupling.cpp comicreader/ComicReaderCoupling.h
    comicreader/ComicReaderTypes.cpp comicreader/ComicReaderTypes.h)
target_include_directories(comicreader_coupling_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(comicreader_coupling_harness PRIVATE Qt6::Core Qt6::Gui)

# ── Comic Reader (Agent 1, plan 2026-07-23): strip geometry model (Task 6).
#    Pure QAbstractListModel over PageMeta: estimated-vs-real page sizing,
#    running tops with a gap, the ±marginScreens decode window, pageAtCenter's
#    binary search, and TB2/QTGW's anti-jump scroll compensation. QObject ->
#    AUTOMOC (enabled project-wide above). No QImage/decode/IO here; Gui is
#    linked alongside Core to mirror this comicreader/ family's other harnesses. ──
add_executable(comicreader_strip_harness
    ../tests/comicreader_strip_harness.cpp
    comicreader/ComicReaderStripModel.cpp comicreader/ComicReaderStripModel.h
    comicreader/ComicReaderTypes.cpp comicreader/ComicReaderTypes.h)
target_include_directories(comicreader_strip_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(comicreader_strip_harness PRIVATE Qt6::Core Qt6::Gui)

# ── Comic Reader (Agent 1, plan 2026-07-23): the app-facing backend + provider
#    (Task 7). ComicReaderCore orchestrates ALL five engine units behind the
#    QML `ComicReaderCore` context property; ComicReaderProvider is the read-only
#    image://comicreader/ seam. The harness drives that orchestration over real
#    decoded PNGs, pumping a QCoreApplication event loop for the decode
#    coordinator's queued report-backs. QQuickImageProvider lives in Qt6::Quick;
#    QImage/QImageReader in Qt6::Gui; the coordinator's QThreadPool in Qt6::Core. ──
add_executable(comicreader_core_harness
    ../tests/comicreader_core_harness.cpp
    comicreader/ComicReaderCore.cpp comicreader/ComicReaderCore.h
    comicreader/ComicReaderProvider.cpp comicreader/ComicReaderProvider.h
    comicreader/ComicReaderImageResponse.cpp comicreader/ComicReaderImageResponse.h
    comicreader/ComicReaderRenderProfile.cpp comicreader/ComicReaderRenderProfile.h
    comicreader/ComicReaderStripModel.cpp comicreader/ComicReaderStripModel.h
    comicreader/ComicReaderDecode.cpp comicreader/ComicReaderDecode.h
    comicreader/ComicReaderCoupling.cpp comicreader/ComicReaderCoupling.h
    comicreader/ComicReaderPageCache.cpp comicreader/ComicReaderPageCache.h
    comicreader/ComicReaderScaleCache.cpp comicreader/ComicReaderScaleCache.h
    comicreader/ComicReaderPairing.cpp comicreader/ComicReaderPairing.h
    comicreader/ComicReaderTypes.cpp comicreader/ComicReaderTypes.h
    engine/CbzArchive.cpp engine/CbzArchive.h
    third_party/miniz/miniz.c)
target_include_directories(comicreader_core_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
# Qt6::Qml is named explicitly (not leaned on through Qt6::Quick) because T27
# builds a real QQmlComponent to prove QML can still call imageUrl() with one
# argument now that the tier rides on a default argument.
target_link_libraries(comicreader_core_harness PRIVATE Qt6::Core Qt6::Gui Qt6::Qml Qt6::Quick)

get_target_property(COMICREADER_LIVE_TEST_SOURCES comicreader_core_harness SOURCES)
list(REMOVE_ITEM COMICREADER_LIVE_TEST_SOURCES ../tests/comicreader_core_harness.cpp)
add_executable(comicreader_live_pages_harness
    ../tests/comicreader_live_pages_harness.cpp ${COMICREADER_LIVE_TEST_SOURCES})
target_include_directories(comicreader_live_pages_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(comicreader_live_pages_harness PRIVATE Qt6::Core Qt6::Gui Qt6::Qml Qt6::Quick)

# ── Biblio PDFs in the comic reader (Agent 1, 2026-12-16): the desktop Qt PDF backend, the
#    {pdf, pdfPage} descriptor, and a core decode through the installed render hook. ──
if(NOT ANDROID AND TARGET Qt6::Pdf)
    add_executable(comicreader_pdf_harness
        ../tests/comicreader_pdf_harness.cpp ${COMICREADER_LIVE_TEST_SOURCES}
        comicreader/ComicReaderPdf.h comicreader/ComicReaderPdf_desktop.cpp)
    target_include_directories(comicreader_pdf_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
    target_link_libraries(comicreader_pdf_harness PRIVATE Qt6::Core Qt6::Gui Qt6::Qml Qt6::Quick Qt6::Pdf)
endif()


# ── Comic Reader overhaul (plan 2026-07-28, Task 1): the image-provider seam on
#    its own. Isolates ComicReaderProvider + ComicReaderImageResponse against a
#    hand-filled page cache and a bare live-generation atomic — no core, no
#    decode coordinator, no archive IO — so the response LIFECYCLE is what gets
#    tested: async publication, cancel-before-publish, the retired-generation
#    guard, and unservable requests still finishing exactly once. Publication is
#    queued back to the response's thread, so an event loop is pumped to deliver
#    it — a QGuiApplication one, because QQuickTextureFactory needs a GUI app to
#    resolve the scenegraph adaptation backend (so a headless run of this and of
#    comicreader_core_harness wants QT_QPA_PLATFORM=offscreen). QQuickImageResponse
#    and QQuickTextureFactory live in Qt6::Quick; QImage scaling in Qt6::Gui.
#    No Qt6::Test: QVERIFY/QTRY_COMPARE only compile inside a void QTest slot,
#    not in this family's failure-collecting main(). See the harness header. ──
add_executable(comicreader_provider_harness
    ../tests/comicreader_provider_harness.cpp
    comicreader/ComicReaderProvider.cpp comicreader/ComicReaderProvider.h
    comicreader/ComicReaderImageResponse.cpp comicreader/ComicReaderImageResponse.h
    comicreader/ComicReaderRenderProfile.cpp comicreader/ComicReaderRenderProfile.h
    comicreader/ComicReaderPageCache.cpp comicreader/ComicReaderPageCache.h
    comicreader/ComicReaderScaleCache.cpp comicreader/ComicReaderScaleCache.h)
target_include_directories(comicreader_provider_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(comicreader_provider_harness PRIVATE Qt6::Core Qt6::Gui Qt6::Quick)

add_executable(download_file_ops_harness
    ../tests/download_file_ops_harness.cpp
)
target_include_directories(download_file_ops_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(download_file_ops_harness PRIVATE Qt6::Core)

# ── BiblioCatalog Discover/Explore foundation (plan 2026-08-03, Task 1): the
#    controlled taxonomy/facet mapper (spec 6.3 / 4.3) and the deterministic,
#    pure ranking functions (spec 7) in isolation. No providers, no SQLite, no
#    QML — value types + mapping tables + pure functions only, so the harness is
#    a reliable RED/GREEN oracle. Pure Qt6::Core (QString/QStringList/QDateTime). ──
add_executable(biblio_catalog_logic_harness
    ../tests/biblio_catalog_logic_harness.cpp
    engine/BiblioCatalogTypes.h
    engine/BiblioTaxonomy.cpp
    engine/BiblioTaxonomy.h
    engine/BiblioRanking.cpp
    engine/BiblioRanking.h
    # Task 2: keyless Apple/Open Library parsing + canonical work identity.
    engine/BiblioArtworkUrl.h
    engine/BiblioProviders.cpp
    engine/BiblioProviders.h
    engine/BiblioCanonicalizer.cpp
    engine/BiblioCanonicalizer.h
)
target_include_directories(biblio_catalog_logic_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
# Task 2 fixtures (Apple RSS/Search + Open Library) are read at runtime via this
# baked-in absolute path (house pattern: TANKOBAN_FIXTURES_DIR).
target_compile_definitions(biblio_catalog_logic_harness PRIVATE
    BIBLIO_FIXTURES_DIR="${CMAKE_CURRENT_SOURCE_DIR}/../tests/fixtures/biblio")
target_link_libraries(biblio_catalog_logic_harness PRIVATE Qt6::Core)

# ── BiblioCatalog Discover/Explore (plan 2026-08-03, Task 3): the SQLite
#    snapshot store (spec 8). Atomic publication of daily catalogue snapshots
#    (works/editions/sources/facets/rankings + eight-day ranking history),
#    transactional validation with atomic active-snapshot-ID swap, stable paged
#    reads, exact facet filtering, explicit gating, and seven-day retention
#    pruning. Pure Qt6::Core + Qt6::Sql; the harness opens a fresh temp DB per
#    test so no real app database is ever clobbered. Runs from build-msvc so the
#    bundled qsqlite.dll resolves at runtime. ──
add_executable(biblio_catalog_store_harness
    ../tests/biblio_catalog_store_harness.cpp
    engine/BiblioCatalogStore.cpp
    engine/BiblioCatalogStore.h
    engine/BiblioCatalogTypes.h
    engine/BiblioArtworkUrl.h
    engine/BiblioTaxonomy.cpp
    engine/BiblioTaxonomy.h)
target_include_directories(biblio_catalog_store_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(biblio_catalog_store_harness PRIVATE Qt6::Core Qt6::Sql)

# ── BiblioCatalog Discover/Explore (plan 2026-08-03, Task 4): the daily
#    keyless refresh coordinator in isolation, against a FAKE transport (no
#    real network in a test). Proves request coalescing, once-per-local-day
#    gating, forced refresh, the <=4 concurrency cap, cached first paint,
#    partial-provider failure, total failure preserving the prior snapshot,
#    and first-run failure leaving ready==false. Pulls in the full engine
#    chain (taxonomy/ranking/providers/canonicalizer/store) since the
#    coordinator drives all of it. Qt6::Sql for the store; Qt6::Network only
#    for the header declaring BiblioNetworkTransport (unused by the fake path,
#    but the translation unit still needs QNetworkAccessManager/QNetworkReply
#    to compile). ──
add_executable(biblio_catalog_service_harness
    ../tests/biblio_catalog_service_harness.cpp
    engine/BiblioCatalog.cpp
    engine/BiblioCatalog.h
    engine/BiblioCatalogStore.cpp
    engine/BiblioCatalogStore.h
    engine/BiblioCatalogTypes.h
    engine/BiblioTaxonomy.cpp
    engine/BiblioTaxonomy.h
    engine/BiblioRanking.cpp
    engine/BiblioRanking.h
    engine/BiblioArtworkUrl.h
    engine/BiblioProviders.cpp
    engine/BiblioProviders.h
    engine/BiblioCanonicalizer.cpp
    engine/BiblioCanonicalizer.h
)
target_include_directories(biblio_catalog_service_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(biblio_catalog_service_harness PRIVATE Qt6::Core Qt6::Network Qt6::Sql Qt6::Concurrent)

# Versioned universe/tribute data over the existing bounded semantic transport.
add_executable(source_content_store_harness
    ../tests/source_content_store_harness.cpp
    engine/SourceContentStore.cpp engine/SourceContentStore.h
    engine/UniverseArtworkCache.cpp engine/UniverseArtworkCache.h
    engine/CatalogRemote.cpp engine/CatalogRemote.h)
target_include_directories(source_content_store_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(source_content_store_harness PRIVATE Qt6::Core Qt6::Gui Qt6::Network Qt6::Concurrent)
add_test(NAME colosseum.source_content_store_harness COMMAND source_content_store_harness)

add_executable(source_content_refresh_harness
    ../tests/source_content_refresh_harness.cpp
    engine/SourceContentStore.cpp engine/SourceContentStore.h
    engine/UniverseArtworkCache.cpp engine/UniverseArtworkCache.h
    engine/CatalogRemote.cpp engine/CatalogRemote.h)
target_include_directories(source_content_refresh_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(source_content_refresh_harness PRIVATE Qt6::Core Qt6::Gui Qt6::Network Qt6::Concurrent)
add_test(NAME colosseum.source_content_refresh_harness COMMAND source_content_refresh_harness)

add_executable(universe_native_delivery_harness
    ../tests/universe_native_delivery_harness.cpp
    engine/SourceContentStore.cpp engine/SourceContentStore.h
    engine/UniverseArtworkCache.cpp engine/UniverseArtworkCache.h
    engine/UniverseArtworkImageProvider.cpp engine/UniverseArtworkImageProvider.h
    engine/CatalogRemote.cpp engine/CatalogRemote.h)
target_include_directories(universe_native_delivery_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(universe_native_delivery_harness PRIVATE Qt6::Core Qt6::Gui Qt6::Network Qt6::Qml Qt6::Quick Qt6::Concurrent)
add_test(NAME colosseum.universe_native_delivery_harness COMMAND universe_native_delivery_harness "${CMAKE_CURRENT_SOURCE_DIR}/..")
set_tests_properties(colosseum.universe_native_delivery_harness PROPERTIES
    ENVIRONMENT "QT_QPA_PLATFORM=offscreen;QT_QUICK_BACKEND=software;QT_QUICK_CONTROLS_STYLE=Basic")

add_executable(universe_artwork_harness
    ../tests/universe_artwork_harness.cpp
    engine/SourceContentStore.cpp engine/SourceContentStore.h
    engine/UniverseArtworkCache.cpp engine/UniverseArtworkCache.h
    engine/UniverseArtworkImageProvider.cpp engine/UniverseArtworkImageProvider.h
    engine/CatalogRemote.cpp engine/CatalogRemote.h)
target_include_directories(universe_artwork_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(universe_artwork_harness PRIVATE Qt6::Core Qt6::Gui Qt6::Network Qt6::Qml Qt6::Quick Qt6::Concurrent)
add_test(NAME colosseum.universe_artwork_harness COMMAND universe_artwork_harness "${CMAKE_CURRENT_SOURCE_DIR}/..")
set_tests_properties(colosseum.universe_artwork_harness PROPERTIES
    ENVIRONMENT "QT_QPA_PLATFORM=offscreen;QT_QUICK_BACKEND=software")

add_executable(catalog_remote_harness
    ../tests/catalog_remote_harness.cpp
    engine/CatalogRemote.cpp engine/CatalogRemote.h
    engine/ImdbCatalog.cpp engine/ImdbCatalog.h
    engine/MalCatalog.cpp engine/MalCatalog.h
    engine/ComicsCatalog.cpp engine/ComicsCatalog.h
    engine/VaultKit.cpp engine/VaultKit.h)
target_include_directories(catalog_remote_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(catalog_remote_harness PRIVATE Qt6::Core Qt6::Network Qt6::Sql Qt6::Concurrent)
add_test(NAME colosseum.catalog_remote_harness COMMAND catalog_remote_harness)

# Offline CC0 audiobook catalogue acceptance: no installed app or profile.
add_executable(audiobook_catalogue_harness
    ../tests/audiobook_catalogue_harness.cpp
    engine/AudiobookCatalog.cpp engine/AudiobookCatalog.h
    engine/CatalogRemote.cpp engine/CatalogRemote.h)
target_include_directories(audiobook_catalogue_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(audiobook_catalogue_harness PRIVATE Qt6::Core Qt6::Network Qt6::Sql Qt6::Concurrent)
add_test(NAME colosseum.audiobook_catalogue_harness COMMAND audiobook_catalogue_harness
    "${CMAKE_CURRENT_SOURCE_DIR}/../server/content-api/tests/fixtures/audiobooks-cc0-fixture.sqlite")

add_executable(static_catalogue_resolver_harness
    ../tests/static_catalogue_resolver_harness.cpp
    ../tests/static_catalogue_probe.cpp
    engine/CatalogRemote.cpp engine/CatalogRemote.h
    engine/TankobanCatalog.cpp engine/TankobanCatalog.h)
target_include_directories(static_catalogue_resolver_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(static_catalogue_resolver_harness PRIVATE Qt6::Core Qt6::Network Qt6::Sql)
add_test(NAME colosseum.static_catalogue_resolver_harness COMMAND static_catalogue_resolver_harness)

# Every existing owner/test that compiles either transport needs the same resolver.
# Keep this in one place so focused harnesses cannot silently omit its implementation.
get_property(_catalogue_owner_targets DIRECTORY PROPERTY BUILDSYSTEM_TARGETS)
foreach(_catalogue_target IN LISTS _catalogue_owner_targets)
    get_target_property(_catalogue_sources ${_catalogue_target} SOURCES)
    if("${_catalogue_sources}" MATCHES "engine/(CatalogRemote|TankobanCatalog)\\.cpp"
       AND NOT "${_catalogue_sources}" MATCHES "engine/StaticCatalogueResolver\\.cpp")
        target_sources(${_catalogue_target} PRIVATE
            engine/StaticCatalogueResolver.cpp engine/StaticCatalogueResolver.h)
    endif()
endforeach()

# ── CTest registration seam (test ledger, migration slice 2 — 2026-08-06) ────
# One standard discovery layer over the EXISTING harness estate; registrations
# live in tests/CMakeLists.txt, never here. include(CTest) defines BUILD_TESTING
# (default ON); OFF skips registration entirely and changes nothing else — the
# harness targets above build either way, exactly as before this seam existed.
set(COLOSSEUM_VINYL_RUNTIME_DIR "" CACHE PATH "Prepared app-owned Vinyl Python runtime (optional online catalogue)")
add_custom_command(TARGET colosseum POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E make_directory "$<TARGET_FILE_DIR:colosseum>/scripts/vinyl"
    COMMAND ${CMAKE_COMMAND} -E copy_if_different "${CMAKE_CURRENT_SOURCE_DIR}/../scripts/vinyl/provider.py" "$<TARGET_FILE_DIR:colosseum>/scripts/vinyl/provider.py"
    VERBATIM)
if(COLOSSEUM_VINYL_RUNTIME_DIR)
    set(vinyl_runtime_guard "${CMAKE_CURRENT_SOURCE_DIR}/bootstrap/verify_vinyl_catalogue_runtime.cmake")
    include("${vinyl_runtime_guard}")
    colosseum_assert_split_vinyl_runtime("${COLOSSEUM_VINYL_RUNTIME_DIR}")
    if(NOT EXISTS "${COLOSSEUM_VINYL_RUNTIME_DIR}/python.exe" AND WIN32)
        message(FATAL_ERROR "COLOSSEUM_VINYL_RUNTIME_DIR must contain the prepared python.exe")
    endif()
    add_custom_command(TARGET colosseum POST_BUILD
        COMMAND ${CMAKE_COMMAND} "-DVINYL_RUNTIME_TREE=${COLOSSEUM_VINYL_RUNTIME_DIR}" -P "${vinyl_runtime_guard}"
        COMMAND ${CMAKE_COMMAND} "-DVINYL_RUNTIME_TREE=$<TARGET_FILE_DIR:colosseum>/scripts/vinyl/runtime" -P "${vinyl_runtime_guard}"
        COMMAND ${CMAKE_COMMAND} -E copy_directory "${COLOSSEUM_VINYL_RUNTIME_DIR}" "$<TARGET_FILE_DIR:colosseum>/scripts/vinyl/runtime"
        VERBATIM)
endif()
include(CTest)
if(BUILD_TESTING)
    add_subdirectory("${CMAKE_CURRENT_SOURCE_DIR}/../tests"
                     "${CMAKE_CURRENT_BINARY_DIR}/tests")
endif()

# Bounded synthetic lifecycle fixture guards. No fixture command exists in the
# production-default app unless COLOSSEUM_ENABLE_VINYL_TEST_FIXTURES is enabled.
if(BUILD_TESTING)
    add_executable(vinyl_test_profile_controller_harness
        ../tests/vinyl_test_profile_controller_harness.cpp
        devtools/VinylTestProfileController.h)
    target_include_directories(vinyl_test_profile_controller_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
    target_link_libraries(vinyl_test_profile_controller_harness PRIVATE Qt6::Core)
    add_test(NAME colosseum.vinyl_test_profile_controller
             COMMAND vinyl_test_profile_controller_harness)
    set_tests_properties(colosseum.vinyl_test_profile_controller PROPERTIES LABELS "unit;vinyl")
endif()

if(BUILD_TESTING)
    add_executable(vinyl_personal_state_harness
        ../tests/vinyl_personal_state_harness.cpp CollectionStore.h)
    target_include_directories(vinyl_personal_state_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
    target_link_libraries(vinyl_personal_state_harness PRIVATE Qt6::Core)
    add_test(NAME colosseum.vinyl_personal_state COMMAND vinyl_personal_state_harness)
    set_tests_properties(colosseum.vinyl_personal_state PROPERTIES LABELS "unit;vinyl")
    add_executable(vinyl_taste_preferences_harness
        ../tests/vinyl_taste_preferences_harness.cpp SearchHistoryStore.h
        account/ProfilePreferencesStore.cpp account/ProfilePreferencesStore.h
        account/RatingsReviewsConversionMap.cpp account/RatingsReviewsConversionMap.h)
    target_include_directories(vinyl_taste_preferences_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
    target_link_libraries(vinyl_taste_preferences_harness PRIVATE Qt6::Core)
    add_test(NAME colosseum.vinyl_taste_preferences COMMAND vinyl_taste_preferences_harness)
    set_tests_properties(colosseum.vinyl_taste_preferences PROPERTIES LABELS "unit;vinyl")
endif()

if(BUILD_TESTING)
    add_executable(vinyl_session_store_harness
        ../tests/vinyl_session_store_harness.cpp SessionStore.h)
    target_include_directories(vinyl_session_store_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
    target_link_libraries(vinyl_session_store_harness PRIVATE Qt6::Core feria_discovery)
    add_test(NAME colosseum.vinyl_session_store COMMAND vinyl_session_store_harness)
    set_tests_properties(colosseum.vinyl_session_store PROPERTIES LABELS "unit;vinyl")
endif()
add_executable(tankoyomi_addon_store_harness
    ../tests/tankoyomi_addon_store_harness.cpp update/UpdateTrust.cpp)
target_include_directories(tankoyomi_addon_store_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(tankoyomi_addon_store_harness PRIVATE tankoyomi_addon_store Qt6::Core Qt6::Network colosseum_update_crypto)
add_executable(tankoyomi_device_runtime_harness
    ../tests/tankoyomi_device_runtime_harness.cpp
    engine/TankoyomiScriptProvider.cpp engine/TankoyomiScriptProvider.h
    engine/MangaImageHostResolver.cpp engine/TankoyomiNetworkPolicy.cpp update/UpdateTrust.cpp)
target_include_directories(tankoyomi_device_runtime_harness PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(tankoyomi_device_runtime_harness PRIVATE tankoyomi_addon_store Qt6::Core Qt6::Network Qt6::Qml colosseum_update_crypto)
if(BUILD_TESTING)
    add_test(NAME colosseum.tankoyomi_addon_store COMMAND tankoyomi_addon_store_harness)
    set_tests_properties(colosseum.tankoyomi_addon_store PROPERTIES
        LABELS "unit;tankoyomi;network" TIMEOUT 30)
    add_test(NAME colosseum.tankoyomi_device_runtime COMMAND tankoyomi_device_runtime_harness)
    set_tests_properties(colosseum.tankoyomi_device_runtime PROPERTIES
        LABELS "unit;tankoyomi;network" TIMEOUT 45
        WORKING_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}/..")
endif()
foreach(tankoyomi_runtime_target IN ITEMS
    tankoyomi_script_provider_transport_harness tankoyomi_worker_transport_harness
    tankoyomi_service_runtime_harness tankoyomi_service_configuration_harness
    tankoyomi_provider_attempt_timeout_harness tankoyomi_provider_live_harness
    tankoyomi_page_security_harness manga_downloader_cancel_harness manga_live_reading_harness)
    target_sources(${tankoyomi_runtime_target} PRIVATE update/UpdateTrust.cpp)
    target_link_libraries(${tankoyomi_runtime_target} PRIVATE tankoyomi_addon_store colosseum_update_crypto)
endforeach()
endif() # NOT ANDROID: desktop harness/test estate

# Runtime inspection/capture share one walker and one bounded diary.
target_sources(colosseum PRIVATE
    devtools/RuntimeIntrospection.cpp devtools/RuntimeIntrospection.h
    devtools/RuntimeDirector.cpp devtools/RuntimeDirector.h
    devtools/RuntimeCaptureObserver.cpp devtools/RuntimeCaptureObserver.h)
if(TARGET lanista_harness)
    target_sources(lanista_harness PRIVATE
        devtools/RuntimeIntrospection.cpp devtools/RuntimeIntrospection.h
        devtools/RuntimeDirector.cpp devtools/RuntimeDirector.h)
endif()
if(WIN32)
    target_sources(colosseum PRIVATE
        devtools/RuntimeCaptureBundle.cpp devtools/RuntimeCaptureBundle.h)
endif()
include("${CMAKE_CURRENT_SOURCE_DIR}/cmake/RuntimeEvidence.cmake")
