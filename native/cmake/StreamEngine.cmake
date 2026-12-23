# What colosseum-stream needs, shared with the test that compiles the engine in.
include_guard(GLOBAL)

function(colosseum_stream_engine target)
    if(WIN32)
        target_link_libraries(${target} PRIVATE colosseum_libtorrent)
        target_compile_definitions(${target} PRIVATE
            COLOSSEUM_UTP NOMINMAX WIN32_LEAN_AND_MEAN _WIN32_WINNT=0x0A00)
        return()
    endif()

    find_package(Threads REQUIRED)
    target_link_libraries(${target} PRIVATE OpenSSL::SSL OpenSSL::Crypto Threads::Threads)
    # asio::cancel_after arrived in Boost 1.86; Ubuntu 24.04 packages 1.83. The engine only
    # needs headers and links none of the system's Boost, so a newer set cannot clash.
    if(Boost_VERSION VERSION_GREATER_EQUAL 1.86)
        target_link_libraries(${target} PRIVATE Boost::headers)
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
    target_include_directories(${target} BEFORE PRIVATE "${dir}")
endfunction()
