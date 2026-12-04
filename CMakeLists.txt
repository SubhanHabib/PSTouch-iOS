cmake_minimum_required(VERSION 3.25)
project(RecompGamepad LANGUAGES C OBJC)
add_library(RecompGamepadCore STATIC
    Sources/RecompGamepadCore/ControllerView.m
    Sources/RecompGamepadCore/GameSettings.m
    Sources/RecompGamepadCore/GameLayout.m
    Sources/RecompGamepadCore/PerformanceStats.m
    Sources/RecompGamepadCore/RacingControls.m
    Sources/RecompGamepadCore/TouchLayoutSettings.m)
target_include_directories(RecompGamepadCore PUBLIC Sources/RecompGamepadCore/include)
target_compile_options(RecompGamepadCore PRIVATE -fobjc-arc)
target_link_libraries(RecompGamepadCore PUBLIC "-framework QuartzCore" "-framework Metal")
if(CMAKE_SYSTEM_NAME STREQUAL "iOS" OR CMAKE_SYSTEM_NAME STREQUAL "tvOS")
    target_link_libraries(RecompGamepadCore PUBLIC "-framework UIKit")
else()
    target_link_libraries(RecompGamepadCore PUBLIC "-framework AppKit")
endif()

# Ninja does not derive a Swift target triple from the iOS SDK in a C++ host.
# Pass the same SDK, architecture and minimum OS used by the native executable.
if(CMAKE_SYSTEM_NAME STREQUAL "iOS")
    set(launcher_os ios)
    if(CMAKE_OSX_SYSROOT MATCHES "[Ss]imulator")
        set(launcher_variant "-simulator")
    endif()
elseif(CMAKE_SYSTEM_NAME STREQUAL "tvOS")
    set(launcher_os tvos)
    if(CMAKE_OSX_SYSROOT MATCHES "[Ss]imulator")
        set(launcher_variant "-simulator")
    endif()
else()
    set(launcher_os macosx)
endif()
set(launcher_arch "${CMAKE_OSX_ARCHITECTURES}")
if(NOT launcher_arch)
    set(launcher_arch "${CMAKE_SYSTEM_PROCESSOR}")
endif()
set(launcher_sources
    "${CMAKE_CURRENT_SOURCE_DIR}/Sources/RecompLauncherUI/ConsoleLauncher.swift"
    "${CMAKE_CURRENT_SOURCE_DIR}/Sources/RecompLauncherUI/ConsoleBackdrop.swift"
    "${CMAKE_CURRENT_SOURCE_DIR}/Sources/RecompLauncherUI/WebDashboard.swift"
    "${CMAKE_CURRENT_SOURCE_DIR}/Sources/RecompLauncherUI/NativeLauncher.swift")
set(launcher_archive "${CMAKE_CURRENT_BINARY_DIR}/libRecompLauncherUI.a")
add_custom_command(OUTPUT "${launcher_archive}"
    COMMAND xcrun swiftc -swift-version 5 -O -parse-as-library -emit-library -static
        -module-name RecompLauncherUI -sdk "${CMAKE_OSX_SYSROOT}"
        -target "${launcher_arch}-apple-${launcher_os}${CMAKE_OSX_DEPLOYMENT_TARGET}${launcher_variant}"
        ${launcher_sources} -o "${launcher_archive}"
    DEPENDS ${launcher_sources} VERBATIM)
add_custom_target(RecompLauncherArchive DEPENDS "${launcher_archive}")
add_library(RecompLauncherUI STATIC IMPORTED GLOBAL)
set_target_properties(RecompLauncherUI PROPERTIES IMPORTED_LOCATION "${launcher_archive}")
add_dependencies(RecompLauncherUI RecompLauncherArchive)

# Cross-device saves: a Swift static library plus an Objective-C header (RecompSaves-Swift.h) for
# Objective-C++ hosts such as the PS3 launcher. Built with swiftc directly, like the launcher above.
file(GLOB saves_sources CONFIGURE_DEPENDS "${CMAKE_CURRENT_SOURCE_DIR}/Sources/RecompSaves/*.swift")
set(saves_archive "${CMAKE_CURRENT_BINARY_DIR}/libRecompSaves.a")
set(saves_header_dir "${CMAKE_CURRENT_BINARY_DIR}/include")
add_custom_command(OUTPUT "${saves_archive}" "${saves_header_dir}/RecompSaves-Swift.h"
    COMMAND ${CMAKE_COMMAND} -E make_directory "${saves_header_dir}"
    COMMAND xcrun swiftc -swift-version 5 -O -parse-as-library -emit-library -static
        -module-name RecompSaves -sdk "${CMAKE_OSX_SYSROOT}"
        -target "${launcher_arch}-apple-${launcher_os}${CMAKE_OSX_DEPLOYMENT_TARGET}${launcher_variant}"
        -emit-objc-header -emit-objc-header-path "${saves_header_dir}/RecompSaves-Swift.h"
        ${saves_sources} -o "${saves_archive}"
    DEPENDS ${saves_sources} VERBATIM)
add_custom_target(RecompSavesArchive DEPENDS "${saves_archive}")
add_library(RecompSaves STATIC IMPORTED GLOBAL)
set_target_properties(RecompSaves PROPERTIES IMPORTED_LOCATION "${saves_archive}"
    INTERFACE_INCLUDE_DIRECTORIES "${saves_header_dir}"
    INTERFACE_LINK_LIBRARIES "-framework CloudKit")
add_dependencies(RecompSaves RecompSavesArchive)
