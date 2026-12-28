# What colosseum-stream needs, shared with the test that compiles the engine in.
include_guard(GLOBAL)

# The system shared library hides its uTP internals. Only the standalone
# stream helper needs these. Keep the app's download engine on its system ABI.
function(colosseum_stream_transport)
    include(FetchContent)
    set(BUILD_SHARED_LIBS OFF)
    set(webtorrent OFF)
    set(CMAKE_AUTOMOC OFF)
    set(CMAKE_AUTORCC OFF)
    set(CMAKE_AUTOUIC OFF)
    FetchContent_Declare(stream_transport
        URL https://github.com/arvidn/libtorrent/releases/download/v2.1.3/libtorrent-rasterbar-2.1.3.tar.gz
        URL_HASH SHA256=de05681acc564651211b4351af7d633a7a225587f0604611d657729dec299ae6
        EXCLUDE_FROM_ALL)
    FetchContent_MakeAvailable(stream_transport)
    # asio::cancel_after arrived in 1.86. On Ubuntu 24.04, use the same
    # newer Boost headers for both sides of the uTP boundary.
    if(Boost_VERSION VERSION_GREATER_EQUAL 1.86)
        return()
    endif()
    set(dir "${CMAKE_BINARY_DIR}/_deps/boost_1_90_0")
    if(NOT EXISTS "${dir}/boost/version.hpp")
        set(archive "${CMAKE_BINARY_DIR}/_deps/boost_1_90_0.tar.bz2")
        file(DOWNLOAD https://archives.boost.io/release/1.90.0/source/boost_1_90_0.tar.bz2 "${archive}"
            EXPECTED_HASH SHA256=49551aff3b22cbc5c5a9ed3dbc92f0e23ea50a0f7325b0d198b705e8ee3fc305)
        file(ARCHIVE_EXTRACT INPUT "${archive}" DESTINATION "${CMAKE_BINARY_DIR}/_deps"
            PATTERNS "boost_1_90_0/boost/*")
        file(REMOVE "${archive}")
    endif()
    target_include_directories(torrent-rasterbar BEFORE PUBLIC "$<BUILD_INTERFACE:${dir}>")
endfunction()

function(colosseum_stream_engine target)
    target_compile_definitions(${target} PRIVATE COLOSSEUM_UTP)
    if(WIN32 OR ANDROID)
        target_link_libraries(${target} PRIVATE colosseum_libtorrent)
        if(WIN32)
            target_compile_definitions(${target} PRIVATE NOMINMAX WIN32_LEAN_AND_MEAN _WIN32_WINNT=0x0A00)
        endif()
    else()
        if(NOT TARGET torrent-rasterbar)
            colosseum_stream_transport()
        endif()
        find_package(Threads REQUIRED)
        target_link_libraries(${target} PRIVATE torrent-rasterbar OpenSSL::SSL OpenSSL::Crypto Threads::Threads)
    endif()
endfunction()
