cmake_minimum_required(VERSION 3.25)
project(PortKit LANGUAGES C OBJC)
add_library(PortKitCore STATIC
    Sources/PortKitCore/ControllerView.m
    Sources/PortKitCore/GameSettings.m
    Sources/PortKitCore/GameLayout.m
    Sources/PortKitCore/PerformanceStats.m
    Sources/PortKitCore/RacingControls.m
    Sources/PortKitCore/TouchLayoutSettings.m)
target_include_directories(PortKitCore PUBLIC Sources/PortKitCore/include)
target_compile_options(PortKitCore PRIVATE -fobjc-arc)
target_link_libraries(PortKitCore PUBLIC "-framework QuartzCore" "-framework Metal")
if(CMAKE_SYSTEM_NAME STREQUAL "iOS" OR CMAKE_SYSTEM_NAME STREQUAL "tvOS")
    target_link_libraries(PortKitCore PUBLIC "-framework UIKit")
else()
    target_link_libraries(PortKitCore PUBLIC "-framework AppKit")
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
    "${CMAKE_CURRENT_SOURCE_DIR}/Sources/PortKitLauncher/ConsoleLauncher.swift"
    "${CMAKE_CURRENT_SOURCE_DIR}/Sources/PortKitLauncher/ConsoleBackdrop.swift"
    "${CMAKE_CURRENT_SOURCE_DIR}/Sources/PortKitLauncher/WebDashboard.swift"
    "${CMAKE_CURRENT_SOURCE_DIR}/Sources/PortKitLauncher/NativeLauncher.swift"
    "${CMAKE_CURRENT_SOURCE_DIR}/Sources/PortKitLauncher/GameStorage.swift")
set(launcher_archive "${CMAKE_CURRENT_BINARY_DIR}/libPortKitLauncher.a")
add_custom_command(OUTPUT "${launcher_archive}"
    COMMAND xcrun swiftc -swift-version 5 -O -parse-as-library -emit-library -static
        -module-name PortKitLauncher -sdk "${CMAKE_OSX_SYSROOT}"
        -target "${launcher_arch}-apple-${launcher_os}${CMAKE_OSX_DEPLOYMENT_TARGET}${launcher_variant}"
        ${launcher_sources} -o "${launcher_archive}"
    DEPENDS ${launcher_sources} VERBATIM)
add_custom_target(PortKitLauncherArchive DEPENDS "${launcher_archive}")
add_library(PortKitLauncher STATIC IMPORTED GLOBAL)
set_target_properties(PortKitLauncher PROPERTIES IMPORTED_LOCATION "${launcher_archive}")
add_dependencies(PortKitLauncher PortKitLauncherArchive)

# Cross-device saves: a Swift static library plus an Objective-C header (PortKitSaves-Swift.h) for
# Objective-C++ hosts such as the PS3 launcher. Built with swiftc directly, like the launcher above.
file(GLOB saves_sources CONFIGURE_DEPENDS "${CMAKE_CURRENT_SOURCE_DIR}/Sources/PortKitSaves/*.swift")
set(saves_archive "${CMAKE_CURRENT_BINARY_DIR}/libPortKitSaves.a")
set(saves_header_dir "${CMAKE_CURRENT_BINARY_DIR}/include")
add_custom_command(OUTPUT "${saves_archive}" "${saves_header_dir}/PortKitSaves-Swift.h"
    COMMAND ${CMAKE_COMMAND} -E make_directory "${saves_header_dir}"
    COMMAND xcrun swiftc -swift-version 5 -O -parse-as-library -emit-library -static
        -module-name PortKitSaves -sdk "${CMAKE_OSX_SYSROOT}"
        -target "${launcher_arch}-apple-${launcher_os}${CMAKE_OSX_DEPLOYMENT_TARGET}${launcher_variant}"
        -emit-objc-header -emit-objc-header-path "${saves_header_dir}/PortKitSaves-Swift.h"
        ${saves_sources} -o "${saves_archive}"
    DEPENDS ${saves_sources} VERBATIM)
add_custom_target(PortKitSavesArchive DEPENDS "${saves_archive}")
add_library(PortKitSaves STATIC IMPORTED GLOBAL)
set_target_properties(PortKitSaves PROPERTIES IMPORTED_LOCATION "${saves_archive}"
    INTERFACE_INCLUDE_DIRECTORIES "${saves_header_dir}"
    INTERFACE_LINK_LIBRARIES "-framework CloudKit")
add_dependencies(PortKitSaves PortKitSavesArchive)
