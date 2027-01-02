# Some Homebrew Qt builds contain only the Darwin backend. It ignores both
# QVideoFrameInput and the encrypted QIODevice used for video notes.
# Use the matching Qt distribution's plugin without changing the system Qt.
if(NOT Qt6_VERSION VERSION_EQUAL "6.10.1")
    message(FATAL_ERROR "Video notes require Qt Multimedia with the FFmpeg plugin. Install the Qt macOS kit matching Qt ${Qt6_VERSION}.")
endif()

set(media_dir "${CMAKE_CURRENT_BINARY_DIR}/_deps/qt-multimedia-${Qt6_VERSION}")
set(media_archive "${media_dir}/qtmultimedia.7z")
set(media_url "https://download.qt.io/online/qtsdkrepository/mac_x64/desktop/qt6_6101/qt6_6101/qt.qt6.6101.addons.qtmultimedia.clang_64")
file(MAKE_DIRECTORY "${media_dir}")
file(DOWNLOAD
    "${media_url}/6.10.1-0-202511161842qtmultimedia-MacOS-MacOS_15-Clang-MacOS-MacOS_15-X86_64-ARM64.7z"
    "${media_archive}" TLS_VERIFY ON
    EXPECTED_HASH SHA256=4e930027523c57962a5d17c82a4001b70376ec7341ddfc5c8dd3b199601957c2)
file(ARCHIVE_EXTRACT INPUT "${media_archive}" DESTINATION "${media_dir}"
    PATTERNS "plugins/multimedia/libffmpegmediaplugin.dylib" "lib/libav*.dylib" "lib/libsw*.dylib")

set(media_bundle "$<TARGET_BUNDLE_CONTENT_DIR:patronus>")
set_property(TARGET patronus APPEND PROPERTY BUILD_RPATH "@executable_path/../Frameworks")
add_custom_command(TARGET patronus POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E make_directory "${media_bundle}/PlugIns/multimedia" "${media_bundle}/Frameworks"
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
        "${media_dir}/plugins/multimedia/libffmpegmediaplugin.dylib" "${media_bundle}/PlugIns/multimedia/"
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
        "${media_dir}/lib/libavcodec.61.dylib" "${media_dir}/lib/libavformat.61.dylib"
        "${media_dir}/lib/libavutil.59.dylib" "${media_dir}/lib/libswresample.5.dylib"
        "${media_dir}/lib/libswscale.8.dylib" "${media_bundle}/Frameworks/"
    VERBATIM)
