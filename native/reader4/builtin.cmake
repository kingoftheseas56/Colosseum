set(reader4_sources
    ${r4}/ReaderPlugin.cpp
    ${r4}/third_party/lexicon/stardict.cpp
    ${r4}/third_party/lexicon/lemma_std.cpp
    ${r4}/third_party/spindle/core/Search.cpp
    ${r4}/third_party/spindle/core/ChapterText.cpp
    ${r4}/third_party/spindle/core/BlockIndex.cpp
    ${r4}/third_party/spindle/epub/EpubBook.cpp
    ${r4}/third_party/spindle/epub/PathUtil.cpp
    ${r4}/third_party/spindle/epub/ZipArchive.cpp)
qt_add_shaders(colosseum "reader4_shaders" PREFIX "/Reader4" BASE "${r4}"
    FILES ${r4}/contents.frag ${r4}/leather.frag ${r4}/paper.frag)
qt_add_resources(colosseum "reader4_qml" PREFIX "/Reader4" BASE "${r4}"
    FILES ${r4}/NativeReader.qml ${r4}/PaperBook.qml)
set(leather "${r4}/../../assets/universes/hall/sherlock-holmes/leather.webp")
set_source_files_properties("${leather}" PROPERTIES QT_RESOURCE_ALIAS leather.webp)
qt_add_resources(colosseum "reader4_leather" PREFIX "/Reader4" FILES "${leather}")
if(ANDROID)
    set(tile "${CMAKE_CURRENT_BINARY_DIR}/grain.png")
    add_custom_command(OUTPUT "${tile}" COMMAND "${Python3_EXECUTABLE}" "${r4}/grain.py"
        "${tile}" DEPENDS "${r4}/grain.py" VERBATIM)
else()
    set(tile "${COLOSSEUM_READER_PACK}/grain.png")
endif()
set_source_files_properties("${tile}" PROPERTIES QT_RESOURCE_ALIAS grain.png)
qt_add_resources(colosseum "reader4_grain" PREFIX "/Reader4" FILES "${tile}")
