cmake_minimum_required(VERSION 3.16)

if(NOT WIN32)
    return()
endif()

# Qt WebEngine is Feria's only engine (2026-12-06). The WebView2 host probe was
# removed with the WebView2 adapter; the Qt browser harness remains.
if(TARGET feria_discovery)
    add_executable(feria_browser_harness browser_main.cpp)
    target_link_libraries(feria_browser_harness PRIVATE feria_discovery Qt6::Quick Qt6::WebEngineQuick)
endif()
