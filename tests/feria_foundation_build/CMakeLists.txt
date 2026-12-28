cmake_minimum_required(VERSION 3.24)
project(FeriaFoundation LANGUAGES CXX)
set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)
find_package(Qt6 6.11 REQUIRED COMPONENTS Core Gui Qml Quick QuickTest Test Network Sql WebEngineQuick Pdf Concurrent)
set(ROOT "${CMAKE_CURRENT_LIST_DIR}/../..")
add_library(foundation_owners STATIC
    "${ROOT}/native/SessionStore.h"
    "${ROOT}/native/feria/FeriaAccountStore.cpp"
    "${ROOT}/native/feria/FeriaBookmarkHtml.cpp"
    "${ROOT}/native/feria/FeriaBrowserPolicy.cpp"
    "${ROOT}/native/feria/FeriaDownloadFiles.cpp"
    "${ROOT}/native/feria/FeriaPrintDocument.cpp"
    "${ROOT}/native/feria/FeriaReaderVoice.cpp"
    "${ROOT}/native/feria/FeriaPageCapture.cpp"
    "${ROOT}/native/feria/FeriaLocalDocument.cpp"
    "${ROOT}/native/feria/FeriaSiteCookies.cpp"
    "${ROOT}/native/feria/FeriaSharePage.cpp"
    "${ROOT}/native/third_party/qrcodegen/qrcodegen.cpp"
    "${ROOT}/native/feria/FeriaRequestFilter.cpp"
    "${ROOT}/native/feria/FeriaTrackerBaseline.cpp"
    "${ROOT}/native/feria/FeriaBrowserOperations.cpp"
    "${ROOT}/native/feria/FeriaBrowserRuntime.cpp"
    "${ROOT}/native/feria/app-state/PorticoAppStateBridge.cpp")
target_include_directories(foundation_owners PUBLIC "${ROOT}/native" "${ROOT}/native/feria")
# Deliberate unsafe RED controls compile only into test builds.
target_compile_definitions(foundation_owners PRIVATE FERIA_TEST_CONTROLS)
target_link_libraries(foundation_owners PUBLIC Qt6::Core Qt6::Gui Qt6::Qml Qt6::Sql Qt6::WebEngineQuick)
target_link_libraries(foundation_owners PRIVATE Qt6::Pdf Qt6::Concurrent)
if(WIN32 AND MSVC)
    target_link_libraries(foundation_owners PRIVATE sapi ole32)
endif()
find_package(Qt6PrintSupport QUIET)
if(TARGET Qt6::PrintSupport)
    target_link_libraries(foundation_owners PRIVATE Qt6::PrintSupport)
    target_compile_definitions(foundation_owners PRIVATE FERIA_PRINT_SUPPORT)
endif()
add_executable(feria_foundation_policy_test "${ROOT}/tests/feria_foundation_policy_test.cpp")
target_link_libraries(feria_foundation_policy_test PRIVATE foundation_owners Qt6::Test)
add_executable(feria_foundation_runtime "${ROOT}/tests/feria_foundation_runtime.cpp")
include("${ROOT}/native/feria/FeriaSpelling.cmake")
feria_add_spelling(feria_foundation_runtime)
target_link_libraries(feria_foundation_runtime PRIVATE foundation_owners Qt6::QuickTest Qt6::WebEngineQuick Qt6::Network)
add_executable(feria_session_ownership_test "${ROOT}/tests/feria_session_ownership_test.cpp")
target_link_libraries(feria_session_ownership_test PRIVATE foundation_owners Qt6::Test)
enable_testing()
add_test(NAME foundation_policy COMMAND feria_foundation_policy_test)
add_test(NAME session_ownership COMMAND feria_session_ownership_test)
add_executable(feria_hosting_state_test "${ROOT}/tests/feria_hosting_state_test.cpp")
target_link_libraries(feria_hosting_state_test PRIVATE foundation_owners Qt6::Test)
add_test(NAME hosting_state COMMAND feria_hosting_state_test)
add_executable(feria_hosting_geometry_test "${ROOT}/tests/feria_hosting_geometry_test.cpp")
target_link_libraries(feria_hosting_geometry_test PRIVATE foundation_owners Qt6::Test)
add_test(NAME hosting_geometry COMMAND feria_hosting_geometry_test)
add_executable(feria_account_store_test "${ROOT}/tests/feria_account_store_test.cpp")
target_link_libraries(feria_account_store_test PRIVATE foundation_owners)
add_test(NAME account_store COMMAND feria_account_store_test)
add_executable(feria_operations_test "${ROOT}/tests/feria_operations_test.cpp")
target_link_libraries(feria_operations_test PRIVATE foundation_owners Qt6::Test)
add_test(NAME operations_fence COMMAND feria_operations_test)
add_executable(feria_runtime_test "${ROOT}/tests/feria_runtime_test.cpp")
target_link_libraries(feria_runtime_test PRIVATE foundation_owners Qt6::Test)
add_test(NAME runtime_contract COMMAND feria_runtime_test)
add_executable(feria_tracker_upgrade_probe "${ROOT}/tests/feria_tracker_upgrade_probe.cpp")
target_link_libraries(feria_tracker_upgrade_probe PRIVATE foundation_owners)
