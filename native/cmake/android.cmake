# native/cmake/android.cmake — Android-only target sources, runtime bundle staging,
# manifest generation, and APK target properties extracted from native/CMakeLists.txt (A02).
option(COLOSSEUM_ANDROID_QML_HOT_RELOAD "Enable ADB QML reload in the Android QA app" OFF)
if(COLOSSEUM_ANDROID_QML_HOT_RELOAD)
    if(NOT CMAKE_BUILD_TYPE STREQUAL "Debug"
       OR NOT COLOSSEUM_ANDROID_APPLICATION_ID STREQUAL "world.getcolosseum.app.v160qa"
       OR COLOSSEUM_ANDROID_PREVIEW_PACKAGE
       OR COLOSSEUM_NUVIO_DIAGNOSTIC_PACKAGE)
        message(FATAL_ERROR "QML hot reload requires the Debug world.getcolosseum.app.v160qa package")
    endif()
    target_compile_definitions(colosseum PRIVATE COLOSSEUM_ANDROID_QML_HOT_RELOAD=1)
endif()

set_property(SOURCE platform/android/AndroidBootstrap.cpp APPEND PROPERTY
    COMPILE_DEFINITIONS COLOSSEUM_VINYL_IN_APP=$<BOOL:${COLOSSEUM_VINYL_IN_APP}>)

target_sources(colosseum PRIVATE
    feedback/AndroidFeedbackBrowser.cpp
    feedback/AndroidFeedbackBrowser.h
    account/AndroidAccountCredentialStore.cpp
    account/AndroidAccountCredentialStore.h
    account/AndroidAccountSensitiveClipboard.h
    account/AndroidJniSecureStorageBackend.cpp
    account/AndroidJniSecureStorageBackend.h
    account/AndroidSecureStorageBackend.h
    platform/AndroidWindowModeAdapter.cpp
    platform/AndroidWindowModeAdapter.h
    platform/android/AndroidBootstrap.cpp
    platform/android/AndroidBootstrap.h
    platform/android/AndroidVinylResolver.h
    platform/android/AndroidVinylResolver.cpp
    reader2/AndroidEbookRenderer.cpp
    reader2/AndroidEbookRenderer.h
    player/androidmedia3state.cpp
    player/androidmedia3state.h
    player/androidmedia3item.cpp
    player/androidmedia3item.h
    player/androidmedia3videonode.cpp
    player/androidmedia3videonode.h
    player/subtitlesidecar.cpp
    player/subtitlesidecar.h
    player/androidseekthumbnailer.h
    player/MediaAdmissionProbe_android.cpp
    player/MediaAdmissionProbe.h
    player/streamserver_android.cpp
    player/streamserver.h
    player/livestore_android.cpp
    player/livestore.h
    player/powerstore.cpp
    player/powerstore.h
)

# Opt-in Nuvio torrent playback backend (see cmake/NuvioBackend.cmake): the
# adapter sources join the app target only when the hardened, stamp-verified
# private engine artifact is configured. OFF keeps the unavailable stub.
if(COLOSSEUM_ANDROID_NUVIO_BACKEND)
    target_sources(colosseum PRIVATE
        player/nuvioengineapi.cpp
        player/nuvioengineapi.h
        player/nuviostreambackend.cpp
        player/nuviostreambackend.h
    )
    target_include_directories(colosseum PRIVATE
        "${CMAKE_CURRENT_SOURCE_DIR}/third_party/nuvio-engine/include"
    )
    target_compile_definitions(colosseum PRIVATE COLOSSEUM_ANDROID_NUVIO_BACKEND=1)
    # Package the private engine library so the runtime QLibrary load from the
    # app's nativeLibraryDir resolves; it is never linked into libcolosseum.
    set_property(
        TARGET colosseum
        APPEND
        PROPERTY QT_ANDROID_EXTRA_LIBS "${COLOSSEUM_NUVIO_ENGINE_LIBRARY}"
    )
endif()

# Android needs the same source-shaped runtime tree as desktop, but APKs cannot
# read a checkout beside the native library. Build a generated package overlay
# whose assets/colosseum-runtime tree is filtered for Android and can be copied
# into the app-private filesystem before any source-relative owner is constructed.
set(COLOSSEUM_QML_SOURCE_ROOT "${CMAKE_CURRENT_SOURCE_DIR}/../qml")
set(COLOSSEUM_ANDROID_PACKAGE_SOURCE_ROOT "${CMAKE_CURRENT_SOURCE_DIR}/platform/android")
set(COLOSSEUM_ANDROID_PACKAGE_DIR "${CMAKE_CURRENT_BINARY_DIR}/android-package")
set(COLOSSEUM_ANDROID_RUNTIME_ROOT
    "${COLOSSEUM_ANDROID_PACKAGE_DIR}/assets/colosseum-runtime")
set(COLOSSEUM_ANDROID_QML_ROOT "${COLOSSEUM_ANDROID_RUNTIME_ROOT}/qml")
file(REMOVE_RECURSE "${COLOSSEUM_ANDROID_PACKAGE_DIR}")
file(MAKE_DIRECTORY "${COLOSSEUM_ANDROID_QML_ROOT}")

file(GLOB_RECURSE COLOSSEUM_ANDROID_PACKAGE_FILES CONFIGURE_DEPENDS
    LIST_DIRECTORIES false RELATIVE "${COLOSSEUM_ANDROID_PACKAGE_SOURCE_ROOT}"
    "${COLOSSEUM_ANDROID_PACKAGE_SOURCE_ROOT}/*")
list(FILTER COLOSSEUM_ANDROID_PACKAGE_FILES EXCLUDE REGEX "^AndroidBootstrap[.](cpp|h)$")
if(NOT COLOSSEUM_NUVIO_ANDROID)
    list(FILTER COLOSSEUM_ANDROID_PACKAGE_FILES EXCLUDE REGEX "^src/org/colosseum/nuvio/")
endif()
foreach(_package_rel IN LISTS COLOSSEUM_ANDROID_PACKAGE_FILES)
    get_filename_component(_package_out_dir
        "${COLOSSEUM_ANDROID_PACKAGE_DIR}/${_package_rel}" DIRECTORY)
    file(MAKE_DIRECTORY "${_package_out_dir}")
    configure_file("${COLOSSEUM_ANDROID_PACKAGE_SOURCE_ROOT}/${_package_rel}"
                   "${COLOSSEUM_ANDROID_PACKAGE_DIR}/${_package_rel}" COPYONLY)
endforeach()
if(NOT COLOSSEUM_NUVIO_ANDROID)
    set(_nuvio_manifest "${COLOSSEUM_ANDROID_PACKAGE_DIR}/AndroidManifest.xml")
    file(READ "${_nuvio_manifest}" _nuvio_manifest_content)
    string(REGEX REPLACE "<!-- NUVIO_SERVICES_BEGIN -->.*<!-- NUVIO_SERVICES_END -->" ""
        _nuvio_manifest_content "${_nuvio_manifest_content}")
    file(WRITE "${_nuvio_manifest}" "${_nuvio_manifest_content}")
endif()

# The experimental TV variant has its own launcher entry and banner.
if(ANDROID_ABI STREQUAL "armeabi-v7a" AND COLOSSEUM_ANDROID_NUVIO_ARM32_EXPERIMENT)
    set(_tv_manifest "${COLOSSEUM_ANDROID_PACKAGE_DIR}/AndroidManifest.xml")
    file(READ "${_tv_manifest}" _tv_manifest_content)
    string(REPLACE
        "<!-- %%INSERT_FEATURES -->"
        "<!-- %%INSERT_FEATURES -->\n    <uses-feature android:name=\"android.software.leanback\" android:required=\"false\" />\n    <uses-feature android:name=\"android.hardware.touchscreen\" android:required=\"false\" />"
        _tv_manifest_content "${_tv_manifest_content}")
    string(REPLACE
        "android:icon=\"@mipmap/ic_launcher\""
        "android:icon=\"@mipmap/ic_launcher\" android:banner=\"@drawable/colosseum_tv_banner\""
        _tv_manifest_content "${_tv_manifest_content}")
    string(REPLACE
        "<category android:name=\"android.intent.category.LAUNCHER\" />"
        "<category android:name=\"android.intent.category.LAUNCHER\" />\n                <category android:name=\"android.intent.category.LEANBACK_LAUNCHER\" />"
        _tv_manifest_content "${_tv_manifest_content}")
    file(WRITE "${_tv_manifest}" "${_tv_manifest_content}")
    file(MAKE_DIRECTORY "${COLOSSEUM_ANDROID_PACKAGE_DIR}/res/drawable-xhdpi")
    configure_file(
        "${CMAKE_CURRENT_LIST_DIR}/../platform/android-tv/colosseum_tv_banner.png"
        "${COLOSSEUM_ANDROID_PACKAGE_DIR}/res/drawable-xhdpi/colosseum_tv_banner.png"
        COPYONLY)
endif()

file(GLOB_RECURSE COLOSSEUM_ANDROID_QML_FILES CONFIGURE_DEPENDS
    LIST_DIRECTORIES false RELATIVE "${COLOSSEUM_QML_SOURCE_ROOT}"
    "${COLOSSEUM_QML_SOURCE_ROOT}/*")
list(FILTER COLOSSEUM_ANDROID_QML_FILES EXCLUDE REGEX "^reader2/Paper[.]qml$")
list(FILTER COLOSSEUM_ANDROID_QML_FILES EXCLUDE REGEX "^player2/")
list(FILTER COLOSSEUM_ANDROID_QML_FILES EXCLUDE REGEX "^player2host/")
# Desktop browser/player and local-library worlds are not APK runtime code.
list(FILTER COLOSSEUM_ANDROID_QML_FILES EXCLUDE REGEX "^feria/")
list(FILTER COLOSSEUM_ANDROID_QML_FILES EXCLUDE REGEX "^vinyl/(ArtistPreview|VinylArtistData|VinylPagesPrototype)[.]qml$")
if(NOT COLOSSEUM_VINYL_IN_APP)
    list(FILTER COLOSSEUM_ANDROID_QML_FILES EXCLUDE REGEX "^vinyl/")
endif()
# The Vault world ships whole (desktop code, real folder paths via All files access).
# VaultPage.qml is the retired pre-library page: nothing instantiates it (VaultLibraryPage
# is the Vault), so it stays out of the APK.
list(FILTER COLOSSEUM_ANDROID_QML_FILES EXCLUDE REGEX "^VaultPage[.]qml$")
set(_android_desktop_chrome TopBar.qml Taskbar.qml ExtensionsHouseHero.qml)
list(FILTER COLOSSEUM_ANDROID_QML_FILES EXCLUDE REGEX "^[+]android/(TopBar|Taskbar|ExtensionsHouseHero)[.]qml$")
list(FILTER COLOSSEUM_ANDROID_QML_FILES EXCLUDE REGEX "^(TrackerApprovalWebView|ExtensionsSetupSheet|WizardingTrailerEmbed)[.]qml$")
list(FILTER COLOSSEUM_ANDROID_QML_FILES EXCLUDE REGEX "(^|/)[.][^/]+")
list(SORT COLOSSEUM_ANDROID_QML_FILES)
foreach(_qml_rel IN LISTS COLOSSEUM_ANDROID_QML_FILES)
    # Keep selector paths: their relative imports/assets depend on that location.
    # Only a discovery placeholder is needed at an overridden base URL. Never
    # ship its desktop implementation for androiddeployqt to scan/import.
    get_filename_component(_qml_source_dir "${_qml_rel}" DIRECTORY)
    get_filename_component(_qml_name "${_qml_rel}" NAME)
    get_filename_component(_qml_out_dir "${COLOSSEUM_ANDROID_QML_ROOT}/${_qml_rel}" DIRECTORY)
    file(MAKE_DIRECTORY "${_qml_out_dir}")
    if(NOT _qml_rel MATCHES "(^|/)[+]android/"
       AND _qml_rel MATCHES "[.]qml$"
       AND NOT _qml_rel IN_LIST _android_desktop_chrome
       AND EXISTS "${COLOSSEUM_QML_SOURCE_ROOT}/${_qml_source_dir}/+android/${_qml_name}")
        file(WRITE "${COLOSSEUM_ANDROID_QML_ROOT}/${_qml_rel}"
            "// Android selector discovery placeholder; implementation is in +android.\nimport QtQuick\nItem {}\n")
    else()
        configure_file("${COLOSSEUM_QML_SOURCE_ROOT}/${_qml_rel}"
                       "${COLOSSEUM_ANDROID_QML_ROOT}/${_qml_rel}" COPYONLY)
    endif()
endforeach()

# Preserve the sibling paths used by QML and native catalogue/extension owners.
foreach(_runtime_dir IN ITEMS assets resources)
    set(_runtime_source_root "${CMAKE_CURRENT_SOURCE_DIR}/../${_runtime_dir}")
    file(GLOB_RECURSE _runtime_files CONFIGURE_DEPENDS
        LIST_DIRECTORIES false RELATIVE "${CMAKE_CURRENT_SOURCE_DIR}/.."
        "${_runtime_source_root}/*")
    # Android's AssetManager does not expose dotfiles even when they are present
    # in the source tree. They are development metadata here, never runtime data.
    list(FILTER _runtime_files EXCLUDE REGEX "(^|/)[.][^/]+")
    list(FILTER _runtime_files EXCLUDE REGEX "^resources/reader2/")
    foreach(_runtime_rel IN LISTS _runtime_files)
        get_filename_component(_runtime_out_dir
            "${COLOSSEUM_ANDROID_RUNTIME_ROOT}/${_runtime_rel}" DIRECTORY)
        file(MAKE_DIRECTORY "${_runtime_out_dir}")
        # Large tribute art ships as a same-named WebP copy on Android (see
        # scripts/android/make_android_image_overrides.py); desktop keeps the PNG.
        set(_runtime_source "${CMAKE_CURRENT_SOURCE_DIR}/../${_runtime_rel}")
        set(_runtime_override
            "${CMAKE_CURRENT_SOURCE_DIR}/../packaging/android/asset-overrides/${_runtime_rel}")
        if(EXISTS "${_runtime_override}")
            set(_runtime_source "${_runtime_override}")
        endif()
        configure_file("${_runtime_source}"
                       "${COLOSSEUM_ANDROID_RUNTIME_ROOT}/${_runtime_rel}" COPYONLY)
    endforeach()
endforeach()

# Remove verified Worker artwork before writing the Android runtime manifest.
find_package(Python3 3.11 REQUIRED COMPONENTS Interpreter)
set(_universe_art_stager "${CMAKE_CURRENT_SOURCE_DIR}/../scripts/stage_api_content.py")
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${_universe_art_stager}")
execute_process(
    COMMAND "${Python3_EXECUTABLE}" "${_universe_art_stager}"
        --stage "${COLOSSEUM_ANDROID_RUNTIME_ROOT}" --apply
        --packaged-universe-art --retain-artwork-variants
    COMMAND_ERROR_IS_FATAL ANY)

# Ship the shared metadata provider independently of the optional signed resolver.
if(COLOSSEUM_VINYL_IN_APP)
    set(_vinyl_source "${CMAKE_CURRENT_SOURCE_DIR}/../scripts/vinyl")
    configure_file("${_vinyl_source}/package_android_runtime.py"
        "${COLOSSEUM_ANDROID_PACKAGE_DIR}/prepare_vinyl_runtime.py" COPYONLY)
    file(WRITE "${COLOSSEUM_ANDROID_PACKAGE_DIR}/vinyl-runtime.properties"
        "pythonExecutable=${Python3_EXECUTABLE}\n")
    set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS
        "${_vinyl_source}/provider.py" "${_vinyl_source}/runtime-requirements.lock")
    execute_process(
        COMMAND "${Python3_EXECUTABLE}"
            "${CMAKE_CURRENT_SOURCE_DIR}/../extensions/android/vinyl/resolver/package_catalogue.py"
            "${_vinyl_source}" "${COLOSSEUM_ANDROID_PACKAGE_DIR}/assets/vinyl/catalogue.zip"
        RESULT_VARIABLE _vinyl_catalogue_result)
    if(NOT _vinyl_catalogue_result EQUAL 0)
        message(FATAL_ERROR "Failed to package Android Vinyl catalogue")
    endif()
endif()

foreach(_notice IN ITEMS LICENSE THIRD_PARTY_NOTICES.md)
    configure_file("${CMAKE_CURRENT_SOURCE_DIR}/../${_notice}"
                   "${COLOSSEUM_ANDROID_PACKAGE_DIR}/assets/licenses/${_notice}" COPYONLY)
endforeach()

# Package only the EPUB publication graph. Desktop decoders stay off Android.
set(_reader_root "${CMAKE_CURRENT_SOURCE_DIR}/../resources/reader2")
# Invalidate files left by earlier configurations of this generated overlay.
file(REMOVE_RECURSE "${COLOSSEUM_ANDROID_PACKAGE_DIR}/assets/reader2/vendor/foliate-anx")
set(_reader_assets parchment.jpg papers/papyrus.jpg papers/vellum.jpg papers/washi.jpg papers/laid.jpg
    papers/wove.jpg papers/cream-book.jpg papers/bible.jpg papers/newsprint.jpg papers/pulp.jpg
    papers/midnight.jpg papers/obsidian.jpg android_paper.html android_boot.js paper_glue.js alignment_text.js
    epub.js gestures.js view.js vendor/core.js vendor/zip.js vendor/epubjs-LICENSE.txt
    vendor/dompurify-LICENSE.txt vendor/zip.js-LICENSE.txt
    prose-motion.js vendor/animejs/anime.umd.min.js vendor/animejs/LICENSE.md)
foreach(_reader_asset IN LISTS _reader_assets)
    get_filename_component(_reader_dir "${COLOSSEUM_ANDROID_PACKAGE_DIR}/assets/reader2/${_reader_asset}" DIRECTORY)
    file(MAKE_DIRECTORY "${_reader_dir}")
    configure_file("${_reader_root}/${_reader_asset}"
                   "${COLOSSEUM_ANDROID_PACKAGE_DIR}/assets/reader2/${_reader_asset}" COPYONLY)
endforeach()

# The production APK must include both the native reader and local narration.
set(COLOSSEUM_ANDROID_READALONG_DIR "" CACHE PATH "Prepared CavaAlign Android pack")
if(COLOSSEUM_ANDROID_APPLICATION_ID STREQUAL "world.getcolosseum.app" AND CMAKE_BUILD_TYPE STREQUAL "Release"
        AND (NOT COLOSSEUM_PLUTOBOOK_BUILD OR NOT COLOSSEUM_ANDROID_READALONG_DIR))
    message(FATAL_ERROR "Production Android requires COLOSSEUM_PLUTOBOOK_BUILD and COLOSSEUM_ANDROID_READALONG_DIR.")
endif()
if(COLOSSEUM_ANDROID_READALONG_DIR)
    include("${CMAKE_CURRENT_SOURCE_DIR}/cmake/android_readalong.cmake")
endif()

# The staged qmldir must not advertise the desktop Paper type after its file is excluded.
set(_android_reader_qmldir "${COLOSSEUM_ANDROID_QML_ROOT}/reader2/qmldir")
if(EXISTS "${_android_reader_qmldir}")
    file(READ "${_android_reader_qmldir}" _android_reader_qmldir_text)
    string(REPLACE "Paper Paper.qml\r\n" "" _android_reader_qmldir_text "${_android_reader_qmldir_text}")
    string(REPLACE "Paper Paper.qml\n" "" _android_reader_qmldir_text "${_android_reader_qmldir_text}")
    file(WRITE "${_android_reader_qmldir}" "${_android_reader_qmldir_text}")
endif()

execute_process(
    COMMAND ${CMAKE_COMMAND}
            "-DQML_ROOT=${COLOSSEUM_ANDROID_QML_ROOT}"
            "-DOUTPUT_FILE=${COLOSSEUM_ANDROID_RUNTIME_ROOT}/qml-build.manifest"
            -P "${CMAKE_CURRENT_SOURCE_DIR}/bootstrap/write_qml_build_manifest.cmake"
    RESULT_VARIABLE _android_qml_manifest_result)
if(NOT _android_qml_manifest_result EQUAL 0)
    message(FATAL_ERROR "Failed to create Android qml-build.manifest")
endif()
execute_process(
    COMMAND ${CMAKE_COMMAND}
            "-DRUNTIME_ROOT=${COLOSSEUM_ANDROID_RUNTIME_ROOT}"
            "-DOUTPUT_FILE=${COLOSSEUM_ANDROID_RUNTIME_ROOT}/runtime-files.manifest"
            -P "${CMAKE_CURRENT_SOURCE_DIR}/bootstrap/write_runtime_bundle_manifest.cmake"
    RESULT_VARIABLE _android_runtime_manifest_result)
if(NOT _android_runtime_manifest_result EQUAL 0)
    message(FATAL_ERROR "Failed to create Android runtime-files.manifest")
endif()

set_property(TARGET colosseum PROPERTY QT_QML_ROOT_PATH "${COLOSSEUM_ANDROID_QML_ROOT}")
set_property(TARGET colosseum PROPERTY QT_ANDROID_PACKAGE_SOURCE_DIR
    "${COLOSSEUM_ANDROID_PACKAGE_DIR}")
# First-APK contract: one ABI per APK (the configured Qt kit's ABI: arm64-v8a for
# devices, x86_64 for emulators) on Qt 6.11's Android 9/API 28 floor, compiled and
# targeted against the installed API 36 platform.
set(COLOSSEUM_ANDROID_APPLICATION_ID "" CACHE STRING "Optional separate Android application id")
set(COLOSSEUM_ANDROID_APP_NAME "Colosseum" CACHE STRING "Android launcher label")
set(COLOSSEUM_ANDROID_VERSION_NAME "${PROJECT_VERSION}" CACHE STRING "Android versionName")
set(COLOSSEUM_ANDROID_VERSION_CODE "" CACHE STRING "Optional explicit Android versionCode")
include("${CMAKE_CURRENT_LIST_DIR}/AndroidPackageIdentity.cmake")
colosseum_validate_android_identity("${COLOSSEUM_ANDROID_APPLICATION_ID}" "${COLOSSEUM_ANDROID_APP_NAME}"
    "${COLOSSEUM_ANDROID_VERSION_NAME}" "${COLOSSEUM_ANDROID_VERSION_CODE}")
if(COLOSSEUM_ANDROID_APPLICATION_ID)
    set_property(TARGET colosseum PROPERTY QT_ANDROID_PACKAGE_NAME "${COLOSSEUM_ANDROID_APPLICATION_ID}")
endif()
if(COLOSSEUM_ANDROID_VERSION_CODE)
    set_property(TARGET colosseum PROPERTY QT_ANDROID_VERSION_CODE "${COLOSSEUM_ANDROID_VERSION_CODE}")
endif()
set_target_properties(colosseum PROPERTIES
    QT_ANDROID_ABIS "${ANDROID_ABI}"
    QT_ANDROID_MIN_SDK_VERSION 28
    QT_ANDROID_COMPILE_SDK_VERSION 36
    QT_ANDROID_TARGET_SDK_VERSION 36
    QT_ANDROID_APP_NAME "${COLOSSEUM_ANDROID_APP_NAME}"
    QT_ANDROID_VERSION_NAME "${COLOSSEUM_ANDROID_VERSION_NAME}"
)
# Qt's TLS plugin dlopens OpenSSL. The static libtorrent dependency alone
# cannot provide these runtime libraries.
set(COLOSSEUM_ANDROID_OPENSSL_LIB_DIR "${OPENSSL_ROOT_DIR}/lib" CACHE PATH
    "Directory containing Android libcrypto_3.so and libssl_3.so")
foreach(_openssl_runtime IN ITEMS libcrypto_3.so libssl_3.so)
    set(_openssl_runtime_path "${COLOSSEUM_ANDROID_OPENSSL_LIB_DIR}/${_openssl_runtime}")
    if(NOT EXISTS "${_openssl_runtime_path}")
        message(FATAL_ERROR "Missing Android TLS runtime: ${_openssl_runtime_path}. Re-run scripts/android/build_deps.sh.")
    endif()
    set_property(TARGET colosseum APPEND PROPERTY QT_ANDROID_EXTRA_LIBS
        "${_openssl_runtime_path}")
endforeach()
