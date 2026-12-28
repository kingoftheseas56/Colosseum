set(_pack "${COLOSSEUM_ANDROID_READALONG_DIR}")
set(_ort "${_pack}/jni/${ANDROID_ABI}/libonnxruntime.so")
if(NOT EXISTS "${_ort}" OR NOT EXISTS "${_pack}/headers/onnxruntime_c_api.h")
    message(FATAL_ERROR "Missing Android ONNX Runtime for ${ANDROID_ABI}. Run scripts/android/prepare_readalong.py.")
endif()
file(SHA256 "${_pack}/cavaalign.onnx" _model_hash)
if(NOT _model_hash STREQUAL "79b0aeafd305ba663a399251e61b3f98be608f16edefa40b73b6e67eddc548be")
    message(FATAL_ERROR "Expected original CavaAlign v1.")
endif()
configure_file("${_pack}/cavaalign.onnx"
    "${COLOSSEUM_ANDROID_PACKAGE_DIR}/assets/readalong/cavaalign.onnx" COPYONLY)
if(NOT COLOSSEUM_PLUTOBOOK_BUILD)
    message(FATAL_ERROR "Native Android Read Along requires the packaged PlutoBook build.")
endif()
set_property(SOURCE alignment/PlutoPaper.cpp APPEND PROPERTY
    INCLUDE_DIRECTORIES "${COLOSSEUM_PLUTOBOOK_SOURCE}/include;${COLOSSEUM_PLUTOBOOK_BUILD}/include")
set_property(SOURCE alignment/PlutoPaper.cpp APPEND PROPERTY COMPILE_DEFINITIONS PLUTOBOOK_BUILD_STATIC)
target_sources(colosseum PRIVATE alignment/PlutoPaper.cpp alignment/LiveNarration.cpp alignment/LiveNarration.h
    alignment/EpubTextIndexer.cpp alignment/EpubTextIndexer.h alignment/AndroidNarrationAudio.h)
set_property(SOURCE main.cpp APPEND PROPERTY COMPILE_DEFINITIONS COLOSSEUM_CAVAALIGN)
set_property(SOURCE alignment/LiveNarration.cpp APPEND PROPERTY INCLUDE_DIRECTORIES "${_pack}/headers")
target_link_libraries(colosseum PRIVATE mediandk "${_ort}")
set_property(TARGET colosseum APPEND PROPERTY QT_ANDROID_EXTRA_LIBS "${_ort}")

# adb shell has no Activity or Qt Java context. Exercise the same native worker
# directly, with a local model and a separate cache, without starting the GUI.
add_executable(android_readalong_probe EXCLUDE_FROM_ALL
    ../tests/android/readalong_probe.cpp alignment/LiveNarration.h
    alignment/EpubTextIndexer.cpp third_party/miniz/miniz.c)
target_include_directories(android_readalong_probe PRIVATE . "${_pack}/headers")
target_link_libraries(android_readalong_probe PRIVATE Qt6::Core Qt6::Concurrent Qt6::Network mediandk "${_ort}")
