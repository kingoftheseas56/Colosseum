# tests/CMakeLists.txt — CTest registration for the EXISTING harness estate.
#
# This file registers; it never defines targets or modifies test sources. The
# harnesses keep their house contract (stdout sentinel + exit code) — CTest
# consumes the exit code, which is authoritative. What registration buys:
# standard discovery (`ctest -N`), selection (`ctest -R name` / `-L label`),
# uniform red/green reporting, and a path to machine-readable output — the
# fuse box over detectors that already existed.
#
# Ledger: docs/colosseum-test-verification.md (keep it true in the same commit
# as any change here). Pilot set = the ledger's "lowest-risk first
# registrations": deterministic, QTemporaryDir/test-mode isolated, no network,
# no GUI-platform traps. Registrations grow deliberately — never register
# live-network probes, seeders, or destructive gates as ordinary tests.


add_subdirectory(home_servers)
add_subdirectory(audiobook_torrent_transport)

if(WIN32)
    add_subdirectory(feria_host_probe)
endif()

add_executable(feria_account_store_test feria_account_store_test.cpp)
target_link_libraries(feria_account_store_test PRIVATE feria_discovery Qt6::Core)
add_test(NAME colosseum.feria_account_store_test COMMAND feria_account_store_test)
add_executable(feria_media_contract_test feria_media_contract_test.cpp)
target_link_libraries(feria_media_contract_test PRIVATE feria_discovery Qt6::Core)
add_test(NAME colosseum.feria_media_contract_test COMMAND feria_media_contract_test)
find_package(Qt6 QUIET COMPONENTS QuickTest)
if(TARGET Qt6::QuickTest)
    add_executable(feria_resume_qml_test feria_resume_qml_test.cpp)
    set_target_properties(feria_resume_qml_test PROPERTIES AUTOMOC ON)
    target_link_libraries(feria_resume_qml_test PRIVATE feria_discovery Qt6::QuickTest Qt6::Qml)
    add_test(NAME colosseum.feria_resume_qml_test COMMAND feria_resume_qml_test
        -input "${CMAKE_CURRENT_SOURCE_DIR}/feria_resume_probe")
    # Explicit reviewer target: real engines, not an ordinary headless unit gate.
    add_executable(feria_wrapper_qml_test feria_resume_qml_test.cpp)
    set_target_properties(feria_wrapper_qml_test PROPERTIES AUTOMOC ON)
    target_compile_definitions(feria_wrapper_qml_test PRIVATE FERIA_WRAPPER_RUNTIME)
    target_link_libraries(feria_wrapper_qml_test PRIVATE feria_discovery Qt6::QuickTest Qt6::Qml Qt6::WebEngineQuick)
    # Real retained WebEngine pages: run explicitly in a graphical desktop.
    # This is not a mocked/headless CTest pass or an additional X11 CI gate.
    add_executable(feria_session_runtime_test feria_session_runtime_test.cpp
        "${CMAKE_CURRENT_SOURCE_DIR}/../native/SessionStore.h")
    set_target_properties(feria_session_runtime_test PROPERTIES AUTOMOC ON)
    target_include_directories(feria_session_runtime_test PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}/../native")
    target_link_libraries(feria_session_runtime_test PRIVATE feria_discovery
        Qt6::QuickTest Qt6::WebEngineQuick Qt6::Network)
endif()

add_executable(feria_availability_test feria_availability_test.cpp)
target_link_libraries(feria_availability_test PRIVATE feria_discovery Qt6::Core)
add_test(NAME colosseum.feria_availability_test COMMAND feria_availability_test)

find_program(COLOSSEUM_FERIA_TEST_NODE NAMES node)
if(COLOSSEUM_FERIA_TEST_NODE)
    add_test(NAME colosseum.audiobook_recording_session
        COMMAND "${COLOSSEUM_FERIA_TEST_NODE}"
                "${CMAKE_CURRENT_SOURCE_DIR}/audiobook_torrent_transport/session_recording_test.mjs")
    add_test(NAME colosseum.audiobook_player_session
        COMMAND "${COLOSSEUM_FERIA_TEST_NODE}"
                "${CMAKE_CURRENT_SOURCE_DIR}/audiobook_torrent_transport/session_player_test.mjs")
    foreach(test_name feria_playback feria_resume feria_resume_repairs feria_connectors feria_youtube_music)
        add_test(NAME colosseum.${test_name}_test
            COMMAND "${COLOSSEUM_FERIA_TEST_NODE}" "${CMAKE_CURRENT_SOURCE_DIR}/${test_name}_test.mjs")
    endforeach()
    add_test(NAME colosseum.feria_app_mode_test
        COMMAND "${COLOSSEUM_FERIA_TEST_NODE}" "${CMAKE_CURRENT_SOURCE_DIR}/feria_app_mode_test.mjs")
    # ABB uses QML library JavaScript exercised through deterministic Node fixtures.
    # Run from the source root so the existing fixture-relative paths stay valid.
    foreach(abb_test abb_parse abb_adapter)
        add_test(NAME colosseum.${abb_test}_test
            COMMAND "${COLOSSEUM_FERIA_TEST_NODE}" "${CMAKE_CURRENT_SOURCE_DIR}/${abb_test}_test.mjs")
        set_tests_properties(colosseum.${abb_test}_test PROPERTIES
            WORKING_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}/.."
            LABELS "unit;audiobooks;abb"
            TIMEOUT 30)
    endforeach()
endif()

# One place to grow the pilot set. Each entry: target name + labels.
function(colosseum_register_harness target)
    add_test(NAME "colosseum.${target}" COMMAND ${target})
    set_tests_properties("colosseum.${target}" PROPERTIES
        LABELS "${ARGN}"
        # GUI-subsystem binaries are silent without this — ledger, env traps.
        ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
        # The house contract: exit 0 is the ONLY green.
        TIMEOUT 120)
endfunction()

# ── Pilot set (ledger: "Migration candidates — pilot CTest registration") ────
colosseum_register_harness(window_state_policy_harness   unit;windows)
colosseum_register_harness(search_history_store_harness  unit)
colosseum_register_harness(session_store_harness unit;session)
colosseum_register_harness(background_work_coordinator_harness unit)
colosseum_register_harness(foreground_priority_governor_harness unit;responsiveness)
colosseum_register_harness(background_activity_registry_harness unit)
colosseum_register_harness(background_work_composition_harness unit;composition)
colosseum_register_harness(platform_services_harness unit;platform)
colosseum_register_harness(progress_store_harness        unit)
colosseum_register_harness(collection_store_harness      unit)
colosseum_register_harness(cbz_archive_harness           unit)
colosseum_register_harness(poster_scoreboard_harness     unit)
colosseum_register_harness(cover_delivery_harness        unit;network;cover)
colosseum_register_harness(loopback_pin_proxy_harness    unit;network)
colosseum_register_harness(pin_proxy_factory_harness     unit;network)
colosseum_register_harness(startup_layout_harness        unit;bootstrap)
colosseum_register_harness(instance_lock_harness         unit;bootstrap)
colosseum_register_harness(app_data_migration_harness    unit;bootstrap)
colosseum_register_harness(ipv4_pin_store_harness        unit;bootstrap;network)
colosseum_register_harness(manga_image_host_resolver_harness unit;network)
colosseum_register_harness(comicreader_cache_harness     unit)
colosseum_register_harness(biblio_catalog_logic_harness  unit)
colosseum_register_harness(manga_downloader_cancel_harness unit;responsiveness)
colosseum_register_harness(manga_live_reading_harness unit;manga;network)
colosseum_register_harness(comicreader_live_pages_harness unit;comicreader)
set_property(TEST colosseum.comicreader_live_pages_harness APPEND PROPERTY
    ENVIRONMENT "QT_QPA_PLATFORM=offscreen")
colosseum_register_harness(reader2_stores_harness        unit;reader2)
colosseum_register_harness(reader2_bridge_harness        unit;reader2)
colosseum_register_harness(reader2_profile_privacy_harness unit;reader2;account)
colosseum_register_harness(reader2_profile_runtime_harness unit;reader2;account;profile)
colosseum_register_harness(reader2_autoattach_harness    unit;reader2)

# Tankoyomi configuration policy: deterministic manifest/inventory, persisted
# overlay, and service candidate selection. The network runtime probe remains
# intentionally unregistered; these harnesses cover the no-network boundary.
colosseum_register_harness(tankoyomi_script_provider_transport_harness unit;tankoyomi;network)
colosseum_register_harness(tankoyomi_worker_transport_harness unit;tankoyomi;network)
colosseum_register_harness(tankorent_worker_transport_harness unit;torrent;network)
colosseum_register_harness(audiobook_torrents_harness unit;torrent)
colosseum_register_harness(manga_nyaa_worker_harness unit;torrent;network)
colosseum_register_harness(tankoyomi_page_security_harness unit;tankoyomi;network)
colosseum_register_harness(tankoyomi_provider_attempt_timeout_harness unit;tankoyomi;network)
colosseum_register_harness(tankoyomi_series_matcher_harness unit;tankoyomi)
colosseum_register_harness(tankoyomi_network_policy_harness unit;tankoyomi;network)
colosseum_register_harness(tankoyomi_provider_registry_harness unit;tankoyomi)
colosseum_register_harness(tankoyomi_configuration_store_harness unit;tankoyomi)
colosseum_register_harness(tankoyomi_service_configuration_harness unit;tankoyomi)

if(WIN32)
    add_test(NAME colosseum.tankoban_discover_async_preservation
        COMMAND "$<TARGET_FILE_DIR:Qt6::Core>/qml.exe"
                -platform offscreen
                "${CMAKE_CURRENT_SOURCE_DIR}/tankoban_discover_async_preservation_harness.qml")
    set_tests_properties(colosseum.tankoban_discover_async_preservation PROPERTIES
        LABELS "unit;tankoban;discover;windows"
        ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1;QT_QUICK_BACKEND=software;QSG_RENDER_LOOP=basic;QT_QUICK_CONTROLS_STYLE=Basic"
        PASS_REGULAR_EXPRESSION "F1_COMPREHENSIVE_OK"
        TIMEOUT 60)

    add_test(NAME colosseum.reader2_logic
        COMMAND "$<TARGET_FILE_DIR:Qt6::Core>/qml.exe"
                -platform offscreen
                "${CMAKE_CURRENT_SOURCE_DIR}/reader2_logic_harness.qml")
    set_tests_properties(colosseum.reader2_logic PROPERTIES
        LABELS "unit;reader2;windows"
        ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
        PASS_REGULAR_EXPRESSION "VERDICT: PASS"
        TIMEOUT 120)

    add_test(NAME colosseum.reader2_runtime_contract
        COMMAND powershell -NoProfile -ExecutionPolicy Bypass
                -File "${CMAKE_CURRENT_SOURCE_DIR}/test_reader2_runtime_p0.ps1")
    set_tests_properties(colosseum.reader2_runtime_contract PROPERTIES
        LABELS "unit;reader2;windows"
        ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
        TIMEOUT 120)

endif()
# Multi-volume pack demux (Slice 1): parser table + Entry round-trip. No net,
# QTemporaryDir/isolated-AppData — deterministic, sentinel+exit-code contract.
colosseum_register_harness(comic_downloader_pack_demux_harness unit)
colosseum_register_harness(update_version_harness unit)
colosseum_register_harness(update_manifest_trust_harness unit)
colosseum_register_harness(update_release_client_harness unit)
colosseum_register_harness(catalog_vault_client_harness unit)
# Arc 21 comics catalogue intelligence (curated_source/coverage layer, 2026-08-23):
# fixture-only SQLite, no net, stale-db degradation covered — house sentinel+exit contract.
colosseum_register_harness(comics_catalog_arc21_harness unit)
colosseum_register_harness(update_download_harness unit)
colosseum_register_harness(update_service_harness unit)
colosseum_register_harness(update_install_bridge_harness unit;windows)

add_test(NAME colosseum.catalogue_cancellation_contract
         COMMAND powershell -NoProfile -ExecutionPolicy Bypass
                 -File "${CMAKE_CURRENT_SOURCE_DIR}/test_catalogue_cancellation_contract.ps1")
set_tests_properties(colosseum.catalogue_cancellation_contract PROPERTIES
    LABELS "unit;responsiveness;windows"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)

add_test(NAME colosseum.session_model_contract
         COMMAND powershell.exe -NoProfile -ExecutionPolicy Bypass -File
                 "${CMAKE_CURRENT_SOURCE_DIR}/test_session_model_p0.ps1")
set_tests_properties(colosseum.session_model_contract PROPERTIES
    LABELS "unit;session;windows"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)

# ── Qt Test targets (slice 3+) ───────────────────────────────────────────────
# Test-only Qt components: discovered HERE, under BUILD_TESTING, never linked
# into the shipping app (arc non-goal). Targets defined here are real Qt Tests:
# per-case reporting, data rows, selectable by function/tag.
find_package(Qt6 REQUIRED COMPONENTS Test Network WebSockets)

# Exercise the real Qt registration failure and the production module guard.
add_executable(tst_qml_module_guard auto/player/tst_qml_module_guard.cpp)
target_include_directories(tst_qml_module_guard PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}/../native")
target_compile_definitions(tst_qml_module_guard PRIVATE
    PLAYER_PAGE_SOURCE="${CMAKE_CURRENT_SOURCE_DIR}/../qml/PlayerPage.qml")
target_link_libraries(tst_qml_module_guard PRIVATE Qt6::Quick Qt6::Qml Qt6::Test)
set_target_properties(tst_qml_module_guard PROPERTIES
    AUTOMOC ON
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_qml_module_guard POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Test>" "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.qml_module_guard COMMAND tst_qml_module_guard)
set_tests_properties(colosseum.qttest.qml_module_guard PROPERTIES
    LABELS "unit;player;bootstrap" TIMEOUT 30 ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1")
set(CMAKE_AUTOMOC ON)

add_executable(application_shutdown_test application_shutdown_test.cpp)
target_include_directories(application_shutdown_test PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}/../native")
target_link_libraries(application_shutdown_test PRIVATE Qt6::Core Qt6::Qml)
add_test(NAME colosseum.application_shutdown_test COMMAND application_shutdown_test)
set_tests_properties(colosseum.application_shutdown_test PROPERTIES LABELS "unit;feria;update" TIMEOUT 10)

add_executable(feria_session_ownership_test feria_session_ownership_test.cpp
    "${CMAKE_CURRENT_SOURCE_DIR}/../native/SessionStore.h")
target_include_directories(feria_session_ownership_test PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}/../native")
target_link_libraries(feria_session_ownership_test PRIVATE feria_discovery Qt6::Test)
add_test(NAME colosseum.feria_session_ownership_test COMMAND feria_session_ownership_test)
set_tests_properties(colosseum.feria_session_ownership_test PROPERTIES
    LABELS "unit;feria;session;profile" TIMEOUT 60)

# Slice-3 pilot: windowstatepolicy/windowmodestore contracts. Same production
# units and link set as the legacy window_state_policy_harness, which stays
# built and registered until parity review retires it (ledger, migration
# policy).
set(COLOSSEUM_NATIVE_DIR "${CMAKE_CURRENT_SOURCE_DIR}/../native")

# ProfileStoreRuntime owns the tracker delivery, scrobble, and progress-import
# runtimes in production. Keep focused profile/account test executables
# link-complete without pulling Arc 35 into a separate shared test library
# (the delivery test uses its own fault-injection build of these sources).
function(colosseum_add_tracker_delivery_runtime_sources target)
    target_sources(${target} PRIVATE
        "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerTypes.cpp"
        "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerTypes.h"
        "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerConnectionStore.cpp"
        "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerConnectionStore.h"
        "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerConnectionService.cpp"
        "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerConnectionService.h"
        "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerCredentialVault.cpp"
        "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerCredentialVault.h"
        "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerMappingStore.cpp"
        "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerMappingStore.h"
        "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerHistoryEvidenceStore.cpp"
        "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerHistoryEvidenceStore.h"
        "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerDeliveryStore.cpp"
        "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerDeliveryStore.h"
        "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerCanonicalDeliverySource.cpp"
        "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerCanonicalDeliverySource.h"
        "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerDeliveryRuntime.cpp"
        "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerDeliveryRuntime.h"
        "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerScrobbleStore.cpp"
        "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerScrobbleStore.h"
        "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerScrobbleRuntime.cpp"
        "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerScrobbleRuntime.h"
        "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerImportStore.cpp"
        "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerImportStore.h"
        "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerProgressImportOwner.cpp"
        "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerProgressImportOwner.h"
        "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerLifecycleCoordinator.cpp"
        "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerLifecycleCoordinator.h"
        "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerSyncSettingsStore.cpp"
        "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerSyncSettingsStore.h"
        "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerSyncCenterModel.cpp"
        "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerSyncCenterModel.h"
        "${COLOSSEUM_NATIVE_DIR}/trackers/SimklAuth.cpp"
        "${COLOSSEUM_NATIVE_DIR}/trackers/SimklAuth.h"
        "${COLOSSEUM_NATIVE_DIR}/trackers/SimklHttpTransport.cpp"
        "${COLOSSEUM_NATIVE_DIR}/trackers/SimklHttpTransport.h"
        "${COLOSSEUM_NATIVE_DIR}/trackers/SimklApiClient.cpp"
        "${COLOSSEUM_NATIVE_DIR}/trackers/SimklApiClient.h"
        "${COLOSSEUM_NATIVE_DIR}/trackers/SimklConnectionController.cpp"
        "${COLOSSEUM_NATIVE_DIR}/trackers/SimklConnectionController.h"
        "${COLOSSEUM_NATIVE_DIR}/trackers/SimklSyncRuntime.cpp"
        "${COLOSSEUM_NATIVE_DIR}/trackers/SimklSyncRuntime.h"
        "${COLOSSEUM_NATIVE_DIR}/trackers/MalProtocol.cpp"
        "${COLOSSEUM_NATIVE_DIR}/trackers/MalProtocol.h"
        "${COLOSSEUM_NATIVE_DIR}/trackers/MalLoopbackServer.cpp"
        "${COLOSSEUM_NATIVE_DIR}/trackers/MalLoopbackServer.h"
        "${COLOSSEUM_NATIVE_DIR}/trackers/MalHttpTransport.cpp"
        "${COLOSSEUM_NATIVE_DIR}/trackers/MalHttpTransport.h"
        "${COLOSSEUM_NATIVE_DIR}/trackers/MalApiClient.cpp"
        "${COLOSSEUM_NATIVE_DIR}/trackers/MalApiClient.h"
        "${COLOSSEUM_NATIVE_DIR}/trackers/MalListStateStore.cpp"
        "${COLOSSEUM_NATIVE_DIR}/trackers/MalListStateStore.h"
        "${COLOSSEUM_NATIVE_DIR}/trackers/MalConnectionController.cpp"
        "${COLOSSEUM_NATIVE_DIR}/trackers/MalConnectionController.h"
        "${COLOSSEUM_NATIVE_DIR}/trackers/MalSyncRuntime.cpp"
        "${COLOSSEUM_NATIVE_DIR}/trackers/MalSyncRuntime.h"
        "${COLOSSEUM_NATIVE_DIR}/trackers/AniListProtocol.cpp"
        "${COLOSSEUM_NATIVE_DIR}/trackers/AniListProtocol.h"
        "${COLOSSEUM_NATIVE_DIR}/trackers/AniListHttpTransport.cpp"
        "${COLOSSEUM_NATIVE_DIR}/trackers/AniListHttpTransport.h"
        "${COLOSSEUM_NATIVE_DIR}/trackers/AniListApiClient.cpp"
        "${COLOSSEUM_NATIVE_DIR}/trackers/AniListApiClient.h"
        "${COLOSSEUM_NATIVE_DIR}/trackers/AniListLoopbackServer.cpp"
        "${COLOSSEUM_NATIVE_DIR}/trackers/AniListLoopbackServer.h"
        "${COLOSSEUM_NATIVE_DIR}/trackers/AniListConnectionController.cpp"
        "${COLOSSEUM_NATIVE_DIR}/trackers/AniListConnectionController.h"
        "${COLOSSEUM_NATIVE_DIR}/trackers/AniListSyncRuntime.cpp"
        "${COLOSSEUM_NATIVE_DIR}/trackers/AniListSyncRuntime.h"
        "${COLOSSEUM_NATIVE_DIR}/trackers/TraktAuth.cpp"
        "${COLOSSEUM_NATIVE_DIR}/trackers/TraktAuth.h"
        "${COLOSSEUM_NATIVE_DIR}/trackers/TraktCodec.cpp"
        "${COLOSSEUM_NATIVE_DIR}/trackers/TraktCodec.h"
        "${COLOSSEUM_NATIVE_DIR}/trackers/TraktHttpTransport.cpp"
        "${COLOSSEUM_NATIVE_DIR}/trackers/TraktHttpTransport.h"
        "${COLOSSEUM_NATIVE_DIR}/trackers/TraktApiClient.cpp"
        "${COLOSSEUM_NATIVE_DIR}/trackers/TraktApiClient.h"
        "${COLOSSEUM_NATIVE_DIR}/trackers/TraktConnectionController.cpp"
        "${COLOSSEUM_NATIVE_DIR}/trackers/TraktConnectionController.h"
        "${COLOSSEUM_NATIVE_DIR}/trackers/TraktSyncRuntime.cpp"
        "${COLOSSEUM_NATIVE_DIR}/trackers/TraktSyncRuntime.h"
        "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerConnectionRouter.cpp"
        "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerConnectionRouter.h")
    # The SIMKL composition needs QtGui (QDesktopServices browser launch) and
    # QtNetwork (AUTH V2 transport) wherever ProfileStoreRuntime is compiled.
    target_link_libraries(${target} PRIVATE Qt6::Gui Qt6::Network)
endfunction()

function(colosseum_add_tracker_sync_center_sources target)
    target_sources(${target} PRIVATE
        "${COLOSSEUM_NATIVE_DIR}/account/ProfilePaths.cpp"
        "${COLOSSEUM_NATIVE_DIR}/account/ProfilePaths.h"
        "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerTypes.cpp"
        "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerTypes.h"
        "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerConnectionStore.cpp"
        "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerConnectionStore.h"
        "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerMappingStore.cpp"
        "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerMappingStore.h"
        "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerDeliveryStore.cpp"
        "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerDeliveryStore.h"
        "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerScrobbleStore.cpp"
        "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerScrobbleStore.h"
        "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerImportStore.cpp"
        "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerImportStore.h"
        "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerHistoryEvidenceStore.cpp"
        "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerHistoryEvidenceStore.h"
        "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerProgressImportOwner.cpp"
        "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerProgressImportOwner.h"
        "${COLOSSEUM_NATIVE_DIR}/ProgressStore.h"
        "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerSyncSettingsStore.cpp"
        "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerSyncSettingsStore.h"
        "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerSyncCenterModel.cpp"
        "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerSyncCenterModel.h")
endfunction()
add_executable(tst_window_state_policy
    auto/window/tst_window_state_policy.cpp
    "${COLOSSEUM_NATIVE_DIR}/player/windowstatepolicy.cpp"
    "${COLOSSEUM_NATIVE_DIR}/player/windowstatepolicy.h"
    "${COLOSSEUM_NATIVE_DIR}/player/windowmodestore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/player/windowmodestore.h")
target_include_directories(tst_window_state_policy PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(tst_window_state_policy
    PRIVATE Qt6::Core Qt6::Gui Qt6::Quick Qt6::Test)
# Land beside the app and the legacy harnesses: the Qt/FFmpeg DLLs are deployed
# into build-msvc/ (two POST_BUILD steps on the app target), and an exe in a
# subdirectory dies 0xc0000135 before main() — the exact disease the ledger
# records for the Player 2 lab. Verified live on this target's first run.
set_target_properties(tst_window_state_policy PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
# Qt6Test.dll is a test-only dependency no app deploy step ever staged — copy
# it beside the exe exactly like the app target stages Qt6Sql.dll. Without
# this the test dies 0xc0000135 before main() (verified live, both causes).
add_custom_command(TARGET tst_window_state_policy POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Test>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.window_state_policy
         COMMAND tst_window_state_policy)
set_tests_properties(colosseum.qttest.window_state_policy PROPERTIES
    LABELS "unit;windows;qttest"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)

# Theatre House HTTP Source slice 1: the map→mpv http-header-fields formatter as data rows
# (comma/colon safety + the third-party-JSON injection guards). Header-only unit under test, so
# the target compiles just the test TU. Same deploy pattern as tst_window_state_policy: land beside
# the app's Qt DLLs and stage Qt6Test.dll, or it dies 0xc0000135 before main().
add_executable(tst_http_header_fields auto/player/tst_http_header_fields.cpp)
target_include_directories(tst_http_header_fields PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(tst_http_header_fields PRIVATE Qt6::Core Qt6::Test)
set_target_properties(tst_http_header_fields PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_http_header_fields POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Test>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.http_header_fields
         COMMAND tst_http_header_fields)
set_tests_properties(colosseum.qttest.http_header_fields PROPERTIES
    LABELS "unit;qttest"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)

# ── Lanista layout verdict (Agent Visibility Phase 2, Slice L2, 2026-08-13) ──────────
# LanistaLayoutVerdict — the pure, header-only geometry evaluator behind the runner-local
# `layout_verdict` scenario step in native/tools/lanista.cpp: actionableNonzero/contained/
# noPeerOverlap rules plus the single-generation guarantee, resolved against dump-ui-shaped
# JSON with no bridge, no app, no QGuiApplication. Header-only under test, so the target
# compiles just the test TU — same deploy pattern as tst_http_header_fields: land beside the
# app's Qt DLLs and stage Qt6Test.dll, or the exe dies 0xc0000135 before main().
add_executable(tst_layout_verdict auto/lanista/tst_layout_verdict.cpp)
target_include_directories(tst_layout_verdict PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(tst_layout_verdict PRIVATE Qt6::Core Qt6::Test)
set_target_properties(tst_layout_verdict PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_layout_verdict POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Test>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.layout_verdict
         COMMAND tst_layout_verdict)
set_tests_properties(colosseum.qttest.layout_verdict PROPERTIES
    LABELS "unit;qttest"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)

# Lanista presentation capture contract: pure command construction for the
# runner-local FFmpeg recorder used by deterministic Reddit/demo journeys.
add_executable(tst_capture_runner auto/lanista/tst_capture_runner.cpp)
target_include_directories(tst_capture_runner PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(tst_capture_runner PRIVATE Qt6::Core Qt6::Gui Qt6::Test)
set_target_properties(tst_capture_runner PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_capture_runner POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Test>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.capture_runner COMMAND tst_capture_runner)
set_tests_properties(colosseum.qttest.capture_runner PROPERTIES
    LABELS "unit;qttest;lanista"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)

# Exercise probe formatting and event capture in an offscreen application without a window.
add_executable(tst_gui_responsiveness_probe
    auto/lanista/tst_gui_responsiveness_probe.cpp
    "${COLOSSEUM_NATIVE_DIR}/devtools/LanistaEventLog.cpp")
target_include_directories(tst_gui_responsiveness_probe PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(tst_gui_responsiveness_probe PRIVATE Qt6::Core Qt6::Gui Qt6::Network Qt6::Test)
set_target_properties(tst_gui_responsiveness_probe PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_gui_responsiveness_probe POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different "$<TARGET_FILE:Qt6::Core>" "${CMAKE_CURRENT_BINARY_DIR}/.."
    COMMAND ${CMAKE_COMMAND} -E copy_if_different "$<TARGET_FILE:Qt6::Gui>" "${CMAKE_CURRENT_BINARY_DIR}/.."
    COMMAND ${CMAKE_COMMAND} -E copy_if_different "$<TARGET_FILE:Qt6::Network>" "${CMAKE_CURRENT_BINARY_DIR}/.."
    COMMAND ${CMAKE_COMMAND} -E copy_if_different "$<TARGET_FILE:Qt6::Test>" "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.gui_responsiveness_probe
         COMMAND tst_gui_responsiveness_probe)
set_tests_properties(colosseum.qttest.gui_responsiveness_probe PROPERTIES
    LABELS "unit;qttest;lanista;responsiveness"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1;QT_QPA_PLATFORM=offscreen;QT_PLUGIN_PATH=$<TARGET_FILE_DIR:Qt6::Gui>/../plugins"
    TIMEOUT 120)

add_executable(tst_qml_smoothness_probes
    auto/lanista/tst_qml_smoothness_probes.cpp
    "${COLOSSEUM_NATIVE_DIR}/net/PosterTimingProbe.cpp"
    "${COLOSSEUM_NATIVE_DIR}/net/PosterTimingProbe.h"
    "${COLOSSEUM_NATIVE_DIR}/FrameTimingProbe.h")
target_include_directories(tst_qml_smoothness_probes PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(tst_qml_smoothness_probes PRIVATE Qt6::Core Qt6::Gui Qt6::Quick Qt6::Network Qt6::Test)
set_target_properties(tst_qml_smoothness_probes PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.qml_smoothness_probes COMMAND tst_qml_smoothness_probes)
set_tests_properties(colosseum.qttest.qml_smoothness_probes PROPERTIES
    LABELS "unit;qttest;responsiveness"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1;QT_QPA_PLATFORM=offscreen"
    TIMEOUT 120)

# Lanista timing contract: schema/order checks for opt-in per-step and lifecycle timing.
# Pure QtCore/QtTest; it does not boot an app or require a bridge.
add_executable(tst_lanista_timing auto/lanista/tst_lanista_timing.cpp)
target_include_directories(tst_lanista_timing PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(tst_lanista_timing PRIVATE Qt6::Core Qt6::Test)
set_target_properties(tst_lanista_timing PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_lanista_timing POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Test>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.lanista_timing
         COMMAND tst_lanista_timing)
set_tests_properties(colosseum.qttest.lanista_timing PROPERTIES
    LABELS "unit;qttest;lanista"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)

# Startup deferral contract: verifies the expensive but idempotent Collection/Biblio scans
# begin only after the native first-frame boundary and remain reachable from the timer.
add_test(NAME colosseum.startup_deferral_contract
         COMMAND powershell.exe -NoProfile -ExecutionPolicy Bypass -File
                 "${CMAKE_CURRENT_SOURCE_DIR}/test_startup_deferral_contract.ps1")
set_tests_properties(colosseum.startup_deferral_contract PROPERTIES
    LABELS "unit;responsiveness;windows"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)

# Startup responsiveness probe contract: keeps the native first-frame/Biblio ordering and
# deferred Home Continue rail wiring mechanically covered alongside the existing deferral gate.
add_test(NAME colosseum.startup_responsiveness_probe
         COMMAND powershell.exe -NoProfile -ExecutionPolicy Bypass -File
                 "${CMAKE_CURRENT_SOURCE_DIR}/test_startup_responsiveness_probe.ps1")
set_tests_properties(colosseum.startup_responsiveness_probe PROPERTIES
    LABELS "unit;responsiveness;windows"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)

if(WIN32)
    add_test(NAME colosseum.responsiveness_budget_gate
             COMMAND powershell.exe -NoProfile -ExecutionPolicy Bypass -File
                     "${CMAKE_CURRENT_SOURCE_DIR}/test_responsiveness_budget_gate.ps1")
    set_tests_properties(colosseum.responsiveness_budget_gate PROPERTIES
        LABELS "unit;responsiveness;windows"
        TIMEOUT 60)

    add_test(NAME colosseum.anime_order_async_persist_contract
             COMMAND powershell.exe -NoProfile -ExecutionPolicy Bypass -File
                     "${CMAKE_CURRENT_SOURCE_DIR}/test_anime_order_async_persist_p0.ps1")
    set_tests_properties(colosseum.anime_order_async_persist_contract PROPERTIES
        LABELS "unit;responsiveness;windows"
        TIMEOUT 60)
endif()

# World-warmer containment contract: automatic warming is opt-in, while explicit world
# navigation remains available for normal operation.
add_test(NAME colosseum.world_warmer_contract
         COMMAND powershell.exe -NoProfile -ExecutionPolicy Bypass -File
                 "${CMAKE_CURRENT_SOURCE_DIR}/test_world_warmer_contract.ps1")
set_tests_properties(colosseum.world_warmer_contract PROPERTIES
    LABELS "unit;responsiveness;windows"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)

# Home hidden-work contract: the retained Home surface must stop its carousel timer while a
# world is visible, without changing the explicit hide/show navigation boundary.
add_test(NAME colosseum.home_hidden_work_contract
         COMMAND powershell.exe -NoProfile -ExecutionPolicy Bypass -File
                 "${CMAKE_CURRENT_SOURCE_DIR}/test_home_hidden_work_contract.ps1")
set_tests_properties(colosseum.home_hidden_work_contract PROPERTIES
    LABELS "unit;responsiveness;windows"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)

# Retained world lifecycle contract: hidden pages preserve state but stand down timers,
# synchronous catalogue warmers, and Discover paging until activation.
add_test(NAME colosseum.world_lifecycle_contract
         COMMAND powershell.exe -NoProfile -ExecutionPolicy Bypass -File
                 "${CMAKE_CURRENT_SOURCE_DIR}/test_world_lifecycle_contract.ps1")
set_tests_properties(colosseum.world_lifecycle_contract PROPERTIES
    LABELS "unit;responsiveness;windows"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)

# Android phone immersive-navigation contract: the browsing tab bar follows the existing
# player/book/comic immersive authority instead of becoming a second full-canvas owner.
add_test(NAME colosseum.phone_immersive_nav_contract
         COMMAND powershell.exe -NoProfile -ExecutionPolicy Bypass -File
                 "${CMAKE_CURRENT_SOURCE_DIR}/test_phone_immersive_nav.ps1")
set_tests_properties(colosseum.phone_immersive_nav_contract PROPERTIES
    LABELS "unit;android;navigation;windows"
    TIMEOUT 120)

# Android phone keyboard-avoidance contract: QtActivity resizes above the IME and the narrow
# browsing tab bar stands down while the software keyboard owns the reduced viewport.
add_test(NAME colosseum.phone_keyboard_avoidance_contract
         COMMAND powershell.exe -NoProfile -ExecutionPolicy Bypass -File
                 "${CMAKE_CURRENT_SOURCE_DIR}/test_phone_keyboard_avoidance.ps1")
set_tests_properties(colosseum.phone_keyboard_avoidance_contract PROPERTIES
    LABELS "unit;android;navigation;windows"
    TIMEOUT 120)

# Android wide-navigation contract: narrow screens keep the bottom bar while landscape
# tablets/open foldables use the same registry and routes from a left rail.
add_test(NAME colosseum.wide_android_navigation_contract
         COMMAND powershell.exe -NoProfile -ExecutionPolicy Bypass -File
                 "${CMAKE_CURRENT_SOURCE_DIR}/test_wide_android_navigation.ps1")
set_tests_properties(colosseum.wide_android_navigation_contract PROPERTIES
    LABELS "unit;android;navigation;windows"
    TIMEOUT 120)

# Android symbol fallback contract: one coverage-qualified application font is registered
# only on Android, while existing QML symbol use sites remain platform-neutral.
add_test(NAME colosseum.android_symbol_fallback_contract
         COMMAND powershell.exe -NoProfile -ExecutionPolicy Bypass -File
                 "${CMAKE_CURRENT_SOURCE_DIR}/test_android_symbol_fallback.ps1")
set_tests_properties(colosseum.android_symbol_fallback_contract PROPERTIES
    LABELS "unit;android;fonts;windows"
    TIMEOUT 120)

# Search backpressure contract: surface exits and superseded queries abort transport while
# generation guards reject any callback that races with cancellation.
add_test(NAME colosseum.search_cancellation_contract
         COMMAND powershell.exe -NoProfile -ExecutionPolicy Bypass -File
                 "${CMAKE_CURRENT_SOURCE_DIR}/test_search_cancellation_contract.ps1")
set_tests_properties(colosseum.search_cancellation_contract PROPERTIES
    LABELS "unit;responsiveness;windows"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)

# Tankoban volume-index recovery must leave construction quickly and publish a
# single readiness boundary before any index-backed operation is allowed.
add_test(NAME colosseum.tankoban_startup_recovery_contract
         COMMAND powershell.exe -NoProfile -ExecutionPolicy Bypass -File
                 "${CMAKE_CURRENT_SOURCE_DIR}/test_tankoban_startup_recovery_contract.ps1")
set_tests_properties(colosseum.tankoban_startup_recovery_contract PROPERTIES
    LABELS "unit;responsiveness;windows"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)

# Downloads failure-title seam (2026-08-11 handoff): a fake volume owner exposes
# activeVolumeJobs() plus failed(id, reason), so the test drives the real
# LocalDownloads retention path without constructing the network/torrent stack.
add_executable(tst_local_downloads_failure
    auto/downloads/tst_local_downloads_failure.cpp
    auto/downloads/local_downloads_test_stubs.cpp
    "${COLOSSEUM_NATIVE_DIR}/engine/LocalDownloads.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/ComicCoverId.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/LocalDownloads.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/LocalDownloadsProjection.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/LocalDownloadsProjection.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/TankoyomiIdentity.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/TankoyomiIdentity.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/MangaDownloader.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/BookDownloader.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/ComicDownloader.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/MangaTankobanService.h"
    "${COLOSSEUM_NATIVE_DIR}/player/downloadstore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/DownloadIntentStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/DownloadIntentStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePaths.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePaths.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncAdapter.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncOwnershipInventory.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncOwnershipInventory.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncPayloadFirewall.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncPayloadFirewall.h")
target_include_directories(tst_local_downloads_failure PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(tst_local_downloads_failure PRIVATE
    Qt6::Core Qt6::Network Qt6::Concurrent Qt6::Gui Qt6::Sql Qt6::Test)
set_target_properties(tst_local_downloads_failure PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_local_downloads_failure POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Test>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.local_downloads_failure
         COMMAND tst_local_downloads_failure)
set_tests_properties(colosseum.qttest.local_downloads_failure PROPERTIES
    LABELS "unit;qttest"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)

# Tankoyomi image transport: qualified chapters inherit their provider chapter
# locator as Referer, never the legacy WeebCentral fallback.
add_executable(tst_manga_page_transport
    "${COLOSSEUM_NATIVE_DIR}/engine/TankoyomiNetworkPolicy.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/TankoyomiNetworkPolicy.h"
    auto/manga/tst_manga_page_transport.cpp
    "${COLOSSEUM_NATIVE_DIR}/engine/MangaPageTransport.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/MangaPageTransport.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/TankoyomiIdentity.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/TankoyomiIdentity.h")
target_include_directories(tst_manga_page_transport PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(tst_manga_page_transport PRIVATE Qt6::Core Qt6::Network Qt6::Test)
set_target_properties(tst_manga_page_transport PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_manga_page_transport POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Test>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.manga_page_transport COMMAND tst_manga_page_transport)
set_tests_properties(colosseum.qttest.manga_page_transport PROPERTIES
    LABELS "unit;qttest;tankoyomi"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)

# Downloads projection: one manga series may contain both chapter and volume
# acquisitions without lying about their counts or redownload owner.
add_executable(tst_local_downloads_projection
    auto/downloads/tst_local_downloads_projection.cpp
    "${COLOSSEUM_NATIVE_DIR}/engine/LocalDownloadsProjection.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/LocalDownloadsProjection.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/TankoyomiIdentity.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/TankoyomiIdentity.h")
target_include_directories(tst_local_downloads_projection PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(tst_local_downloads_projection PRIVATE Qt6::Core Qt6::Test)
set_target_properties(tst_local_downloads_projection PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_local_downloads_projection POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Test>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.local_downloads_projection COMMAND tst_local_downloads_projection)
set_tests_properties(colosseum.qttest.local_downloads_projection PROPERTIES
    LABELS "unit;qttest;downloads;tankoyomi"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)

add_executable(tst_download_location
    auto/downloads/tst_download_location.cpp
    "${COLOSSEUM_NATIVE_DIR}/engine/DownloadLocation.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/DownloadMoveController.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/DownloadMoveController.h")
target_include_directories(tst_download_location PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(tst_download_location PRIVATE Qt6::Core Qt6::Concurrent Qt6::Test)
set_target_properties(tst_download_location PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_download_location POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Test>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.download_location COMMAND tst_download_location)
set_tests_properties(colosseum.qttest.download_location PROPERTIES
    LABELS "unit;qttest;downloads" TIMEOUT 120)

# ── Vault kit (execution plan Slice 1, 2026-08-08) ───────────────────────────
# The Vault's pure-logic kit (VaultKit): census classifier (kind inference,
# mixed-leaf flag, loose capture, scanIgnore needles), the ported title cleaner,
# and the season/episode grammar + season-climb guard. Pure Qt6::Core — VaultKit
# has no app deps — and GUILESS. The committed fixture tree is baked in via
# VAULT_FIXTURES_DIR (house pattern: TANKOBAN_FIXTURES_DIR). Same deploy pattern
# as tst_window_state_policy: land beside the app's Qt DLLs and stage Qt6Test.dll
# or the exe dies 0xc0000135 before main().
add_executable(tst_vault_kit
    auto/vault/tst_vault_kit.cpp
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultKit.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultKit.h")
target_include_directories(tst_vault_kit PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_compile_definitions(tst_vault_kit PRIVATE
    VAULT_FIXTURES_DIR="${CMAKE_CURRENT_SOURCE_DIR}/fixtures/vault")
target_link_libraries(tst_vault_kit PRIVATE Qt6::Core Qt6::Test)
set_target_properties(tst_vault_kit PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_vault_kit POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Test>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.vault_kit
         COMMAND tst_vault_kit)
set_tests_properties(colosseum.qttest.vault_kit PROPERTIES
    LABELS "unit;qttest"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)

add_executable(tst_vault_interpretation
    auto/vault/tst_vault_interpretation.cpp
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultInterpretation.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultKit.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultIndex.cpp")
target_include_directories(tst_vault_interpretation PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(tst_vault_interpretation PRIVATE Qt6::Core Qt6::Sql Qt6::Test)
set_target_properties(tst_vault_interpretation PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_vault_interpretation POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Test>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.vault_interpretation COMMAND tst_vault_interpretation)
set_tests_properties(colosseum.qttest.vault_interpretation PROPERTIES
    LABELS "unit;qttest;vault" TIMEOUT 120)

# ── Vault stores (execution plan Slice 2, 2026-08-08) ────────────────────────
# VaultConfig (user-intent JSON: roots/kinds/scanIgnore/hidden, atomic write with
# last-known-good .bak recovery) and VaultIdentity (content-addressed ids +
# unique-signature rename/move re-attachment, ambiguity never silently merged),
# sharing VaultStoreIo. Pure Qt6::Core, GUILESS; QTemporaryDir isolation, no net.
add_executable(tst_vault_stores
    auto/vault/tst_vault_stores.cpp
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultConfig.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultConfig.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultIdentity.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultIdentity.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultBookStateMigrator.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultBookStateMigrator.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultStoreIo.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultRecent.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultRecent.h"
    # Slice 16: the Vault-owned alias migration consumes the existing public Reader 2 store API.
    "${COLOSSEUM_NATIVE_DIR}/reader/BookStores.cpp"
    "${COLOSSEUM_NATIVE_DIR}/reader/BookStores.h")
target_include_directories(tst_vault_stores PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(tst_vault_stores PRIVATE Qt6::Core Qt6::Test)
set_target_properties(tst_vault_stores PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_vault_stores POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Test>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.vault_stores
         COMMAND tst_vault_stores)
set_tests_properties(colosseum.qttest.vault_stores PROPERTIES
    LABELS "unit;qttest"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)

# ── Vault downloads root (execution plan Slice 18, 2026-08-10) ───────────────
# VaultDownloadsRoot derives the synthetic downloads root's VaultIndex::FileRows
# from Colosseum's own download backbones (videos + CBZ comics + CBZ tankoban
# volumes + epub/pdf books). Backbone calls go through QMetaObject::invokeMethod
# (the same path QML uses), so the test drives the real derivation with QObject
# fakes. Pure Qt6::Core, GUILESS; QTemporaryDir isolation, no net.
add_executable(tst_vault_downloads_root
    auto/vault/tst_vault_downloads_root.cpp
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultKit.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultDownloadsRoot.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultDownloadsRoot.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultIdentity.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultIdentity.h")
target_include_directories(tst_vault_downloads_root PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(tst_vault_downloads_root PRIVATE Qt6::Core Qt6::Sql Qt6::Test)
set_target_properties(tst_vault_downloads_root PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_vault_downloads_root POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Test>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_vault_downloads_root POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Sql>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.vault_downloads_root
         COMMAND tst_vault_downloads_root)
set_tests_properties(colosseum.qttest.vault_downloads_root PROPERTIES
    LABELS "unit;qttest"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)

# ── Extensions first-run consent (Living Guide Task 11, 2026-08-09) ──────────
# The fresh-profile acquisition-source consent contract: core catalogues seeded
# enabled, every removable acquisition/playback well (non-core + `stream`) seeded
# INSTALLED but DISABLED until the user enables it; non-fetching capabilities stay
# enabled. Derivation is by manifest resources + core, never string-matching.
# Compiles ExtensionsStore.cpp; isolated AppData via test mode + a wiped index.
add_executable(tst_extensions_first_run
    auto/extensions/tst_extensions_first_run.cpp
    "${COLOSSEUM_NATIVE_DIR}/engine/ExtensionsStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/ExtensionsStore.h")
target_include_directories(tst_extensions_first_run PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(tst_extensions_first_run PRIVATE Qt6::Core Qt6::Network Qt6::Test)
set_target_properties(tst_extensions_first_run PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_extensions_first_run POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Test>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.extensions_first_run
         COMMAND tst_extensions_first_run)
set_tests_properties(colosseum.extensions_first_run PROPERTIES
    LABELS "unit;qttest"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)

# ── Vault index (execution plan Slice 3, 2026-08-08) ─────────────────────────
# VaultIndex — the rebuildable SQLite scan product: transactional full-replace
# publish (a cancelled/errored publish rolls back, previous contents intact),
# incremental upsert, and numeric-aware folder-order listing. Qt6::Sql; the
# qsqlite driver resolves because the exe lands in build-msvc/ beside the
# app-deployed plugin (ledger deploy note). GUILESS; QTemporaryDir DB per run.
add_executable(tst_vault_index
    auto/vault/tst_vault_index.cpp
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultIndex.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultIndex.h")
target_include_directories(tst_vault_index PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(tst_vault_index PRIVATE Qt6::Core Qt6::Sql Qt6::Test)
set_target_properties(tst_vault_index PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_vault_index POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Test>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.vault_index
         COMMAND tst_vault_index)
set_tests_properties(colosseum.qttest.vault_index PROPERTIES
    LABELS "unit;qttest"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)

# ── DLNA library projection (Arc 71, 2026-10-29) ─────────────────────────────
# DlnaLibrary — builds the immutable DlnaSnapshot (container tree, opaque stable ids,
# fail-closed eligibility, physical dedupe, systemUpdateId, debounce) from a real
# VaultIndex + VaultConfig in a temp dir and a QObject audiobook fake. Qt6::Sql; same
# qsqlite deploy trap as tst_vault_index (run it with the Qt plugin path set when the exe
# is not beside an app-deployed sqldrivers/). GUILESS; no network.
add_executable(tst_dlna_library
    auto/dlna/tst_dlna_library.cpp
    "${COLOSSEUM_NATIVE_DIR}/dlna/DlnaLibrary.cpp"
    "${COLOSSEUM_NATIVE_DIR}/dlna/DlnaLibrary.h"
    "${COLOSSEUM_NATIVE_DIR}/dlna/DlnaSnapshot.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultIndex.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultIndex.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultConfig.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultConfig.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultKit.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultKit.h")
target_include_directories(tst_dlna_library PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(tst_dlna_library PRIVATE Qt6::Core Qt6::Sql Qt6::Concurrent Qt6::Test)
set_target_properties(tst_dlna_library PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_dlna_library POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Test>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_dlna_library POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Sql>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.dlna_library
         COMMAND tst_dlna_library)
set_tests_properties(colosseum.qttest.dlna_library PROPERTIES
    LABELS "unit;qttest;dlna"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)

# ── DLNA server (Arc 71, 2026-10-29) ─────────────────────────────────────────
# The real DlnaServer on pupnp, loopback-only: M-SEARCH discovery, description identity,
# Browse tree/paging/errors, vdir media serving (incl. a Range past 2 GiB on a 3 GiB sparse
# file and mid-stream revocation), GENA events, stop/port-closed, UDN+port reuse across a
# restart. Only builds when the optional pupnp prefix exists (scripts/deps/build-pupnp.ps1);
# the native/CMakeLists UPNP_ROOT hint already put it on CMAKE_PREFIX_PATH.
find_package(UPNP CONFIG QUIET COMPONENTS Static)
if(TARGET UPNP::Static)
    add_executable(tst_dlna_server
        auto/dlna/tst_dlna_server.cpp
        "${COLOSSEUM_NATIVE_DIR}/dlna/DlnaNetwork.cpp"
        "${COLOSSEUM_NATIVE_DIR}/dlna/DlnaNetwork.h"
        "${COLOSSEUM_NATIVE_DIR}/dlna/DlnaContentDirectory.cpp"
        "${COLOSSEUM_NATIVE_DIR}/dlna/DlnaContentDirectory.h"
        "${COLOSSEUM_NATIVE_DIR}/dlna/DlnaMediaFiles.cpp"
        "${COLOSSEUM_NATIVE_DIR}/dlna/DlnaMediaFiles.h"
        "${COLOSSEUM_NATIVE_DIR}/dlna/DlnaServer.cpp"
        "${COLOSSEUM_NATIVE_DIR}/dlna/DlnaServer.h"
        "${COLOSSEUM_NATIVE_DIR}/dlna/DlnaServerCore.h"
        "${COLOSSEUM_NATIVE_DIR}/dlna/DlnaSnapshot.h"
        "${COLOSSEUM_NATIVE_DIR}/dlna/dlna_icons.qrc")
    target_include_directories(tst_dlna_server PRIVATE "${COLOSSEUM_NATIVE_DIR}")
    target_compile_definitions(tst_dlna_server PRIVATE
        COLOSSEUM_HAVE_DLNA=1 UPNP_STATIC_LIB COLOSSEUM_VERSION="0.0-test")
    target_link_libraries(tst_dlna_server PRIVATE Qt6::Core Qt6::Network Qt6::Test
        UPNP::Static)
    if(WIN32)
        target_link_libraries(tst_dlna_server PRIVATE ws2_32 iphlpapi ole32)
    endif()
    set_target_properties(tst_dlna_server PROPERTIES
        RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
    add_custom_command(TARGET tst_dlna_server POST_BUILD
        COMMAND ${CMAKE_COMMAND} -E copy_if_different
                "$<TARGET_FILE:Qt6::Test>"
                "${CMAKE_CURRENT_BINARY_DIR}/..")
    add_test(NAME colosseum.qttest.dlna_server
             COMMAND tst_dlna_server)
    set_tests_properties(colosseum.qttest.dlna_server PROPERTIES
        LABELS "unit;qttest;dlna"
        ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1;QT_QPA_PLATFORM=offscreen"
        TIMEOUT 300)
else()
    message(STATUS "tst_dlna_server skipped: pupnp not found")
endif()

# ── Tankoban catalogue (catalogue-independence Slice 1, 2026-08-20) ──────────
# TankobanCatalog — the baked, provider-free volume-count/cover store: series
# count/count_basis round-trip, "1".."N" number synthesis from a known count,
# numeric-aware overlay ordering (2 before 10), and honest emptiness for a
# missing db or unknown malId. Qt6::Sql; same deploy-trap resolution as
# tst_vault_index (exe lands in build-msvc/ beside the app-deployed plugin).
# GUILESS; QTemporaryDir DB per run, no committed .sqlite.
add_executable(tst_tankoban_catalog
    auto/tankoban/tst_tankoban_catalog.cpp
    "${COLOSSEUM_NATIVE_DIR}/engine/TankobanCatalog.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/TankobanCatalog.h")
target_sources(tst_tankoban_catalog PRIVATE
    "${COLOSSEUM_NATIVE_DIR}/engine/StaticCatalogueResolver.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/StaticCatalogueResolver.h")
target_include_directories(tst_tankoban_catalog PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(tst_tankoban_catalog PRIVATE Qt6::Core Qt6::Sql Qt6::Network Qt6::Test)
set_target_properties(tst_tankoban_catalog PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_tankoban_catalog POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Test>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.tankoban_catalog
         COMMAND tst_tankoban_catalog)
set_tests_properties(colosseum.qttest.tankoban_catalog PROPERTIES
    LABELS "unit;qttest"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)

# ── Tankoban chapter migration (catalogue-independence Slice 5, 2026-08-20) ──
# TankobanChapterMigration — the one-time WC-era chapter purge: chapter tree
# deleted, manga-volumes/ intact, kind:"manga" progress purged, kind:"tankoban"/
# "comic" intact, idempotent second run, marker written. QTemporaryDir fixture
# (both the chapter tree and a ProgressStore backed by a temp ini), same
# GUILESS shape as tst_tankoban_catalog. ProgressStore.h is header-only (no
# matching .cpp on the app target), so only the migration's own .cpp joins it.
add_executable(tst_tankoban_chapter_migration
    auto/tankoban/tst_tankoban_chapter_migration.cpp
    "${COLOSSEUM_NATIVE_DIR}/engine/TankobanChapterMigration.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/TankobanChapterMigration.h"
    "${COLOSSEUM_NATIVE_DIR}/ProgressStore.h")
target_include_directories(tst_tankoban_chapter_migration PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(tst_tankoban_chapter_migration PRIVATE Qt6::Core Qt6::Test)
set_target_properties(tst_tankoban_chapter_migration PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_tankoban_chapter_migration POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Test>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.tankoban_chapter_migration
         COMMAND tst_tankoban_chapter_migration)
set_tests_properties(colosseum.qttest.tankoban_chapter_migration PROPERTIES
    LABELS "unit;qttest"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)

# ── Vault scanner (execution plan Slice 4, 2026-08-08) ───────────────────────
# VaultScanner — the cancellable off-thread census: pure buildScan() over the
# fixture tree, generation-guarded applyResult() (stale drop, cancelled no-publish),
# and the threaded scanRoot()/buffered-rescan wrapper. Composes VaultKit +
# VaultIdentity + VaultIndex. Qt6::Concurrent for the pool; Qt6::Sql for the index;
# fixtures via VAULT_FIXTURES_DIR. GUILESS; QTemporaryDir index+identity per run.
add_executable(tst_vault_episode_matcher
    auto/vault/tst_vault_episode_matcher.cpp
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultEpisodeMatcher.cpp"
)
target_include_directories(tst_vault_episode_matcher PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(tst_vault_episode_matcher PRIVATE Qt6::Core Qt6::Test)
set_target_properties(tst_vault_episode_matcher PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_vault_episode_matcher POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
        "$<TARGET_FILE:Qt6::Test>" "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.vault_episode_matcher COMMAND tst_vault_episode_matcher)
set_tests_properties(colosseum.qttest.vault_episode_matcher PROPERTIES TIMEOUT 30 LABELS "unit;vault")

add_executable(tst_vault_scanner
    auto/vault/tst_vault_scanner.cpp
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultScanner.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultInterpretation.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultScanner.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultIndex.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultIndex.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultIdentity.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultIdentity.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultBookStateMigrator.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultBookStateMigrator.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultKit.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultKit.h"
    # Slice 15: the live-shelf watcher (VaultWatcher) + the user-intent store it reads
    # (VaultConfig — confirmed roots, scanIgnore, kind-override law).
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultWatcher.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultWatcher.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultConfig.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultConfig.h"
    # Slice 16: the scanner consumes the Vault-owned Reader 2 migration boundary.
    "${COLOSSEUM_NATIVE_DIR}/reader/BookStores.cpp"
    "${COLOSSEUM_NATIVE_DIR}/reader/BookStores.h")
target_include_directories(tst_vault_scanner PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_compile_definitions(tst_vault_scanner PRIVATE
    VAULT_FIXTURES_DIR="${CMAKE_CURRENT_SOURCE_DIR}/fixtures/vault")
target_link_libraries(tst_vault_scanner PRIVATE Qt6::Core Qt6::Sql Qt6::Concurrent Qt6::Test)
set_target_properties(tst_vault_scanner PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_vault_scanner POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Test>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.vault_scanner
         COMMAND tst_vault_scanner)
set_tests_properties(colosseum.qttest.vault_scanner PROPERTIES
    LABELS "unit;qttest"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)

# ── Vault browse-away (browse-face execution plan Slice 6, 2026-08-13) ───────
# VaultBrowseAway — the browse projection's away-propagation seam, pulled out of VaultLibrary
# specifically so it is testable without constructing the full façade (whose constructor
# unconditionally builds a VaultWatcher, dragging in the scanner/downloads-root/identifier
# tree). ownerRootPath/ownerRootAway resolve which confirmed root owns a browse path (including
# the "::show::" sibling-collapse sentinel) and whether that root's rows are currently marked
# away; offlineBrowseAt() is the durable-index fallback for a level whose owning root can no
# longer be walked at all (design §4.7 "nothing disappears"). Qt6::Sql for VaultIndex; GUILESS;
# QTemporaryDir index + real small fixture trees per run.
# Overlapping sources, mixed media, durable facts and guarded title actions.
add_executable(tst_vault_integrity
    auto/vault/tst_vault_integrity.cpp
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultScanner.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultInterpretation.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultScanner.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultIndex.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultIndex.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultIdentity.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultIdentity.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultBookStateMigrator.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultBookStateMigrator.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultKit.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultKit.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultWatcher.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultWatcher.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultConfig.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultConfig.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultIdentifier.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultIdentifier.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/ComicsCatalog.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/ComicsCatalog.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/MalCatalog.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/MalCatalog.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/ImdbCatalog.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/ImdbCatalog.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/CatalogRemote.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/CatalogRemote.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/StaticCatalogueResolver.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/StaticCatalogueResolver.h"
    "${COLOSSEUM_NATIVE_DIR}/reader/BookStores.cpp"
    "${COLOSSEUM_NATIVE_DIR}/reader/BookStores.h")
target_include_directories(tst_vault_integrity PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(tst_vault_integrity PRIVATE Qt6::Core Qt6::Sql Qt6::Concurrent Qt6::Network Qt6::Test)
set_target_properties(tst_vault_integrity PROPERTIES RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_vault_integrity POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different "$<TARGET_FILE:Qt6::Test>" "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.vault_integrity COMMAND tst_vault_integrity)
set_tests_properties(colosseum.qttest.vault_integrity PROPERTIES LABELS "unit;qttest" TIMEOUT 120)

add_executable(tst_vault_browse_away
    auto/vault/tst_vault_browse_away.cpp
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultKit.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultKit.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultBrowseAway.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultBrowseAway.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultIndex.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultIndex.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultConfig.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultConfig.h")
target_include_directories(tst_vault_browse_away PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(tst_vault_browse_away PRIVATE Qt6::Core Qt6::Sql Qt6::Test)
set_target_properties(tst_vault_browse_away PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_vault_browse_away POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Test>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.vault_browse_away
         COMMAND tst_vault_browse_away)
set_tests_properties(colosseum.qttest.vault_browse_away PROPERTIES
    LABELS "unit;qttest"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)

# ── Vault browse-empty (browse-face execution plan Slice 9, 2026-08-13) ─────
# VaultBrowseEmpty::classify — the grid's empty-cause enum (no-roots vs empty-folder vs
# all-away; design §4.5's four distinct causes minus the deferred "filtered"). Pure logic, no
# VaultIndex/VaultConfig needed — table-driven over the three booleans
# VaultLibrary::browseEmptyCause() derives from rootsDetail()/browseAt()/
# VaultBrowseAway::ownerRootAway(). GUILESS, pure Qt6::Core.
add_executable(tst_vault_browse_empty
    auto/vault/tst_vault_browse_empty.cpp
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultBrowseEmpty.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultBrowseEmpty.h")
target_include_directories(tst_vault_browse_empty PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(tst_vault_browse_empty PRIVATE Qt6::Core Qt6::Test)
set_target_properties(tst_vault_browse_empty PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_vault_browse_empty POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Test>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.vault_browse_empty
         COMMAND tst_vault_browse_empty)
set_tests_properties(colosseum.qttest.vault_browse_empty PROPERTIES
    LABELS "unit;qttest"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 60)

# ── Vault browse-detail (browse-face execution plan Slice 7, 2026-08-13) ─────
# VaultBrowseDetail — the detail sheet's ONE projection, browseDetail(key): copies you hold
# (same canonical identity across roots where identity exists, else the single physical group),
# companions, extras, evidence, best-quality line. Pulled out of VaultLibrary for the same
# reason VaultBrowseAway was (Slice 6): testable without the full façade's watcher/scanner/
# identifier tree. Compiles VaultKit.cpp too (describeFilmFolder's companion/extras walk).
# Qt6::Sql for VaultIndex; GUILESS; QTemporaryDir index + the real browse-film/ fixture tree.
add_executable(tst_vault_browse_detail
    auto/vault/tst_vault_browse_detail.cpp
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultBrowseDetail.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultBrowseDetail.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultKit.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultKit.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultIndex.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultIndex.h")
target_include_directories(tst_vault_browse_detail PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_compile_definitions(tst_vault_browse_detail PRIVATE
    VAULT_FIXTURES_DIR="${CMAKE_CURRENT_SOURCE_DIR}/fixtures/vault")
target_link_libraries(tst_vault_browse_detail PRIVATE Qt6::Core Qt6::Sql Qt6::Test)
set_target_properties(tst_vault_browse_detail PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_vault_browse_detail POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Test>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.vault_browse_detail
         COMMAND tst_vault_browse_detail)
set_tests_properties(colosseum.qttest.vault_browse_detail PROPERTIES
    LABELS "unit;qttest"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)

# ── Vault enricher (execution plan Slice 5, 2026-08-08) ──────────────────────
# VaultEnricher — thin fact-filler reusing CbzArchive (comic pages + cover entry
# for image://comiccover/) and ffprobe (duration cache); writes facts back to the
# index. Compiles CbzArchive + miniz (its ZIP backend). Qt6::Sql for the index;
# real CBZ via TANKOBAN_FIXTURES_DIR, EPUB/corrupt fixtures via VAULT_FIXTURES_DIR.
# The cover providers are exercised without a GUI window.
add_executable(tst_vault_enricher
    auto/vault/tst_vault_enricher.cpp
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultShelfEnrichment.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultShelfEnrichment.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultConfig.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultConfig.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultEnricher.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultInterpretation.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultKit.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultEnricher.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultIndex.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultIndex.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/CbzArchive.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/CbzArchive.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultBookCoverProvider.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultBookCoverProvider.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/ComicCoverId.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/ComicCoverId.h"
    "${COLOSSEUM_NATIVE_DIR}/third_party/miniz/miniz.c"
    # vault-admission slice: enrich() now video-admits via the real probe (raw libmpv),
    # so the enricher test links MediaAdmissionProbe + libmpv, same as the probe/launch harnesses.
    "${COLOSSEUM_NATIVE_DIR}/player/MediaAdmissionProbe.cpp"
    "${COLOSSEUM_NATIVE_DIR}/player/MediaAdmissionProbe.h")
target_include_directories(tst_vault_enricher PRIVATE
    "${COLOSSEUM_NATIVE_DIR}" ${Libmpv_INCLUDE_DIRS})
target_compile_definitions(tst_vault_enricher PRIVATE
    TANKOBAN_FIXTURES_DIR="${CMAKE_CURRENT_SOURCE_DIR}/fixtures/tankoban"
    VAULT_FIXTURES_DIR="${CMAKE_CURRENT_SOURCE_DIR}/fixtures/vault")
target_link_libraries(tst_vault_enricher PRIVATE
    Qt6::Core Qt6::Sql Qt6::Gui Qt6::Quick Qt6::Test Qt6::Concurrent ${Libmpv_LIBRARIES})
set_target_properties(tst_vault_enricher PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_vault_enricher POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Test>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.vault_enricher
         COMMAND tst_vault_enricher)
set(_vault_enricher_environment "QT_FORCE_STDERR_LOGGING=1")
if(TARGET Qt6::QJpegPlugin)
    # The build tree does not deploy imageformats. Use the matching codec from this Qt kit.
    list(APPEND _vault_enricher_environment
        "QT_PLUGIN_PATH=$<TARGET_FILE_DIR:Qt6::QJpegPlugin>/..")
endif()
set_tests_properties(colosseum.qttest.vault_enricher PROPERTIES
    LABELS "unit;qttest"
    ENVIRONMENT "${_vault_enricher_environment}"
    TIMEOUT 120)

# ── Vault browse artwork: persistent frame-grab producer (browse-artwork execution
#    plan, Slice 1, 2026-08-13) ───────────────────────────────────────────────────
# VaultThumbnailer — a sibling of the hover-only SeekThumbnailer (native/player/
# seekthumbnailer.cpp, untouched) that writes a persisted, keyed still to disk instead
# of piping a data: URL. Needs MpvItem::findFfmpeg() (same ffmpeg locator
# SeekThumbnailer uses), so this target compiles mpvitem.cpp and links MpvQt/libmpv,
# same as http_header_channel_harness / tst_journey_play_video above. Real ffmpeg,
# real fixture MP4 (tests/fixtures/vault/media/tiny.mp4 — the same one
# vault_admission_probe_harness proves decodes a real frame); QTemporaryDir isolation.
#
# Slice 2, 2026-08-13 adds VaultPosterFetcher (canonical poster fetcher + cache) to the
# SAME target/binary — a sibling producer, identity-id keyed instead of (path,size,
# mtime) keyed, transported over QNetworkAccessManager (hence Qt6::Network below)
# instead of an ffmpeg QProcess. Tests drive a local file:// URL — no live network in
# the gate.
add_executable(tst_vault_artwork
    auto/vault/tst_vault_artwork.cpp
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultThumbnailer.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultThumbnailer.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultCacheKey.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultPosterFetcher.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultPosterFetcher.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultArtworkResolver.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultArtworkResolver.h"
    "${COLOSSEUM_NATIVE_DIR}/player/mpvitem.cpp"
    "${COLOSSEUM_NATIVE_DIR}/player/mpvitem.h"
    "${COLOSSEUM_NATIVE_DIR}/player/mpvproperties.h"
    "${COLOSSEUM_NATIVE_DIR}/player/http_header_fields.h")
target_include_directories(tst_vault_artwork PRIVATE
    "${COLOSSEUM_NATIVE_DIR}" "${COLOSSEUM_NATIVE_DIR}/player")
target_compile_definitions(tst_vault_artwork PRIVATE
    VAULT_FIXTURES_DIR="${CMAKE_CURRENT_SOURCE_DIR}/fixtures/vault")
target_link_libraries(tst_vault_artwork
    PRIVATE Qt6::Core Qt6::Gui Qt6::Network Qt6::Quick Qt6::Test MpvQt::MpvQt)
set_target_properties(tst_vault_artwork PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_vault_artwork POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Test>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.vault_artwork
         COMMAND tst_vault_artwork)
set_tests_properties(colosseum.qttest.vault_artwork PROPERTIES
    LABELS "unit;qttest"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)

# ── Vault MAL title identity (Slice 17 foundation) ─────────────────────────
# Read-only normalized title lookup: punctuation folding, ambiguity retention,
# year/medium narrowing, and missing-catalogue safety.
add_executable(tst_vault_mal_match
    auto/vault/tst_vault_mal_match.cpp
    "${COLOSSEUM_NATIVE_DIR}/engine/MalCatalog.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/MalCatalog.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultKit.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultKit.h")
target_include_directories(tst_vault_mal_match PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(tst_vault_mal_match PRIVATE Qt6::Core Qt6::Sql Qt6::Concurrent Qt6::Test)
set_target_properties(tst_vault_mal_match PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_vault_mal_match POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Test>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.vault_mal_match
         COMMAND tst_vault_mal_match)
set_tests_properties(colosseum.qttest.vault_mal_match PROPERTIES
    LABELS "unit;qttest"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)

# ── Vault IMDb title identity (Slice 17 foundation) ────────────────────────
# Read-only normalized title lookup: punctuation folding, ambiguity retention,
# year narrowing, honest synopsis absence, legacy-schema safety, and no-db safety.
add_executable(tst_vault_imdb_match
    auto/vault/tst_vault_imdb_match.cpp
    "${COLOSSEUM_NATIVE_DIR}/engine/ImdbCatalog.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/ImdbCatalog.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultKit.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultKit.h")
target_include_directories(tst_vault_imdb_match PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(tst_vault_imdb_match PRIVATE Qt6::Core Qt6::Sql Qt6::Test)
set_target_properties(tst_vault_imdb_match PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_vault_imdb_match POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Test>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.vault_imdb_match
         COMMAND tst_vault_imdb_match)
set_tests_properties(colosseum.qttest.vault_imdb_match PROPERTIES
    LABELS "unit;qttest"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)

# ── Vault identity adoption (Slice 17) ──────────────────────────────────────
# The store's identity query shares Biblio's canonical title/author fold.
target_sources(biblio_catalog_store_harness PRIVATE
    "${COLOSSEUM_NATIVE_DIR}/engine/BiblioProviders.cpp")

add_executable(tst_vault_book_identity
    auto/vault/tst_vault_book_identity.cpp
    "${COLOSSEUM_NATIVE_DIR}/engine/BiblioCatalog.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/BiblioCanonicalizer.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/BiblioCatalogStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/BiblioProviders.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/BiblioRanking.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/BiblioTaxonomy.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultConfig.cpp"
    "${COLOSSEUM_NATIVE_DIR}/reader/BookStores.cpp")
target_include_directories(tst_vault_book_identity PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(tst_vault_book_identity PRIVATE Qt6::Core Qt6::Sql Qt6::Test)
set_target_properties(tst_vault_book_identity PROPERTIES AUTOMOC ON
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.vault_book_identity COMMAND tst_vault_book_identity)
set_tests_properties(colosseum.qttest.vault_book_identity PROPERTIES
    LABELS "unit;qttest;biblio;vault"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)

# Fixture-backed certainty gate: one candidate adopts, ambiguity and absent catalogues stay
# filename-honest, identity removal preserves progress/file ids, and reshelving changes kind only.
add_executable(tst_vault_identifier
    auto/vault/tst_vault_identifier.cpp
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultIdentifier.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultIdentifier.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultInterpretation.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultIndex.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultIndex.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultKit.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultKit.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/ComicsCatalog.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/ComicsCatalog.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/MalCatalog.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/MalCatalog.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/ImdbCatalog.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/ImdbCatalog.h")
target_include_directories(tst_vault_identifier PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(tst_vault_identifier PRIVATE Qt6::Core Qt6::Sql Qt6::Concurrent Qt6::Test)
set_target_properties(tst_vault_identifier PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_vault_identifier POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Test>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.vault_identifier
         COMMAND tst_vault_identifier)
set_tests_properties(colosseum.qttest.vault_identifier PROPERTIES
    LABELS "unit;qttest"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)

# Reuse the same native ownership seams as the surrounding Vault tests.
# The catalogue classes' remote fallback owners are linked even though these
# fixture tests perform no network requests.
foreach(_catalogue_fixture_target tst_vault_identifier tst_vault_imdb_match)
    target_sources(${_catalogue_fixture_target} PRIVATE
        "${COLOSSEUM_NATIVE_DIR}/engine/CatalogRemote.cpp"
        "${COLOSSEUM_NATIVE_DIR}/engine/CatalogRemote.h"
        "${COLOSSEUM_NATIVE_DIR}/engine/StaticCatalogueResolver.cpp"
        "${COLOSSEUM_NATIVE_DIR}/engine/StaticCatalogueResolver.h")
    target_link_libraries(${_catalogue_fixture_target} PRIVATE Qt6::Network)
endforeach()
get_target_property(_vault_book_identity_sources tst_vault_identifier SOURCES)
list(REMOVE_ITEM _vault_book_identity_sources auto/vault/tst_vault_identifier.cpp)
target_sources(tst_vault_book_identity PRIVATE ${_vault_book_identity_sources})
target_link_libraries(tst_vault_book_identity PRIVATE Qt6::Concurrent Qt6::Network)

get_target_property(_vault_video_identity_sources tst_vault_integrity SOURCES)
list(REMOVE_ITEM _vault_video_identity_sources auto/vault/tst_vault_integrity.cpp)
add_executable(tst_vault_video_identity auto/vault/tst_vault_video_identity.cpp
    ${_vault_video_identity_sources})
target_include_directories(tst_vault_video_identity PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(tst_vault_video_identity PRIVATE
    Qt6::Core Qt6::Sql Qt6::Concurrent Qt6::Network Qt6::Test)
set_target_properties(tst_vault_video_identity PROPERTIES AUTOMOC ON
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.vault_video_identity COMMAND tst_vault_video_identity)
set_tests_properties(colosseum.qttest.vault_video_identity PROPERTIES
    LABELS "unit;qttest;vault" ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1" TIMEOUT 120)
foreach(_vault_identity_target tst_vault_book_identity tst_vault_video_identity)
    add_custom_command(TARGET ${_vault_identity_target} POST_BUILD
        COMMAND ${CMAKE_COMMAND} -E copy_if_different "$<TARGET_FILE:Qt6::Test>"
            "$<TARGET_FILE_DIR:${_vault_identity_target}>")
endforeach()

# ── Vault admission probe (execution plan Slice 6, 2026-08-08) ───────────────
# MediaAdmissionProbe drives its OWN headless libmpv handle and admits only on a
# DECODED FRAME (dwidth>0), never FILE_LOADED. This harness runs it against real
# ffmpeg-generated fixtures (valid MP4 admits; non-video bytes / truncated MP4 /
# audio-only reject). House sentinel/exit-code idiom (like http_header_channel);
# QCoreApplication only (the raw handle is headless). Links libmpv directly (not
# MpvQt) — libmpv-2.dll already sits in build-msvc/ beside the exe.
add_executable(vault_admission_probe_harness
    vault_admission_probe_harness.cpp
    "${COLOSSEUM_NATIVE_DIR}/player/MediaAdmissionProbe.cpp"
    "${COLOSSEUM_NATIVE_DIR}/player/MediaAdmissionProbe.h")
target_include_directories(vault_admission_probe_harness PRIVATE
    "${COLOSSEUM_NATIVE_DIR}" ${Libmpv_INCLUDE_DIRS})
target_compile_definitions(vault_admission_probe_harness PRIVATE
    VAULT_FIXTURES_DIR="${CMAKE_CURRENT_SOURCE_DIR}/fixtures/vault")
target_link_libraries(vault_admission_probe_harness PRIVATE Qt6::Core ${Libmpv_LIBRARIES})
set_target_properties(vault_admission_probe_harness PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.vault_admission_probe_harness
         COMMAND vault_admission_probe_harness)
set_tests_properties(colosseum.vault_admission_probe_harness PROPERTIES
    LABELS "unit"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)

# ── Vault launch router (execution plan Slice 7, 2026-08-08) ─────────────────
# LocalLaunch (classify -> backend-validate -> route, reject before session) +
# VaultPageStore (the ComicReaderShell injected-store adapter returning
# [{index,archive,entry,group}] descriptors). The harness drives both over real
# fixtures: valid CBZ/MP4/epub accept; corrupt/non-video/png/missing reject; the
# page store lists the CBZ in natural order. Composes MediaAdmissionProbe (real
# libmpv) + CbzArchive + miniz + VaultKit + VaultIdentity. House idiom; headless.
add_executable(vault_launch_router_harness
    vault_launch_router_harness.cpp
    "${COLOSSEUM_NATIVE_DIR}/engine/LocalLaunch.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/LocalLaunch.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultPageStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultPageStore.h"
    "${COLOSSEUM_NATIVE_DIR}/player/MediaAdmissionProbe.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/CbzArchive.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/CbzArchive.h"
    "${COLOSSEUM_NATIVE_DIR}/third_party/miniz/miniz.c"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultKit.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultIdentity.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultRecent.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultRecent.h")
target_include_directories(vault_launch_router_harness PRIVATE
    "${COLOSSEUM_NATIVE_DIR}" ${Libmpv_INCLUDE_DIRS})
target_compile_definitions(vault_launch_router_harness PRIVATE
    TANKOBAN_FIXTURES_DIR="${CMAKE_CURRENT_SOURCE_DIR}/fixtures/tankoban"
    VAULT_FIXTURES_DIR="${CMAKE_CURRENT_SOURCE_DIR}/fixtures/vault")
target_link_libraries(vault_launch_router_harness PRIVATE Qt6::Core Qt6::Concurrent ${Libmpv_LIBRARIES})
set_target_properties(vault_launch_router_harness PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.vault_launch_router_harness
         COMMAND vault_launch_router_harness)
set_tests_properties(colosseum.vault_launch_router_harness PROPERTIES
    LABELS "unit"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)

add_test(NAME colosseum.local_launch_async_contract
         COMMAND powershell.exe -NoProfile -ExecutionPolicy Bypass -File
                 "${CMAKE_CURRENT_SOURCE_DIR}/test_local_launch_async_contract.ps1")
set_tests_properties(colosseum.local_launch_async_contract PROPERTIES
    LABELS "unit;responsiveness;windows"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 30)

add_test(NAME colosseum.manga_downloader_responsiveness_contract
         COMMAND powershell.exe -NoProfile -ExecutionPolicy Bypass -File
                 "${CMAKE_CURRENT_SOURCE_DIR}/test_manga_downloader_responsiveness_contract.ps1")
set_tests_properties(colosseum.manga_downloader_responsiveness_contract PROPERTIES
    LABELS "unit;responsiveness;windows"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 30)

add_test(NAME colosseum.book_torrent_delete_responsiveness_contract
         COMMAND powershell.exe -NoProfile -ExecutionPolicy Bypass -File
                 "${CMAKE_CURRENT_SOURCE_DIR}/test_book_torrent_delete_responsiveness_contract.ps1")
set_tests_properties(colosseum.book_torrent_delete_responsiveness_contract PROPERTIES
    LABELS "unit;responsiveness;windows"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 30)

add_test(NAME colosseum.comic_downloader_probe_responsiveness_contract
         COMMAND powershell.exe -NoProfile -ExecutionPolicy Bypass -File
                 "${CMAKE_CURRENT_SOURCE_DIR}/test_comic_downloader_probe_responsiveness_contract.ps1")
set_tests_properties(colosseum.comic_downloader_probe_responsiveness_contract PROPERTIES
    LABELS "unit;responsiveness;windows"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 30)

add_test(NAME colosseum.manga_volume_archive_adopt_responsiveness_contract
         COMMAND powershell.exe -NoProfile -ExecutionPolicy Bypass -File
                 "${CMAKE_CURRENT_SOURCE_DIR}/test_manga_volume_archive_adopt_responsiveness_contract.ps1")
set_tests_properties(colosseum.manga_volume_archive_adopt_responsiveness_contract PROPERTIES
    LABELS "unit;responsiveness;windows"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 30)

# ── Vault forensics (Agent Visibility Phase 2, Slice F1-Core) ────────────────
# VaultForensics — one bounded, read-only projection composing a REAL VaultLibrary (F0's named
# safe seam, docs/visibility/vault-forensic-owner-thread.md §10 — VaultLibrary, never VaultIndex
# directly): revision()/itemCount()/rootsDetail()/recentArrivals()/browseAt()/browseDetail() only.
# No SQLite connection of its own, no write, no mutation, no publish() call. Every fixture
# constructs the full graph VaultLibrary.cpp's own translation unit needs to link (its
# unconditional VaultWatcher child, plus VaultIdentifier/VaultDownloadsRoot/VaultBrowseAway/
# VaultBrowseDetail/VaultBrowseEmpty/VaultKit/ComicCoverId and their own transitive deps down to
# the three read-only catalogue databases) — the same cost tst_vault_scanner.cpp already pays for
# a smaller slice of this graph, paid here in full because F0 names VaultLibrary itself, not the
# lower helper modules, as the seam VaultForensics must compose. Qt6::Concurrent for VaultScanner
# (linked, never exercised — no scan/publish path is driven by any test here). GUILESS;
# QTemporaryDir index + small real fixture trees per run, same idiom as tst_vault_index.cpp.
# Browse-artwork execution plan, Slice 3 part 2 (2026-08-13) additive note: VaultLibrary.cpp now
# constructs VaultThumbnailer/VaultPosterFetcher/VaultArtworkResolver directly (same as
# lanista_harness, native/CMakeLists.txt), so this fixture needs the same three organs — and
# Qt6::Network below (VaultPosterFetcher's QNetworkAccessManager), which this target did not
# previously need.
#
# Ground-truthed live (2026-08-14): a clean build of this closure fails without MpvQt —
# VaultThumbnailer.cpp calls MpvItem::findFfmpeg() (native/player/mpvitem.cpp), so the real
# MpvItem TU and MpvQt::MpvQt must both be linked in, same shape as tst_window_set_state's
# identical fix (aa8630e) and lanista_harness's identical fix (1778f71) for the same
# VaultThumbnailer/MpvQt dependency — mpvitem.cpp + mpvproperties.h + http_header_fields.h,
# MpvQt::MpvQt. No MpvItem is ever constructed by any case here — findFfmpeg() is a static PATH
# lookup nothing in this suite calls — but the SYMBOL still has to resolve at link time.
add_executable(tst_vault_forensics
    auto/vault/tst_vault_forensics.cpp
    "${COLOSSEUM_NATIVE_DIR}/player/mpvitem.cpp"
    "${COLOSSEUM_NATIVE_DIR}/player/mpvitem.h"
    "${COLOSSEUM_NATIVE_DIR}/player/mpvproperties.h"
    "${COLOSSEUM_NATIVE_DIR}/player/http_header_fields.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultForensics.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultForensics.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultLibrary.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultEpisodeMatcher.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultLibrary.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultCacheKey.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultThumbnailer.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultThumbnailer.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultPosterFetcher.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultPosterFetcher.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultArtworkResolver.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultArtworkResolver.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultIndex.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultIndex.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultScanner.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultInterpretation.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultScanner.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultConfig.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultConfig.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultIdentity.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultIdentity.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultWatcher.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultWatcher.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultDownloadsRoot.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultDownloadsRoot.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultIdentifier.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultIdentifier.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/ComicCoverId.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/ComicCoverId.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultKit.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultKit.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultBrowseAway.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultBrowseAway.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultBrowseDetail.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultBrowseDetail.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultBrowseEmpty.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultBrowseEmpty.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultBookStateMigrator.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultBookStateMigrator.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultStoreIo.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/ComicsCatalog.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/ComicsCatalog.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/ImdbCatalog.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/ImdbCatalog.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/MalCatalog.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/MalCatalog.h"
    "${COLOSSEUM_NATIVE_DIR}/reader/BookStores.cpp"
    "${COLOSSEUM_NATIVE_DIR}/reader/BookStores.h")
target_include_directories(tst_vault_forensics PRIVATE
    "${COLOSSEUM_NATIVE_DIR}" "${COLOSSEUM_NATIVE_DIR}/player")
target_link_libraries(tst_vault_forensics PRIVATE
    Qt6::Core Qt6::Sql Qt6::Concurrent Qt6::Network Qt6::Test MpvQt::MpvQt)
set_target_properties(tst_vault_forensics PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_vault_forensics POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Test>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.vault_forensics
         COMMAND tst_vault_forensics)
set_tests_properties(colosseum.qttest.vault_forensics PROPERTIES
    LABELS "unit;qttest"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)

# Real native/QML projection regression: reuse the forensic service closure.
get_target_property(_vault_projection_sources tst_vault_forensics SOURCES)
list(REMOVE_ITEM _vault_projection_sources auto/vault/tst_vault_forensics.cpp)
add_executable(tst_vault_projection auto/vault/tst_vault_projection.cpp ${_vault_projection_sources})
target_include_directories(tst_vault_projection PRIVATE "${COLOSSEUM_NATIVE_DIR}" "${COLOSSEUM_NATIVE_DIR}/player")
target_link_libraries(tst_vault_projection PRIVATE
    Qt6::Core Qt6::Sql Qt6::Concurrent Qt6::Network Qt6::Test Qt6::Qml MpvQt::MpvQt)
target_compile_definitions(tst_vault_projection PRIVATE COLOSSEUM_QML_SOURCE_DIR="${COLOSSEUM_NATIVE_DIR}/../qml")
set_target_properties(tst_vault_projection PROPERTIES RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_vault_projection POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different "$<TARGET_FILE:Qt6::Test>" "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.vault_projection COMMAND tst_vault_projection)
set(_vault_projection_environment "QT_FORCE_STDERR_LOGGING=1")
if(TARGET Qt6::QOffscreenIntegrationPlugin)
    list(APPEND _vault_projection_environment
        "QT_PLUGIN_PATH=$<TARGET_FILE_DIR:Qt6::QOffscreenIntegrationPlugin>/..")
endif()
set_tests_properties(colosseum.qttest.vault_projection PROPERTIES
    LABELS "unit;qttest" TIMEOUT 120 ENVIRONMENT "${_vault_projection_environment}")

# Auto-filing of folder extras through VaultLibrary's real pass, plus the declined marker. Same
# sources as the forensics target minus the mpv/forensics pieces VaultLibrary does not need.
get_target_property(_vault_extras_hook_sources tst_vault_forensics SOURCES)
list(REMOVE_ITEM _vault_extras_hook_sources
    auto/vault/tst_vault_forensics.cpp
    "${COLOSSEUM_NATIVE_DIR}/player/mpvitem.cpp"
    "${COLOSSEUM_NATIVE_DIR}/player/mpvitem.h"
    "${COLOSSEUM_NATIVE_DIR}/player/mpvproperties.h"
    "${COLOSSEUM_NATIVE_DIR}/player/http_header_fields.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultForensics.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultForensics.h")
add_executable(tst_vault_extras_hook auto/vault/tst_vault_extras_hook.cpp ${_vault_extras_hook_sources})
target_include_directories(tst_vault_extras_hook PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(tst_vault_extras_hook PRIVATE Qt6::Core Qt6::Sql Qt6::Concurrent Qt6::Network Qt6::Test)
set_target_properties(tst_vault_extras_hook PROPERTIES RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.vault_extras_hook COMMAND tst_vault_extras_hook)
set_tests_properties(colosseum.qttest.vault_extras_hook PROPERTIES
    LABELS "unit;qttest" TIMEOUT 120 ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1")

# Slice 1 WIRE proof: drives a REAL MpvItem at a loopback QTcpServer and asserts the Referer/Origin
# reaches ffmpeg's request, a comma value stays one header, ytdl is off, and loadFile clears the
# field (leak guard). Compiles mpvitem.cpp (nearly standalone — only mpvproperties.h) and links the
# app's MpvQt/libmpv, whose DLLs already sit in build-msvc/ beside this exe. Loopback only, no live
# network — safe under the `unit` gate. AUTOMOC (set ON above) processes MpvItem's Q_OBJECT.
add_executable(http_header_channel_harness
    http_header_channel_harness.cpp
    "${COLOSSEUM_NATIVE_DIR}/player/mpvitem.cpp"
    "${COLOSSEUM_NATIVE_DIR}/player/mpvitem.h"
    "${COLOSSEUM_NATIVE_DIR}/player/mpvproperties.h"
    "${COLOSSEUM_NATIVE_DIR}/player/http_header_fields.h")
target_include_directories(http_header_channel_harness PRIVATE
    "${COLOSSEUM_NATIVE_DIR}" "${COLOSSEUM_NATIVE_DIR}/player")
target_link_libraries(http_header_channel_harness
    PRIVATE Qt6::Core Qt6::Gui Qt6::Quick Qt6::Network MpvQt::MpvQt)
set_target_properties(http_header_channel_harness PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.http_header_channel_harness
         COMMAND http_header_channel_harness "${CMAKE_CURRENT_SOURCE_DIR}/fixtures/vault/media/tiny.mp4")
set_tests_properties(colosseum.http_header_channel_harness PROPERTIES
    LABELS "unit"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)

# ── Journey: play video to decoded-frame readiness (Agent Visibility Phase 2,
#    Slice J1-Video-Seam, 2026-08-13) ────────────────────────────────────────
# Drives the REAL production MpvItem over the same real ffmpeg-generated fixtures the Vault
# admission gate uses (tests/fixtures/vault/media/), proving decodedWidth/decodedHeight report
# the same dwidth/dheight decode truth MediaAdmissionProbe reads on its own headless handle —
# never FILE_LOADED alone. Compiles mpvitem.cpp (same as http_header_channel_harness, just above)
# and links the app's MpvQt/libmpv, whose DLLs already sit in build-msvc/ beside this exe.
# AUTOMOC (set ON above) processes MpvItem's Q_OBJECT; real Qt Test idiom (per-case reporting).
add_executable(tst_journey_play_video
    auto/player/tst_journey_play_video.cpp
    "${COLOSSEUM_NATIVE_DIR}/player/mpvitem.cpp"
    "${COLOSSEUM_NATIVE_DIR}/player/mpvitem.h"
    "${COLOSSEUM_NATIVE_DIR}/player/mpvproperties.h"
    "${COLOSSEUM_NATIVE_DIR}/player/http_header_fields.h")
target_include_directories(tst_journey_play_video PRIVATE
    "${COLOSSEUM_NATIVE_DIR}" "${COLOSSEUM_NATIVE_DIR}/player")
target_compile_definitions(tst_journey_play_video PRIVATE
    VAULT_FIXTURES_DIR="${CMAKE_CURRENT_SOURCE_DIR}/fixtures/vault")
target_link_libraries(tst_journey_play_video
    PRIVATE Qt6::Core Qt6::Gui Qt6::Quick Qt6::Test MpvQt::MpvQt)
set_target_properties(tst_journey_play_video PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_journey_play_video POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Test>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.journey_play_video
         COMMAND tst_journey_play_video)
set_tests_properties(colosseum.qttest.journey_play_video PROPERTIES
    LABELS "unit;qttest"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)
if(UNIX AND NOT APPLE)
    # MpvQt's QQuickFramebufferObject needs a real X/OpenGL scene graph before
    # decoded dimensions become observable. Keep the neutral Linux suite
    # offscreen, but route this one render-dependent test through X11/Xvfb.
    set_property(TEST colosseum.qttest.journey_play_video
        APPEND PROPERTY LABELS "requires-x11")
endif()

add_executable(theatre_scene_test auto/player/scene/scene_test.cpp)
target_include_directories(theatre_scene_test PRIVATE "${COLOSSEUM_NATIVE_DIR}/player/scene")
if(TARGET theatre_scene)
    target_compile_definitions(theatre_scene_test PRIVATE COLOSSEUM_SCENE_RECOGNITION=1)
    target_link_libraries(theatre_scene_test PRIVATE theatre_scene)
else()
    find_package(Threads REQUIRED)
    target_sources(theatre_scene_test PRIVATE "${COLOSSEUM_NATIVE_DIR}/player/scene/SceneRecognition.cpp")
    target_link_libraries(theatre_scene_test PRIVATE Threads::Threads)
endif()
add_test(NAME colosseum.theatre.scene COMMAND theatre_scene_test)

if(TARGET theatre_scene_services)
    foreach(service IN ITEMS audio facts visual credits people soundtrack identity)
        if(service STREQUAL "visual")
            set(scene_test_source visual/visual_test.cpp)
        elseif(service MATCHES "^(credits|people|soundtrack|identity)$")
            set(scene_test_source scene_${service}_test.cpp)
        else()
            set(scene_test_source ${service}/scene_${service}_test.cpp)
        endif()
        set(scene_target theatre_scene_${service}_test)
        add_executable(${scene_target} auto/player/scene/${scene_test_source})
        target_include_directories(${scene_target} PRIVATE "${COLOSSEUM_NATIVE_DIR}/player/scene")
        target_link_libraries(${scene_target} PRIVATE theatre_scene_services Qt6::Core Qt6::Gui
            Qt6::Network Qt6::Concurrent Qt6::Test)
        if(TARGET theatre_scene)
            target_compile_definitions(${scene_target} PRIVATE COLOSSEUM_SCENE_RECOGNITION=1)
        endif()
        set_target_properties(${scene_target} PROPERTIES RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
        add_test(NAME colosseum.theatre.scene_${service} COMMAND ${scene_target})
    endforeach()
endif()

foreach(_test IN ITEMS timing application preview)
    set(_target "tst_theatre_${_test}")
    if(_test STREQUAL "preview")
        add_executable(${_target} auto/player/preview/preview.cpp
            "${COLOSSEUM_NATIVE_DIR}/player/seekthumbnailer.cpp"
            "${COLOSSEUM_NATIVE_DIR}/player/mpvitem.cpp"
            "${COLOSSEUM_NATIVE_DIR}/player/mpvproperties.h")
        target_link_libraries(${_target} PRIVATE Qt6::Network MpvQt::MpvQt)
    else()
        add_executable(${_target} auto/player/subsync/${_test}.cpp
            "${COLOSSEUM_NATIVE_DIR}/player/subsync/ReferenceSync.cpp"
            "${COLOSSEUM_NATIVE_DIR}/player/subtitlesidecar.cpp")
        target_link_libraries(${_target} PRIVATE Qt6::Concurrent)
    endif()
    target_include_directories(${_target} PRIVATE "${COLOSSEUM_NATIVE_DIR}/player")
    target_link_libraries(${_target} PRIVATE Qt6::Quick)
    target_compile_options(${_target} PRIVATE "$<IF:$<CXX_COMPILER_ID:MSVC>,/UNDEBUG,-UNDEBUG>")
    set_target_properties(${_target} PROPERTIES RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
    add_test(NAME colosseum.theatre.${_test} COMMAND ${_target})
    set_tests_properties(colosseum.theatre.${_test} PROPERTIES
        WORKING_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}/.." TIMEOUT 90 ENVIRONMENT "QT_QPA_PLATFORM=offscreen")
endforeach()

add_executable(tst_mpvrefresh mpvrefresh_test.cpp)
target_compile_features(tst_mpvrefresh PRIVATE cxx_std_17)
add_test(NAME colosseum.player.refresh COMMAND tst_mpvrefresh)
set_tests_properties(colosseum.player.refresh PROPERTIES LABELS "unit;player" TIMEOUT 20)

add_executable(tst_source_profiles auto/player/source_profiles_test.cpp)
target_include_directories(tst_source_profiles PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(tst_source_profiles PRIVATE Qt6::Core)
add_test(NAME colosseum.player.source_profiles COMMAND tst_source_profiles)
set_tests_properties(colosseum.player.source_profiles PROPERTIES LABELS "unit;player" TIMEOUT 20
    ENVIRONMENT_MODIFICATION "PATH=path_list_prepend:$<TARGET_FILE_DIR:Qt6::Core>")

add_executable(tst_mpvoutput
    auto/player/tst_mpvoutput.cpp
    "${COLOSSEUM_NATIVE_DIR}/player/mpvitem.cpp"
    "${COLOSSEUM_NATIVE_DIR}/player/mpvitem.h"
    "${COLOSSEUM_NATIVE_DIR}/player/mpvproperties.h"
    "${COLOSSEUM_NATIVE_DIR}/player/mpvoutput.h")
target_include_directories(tst_mpvoutput PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_compile_definitions(tst_mpvoutput PRIVATE
    VAULT_FIXTURES_DIR="${CMAKE_CURRENT_SOURCE_DIR}/fixtures/vault")
target_link_libraries(tst_mpvoutput PRIVATE
    Qt6::Core Qt6::Gui Qt6::Network Qt6::Quick Qt6::Test MpvQt::MpvQt)
set_target_properties(tst_mpvoutput PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.mpvoutput COMMAND tst_mpvoutput)
set_tests_properties(colosseum.qttest.mpvoutput PROPERTIES
    LABELS "unit;qttest" ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1" TIMEOUT 90)
if(UNIX AND NOT APPLE)
    set_property(TEST colosseum.qttest.mpvoutput APPEND PROPERTY LABELS "requires-x11")
endif()

# ── Window-set-state bridge command (Agent Visibility Phase 2, Slice J1-Tray-Bridge,
#    2026-08-14) ─────────────────────────────────────────────────────────────────────
# Drives the REAL LanistaServer::dispatch() path — including its central Drive gate — over a
# real QLocalSocket, exactly like tests/lanista_harness.cpp's own client, against one or two
# inline QML `Window {}` roots (no scene file needed). Compiles LanistaServer.cpp itself, which
# needs the full VaultForensics/VaultLibrary link closure (same reasoning + same list as
# tst_vault_forensics above and native/CMakeLists.txt's lanista_harness target: F0 names
# VaultLibrary itself, not a lower helper module, as the seam VaultForensics composes) even
# though no case here ever calls vault-forensics — m_vaultForensics stays nullptr, exactly the
# "no-Vault context" shape lanista_harness's own bare QML-scene fixture already exercises.
# Needs Qt6::Qml/Quick beyond that closure (LanistaServer's own QQmlApplicationEngine/
# QQuickWindow/QQuickItem surface, which tst_vault_forensics never touches).
#
# Ground-truthed live (2026-08-14): a clean build of this closure fails without MpvQt —
# VaultThumbnailer.cpp calls MpvItem::findFfmpeg() (native/player/mpvitem.cpp), so the real
# MpvItem TU and MpvQt::MpvQt must both be linked in, same shape as tst_journey_play_video
# above (mpvitem.cpp + mpvproperties.h + http_header_fields.h, MpvQt::MpvQt). No MpvItem is
# ever constructed here — findFfmpeg() is a static PATH lookup, never called by any case —
# but the SYMBOL still has to resolve at link time. Needs MpvQt.dll/libmpv-2.dll deployed
# beside the exe at runtime (same two DLLs the app target's own deploy step needs).
add_executable(tst_window_set_state
    auto/lanista/tst_window_set_state.cpp
    "${COLOSSEUM_NATIVE_DIR}/devtools/LanistaServer.cpp"
    "${COLOSSEUM_NATIVE_DIR}/devtools/LanistaServer.h"
    "${COLOSSEUM_NATIVE_DIR}/devtools/LanistaEventLog.cpp"
    "${COLOSSEUM_NATIVE_DIR}/devtools/LanistaEventLog.h"
    "${COLOSSEUM_NATIVE_DIR}/player/mpvitem.cpp"
    "${COLOSSEUM_NATIVE_DIR}/player/mpvitem.h"
    "${COLOSSEUM_NATIVE_DIR}/player/mpvproperties.h"
    "${COLOSSEUM_NATIVE_DIR}/player/http_header_fields.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultForensics.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultForensics.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultLibrary.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultEpisodeMatcher.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultLibrary.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultCacheKey.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultThumbnailer.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultThumbnailer.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultPosterFetcher.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultPosterFetcher.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultArtworkResolver.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultArtworkResolver.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultIndex.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultIndex.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultScanner.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultInterpretation.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultScanner.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultConfig.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultConfig.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultIdentity.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultIdentity.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultWatcher.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultWatcher.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultDownloadsRoot.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultDownloadsRoot.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultIdentifier.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultIdentifier.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/ComicCoverId.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/ComicCoverId.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultKit.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultKit.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultBrowseAway.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultBrowseAway.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultBrowseDetail.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultBrowseDetail.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultBrowseEmpty.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultBrowseEmpty.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultBookStateMigrator.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultBookStateMigrator.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultStoreIo.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/ComicsCatalog.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/ComicsCatalog.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/ImdbCatalog.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/ImdbCatalog.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/MalCatalog.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/MalCatalog.h"
    "${COLOSSEUM_NATIVE_DIR}/reader/BookStores.cpp"
    "${COLOSSEUM_NATIVE_DIR}/reader/BookStores.h")
target_include_directories(tst_window_set_state PRIVATE
    "${COLOSSEUM_NATIVE_DIR}" "${COLOSSEUM_NATIVE_DIR}/player")
# House trap (native/CMakeLists.txt's lanista_harness target; tests/window_shell_gui_harness.cpp):
# the windeployqt'd platforms/ dir beside the exe carries ONLY qwindows.dll and shadows the real
# Qt install's plugin dir, so bare QT_QPA_PLATFORM=offscreen fail-fasts silently. Bake the real
# platforms path in at configure time; the test applies it only when
# QT_QPA_PLATFORM_PLUGIN_PATH is unset (same conditional, same reasoning).
get_target_property(_wss_qmake Qt6::qmake IMPORTED_LOCATION)
get_filename_component(_wss_qtbin "${_wss_qmake}" DIRECTORY)
get_filename_component(_wss_qtprefix "${_wss_qtbin}" DIRECTORY)
target_compile_definitions(tst_window_set_state PRIVATE
    WINDOW_SET_STATE_QT_PLATFORMS_DIR="${_wss_qtprefix}/plugins/platforms")
target_link_libraries(tst_window_set_state PRIVATE
    Qt6::Core Qt6::Gui Qt6::Network Qt6::Qml Qt6::Quick Qt6::Sql Qt6::Concurrent Qt6::Test
    MpvQt::MpvQt)
set_target_properties(tst_window_set_state PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_window_set_state POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Test>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.window_set_state
         COMMAND tst_window_set_state)
set_tests_properties(colosseum.qttest.window_set_state PROPERTIES
    LABELS "unit;windows;qttest"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)

# Function 0009 Player 1 selftest bridge. This intentionally reuses the exact
# LanistaServer/Vault/MpvQt source and deploy closure proven by tst_window_set_state:
# the command registry is the unit under test, and LanistaServer still names
# VaultForensics in this no-Vault fixture even though the Player1 cases never call it.
add_executable(tst_player1_selftest_bridge
    auto/lanista/tst_player1_selftest_bridge.cpp
    "${COLOSSEUM_NATIVE_DIR}/devtools/LanistaServer.cpp"
    "${COLOSSEUM_NATIVE_DIR}/devtools/LanistaServer.h"
    "${COLOSSEUM_NATIVE_DIR}/devtools/LanistaEventLog.cpp"
    "${COLOSSEUM_NATIVE_DIR}/devtools/LanistaEventLog.h"
    "${COLOSSEUM_NATIVE_DIR}/player/mpvitem.cpp"
    "${COLOSSEUM_NATIVE_DIR}/player/mpvitem.h"
    "${COLOSSEUM_NATIVE_DIR}/player/mpvproperties.h"
    "${COLOSSEUM_NATIVE_DIR}/player/http_header_fields.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultForensics.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultForensics.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultLibrary.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultEpisodeMatcher.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultLibrary.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultCacheKey.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultThumbnailer.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultThumbnailer.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultPosterFetcher.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultPosterFetcher.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultArtworkResolver.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultArtworkResolver.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultIndex.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultIndex.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultScanner.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultInterpretation.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultScanner.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultConfig.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultConfig.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultIdentity.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultIdentity.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultWatcher.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultWatcher.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultDownloadsRoot.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultDownloadsRoot.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultIdentifier.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultIdentifier.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/ComicCoverId.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/ComicCoverId.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultKit.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultKit.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultBrowseAway.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultBrowseAway.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultBrowseDetail.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultBrowseDetail.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultBrowseEmpty.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultBrowseEmpty.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultBookStateMigrator.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultBookStateMigrator.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultStoreIo.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/ComicsCatalog.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/ComicsCatalog.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/ImdbCatalog.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/ImdbCatalog.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/MalCatalog.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/MalCatalog.h"
    "${COLOSSEUM_NATIVE_DIR}/reader/BookStores.cpp"
    "${COLOSSEUM_NATIVE_DIR}/reader/BookStores.h")
target_include_directories(tst_player1_selftest_bridge PRIVATE
    "${COLOSSEUM_NATIVE_DIR}" "${COLOSSEUM_NATIVE_DIR}/player")
# House trap (native/CMakeLists.txt's lanista_harness target; tests/window_shell_gui_harness.cpp):
# the windeployqt'd platforms/ dir beside the exe carries ONLY qwindows.dll and shadows the real
# Qt install's plugin dir, so bare QT_QPA_PLATFORM=offscreen fail-fasts silently. Bake the real
# platforms path in at configure time; the test applies it only when
# QT_QPA_PLATFORM_PLUGIN_PATH is unset (same conditional, same reasoning).
get_target_property(_p1st_qmake Qt6::qmake IMPORTED_LOCATION)
get_filename_component(_p1st_qtbin "${_p1st_qmake}" DIRECTORY)
get_filename_component(_p1st_qtprefix "${_p1st_qtbin}" DIRECTORY)
target_compile_definitions(tst_player1_selftest_bridge PRIVATE
    PLAYER1_SELFTEST_QT_PLATFORMS_DIR="${_p1st_qtprefix}/plugins/platforms")
target_link_libraries(tst_player1_selftest_bridge PRIVATE
    Qt6::Core Qt6::Gui Qt6::Network Qt6::Qml Qt6::Quick Qt6::Sql Qt6::Concurrent Qt6::Test
    MpvQt::MpvQt)
set_target_properties(tst_player1_selftest_bridge PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_player1_selftest_bridge POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Test>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.player1_selftest_bridge
         COMMAND tst_player1_selftest_bridge)
set_tests_properties(colosseum.qttest.player1_selftest_bridge PROPERTIES
    LABELS "unit;windows;qttest;lanista"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)


# ── Qt Quick Test runner (slice 4) ───────────────────────────────────────────
# One repo-built runner over tests/qml/tst_*.qml, replacing the Qt-install
# qmltestrunner.exe path hardcoded in the legacy .ps1 gates. -input points at
# the SOURCE tests/qml dir so the tests' file-relative production imports
# ("../../qml/...") resolve against the real tree. These tests open REAL
# windows (physical hit-testing is their point): label `qml`, never an
# offscreen gate.
find_package(Qt6 REQUIRED COMPONENTS QuickTest Qml Quick)
# Slice 0: isolated QML behavior runner; build ONLY this target for the tooltip check.
add_executable(android_tooltip_qml_tests qml/tooltip_quicktest_main.cpp)
set_target_properties(android_tooltip_qml_tests PROPERTIES AUTOMOC ON
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
target_link_libraries(android_tooltip_qml_tests PRIVATE
    Qt6::Core Qt6::Gui Qt6::Quick Qt6::QuickTest Qt6::Qml)
if(WIN32)
    add_custom_command(TARGET android_tooltip_qml_tests POST_BUILD
        COMMAND ${CMAKE_COMMAND} -E copy_if_different
            $<TARGET_RUNTIME_DLLS:android_tooltip_qml_tests>
            "${CMAKE_CURRENT_BINARY_DIR}/.."
        COMMAND_EXPAND_LISTS)
endif()
add_test(NAME colosseum.qml.android_tooltip_foundation
    COMMAND android_tooltip_qml_tests -input
        "${CMAKE_CURRENT_SOURCE_DIR}/qml/tst_android_tooltip_foundation.qml")
set_tests_properties(colosseum.qml.android_tooltip_foundation PROPERTIES
    LABELS "unit;qml;android;tooltip"
    ENVIRONMENT "QT_QPA_PLATFORM=offscreen;QT_QUICK_BACKEND=software;QT_QUICK_CONTROLS_STYLE=Basic;QT_FORCE_STDERR_LOGGING=1;QT_PLUGIN_PATH=$<TARGET_FILE_DIR:Qt6::Gui>/../plugins;QML2_IMPORT_PATH=$<TARGET_FILE_DIR:Qt6::Qml>/../qml"
    ENVIRONMENT_MODIFICATION "PATH=path_list_prepend:$<TARGET_FILE_DIR:Qt6::Core>"
    TIMEOUT 120)
add_executable(colosseum_qml_tests qml/quicktest_main.cpp)
add_test(NAME colosseum.qml.player_output COMMAND colosseum_qml_tests -input
    "${CMAKE_CURRENT_SOURCE_DIR}/auto/player/tst_player_output.qml")
set_tests_properties(colosseum.qml.player_output PROPERTIES LABELS "qml;player" TIMEOUT 90
    ENVIRONMENT_MODIFICATION "PATH=path_list_prepend:$<TARGET_FILE_DIR:Qt6::Core>")
if(UNIX AND NOT APPLE)
    set_property(TEST colosseum.qml.player_output APPEND PROPERTY LABELS "requires-x11")
endif()
add_executable(vault_browse_restore_qml_tests qml/vault_browse_restore_main.cpp)
target_compile_definitions(vault_browse_restore_qml_tests PRIVATE
    COLOSSEUM_VAULT_BROWSE_FIXTURE="${CMAKE_CURRENT_SOURCE_DIR}/qml/fixtures/VaultBrowseRestoreFixture.qml")
target_link_libraries(vault_browse_restore_qml_tests PRIVATE
    Qt6::Core Qt6::QuickTest Qt6::Qml Qt6::Quick Qt6::Gui)
set_target_properties(vault_browse_restore_qml_tests PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
if(WIN32)
    add_custom_command(TARGET vault_browse_restore_qml_tests POST_BUILD
        COMMAND ${CMAKE_COMMAND} -E copy_if_different
            $<TARGET_RUNTIME_DLLS:vault_browse_restore_qml_tests>
            "${CMAKE_CURRENT_BINARY_DIR}/.."
        COMMAND ${CMAKE_COMMAND} -E make_directory "${CMAKE_CURRENT_BINARY_DIR}/../platforms"
        COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::QWindowsIntegrationPlugin>" "${CMAKE_CURRENT_BINARY_DIR}/../platforms"
        COMMAND_EXPAND_LISTS)
endif()
add_test(NAME colosseum.qml.vault_offline_restore
    COMMAND vault_browse_restore_qml_tests -input "${CMAKE_CURRENT_SOURCE_DIR}/qml/tst_vault_offline_restore.qml")
set_tests_properties(colosseum.qml.vault_offline_restore PROPERTIES
    LABELS "qml"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1;QT_QUICK_CONTROLS_STYLE=Basic;QML2_IMPORT_PATH=$<TARGET_FILE_DIR:Qt6::Qml>/../qml;PATH=$<TARGET_FILE_DIR:Qt6::Qml>"
    TIMEOUT 120)
colosseum_add_tracker_sync_center_sources(colosseum_qml_tests)
target_sources(colosseum_qml_tests PRIVATE
    "${COLOSSEUM_NATIVE_DIR}/engine/AudiobookCatalog.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/AudiobookCatalog.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/CatalogRemote.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/CatalogRemote.h"
    "${COLOSSEUM_NATIVE_DIR}/stream/SmartPlayBridge.cpp"
    "${COLOSSEUM_NATIVE_DIR}/stream/SmartPlayBridge.h")
target_link_libraries(colosseum_qml_tests PRIVATE colosseum_stream_picker)
target_compile_definitions(colosseum_qml_tests PRIVATE SMART_PLAY_PLAYER_SOURCE="${COLOSSEUM_NATIVE_DIR}/../qml/PlayerPage.qml")
target_include_directories(colosseum_qml_tests PRIVATE
    "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(colosseum_qml_tests
    PRIVATE Qt6::Core Qt6::QuickTest Qt6::Qml Qt6::Quick Qt6::Gui Qt6::Sql Qt6::Concurrent)
set_target_properties(colosseum_qml_tests PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET colosseum_qml_tests POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Core>"
            "$<TARGET_FILE:Qt6::Gui>"
            "$<TARGET_FILE:Qt6::Network>"
            "$<TARGET_FILE:Qt6::OpenGL>"
            "$<TARGET_FILE:Qt6::Qml>"
            "$<TARGET_FILE:Qt6::QmlMeta>"
            "$<TARGET_FILE:Qt6::QmlModels>"
            "$<TARGET_FILE:Qt6::QmlWorkerScript>"
            "$<TARGET_FILE:Qt6::Quick>"
            "$<TARGET_FILE:Qt6::QuickTest>"
            "$<TARGET_FILE:Qt6::Test>"
            "$<TARGET_FILE:Qt6::Sql>"
            "$<TARGET_FILE:Qt6::Concurrent>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
if(WIN32)
add_custom_command(TARGET colosseum_qml_tests POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E make_directory
            "${CMAKE_CURRENT_BINARY_DIR}/../platforms"
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::QWindowsIntegrationPlugin>"
            "${CMAKE_CURRENT_BINARY_DIR}/../platforms")
endif()
add_test(NAME colosseum.qml
         COMMAND colosseum_qml_tests -input "${CMAKE_CURRENT_SOURCE_DIR}/qml")
set_tests_properties(colosseum.qml PROPERTIES
    LABELS "qml;windows"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1;QML2_IMPORT_PATH=$<TARGET_FILE_DIR:Qt6::Qml>/../qml;PATH=$<TARGET_FILE_DIR:Qt6::Qml>"
    TIMEOUT 300)

add_test(NAME colosseum.qml.manga_live_reading
    COMMAND colosseum_qml_tests -input "${CMAKE_CURRENT_SOURCE_DIR}/manga_live_reading_harness.qml")
set_tests_properties(colosseum.qml.manga_live_reading PROPERTIES
    LABELS "unit;qml;manga;comicreader"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1;QT_QPA_PLATFORM=offscreen;QT_QUICK_CONTROLS_STYLE=Basic"
    TIMEOUT 120)

add_test(NAME colosseum.qml.audiobook_flow
    COMMAND colosseum_qml_tests -input "${CMAKE_CURRENT_SOURCE_DIR}/qml/tst_audiobook_flow.qml")
set_tests_properties(colosseum.qml.audiobook_flow PROPERTIES
    LABELS "unit;qml;audiobook"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1;QT_QPA_PLATFORM=offscreen;QT_QUICK_BACKEND=software;QT_QUICK_CONTROLS_STYLE=Basic;QT_PLUGIN_PATH=$<TARGET_FILE_DIR:Qt6::Qml>/../plugins;QML2_IMPORT_PATH=$<TARGET_FILE_DIR:Qt6::Qml>/../qml;PATH=$<TARGET_FILE_DIR:Qt6::Qml>"
    TIMEOUT 300)

foreach(arc74_suite IN ITEMS continue_tile continue_surfaces restore_integrity strip_restore)
    if(arc74_suite STREQUAL "restore_integrity")
        set(arc74_qml_file "tst_arc74d_${arc74_suite}.qml")
    else()
        set(arc74_qml_file "tst_arc74_${arc74_suite}.qml")
    endif()
    add_test(NAME "colosseum.qml.arc74_${arc74_suite}"
        COMMAND colosseum_qml_tests -input "${CMAKE_CURRENT_SOURCE_DIR}/qml/${arc74_qml_file}")
    set_tests_properties("colosseum.qml.arc74_${arc74_suite}" PROPERTIES
        LABELS "qml;tankoban;reader;arc74"
        ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1;QT_QUICK_CONTROLS_STYLE=Basic;QT_QUICK_BACKEND=software"
        TIMEOUT 60)
endforeach()

add_test(NAME colosseum.qml.vault_android_add_folder
         COMMAND colosseum_qml_tests -input "${CMAKE_CURRENT_SOURCE_DIR}/qml/tst_vault_android_add_folder.qml")
set_tests_properties(colosseum.qml.vault_android_add_folder PROPERTIES
    LABELS "qml;android;vault"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1;QT_QUICK_CONTROLS_STYLE=Basic;QT_QUICK_BACKEND=software;QML2_IMPORT_PATH=$<TARGET_FILE_DIR:Qt6::Qml>/../qml;PATH=$<TARGET_FILE_DIR:Qt6::Qml>"
    TIMEOUT 60)

add_test(NAME colosseum.qml.native_wallpaper_assets
         COMMAND colosseum_qml_tests -input "${CMAKE_CURRENT_SOURCE_DIR}/qml/tst_native_wallpaper_assets.qml")
set_tests_properties(colosseum.qml.native_wallpaper_assets PROPERTIES
    LABELS "qml;content;release"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1;QT_QUICK_CONTROLS_STYLE=Basic"
    TIMEOUT 120)

# Vinyl donor regression registry: explicit source suites, not a historical total.
# These run the real shared runner and preserve its isolated settings setup.
# Presentation fixtures are test-only; native local playback has separate contracts.
foreach(vinyl_suite IN ITEMS
    vinyl_album_page
    vinyl_artist_header
    vinyl_artist_model_replacement
    vinyl_artist_page
    vinyl_artist_photo_layers
    vinyl_artist_repair
    vinyl_artist_scrollbars
    vinyl_artist_shared_picker
    vinyl_artist_video
    vinyl_home_mix_page
    vinyl_live_world_state
    vinyl_local_controls
    vinyl_live_artist
    vinyl_note_picker
    vinyl_page_data
    vinyl_personal_state
    vinyl_song_page
    vinyl_song_action_menu
    vinyl_hud_context
    vinyl_lyrics_column
    vinyl_reading_state
    vinyl_notes_column
    vinyl_world_journeys
    vinyl_world_lists
    vinyl_world_visual
    discover_picker
    discover_sidebar
)
    add_test(NAME "colosseum.qml.${vinyl_suite}"
        COMMAND colosseum_qml_tests -input
            "${CMAKE_CURRENT_SOURCE_DIR}/qml/tst_${vinyl_suite}.qml")
    if(vinyl_suite MATCHES "^vinyl_" AND NOT vinyl_suite STREQUAL "vinyl_world_visual")
        set_tests_properties("colosseum.qml.${vinyl_suite}" PROPERTIES
            LABELS "unit;qml;vinyl;regression"
            ENVIRONMENT "QT_QPA_PLATFORM=offscreen;QT_QUICK_BACKEND=software;QT_FORCE_STDERR_LOGGING=1;QT_QUICK_CONTROLS_STYLE=Basic"
            TIMEOUT 120)
    else()
        set_tests_properties("colosseum.qml.${vinyl_suite}" PROPERTIES
            LABELS "qml;vinyl;regression"
            ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1;QT_QUICK_CONTROLS_STYLE=Basic"
            TIMEOUT 120)
    endif()
endforeach()

# Vinyl slim player bar first show: needs the real renderer (grabs the frosted surface), not software.
add_test(NAME colosseum.qml.vinyl_bar_first_show
    COMMAND colosseum_qml_tests -input "${CMAKE_CURRENT_SOURCE_DIR}/qml/tst_vinyl_bar_first_show.qml")
set_tests_properties(colosseum.qml.vinyl_bar_first_show PROPERTIES
    LABELS "qml;vinyl;regression"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1;QT_QUICK_CONTROLS_STYLE=Basic"
    TIMEOUT 120)

# Audiobook player Task 2: both bar sizes against the shared session contract.
add_test(NAME colosseum.qml.audiobook_control_bar
    COMMAND colosseum_qml_tests -input "${CMAKE_CURRENT_SOURCE_DIR}/qml/tst_audiobook_control_bar.qml")
set_tests_properties(colosseum.qml.audiobook_control_bar PROPERTIES
    LABELS "unit;qml;audiobook;regression"
    ENVIRONMENT "QT_QPA_PLATFORM=offscreen;QT_QUICK_BACKEND=software;QT_FORCE_STDERR_LOGGING=1;QT_QUICK_CONTROLS_STYLE=Basic"
    TIMEOUT 120)

# Audiobook player Task 3: reader compact host and Audio-tab chapter controls.
add_test(NAME colosseum.qml.reader_audiobook_bar
    COMMAND colosseum_qml_tests -input "${CMAKE_CURRENT_SOURCE_DIR}/qml/tst_reader_audiobook_bar.qml")
set_tests_properties(colosseum.qml.reader_audiobook_bar PROPERTIES
    LABELS "unit;qml;audiobook;reader;regression"
    ENVIRONMENT "QT_QPA_PLATFORM=offscreen;QT_QUICK_BACKEND=software;QT_FORCE_STDERR_LOGGING=1;QT_QUICK_CONTROLS_STYLE=Basic"
    TIMEOUT 120)

# Audiobooks 1.4.0 slice E: the audio-only listening page, against a stub session.
add_test(NAME colosseum.qml.audiobook_listen_page
    COMMAND colosseum_qml_tests -input "${CMAKE_CURRENT_SOURCE_DIR}/qml/tst_audiobook_listen_page.qml")
set_tests_properties(colosseum.qml.audiobook_listen_page PROPERTIES
    LABELS "unit;qml;audiobook;regression"
    ENVIRONMENT "QT_QPA_PLATFORM=offscreen;QT_QUICK_BACKEND=software;QT_FORCE_STDERR_LOGGING=1;QT_QUICK_CONTROLS_STYLE=Basic"
    TIMEOUT 120)

# Audiobooks 1.4.0: the Biblio Audiobooks tab (Discover rows, Your Library), against fakes.
add_test(NAME colosseum.qml.biblio_audiobooks_tab
    COMMAND colosseum_qml_tests -input "${CMAKE_CURRENT_SOURCE_DIR}/qml/tst_biblio_audiobooks_tab.qml")
set_tests_properties(colosseum.qml.biblio_audiobooks_tab PROPERTIES
    LABELS "unit;qml;audiobook;biblio;regression"
    ENVIRONMENT "QT_QPA_PLATFORM=offscreen;QT_QUICK_BACKEND=software;QT_FORCE_STDERR_LOGGING=1;QT_QUICK_CONTROLS_STYLE=Basic"
    TIMEOUT 120)

# Audiobook tile attribution: both shared gallery wrappers, against audiobook/movie cards.
add_test(NAME colosseum.qml.catalogue_poster_attribution
    COMMAND colosseum_qml_tests -input "${CMAKE_CURRENT_SOURCE_DIR}/qml/tst_catalogue_poster_attribution.qml")
set_tests_properties(colosseum.qml.catalogue_poster_attribution PROPERTIES
    LABELS "unit;qml;audiobook;catalogue;regression"
    ENVIRONMENT "QT_QPA_PLATFORM=offscreen;QT_QUICK_BACKEND=software;QT_FORCE_STDERR_LOGGING=1;QT_QUICK_CONTROLS_STYLE=Basic"
    TIMEOUT 120)

# These discovery regressions cover components shared across worlds.
set_tests_properties(colosseum.qml.discover_picker colosseum.qml.discover_sidebar PROPERTIES
    LABELS "qml;regression")

# Fixture-only Vinyl UI regressions share the normal runner with a headless backend.
foreach(vinyl_unit_suite IN ITEMS
    vinyl_carousel_actions
    vinyl_home_bare_cards
    vinyl_discover_page
    vinyl_download_feedback
    vinyl_downloads
    vinyl_home_page
    vinyl_picker_widgets
    vinyl_queue_panel
    vinyl_recommendation_page
    vinyl_search_presentation
    vinyl_shell_tabs
    vinyl_song_album
    vinyl_song_attribution
    vinyl_source_attribution
    vinyl_square_faces
    vinyl_widget_integration
    vinyl_world_navigation
)
    add_test(NAME "colosseum.qml.${vinyl_unit_suite}"
        COMMAND colosseum_qml_tests -input
            "${CMAKE_CURRENT_SOURCE_DIR}/qml/tst_${vinyl_unit_suite}.qml")
    set_tests_properties("colosseum.qml.${vinyl_unit_suite}" PROPERTIES
        LABELS "unit;qml;vinyl;regression" TIMEOUT 120
        ENVIRONMENT "QT_QPA_PLATFORM=offscreen;QT_QUICK_BACKEND=software;QT_FORCE_STDERR_LOGGING=1;QT_QUICK_CONTROLS_STYLE=Basic")
endforeach()
set_tests_properties(colosseum.qml.vinyl_world_navigation PROPERTIES TIMEOUT 240)

add_test(NAME colosseum.qml.vinyl_catalogue_browse
    COMMAND colosseum_qml_tests -input
        "${CMAKE_CURRENT_SOURCE_DIR}/qml/tst_vinyl_catalogue_browse.qml")
set_tests_properties(colosseum.qml.vinyl_catalogue_browse PROPERTIES
    LABELS "unit;qml;vinyl;catalogue;regression" TIMEOUT 120
    ENVIRONMENT "QT_QPA_PLATFORM=offscreen;QT_QUICK_BACKEND=software;QT_FORCE_STDERR_LOGGING=1;QT_QUICK_CONTROLS_STYLE=Basic")

add_test(NAME colosseum.qml.account_flyout_local_privacy
    COMMAND colosseum_qml_tests -input
        "${CMAKE_CURRENT_SOURCE_DIR}/qml/tst_account_flyout_local_privacy.qml")
set_tests_properties(colosseum.qml.account_flyout_local_privacy PROPERTIES
    LABELS "qml;privacy;regression"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1;QT_QUICK_CONTROLS_STYLE=Basic"
    TIMEOUT 120)

add_test(NAME colosseum.qml.tracker_sync_center
         COMMAND colosseum_qml_tests -input
                 "${CMAKE_CURRENT_SOURCE_DIR}/qml/tracker_sync_center")
set_tests_properties(colosseum.qml.tracker_sync_center PROPERTIES
    LABELS "qml;windows;tracker;sync-center"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1;QT_QUICK_CONTROLS_STYLE=Basic;QML2_IMPORT_PATH=$<TARGET_FILE_DIR:Qt6::Qml>/../qml;PATH=$<TARGET_FILE_DIR:Qt6::Qml>"
    TIMEOUT 120)

# Isolated production-component regressions: run on both platforms without
# depending on the Windows-only aggregate QML suite or live catalogue services.
foreach(catalogue_regression IN ITEMS
        comics_shelf_residency_harness
        discover_page_flow_pagination_harness
        tst_tankoban_focus_refresh_regression)
    add_test(NAME colosseum.qml.${catalogue_regression}
             COMMAND colosseum_qml_tests -input
                     "${CMAKE_CURRENT_SOURCE_DIR}/${catalogue_regression}.qml")
    set_tests_properties(colosseum.qml.${catalogue_regression} PROPERTIES
        LABELS "unit;qml;catalogue"
        ENVIRONMENT "QT_QPA_PLATFORM=offscreen;QT_QUICK_BACKEND=software;QT_QUICK_CONTROLS_STYLE=Basic;QML2_IMPORT_PATH=$<TARGET_FILE_DIR:Qt6::Qml>/../qml;PATH=$<TARGET_FILE_DIR:Qt6::Qml>"
        TIMEOUT 90)
endforeach()

# Function 0006: imported Tankoban Progress must reach the real active ComicReaderShell.
add_test(NAME colosseum.comicreader_sync_resume
         COMMAND powershell.exe -NoProfile -ExecutionPolicy Bypass -File
                 "${CMAKE_CURRENT_SOURCE_DIR}/test_comicreader_sync_resume.ps1")
set_tests_properties(colosseum.comicreader_sync_resume PROPERTIES
    LABELS "unit;comicreader;windows"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)

add_test(NAME colosseum.comicreader_sync_resume_shell
         COMMAND powershell.exe -NoProfile -ExecutionPolicy Bypass -File
                 "${CMAKE_CURRENT_SOURCE_DIR}/test_comicreader_sync_resume_shell.ps1")
set_tests_properties(colosseum.comicreader_sync_resume_shell PROPERTIES
    LABELS "unit;comicreader;windows"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)

# Arc 26 Task 3 RED: local privacy retention and coordinator contract.
add_executable(tst_privacy_policy
    auto/privacy_policy/tst_privacy_policy.cpp
    "${COLOSSEUM_NATIVE_DIR}/SearchHistoryStore.h"
    "${COLOSSEUM_NATIVE_DIR}/ProgressStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ActivityStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ActivityStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ActivityProjector.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ActivityProjector.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ConsumptionHistoryBridge.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ConsumptionHistoryBridge.h"
    "${COLOSSEUM_NATIVE_DIR}/account/HistoryStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/HistoryStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncOwnershipInventory.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncOwnershipInventory.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncPayloadFirewall.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncPayloadFirewall.h"
    "${COLOSSEUM_NATIVE_DIR}/account/LegacyPersonalStateStorage.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/LegacyPersonalStateStorage.h"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfileContext.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfileContext.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePaths.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePaths.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePreferencesStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePreferencesStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsConversionMap.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsConversionMap.h"
    "${COLOSSEUM_NATIVE_DIR}/NamedCollectionsStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/NamedCollectionsStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfileStoreRuntime.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfileStoreRuntime.h"
    "${COLOSSEUM_NATIVE_DIR}/AudioPairingStore.h"
    "${COLOSSEUM_NATIVE_DIR}/CollectionStore.h")
target_include_directories(tst_privacy_policy PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(tst_privacy_policy PRIVATE Qt6::Core Qt6::Gui Qt6::Qml Qt6::Sql Qt6::Test)
set_target_properties(tst_privacy_policy PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_privacy_policy POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Test>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_privacy_policy POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Qml>"
            "$<TARGET_FILE:Qt6::Gui>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_privacy_policy POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Network>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_privacy_policy POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Sql>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.privacy_policy COMMAND tst_privacy_policy)
set_tests_properties(colosseum.qttest.privacy_policy PROPERTIES
    LABELS "unit;qttest;privacy" ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1" TIMEOUT 180)

# Deterministic Reading Room contract: qml.exe injects fake service, progress,
# and download seams, so this gate is safe under the unit label and does not
# require the live app or network.
add_test(NAME colosseum.manga_reading_room
         COMMAND powershell.exe -NoProfile -ExecutionPolicy Bypass -File
                 "${CMAKE_CURRENT_SOURCE_DIR}/test_manga_reading_room.ps1")
set_tests_properties(colosseum.manga_reading_room PROPERTIES
    LABELS "unit;windows"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)

# MangaSeries.qml's catalogue-fed identity + masthead (catalogue-independence Slice 2,
# amended 2026-08-20) — fake MalCatalog/TankobanCatalog/TankobanVolumes seams, same
# qml.exe offscreen shape as colosseum.manga_reading_room above.
add_test(NAME colosseum.manga_series_catalogue
         COMMAND powershell.exe -NoProfile -ExecutionPolicy Bypass -File
                 "${CMAKE_CURRENT_SOURCE_DIR}/test_manga_series_catalogue.ps1")
set_tests_properties(colosseum.manga_series_catalogue PROPERTIES
    LABELS "unit;windows"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)

# Tankoban series volume-flow (arc-08 v2.3 adoption, 2026-08-21): the horizontal
# Pages/Flow continuum that replaced the vertical volume grid in MangaTankobanLibrary.qml.
# Same qml.exe offscreen shape as colosseum.manga_reading_room above; fake service/progress/
# downloader seams only, no live app or network.
add_test(NAME colosseum.manga_volume_flow
         COMMAND powershell.exe -NoProfile -ExecutionPolicy Bypass -File
                 "${CMAKE_CURRENT_SOURCE_DIR}/test_manga_volume_flow.ps1")
set_tests_properties(colosseum.manga_volume_flow PROPERTIES
    LABELS "unit;windows"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)

# ── Installed chronicle (installed-release chronicle plan, Slice 2, 2026-08-09)
# InstalledChronicle loads + verifies the bundled signed manifest that seeds the
# Update gallery with the installed release's chapters at rest. Pure QtCore +
# the existing UpdateTrust Ed25519 path; GUILESS. The test fixture under
# tests/lanista_fixtures/installed-chronicle/ is signed with the test private
# key (counterpart to kUpdateTestPublicKey, selected under COLOSSEUM_UPDATE_TESTING).
# Same deploy pattern as tst_window_state_policy: land beside the app's Qt DLLs
# and stage Qt6Test.dll, or the exe dies 0xc0000135 before main().
# Function 0003 shell arbitration hardening: deterministic source contracts for
# one Escape authority, every immersive comic-reader lane, visible Back semantics,
# and aggregate download-reveal arbitration. No live app or network is required.
foreach(_f3_test IN ITEMS
        shell_back_arbitration_p0
        taskbar_immersive_readers_p0
        back_action_p0
        taskbar_download_reveal_p0)
    add_test(NAME "colosseum.${_f3_test}"
             COMMAND powershell.exe -NoProfile -ExecutionPolicy Bypass -File
                     "${CMAKE_CURRENT_SOURCE_DIR}/test_${_f3_test}.ps1")
    set_tests_properties("colosseum.${_f3_test}" PROPERTIES
        LABELS "unit;shell;windows"
        TIMEOUT 60)
endforeach()
add_executable(tst_installed_chronicle
    auto/update/tst_installed_chronicle.cpp
    "${COLOSSEUM_NATIVE_DIR}/update/InstalledChronicle.cpp"
    "${COLOSSEUM_NATIVE_DIR}/update/InstalledChronicle.h"
    "${COLOSSEUM_NATIVE_DIR}/update/UpdateManifest.cpp"
    "${COLOSSEUM_NATIVE_DIR}/update/UpdateManifest.h"
    "${COLOSSEUM_NATIVE_DIR}/update/UpdateVersion.cpp"
    "${COLOSSEUM_NATIVE_DIR}/update/UpdateVersion.h"
    "${COLOSSEUM_NATIVE_DIR}/update/UpdateTrust.cpp"
    "${COLOSSEUM_NATIVE_DIR}/update/UpdateTrust.h"
    "${COLOSSEUM_NATIVE_DIR}/update/UpdatePublicKey.h"
    "${COLOSSEUM_NATIVE_DIR}/update/UpdateTestPublicKey.h")
target_include_directories(tst_installed_chronicle PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_compile_definitions(tst_installed_chronicle PRIVATE
    COLOSSEUM_UPDATE_TESTING=1
    INSTALLED_CHRONICLE_FIXTURES_DIR="${CMAKE_CURRENT_SOURCE_DIR}/lanista_fixtures/installed-chronicle")
target_link_libraries(tst_installed_chronicle
    PRIVATE Qt6::Core Qt6::Test colosseum_update_crypto)
set_target_properties(tst_installed_chronicle PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_installed_chronicle POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Test>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.installed_chronicle
         COMMAND tst_installed_chronicle)
set_tests_properties(colosseum.qttest.installed_chronicle PROPERTIES
    LABELS "unit;qttest"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)

# ── Store isolation (critical fix, 2026-08-14) ────────────────────────────────
# Proves ProgressStore/CollectionStore no longer leak a COLOSSEUM_APPDATA_TAG-tagged
# (isolated Lanista test) session's writes into the real Windows registry key
# (HKCU\Software\Brotherhood\Colosseum) every real user's Continue/Collection history
# lives in. Header-only stores (no separate .cpp), so this target just includes the
# headers directly — CMAKE_AUTOMOC handles their in-header Q_OBJECT classes the same
# way it already does for tst_vault_stores' VaultConfig.h/VaultIdentity.h. Pure
# Qt6::Core, GUILESS; QStandardPaths::setTestModeEnabled(true) sandboxes every tagged
# file this test creates — it never opens the real registry key (see the file's own
# top-of-file safety-contract comment for why that's true even for the untagged case).
add_executable(tst_store_isolation
    auto/store_isolation/tst_store_isolation.cpp
    "${COLOSSEUM_NATIVE_DIR}/ProgressStore.h"
    "${COLOSSEUM_NATIVE_DIR}/CollectionStore.h")
target_include_directories(tst_store_isolation PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(tst_store_isolation PRIVATE Qt6::Core Qt6::Test)
set_target_properties(tst_store_isolation PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_store_isolation POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Test>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.store_isolation
         COMMAND tst_store_isolation)
set_tests_properties(colosseum.qttest.store_isolation PROPERTIES
    LABELS "unit;qttest"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)

# ── Red canary — the permanent negative control ──────────────────────────────
# Proves ctest actually surfaces a failing command as red (WILL_FAIL inverts
# it, so the suite stays green while the detection path is exercised on every
# run). If this test ever FAILS, ctest's failure detection itself is broken.
add_test(NAME colosseum.selftest.red_canary
         COMMAND ${CMAKE_COMMAND} -E false)
set_tests_properties(colosseum.selftest.red_canary PROPERTIES
    WILL_FAIL TRUE
    LABELS "selftest")

# ── First-light harness: production account chain vs the live local service.
#    Not a ctest — built and run by hand for the world's first account.
add_executable(account_first_light
    auto/account/first_light.cpp
    "${COLOSSEUM_NATIVE_DIR}/account/AccountTransport.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncAdapter.h"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountAttachmentCoordinator.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountAttachmentCoordinator.h"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountAttachmentReceipt.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountAttachmentReceipt.h"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountBootstrapStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountClient.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountController.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountDeviceIdentity.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountHttpTransport.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountLifecycleCoordinator.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountProfileCoordinator.h"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountRecoveryKeyPresenter.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountRuntime.cpp"
    ${COLOSSEUM_THEATRE_ACCOUNT_SOURCES}
    "${COLOSSEUM_NATIVE_DIR}/account/DownloadIntentStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/DownloadIntentSyncAdapter.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountServiceEndpoint.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/CollectionSyncAdapter.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/CoreStateSyncProjection.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/FirstAccountProfileCoordinator.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/HistoryStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/HistorySyncAdapter.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsDelivery.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsDelivery.h"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsDeliveryOutbox.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsDeliveryOutbox.h"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsDeliveryReceiptStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsDeliveryReceiptStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsDeliveryTypes.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsDeliveryTypes.h"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsProviderMappingStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsProviderMappingStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsSyncAdapter.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsSyncAdapter.h"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsConversionSyncAdapter.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsConversionSyncAdapter.h"
    "${COLOSSEUM_NATIVE_DIR}/account/LegacyPersonalStateStorage.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfileAdoption.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfileContext.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePaths.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePreferencesStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsConversionMap.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsConversionMap.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePreferencesSyncAdapter.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/StremioLinkSyncAdapter.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/StremioLinkSyncAdapter.h"
    "${COLOSSEUM_NATIVE_DIR}/NamedCollectionsStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/NamedCollectionsStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfileStoreRuntime.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ConsumptionHistoryBridge.cpp"
    # Slice D4: ProfileStoreRuntime/FirstAccountProfileCoordinator now own an
    # ActivityStore (CPP-PORT-CONTRACT §2/§17) — needs Qt6::Sql below too.
    "${COLOSSEUM_NATIVE_DIR}/account/ActivityStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ActivitySyncAdapter.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ActivitySyncAdapter.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ActivityProjector.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProgressSyncAdapter.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SharedPcProfileCoordinator.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncAdapterRegistry.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncEngine.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncHybridClock.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncOwnershipInventory.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncPayloadFirewall.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncProtocol.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncStateStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/WatchStateSyncAdapter.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/WatchStateSyncAdapter.h"
    "${COLOSSEUM_NATIVE_DIR}/account/WindowsAccountSensitiveClipboard.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/ExtensionsStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/ExtensionsStore.h"
    "${COLOSSEUM_NATIVE_DIR}/stremio/StremioCodec.cpp"
    "${COLOSSEUM_NATIVE_DIR}/stremio/StremioCodec.h"
    "${COLOSSEUM_NATIVE_DIR}/stremio/StremioTheatreImporter.cpp"
    "${COLOSSEUM_NATIVE_DIR}/stremio/StremioTheatreImporter.h"
    "${COLOSSEUM_NATIVE_DIR}/third_party/miniz/miniz.c"
    "${COLOSSEUM_NATIVE_DIR}/stremio/StremioState.cpp"
    "${COLOSSEUM_NATIVE_DIR}/stremio/StremioState.h"
    "${COLOSSEUM_NATIVE_DIR}/stremio/StremioSync.cpp"
    "${COLOSSEUM_NATIVE_DIR}/stremio/StremioSync.h"
    "${COLOSSEUM_NATIVE_DIR}/ProgressStore.h"
    "${COLOSSEUM_NATIVE_DIR}/CollectionStore.h"
    "${COLOSSEUM_NATIVE_DIR}/SearchHistoryStore.h"
    "${COLOSSEUM_NATIVE_DIR}/AudioPairingStore.h")
target_sources(account_first_light PRIVATE
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsDelivery.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsDelivery.h"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsDeliveryOutbox.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsDeliveryReceiptStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsDeliveryTypes.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsProviderMappingStore.cpp")
target_include_directories(account_first_light PRIVATE
    "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(account_first_light PRIVATE
    Qt6::Core Qt6::Gui Qt6::Network Qt6::Qml Qt6::Sql)
if(WIN32)
    target_link_libraries(account_first_light PRIVATE Advapi32 User32)
endif()
set_target_properties(account_first_light PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")

# ── F03 runtime adoption red proof ─────────────────────────────────────
# This drives the real AccountRuntime/AccountController/FirstAccountProfileCoordinator
# chain over a disposable loopback HTTP service.  The first assertion records the
# current gap: ordinary adoption retires the source before cloud attachment has a
# durable receipt or canonical-export verification.
add_executable(tst_account_attachment_runtime
    auto/account_attachment_runtime/tst_account_attachment_runtime.cpp
    "${COLOSSEUM_NATIVE_DIR}/account/AccountTransport.h"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountAttachmentCoordinator.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountAttachmentCoordinator.h"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountAttachmentReceipt.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountAttachmentReceipt.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncProtocol.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncProtocol.h"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountBootstrapStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountBootstrapStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountClient.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountClient.h"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountController.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountController.h"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountDeviceIdentity.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountDeviceIdentity.h"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountHttpTransport.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountHttpTransport.h"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountLifecycleCoordinator.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountLifecycleCoordinator.h"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountProfileCoordinator.h"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountRecoveryKeyPresenter.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountRecoveryKeyPresenter.h"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountRuntime.cpp"
    ${COLOSSEUM_THEATRE_ACCOUNT_SOURCES}
    "${COLOSSEUM_NATIVE_DIR}/account/AccountRuntime.h"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountServiceEndpoint.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountServiceEndpoint.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ActivityProjector.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ActivityProjector.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ActivityStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ActivityStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ActivitySyncAdapter.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ActivitySyncAdapter.h"
    "${COLOSSEUM_NATIVE_DIR}/account/CollectionSyncAdapter.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/CollectionSyncAdapter.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ConsumptionHistoryBridge.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ConsumptionHistoryBridge.h"
    "${COLOSSEUM_NATIVE_DIR}/account/CoreStateSyncProjection.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/CoreStateSyncProjection.h"
    "${COLOSSEUM_NATIVE_DIR}/account/DownloadIntentStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/DownloadIntentStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/DownloadIntentSyncAdapter.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/DownloadIntentSyncAdapter.h"
    "${COLOSSEUM_NATIVE_DIR}/account/FirstAccountProfileCoordinator.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/FirstAccountProfileCoordinator.h"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountAttachmentReceipt.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountAttachmentReceipt.h"
    "${COLOSSEUM_NATIVE_DIR}/account/HistoryStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/HistoryStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/HistorySyncAdapter.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/HistorySyncAdapter.h"
    "${COLOSSEUM_NATIVE_DIR}/account/LegacyPersonalStateStorage.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/LegacyPersonalStateStorage.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfileAdoption.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfileAdoption.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfileContext.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfileContext.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePaths.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePaths.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePreferencesStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePreferencesStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsConversionMap.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsConversionMap.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePreferencesSyncAdapter.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePreferencesSyncAdapter.h"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsDelivery.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsDelivery.h"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsDeliveryOutbox.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsDeliveryOutbox.h"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsDeliveryReceiptStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsDeliveryReceiptStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsDeliveryTypes.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsDeliveryTypes.h"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsProviderMappingStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsProviderMappingStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsSyncAdapter.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsSyncAdapter.h"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsConversionSyncAdapter.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsConversionSyncAdapter.h"
    "${COLOSSEUM_NATIVE_DIR}/account/StremioLinkSyncAdapter.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/StremioLinkSyncAdapter.h"
    "${COLOSSEUM_NATIVE_DIR}/stremio/StremioCodec.cpp"
    "${COLOSSEUM_NATIVE_DIR}/stremio/StremioCodec.h"
    "${COLOSSEUM_NATIVE_DIR}/stremio/StremioTheatreImporter.cpp"
    "${COLOSSEUM_NATIVE_DIR}/stremio/StremioTheatreImporter.h"
    "${COLOSSEUM_NATIVE_DIR}/third_party/miniz/miniz.c"
    "${COLOSSEUM_NATIVE_DIR}/stremio/StremioState.cpp"
    "${COLOSSEUM_NATIVE_DIR}/stremio/StremioState.h"
    "${COLOSSEUM_NATIVE_DIR}/stremio/StremioSync.cpp"
    "${COLOSSEUM_NATIVE_DIR}/stremio/StremioSync.h"
    "${COLOSSEUM_NATIVE_DIR}/NamedCollectionsStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/NamedCollectionsStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfileStoreRuntime.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfileStoreRuntime.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ProgressSyncAdapter.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProgressSyncAdapter.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SharedPcProfileCoordinator.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SharedPcProfileCoordinator.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncAdapter.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncAdapterRegistry.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncAdapterRegistry.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncEngine.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncEngine.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncHybridClock.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncHybridClock.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncOwnershipInventory.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncOwnershipInventory.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncPayloadFirewall.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncPayloadFirewall.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncProtocol.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncProtocol.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncStateStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncStateStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/WindowsAccountCredentialStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/WindowsAccountSensitiveClipboard.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/WindowsAccountSensitiveClipboard.h"
    "${COLOSSEUM_NATIVE_DIR}/account/WatchStateSyncAdapter.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/WatchStateSyncAdapter.h"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerCredentialVault.cpp"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerCredentialVault.h"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerHistoryEvidenceStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerHistoryEvidenceStore.h"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerLifecycleCoordinator.cpp"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerLifecycleCoordinator.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/ExtensionsStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/ExtensionsStore.h"
    "${COLOSSEUM_NATIVE_DIR}/CollectionStore.h"
    "${COLOSSEUM_NATIVE_DIR}/ProgressStore.h"
    "${COLOSSEUM_NATIVE_DIR}/SearchHistoryStore.h"
    "${COLOSSEUM_NATIVE_DIR}/AudioPairingStore.h")
target_include_directories(tst_account_attachment_runtime PRIVATE
    "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(tst_account_attachment_runtime PRIVATE
    Qt6::Core
    Qt6::Gui
    Qt6::Network
    Qt6::Qml
    Qt6::Sql
    Qt6::Test)
if(WIN32)
    target_link_libraries(tst_account_attachment_runtime PRIVATE
        Advapi32
        User32)
endif()
set_target_properties(tst_account_attachment_runtime PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_account_attachment_runtime POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Test>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_account_attachment_runtime POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Sql>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_account_attachment_runtime POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Gui>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
# Arc 35: ProfileStoreRuntime now composes the SIMKL client/controller, which
# imports Qt6Network, and its QQmlContext member imports Qt6Qml. Both DLLs
# must sit beside the exe exactly like the other Qt test dependencies.
add_custom_command(TARGET tst_account_attachment_runtime POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Network>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_account_attachment_runtime POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Qml>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_account_attachment_runtime POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E make_directory
            "${CMAKE_CURRENT_BINARY_DIR}/../sqldrivers"
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::QSQLiteDriverPlugin>"
            "${CMAKE_CURRENT_BINARY_DIR}/../sqldrivers/")
add_test(NAME colosseum.qttest.account_attachment_runtime
         COMMAND tst_account_attachment_runtime)
set_tests_properties(colosseum.qttest.account_attachment_runtime PROPERTIES
    LABELS "unit;qttest;sync;attachment;f03;runtime"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 240)

# ── Account + cloud sync foundation (Preflight Bundle 8C cumulative, adopted
#    2026-08-16 by Agent 0 (ZCode); hand-applied from tests-CMakeLists.bundle8c-cumulative.patch) ──

# ── Account + cloud sync foundation (cumulative Bundle 8C: Bundle 1) ─────
# Test-only deterministic account transport plus profile-path/adoption substrate.
add_executable(tst_account_core
    auto/account/tst_account_core.cpp
    support/account/AccountFixtureTransport.cpp
    support/account/AccountFixtureTransport.h
    "${COLOSSEUM_NATIVE_DIR}/account/AccountTransport.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePaths.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePaths.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfileContext.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfileContext.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfileAdoption.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfileAdoption.h"
    "${COLOSSEUM_NATIVE_DIR}/ProgressStore.h"
    "${COLOSSEUM_NATIVE_DIR}/CollectionStore.h"
    "${COLOSSEUM_NATIVE_DIR}/SearchHistoryStore.h")
target_include_directories(tst_account_core PRIVATE
    "${COLOSSEUM_NATIVE_DIR}"
    "${CMAKE_CURRENT_SOURCE_DIR}/support/account")
target_link_libraries(tst_account_core PRIVATE Qt6::Core Qt6::Test)
set_target_properties(tst_account_core PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_account_core POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Test>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.account_core
         COMMAND tst_account_core)
set_tests_properties(colosseum.qttest.account_core PROPERTIES
    LABELS "unit;qttest"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)

add_executable(tst_sync_core
    auto/sync/tst_sync_core.cpp
    support/account/AccountFixtureTransport.cpp
    support/account/AccountFixtureTransport.h
    "${COLOSSEUM_NATIVE_DIR}/account/AccountTransport.h")
target_include_directories(tst_sync_core PRIVATE
    "${COLOSSEUM_NATIVE_DIR}"
    "${CMAKE_CURRENT_SOURCE_DIR}/support/account")
target_link_libraries(tst_sync_core PRIVATE Qt6::Core Qt6::Test)
set_target_properties(tst_sync_core PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_sync_core POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Test>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.sync_core
         COMMAND tst_sync_core)
set_tests_properties(colosseum.qttest.sync_core PROPERTIES
    LABELS "unit;qttest"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)

# ── Desktop account identity/session (cumulative Bundle 8C: Bundle 2B) ───
add_executable(tst_account_identity
    auto/account_identity/tst_account_identity.cpp
    support/account/AccountFixtureTransport.cpp
    support/account/AccountFixtureTransport.h
    support/account/MemoryAccountCredentialStore.h
    support/account/MemoryAccountOneTimeSecretSink.h
    "${COLOSSEUM_NATIVE_DIR}/account/AccountTransport.h"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountBootstrapStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountBootstrapStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountCredentialStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/WindowsAccountCredentialStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountDeviceIdentity.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountDeviceIdentity.h"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountHttpTransport.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountHttpTransport.h"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountClient.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountClient.h"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountLifecycleCoordinator.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountLifecycleCoordinator.h"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountOneTimeSecretSink.h"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountController.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountController.h")
target_include_directories(tst_account_identity PRIVATE
    "${COLOSSEUM_NATIVE_DIR}"
    "${CMAKE_CURRENT_SOURCE_DIR}/support/account")
target_link_libraries(tst_account_identity PRIVATE
    Qt6::Core
    Qt6::Gui
    Qt6::Network
    Qt6::Test)
if(WIN32)
    target_link_libraries(tst_account_identity PRIVATE Advapi32)
endif()
set_target_properties(tst_account_identity PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_account_identity POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Test>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.account_identity
         COMMAND tst_account_identity)
set_tests_properties(colosseum.qttest.account_identity PROPERTIES
    LABELS "unit;qttest;windows"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)

# ── Slice D1: native ActivityProjector, JS-oracle golden parity ─────────
# Pure-logic port of the Preflight-Architect activity-engine reference oracle
# (activity-reference.js) — no QObject, no filesystem/network/machine-clock
# dependency, so this target only needs Qt6::Core + Qt6::Test. Fixtures are
# compiled in as a source-tree path (ACTIVITY_FIXTURES_DIR), same pattern as
# VAULT_FIXTURES_DIR/TANKOBAN_FIXTURES_DIR above.
add_executable(tst_activity_projector
    auto/activity/tst_activity_projector.cpp
    "${COLOSSEUM_NATIVE_DIR}/account/ActivityProjector.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ActivityProjector.h")
target_include_directories(tst_activity_projector PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_compile_definitions(tst_activity_projector PRIVATE
    ACTIVITY_FIXTURES_DIR="${CMAKE_CURRENT_SOURCE_DIR}/auto/activity/fixtures")
target_link_libraries(tst_activity_projector PRIVATE Qt6::Core Qt6::Test)
set_target_properties(tst_activity_projector PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_activity_projector POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Test>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.activity_projector
         COMMAND tst_activity_projector)
set_tests_properties(colosseum.qttest.activity_projector PROPERTIES
    LABELS "unit;qttest"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)

# ── Slice D2: profile-owned SQLite ActivityStore ─────────────────────────
# The durable ledger writer sitting in front of the golden-proven
# ActivityProjector above: eventId idempotency/conflict rejection, pre-
# mutation validation (reusing ActivityProjector::validateEvent — no second
# validator), revision()/changed() semantics, a projectMonth() smoke check
# against the same august-mixed fixture pair, earliestActivityMonth(),
# hasFixedCoverage(), clearAll(), close+reopen persistence/determinism, and
# unhealthy-database fail-closed behavior. Needs Qt6::Sql (SQLite storage) in
# addition to tst_activity_projector's Qt6::Core + Qt6::Test; reuses the same
# ACTIVITY_FIXTURES_DIR fixtures. Qt6Sql.dll is staged explicitly (same
# pattern as tst_vault_downloads_root/tst_vault_index) rather than relying on
# a prior `colosseum` app build having already deployed it.
add_executable(tst_activity_store
    auto/activity/tst_activity_store.cpp
    "${COLOSSEUM_NATIVE_DIR}/account/ActivityStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ActivityStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ActivityProjector.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ActivityProjector.h")
target_include_directories(tst_activity_store PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_compile_definitions(tst_activity_store PRIVATE
    ACTIVITY_FIXTURES_DIR="${CMAKE_CURRENT_SOURCE_DIR}/auto/activity/fixtures")
target_link_libraries(tst_activity_store PRIVATE Qt6::Core Qt6::Sql Qt6::Test)
set_target_properties(tst_activity_store PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_activity_store POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Test>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_activity_store POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Sql>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.activity_store
         COMMAND tst_activity_store)
set_tests_properties(colosseum.qttest.activity_store PROPERTIES
    LABELS "unit;qttest"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)

# ── Arc 36 N-09: immutable Activity fact sync adapter ───────────────────
add_executable(tst_activity_sync
    auto/activity_sync/tst_activity_sync.cpp
    "${COLOSSEUM_NATIVE_DIR}/account/ActivitySyncAdapter.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ActivitySyncAdapter.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ActivityStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ActivityStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ActivityProjector.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ActivityProjector.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncAdapter.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncProtocol.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncProtocol.h")
target_include_directories(tst_activity_sync PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_compile_definitions(tst_activity_sync PRIVATE
    COLOSSEUM_SHARED_ACTIVITY_FIXTURE_PATH="${CMAKE_CURRENT_SOURCE_DIR}/fixtures/sync/activity-playback.json")
target_link_libraries(tst_activity_sync PRIVATE Qt6::Core Qt6::Sql Qt6::Test)
set_target_properties(tst_activity_sync PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_activity_sync POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Test>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_activity_sync POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Sql>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.activity_sync COMMAND tst_activity_sync)
set_tests_properties(colosseum.qttest.activity_sync PROPERTIES
    LABELS "unit;qttest;sync;activity"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)

# ── Slice D3: transient ActivityPlaybackTracker ──────────────────────────
# Reusable playback sampler (Player 1, Player 2, audiobook) sitting in front
# of the same ActivityStore/ActivityProjector pair: the 10-second activation
# gate, <=30s-block coalescing, discontinuity/rate/UTC-offset-change baseline
# resets, and guarded-90% completion (movie/episode only). Deterministic via
# injected monotonic/wall/UTC-offset clocks — no system clock dependency.
# Persists through a real in-memory ActivityStore so every emitted fact is
# proven to pass the same validation/idempotency/projection path a live
# player would exercise. Needs Qt6::Sql for that reason, same as
# tst_activity_store; reuses the same ACTIVITY_FIXTURES_DIR definition even
# though this target does not load fixtures directly (kept for symmetry/
# possible future differential use, harmless if unused).
add_executable(tst_consumption_history
    auto/consumption_history/tst_consumption_history.cpp
    "${COLOSSEUM_NATIVE_DIR}/account/ActivityStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ActivityStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ActivityProjector.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ActivityProjector.h"
    "${COLOSSEUM_NATIVE_DIR}/account/HistoryStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/HistoryStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncPayloadFirewall.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncPayloadFirewall.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncOwnershipInventory.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncOwnershipInventory.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ConsumptionHistoryBridge.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ConsumptionHistoryBridge.h"
    "${COLOSSEUM_NATIVE_DIR}/ProgressStore.h")
target_include_directories(tst_consumption_history PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(tst_consumption_history PRIVATE Qt6::Core Qt6::Sql Qt6::Test)
set_target_properties(tst_consumption_history PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_consumption_history POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different "$<TARGET_FILE:Qt6::Test>" "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_consumption_history POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different "$<TARGET_FILE:Qt6::Sql>" "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_consumption_history POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different "$<TARGET_FILE:Qt6::Core>" "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_consumption_history POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E make_directory "${CMAKE_CURRENT_BINARY_DIR}/../sqldrivers"
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::QSQLiteDriverPlugin>"
            "${CMAKE_CURRENT_BINARY_DIR}/../sqldrivers/")
add_test(NAME colosseum.qttest.consumption_history COMMAND tst_consumption_history)
get_target_property(vinyl_music_activity_sources tst_consumption_history SOURCES)
list(REMOVE_ITEM vinyl_music_activity_sources auto/consumption_history/tst_consumption_history.cpp)
add_library(vinyl_test_activity_owners STATIC ${vinyl_music_activity_sources})
target_include_directories(vinyl_test_activity_owners PUBLIC "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(vinyl_test_activity_owners PUBLIC Qt6::Core Qt6::Sql)
set_target_properties(vinyl_test_activity_owners PROPERTIES AUTOMOC ON)
add_executable(tst_vinyl_music_actions auto/account/tst_vinyl_music_actions.cpp ${vinyl_music_activity_sources})
target_include_directories(tst_vinyl_music_actions PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(tst_vinyl_music_actions PRIVATE Qt6::Core Qt6::Sql Qt6::Test)
set_target_properties(tst_vinyl_music_actions PROPERTIES AUTOMOC ON RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.vinyl_music_actions COMMAND tst_vinyl_music_actions)
set_tests_properties(colosseum.qttest.vinyl_music_actions PROPERTIES LABELS "vinyl;activity;history;unit" TIMEOUT 60)
add_executable(vinyl_genius_contracts vinyl_genius_contracts.cpp
    "${COLOSSEUM_NATIVE_DIR}/vinyl/VinylGeniusService.cpp"
    "${COLOSSEUM_NATIVE_DIR}/vinyl/VinylGeniusService.h"
    "${COLOSSEUM_NATIVE_DIR}/vinyl/VinylProvider.h")
target_include_directories(vinyl_genius_contracts PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(vinyl_genius_contracts PRIVATE colosseum_vinyl_backend Qt6::Network Qt6::Test)
set_target_properties(vinyl_genius_contracts PROPERTIES AUTOMOC ON)
add_test(NAME colosseum.vinyl_genius_contracts COMMAND vinyl_genius_contracts)
set_tests_properties(colosseum.vinyl_genius_contracts PROPERTIES LABELS "vinyl;annotations;unit" TIMEOUT 60)

add_executable(vinyl_genius_live vinyl_genius_live.cpp
    "${COLOSSEUM_NATIVE_DIR}/vinyl/VinylGeniusService.cpp"
    "${COLOSSEUM_NATIVE_DIR}/vinyl/VinylGeniusService.h"
    "${COLOSSEUM_NATIVE_DIR}/vinyl/VinylLyricsService.cpp"
    "${COLOSSEUM_NATIVE_DIR}/vinyl/VinylLyricsService.h"
    "${COLOSSEUM_NATIVE_DIR}/vinyl/VinylProvider.h")
target_include_directories(vinyl_genius_live PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(vinyl_genius_live PRIVATE colosseum_vinyl_backend Qt6::Network)
set_target_properties(vinyl_genius_live PROPERTIES AUTOMOC ON)
if(MSVC)
    target_compile_options(vinyl_genius_live PRIVATE /utf-8)
    target_compile_options(vinyl_genius_contracts PRIVATE /utf-8)
endif()

add_executable(vinyl_lyrics_contracts vinyl_lyrics_contracts.cpp
    "${COLOSSEUM_NATIVE_DIR}/vinyl/VinylLyricsService.cpp"
    "${COLOSSEUM_NATIVE_DIR}/vinyl/VinylLyricsService.h")
target_include_directories(vinyl_lyrics_contracts PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(vinyl_lyrics_contracts PRIVATE colosseum_vinyl_backend Qt6::Test)
set_target_properties(vinyl_lyrics_contracts PROPERTIES AUTOMOC ON)
add_test(NAME colosseum.vinyl_lyrics_contracts COMMAND vinyl_lyrics_contracts)
set_tests_properties(colosseum.vinyl_lyrics_contracts PROPERTIES LABELS "vinyl;lyrics;unit" TIMEOUT 60)

add_executable(vinyl_timed_text_core_test "${COLOSSEUM_NATIVE_DIR}/vinyl/backend/bc1-timed-text-prototype/test_timed_text.cpp")
add_executable(vinyl_translation_test "${COLOSSEUM_NATIVE_DIR}/vinyl/backend/bc2-translation-prototype/test_translation.cpp")
add_executable(vinyl_annotation_meaning_test "${COLOSSEUM_NATIVE_DIR}/vinyl/backend/bc3-annotation-prototype/test_annotation_meaning.cpp")
foreach(content_test IN ITEMS vinyl_timed_text_core_test vinyl_translation_test vinyl_annotation_meaning_test)
    target_link_libraries(${content_test} PRIVATE colosseum_vinyl_backend Qt6::Core)
    add_test(NAME colosseum.${content_test} COMMAND ${content_test})
    set_tests_properties(colosseum.${content_test} PROPERTIES LABELS "vinyl;lyrics;contracts" TIMEOUT 60)
endforeach()

add_executable(vinyl_recommendation_history_test vinyl_recommendation_history_test.cpp
    "${COLOSSEUM_NATIVE_DIR}/vinyl/VinylRecommendationHistory.cpp")
target_include_directories(vinyl_recommendation_history_test PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(vinyl_recommendation_history_test PRIVATE colosseum_vinyl_backend vinyl_test_activity_owners Qt6::Test)
set_target_properties(vinyl_recommendation_history_test PROPERTIES AUTOMOC ON)
add_test(NAME colosseum.vinyl_recommendation_history COMMAND vinyl_recommendation_history_test)
set_tests_properties(colosseum.vinyl_recommendation_history PROPERTIES LABELS "vinyl;recommendations;history;unit" TIMEOUT 60)
set_tests_properties(colosseum.qttest.consumption_history PROPERTIES
    LABELS "unit;qttest;activity;history;profile"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 240)

add_executable(tst_activity_playback_tracker
    auto/activity/tst_activity_playback_tracker.cpp
    "${COLOSSEUM_NATIVE_DIR}/account/ActivityPlaybackTracker.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ActivityPlaybackTracker.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ActivityStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ActivityStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ActivityProjector.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ActivityProjector.h")
target_include_directories(tst_activity_playback_tracker PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_compile_definitions(tst_activity_playback_tracker PRIVATE
    ACTIVITY_FIXTURES_DIR="${CMAKE_CURRENT_SOURCE_DIR}/auto/activity/fixtures")
target_link_libraries(tst_activity_playback_tracker PRIVATE Qt6::Core Qt6::Sql Qt6::Test)
set_target_properties(tst_activity_playback_tracker PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_activity_playback_tracker POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Test>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_activity_playback_tracker POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Sql>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.activity_playback_tracker
         COMMAND tst_activity_playback_tracker)
set_tests_properties(colosseum.qttest.activity_playback_tracker PROPERTIES
    LABELS "unit;qttest"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)

# ── Account onboarding/recovery composition (Bundle 4B, Slices 9-10) ────
# Deterministic controller/presenter coverage. Clipboard writes use an in-memory
# test double; the production Windows implementation is compiled for link/API
# coverage but no system clipboard mutation is performed by these cases.
add_executable(tst_account_onboarding
    auto/account_onboarding/tst_account_onboarding.cpp
    support/account/AccountFixtureTransport.cpp
    support/account/AccountFixtureTransport.h
    support/account/MemoryAccountCredentialStore.h
    support/account/MemoryAccountOneTimeSecretSink.h
    support/account/MemoryAccountSensitiveClipboard.h
    "${COLOSSEUM_NATIVE_DIR}/account/AccountTransport.h"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountBootstrapStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountBootstrapStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountCredentialStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountDeviceIdentity.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountDeviceIdentity.h"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountClient.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountClient.h"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountOneTimeSecretSink.h"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountController.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountController.h"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountSensitiveClipboard.h"
    "${COLOSSEUM_NATIVE_DIR}/account/WindowsAccountSensitiveClipboard.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/WindowsAccountSensitiveClipboard.h"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountRecoveryKeyPresenter.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountRecoveryKeyPresenter.h")
target_include_directories(tst_account_onboarding PRIVATE
    "${COLOSSEUM_NATIVE_DIR}"
    "${CMAKE_CURRENT_SOURCE_DIR}/support/account")
target_link_libraries(tst_account_onboarding PRIVATE
    Qt6::Core
    Qt6::Gui
    Qt6::Network
    Qt6::Test)
if(WIN32)
    target_link_libraries(tst_account_onboarding PRIVATE User32)
endif()
set_target_properties(tst_account_onboarding PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_account_onboarding POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Test>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.account_onboarding
         COMMAND tst_account_onboarding)
set_tests_properties(colosseum.qttest.account_onboarding PROPERTIES
    LABELS "unit;qttest;windows"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)

# Account endpoint resolution is isolated from the larger onboarding fixture so
# a normal-launch persistence regression has one precise registered gate.
add_executable(tst_account_service_endpoint
    auto/account_service_endpoint/tst_account_service_endpoint.cpp
    "${COLOSSEUM_NATIVE_DIR}/account/AccountServiceEndpoint.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountServiceEndpoint.h")
target_include_directories(tst_account_service_endpoint PRIVATE
    "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(tst_account_service_endpoint PRIVATE
    Qt6::Core
    Qt6::Test)
set_target_properties(tst_account_service_endpoint PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_account_service_endpoint POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Test>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.account_service_endpoint
         COMMAND tst_account_service_endpoint)
set_tests_properties(colosseum.qttest.account_service_endpoint PROPERTIES
    LABELS "unit;qttest"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 30)


# ── No-account edition gate (1.1.9) — exists only in edition builds ────
# Proves the edition seams against the real classes: endpoint suppression
# (zero constructible account-service traffic), the accountFeaturesAvailable
# QML gate, and the prepareForQml local-only settlement with a counting
# transport. Standard builds never compile this target.
if(COLOSSEUM_NO_ACCOUNT_EDITION)
add_executable(tst_no_account_edition
    auto/no_account_edition/tst_no_account_edition.cpp
    support/account/MemoryAccountCredentialStore.h
    support/account/MemoryAccountOneTimeSecretSink.h
    "${COLOSSEUM_NATIVE_DIR}/account/AccountTransport.h"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountBootstrapStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountBootstrapStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountCredentialStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountDeviceIdentity.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountDeviceIdentity.h"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountClient.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountClient.h"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountOneTimeSecretSink.h"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountController.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountController.h"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountProfileCoordinator.h"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountSensitiveClipboard.h"
    "${COLOSSEUM_NATIVE_DIR}/account/WindowsAccountSensitiveClipboard.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/WindowsAccountSensitiveClipboard.h"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountServiceEndpoint.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountServiceEndpoint.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePaths.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePaths.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncAdapter.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncAdapterRegistry.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncAdapterRegistry.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncOwnershipInventory.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncOwnershipInventory.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncPayloadFirewall.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncPayloadFirewall.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncProtocol.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncProtocol.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncHybridClock.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncHybridClock.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncStateStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncStateStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncEngine.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncEngine.h")
target_compile_definitions(tst_no_account_edition PRIVATE
    COLOSSEUM_NO_ACCOUNT_EDITION=1)
target_include_directories(tst_no_account_edition PRIVATE
    "${COLOSSEUM_NATIVE_DIR}"
    "${CMAKE_CURRENT_SOURCE_DIR}/support/account")
target_link_libraries(tst_no_account_edition PRIVATE
    Qt6::Core
    Qt6::Gui
    Qt6::Network
    Qt6::Sql
    Qt6::Test)
if(WIN32)
    target_link_libraries(tst_no_account_edition PRIVATE User32)
endif()
set_target_properties(tst_no_account_edition PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_no_account_edition POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Test>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_no_account_edition POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Sql>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_no_account_edition POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E make_directory
            "${CMAKE_CURRENT_BINARY_DIR}/../sqldrivers"
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::QSQLiteDriverPlugin>"
            "${CMAKE_CURRENT_BINARY_DIR}/../sqldrivers/")
add_test(NAME colosseum.qttest.no_account_edition
         COMMAND tst_no_account_edition)
set_tests_properties(colosseum.qttest.no_account_edition PROPERTIES
    LABELS "unit;qttest;windows"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)
endif()


# Real-runtime startup proof for the no-account edition (1.1.9 review
# finding 4): the REAL AccountRuntime/ProfileStoreRuntime/coordinator chain
# through prepareForQml() across fresh, populated, remembered-credential,
# pending-deletion and storage-failure startups, with a loopback listener
# proving zero account-service requests. Same source closure as the
# attachment runtime test; edition builds only.
if(COLOSSEUM_NO_ACCOUNT_EDITION)
add_executable(tst_no_account_runtime
    auto/no_account_edition/tst_no_account_runtime.cpp
    "${COLOSSEUM_NATIVE_DIR}/account/AccountTransport.h"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountAttachmentCoordinator.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountAttachmentCoordinator.h"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountAttachmentReceipt.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountAttachmentReceipt.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncProtocol.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncProtocol.h"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountBootstrapStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountBootstrapStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountClient.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountClient.h"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountController.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountController.h"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountDeviceIdentity.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountDeviceIdentity.h"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountHttpTransport.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountHttpTransport.h"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountLifecycleCoordinator.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountLifecycleCoordinator.h"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountProfileCoordinator.h"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountRecoveryKeyPresenter.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountRecoveryKeyPresenter.h"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountRuntime.cpp"
    ${COLOSSEUM_THEATRE_ACCOUNT_SOURCES}
    "${COLOSSEUM_NATIVE_DIR}/account/AccountRuntime.h"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountServiceEndpoint.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountServiceEndpoint.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ActivityProjector.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ActivityProjector.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ActivityStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ActivityStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ActivitySyncAdapter.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ActivitySyncAdapter.h"
    "${COLOSSEUM_NATIVE_DIR}/account/CollectionSyncAdapter.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/CollectionSyncAdapter.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ConsumptionHistoryBridge.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ConsumptionHistoryBridge.h"
    "${COLOSSEUM_NATIVE_DIR}/account/CoreStateSyncProjection.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/CoreStateSyncProjection.h"
    "${COLOSSEUM_NATIVE_DIR}/account/DownloadIntentStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/DownloadIntentStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/DownloadIntentSyncAdapter.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/DownloadIntentSyncAdapter.h"
    "${COLOSSEUM_NATIVE_DIR}/account/FirstAccountProfileCoordinator.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/FirstAccountProfileCoordinator.h"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountAttachmentReceipt.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountAttachmentReceipt.h"
    "${COLOSSEUM_NATIVE_DIR}/account/HistoryStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/HistoryStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/HistorySyncAdapter.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/HistorySyncAdapter.h"
    "${COLOSSEUM_NATIVE_DIR}/account/LegacyPersonalStateStorage.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/LegacyPersonalStateStorage.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfileAdoption.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfileAdoption.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfileContext.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfileContext.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePaths.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePaths.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePreferencesStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePreferencesStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsConversionMap.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsConversionMap.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePreferencesSyncAdapter.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePreferencesSyncAdapter.h"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsDelivery.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsDelivery.h"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsDeliveryOutbox.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsDeliveryOutbox.h"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsDeliveryReceiptStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsDeliveryReceiptStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsDeliveryTypes.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsDeliveryTypes.h"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsProviderMappingStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsProviderMappingStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsSyncAdapter.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsSyncAdapter.h"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsConversionSyncAdapter.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsConversionSyncAdapter.h"
    "${COLOSSEUM_NATIVE_DIR}/account/StremioLinkSyncAdapter.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/StremioLinkSyncAdapter.h"
    "${COLOSSEUM_NATIVE_DIR}/stremio/StremioCodec.cpp"
    "${COLOSSEUM_NATIVE_DIR}/stremio/StremioCodec.h"
    "${COLOSSEUM_NATIVE_DIR}/stremio/StremioTheatreImporter.cpp"
    "${COLOSSEUM_NATIVE_DIR}/stremio/StremioTheatreImporter.h"
    "${COLOSSEUM_NATIVE_DIR}/third_party/miniz/miniz.c"
    "${COLOSSEUM_NATIVE_DIR}/stremio/StremioState.cpp"
    "${COLOSSEUM_NATIVE_DIR}/stremio/StremioState.h"
    "${COLOSSEUM_NATIVE_DIR}/stremio/StremioSync.cpp"
    "${COLOSSEUM_NATIVE_DIR}/stremio/StremioSync.h"
    "${COLOSSEUM_NATIVE_DIR}/NamedCollectionsStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/NamedCollectionsStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfileStoreRuntime.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfileStoreRuntime.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ProgressSyncAdapter.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProgressSyncAdapter.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SharedPcProfileCoordinator.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SharedPcProfileCoordinator.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncAdapter.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncAdapterRegistry.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncAdapterRegistry.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncEngine.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncEngine.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncHybridClock.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncHybridClock.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncOwnershipInventory.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncOwnershipInventory.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncPayloadFirewall.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncPayloadFirewall.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncProtocol.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncProtocol.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncStateStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncStateStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/WindowsAccountCredentialStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/WindowsAccountSensitiveClipboard.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/WindowsAccountSensitiveClipboard.h"
    "${COLOSSEUM_NATIVE_DIR}/account/WatchStateSyncAdapter.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/WatchStateSyncAdapter.h"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerCredentialVault.cpp"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerCredentialVault.h"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerHistoryEvidenceStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerHistoryEvidenceStore.h"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerLifecycleCoordinator.cpp"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerLifecycleCoordinator.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/ExtensionsStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/ExtensionsStore.h"
    "${COLOSSEUM_NATIVE_DIR}/CollectionStore.h"
    "${COLOSSEUM_NATIVE_DIR}/ProgressStore.h"
    "${COLOSSEUM_NATIVE_DIR}/SearchHistoryStore.h"
    "${COLOSSEUM_NATIVE_DIR}/AudioPairingStore.h")
target_include_directories(tst_no_account_runtime PRIVATE
    "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(tst_no_account_runtime PRIVATE
    Qt6::Core
    Qt6::Gui
    Qt6::Network
    Qt6::Qml
    Qt6::Sql
    Qt6::Test)
if(WIN32)
    target_link_libraries(tst_no_account_runtime PRIVATE
        Advapi32
        User32)
endif()
set_target_properties(tst_no_account_runtime PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_no_account_runtime POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Test>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_no_account_runtime POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Sql>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_no_account_runtime POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Gui>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")

target_compile_definitions(tst_no_account_runtime PRIVATE
    COLOSSEUM_NO_ACCOUNT_EDITION=1)
add_test(NAME colosseum.qttest.no_account_runtime
         COMMAND tst_no_account_runtime)
set_tests_properties(colosseum.qttest.no_account_runtime PROPERTIES
    LABELS "unit;qttest;windows;edition"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1;QT_QPA_PLATFORM=offscreen"
    TIMEOUT 240)
endif()


# ── First-account local-state adoption (Bundle 4B, Slice 11A) ─────────
add_executable(tst_account_adoption
    auto/account_adoption/tst_account_adoption.cpp
    "${COLOSSEUM_NATIVE_DIR}/account/AccountProfileCoordinator.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePaths.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePaths.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfileContext.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfileContext.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfileAdoption.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfileAdoption.h"
    "${COLOSSEUM_NATIVE_DIR}/account/LegacyPersonalStateStorage.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/LegacyPersonalStateStorage.h"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePreferencesStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePreferencesStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsConversionMap.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsConversionMap.h"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsDelivery.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsDelivery.h"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsDeliveryOutbox.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsDeliveryOutbox.h"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsDeliveryReceiptStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsDeliveryReceiptStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsDeliveryTypes.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsDeliveryTypes.h"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsProviderMappingStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsProviderMappingStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/HistoryStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/HistoryStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncOwnershipInventory.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncOwnershipInventory.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncPayloadFirewall.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncPayloadFirewall.h"
    "${COLOSSEUM_NATIVE_DIR}/NamedCollectionsStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/NamedCollectionsStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfileStoreRuntime.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ConsumptionHistoryBridge.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfileStoreRuntime.h"
    "${COLOSSEUM_NATIVE_DIR}/account/FirstAccountProfileCoordinator.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/FirstAccountProfileCoordinator.h"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountAttachmentReceipt.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountAttachmentReceipt.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncProtocol.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncProtocol.h"
    # Slice D4: ProfileStoreRuntime/FirstAccountProfileCoordinator now own an
    # ActivityStore (CPP-PORT-CONTRACT §2/§17) — needs Qt6::Sql below too.
    "${COLOSSEUM_NATIVE_DIR}/account/ActivityStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ActivityStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ActivityProjector.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ActivityProjector.h"
    "${COLOSSEUM_NATIVE_DIR}/ProgressStore.h"
    "${COLOSSEUM_NATIVE_DIR}/CollectionStore.h"
    "${COLOSSEUM_NATIVE_DIR}/SearchHistoryStore.h"
    "${COLOSSEUM_NATIVE_DIR}/AudioPairingStore.h")
target_include_directories(tst_account_adoption PRIVATE
    "${COLOSSEUM_NATIVE_DIR}")
target_sources(tst_account_adoption PRIVATE
    "${COLOSSEUM_NATIVE_DIR}/account/SyncStateStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncStateStore.h"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerCredentialVault.cpp"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerCredentialVault.h"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerHistoryEvidenceStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerHistoryEvidenceStore.h"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerImportStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerImportStore.h"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerLifecycleCoordinator.cpp"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerLifecycleCoordinator.h")
target_link_libraries(tst_account_adoption PRIVATE
    Qt6::Core
    Qt6::Gui
    Qt6::Qml
    Qt6::Sql
    Qt6::Test)
if(WIN32)
    target_link_libraries(tst_account_adoption PRIVATE advapi32)
endif()
set_target_properties(tst_account_adoption PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_account_adoption POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Test>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_account_adoption POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Sql>"
            "$<TARGET_FILE:Qt6::Gui>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.account_adoption
         COMMAND tst_account_adoption)
set_tests_properties(colosseum.qttest.account_adoption PROPERTIES
    LABELS "unit;qttest;profile"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)

# ── Cloud attachment coordinator (F03 red-first journey) ────────────────
# Keep the draft end-to-end fixture enabled before production implementation:
# its first run is the required red receipt for receipt -> attached sync ->
# canonical absorption -> source retirement.
add_executable(tst_account_attachment_coordinator
    auto/account_attachment_coordinator/tst_account_attachment_coordinator.cpp
    "${COLOSSEUM_NATIVE_DIR}/account/AccountAttachmentCoordinator.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountAttachmentCoordinator.h"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountAttachmentReceipt.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountAttachmentReceipt.h"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountTransport.h"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountClient.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountClient.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePaths.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePaths.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncAdapter.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncAdapterRegistry.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncAdapterRegistry.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncOwnershipInventory.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncOwnershipInventory.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncPayloadFirewall.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncPayloadFirewall.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncProtocol.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncProtocol.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncHybridClock.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncHybridClock.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncStateStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncStateStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncEngine.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncEngine.h")
target_compile_definitions(tst_account_attachment_coordinator PRIVATE
    COLOSSEUM_ACCOUNT_RECEIPT_TESTING)
target_include_directories(tst_account_attachment_coordinator PRIVATE
    "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(tst_account_attachment_coordinator PRIVATE
    Qt6::Core
    Qt6::Sql
    Qt6::Test)
set_target_properties(tst_account_attachment_coordinator PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_account_attachment_coordinator POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Test>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_account_attachment_coordinator POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Sql>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_account_attachment_coordinator POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E make_directory
            "${CMAKE_CURRENT_BINARY_DIR}/../sqldrivers"
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::QSQLiteDriverPlugin>"
            "${CMAKE_CURRENT_BINARY_DIR}/../sqldrivers/")
add_test(NAME colosseum.qttest.account_attachment_coordinator
         COMMAND tst_account_attachment_coordinator)
set_tests_properties(colosseum.qttest.account_attachment_coordinator PROPERTIES
    LABELS "unit;qttest;sync;attachment;f03"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 240)


# ── Shared-PC profile sealing / isolation (Bundle 4B, Slice 11B) ─────
add_executable(tst_account_shared_pc
    auto/account_shared_pc/tst_account_shared_pc.cpp
    "${COLOSSEUM_NATIVE_DIR}/account/AccountProfileCoordinator.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePaths.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePaths.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfileContext.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfileContext.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfileAdoption.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfileAdoption.h"
    "${COLOSSEUM_NATIVE_DIR}/account/LegacyPersonalStateStorage.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/LegacyPersonalStateStorage.h"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePreferencesStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePreferencesStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsConversionMap.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsConversionMap.h"
    "${COLOSSEUM_NATIVE_DIR}/account/HistoryStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/HistoryStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncOwnershipInventory.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncOwnershipInventory.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncPayloadFirewall.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncPayloadFirewall.h"
    "${COLOSSEUM_NATIVE_DIR}/NamedCollectionsStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/NamedCollectionsStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfileStoreRuntime.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ConsumptionHistoryBridge.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfileStoreRuntime.h"
    "${COLOSSEUM_NATIVE_DIR}/account/FirstAccountProfileCoordinator.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/FirstAccountProfileCoordinator.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SharedPcProfileCoordinator.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SharedPcProfileCoordinator.h"
    # Slice D4: ProfileStoreRuntime/FirstAccountProfileCoordinator now own an
    # ActivityStore (CPP-PORT-CONTRACT §2/§17) — needs Qt6::Sql below too.
    "${COLOSSEUM_NATIVE_DIR}/account/ActivityStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ActivityStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ActivityProjector.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ActivityProjector.h"
    "${COLOSSEUM_NATIVE_DIR}/ProgressStore.h"
    "${COLOSSEUM_NATIVE_DIR}/CollectionStore.h"
    "${COLOSSEUM_NATIVE_DIR}/SearchHistoryStore.h"
    "${COLOSSEUM_NATIVE_DIR}/AudioPairingStore.h")
target_include_directories(tst_account_shared_pc PRIVATE
    "${COLOSSEUM_NATIVE_DIR}")
target_sources(tst_account_shared_pc PRIVATE
    "${COLOSSEUM_NATIVE_DIR}/account/AccountAttachmentReceipt.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountAttachmentReceipt.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncProtocol.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncProtocol.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncStateStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncStateStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsDelivery.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsDelivery.h"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsDeliveryOutbox.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsDeliveryOutbox.h"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsDeliveryReceiptStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsDeliveryReceiptStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsDeliveryTypes.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsDeliveryTypes.h"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsProviderMappingStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsProviderMappingStore.h")
target_link_libraries(tst_account_shared_pc PRIVATE
    Qt6::Core
    Qt6::Gui
    Qt6::Qml
    Qt6::Sql
    Qt6::Test)
set_target_properties(tst_account_shared_pc PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_account_shared_pc POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Test>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_account_shared_pc POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Sql>"
            "$<TARGET_FILE:Qt6::Gui>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_account_shared_pc POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Qml>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_account_shared_pc POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Network>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.account_shared_pc
         COMMAND tst_account_shared_pc)
set_tests_properties(colosseum.qttest.account_shared_pc PROPERTIES
    LABELS "unit;qttest;profile;shared-pc"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)

# ── Profile activity isolation (Slice D4, activity-engine port) ─────────────
# Proves ActivityStore joins ProfileStoreRuntime::StoreSet exactly like the
# other personal stores (CPP-PORT-CONTRACT §2/§17): a profile switch
# clears/rebinds the `ProfileActivity` QML context property in the same
# transaction as Progress/ProfileHistory, the previous profile's
# ActivityStore is destroyed (QPointer-proved, same pattern
# tst_account_shared_pc.cpp already uses for SearchHistoryStore), and no
# activity fact ever leaks across a profile switch. Same dependency graph as
# tst_account_shared_pc (SharedPcProfileCoordinator drives the switches) plus
# ActivityStore/ActivityProjector — a separate target rather than folding
# into tst_store_isolation.cpp, which guards a narrower, already-documented
# registry-vs-tagged-file contract with a much lighter (header-only) link set.
add_executable(tst_profile_activity_isolation
    auto/store_isolation/tst_profile_activity_isolation.cpp
    "${COLOSSEUM_NATIVE_DIR}/account/AccountProfileCoordinator.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePaths.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePaths.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfileContext.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfileContext.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfileAdoption.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfileAdoption.h"
    "${COLOSSEUM_NATIVE_DIR}/account/LegacyPersonalStateStorage.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/LegacyPersonalStateStorage.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePreferencesStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePreferencesStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsConversionMap.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsConversionMap.h"
    "${COLOSSEUM_NATIVE_DIR}/account/HistoryStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/HistoryStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncOwnershipInventory.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncOwnershipInventory.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncPayloadFirewall.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncPayloadFirewall.h"
    "${COLOSSEUM_NATIVE_DIR}/NamedCollectionsStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/NamedCollectionsStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfileStoreRuntime.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ConsumptionHistoryBridge.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfileStoreRuntime.h"
    "${COLOSSEUM_NATIVE_DIR}/account/FirstAccountProfileCoordinator.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/FirstAccountProfileCoordinator.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SharedPcProfileCoordinator.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SharedPcProfileCoordinator.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ActivityStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ActivityStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ActivityProjector.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ActivityProjector.h"
    "${COLOSSEUM_NATIVE_DIR}/ProgressStore.h"
    "${COLOSSEUM_NATIVE_DIR}/CollectionStore.h"
    "${COLOSSEUM_NATIVE_DIR}/SearchHistoryStore.h"
    "${COLOSSEUM_NATIVE_DIR}/AudioPairingStore.h")
target_include_directories(tst_profile_activity_isolation PRIVATE
    "${COLOSSEUM_NATIVE_DIR}")
target_sources(tst_profile_activity_isolation PRIVATE
    "${COLOSSEUM_NATIVE_DIR}/account/AccountAttachmentReceipt.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountAttachmentReceipt.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncProtocol.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncProtocol.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncStateStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncStateStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsDelivery.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsDelivery.h"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsDeliveryOutbox.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsDeliveryOutbox.h"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsDeliveryReceiptStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsDeliveryReceiptStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsDeliveryTypes.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsDeliveryTypes.h"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsProviderMappingStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsProviderMappingStore.h")
target_link_libraries(tst_profile_activity_isolation PRIVATE
    Qt6::Core
    Qt6::Gui
    Qt6::Qml
    Qt6::Sql
    Qt6::Test)
set_target_properties(tst_profile_activity_isolation PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_profile_activity_isolation POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Test>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_profile_activity_isolation POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Sql>"
            "$<TARGET_FILE:Qt6::Gui>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.profile_activity_isolation
         COMMAND tst_profile_activity_isolation)
set_tests_properties(colosseum.qttest.profile_activity_isolation PROPERTIES
    LABELS "unit;qttest;profile;activity"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)


# Arc 49 Slice 1: canonical Ratings & Reviews owner
add_executable(tst_ratings_reviews_store
    auto/ratings_reviews_store/tst_ratings_reviews_store.cpp
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsStore.h")
target_include_directories(tst_ratings_reviews_store PRIVATE
    "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(tst_ratings_reviews_store PRIVATE
    Qt6::Core
    Qt6::Test)
set_target_properties(tst_ratings_reviews_store PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_ratings_reviews_store POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Test>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.ratings_reviews_store
         COMMAND tst_ratings_reviews_store)
set_tests_properties(colosseum.qttest.ratings_reviews_store PROPERTIES
    LABELS "unit;qttest;ratings-reviews;profile"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)

# Arc 49 Slice 3 RED owner: conversion map contract.
add_executable(tst_ratings_reviews_conversion
    auto/ratings_reviews_conversion/tst_ratings_reviews_conversion.cpp
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsConversionMap.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsConversionMap.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePreferencesStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePreferencesStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsConversionSyncAdapter.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsConversionSyncAdapter.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncAdapter.h")
target_include_directories(tst_ratings_reviews_conversion PRIVATE
    "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(tst_ratings_reviews_conversion PRIVATE
    Qt6::Core
    Qt6::Test)
set_target_properties(tst_ratings_reviews_conversion PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_ratings_reviews_conversion POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Test>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.ratings_reviews_conversion
         COMMAND tst_ratings_reviews_conversion)
set_tests_properties(colosseum.qttest.ratings_reviews_conversion PROPERTIES
    LABELS "unit;qttest;ratings-reviews;conversion;profile"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)

# Arc 49 Slice 4: title identity, thin controller, provider-read projection.
add_executable(tst_ratings_reviews_journey
    auto/ratings_reviews_journey/tst_ratings_reviews_journey.cpp
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsController.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsController.h"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsDelivery.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsDelivery.h"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsDeliveryOutbox.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsDeliveryOutbox.h"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsDeliveryReceiptStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsDeliveryReceiptStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsDeliveryTypes.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsDeliveryTypes.h"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsProviderMappingStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsProviderMappingStore.h"
    "${COLOSSEUM_NATIVE_DIR}/NamedCollectionsStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/NamedCollectionsStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfileStoreRuntime.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfileStoreRuntime.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePaths.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePaths.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfileContext.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfileContext.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfileAdoption.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfileAdoption.h"
    "${COLOSSEUM_NATIVE_DIR}/account/LegacyPersonalStateStorage.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/LegacyPersonalStateStorage.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePreferencesStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePreferencesStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsConversionMap.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsConversionMap.h"
    "${COLOSSEUM_NATIVE_DIR}/account/HistoryStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/HistoryStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncPayloadFirewall.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncPayloadFirewall.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncOwnershipInventory.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncOwnershipInventory.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ActivityStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ActivityStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ActivityProjector.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ActivityProjector.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ConsumptionHistoryBridge.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/ColosseumTitleIdentityRegistry.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/ColosseumTitleIdentityRegistry.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/RatingsReviewsProviderReadProjection.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/RatingsReviewsProviderReadProjection.h"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerProgressImportOwner.cpp"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerProgressImportOwner.h"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerHistoryEvidenceStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerHistoryEvidenceStore.h"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerCredentialVault.cpp"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerCredentialVault.h"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerLifecycleCoordinator.cpp"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerLifecycleCoordinator.h"
    "${COLOSSEUM_NATIVE_DIR}/ProgressStore.h"
    "${COLOSSEUM_NATIVE_DIR}/CollectionStore.h"
    "${COLOSSEUM_NATIVE_DIR}/SearchHistoryStore.h"
    "${COLOSSEUM_NATIVE_DIR}/AudioPairingStore.h"
    fixtures/ratings_reviews/ratings_reviews_test_resources.qrc)
target_include_directories(tst_ratings_reviews_journey PRIVATE
    "${COLOSSEUM_NATIVE_DIR}")
target_compile_definitions(tst_ratings_reviews_journey PRIVATE
    COLOSSEUM_RATINGS_REVIEWS_TESTING=1
    RR_IDENTITY_FILE=\"${CMAKE_CURRENT_SOURCE_DIR}/../data/title-identities-v1.json\")
target_link_libraries(tst_ratings_reviews_journey PRIVATE
    Qt6::Core Qt6::Gui Qt6::Qml Qt6::Sql Qt6::Test)
if(WIN32)
    target_link_libraries(tst_ratings_reviews_journey PRIVATE advapi32)
endif()
set_target_properties(tst_ratings_reviews_journey PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.ratings_reviews_journey
         COMMAND tst_ratings_reviews_journey)
set_tests_properties(colosseum.qttest.ratings_reviews_journey PROPERTIES
    LABELS "unit;qttest;ratings-reviews;journey;profile"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)

# Arc 49 Slice 5: durable Ratings & Reviews delivery core.
add_executable(tst_ratings_reviews_delivery
    auto/ratings_reviews_delivery/tst_ratings_reviews_delivery.cpp
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePreferencesStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePreferencesStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsConversionMap.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsConversionMap.h"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsDelivery.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsDelivery.h"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsDeliveryOutbox.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsDeliveryOutbox.h"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsDeliveryReceiptStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsDeliveryReceiptStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsDeliveryTypes.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsDeliveryTypes.h"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsProviderMappingStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsProviderMappingStore.h")
target_include_directories(tst_ratings_reviews_delivery PRIVATE
    "${COLOSSEUM_NATIVE_DIR}")
target_compile_definitions(tst_ratings_reviews_delivery PRIVATE
    COLOSSEUM_RATINGS_REVIEWS_TESTING=1)
target_link_libraries(tst_ratings_reviews_delivery PRIVATE
    Qt6::Core
    Qt6::Test)
set_target_properties(tst_ratings_reviews_delivery PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_ratings_reviews_delivery POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Test>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.ratings_reviews_delivery
         COMMAND tst_ratings_reviews_delivery)
set_tests_properties(colosseum.qttest.ratings_reviews_delivery PROPERTIES
    LABELS "unit;qttest;ratings-reviews;delivery;profile"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)

# ── Sync ownership inventory + exclusion firewall (Bundle 8C, Slice 12A) ──
add_executable(tst_sync_inventory
    auto/sync_inventory/tst_sync_inventory.cpp
    "${COLOSSEUM_NATIVE_DIR}/account/SyncOwnershipInventory.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncOwnershipInventory.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncPayloadFirewall.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncPayloadFirewall.h")
target_include_directories(tst_sync_inventory PRIVATE
    "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(tst_sync_inventory PRIVATE
    Qt6::Core
    Qt6::Test)
set_target_properties(tst_sync_inventory PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_sync_inventory POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Test>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.sync_inventory
         COMMAND tst_sync_inventory)
set_tests_properties(colosseum.qttest.sync_inventory PROPERTIES
    LABELS "unit;qttest;sync-contract"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)


# ── Portable download intent (device-local bytes, cross-device re-download) ──
add_executable(tst_download_intent
    auto/download_intent/tst_download_intent.cpp
    "${COLOSSEUM_NATIVE_DIR}/account/AccountTransport.h"
    "${COLOSSEUM_NATIVE_DIR}/account/DownloadIntentStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/DownloadIntentStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/DownloadIntentSyncAdapter.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/DownloadIntentSyncAdapter.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncAdapter.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePaths.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePaths.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncOwnershipInventory.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncOwnershipInventory.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncPayloadFirewall.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncPayloadFirewall.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncProtocol.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncProtocol.h"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountClient.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountClient.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncAdapterRegistry.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncAdapterRegistry.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncHybridClock.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncHybridClock.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncStateStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncStateStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncEngine.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncEngine.h")
target_include_directories(tst_download_intent PRIVATE
    "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(tst_download_intent PRIVATE
    Qt6::Core
    Qt6::Test)
set_target_properties(tst_download_intent PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.download_intent
         COMMAND tst_download_intent)
set_tests_properties(colosseum.qttest.download_intent PROPERTIES
    LABELS "unit;qttest;sync;downloads"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)


# ── Sync adapter contract + typed registry (Bundle 8C, Slice 12B) ────
add_executable(tst_sync_adapter_registry
    auto/sync_adapter_registry/tst_sync_adapter_registry.cpp
    "${COLOSSEUM_NATIVE_DIR}/account/SyncAdapter.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncAdapterRegistry.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncAdapterRegistry.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncOwnershipInventory.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncOwnershipInventory.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncPayloadFirewall.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncPayloadFirewall.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncProtocol.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncProtocol.h")
target_include_directories(tst_sync_adapter_registry PRIVATE
    "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(tst_sync_adapter_registry PRIVATE
    Qt6::Core
    Qt6::Test)
set_target_properties(tst_sync_adapter_registry PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_sync_adapter_registry POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Test>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.sync_adapter_registry
         COMMAND tst_sync_adapter_registry)
set_tests_properties(colosseum.qttest.sync_adapter_registry PROPERTIES
    LABELS "unit;qttest;sync-contract"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)


# ── Sync service wire protocol/client contract (Bundle 8C) ──────────
add_executable(tst_sync_protocol
    auto/sync_protocol/tst_sync_protocol.cpp
    "${COLOSSEUM_NATIVE_DIR}/account/AccountTransport.h"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountClient.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountClient.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncProtocol.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncProtocol.h")
target_include_directories(tst_sync_protocol PRIVATE
    "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(tst_sync_protocol PRIVATE
    Qt6::Core
    Qt6::Test)
set_target_properties(tst_sync_protocol PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_sync_protocol POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Test>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.sync_protocol
         COMMAND tst_sync_protocol)
set_tests_properties(colosseum.qttest.sync_protocol PROPERTIES
    LABELS "unit;qttest;sync-contract;wire"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)


# ── Bundle 8C AccountController sync lifecycle dependencies ──────────
target_sources(tst_account_onboarding PRIVATE
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePaths.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePaths.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncAdapter.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncAdapterRegistry.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncAdapterRegistry.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncOwnershipInventory.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncOwnershipInventory.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncPayloadFirewall.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncPayloadFirewall.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncProtocol.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncProtocol.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncHybridClock.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncHybridClock.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncStateStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncStateStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncEngine.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncEngine.h")

# ── Bundle 8C: AccountController links the sync engine (same dependency the
#    cumulative patch adds to tst_account_onboarding; the identity target
#    compiles AccountController.cpp too and needs the identical source set). ──
target_sources(tst_account_identity PRIVATE
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePaths.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePaths.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncAdapter.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncAdapterRegistry.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncAdapterRegistry.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncOwnershipInventory.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncOwnershipInventory.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncPayloadFirewall.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncPayloadFirewall.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncProtocol.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncProtocol.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncHybridClock.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncHybridClock.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncStateStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncStateStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncEngine.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncEngine.h")

# ── Generic offline SyncEngine / convergence (Bundle 8C, Slice 13) ──
add_executable(tst_sync_engine
    auto/sync_engine/tst_sync_engine.cpp
    "${COLOSSEUM_NATIVE_DIR}/account/AccountTransport.h"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountClient.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountClient.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ActivityProjector.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ActivityProjector.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ActivityStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ActivityStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ActivitySyncAdapter.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ActivitySyncAdapter.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePaths.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePaths.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncAdapter.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncAdapterRegistry.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncAdapterRegistry.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncOwnershipInventory.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncOwnershipInventory.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncPayloadFirewall.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncPayloadFirewall.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncProtocol.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncProtocol.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncHybridClock.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncHybridClock.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncStateStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncStateStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncEngine.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncEngine.h")
target_include_directories(tst_sync_engine PRIVATE
    "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(tst_sync_engine PRIVATE
    Qt6::Core
    Qt6::Sql
    Qt6::Test)
set_target_properties(tst_sync_engine PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_sync_engine POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Test>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_sync_engine POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Sql>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_sync_engine POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E make_directory
            "${CMAKE_CURRENT_BINARY_DIR}/../sqldrivers"
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::QSQLiteDriverPlugin>"
            "${CMAKE_CURRENT_BINARY_DIR}/../sqldrivers/")
add_test(NAME colosseum.qttest.sync_engine
         COMMAND tst_sync_engine)
set_tests_properties(colosseum.qttest.sync_engine PROPERTIES
    LABELS "unit;qttest;sync;convergence"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 180)

add_executable(tst_ratings_reviews_sync
    auto/ratings_reviews_sync/tst_ratings_reviews_sync.cpp
    "${COLOSSEUM_NATIVE_DIR}/account/AccountTransport.h"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountClient.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountClient.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePaths.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePaths.h"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsSyncAdapter.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsSyncAdapter.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncAdapter.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncAdapterRegistry.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncAdapterRegistry.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncOwnershipInventory.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncOwnershipInventory.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncPayloadFirewall.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncPayloadFirewall.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncProtocol.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncProtocol.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncHybridClock.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncHybridClock.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncStateStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncStateStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncEngine.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncEngine.h")
target_include_directories(tst_ratings_reviews_sync PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(tst_ratings_reviews_sync PRIVATE Qt6::Core Qt6::Sql Qt6::Test)
set_target_properties(tst_ratings_reviews_sync PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_ratings_reviews_sync POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Test>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_ratings_reviews_sync POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Sql>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_ratings_reviews_sync POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E make_directory
            "${CMAKE_CURRENT_BINARY_DIR}/../sqldrivers"
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::QSQLiteDriverPlugin>"
            "${CMAKE_CURRENT_BINARY_DIR}/../sqldrivers/")
add_test(NAME colosseum.qttest.ratings_reviews_sync
         COMMAND tst_ratings_reviews_sync)
set_tests_properties(colosseum.qttest.ratings_reviews_sync PROPERTIES
    LABELS "unit;qttest;sync;ratings-reviews"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 180)

# ── First production domain adapters: Collection + Continue/Progress
#    (Bundle 8C, Slice 14A) ───────────────────────────────────────────
add_executable(tst_core_sync_adapters
    auto/core_sync_adapters/tst_core_sync_adapters.cpp
    "${COLOSSEUM_NATIVE_DIR}/CollectionStore.h"
    "${COLOSSEUM_NATIVE_DIR}/ProgressStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountTransport.h"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountClient.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountClient.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePaths.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePaths.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePreferencesStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePreferencesStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsConversionMap.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsConversionMap.h"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsConversionSyncAdapter.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsConversionSyncAdapter.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncOwnershipInventory.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncOwnershipInventory.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncPayloadFirewall.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncPayloadFirewall.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncProtocol.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncProtocol.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncAdapter.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncAdapterRegistry.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncAdapterRegistry.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncHybridClock.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncHybridClock.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncStateStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncStateStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncEngine.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncEngine.h"
    "${COLOSSEUM_NATIVE_DIR}/account/CoreStateSyncProjection.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/CoreStateSyncProjection.h"
    "${COLOSSEUM_NATIVE_DIR}/account/HistoryStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/HistoryStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/CollectionSyncAdapter.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/CollectionSyncAdapter.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ProgressSyncAdapter.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProgressSyncAdapter.h"
    "${COLOSSEUM_NATIVE_DIR}/account/WatchStateSyncAdapter.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/WatchStateSyncAdapter.h"
    "${COLOSSEUM_NATIVE_DIR}/stremio/StremioCodec.cpp"
    "${COLOSSEUM_NATIVE_DIR}/stremio/StremioCodec.h"
    "${COLOSSEUM_NATIVE_DIR}/stremio/StremioTheatreImporter.cpp"
    "${COLOSSEUM_NATIVE_DIR}/stremio/StremioTheatreImporter.h"
    "${COLOSSEUM_NATIVE_DIR}/stremio/StremioState.cpp"
    "${COLOSSEUM_NATIVE_DIR}/stremio/StremioState.h"
    "${COLOSSEUM_NATIVE_DIR}/stremio/StremioSync.cpp"
    "${COLOSSEUM_NATIVE_DIR}/stremio/StremioSync.h"
    "${COLOSSEUM_NATIVE_DIR}/third_party/miniz/miniz.c")
target_include_directories(tst_core_sync_adapters PRIVATE
    "${COLOSSEUM_NATIVE_DIR}")
target_compile_definitions(tst_core_sync_adapters PRIVATE
    COLOSSEUM_PROGRESS_STORE_TESTING=1)
target_link_libraries(tst_core_sync_adapters PRIVATE
    Qt6::Core
    Qt6::Gui
    Qt6::Network
    Qt6::Test)
set_target_properties(tst_core_sync_adapters PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_core_sync_adapters POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Test>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.core_sync_adapters
         COMMAND tst_core_sync_adapters)
set_tests_properties(colosseum.qttest.core_sync_adapters PROPERTIES
    LABELS "unit;qttest;sync;domain;collection;progress"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 240)


# ── Dedicated full History authority + sync (Bundle 8C, Slice 14B) ──
add_executable(tst_history_sync
    auto/history_sync/tst_history_sync.cpp
    "${COLOSSEUM_NATIVE_DIR}/account/AccountTransport.h"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountClient.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountClient.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePaths.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePaths.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncOwnershipInventory.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncOwnershipInventory.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncPayloadFirewall.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncPayloadFirewall.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncProtocol.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncProtocol.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncAdapter.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncAdapterRegistry.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncAdapterRegistry.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncHybridClock.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncHybridClock.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncStateStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncStateStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncEngine.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncEngine.h"
    "${COLOSSEUM_NATIVE_DIR}/account/CoreStateSyncProjection.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/CoreStateSyncProjection.h"
    "${COLOSSEUM_NATIVE_DIR}/account/HistoryStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/HistoryStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/HistorySyncAdapter.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/HistorySyncAdapter.h")
target_include_directories(tst_history_sync PRIVATE
    "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(tst_history_sync PRIVATE
    Qt6::Core
    Qt6::Test)
set_target_properties(tst_history_sync PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_history_sync POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Test>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.history_sync
         COMMAND tst_history_sync)
set_tests_properties(colosseum.qttest.history_sync PROPERTIES
    LABELS "unit;qttest;sync;domain;history"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 240)


# ── Category-level full_history pause/replay RED contract (Task 4) ──
add_executable(tst_sync_category_policy
    auto/sync_category_policy/tst_sync_category_policy.cpp
    "${COLOSSEUM_NATIVE_DIR}/account/AccountTransport.h"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountClient.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountClient.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePaths.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePaths.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncOwnershipInventory.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncOwnershipInventory.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncPayloadFirewall.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncPayloadFirewall.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncProtocol.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncProtocol.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncAdapter.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncAdapterRegistry.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncAdapterRegistry.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncHybridClock.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncHybridClock.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncStateStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncStateStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncEngine.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncEngine.h"
    "${COLOSSEUM_NATIVE_DIR}/account/CoreStateSyncProjection.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/CoreStateSyncProjection.h"
    "${COLOSSEUM_NATIVE_DIR}/account/HistoryStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/HistoryStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ActivityProjector.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ActivityProjector.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ActivityStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ActivityStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ActivitySyncAdapter.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ActivitySyncAdapter.h"
    "${COLOSSEUM_NATIVE_DIR}/account/HistorySyncAdapter.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/HistorySyncAdapter.h")
target_include_directories(tst_sync_category_policy PRIVATE
    "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(tst_sync_category_policy PRIVATE
    Qt6::Core
    Qt6::Sql
    Qt6::Test)
set_target_properties(tst_sync_category_policy PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_sync_category_policy POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Test>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.sync_category_policy
         COMMAND tst_sync_category_policy)
set_tests_properties(colosseum.qttest.sync_category_policy PROPERTIES
    LABELS "unit;qttest;sync;category-policy;history"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 240)


# ── Profile-owned explicit-content preference sync (Bundle 8C, Slice 14C) ──
add_executable(tst_stremio_sync
    auto/stremio_sync/tst_stremio_sync.cpp
    "${COLOSSEUM_NATIVE_DIR}/stremio/StremioCodec.cpp"
    "${COLOSSEUM_NATIVE_DIR}/stremio/StremioCodec.h"
    "${COLOSSEUM_NATIVE_DIR}/third_party/miniz/miniz.c"
    "${COLOSSEUM_NATIVE_DIR}/stremio/StremioState.cpp"
    "${COLOSSEUM_NATIVE_DIR}/stremio/StremioState.h"
    "${COLOSSEUM_NATIVE_DIR}/stremio/StremioSync.cpp"
    "${COLOSSEUM_NATIVE_DIR}/stremio/StremioSync.h"
    "${COLOSSEUM_NATIVE_DIR}/account/WindowsAccountCredentialStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountCredentialStore.h")
target_include_directories(tst_stremio_sync PRIVATE
    "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(tst_stremio_sync PRIVATE
    Qt6::Core
    Qt6::Gui
    Qt6::Network
    Qt6::Test)
if(WIN32)
    target_link_libraries(tst_stremio_sync PRIVATE Advapi32)
endif()
set_target_properties(tst_stremio_sync PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_stremio_sync POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Test>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_stremio_sync POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Core>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_stremio_sync POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Network>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_stremio_sync POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Gui>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.stremio_sync
         COMMAND tst_stremio_sync)
set_tests_properties(colosseum.qttest.stremio_sync PROPERTIES
    LABELS "unit;qttest;stremio;sync;windows"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 180)

add_executable(tst_nuvio_api
    auto/nuvio_api/tst_nuvio_api.cpp
    "${COLOSSEUM_NATIVE_DIR}/CollectionStore.h"
    "${COLOSSEUM_NATIVE_DIR}/ProgressStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/HistoryStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/HistoryStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/NuvioAccount.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/NuvioAccount.h"
    "${COLOSSEUM_NATIVE_DIR}/account/NuvioApi.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/NuvioApi.h"
    "${COLOSSEUM_NATIVE_DIR}/account/NuvioNextUp.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/NuvioNextUp.h"
    "${COLOSSEUM_NATIVE_DIR}/account/NuvioTheatreData.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/NuvioTheatreData.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePreferencesStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePreferencesStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsConversionMap.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncOwnershipInventory.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncPayloadFirewall.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/TheatreAccountImport.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/TheatreAccountImport.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/ExtensionsStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/ExtensionsStore.h")
target_include_directories(tst_nuvio_api PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(tst_nuvio_api PRIVATE colosseum_account_credentials Qt6::Core Qt6::Network Qt6::Test)
set_target_properties(tst_nuvio_api PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_nuvio_api POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Test>" "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.nuvio_api COMMAND tst_nuvio_api)
set_tests_properties(colosseum.qttest.nuvio_api PROPERTIES
    LABELS "unit;qttest;nuvio" TIMEOUT 30)

add_executable(tst_nuvio_next_up
    auto/nuvio_api/tst_nuvio_next_up.cpp
    "${COLOSSEUM_NATIVE_DIR}/account/NuvioNextUp.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/NuvioNextUp.h")
target_include_directories(tst_nuvio_next_up PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(tst_nuvio_next_up PRIVATE Qt6::Core Qt6::Test)
set_target_properties(tst_nuvio_next_up PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_nuvio_next_up POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Test>" "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.nuvio_next_up COMMAND tst_nuvio_next_up)
set_tests_properties(colosseum.qttest.nuvio_next_up PROPERTIES
    LABELS "unit;qttest;nuvio" TIMEOUT 30)

add_executable(tst_profile_preferences_sync
    auto/profile_preferences_sync/tst_profile_preferences_sync.cpp
    "${COLOSSEUM_NATIVE_DIR}/account/AccountTransport.h"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountClient.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/AccountClient.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePaths.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePaths.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePreferencesStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePreferencesStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsConversionMap.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsConversionMap.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePreferencesSyncAdapter.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePreferencesSyncAdapter.h"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsConversionSyncAdapter.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsConversionSyncAdapter.h"
    "${COLOSSEUM_NATIVE_DIR}/account/StremioLinkSyncAdapter.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/StremioLinkSyncAdapter.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncOwnershipInventory.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncOwnershipInventory.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncPayloadFirewall.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncPayloadFirewall.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncProtocol.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncProtocol.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncAdapter.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncAdapterRegistry.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncAdapterRegistry.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncHybridClock.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncHybridClock.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncStateStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncStateStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncEngine.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncEngine.h")
target_include_directories(tst_profile_preferences_sync PRIVATE
    "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(tst_profile_preferences_sync PRIVATE
    Qt6::Core
    Qt6::Qml
    Qt6::Quick
    Qt6::Test)
set_target_properties(tst_profile_preferences_sync PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_profile_preferences_sync POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Test>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_profile_preferences_sync POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Qml>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_profile_preferences_sync POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::QmlMeta>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_profile_preferences_sync POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::QmlModels>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_profile_preferences_sync POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Network>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_profile_preferences_sync POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::OpenGL>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_profile_preferences_sync POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Gui>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_profile_preferences_sync POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Quick>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
if(WIN32)
add_custom_command(TARGET tst_profile_preferences_sync POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E make_directory
            "${CMAKE_CURRENT_BINARY_DIR}/../platforms"
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::QWindowsIntegrationPlugin>"
            "${CMAKE_CURRENT_BINARY_DIR}/../platforms")
endif()
add_test(NAME colosseum.qttest.profile_preferences_sync
         COMMAND tst_profile_preferences_sync)
set_tests_properties(colosseum.qttest.profile_preferences_sync PROPERTIES
    LABELS "unit;qttest;sync;domain;preferences"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 180)

add_executable(vinyl_taste_selections_test
    auto/account/tst_vinyl_taste_selections.cpp
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePreferencesStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePreferencesStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsConversionMap.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsConversionMap.h")
target_include_directories(vinyl_taste_selections_test PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(vinyl_taste_selections_test PRIVATE Qt6::Core Qt6::Test)
set_target_properties(vinyl_taste_selections_test PROPERTIES AUTOMOC ON)
add_test(NAME colosseum.qttest.vinyl_taste_selections COMMAND vinyl_taste_selections_test)
set_tests_properties(colosseum.qttest.vinyl_taste_selections PROPERTIES
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1" TIMEOUT 120 LABELS "unit;vinyl;preferences")

add_executable(tst_vinyl_feedback_snapshot
    auto/account/tst_vinyl_feedback_snapshot.cpp
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePreferencesStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePreferencesStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsConversionMap.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsConversionMap.h")
target_include_directories(tst_vinyl_feedback_snapshot PRIVATE
    "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(tst_vinyl_feedback_snapshot PRIVATE Qt6::Core Qt6::Test)
set_target_properties(tst_vinyl_feedback_snapshot PROPERTIES AUTOMOC ON)
add_test(NAME colosseum.qttest.vinyl_feedback_snapshot
         COMMAND tst_vinyl_feedback_snapshot)
set_tests_properties(colosseum.qttest.vinyl_feedback_snapshot PROPERTIES
    LABELS "unit;qttest;vinyl;preferences"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)


# Arc 74-B: per-manga language preference is profile-scoped and durable.
add_executable(tst_manga_series_language_preferences
    auto/account/tst_manga_series_language_preferences.cpp
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePreferencesStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePreferencesStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsConversionMap.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/RatingsReviewsConversionMap.h")
target_include_directories(tst_manga_series_language_preferences PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(tst_manga_series_language_preferences PRIVATE Qt6::Core Qt6::Test)
set_target_properties(tst_manga_series_language_preferences PROPERTIES AUTOMOC ON)
add_test(NAME colosseum.qttest.manga_series_language_preferences
         COMMAND tst_manga_series_language_preferences)
set_tests_properties(colosseum.qttest.manga_series_language_preferences PROPERTIES
    LABELS "unit;qttest;tankoban;preferences" TIMEOUT 120)

# Arc 74-D: source-exact chapter/Long Strip restore with a real disk-backed
# ProgressStore, real ComicReaderShell and independent-process readback.
# No network, installed-app state, provider service or live user account.
add_executable(tst_arc74d_progress_resume
    auto/arc74d/tst_arc74d_progress_resume.cpp
    "${COLOSSEUM_NATIVE_DIR}/ProgressStore.h")
target_include_directories(tst_arc74d_progress_resume PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_compile_definitions(tst_arc74d_progress_resume PRIVATE
    ARC74D_QML_SOURCE_DIR=\"${COLOSSEUM_NATIVE_DIR}/../qml\")
target_link_libraries(tst_arc74d_progress_resume PRIVATE
    Qt6::Core Qt6::Gui Qt6::Qml Qt6::Quick Qt6::Test)
set_target_properties(tst_arc74d_progress_resume PROPERTIES AUTOMOC ON)
add_test(NAME colosseum.qttest.arc74d_progress_resume
         COMMAND tst_arc74d_progress_resume)
set_tests_properties(colosseum.qttest.arc74d_progress_resume PROPERTIES
    LABELS "unit;qttest;tankoban;progress;reader;arc74"
    ENVIRONMENT "QT_QPA_PLATFORM=offscreen;QT_QUICK_BACKEND=software;QT_QUICK_CONTROLS_STYLE=Basic"
    ENVIRONMENT_MODIFICATION "PATH=path_list_prepend:$<TARGET_FILE_DIR:Qt6::Qml>"
    TIMEOUT 120)

# ── Tankoban reader-preference codec/adapter contract (Bundle 8C) ──
# Production registration remains fail-closed until the concrete
# Tankoban-only durable owner/discriminator discovery gate closes.
add_executable(tst_tankoban_preferences_sync
    auto/tankoban_preferences_sync/tst_tankoban_preferences_sync.cpp
    "${COLOSSEUM_NATIVE_DIR}/account/SyncProtocol.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncProtocol.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncAdapter.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncAdapterRegistry.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncAdapterRegistry.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncOwnershipInventory.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncOwnershipInventory.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncPayloadFirewall.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncPayloadFirewall.h"
    "${COLOSSEUM_NATIVE_DIR}/account/TankobanReaderPreferencesCodec.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/TankobanReaderPreferencesCodec.h"
    "${COLOSSEUM_NATIVE_DIR}/account/TankobanReaderPreferencesOwner.h"
    "${COLOSSEUM_NATIVE_DIR}/account/TankobanReaderPreferencesSyncAdapter.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/TankobanReaderPreferencesSyncAdapter.h"
    "${COLOSSEUM_NATIVE_DIR}/comicreader/ComicReaderRenderProfile.cpp"
    "${COLOSSEUM_NATIVE_DIR}/comicreader/ComicReaderRenderProfile.h")
target_include_directories(tst_tankoban_preferences_sync PRIVATE
    "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(tst_tankoban_preferences_sync PRIVATE
    Qt6::Core
    Qt6::Gui
    Qt6::Test)
set_target_properties(tst_tankoban_preferences_sync PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_tankoban_preferences_sync POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Test>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.tankoban_preferences_sync
         COMMAND tst_tankoban_preferences_sync)
set_tests_properties(colosseum.qttest.tankoban_preferences_sync PROPERTIES
    LABELS "unit;qttest;sync;domain;tankoban;preferences"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 180)

# ── Watch Party room domain (approved plan Slice 1) ──────────────────────────
# Pure Qt6::Core room rules + protocol + deterministic fake transport. No QML,
# player, account, persistence, or live-network dependency enters this target.
add_executable(tst_watchparty_room
    auto/watchparty/tst_watchparty_room.cpp
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WatchPartyTypes.cpp"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WatchPartyTypes.h"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WatchPartyProtocol.cpp"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WatchPartyProtocol.h"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WatchPartyTransport.cpp"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WatchPartyTransport.h"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/FakeWatchPartyTransport.cpp"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/FakeWatchPartyTransport.h"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WatchPartyRoomController.cpp"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WatchPartyRoomController.h")
target_include_directories(tst_watchparty_room PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(tst_watchparty_room PRIVATE Qt6::Core Qt6::Test)
set_target_properties(tst_watchparty_room PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_watchparty_room POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Test>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.watchparty_room
         COMMAND tst_watchparty_room)
set_tests_properties(colosseum.qttest.watchparty_room PROPERTIES
    LABELS "unit;qttest"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)

# ── Watch Party authoritative source descriptor (approved plan Slice 2) ──────
# Pure Qt6::Core classifier + structured protocol shape. It mirrors Player 1's
# torrent/direct routing without constructing QML/mpv/network/provider state.
add_executable(tst_watchparty_source
    auto/watchparty/tst_watchparty_source.cpp
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WatchPartyTypes.cpp"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WatchPartyTypes.h"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WatchPartyProtocol.cpp"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WatchPartyProtocol.h"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WatchPartySource.cpp"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WatchPartySource.h"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WatchPartyServiceEndpoint.cpp"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WatchPartyServiceEndpoint.h")
target_include_directories(tst_watchparty_source PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(tst_watchparty_source PRIVATE Qt6::Core Qt6::Test)
set_target_properties(tst_watchparty_source PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_watchparty_source POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Test>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.watchparty_source
         COMMAND tst_watchparty_source)
set_tests_properties(colosseum.qttest.watchparty_source PROPERTIES
    LABELS "unit;qttest"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)

# ── Watch Party Player 1 sync policy (approved plan Slice 3) ─────────────────
# Pure Qt6::Core controller with explicit fake player observation/clock values.
# No mpv/QML/network/account dependency enters this deterministic policy target.
add_executable(tst_watchparty_sync
    auto/watchparty/tst_watchparty_sync.cpp
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WatchPartyTypes.cpp"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WatchPartyTypes.h"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WatchPartyPlayerSync.cpp"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WatchPartyPlayerSync.h")
target_include_directories(tst_watchparty_sync PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(tst_watchparty_sync PRIVATE Qt6::Core Qt6::Test)
set_target_properties(tst_watchparty_sync PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_watchparty_sync POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Test>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.watchparty_sync
         COMMAND tst_watchparty_sync)
set_tests_properties(colosseum.qttest.watchparty_sync PROPERTIES
    LABELS "unit;qttest"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)


# ── Watch Party production client transport/service seam (plan Slice 4) ──────
# Deterministic: WebSocket behavior is exercised through an injected fake socket.
# No live-network endpoint is contacted by this target.
add_executable(tst_watchparty_transport
    auto/watchparty/tst_watchparty_transport.cpp
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WatchPartyTypes.cpp"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WatchPartyTypes.h"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WatchPartyProtocol.cpp"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WatchPartyProtocol.h"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WatchPartyTransport.cpp"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WatchPartyTransport.h"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WatchPartySocket.h"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/QtWatchPartySocket.cpp"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/QtWatchPartySocket.h"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WebSocketWatchPartyTransport.cpp"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WebSocketWatchPartyTransport.h"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/FakeWatchPartyTransport.cpp"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/FakeWatchPartyTransport.h"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WatchPartyRoomServiceClient.cpp"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WatchPartyRoomServiceClient.h")
target_include_directories(tst_watchparty_transport PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(tst_watchparty_transport PRIVATE
    Qt6::Core
    Qt6::Network
    Qt6::WebSockets
    Qt6::Test)
set_target_properties(tst_watchparty_transport PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_watchparty_transport POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Test>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.watchparty_transport
         COMMAND tst_watchparty_transport)
set_tests_properties(colosseum.qttest.watchparty_transport PROPERTIES
    LABELS "unit;qttest"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)


# ── Watch Party account-owned identity/invite seam (approved plan Slice 5) ───
# Deterministic interface/domain test. The fake account bridge exists only in
# the test TU: production gets no fabricated account database/client and this
# target performs no live account or room-service I/O.
add_executable(tst_watchparty_identity
    auto/watchparty/tst_watchparty_identity.cpp
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WatchPartyTypes.cpp"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WatchPartyTypes.h"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WatchPartyProtocol.cpp"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WatchPartyProtocol.h"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WatchPartyTransport.cpp"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WatchPartyTransport.h"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/FakeWatchPartyTransport.cpp"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/FakeWatchPartyTransport.h"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WatchPartyRoomServiceClient.cpp"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WatchPartyRoomServiceClient.h"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WatchPartyIdentity.cpp"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WatchPartyIdentity.h"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WatchPartyRoomController.cpp"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WatchPartyRoomController.h")
target_include_directories(tst_watchparty_identity PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(tst_watchparty_identity PRIVATE Qt6::Core Qt6::Test)
set_target_properties(tst_watchparty_identity PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_watchparty_identity POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Test>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.watchparty_identity
         COMMAND tst_watchparty_identity)
set_tests_properties(colosseum.qttest.watchparty_identity PROPERTIES
    LABELS "unit;qttest"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)

# ── Watch Party QML-facing lifecycle/readiness seam (approved plan Slice 6) ──
# Deterministic native contract test. It uses fake room/account transport and the
# real PlayerSync policy; no live account service, room server, QML engine, or
# mpv instance is required.
add_executable(tst_watchparty_ui
    auto/watchparty/tst_watchparty_ui.cpp
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WatchPartyTypes.cpp"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WatchPartyTypes.h"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WatchPartyProtocol.cpp"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WatchPartyProtocol.h"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WatchPartyTransport.cpp"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WatchPartyTransport.h"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WatchPartySocket.h"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/QtWatchPartySocket.cpp"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/QtWatchPartySocket.h"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WebSocketWatchPartyTransport.cpp"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WebSocketWatchPartyTransport.h"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/FakeWatchPartyTransport.cpp"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/FakeWatchPartyTransport.h"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WatchPartyRoomServiceClient.cpp"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WatchPartyRoomServiceClient.h"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WatchPartyIdentity.cpp"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WatchPartyIdentity.h"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WatchPartyPlayerSync.cpp"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WatchPartyPlayerSync.h"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WatchPartySource.cpp"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WatchPartySource.h"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WatchPartyUiController.cpp"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WatchPartyUiController.h")
target_include_directories(tst_watchparty_ui PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(tst_watchparty_ui PRIVATE
    Qt6::Core
    Qt6::Network
    Qt6::WebSockets
    Qt6::Test)
set_target_properties(tst_watchparty_ui PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_watchparty_ui POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Test>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.watchparty_ui
         COMMAND tst_watchparty_ui)
set_tests_properties(colosseum.qttest.watchparty_ui PROPERTIES
    LABELS "unit;qttest"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)

# ── Watch Party assembled lifecycle/failure matrix (approved plan Slice 7) ───
# Deterministic fake transport + real repo-local room/service/UI owners. No live
# service/account/QML/mpv dependency enters this target.
add_executable(tst_watchparty_lifecycle
    auto/watchparty/tst_watchparty_lifecycle.cpp
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WatchPartyTypes.cpp"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WatchPartyTypes.h"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WatchPartyProtocol.cpp"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WatchPartyProtocol.h"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WatchPartyTransport.cpp"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WatchPartyTransport.h"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WatchPartySocket.h"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/QtWatchPartySocket.cpp"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/QtWatchPartySocket.h"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WebSocketWatchPartyTransport.cpp"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WebSocketWatchPartyTransport.h"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/FakeWatchPartyTransport.cpp"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/FakeWatchPartyTransport.h"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WatchPartyRoomServiceClient.cpp"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WatchPartyRoomServiceClient.h"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WatchPartyIdentity.cpp"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WatchPartyIdentity.h"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WatchPartyPlayerSync.cpp"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WatchPartyPlayerSync.h"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WatchPartySource.cpp"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WatchPartySource.h"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WatchPartyUiController.cpp"
    "${COLOSSEUM_NATIVE_DIR}/watchparty/WatchPartyUiController.h")
target_include_directories(tst_watchparty_lifecycle PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(tst_watchparty_lifecycle PRIVATE
    Qt6::Core
    Qt6::Network
    Qt6::WebSockets
    Qt6::Test)
set_target_properties(tst_watchparty_lifecycle PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_watchparty_lifecycle POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Test>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.watchparty_lifecycle
         COMMAND tst_watchparty_lifecycle)
set_tests_properties(colosseum.qttest.watchparty_lifecycle PROPERTIES
    LABELS "unit;qttest"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)

# LiveStore recorder lifecycle: the fake recorder is this same test executable,
# so start/stop/error paths are deterministic and never require mpv or network.
add_executable(tst_livestore
    auto/player/tst_livestore.cpp
    "${COLOSSEUM_NATIVE_DIR}/player/livestore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/player/livestore.h")
target_include_directories(tst_livestore PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(tst_livestore PRIVATE Qt6::Core Qt6::Gui Qt6::Test)
set_target_properties(tst_livestore PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_custom_command(TARGET tst_livestore POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Test>"
            "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.qttest.livestore COMMAND tst_livestore)
set_tests_properties(colosseum.qttest.livestore PROPERTIES
    LABELS "unit;qttest;player"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)

# Function 0008: video source resolution, download acquisition, and playback handoff.
# Static contract is deterministic and catches Direct-vs-torrent routing plus HTTP
# request-header provenance across download and arriving-play seams.
add_test(NAME colosseum.video_source_handoff_p0
    COMMAND powershell.exe -NoProfile -ExecutionPolicy Bypass -File
            "${CMAKE_CURRENT_SOURCE_DIR}/test_video_source_handoff_p0.ps1")
set_tests_properties(colosseum.video_source_handoff_p0 PROPERTIES
    LABELS "unit;contract;windows"
    TIMEOUT 30)

# Function 0008 wire proof: DownloadStore must send addon-owned HTTP headers.
add_executable(downloadstore_source_headers_harness
    downloadstore_source_headers_harness.cpp
    "${COLOSSEUM_NATIVE_DIR}/player/downloadstore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/player/downloadstore.h")
target_include_directories(downloadstore_source_headers_harness PRIVATE
    "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(downloadstore_source_headers_harness PRIVATE
    Qt6::Core Qt6::Network Qt6::Gui)
set_target_properties(downloadstore_source_headers_harness PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
add_test(NAME colosseum.downloadstore_source_headers_harness
    COMMAND downloadstore_source_headers_harness)
set_tests_properties(colosseum.downloadstore_source_headers_harness PROPERTIES
    LABELS "unit;network;contract"
    TIMEOUT 15)

add_executable(downloadstore_music_harness
    downloadstore_music_harness.cpp
    "${COLOSSEUM_NATIVE_DIR}/player/downloadstore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/player/downloadstore.h")
target_include_directories(downloadstore_music_harness PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(downloadstore_music_harness PRIVATE Qt6::Core Qt6::Network Qt6::Gui Qt6::Test)
set_target_properties(downloadstore_music_harness PROPERTIES AUTOMOC ON)
add_test(NAME colosseum.downloadstore_music_harness COMMAND downloadstore_music_harness)
set_tests_properties(colosseum.downloadstore_music_harness PROPERTIES
    LABELS "unit;network;contract;vinyl" TIMEOUT 30)

# Stage the Qt runtime DLLs required by the standalone Function 0008 harness.
foreach(_qt_target Qt6::Core Qt6::Network Qt6::Gui)
    add_custom_command(TARGET downloadstore_source_headers_harness POST_BUILD
        COMMAND ${CMAKE_COMMAND} -E copy_if_different
                "$<TARGET_FILE:${_qt_target}>"
                "${CMAKE_CURRENT_BINARY_DIR}/..")
endforeach()

add_executable(tst_narration_ranges auto/player/tst_narration_ranges.cpp)
target_include_directories(tst_narration_ranges PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(tst_narration_ranges PRIVATE Qt6::Core Qt6::Concurrent Qt6::Network Qt6::Test)
add_test(NAME colosseum.readalong.ranges COMMAND tst_narration_ranges)
set_tests_properties(colosseum.readalong.ranges PROPERTIES LABELS "unit;player" TIMEOUT 20)

# Stream runtime lifecycle contract: missing or wedged packaged runtimes are
# actionable installation failures, and a lost listener restarts pending work.
# The fake child is local and deterministic; no torrent network is involved.
add_executable(fake_stream_engine auto/player/fake_stream_engine.cpp)
target_link_libraries(fake_stream_engine PRIVATE Qt6::Core Qt6::Network)
set_target_properties(fake_stream_engine PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")

add_executable(tst_stream_server_failfast
    auto/player/tst_stream_server_failfast.cpp
    "${COLOSSEUM_NATIVE_DIR}/player/streamserver.cpp"
    "${COLOSSEUM_NATIVE_DIR}/player/streamserver.h")
target_include_directories(tst_stream_server_failfast PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(tst_stream_server_failfast PRIVATE Qt6::Core Qt6::Network Qt6::Test)
# Windows stages a fresh executable and Qt DLLs per case. Allow for cold
# process startup while keeping the hung-child assertions bounded at 3 s.
target_compile_definitions(tst_stream_server_failfast PRIVATE
    COLOSSEUM_STREAM_START_TIMEOUT_MS=$<IF:$<PLATFORM_ID:Windows>,1500,500>)
add_dependencies(tst_stream_server_failfast fake_stream_engine)
if(TARGET colosseum-stream)
    add_dependencies(tst_stream_server_failfast colosseum-stream)

    add_executable(tst_preview_cache_range auto/player/preview/cache_range.cpp)
    colosseum_stream_engine(tst_preview_cache_range)
    add_test(NAME colosseum.streamengine.preview COMMAND tst_preview_cache_range)
    set_tests_properties(colosseum.streamengine.preview PROPERTIES LABELS "unit;player" TIMEOUT 20)

    add_executable(tst_streamengine_recovery streamengine_recovery.cpp)
    colosseum_stream_engine(tst_streamengine_recovery)
    add_test(NAME colosseum.streamengine.recovery COMMAND tst_streamengine_recovery)
    set_tests_properties(colosseum.streamengine.recovery PROPERTIES LABELS "unit;player" TIMEOUT 20)
endif()
set_target_properties(tst_stream_server_failfast PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
if(WIN32)
    add_custom_command(TARGET tst_stream_server_failfast POST_BUILD
        COMMAND ${CMAKE_COMMAND} -E copy_if_different
                "$<TARGET_FILE:Qt6::Core>"
                "$<TARGET_FILE:Qt6::Network>"
                "$<TARGET_FILE:Qt6::Test>"
                "$<TARGET_FILE_DIR:tst_stream_server_failfast>"
        VERBATIM)
endif()
add_test(NAME colosseum.qttest.stream_server_failfast
         COMMAND tst_stream_server_failfast)
set_tests_properties(colosseum.qttest.stream_server_failfast PROPERTIES
    LABELS "unit;player;qttest;contract"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 30)

add_test(NAME colosseum.stream_engine_failfast
         COMMAND powershell.exe -NoProfile -ExecutionPolicy Bypass -File
                 "${CMAKE_CURRENT_SOURCE_DIR}/test_stream_engine_failfast.ps1")
set_tests_properties(colosseum.stream_engine_failfast PROPERTIES
    LABELS "unit;player;contract;windows"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 30)

# Function 0009: deterministic Player 1 source contracts. No network, mpv process,
# or GUI is required; assembled runtime proof remains a separate Lanista gate.
add_test(NAME colosseum.player1_runtime_recovery
         COMMAND powershell.exe -NoProfile -ExecutionPolicy Bypass -File
                 "${CMAKE_CURRENT_SOURCE_DIR}/test_player1_runtime_recovery_p0.ps1")
set_tests_properties(colosseum.player1_runtime_recovery PROPERTIES
    LABELS "unit;player;windows"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)

find_program(COLOSSEUM_PLAYER_TEST_NODE NAMES node)
if(COLOSSEUM_PLAYER_TEST_NODE)
    add_test(NAME colosseum.theatre_selection_intent
             COMMAND "${COLOSSEUM_PLAYER_TEST_NODE}"
                     "${CMAKE_CURRENT_SOURCE_DIR}/theatre_selection_intent_test.mjs")
    set_tests_properties(colosseum.theatre_selection_intent PROPERTIES
        LABELS "unit;theatre;player" TIMEOUT 30)
    add_test(NAME colosseum.player_loader_failure
             COMMAND "${COLOSSEUM_PLAYER_TEST_NODE}"
                     "${CMAKE_CURRENT_SOURCE_DIR}/player_loader_failure_test.mjs")
    set_tests_properties(colosseum.player_loader_failure PROPERTIES
        LABELS "unit;player" TIMEOUT 30)
    add_test(NAME colosseum.player2_smart_pick_loader
             COMMAND "${COLOSSEUM_PLAYER_TEST_NODE}"
                     "${CMAKE_CURRENT_SOURCE_DIR}/player2_smart_pick_loader_test.mjs")
    set_tests_properties(colosseum.player2_smart_pick_loader PROPERTIES
        LABELS "unit;player" TIMEOUT 30)
    add_test(NAME colosseum.player1_recovery_resume
             COMMAND "${COLOSSEUM_PLAYER_TEST_NODE}"
                     "${CMAKE_CURRENT_SOURCE_DIR}/player_recovery_resume_test.mjs")
    set_tests_properties(colosseum.player1_recovery_resume PROPERTIES
        LABELS "unit;player"
        TIMEOUT 30)
endif()

add_test(NAME colosseum.player1_resume_choice
         COMMAND powershell.exe -NoProfile -ExecutionPolicy Bypass -File
                 "${CMAKE_CURRENT_SOURCE_DIR}/test_player_resume_choice_p0.ps1")
set_tests_properties(colosseum.player1_resume_choice PROPERTIES
    LABELS "unit;player;windows"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)

add_test(NAME colosseum.player1_error_contract
         COMMAND powershell.exe -NoProfile -ExecutionPolicy Bypass -File
                 "${CMAKE_CURRENT_SOURCE_DIR}/test_player_typed_recovery_p0.ps1")
set_tests_properties(colosseum.player1_error_contract PROPERTIES
    LABELS "unit;player;windows"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 120)

# Arc 41 Packet 4: preserve the distinction between a repeated key press and
# the final release. Qt Quick keyClick() exercises taps, so this small native
# seam keeps held-key evidence explicit without introducing a second repeat
# implementation.
add_executable(tst_keyboard_key_events
    auto/keyboard/tst_keyboard_key_events.cpp)
target_link_libraries(tst_keyboard_key_events PRIVATE
    Qt6::Core Qt6::Gui Qt6::Qml Qt6::Quick Qt6::Test)
target_compile_definitions(tst_keyboard_key_events PRIVATE
    COLOSSEUM_TEST_SOURCE_DIR="${CMAKE_CURRENT_SOURCE_DIR}")
set_target_properties(tst_keyboard_key_events PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
if(WIN32)
    add_custom_command(TARGET tst_keyboard_key_events POST_BUILD
        COMMAND ${CMAKE_COMMAND} -E copy_if_different
                "$<TARGET_FILE:Qt6::Core>"
                "$<TARGET_FILE:Qt6::Test>"
                "$<TARGET_FILE_DIR:tst_keyboard_key_events>"
        VERBATIM)
endif()
add_test(NAME colosseum.qttest.keyboard_key_events
         COMMAND tst_keyboard_key_events)
set_tests_properties(colosseum.qttest.keyboard_key_events PROPERTIES
    LABELS "unit;qttest;keyboard"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 30)

# Arc 35 Slice 1: profile-private tracker connection foundation. The target is
# intentionally native-only: no provider adapter, QML surface, or network stack
# is present at this boundary.
add_executable(tst_tracker_connection_foundation
    auto/tracker_connection_foundation/tst_tracker_connection_foundation.cpp
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePaths.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePaths.h"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerTypes.cpp"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerTypes.h"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerConnectionStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerConnectionStore.h"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerRuntime.cpp"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerRuntime.h")
target_include_directories(tst_tracker_connection_foundation PRIVATE
    "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(tst_tracker_connection_foundation PRIVATE
    Qt6::Core
    Qt6::Test)
set_target_properties(tst_tracker_connection_foundation PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
if(WIN32)
    add_custom_command(TARGET tst_tracker_connection_foundation POST_BUILD
        COMMAND ${CMAKE_COMMAND} -E copy_if_different
                "$<TARGET_FILE:Qt6::Core>"
                "$<TARGET_FILE:Qt6::Test>"
                "$<TARGET_FILE_DIR:tst_tracker_connection_foundation>"
        VERBATIM)
endif()
add_test(NAME colosseum.qttest.tracker_connection_foundation
         COMMAND tst_tracker_connection_foundation)
set_tests_properties(colosseum.qttest.tracker_connection_foundation PROPERTIES
    LABELS "unit;qttest;tracker;connections"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 60)

# Arc 35 Slice 7: local tracker lifecycle ordering and profile isolation. The
# test uses deterministic vault and callback fakes; it has no provider transport.
add_executable(tst_tracker_lifecycle
    auto/tracker_lifecycle/tst_tracker_lifecycle.cpp
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePaths.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePaths.h"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerTypes.cpp"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerTypes.h"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerConnectionStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerConnectionStore.h"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerCredentialVault.cpp"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerCredentialVault.h"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerMappingStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerMappingStore.h"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerHistoryEvidenceStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerHistoryEvidenceStore.h"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerImportStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerImportStore.h"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerDeliveryStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerDeliveryStore.h"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerScrobbleStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerScrobbleStore.h"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerSyncSettingsStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerSyncSettingsStore.h"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerLifecycleCoordinator.cpp"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerLifecycleCoordinator.h"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerProgressImportOwner.cpp"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerProgressImportOwner.h"
    "${COLOSSEUM_NATIVE_DIR}/ProgressStore.h"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerSyncCenterModel.cpp"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerSyncCenterModel.h"
    "${COLOSSEUM_NATIVE_DIR}/trackers/SimklAuth.cpp"
    "${COLOSSEUM_NATIVE_DIR}/trackers/SimklAuth.h"
    "${COLOSSEUM_NATIVE_DIR}/trackers/SimklHttpTransport.cpp"
    "${COLOSSEUM_NATIVE_DIR}/trackers/SimklHttpTransport.h"
    "${COLOSSEUM_NATIVE_DIR}/trackers/SimklApiClient.cpp"
    "${COLOSSEUM_NATIVE_DIR}/trackers/SimklApiClient.h"
    "${COLOSSEUM_NATIVE_DIR}/trackers/SimklConnectionController.cpp"
    "${COLOSSEUM_NATIVE_DIR}/trackers/SimklConnectionController.h")
target_include_directories(tst_tracker_lifecycle PRIVATE
    "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(tst_tracker_lifecycle PRIVATE
    Qt6::Core
    Qt6::Gui
    Qt6::Network
    Qt6::Test)
set_target_properties(tst_tracker_lifecycle PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
if(WIN32)
    target_link_libraries(tst_tracker_lifecycle PRIVATE advapi32)
    add_custom_command(TARGET tst_tracker_lifecycle POST_BUILD
        COMMAND ${CMAKE_COMMAND} -E copy_if_different
                "$<TARGET_FILE:Qt6::Core>"
                "$<TARGET_FILE:Qt6::Test>"
                "$<TARGET_FILE_DIR:tst_tracker_lifecycle>"
        VERBATIM)
endif()
add_test(NAME colosseum.qttest.tracker_lifecycle
         COMMAND tst_tracker_lifecycle)
set_tests_properties(colosseum.qttest.tracker_lifecycle PROPERTIES
    LABELS "unit;qttest;tracker;lifecycle"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 60)

# Arc 35 Slice 2: native SIMKL authentication and secure-vault boundary. No
# provider account, live network, browser page, or QML credential path is used.
add_executable(tst_tracker_auth
    auto/tracker_auth/tst_tracker_auth.cpp
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePaths.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePaths.h"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerTypes.cpp"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerTypes.h"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerConnectionStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerConnectionStore.h"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerRuntime.cpp"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerRuntime.h"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerCredentialVault.cpp"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerCredentialVault.h"
    "${COLOSSEUM_NATIVE_DIR}/trackers/SimklAuth.cpp"
    "${COLOSSEUM_NATIVE_DIR}/trackers/SimklAuth.h")
target_include_directories(tst_tracker_auth PRIVATE
    "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(tst_tracker_auth PRIVATE
    Qt6::Core
    Qt6::Gui
    Qt6::Test)
set_target_properties(tst_tracker_auth PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
if(WIN32)
    target_link_libraries(tst_tracker_auth PRIVATE advapi32)
    add_custom_command(TARGET tst_tracker_auth POST_BUILD
        COMMAND ${CMAKE_COMMAND} -E copy_if_different
                "$<TARGET_FILE:Qt6::Core>"
                "$<TARGET_FILE:Qt6::Test>"
                "$<TARGET_FILE:Qt6::Gui>"
                "$<TARGET_FILE_DIR:tst_tracker_auth>"
        VERBATIM)
endif()
add_test(NAME colosseum.qttest.tracker_auth
         COMMAND tst_tracker_auth)
set_tests_properties(colosseum.qttest.tracker_auth PROPERTIES
    LABELS "unit;qttest;tracker;auth;simkl"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 60)

# Arc 60: native MyAnimeList protocol, token refresh, vault admission, and
# list-state contracts. No production MAL build definitions reach this target,
# so its unconfigured case proves an unregistered build stays fail-closed.
add_executable(tst_tracker_mal
    auto/tracker_mal/tst_tracker_mal.cpp
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePaths.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePaths.h"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerTypes.cpp"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerTypes.h"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerCredentialVault.cpp"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerCredentialVault.h"
    "${COLOSSEUM_NATIVE_DIR}/trackers/MalProtocol.cpp"
    "${COLOSSEUM_NATIVE_DIR}/trackers/MalProtocol.h"
    "${COLOSSEUM_NATIVE_DIR}/trackers/MalHttpTransport.cpp"
    "${COLOSSEUM_NATIVE_DIR}/trackers/MalHttpTransport.h"
    "${COLOSSEUM_NATIVE_DIR}/trackers/MalApiClient.cpp"
    "${COLOSSEUM_NATIVE_DIR}/trackers/MalApiClient.h"
    "${COLOSSEUM_NATIVE_DIR}/trackers/MalListStateStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/trackers/MalListStateStore.h")
target_include_directories(tst_tracker_mal PRIVATE
    "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(tst_tracker_mal PRIVATE
    Qt6::Core
    Qt6::Network
    Qt6::Test)
set_target_properties(tst_tracker_mal PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
if(WIN32)
    target_link_libraries(tst_tracker_mal PRIVATE advapi32)
    add_custom_command(TARGET tst_tracker_mal POST_BUILD
        COMMAND ${CMAKE_COMMAND} -E copy_if_different
                "$<TARGET_FILE:Qt6::Core>"
                "$<TARGET_FILE:Qt6::Test>"
                "$<TARGET_FILE:Qt6::Network>"
                "$<TARGET_FILE_DIR:tst_tracker_mal>"
        VERBATIM)
endif()
add_test(NAME colosseum.qttest.tracker_mal
         COMMAND tst_tracker_mal)
set_tests_properties(colosseum.qttest.tracker_mal PROPERTIES
    LABELS "unit;qttest;tracker;mal"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 60)

# Arc 76: native AniList GraphQL protocol, transport classification, and API
# client. Fake transport only; no production AniList build definitions reach
# this target, so its unconfigured case proves an unregistered build stays
# fail-closed.
add_executable(tst_tracker_anilist
    auto/tracker_anilist/tst_tracker_anilist.cpp
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePaths.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePaths.h"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerTypes.cpp"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerTypes.h"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerCredentialVault.cpp"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerCredentialVault.h"
    "${COLOSSEUM_NATIVE_DIR}/trackers/AniListProtocol.cpp"
    "${COLOSSEUM_NATIVE_DIR}/trackers/AniListProtocol.h"
    "${COLOSSEUM_NATIVE_DIR}/trackers/AniListHttpTransport.cpp"
    "${COLOSSEUM_NATIVE_DIR}/trackers/AniListHttpTransport.h"
    "${COLOSSEUM_NATIVE_DIR}/trackers/AniListApiClient.cpp"
    "${COLOSSEUM_NATIVE_DIR}/trackers/AniListApiClient.h"
    "${COLOSSEUM_NATIVE_DIR}/trackers/AniListLoopbackServer.cpp"
    "${COLOSSEUM_NATIVE_DIR}/trackers/AniListLoopbackServer.h"
    "${COLOSSEUM_NATIVE_DIR}/trackers/AniListConnectionController.cpp"
    "${COLOSSEUM_NATIVE_DIR}/trackers/AniListConnectionController.h"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerConnectionStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerConnectionStore.h")
target_include_directories(tst_tracker_anilist PRIVATE
    "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(tst_tracker_anilist PRIVATE
    Qt6::Core
    Qt6::Gui
    Qt6::Network
    Qt6::Test)
set_target_properties(tst_tracker_anilist PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
if(WIN32)
    target_link_libraries(tst_tracker_anilist PRIVATE advapi32)
    add_custom_command(TARGET tst_tracker_anilist POST_BUILD
        COMMAND ${CMAKE_COMMAND} -E copy_if_different
                "$<TARGET_FILE:Qt6::Core>"
                "$<TARGET_FILE:Qt6::Gui>"
                "$<TARGET_FILE:Qt6::Test>"
                "$<TARGET_FILE:Qt6::Network>"
                "$<TARGET_FILE_DIR:tst_tracker_anilist>"
        VERBATIM)
endif()
add_test(NAME colosseum.qttest.tracker_anilist
         COMMAND tst_tracker_anilist)
set_tests_properties(colosseum.qttest.tracker_anilist PROPERTIES
    LABELS "unit;qttest;tracker;anilist"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 60)

# Arc 76 S3/S4: AniList mapping, domain gate and sync runtime against a fake
# transport, an in-memory vault and synthetic profiles in temp directories.
add_executable(tst_tracker_anilist_sync
    auto/tracker_anilist/tst_tracker_anilist_sync.cpp
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePaths.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePaths.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ActivityStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ActivityStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ActivityProjector.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ActivityProjector.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ConsumptionHistoryBridge.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ConsumptionHistoryBridge.h"
    "${COLOSSEUM_NATIVE_DIR}/account/HistoryStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/HistoryStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncOwnershipInventory.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncOwnershipInventory.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncPayloadFirewall.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncPayloadFirewall.h"
    "${COLOSSEUM_NATIVE_DIR}/ProgressStore.h")
colosseum_add_tracker_delivery_runtime_sources(tst_tracker_anilist_sync)
target_include_directories(tst_tracker_anilist_sync PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_compile_definitions(tst_tracker_anilist_sync PRIVATE
    COLOSSEUM_TRACKER_DELIVERY_TESTING=1)
target_link_libraries(tst_tracker_anilist_sync PRIVATE Qt6::Core Qt6::Sql Qt6::Test)
set_target_properties(tst_tracker_anilist_sync PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
if(WIN32)
    target_link_libraries(tst_tracker_anilist_sync PRIVATE advapi32)
    add_custom_command(TARGET tst_tracker_anilist_sync POST_BUILD
        COMMAND ${CMAKE_COMMAND} -E copy_if_different
                "$<TARGET_FILE:Qt6::Core>"
                "$<TARGET_FILE:Qt6::Gui>"
                "$<TARGET_FILE:Qt6::Network>"
                "$<TARGET_FILE:Qt6::Sql>"
                "$<TARGET_FILE:Qt6::Test>"
                "$<TARGET_FILE_DIR:tst_tracker_anilist_sync>"
        VERBATIM)
endif()
add_test(NAME colosseum.qttest.tracker_anilist_sync COMMAND tst_tracker_anilist_sync)
set_tests_properties(colosseum.qttest.tracker_anilist_sync PROPERTIES
    LABELS "unit;qttest;tracker;anilist"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 60)

# Direct Trakt keeps production registration defines out of the fixture build.
add_executable(tst_trakt_direct
    auto/trakt_direct/tst_trakt_direct.cpp
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePaths.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePaths.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ActivityStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ActivityStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ActivityProjector.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ActivityProjector.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ConsumptionHistoryBridge.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ConsumptionHistoryBridge.h"
    "${COLOSSEUM_NATIVE_DIR}/account/HistoryStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/HistoryStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncOwnershipInventory.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncOwnershipInventory.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncPayloadFirewall.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncPayloadFirewall.h"
    "${COLOSSEUM_NATIVE_DIR}/ProgressStore.h")
colosseum_add_tracker_delivery_runtime_sources(tst_trakt_direct)
target_include_directories(tst_trakt_direct PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_compile_definitions(tst_trakt_direct PRIVATE
    COLOSSEUM_TRACKER_DELIVERY_TESTING=1)
target_link_libraries(tst_trakt_direct PRIVATE Qt6::Core Qt6::Sql Qt6::Test)
set_target_properties(tst_trakt_direct PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
if(WIN32)
    target_link_libraries(tst_trakt_direct PRIVATE advapi32)
    add_custom_command(TARGET tst_trakt_direct POST_BUILD
        COMMAND ${CMAKE_COMMAND} -E copy_if_different
                "$<TARGET_FILE:Qt6::Core>"
                "$<TARGET_FILE:Qt6::Gui>"
                "$<TARGET_FILE:Qt6::Network>"
                "$<TARGET_FILE:Qt6::Sql>"
                "$<TARGET_FILE:Qt6::Test>"
                "$<TARGET_FILE_DIR:tst_trakt_direct>"
        VERBATIM)
endif()
add_test(NAME colosseum.qttest.trakt_direct COMMAND tst_trakt_direct)
set_tests_properties(colosseum.qttest.trakt_direct PROPERTIES
    LABELS "unit;qttest;tracker;trakt;auth;delivery"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 60)

find_program(COLOSSEUM_TRAKT_TEST_NODE NAMES node)
if(COLOSSEUM_TRAKT_TEST_NODE)
    add_test(NAME colosseum.trakt_player_relay
        COMMAND "${COLOSSEUM_TRAKT_TEST_NODE}" --test
                "${CMAKE_CURRENT_SOURCE_DIR}/trakt_player_relay_test.mjs")
    set_tests_properties(colosseum.trakt_player_relay PROPERTIES
        LABELS "unit;tracker;trakt;player" TIMEOUT 30)
endif()

# Arc 35 Slice 3: exact provider mapping and tracker-only imported History
# evidence. This is deliberately separate from the native witnessed-History
# and Activity owners.
add_executable(tst_tracker_history_evidence
    auto/tracker_history_evidence/tst_tracker_history_evidence.cpp
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePaths.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePaths.h"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerTypes.cpp"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerTypes.h"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerMappingStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerMappingStore.h"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerHistoryEvidenceStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerHistoryEvidenceStore.h")
target_include_directories(tst_tracker_history_evidence PRIVATE
    "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(tst_tracker_history_evidence PRIVATE
    Qt6::Core
    Qt6::Test)
set_target_properties(tst_tracker_history_evidence PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
if(WIN32)
    add_custom_command(TARGET tst_tracker_history_evidence POST_BUILD
        COMMAND ${CMAKE_COMMAND} -E copy_if_different
                "$<TARGET_FILE:Qt6::Core>"
                "$<TARGET_FILE:Qt6::Test>"
                "$<TARGET_FILE_DIR:tst_tracker_history_evidence>"
        VERBATIM)
endif()
add_test(NAME colosseum.qttest.tracker_history_evidence
         COMMAND tst_tracker_history_evidence)
set_tests_properties(colosseum.qttest.tracker_history_evidence PROPERTIES
    LABELS "unit;qttest;tracker;mapping;history"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 60)

# Arc 35 Slice 4: durable preview/confirmation import journal. It has no
# provider transport or QML surface; later slices bind these real records to
# adapters and the approved review UI.
add_executable(tst_tracker_import_preview
    auto/tracker_import_preview/tst_tracker_import_preview.cpp
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePaths.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePaths.h"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerTypes.cpp"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerTypes.h"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerConnectionStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerConnectionStore.h"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerConnectionService.cpp"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerConnectionService.h"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerDeliveryStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerDeliveryStore.h"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerMappingStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerMappingStore.h"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerImportStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerImportStore.h"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerProgressImportOwner.cpp"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerProgressImportOwner.h"
    "${COLOSSEUM_NATIVE_DIR}/ProgressStore.h")
target_include_directories(tst_tracker_import_preview PRIVATE
    "${COLOSSEUM_NATIVE_DIR}")
target_compile_definitions(tst_tracker_import_preview PRIVATE
    COLOSSEUM_TRACKER_IMPORT_TESTING=1
    COLOSSEUM_PROGRESS_STORE_TESTING=1)
target_link_libraries(tst_tracker_import_preview PRIVATE
    Qt6::Core
    Qt6::Test)
set_target_properties(tst_tracker_import_preview PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
if(WIN32)
    add_custom_command(TARGET tst_tracker_import_preview POST_BUILD
        COMMAND ${CMAKE_COMMAND} -E copy_if_different
                "$<TARGET_FILE:Qt6::Core>"
                "$<TARGET_FILE:Qt6::Test>"
                "$<TARGET_FILE_DIR:tst_tracker_import_preview>"
        VERBATIM)
endif()
add_test(NAME colosseum.qttest.tracker_import_preview
         COMMAND tst_tracker_import_preview)
set_tests_properties(colosseum.qttest.tracker_import_preview PROPERTIES
    LABELS "unit;qttest;tracker;import;conflict;recovery"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 60)

# Arc 35 Slice 5: consented export and crash-safe tracker delivery journal.
add_executable(tst_tracker_delivery
    auto/tracker_delivery/tst_tracker_delivery.cpp
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePaths.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ProfilePaths.h"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerTypes.cpp"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerTypes.h"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerConnectionStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerConnectionStore.h"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerConnectionService.cpp"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerConnectionService.h"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerMappingStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerMappingStore.h"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerDeliveryStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerDeliveryStore.h"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerScrobbleStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerScrobbleStore.h"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerScrobbleRuntime.cpp"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerScrobbleRuntime.h"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerSyncSettingsStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerSyncSettingsStore.h"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerCanonicalDeliverySource.cpp"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerCanonicalDeliverySource.h"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerDeliveryRuntime.cpp"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerDeliveryRuntime.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ActivityPlaybackTracker.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ActivityPlaybackTracker.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ActivityStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ActivityStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ActivityProjector.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ActivityProjector.h"
    "${COLOSSEUM_NATIVE_DIR}/account/ConsumptionHistoryBridge.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/ConsumptionHistoryBridge.h"
    "${COLOSSEUM_NATIVE_DIR}/account/HistoryStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/HistoryStore.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncOwnershipInventory.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncOwnershipInventory.h"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncPayloadFirewall.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/SyncPayloadFirewall.h"
    "${COLOSSEUM_NATIVE_DIR}/ProgressStore.h")
target_include_directories(tst_tracker_delivery PRIVATE
    "${COLOSSEUM_NATIVE_DIR}")
target_compile_definitions(tst_tracker_delivery PRIVATE
    COLOSSEUM_TRACKER_DELIVERY_TESTING=1)
target_link_libraries(tst_tracker_delivery PRIVATE
    Qt6::Core
    Qt6::Sql
    Qt6::Test)
set_target_properties(tst_tracker_delivery PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
if(WIN32)
    add_custom_command(TARGET tst_tracker_delivery POST_BUILD
        COMMAND ${CMAKE_COMMAND} -E copy_if_different
                "$<TARGET_FILE:Qt6::Core>"
                "$<TARGET_FILE:Qt6::Sql>"
                "$<TARGET_FILE:Qt6::Test>"
                "$<TARGET_FILE_DIR:tst_tracker_delivery>"
        VERBATIM)
    add_custom_command(TARGET tst_tracker_delivery POST_BUILD
        COMMAND ${CMAKE_COMMAND} -E make_directory
                "${CMAKE_CURRENT_BINARY_DIR}/../sqldrivers"
        COMMAND ${CMAKE_COMMAND} -E copy_if_different
                "$<TARGET_FILE:Qt6::QSQLiteDriverPlugin>"
                "${CMAKE_CURRENT_BINARY_DIR}/../sqldrivers/"
        VERBATIM)
endif()
add_test(NAME colosseum.qttest.tracker_delivery
         COMMAND tst_tracker_delivery)
set_tests_properties(colosseum.qttest.tracker_delivery PROPERTIES
    LABELS "unit;qttest;tracker;export;delivery;recovery"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 60)

# Arc 35 Slice 8/11: safe Connections projections, coverage currentness, and
# profile-private tracker state. No Arc 49 operation ownership.
add_executable(tst_tracker_sync_center
    auto/tracker_sync_center/tst_tracker_sync_center.cpp)
colosseum_add_tracker_sync_center_sources(tst_tracker_sync_center)
target_sources(tst_tracker_sync_center PRIVATE
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerConnectionService.cpp"
    "${COLOSSEUM_NATIVE_DIR}/trackers/TrackerConnectionService.h")
target_include_directories(tst_tracker_sync_center PRIVATE
    "${COLOSSEUM_NATIVE_DIR}")
target_compile_definitions(tst_tracker_sync_center PRIVATE
    COLOSSEUM_TRACKER_IMPORT_TESTING=1
    COLOSSEUM_TRACKER_MAPPING_TESTING=1
    COLOSSEUM_PROGRESS_STORE_TESTING=1)
target_link_libraries(tst_tracker_sync_center PRIVATE
    Qt6::Core
    Qt6::Test)
set_target_properties(tst_tracker_sync_center PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
if(WIN32)
    add_custom_command(TARGET tst_tracker_sync_center POST_BUILD
        COMMAND ${CMAKE_COMMAND} -E copy_if_different
                "$<TARGET_FILE:Qt6::Core>"
                "$<TARGET_FILE:Qt6::Test>"
                "$<TARGET_FILE_DIR:tst_tracker_sync_center>"
        VERBATIM)
endif()
add_test(NAME colosseum.qttest.tracker_sync_center
         COMMAND tst_tracker_sync_center)
set_tests_properties(colosseum.qttest.tracker_sync_center PROPERTIES
    LABELS "unit;qttest;tracker;sync-center"
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
    TIMEOUT 60)

foreach(_account_runtime_target IN ITEMS account_first_light tst_account_attachment_runtime)
    target_sources(${_account_runtime_target} PRIVATE
        "${COLOSSEUM_NATIVE_DIR}/account/AccountCredentialStoreFactory.cpp")
endforeach()

foreach(_tracker_profile_target IN ITEMS
        account_first_light
        reader2_profile_runtime_harness
        tst_privacy_policy
        tst_account_attachment_runtime
        tst_account_adoption
        tst_account_shared_pc
        tst_profile_activity_isolation
        tst_ratings_reviews_journey)
    colosseum_add_tracker_delivery_runtime_sources(${_tracker_profile_target})
endforeach()
# Edition-only target (does not exist in standard builds): same tracker
# delivery closure so the real ProfileStoreRuntime link-completes.
if(COLOSSEUM_NO_ACCOUNT_EDITION)
    target_sources(tst_no_account_runtime PRIVATE
        "${COLOSSEUM_NATIVE_DIR}/account/AccountCredentialStoreFactory.cpp")
    colosseum_add_tracker_delivery_runtime_sources(tst_no_account_runtime)
endif()

# B1 merged-tree transport ownership: master has additional focused catalogue
# targets in this directory. Match the native graph's transport dependencies
# without adding them to tests that do not compile a catalogue implementation.
get_property(_test_catalogue_targets DIRECTORY PROPERTY BUILDSYSTEM_TARGETS)
foreach(_test_catalogue_target IN LISTS _test_catalogue_targets)
    get_target_property(_test_catalogue_sources ${_test_catalogue_target} SOURCES)
    if("${_test_catalogue_sources}" MATCHES "engine/(MalCatalog|ImdbCatalog|ComicsCatalog)\\.cpp"
       AND NOT "${_test_catalogue_sources}" MATCHES "engine/CatalogRemote\\.cpp")
        target_sources(${_test_catalogue_target} PRIVATE
            "${COLOSSEUM_NATIVE_DIR}/engine/CatalogRemote.cpp"
            "${COLOSSEUM_NATIVE_DIR}/engine/CatalogRemote.h")
        list(APPEND _test_catalogue_sources "${COLOSSEUM_NATIVE_DIR}/engine/CatalogRemote.cpp")
    endif()
    if("${_test_catalogue_sources}" MATCHES "engine/(CatalogRemote|TankobanCatalog)\\.cpp")
        if(NOT "${_test_catalogue_sources}" MATCHES "engine/StaticCatalogueResolver\\.cpp")
            target_sources(${_test_catalogue_target} PRIVATE
                "${COLOSSEUM_NATIVE_DIR}/engine/StaticCatalogueResolver.cpp"
                "${COLOSSEUM_NATIVE_DIR}/engine/StaticCatalogueResolver.h")
        endif()
        target_link_libraries(${_test_catalogue_target} PRIVATE Qt6::Network)
    endif()
endforeach()

# Preserved Vinyl provider-independent contracts. No public provider or seed is run.
add_executable(music_torrent_matcher_harness
    music_torrent_matcher_harness.cpp
    "${COLOSSEUM_NATIVE_DIR}/torrent/MusicTorrentMatcher.cpp"
    "${COLOSSEUM_NATIVE_DIR}/torrent/MusicTorrentQueryPlanner.cpp")
target_include_directories(music_torrent_matcher_harness PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(music_torrent_matcher_harness PRIVATE Qt6::Core)
add_test(NAME colosseum.music_torrent_matcher COMMAND music_torrent_matcher_harness)
set_tests_properties(colosseum.music_torrent_matcher PROPERTIES LABELS "unit;vinyl" TIMEOUT 60)

add_executable(vinyl_stream_contracts vinyl-live/stream_contracts.cpp
    "${COLOSSEUM_NATIVE_DIR}/player/streamserver.cpp" "${COLOSSEUM_NATIVE_DIR}/player/streamserver.h")
target_include_directories(vinyl_stream_contracts PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(vinyl_stream_contracts PRIVATE Qt6::Core Qt6::Network Qt6::Test)
add_test(NAME colosseum.vinyl_stream_contracts COMMAND vinyl_stream_contracts)
set_tests_properties(colosseum.vinyl_stream_contracts PROPERTIES LABELS "unit;vinyl;stream" TIMEOUT 60)

add_executable(vinyl_torrent_provider_contracts vinyl-live/torrent_provider_contracts.cpp
    "${COLOSSEUM_NATIVE_DIR}/vinyl/VinylTorrentProvider.cpp" "${COLOSSEUM_NATIVE_DIR}/vinyl/VinylTorrentProvider.h"
    "${COLOSSEUM_NATIVE_DIR}/player/streamserver.cpp" "${COLOSSEUM_NATIVE_DIR}/player/streamserver.h"
    "${COLOSSEUM_NATIVE_DIR}/torrent/MusicTorrentMatcher.cpp" "${COLOSSEUM_NATIVE_DIR}/torrent/MusicTorrentQueryPlanner.cpp"
    "${COLOSSEUM_NATIVE_DIR}/torrent/TankorentSearchService.cpp" "${COLOSSEUM_NATIVE_DIR}/torrent/TankorentSearchService.h"
    "${COLOSSEUM_NATIVE_DIR}/torrent/TankorentWorkerIndexer.cpp" "${COLOSSEUM_NATIVE_DIR}/torrent/TankorentWorkerIndexer.h" "${COLOSSEUM_NATIVE_DIR}/torrent/TankorentSite.cpp" "${COLOSSEUM_NATIVE_DIR}/torrent/TankorentSite.h" "${COLOSSEUM_NATIVE_DIR}/torrent/TankorentHtml.cpp" "${COLOSSEUM_NATIVE_DIR}/torrent/TankorentHtml.h" "${COLOSSEUM_NATIVE_DIR}/torrent/TankorentSiteResolver.cpp" "${COLOSSEUM_NATIVE_DIR}/torrent/TankorentSiteResolver.h" "${COLOSSEUM_NATIVE_DIR}/torrent/TankorentSiteIndexer.cpp" "${COLOSSEUM_NATIVE_DIR}/torrent/TankorentSiteIndexer.h" "${COLOSSEUM_NATIVE_DIR}/torrent/TankorentSiteSync.cpp" "${COLOSSEUM_NATIVE_DIR}/torrent/TankorentSiteSync.h"
    "${COLOSSEUM_NATIVE_DIR}/torrent/TorrentIndexer.cpp" "${COLOSSEUM_NATIVE_DIR}/torrent/TorrentIndexer.h")
target_include_directories(vinyl_torrent_provider_contracts PRIVATE "${COLOSSEUM_NATIVE_DIR}")
include("${COLOSSEUM_NATIVE_DIR}/cmake/ColosseumLexbor.cmake")
target_link_libraries(vinyl_torrent_provider_contracts PRIVATE Qt6::Core Qt6::Network Qt6::Test colosseum_lexbor)
add_test(NAME colosseum.vinyl_torrent_provider_contracts COMMAND vinyl_torrent_provider_contracts)
set_tests_properties(colosseum.vinyl_torrent_provider_contracts PROPERTIES LABELS "unit;vinyl;torrent" TIMEOUT 60)

# Local source contract uses the same VaultIdentity implementation as the native app.
add_executable(vinyl_local_source_harness
    vinyl_local_source_harness.cpp
    "${COLOSSEUM_NATIVE_DIR}/vinyl/VinylLocalSource.h"
    "${COLOSSEUM_NATIVE_DIR}/vinyl/VinylLocalSource.cpp"
    "${COLOSSEUM_NATIVE_DIR}/vinyl/VinylMusicMetadata.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultIdentity.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultIdentity.cpp")
set_target_properties(vinyl_local_source_harness PROPERTIES AUTOMOC ON)
target_include_directories(vinyl_local_source_harness PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(vinyl_local_source_harness PRIVATE Qt6::Core Libmpv::Libmpv)
add_test(NAME colosseum.vinyl_local_source COMMAND vinyl_local_source_harness)
set_tests_properties(colosseum.vinyl_local_source PROPERTIES
    LABELS "unit;vinyl;local;identity" TIMEOUT 60)

set(VINYL_TEST_FFMPEG "" CACHE FILEPATH "ffmpeg used only to generate temporary Vinyl test audio")
add_executable(vinyl_catalogue_source_test
    vinyl-catalogue/tst_catalogue_source.cpp
    "${COLOSSEUM_NATIVE_DIR}/vinyl/VinylCatalogueSource.cpp"
    "${COLOSSEUM_NATIVE_DIR}/vinyl/VinylCatalogueSource.h"
    "${COLOSSEUM_NATIVE_DIR}/vinyl/VinylProvider.h"
    "${COLOSSEUM_NATIVE_DIR}/vinyl/VinylLocalSource.cpp"
    "${COLOSSEUM_NATIVE_DIR}/vinyl/VinylLocalSource.h"
    "${COLOSSEUM_NATIVE_DIR}/vinyl/VinylMusicMetadata.cpp"
    "${COLOSSEUM_NATIVE_DIR}/CollectionStore.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultIdentity.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultIdentity.h")
set_target_properties(vinyl_catalogue_source_test PROPERTIES AUTOMOC ON)
target_include_directories(vinyl_catalogue_source_test PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_compile_definitions(vinyl_catalogue_source_test PRIVATE VINYL_FAKE_TRANSPORT="${CMAKE_CURRENT_SOURCE_DIR}/vinyl-catalogue/fake_transport.py")
target_link_libraries(vinyl_catalogue_source_test PRIVATE colosseum_vinyl_backend Qt6::Core Qt6::Gui Qt6::Network Qt6::Test Libmpv::Libmpv)
if(MSVC)
    target_compile_options(vinyl_catalogue_source_test PRIVATE /utf-8)
endif()
add_test(NAME colosseum.vinyl_catalogue_source COMMAND vinyl_catalogue_source_test)
set_tests_properties(colosseum.vinyl_catalogue_source PROPERTIES TIMEOUT 60 LABELS "unit;vinyl;catalogue;native-adapter")
if(NOT VINYL_TEST_FFMPEG)
    find_program(_vinyl_test_ffmpeg NAMES ffmpeg ffmpeg.exe)
    if(_vinyl_test_ffmpeg)
        set(VINYL_TEST_FFMPEG "${_vinyl_test_ffmpeg}")
    endif()
endif()
add_executable(vinyl_tagged_import_harness
    vinyl-tagged-import/tst_vinyl_tagged_import.cpp
    "${COLOSSEUM_NATIVE_DIR}/vinyl/VinylLocalSource.cpp"
    "${COLOSSEUM_NATIVE_DIR}/vinyl/VinylLocalSource.h"
    "${COLOSSEUM_NATIVE_DIR}/vinyl/VinylMusicMetadata.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultIdentity.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultIdentity.h")
set_target_properties(vinyl_tagged_import_harness PROPERTIES AUTOMOC ON)
target_include_directories(vinyl_tagged_import_harness PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(vinyl_tagged_import_harness PRIVATE Qt6::Core Qt6::Test Libmpv::Libmpv)
add_test(NAME colosseum.vinyl_tagged_import COMMAND vinyl_tagged_import_harness)
set_tests_properties(colosseum.vinyl_tagged_import PROPERTIES
    LABELS "vinyl;local;metadata" TIMEOUT 120
    ENVIRONMENT "VINYL_TEST_FFMPEG=${VINYL_TEST_FFMPEG}")

# Local session state machine uses its dedicated fake MpvItem module only.
add_executable(vinyl_native_session_bridge
    vinyl-native-session-bridge/runner.cpp
    "${COLOSSEUM_NATIVE_DIR}/vinyl/VinylLocalSource.cpp"
    "${COLOSSEUM_NATIVE_DIR}/vinyl/VinylMusicMetadata.cpp"
    "${COLOSSEUM_NATIVE_DIR}/vinyl/VinylLocalSource.h"
    "${COLOSSEUM_NATIVE_DIR}/player/mpvitem.cpp"
    "${COLOSSEUM_NATIVE_DIR}/player/mpvitem.h"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultIdentity.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/VaultIdentity.h")
set_target_properties(vinyl_native_session_bridge PROPERTIES AUTOMOC ON)
target_include_directories(vinyl_native_session_bridge PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(vinyl_native_session_bridge PRIVATE colosseum_vinyl_app colosseum_vinyl_backend vinyl_test_activity_owners
    Qt6::Core Qt6::Qml Qt6::Quick Qt6::QuickTest MpvQt::MpvQt)
target_compile_definitions(vinyl_native_session_bridge PRIVATE
    VINYL_CONTRACT_IMPORTS="${CMAKE_CURRENT_SOURCE_DIR}/vinyl-local-session/imports")
if(MSVC)
    target_compile_options(vinyl_native_session_bridge PRIVATE /utf-8)
    target_compile_options(vinyl_local_source_harness PRIVATE /utf-8)
    target_compile_options(vinyl_tagged_import_harness PRIVATE /utf-8)
endif()
add_test(NAME colosseum.qml.vinyl_native_session_bridge
    COMMAND vinyl_native_session_bridge
        -input "${CMAKE_CURRENT_SOURCE_DIR}/vinyl-native-session-bridge"
        -import "${CMAKE_CURRENT_SOURCE_DIR}/vinyl-local-session/imports")
set_tests_properties(colosseum.qml.vinyl_native_session_bridge PROPERTIES
    LABELS "qml;vinyl;local;native-adapter"
    ENVIRONMENT "QT_QPA_PLATFORM=offscreen;QT_FORCE_STDERR_LOGGING=1;QT_QUICK_CONTROLS_STYLE=Basic"
    TIMEOUT 60)
add_test(NAME colosseum.qml.vinyl_next_preparation
    COMMAND vinyl_native_session_bridge
        -input "${CMAKE_CURRENT_SOURCE_DIR}/vinyl-next-preparation"
        -import "${CMAKE_CURRENT_SOURCE_DIR}/vinyl-local-session/imports")
set_tests_properties(colosseum.qml.vinyl_next_preparation PROPERTIES
    LABELS "unit;qml;vinyl;native-adapter" TIMEOUT 120
    ENVIRONMENT "QT_QPA_PLATFORM=offscreen;QT_QUICK_BACKEND=software;QT_FORCE_STDERR_LOGGING=1;QT_QUICK_CONTROLS_STYLE=Basic")
add_test(NAME colosseum.qml.vinyl_continue_restore_native
    COMMAND vinyl_native_session_bridge
        -input "${CMAKE_CURRENT_SOURCE_DIR}/vinyl-native-session-bridge/tst_continue_restore.qml"
        -import "${CMAKE_CURRENT_SOURCE_DIR}/vinyl-local-session/imports")
set_tests_properties(colosseum.qml.vinyl_continue_restore_native PROPERTIES
    LABELS "unit;qml;vinyl;local;native-adapter" TIMEOUT 120
    ENVIRONMENT "QT_QPA_PLATFORM=offscreen;QT_QUICK_BACKEND=software;QT_FORCE_STDERR_LOGGING=1;QT_QUICK_CONTROLS_STYLE=Basic")
add_test(NAME colosseum.qml.vinyl_live_world_native
    COMMAND vinyl_native_session_bridge
        -input "${CMAKE_CURRENT_SOURCE_DIR}/vinyl-local-session/tst_live_world.qml")
add_test(NAME colosseum.qml.vinyl_house_runtime_native
    COMMAND vinyl_native_session_bridge
        -input "${CMAKE_CURRENT_SOURCE_DIR}/vinyl-local-session/tst_house_shell.qml")
set_tests_properties(colosseum.qml.vinyl_house_runtime_native PROPERTIES
    LABELS "unit;qml;vinyl;native-adapter" TIMEOUT 60
    ENVIRONMENT "QT_QPA_PLATFORM=offscreen;QT_QUICK_BACKEND=software;QT_FORCE_STDERR_LOGGING=1;QT_QUICK_CONTROLS_STYLE=Basic")
# Vinyl never shows a text notification: this guard walks every visible text on every route.
add_test(NAME colosseum.qml.vinyl_no_text_notices_native
    COMMAND vinyl_native_session_bridge
        -input "${CMAKE_CURRENT_SOURCE_DIR}/vinyl-local-session/tst_no_text_notices.qml")
set_tests_properties(colosseum.qml.vinyl_no_text_notices_native PROPERTIES
    LABELS "unit;qml;vinyl;native-adapter;guard" TIMEOUT 120
    ENVIRONMENT "QT_QPA_PLATFORM=offscreen;QT_QUICK_BACKEND=software;QT_FORCE_STDERR_LOGGING=1;QT_QUICK_CONTROLS_STYLE=Basic")
add_test(NAME colosseum.qml.vinyl_personal_library_native
    COMMAND vinyl_native_session_bridge
        -input "${CMAKE_CURRENT_SOURCE_DIR}/vinyl-local-session/tst_personal_library.qml")
add_test(NAME colosseum.qml.vinyl_home_native
    COMMAND vinyl_native_session_bridge
        -input "${CMAKE_CURRENT_SOURCE_DIR}/vinyl-local-session/tst_home_flow.qml")
add_test(NAME colosseum.qml.vinyl_personalized_home_native
    COMMAND vinyl_native_session_bridge
         -input "${CMAKE_CURRENT_SOURCE_DIR}/vinyl-local-session/tst_personalized_home.qml")
set_tests_properties(colosseum.qml.vinyl_personalized_home_native PROPERTIES
    LABELS "unit;qml;vinyl;recommendations;native-adapter" TIMEOUT 90
    ENVIRONMENT "QT_QPA_PLATFORM=offscreen;QT_FORCE_STDERR_LOGGING=1;QT_QUICK_CONTROLS_STYLE=Basic")
foreach(onboarding_case IN ITEMS artist_onboarding artist_onboarding_service)
    add_test(NAME colosseum.qml.vinyl_${onboarding_case}_native COMMAND vinyl_native_session_bridge
        -input "${CMAKE_CURRENT_SOURCE_DIR}/vinyl-local-session/tst_${onboarding_case}.qml")
    set_tests_properties(colosseum.qml.vinyl_${onboarding_case}_native PROPERTIES
        ENVIRONMENT "QT_QPA_PLATFORM=offscreen;QT_FORCE_STDERR_LOGGING=1;QT_QUICK_CONTROLS_STYLE=Basic"
        TIMEOUT 120 LABELS "unit;vinyl;qml;onboarding")
endforeach()
add_test(NAME colosseum.qml.vinyl_discovery_native
    COMMAND vinyl_native_session_bridge
        -input "${CMAKE_CURRENT_SOURCE_DIR}/vinyl-local-session/tst_discovery.qml")
add_test(NAME colosseum.qml.vinyl_catalogue_pages_native
    COMMAND vinyl_native_session_bridge
        -input "${CMAKE_CURRENT_SOURCE_DIR}/vinyl-local-session/tst_catalogue_pages.qml")
add_test(NAME colosseum.qml.vinyl_youtube_browse_native
    COMMAND vinyl_native_session_bridge
        -input "${CMAKE_CURRENT_SOURCE_DIR}/vinyl-native-session-bridge/tst_youtube_browse.qml"
        -import "${CMAKE_CURRENT_SOURCE_DIR}/vinyl-local-session/imports")
set_tests_properties(colosseum.qml.vinyl_youtube_browse_native PROPERTIES
    LABELS "unit;qml;vinyl;catalogue;native-adapter" TIMEOUT 120
    ENVIRONMENT "QT_QPA_PLATFORM=offscreen;QT_QUICK_BACKEND=software;QT_FORCE_STDERR_LOGGING=1;QT_QUICK_CONTROLS_STYLE=Basic")
add_test(NAME colosseum.qml.vinyl_music_discover_native
    COMMAND vinyl_native_session_bridge
        -input "${CMAKE_CURRENT_SOURCE_DIR}/vinyl-native-session-bridge/tst_music_discover.qml"
        -import "${CMAKE_CURRENT_SOURCE_DIR}/vinyl-local-session/imports")
set_tests_properties(colosseum.qml.vinyl_music_discover_native PROPERTIES
    LABELS "unit;qml;vinyl;catalogue;native-adapter" TIMEOUT 120
    ENVIRONMENT "QT_QPA_PLATFORM=offscreen;QT_QUICK_BACKEND=software;QT_FORCE_STDERR_LOGGING=1;QT_QUICK_CONTROLS_STYLE=Basic")
foreach(vinyl_playback_case IN ITEMS player_seek playback_queue playback_actions)
    add_test(NAME colosseum.qml.vinyl_${vinyl_playback_case}_native
        COMMAND vinyl_native_session_bridge
            -input "${CMAKE_CURRENT_SOURCE_DIR}/vinyl-local-session/tst_${vinyl_playback_case}.qml")
    set_tests_properties(colosseum.qml.vinyl_${vinyl_playback_case}_native PROPERTIES
        LABELS "unit;qml;vinyl;playback;native-adapter" TIMEOUT 120
        ENVIRONMENT "QT_QPA_PLATFORM=offscreen;QT_FORCE_STDERR_LOGGING=1;QT_QUICK_CONTROLS_STYLE=Basic")
endforeach()
set_tests_properties(colosseum.qml.vinyl_catalogue_pages_native PROPERTIES
    LABELS "unit;qml;vinyl;catalogue;native-adapter" TIMEOUT 90
    ENVIRONMENT "QT_QPA_PLATFORM=offscreen;QT_FORCE_STDERR_LOGGING=1;QT_QUICK_CONTROLS_STYLE=Basic")
set_tests_properties(colosseum.qml.vinyl_discovery_native PROPERTIES
    LABELS "unit;qml;vinyl;catalogue;native-adapter" TIMEOUT 60
    ENVIRONMENT "QT_QPA_PLATFORM=offscreen;QT_FORCE_STDERR_LOGGING=1;QT_QUICK_CONTROLS_STYLE=Basic")
# Complete offscreen run: 65.7 seconds; allow ~34 seconds of scheduling margin.
set_tests_properties(colosseum.qml.vinyl_home_native PROPERTIES
    LABELS "unit;qml;vinyl;local;native-adapter" TIMEOUT 100
    ENVIRONMENT "QT_QPA_PLATFORM=offscreen;QT_FORCE_STDERR_LOGGING=1;QT_QUICK_CONTROLS_STYLE=Basic")
set_tests_properties(colosseum.qml.vinyl_personal_library_native PROPERTIES
    LABELS "unit;qml;vinyl;local;native-adapter" TIMEOUT 180
    ENVIRONMENT "QT_QPA_PLATFORM=offscreen;QT_FORCE_STDERR_LOGGING=1;QT_QUICK_CONTROLS_STYLE=Basic")
set_tests_properties(colosseum.qml.vinyl_live_world_native PROPERTIES
    LABELS "unit;qml;vinyl;local;native-adapter" TIMEOUT 295
    ENVIRONMENT "QML_XHR_ALLOW_FILE_READ=1;QT_FORCE_STDERR_LOGGING=1;QT_QUICK_CONTROLS_STYLE=Basic")

add_test(NAME colosseum.qml.vinyl_helper_warmup_native
    COMMAND vinyl_native_session_bridge
        -input "${CMAKE_CURRENT_SOURCE_DIR}/vinyl-native-session-bridge/tst_helper_warmup.qml"
        -import "${CMAKE_CURRENT_SOURCE_DIR}/vinyl-local-session/imports")
add_test(NAME colosseum.qml.vinyl_cached_recommendation_playback_native
    COMMAND vinyl_native_session_bridge
        -input "${CMAKE_CURRENT_SOURCE_DIR}/vinyl-native-session-bridge/tst_cached_recommendation_playback.qml"
        -import "${CMAKE_CURRENT_SOURCE_DIR}/vinyl-local-session/imports")
add_test(NAME colosseum.qml.vinyl_local_navigation_native
    COMMAND vinyl_native_session_bridge
        -input "${CMAKE_CURRENT_SOURCE_DIR}/vinyl-local-session/tst_local_navigation.qml"
        -import "${CMAKE_CURRENT_SOURCE_DIR}/vinyl-local-session/imports")
add_test(NAME colosseum.qml.vinyl_session_storage_seams_native
    COMMAND vinyl_native_session_bridge
        -input "${CMAKE_CURRENT_SOURCE_DIR}/vinyl-local-session/tst_session_storage_seams.qml"
        -import "${CMAKE_CURRENT_SOURCE_DIR}/vinyl-local-session/imports")
add_test(NAME colosseum.qml.vinyl_local_queue_panel_native
    COMMAND vinyl_native_session_bridge
        -input "${CMAKE_CURRENT_SOURCE_DIR}/vinyl-local-session/tst_queue_panel.qml"
        -import "${CMAKE_CURRENT_SOURCE_DIR}/vinyl-local-session/imports")
set_tests_properties(
    colosseum.qml.vinyl_helper_warmup_native
    colosseum.qml.vinyl_cached_recommendation_playback_native
    colosseum.qml.vinyl_local_navigation_native
    colosseum.qml.vinyl_session_storage_seams_native
    colosseum.qml.vinyl_local_queue_panel_native
    PROPERTIES LABELS "unit;qml;vinyl;native-adapter" TIMEOUT 120
        ENVIRONMENT "QT_QPA_PLATFORM=offscreen;QT_QUICK_BACKEND=software;QT_FORCE_STDERR_LOGGING=1;QT_QUICK_CONTROLS_STYLE=Basic")

# Each navigation case tears down native services; the full data-driven suite
# takes about 175 seconds on the offscreen Windows runner.
set_tests_properties(colosseum.qml.vinyl_local_navigation_native PROPERTIES TIMEOUT 240)

add_test(NAME colosseum.qml.vinyl_v1_home_actions_native
    COMMAND vinyl_native_session_bridge
        -input "${CMAKE_CURRENT_SOURCE_DIR}/vinyl-local-session/tst_v1_home_actions.qml"
        -import "${CMAKE_CURRENT_SOURCE_DIR}/vinyl-local-session/imports")
set_tests_properties(colosseum.qml.vinyl_v1_home_actions_native PROPERTIES
    LABELS "unit;qml;vinyl;native-adapter" TIMEOUT 180
    ENVIRONMENT "QT_QPA_PLATFORM=offscreen;QT_QUICK_BACKEND=software;QT_FORCE_STDERR_LOGGING=1;QT_QUICK_CONTROLS_STYLE=Basic")

foreach(vinyl_v1_component IN ITEMS hero crate_spin library_projection library_tab v1_shell home_loading resolver_card)
    add_test(NAME colosseum.qml.vinyl_${vinyl_v1_component}
        COMMAND colosseum_qml_tests -input "${CMAKE_CURRENT_SOURCE_DIR}/qml/tst_vinyl_${vinyl_v1_component}.qml")
    set_tests_properties(colosseum.qml.vinyl_${vinyl_v1_component} PROPERTIES
        LABELS "unit;qml;vinyl" TIMEOUT 300
        ENVIRONMENT "QT_QPA_PLATFORM=offscreen;QT_QUICK_BACKEND=software;QT_FORCE_STDERR_LOGGING=1;QT_QUICK_CONTROLS_STYLE=Basic")
endforeach()

# These contracts now instantiate the native Vinyl facade and services.
# Reuse the Vinyl runner's production registrations and isolated local fixtures.
add_test(NAME colosseum.qml.vinyl_local_session
    COMMAND vinyl_native_session_bridge
        -input "${CMAKE_CURRENT_SOURCE_DIR}/vinyl-local-session"
        -import "${CMAKE_CURRENT_SOURCE_DIR}/vinyl-local-session/imports")
set_tests_properties(colosseum.qml.vinyl_local_session PROPERTIES
    LABELS "qml;vinyl;local;session"
    ENVIRONMENT "QT_QPA_PLATFORM=offscreen;QT_FORCE_STDERR_LOGGING=1;QT_QUICK_CONTROLS_STYLE=Basic"
    TIMEOUT 120)

find_program(COLOSSEUM_VINYL_TEST_NODE NAMES node)
if(COLOSSEUM_VINYL_TEST_NODE)
    add_test(NAME colosseum.vinyl_shell_back
        COMMAND "${COLOSSEUM_VINYL_TEST_NODE}" "${CMAKE_CURRENT_SOURCE_DIR}/vinyl_shell_back_test.mjs")
    set_tests_properties(colosseum.vinyl_shell_back PROPERTIES
        LABELS "unit;vinyl;shell" TIMEOUT 30)
    foreach(vinyl_script IN ITEMS continue_opening direct_video_open shell_presentation video_presentation shell_lifecycle audiobook_handoff)
        add_test(NAME colosseum.vinyl_${vinyl_script}
            COMMAND "${COLOSSEUM_VINYL_TEST_NODE}"
                "${CMAKE_CURRENT_SOURCE_DIR}/vinyl_${vinyl_script}_test.mjs")
        set_tests_properties(colosseum.vinyl_${vinyl_script} PROPERTIES
            LABELS "unit;vinyl;shell" TIMEOUT 30)
    endforeach()
endif()

# Shared search privacy scope contract; static Node assertions, no native UI claim.
if(COLOSSEUM_VINYL_TEST_NODE)
    add_test(NAME colosseum.vinyl_search_privacy
        COMMAND "${COLOSSEUM_VINYL_TEST_NODE}"
            "${CMAKE_CURRENT_SOURCE_DIR}/vinyl_search_privacy_test.mjs"
            "${CMAKE_CURRENT_SOURCE_DIR}/..")
    set_tests_properties(colosseum.vinyl_search_privacy PROPERTIES
        LABELS "unit;vinyl;privacy" TIMEOUT 30)
endif()

# Integration safety of dormant worlds uses the production owners, not provider journeys.
foreach(variant development qualification shipping_disabled)
    add_executable(vinyl_availability_${variant} vinyl_availability_harness.cpp)
    target_include_directories(vinyl_availability_${variant} PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}/../native")
    target_link_libraries(vinyl_availability_${variant} PRIVATE Qt6::Core)
    if(variant STREQUAL "shipping_disabled")
        target_compile_definitions(vinyl_availability_${variant} PRIVATE
            COLOSSEUM_VINYL_IN_APP=0 COLOSSEUM_ENABLE_VINYL_QUALIFICATION=1)
    else()
        target_compile_definitions(vinyl_availability_${variant} PRIVATE COLOSSEUM_VINYL_IN_APP=1)
        if(variant STREQUAL "qualification")
            target_compile_definitions(vinyl_availability_${variant} PRIVATE COLOSSEUM_ENABLE_VINYL_QUALIFICATION=1)
        endif()
    endif()
    add_test(NAME colosseum.vinyl_availability_${variant} COMMAND vinyl_availability_${variant})
    set_tests_properties(colosseum.vinyl_availability_${variant} PROPERTIES LABELS "unit;vinyl")
endforeach()
find_package(Qt6 REQUIRED COMPONENTS Test)
foreach(owner runtime operations)
    add_executable(feria_${owner}_integration_test feria_${owner}_test.cpp
        "${CMAKE_CURRENT_SOURCE_DIR}/../native/SessionStore.h")
    target_include_directories(feria_${owner}_integration_test PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}/../native")
    target_link_libraries(feria_${owner}_integration_test PRIVATE feria_discovery Qt6::Test)
endforeach()
# The donor's unsafe-fence negative control needs its separate FERIA_TEST_CONTROLS
# library. Production-owner integration runs all fourteen ordinary contract cases.
add_test(NAME colosseum.feria_runtime_integration COMMAND feria_runtime_integration_test
    testIdentitySurvivesNavigationAndAllowsDuplicateUrls
    testLifecyclePhasesFollowEngineAndCanonicalClose
    testWorkIsBoundToDocumentAndRedeemsOnce
    testRendererLossStartsNewEngineGeneration
    testAccountSwitchRejectsOldWorkAndCommands
    testReplacementInstanceFencesPreviousView
    testViewIsNeverReboundAndActivityHasOneView
    testCommandsRequireCurrentLeaseAndPhase
    testNavigateIsValidatedBeforeDispatch
    testCloseWithoutEngineUsesTheCloseLedger
    testOpenIsValidatedAndKeepsOpenOrSwitch
    testViewsRetireBeforeProfiles
    testShutdownRefusesWorkAndRunsAdapterOnce
    testAdmissionIsRefusedOffTheOwnerThread)
add_test(NAME colosseum.feria_operations_integration COMMAND feria_operations_integration_test)

# M0F: the same native facade and existing player implementation used by the app.
if(TARGET colosseum_vinyl_app)
    foreach(vinyl_check IN ITEMS facade mpv_events)
        if(vinyl_check STREQUAL "facade")
            set(vinyl_check_source "${CMAKE_CURRENT_SOURCE_DIR}/vinyl-native-facade/test_facade.cpp")
        else()
            set(vinyl_check_source "${CMAKE_CURRENT_SOURCE_DIR}/auto/player/tst_mpvitem_native_events.cpp")
        endif()
        add_executable(tst_vinyl_native_${vinyl_check} "${vinyl_check_source}"
            "${COLOSSEUM_NATIVE_DIR}/player/mpvitem.cpp"
            "${COLOSSEUM_NATIVE_DIR}/player/mpvitem.h"
            "${COLOSSEUM_NATIVE_DIR}/player/mpvproperties.h")
        target_include_directories(tst_vinyl_native_${vinyl_check} PRIVATE "${COLOSSEUM_NATIVE_DIR}")
        target_compile_definitions(tst_vinyl_native_${vinyl_check} PRIVATE
            VAULT_FIXTURES_DIR="${CMAKE_CURRENT_SOURCE_DIR}/fixtures/vault")
        target_link_libraries(tst_vinyl_native_${vinyl_check} PRIVATE
            colosseum_vinyl_app colosseum_vinyl_backend vinyl_test_activity_owners
            Qt6::Core Qt6::Gui Qt6::Network Qt6::Quick Qt6::Test MpvQt::MpvQt)
        set_target_properties(tst_vinyl_native_${vinyl_check} PROPERTIES
            RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
        add_test(NAME colosseum.qttest.vinyl_native_${vinyl_check}
            COMMAND tst_vinyl_native_${vinyl_check})
        set_tests_properties(colosseum.qttest.vinyl_native_${vinyl_check} PROPERTIES
            LABELS "vinyl;qttest" TIMEOUT 45
            ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1"
            ENVIRONMENT_MODIFICATION "PATH=path_list_prepend:$<TARGET_FILE_DIR:Qt6::Core>")
    endforeach()
    set_tests_properties(colosseum.qttest.vinyl_native_facade PROPERTIES
        LABELS "unit;vinyl;qttest")
    set_tests_properties(colosseum.qttest.vinyl_native_mpv_events PROPERTIES
        ENVIRONMENT "QT_QPA_PLATFORM=offscreen;QT_QUICK_BACKEND=software;QT_FORCE_STDERR_LOGGING=1")
endif()

add_executable(vinyl_personal_library_contracts vinyl_personal_library_harness.cpp
    "${COLOSSEUM_NATIVE_DIR}/CollectionStore.h"
    "${COLOSSEUM_NATIVE_DIR}/player/mpvitem.cpp" "${COLOSSEUM_NATIVE_DIR}/player/mpvitem.h")
set_target_properties(vinyl_personal_library_contracts PROPERTIES AUTOMOC ON)
target_include_directories(vinyl_personal_library_contracts PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(vinyl_personal_library_contracts PRIVATE colosseum_vinyl_app vinyl_test_activity_owners Qt6::Test Qt6::Quick MpvQt::MpvQt)
add_test(NAME colosseum.vinyl_personal_library COMMAND vinyl_personal_library_contracts)
set_tests_properties(colosseum.vinyl_personal_library PROPERTIES LABELS "unit;vinyl;personal;qttest" TIMEOUT 45
    ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1")

# Recommendation backend contract mains remain standalone executables.
add_executable(vinyl_be1_contract_test
    "${COLOSSEUM_NATIVE_DIR}/vinyl/backend/be1-recommendation-candidate-prototype/test_recommendation_candidate_contract.cpp")
target_link_libraries(vinyl_be1_contract_test PRIVATE colosseum_vinyl_backend Qt6::Core)
add_test(NAME colosseum.vinyl_be1_contract COMMAND vinyl_be1_contract_test)

add_executable(vinyl_be2_state_test
    "${COLOSSEUM_NATIVE_DIR}/vinyl/backend/be2-feedback-taste-state-prototype/test_feedback_taste_state.cpp")
target_link_libraries(vinyl_be2_state_test PRIVATE colosseum_vinyl_backend Qt6::Core)
add_test(NAME colosseum.vinyl_be2_state COMMAND vinyl_be2_state_test)

add_executable(vinyl_be2_persistence_test
    "${COLOSSEUM_NATIVE_DIR}/vinyl/backend/be2-feedback-taste-state-prototype/test_feedback_taste_persistence.cpp")
target_link_libraries(vinyl_be2_persistence_test PRIVATE colosseum_vinyl_backend Qt6::Core)
add_test(NAME colosseum.vinyl_be2_persistence COMMAND vinyl_be2_persistence_test)

add_executable(vinyl_derivation_test
    "${COLOSSEUM_NATIVE_DIR}/vinyl/backend/be-derivation-prototype/test_recommendation_derivation.cpp")
target_link_libraries(vinyl_derivation_test PRIVATE colosseum_vinyl_backend Qt6::Core)
add_test(NAME colosseum.vinyl_derivation COMMAND vinyl_derivation_test)

add_executable(vinyl_be3_ranker_test
    "${COLOSSEUM_NATIVE_DIR}/vinyl/backend/be3-deterministic-ranker-prototype/test_deterministic_ranker.cpp")
target_link_libraries(vinyl_be3_ranker_test PRIVATE colosseum_vinyl_backend Qt6::Core)
add_test(NAME colosseum.vinyl_be3_ranker COMMAND vinyl_be3_ranker_test)

add_executable(vinyl_recommendation_contracts_test vinyl_recommendation_contracts.cpp)
add_executable(vinyl_recommendation_service_test vinyl_recommendation_service_test.cpp
    "${COLOSSEUM_NATIVE_DIR}/vinyl/VinylProvider.h")
add_executable(vinyl_source_pool_test tst_vinyl_source_pool.cpp
    "${COLOSSEUM_NATIVE_DIR}/vinyl/VinylProvider.h")

add_executable(vinyl_home_listening_test vinyl_home_listening_test.cpp
    "${COLOSSEUM_NATIVE_DIR}/vinyl/VinylHomeListening.cpp")
set_target_properties(vinyl_home_listening_test PROPERTIES AUTOMOC ON)
target_include_directories(vinyl_home_listening_test PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(vinyl_home_listening_test PRIVATE Qt6::Core Qt6::Qml Qt6::Test)
if(MSVC)
    target_compile_options(vinyl_home_listening_test PRIVATE /utf-8)
endif()
add_test(NAME colosseum.vinyl_home_listening COMMAND vinyl_home_listening_test)
# Three real-clock regressions alone wait over one minute in total.
set_tests_properties(colosseum.vinyl_home_listening PROPERTIES LABELS "vinyl;home;unit" TIMEOUT 120)
target_sources(vinyl_recommendation_service_test PRIVATE
    "${COLOSSEUM_NATIVE_DIR}/vinyl/VinylRecommendationService.cpp"
    "${COLOSSEUM_NATIVE_DIR}/vinyl/VinylRecommendationService.h"
    "${COLOSSEUM_NATIVE_DIR}/vinyl/VinylRecommendationHome.cpp"
    "${COLOSSEUM_NATIVE_DIR}/vinyl/VinylHomeListening.cpp"
    "${COLOSSEUM_NATIVE_DIR}/vinyl/VinylRecommendationHistory.cpp")
set_target_properties(vinyl_recommendation_service_test PROPERTIES AUTOMOC ON)
target_include_directories(vinyl_recommendation_service_test PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(vinyl_recommendation_service_test PRIVATE colosseum_vinyl_backend vinyl_test_activity_owners Qt6::Qml Qt6::Test)
add_test(NAME colosseum.vinyl_recommendation_service COMMAND vinyl_recommendation_service_test)
set_tests_properties(colosseum.vinyl_recommendation_service PROPERTIES ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1" LABELS "vinyl;recommendations;unit" TIMEOUT 60)
if(MSVC)
    target_compile_options(vinyl_recommendation_service_test PRIVATE /utf-8)
endif()
set_target_properties(vinyl_recommendation_contracts_test PROPERTIES AUTOMOC ON)
target_include_directories(vinyl_recommendation_contracts_test PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(vinyl_recommendation_contracts_test PRIVATE colosseum_vinyl_backend Qt6::Test)
add_test(NAME colosseum.vinyl_recommendation_contracts COMMAND vinyl_recommendation_contracts_test)
set_target_properties(vinyl_source_pool_test PROPERTIES AUTOMOC ON)
target_include_directories(vinyl_source_pool_test PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(vinyl_source_pool_test PRIVATE colosseum_vinyl_backend Qt6::Test)
add_test(NAME colosseum.vinyl_source_pool COMMAND vinyl_source_pool_test)
set_tests_properties(
    colosseum.vinyl_be1_contract colosseum.vinyl_be2_state colosseum.vinyl_be2_persistence
    colosseum.vinyl_derivation colosseum.vinyl_be3_ranker colosseum.vinyl_recommendation_contracts
    colosseum.vinyl_source_pool
    PROPERTIES ENVIRONMENT "QT_FORCE_STDERR_LOGGING=1" LABELS "vinyl;recommendations;unit" TIMEOUT 60)

if(MSVC)
    foreach(vinyl_recommendation_target IN ITEMS
            vinyl_be1_contract_test
            vinyl_be2_state_test
            vinyl_be2_persistence_test
            vinyl_derivation_test
            vinyl_be3_ranker_test
            vinyl_recommendation_contracts_test
            vinyl_source_pool_test)
        target_compile_options(${vinyl_recommendation_target} PRIVATE /utf-8)
    endforeach()
endif()

# Account vault consumers share the platform-selected implementation.
get_property(_account_vault_test_targets DIRECTORY PROPERTY BUILDSYSTEM_TARGETS)
foreach(_account_vault_test_target IN LISTS _account_vault_test_targets)
    get_target_property(_account_vault_sources ${_account_vault_test_target} SOURCES)
    if("${_account_vault_sources}" MATCHES "account/(AccountCredentialStoreFactory\\.cpp|WindowsAccountCredentialStore\\.h)")
        target_link_libraries(${_account_vault_test_target} PRIVATE colosseum_account_credentials)
    endif()
endforeach()
add_executable(tst_account_secure_storage account_secure_storage/tst_account_secure_storage.cpp
    "${COLOSSEUM_NATIVE_DIR}/account/AccountCredentialStoreFactory.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/AndroidAccountCredentialStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/account/AndroidJniSecureStorageBackend.cpp"
    "${COLOSSEUM_NATIVE_DIR}/platform/PlatformKind.cpp")
if(WIN32)
    target_sources(tst_account_secure_storage PRIVATE "${COLOSSEUM_NATIVE_DIR}/account/WindowsAccountSensitiveClipboard.cpp")
    target_link_libraries(tst_account_secure_storage PRIVATE User32)
endif()
target_link_libraries(tst_account_secure_storage PRIVATE colosseum_account_credentials Qt6::Test)
add_test(NAME colosseum.qttest.account_secure_storage COMMAND tst_account_secure_storage)
set_tests_properties(colosseum.qttest.account_secure_storage PROPERTIES LABELS "unit;account;security")
# Profile-owned local named collections: atomic persistence and draft contracts.
add_subdirectory(named_collections)

add_subdirectory(collections_identity)
add_subdirectory(collections_qml)
add_subdirectory(collections_runtime)

# Native plugins are shipped by the Windows and Linux app builds.
if(TARGET colosseum_nuvio AND TARGET Qt6::Test)
    foreach(test_name IN ITEMS nuvio_repository_store_test nuvio_plugin_host_test
                               nuvio_source_resolver_test)
        add_executable(${test_name} ${test_name}.cpp)
        target_include_directories(${test_name} PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}/../native")
        target_link_libraries(${test_name} PRIVATE colosseum_nuvio Qt6::Test)
        add_test(NAME colosseum.${test_name} COMMAND ${test_name})
    endforeach()
    add_dependencies(nuvio_plugin_host_test colosseum-nuvio-host)
    set_tests_properties(colosseum.nuvio_plugin_host_test PROPERTIES
        ENVIRONMENT "COLOSSEUM_NUVIO_TEST_WORKER=$<TARGET_FILE:colosseum-nuvio-host>")
endif()

# Deterministic subprocess reuse/preemption; no network or application profile.
add_executable(tst_vinyl_resolver_addon tst_vinyl_resolver_addon.cpp
    "${COLOSSEUM_NATIVE_DIR}/engine/ExtensionsStore.cpp"
    "${COLOSSEUM_NATIVE_DIR}/engine/ExtensionsStore.h"
    "${COLOSSEUM_NATIVE_DIR}/update/UpdateTrust.cpp"
    "${COLOSSEUM_NATIVE_DIR}/vinyl/VinylProvider.h"
    "${COLOSSEUM_NATIVE_DIR}/vinyl/VinylResolverAddon.cpp"
    "${COLOSSEUM_NATIVE_DIR}/vinyl/VinylResolverAddon.h")
set_target_properties(tst_vinyl_resolver_addon PROPERTIES AUTOMOC ON)
target_include_directories(tst_vinyl_resolver_addon PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(tst_vinyl_resolver_addon PRIVATE
    colosseum_vinyl_backend Qt6::Core Qt6::Network Qt6::Test colosseum_update_crypto)
if(MSVC)
    target_compile_options(tst_vinyl_resolver_addon PRIVATE /utf-8)
endif()
add_test(NAME colosseum.vinyl_resolver_addon COMMAND tst_vinyl_resolver_addon)
set_tests_properties(colosseum.vinyl_resolver_addon PROPERTIES LABELS "unit;vinyl;network" TIMEOUT 120)

add_executable(vinyl_provider_lifecycle_test vinyl_provider_lifecycle_test.cpp
    "${COLOSSEUM_NATIVE_DIR}/vinyl/VinylProvider.h")
set_target_properties(vinyl_provider_lifecycle_test PROPERTIES AUTOMOC ON)
target_include_directories(vinyl_provider_lifecycle_test PRIVATE "${COLOSSEUM_NATIVE_DIR}")
target_link_libraries(vinyl_provider_lifecycle_test PRIVATE colosseum_vinyl_backend Qt6::Core Qt6::Test)
target_compile_definitions(vinyl_provider_lifecycle_test PRIVATE
    VINYL_LIFECYCLE_HELPER="${CMAKE_CURRENT_SOURCE_DIR}/vinyl-provider-lifecycle/provider.py")
find_package(Python3 QUIET COMPONENTS Interpreter)
if(Python3_Interpreter_FOUND AND Python3_VERSION VERSION_GREATER_EQUAL 3.11)
    add_test(NAME colosseum.player.mpv_runtime COMMAND "${Python3_EXECUTABLE}" -B
        "${CMAKE_CURRENT_SOURCE_DIR}/test_windows_mpv_runtime.py")
    set_tests_properties(colosseum.player.mpv_runtime PROPERTIES LABELS "unit;player" TIMEOUT 30)
endif()
if(Python3_Interpreter_FOUND)
    set_property(TEST colosseum.vinyl_source_pool colosseum.vinyl_recommendation_service APPEND PROPERTY ENVIRONMENT
        "COLOSSEUM_VINYL_PYTHON=${Python3_EXECUTABLE}")
    set_tests_properties(colosseum.vinyl_recommendation_service PROPERTIES TIMEOUT 180)
    set_property(TEST colosseum.vinyl_catalogue_source APPEND PROPERTY ENVIRONMENT
        "COLOSSEUM_VINYL_PYTHON=${Python3_EXECUTABLE}")
    add_test(NAME colosseum.vinyl_provider_lifecycle COMMAND vinyl_provider_lifecycle_test)
    set_tests_properties(colosseum.vinyl_provider_lifecycle PROPERTIES LABELS "vinyl;provider;unit" TIMEOUT 60
        ENVIRONMENT "COLOSSEUM_VINYL_PYTHON=${Python3_EXECUTABLE}")
    add_test(NAME colosseum.vinyl_music_discover_provider
        COMMAND "${Python3_EXECUTABLE}" "${CMAKE_CURRENT_SOURCE_DIR}/vinyl_music_discover_provider_test.py")
    set_tests_properties(colosseum.vinyl_music_discover_provider PROPERTIES
        LABELS "unit;vinyl;catalogue;provider" TIMEOUT 60)
    add_test(NAME colosseum.vinyl_song_recommendations_provider
        COMMAND "${Python3_EXECUTABLE}" "${CMAKE_CURRENT_SOURCE_DIR}/vinyl_song_recommendations_provider_test.py")
    set_tests_properties(colosseum.vinyl_song_recommendations_provider PROPERTIES
        LABELS "unit;vinyl;recommendations;provider" TIMEOUT 60)
    add_test(NAME colosseum.vinyl_recommendation_provider
        COMMAND "${Python3_EXECUTABLE}" "${CMAKE_CURRENT_SOURCE_DIR}/vinyl_recommendation_provider_test.py")
    set_tests_properties(colosseum.vinyl_recommendation_provider PROPERTIES
        LABELS "unit;vinyl;provider" TIMEOUT 60)
    add_test(NAME colosseum.vinyl_source_pool_provider
        COMMAND "${Python3_EXECUTABLE}" "${CMAKE_CURRENT_SOURCE_DIR}/vinyl_source_pool_provider_test.py")
    set_tests_properties(colosseum.vinyl_source_pool_provider PROPERTIES
        LABELS "unit;vinyl;recommendations;provider" TIMEOUT 60)
    add_test(NAME colosseum.vinyl_source_pool_fixtures
        COMMAND "${Python3_EXECUTABLE}" "${CMAKE_CURRENT_SOURCE_DIR}/vinyl_source_pool_fixture_test.py")
    set_tests_properties(colosseum.vinyl_source_pool_fixtures PROPERTIES
        LABELS "unit;vinyl;recommendations;fixtures" TIMEOUT 60)
    add_test(NAME colosseum.vinyl_lyrics_provider
        COMMAND "${Python3_EXECUTABLE}" "${CMAKE_CURRENT_SOURCE_DIR}/test_vinyl_lyrics_provider.py")
    set_tests_properties(colosseum.vinyl_lyrics_provider PROPERTIES
        LABELS "unit;vinyl;provider" TIMEOUT 60)
else()
    message(STATUS "Skipping Vinyl helper lifecycle CTest registration: Python3 interpreter not found")
endif()

# Mixed YouTube catalogue renderers use the installed ytmusicapi parsers, without
# network access. Allow the bundled runtime to be selected independently of the
# general-purpose Python interpreter used by the helper lifecycle fixture.
set(_vinyl_catalogue_test_python "${Python3_EXECUTABLE}")
if(DEFINED ENV{COLOSSEUM_VINYL_PYTHON} AND NOT "$ENV{COLOSSEUM_VINYL_PYTHON}" STREQUAL "")
    set(_vinyl_catalogue_test_python "$ENV{COLOSSEUM_VINYL_PYTHON}")
endif()
set(VINYL_CATALOGUE_TEST_PYTHON "${_vinyl_catalogue_test_python}" CACHE FILEPATH
    "Python interpreter with ytmusicapi installed for Vinyl catalogue provider tests")
if(VINYL_CATALOGUE_TEST_PYTHON)
    execute_process(COMMAND "${VINYL_CATALOGUE_TEST_PYTHON}" -c "import ytmusicapi"
        RESULT_VARIABLE _vinyl_catalogue_parser_result
        OUTPUT_QUIET ERROR_QUIET TIMEOUT 15)
    if(_vinyl_catalogue_parser_result STREQUAL "0")
        add_test(NAME colosseum.vinyl_youtube_browse_provider
            COMMAND "${VINYL_CATALOGUE_TEST_PYTHON}"
                "${CMAKE_CURRENT_SOURCE_DIR}/vinyl_youtube_browse_provider_test.py")
        set_tests_properties(colosseum.vinyl_youtube_browse_provider PROPERTIES
            LABELS "unit;vinyl;catalogue;provider" TIMEOUT 60)
    else()
        message(STATUS "Skipping Vinyl YouTube browse provider CTest: select VINYL_CATALOGUE_TEST_PYTHON with ytmusicapi installed")
    endif()
endif()

# Pure Qt Core source metadata picker and offline fixture replay.
add_subdirectory(stream)

# Runtime observation is available in ordinary app sessions, independently of Lanista.
foreach(_runtime_bridge_target tst_window_set_state tst_player1_selftest_bridge)
    if(TARGET ${_runtime_bridge_target})
        target_sources(${_runtime_bridge_target} PRIVATE
            "${COLOSSEUM_NATIVE_DIR}/devtools/RuntimeIntrospection.cpp"
            "${COLOSSEUM_NATIVE_DIR}/devtools/RuntimeDirector.cpp")
    endif()
endforeach()

add_executable(tst_runtime_diary
    runtime_evidence_tests.cpp
    "${COLOSSEUM_NATIVE_DIR}/devtools/LanistaEventLog.cpp"
    "${COLOSSEUM_NATIVE_DIR}/devtools/LanistaEventLog.h")
target_include_directories(tst_runtime_diary PRIVATE "${COLOSSEUM_NATIVE_DIR}"
    "${COLOSSEUM_NATIVE_DIR}/devtools")
target_link_libraries(tst_runtime_diary PRIVATE Qt6::Core Qt6::Test)
if(WIN32)
    # Match adjacent QtTest harnesses: share deployed app DLLs and stage QtTest.
    set_target_properties(tst_runtime_diary PROPERTIES
        RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
    add_custom_command(TARGET tst_runtime_diary POST_BUILD
        COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:Qt6::Test>" "${CMAKE_CURRENT_BINARY_DIR}/..")
endif()
add_test(NAME colosseum.qttest.runtime_diary COMMAND tst_runtime_diary)
set_tests_properties(colosseum.qttest.runtime_diary PROPERTIES TIMEOUT 30)

if(TARGET Qt6::Quick AND TARGET Qt6::Qml)
    add_executable(tst_runtime_capture_bundle
        "${COLOSSEUM_NATIVE_DIR}/tests/RuntimeCaptureBundleTest.cpp"
        "${COLOSSEUM_NATIVE_DIR}/devtools/RuntimeCaptureBundle.cpp"
        "${COLOSSEUM_NATIVE_DIR}/devtools/RuntimeIntrospection.cpp"
        "${COLOSSEUM_NATIVE_DIR}/devtools/LanistaEventLog.cpp")
    target_include_directories(tst_runtime_capture_bundle PRIVATE "${COLOSSEUM_NATIVE_DIR}"
        "${COLOSSEUM_NATIVE_DIR}/devtools")
    target_link_libraries(tst_runtime_capture_bundle PRIVATE
        Qt6::Core Qt6::Gui Qt6::Quick Qt6::Qml Qt6::Test)
    if(WIN32)
        set_target_properties(tst_runtime_capture_bundle PROPERTIES
            RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/..")
        add_custom_command(TARGET tst_runtime_capture_bundle POST_BUILD
            COMMAND ${CMAKE_COMMAND} -E copy_if_different
                "$<TARGET_FILE:Qt6::Test>" "${CMAKE_CURRENT_BINARY_DIR}/..")
    endif()
    add_test(NAME colosseum.qttest.runtime_capture_bundle COMMAND tst_runtime_capture_bundle)
    set_tests_properties(colosseum.qttest.runtime_capture_bundle PROPERTIES
        ENVIRONMENT "QT_QPA_PLATFORM=offscreen;QT_PLUGIN_PATH=$<TARGET_FILE_DIR:Qt6::Gui>/../plugins"
        TIMEOUT 30)
endif()

find_package(Python3 QUIET COMPONENTS Interpreter)
if(Python3_Interpreter_FOUND)
    add_test(NAME colosseum.py.runtime_source_index
        COMMAND "${Python3_EXECUTABLE}" -B "${CMAKE_CURRENT_SOURCE_DIR}/test_runtime_source_index.py")
    add_test(NAME colosseum.py.runtime_build_identity
        COMMAND "${Python3_EXECUTABLE}" -B "${CMAKE_CURRENT_SOURCE_DIR}/test_runtime_build_identity.py")
    set_tests_properties(colosseum.py.runtime_source_index colosseum.py.runtime_build_identity
        PROPERTIES TIMEOUT 30)
endif()
