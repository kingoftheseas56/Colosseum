# The same built-in QML module as Android, with system font and ICU support.
set(r4 "${CMAKE_CURRENT_LIST_DIR}")
set(pack "${COLOSSEUM_READER_PACK}")
find_package(Qt6 REQUIRED COMPONENTS Xml Quick Concurrent ShaderTools)
find_package(PkgConfig REQUIRED)
pkg_check_modules(R4 REQUIRED IMPORTED_TARGET cairo fontconfig freetype2 harfbuzz expat icu-uc icu-i18n zlib)
include("${r4}/builtin.cmake")
target_sources(colosseum PRIVATE ${reader4_sources}
    "${r4}/../alignment/PlutoPaper.cpp" "${r4}/../alignment/LiveNarration.cpp" "${r4}/../alignment/EpubTextIndexer.cpp")
target_compile_definitions(colosseum PRIVATE COLOSSEUM_UNIX_READER COLOSSEUM_CAVAALIGN PLUTOBOOK_BUILD_STATIC)
target_include_directories(colosseum PRIVATE "${r4}/third_party/lexicon" "${r4}/third_party/spindle"
    "${r4}/../third_party/miniz" "${pack}/pb/include" "${pack}/build/include" "${pack}/ort/include")
target_link_libraries(colosseum PRIVATE Qt6::Xml Qt6::Quick Qt6::Concurrent
    "${pack}/build/libplutobook.a" PkgConfig::R4 "${pack}/ort/lib/libonnxruntime${CMAKE_SHARED_LIBRARY_SUFFIX}")
qt_add_resources(colosseum "reader4_data" PREFIX "/reader4" BASE "${pack}" FILES
    "${pack}/english.idx" "${pack}/english.ifo" "${pack}/english.dict" "${pack}/WordNet-LICENSE.txt")
qt_add_resources(colosseum "readalong_data" PREFIX "/readalong" BASE "${pack}" FILES
    "${pack}/cavaalign.onnx" "${pack}/CavaAlign-LICENSE.txt" "${pack}/ort/LICENSE" "${pack}/ort/ThirdPartyNotices.txt")
file(GLOB papers "${r4}/../../resources/reader2/papers/*.jpg")
file(GLOB icons "${r4}/../../assets/icons/reader2/*.svg")
qt_add_resources(colosseum "reader4_art" PREFIX "/" BASE "${r4}/../.." FILES
    ${papers} ${icons} "${r4}/../../assets/icons/lucide/rotate-ccw.svg")
