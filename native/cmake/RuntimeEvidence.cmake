# Build metadata is optional; the application never depends on the Python harness.
# Without Python, native code returns explicit unknown provenance/ownership.
find_package(Python3 QUIET COMPONENTS Interpreter)
if(Python3_Interpreter_FOUND)
    set(_colosseum_runtime_generated "${CMAKE_CURRENT_BINARY_DIR}/runtime-evidence")
    set(_colosseum_runtime_repo "${CMAKE_CURRENT_SOURCE_DIR}/..")
    file(MAKE_DIRECTORY "${_colosseum_runtime_generated}")
    add_custom_target(colosseum_runtime_metadata
        COMMAND "${Python3_EXECUTABLE}" -B
            "${CMAKE_CURRENT_SOURCE_DIR}/tools/generate_runtime_build_identity.py"
            --repo "${_colosseum_runtime_repo}"
            --output "${_colosseum_runtime_generated}/RuntimeBuildIdentityData.h"
            --manifest "${_colosseum_runtime_generated}/build-source.json"
        COMMAND "${Python3_EXECUTABLE}" -B
            "${CMAKE_CURRENT_SOURCE_DIR}/tools/generate_runtime_source_index.py"
            --repo "${_colosseum_runtime_repo}" --qml-root qml
            --output "${_colosseum_runtime_generated}/RuntimeSourceIndexData.h"
        BYPRODUCTS
            "${_colosseum_runtime_generated}/RuntimeBuildIdentityData.h"
            "${_colosseum_runtime_generated}/RuntimeSourceIndexData.h"
            "${_colosseum_runtime_generated}/build-source.json"
        COMMENT "Recording Colosseum runtime source ownership and build provenance"
        VERBATIM)
    add_dependencies(colosseum colosseum_runtime_metadata)
    target_include_directories(colosseum PRIVATE "${_colosseum_runtime_generated}")
    add_custom_command(TARGET colosseum POST_BUILD
        COMMAND "${Python3_EXECUTABLE}" -B
            "${CMAKE_CURRENT_SOURCE_DIR}/tools/generate_runtime_build_identity.py"
            --repo "${_colosseum_runtime_repo}"
            --manifest "${_colosseum_runtime_generated}/build-source.json" --verify
        COMMENT "Checking source did not change during the build"
        VERBATIM)
endif()
