# Verify source and staging trees for the bundled catalogue before assembly.
function(colosseum_assert_split_vinyl_runtime runtime)
    file(GLOB resolver
        "${runtime}/yt_dlp*"
        "${runtime}/Lib/site-packages/yt_dlp*"
        "${runtime}/lib/python*/site-packages/yt_dlp*"
        "${runtime}/Lib/site-packages/Scripts/yt-dlp*"
        "${runtime}/Scripts/yt-dlp*"
        "${runtime}/bin/yt-dlp*")
    if(resolver)
        message(FATAL_ERROR
            "The Vinyl runtime at ${runtime} still contains yt-dlp. "
            "Use a fresh catalogue runtime from scripts/vinyl/prepare-runtime.ps1 and a clean app staging directory.")
    endif()
endfunction()

if(DEFINED VINYL_RUNTIME_TREE)
    colosseum_assert_split_vinyl_runtime("${VINYL_RUNTIME_TREE}")
endif()
