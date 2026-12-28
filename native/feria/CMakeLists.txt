file(GLOB FERIA_BACKEND_SOURCES CONFIGURE_DEPENDS
    "${CMAKE_CURRENT_SOURCE_DIR}/backend/*.cpp"
    "${CMAKE_CURRENT_SOURCE_DIR}/backend/*.h"
    "${CMAKE_CURRENT_SOURCE_DIR}/runtime-facade/*.cpp"
    "${CMAKE_CURRENT_SOURCE_DIR}/runtime-facade/*.h"
    "${CMAKE_CURRENT_SOURCE_DIR}/feed-registry/*.cpp"
    "${CMAKE_CURRENT_SOURCE_DIR}/feed-registry/*.h"
    "${CMAKE_CURRENT_SOURCE_DIR}/app-state/*.cpp"
    "${CMAKE_CURRENT_SOURCE_DIR}/app-state/*.h"
    "${CMAKE_CURRENT_SOURCE_DIR}/destination-router/*.cpp"
    "${CMAKE_CURRENT_SOURCE_DIR}/destination-router/*.h"
    "${CMAKE_CURRENT_SOURCE_DIR}/identity-state/*.cpp"
    "${CMAKE_CURRENT_SOURCE_DIR}/identity-state/*.h")

add_library(feria_discovery STATIC
    FeriaAccountStore.cpp
    FeriaBookmarkHtml.cpp
    FeriaBookmarkHtml.h
    FeriaAccountStore.h
    FeriaBrowserPolicy.h
    FeriaSearchEngines.h
    FeriaBrowserPolicy.cpp
    FeriaDownloadFiles.cpp
    FeriaPrintDocument.cpp
    FeriaReaderVoice.cpp
    FeriaPageCapture.cpp
    FeriaLocalDocument.cpp
    FeriaImagePreview.h
    FeriaSiteCookies.cpp
    FeriaSharePage.cpp
    FeriaShareLink.h
    FeriaPageImage.h
    ../third_party/qrcodegen/qrcodegen.cpp
    FeriaRequestFilter.cpp
    FeriaTrackerBaseline.cpp
    FeriaRequestRules.h
    FeriaBrowserOperations.h
    FeriaBrowserOperations.cpp
    FeriaBrowserRuntime.h
    FeriaBrowserRuntime.cpp
    PorticoComposition.cpp
    PorticoComposition.h
    PorticoWebBridge.cpp
    PorticoWebBridge.h
    ${FERIA_BACKEND_SOURCES})
target_compile_features(feria_discovery PUBLIC cxx_std_20)
target_include_directories(feria_discovery PUBLIC
    "${CMAKE_CURRENT_SOURCE_DIR}"
    "${CMAKE_CURRENT_SOURCE_DIR}/backend"
    "${CMAKE_CURRENT_SOURCE_DIR}/runtime-facade"
    "${CMAKE_CURRENT_SOURCE_DIR}/feed-registry"
    "${CMAKE_CURRENT_SOURCE_DIR}/app-state"
    "${CMAKE_CURRENT_SOURCE_DIR}/destination-router"
    "${CMAKE_CURRENT_SOURCE_DIR}/identity-state")
target_link_libraries(feria_discovery PUBLIC Qt6::Core Qt6::Gui Qt6::Network Qt6::Qml Qt6::WebEngineQuick Qt6::Sql)
target_link_libraries(feria_discovery PRIVATE Qt6::Pdf Qt6::Concurrent)

# Some Windows test targets copy Qt6Core.dll next to the developer app.
# Qt then treats the build directory as its installation and opening a tab
# aborts because the WebEngine helper, resources and QML modules live in
# the configured kit. Give this local build an explicit installation root.
# Packaged builds must continue to use their own deployment layout.
if(WIN32 AND COLOSSEUM_DEVELOPER_EDITION AND TARGET colosseum)
    file(GENERATE OUTPUT "$<TARGET_FILE_DIR:colosseum>/qt.conf"
        CONTENT "[Paths]\nPrefix = $<TARGET_FILE_DIR:Qt6::Core>/..\n")
endif()

if(COLOSSEUM_FERIA_IN_APP AND TARGET colosseum)
    include(FeriaSpelling.cmake)
    feria_add_spelling(colosseum)
endif()

if(WIN32 AND MSVC)
    target_link_libraries(feria_discovery PRIVATE sapi ole32)
endif()
# The parent finalizes colosseum and walks its static dependencies after
# this directory returns. Let it see the optional print module too.
if(CMAKE_VERSION VERSION_GREATER_EQUAL "3.24")
    find_package(Qt6PrintSupport QUIET GLOBAL)
else()
    find_package(Qt6PrintSupport QUIET)
endif()
if(TARGET Qt6::PrintSupport)
    target_link_libraries(feria_discovery PRIVATE Qt6::PrintSupport)
    target_compile_definitions(feria_discovery PRIVATE FERIA_PRINT_SUPPORT)
endif()
