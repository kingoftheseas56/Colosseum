# Build a local dictionary only on desktop kits with a converter.
# macOS uses the system spell checker. A missing converter still allows
# installed dictionaries or a QTWEBENGINE_DICTIONARIES_PATH override.
function(feria_add_spelling target)
    if(APPLE OR CMAKE_CROSSCOMPILING OR NOT TARGET Qt6::qwebengine_convert_dict
            OR NOT COMMAND qt6_add_webengine_dictionary)
        return()
    endif()
    set(source "${CMAKE_CURRENT_FUNCTION_LIST_DIR}/../third_party/scowl-en")
    get_target_property(output ${target} BINARY_DIR)
    qt6_add_webengine_dictionary(TARGET ${target}
        SOURCE "${source}/en_US.dic"
        OUTPUT_DIRECTORY "${output}")
    # Qt tracks the .dic. Its converter also consumes the adjacent .aff.
    get_property(multi GLOBAL PROPERTY GENERATOR_IS_MULTI_CONFIG)
    if(multi)
        string(APPEND output "/dict")
    endif()
    add_custom_command(OUTPUT "${output}/qtwebengine_dictionaries/en_US.bdic"
        APPEND DEPENDS "${source}/en_US.aff")
    foreach(notice README.md README_en_US.txt)
        file(GENERATE OUTPUT "$<TARGET_FILE_DIR:${target}>/qtwebengine_dictionaries/${notice}"
            INPUT "${source}/${notice}")
    endforeach()
endfunction()
