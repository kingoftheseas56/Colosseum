# Loaded by the Windows development launcher at the end of project(colosseum).
if(NOT COLOSSEUM_LIVEPP_SDK)
    return()
endif()

if(NOT WIN32 OR NOT CMAKE_CXX_COMPILER_ID STREQUAL "MSVC"
        OR NOT CMAKE_CXX_COMPILER_ARCHITECTURE_ID STREQUAL "x64")
    message(FATAL_ERROR "Colosseum Live++ requires Windows and the x64 MSVC toolchain.")
endif()

# The application target is declared after project(). Defer so regular builds
# and the other targets can use their existing compiler and linker settings.
function(colosseum_enable_livepp)
    target_sources(colosseum PRIVATE devtools/LivePPAgent.cpp)
    target_include_directories(colosseum SYSTEM PRIVATE "${COLOSSEUM_LIVEPP_SDK}/API/x64")
    target_compile_options(colosseum PRIVATE
        "$<$<COMPILE_LANGUAGE:CXX>:/Z7;/Gm-;/Gy;/Gw>")
    target_link_options(colosseum PRIVATE /FUNCTIONPADMIN /DEBUG:FULL /OPT:NOREF /OPT:NOICF)
    message(STATUS "Live++ enabled for the Colosseum development executable")
endfunction()

cmake_language(DEFER CALL colosseum_enable_livepp)
