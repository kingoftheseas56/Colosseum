# The patched PlutoBook build is ABI-specific. Keep the shared publication
# fallback available on configurations that don't ship this dependency.
set(COLOSSEUM_PLUTOBOOK_SOURCE "" CACHE PATH "Patched PlutoBook 0.21 checkout")
set(COLOSSEUM_PLUTOBOOK_BUILD "" CACHE PATH "Android Meson static build")
set(COLOSSEUM_WORDNET_DIR "" CACHE PATH "Reader4 wordnet.py output")
if(NOT COLOSSEUM_PLUTOBOOK_BUILD)
    return()
endif()
set(pb "${COLOSSEUM_PLUTOBOOK_SOURCE}")
set(pb_build "${COLOSSEUM_PLUTOBOOK_BUILD}")
set(r4 "${CMAKE_CURRENT_LIST_DIR}")
find_package(Qt6 REQUIRED COMPONENTS Xml ShaderTools)
add_library(reader4_android OBJECT
    reader4/ReaderPlugin.cpp
    reader4/third_party/lexicon/stardict.cpp
    reader4/third_party/lexicon/lemma_std.cpp
    reader4/third_party/spindle/core/Search.cpp
    reader4/third_party/spindle/core/ChapterText.cpp
    reader4/third_party/spindle/core/BlockIndex.cpp
    reader4/third_party/spindle/epub/EpubBook.cpp
    reader4/third_party/spindle/epub/PathUtil.cpp
    reader4/third_party/spindle/epub/ZipArchive.cpp)
set_target_properties(reader4_android PROPERTIES AUTOMOC ON)
target_compile_features(reader4_android PRIVATE cxx_std_20)
target_compile_definitions(reader4_android PRIVATE PLUTOBOOK_BUILD_STATIC U_STATIC_IMPLEMENTATION)
target_include_directories(reader4_android PRIVATE
    "${r4}/third_party/lexicon" "${r4}/third_party/spindle" third_party/miniz
    "${pb}/subprojects/icu/source/common" "${pb}/include" "${pb_build}/include")
target_link_libraries(reader4_android PUBLIC Qt6::Xml Qt6::Quick Qt6::Concurrent)
set(sp "${pb_build}/subprojects")
target_link_libraries(colosseum PRIVATE reader4_android
    "-Wl,--start-group" "${pb_build}/libplutobook.a"
    "${sp}/cairo-1.18.4/src/libcairo.a"
    "${sp}/pixman-0.43.4/pixman/libpixman-1.a"
    "${sp}/pixman-0.43.4/pixman/libpixman-arm-neon.a"
    "${sp}/fontconfig-2.18.3/libfontconfig.a"
    "${sp}/freetype-2.15.0/libfreetype.a"
    "${sp}/harfbuzz-13.0.1/src/libharfbuzz.a"
    "${sp}/icu/source/i18n/libsicui18n.a"
    "${sp}/icu/source/common/libsicuuc.a"
    "${sp}/icu/source/stubdata/libsicudata.a"
    "${sp}/expat-2.8.5/libexpat.a"
    "${sp}/libpng-1.6.55/libpng16.a"
    "${sp}/zlib-1.3.2/libz.a"
    "-Wl,--end-group")
qt_add_shaders(colosseum "reader4_shaders" PREFIX "/Reader4" BASE "${r4}"
    FILES reader4/contents.frag reader4/leather.frag reader4/paper.frag)
qt_add_resources(colosseum "reader4_qml" PREFIX "/Reader4" BASE "${r4}"
    FILES reader4/NativeReader.qml reader4/PaperBook.qml)
set(leather "${CMAKE_CURRENT_SOURCE_DIR}/../assets/universes/hall/sherlock-holmes/leather.webp")
set_source_files_properties("${leather}" PROPERTIES QT_RESOURCE_ALIAS leather.webp)
qt_add_resources(colosseum "reader4_leather" PREFIX "/Reader4" FILES "${leather}")
set(tile "${CMAKE_CURRENT_BINARY_DIR}/grain.png")
add_custom_command(OUTPUT "${tile}" COMMAND "${Python3_EXECUTABLE}" "${r4}/grain.py"
    "${tile}" DEPENDS "${r4}/grain.py" VERBATIM)
set_source_files_properties("${tile}" PROPERTIES QT_RESOURCE_ALIAS grain.png)
qt_add_resources(colosseum "reader4_grain" PREFIX "/Reader4" FILES "${tile}")
set(reader_data "${COLOSSEUM_ANDROID_PACKAGE_DIR}/assets/reader4")
configure_file("${pb}/subprojects/icu/source/data/in/icudt78l.dat" "${reader_data}/icudt78l.dat" COPYONLY)
foreach(name english.ifo english.idx english.dict WordNet-LICENSE.txt)
    configure_file("${COLOSSEUM_WORDNET_DIR}/${name}" "${reader_data}/${name}" COPYONLY)
endforeach()
