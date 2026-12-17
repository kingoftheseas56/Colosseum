# lexbor (Apache-2.0): HTML parser with CSS selectors for the Tankorent engine,
# which reads site files describing web pages. Qt has no HTML DOM.
# Fetched at configure time, pinned by hash; only the seven modules the engine
# needs (core dom ns tag html css selectors) are compiled, as one static library.
if(TARGET colosseum_lexbor)
    return()
endif()

enable_language(C)
include(FetchContent)
FetchContent_Declare(colosseum_lexbor_src
    URL https://github.com/lexbor/lexbor/archive/refs/tags/v3.0.0.tar.gz
    URL_HASH SHA256=eafaa79ef9871f0bbb1978eda8677d184f7ecdcaa203d7cd25b3f86e32c014c2
    SOURCE_SUBDIR colosseum-populate-only   # no add_subdirectory: we build our own target
    DOWNLOAD_EXTRACT_TIMESTAMP TRUE)
FetchContent_MakeAvailable(colosseum_lexbor_src)

set(_colosseum_lexbor_root "${colosseum_lexbor_src_SOURCE_DIR}/source")
set(_colosseum_lexbor_sources "")
foreach(_module core dom ns tag html css selectors)
    file(GLOB_RECURSE _module_sources CONFIGURE_DEPENDS "${_colosseum_lexbor_root}/lexbor/${_module}/*.c")
    list(APPEND _colosseum_lexbor_sources ${_module_sources})
endforeach()
if(WIN32)
    file(GLOB _port_sources "${_colosseum_lexbor_root}/lexbor/ports/windows_nt/lexbor/core/*.c")
else()
    file(GLOB _port_sources "${_colosseum_lexbor_root}/lexbor/ports/posix/lexbor/core/*.c")
endif()
list(APPEND _colosseum_lexbor_sources ${_port_sources})

add_library(colosseum_lexbor STATIC ${_colosseum_lexbor_sources})
target_include_directories(colosseum_lexbor SYSTEM PUBLIC "${_colosseum_lexbor_root}")
target_compile_definitions(colosseum_lexbor PUBLIC LEXBOR_STATIC PRIVATE LEXBOR_BUILDING)
if(MSVC)
    target_compile_definitions(colosseum_lexbor PRIVATE _CRT_SECURE_NO_WARNINGS)
    target_compile_options(colosseum_lexbor PRIVATE /W0)
else()
    target_compile_options(colosseum_lexbor PRIVATE -w)
    set_target_properties(colosseum_lexbor PROPERTIES C_STANDARD 99 POSITION_INDEPENDENT_CODE ON)
endif()
