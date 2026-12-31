cmake_minimum_required(VERSION 3.25)
project(PSTouch-iOS LANGUAGES C OBJC)
add_library(PSTouchCore STATIC
    Sources/PSTouchCore/ControllerView.m
    Sources/PSTouchCore/GameSettings.m
    Sources/PSTouchCore/GameLayout.m
    Sources/PSTouchCore/PerformanceStats.m
    Sources/PSTouchCore/RacingControls.m
    Sources/PSTouchCore/TouchLayoutSettings.m)
target_include_directories(PSTouchCore PUBLIC Sources/PSTouchCore/include)
target_compile_options(PSTouchCore PRIVATE -fobjc-arc)
target_link_libraries(PSTouchCore PUBLIC "-framework QuartzCore" "-framework Metal")
if(CMAKE_SYSTEM_NAME STREQUAL "iOS" OR CMAKE_SYSTEM_NAME STREQUAL "tvOS")
    target_link_libraries(PSTouchCore PUBLIC "-framework UIKit")
else()
    target_link_libraries(PSTouchCore PUBLIC "-framework AppKit")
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
    "${CMAKE_CURRENT_SOURCE_DIR}/Sources/PSTouchLauncher/ConsoleLauncher.swift"
    "${CMAKE_CURRENT_SOURCE_DIR}/Sources/PSTouchLauncher/ConsoleBackdrop.swift"
    "${CMAKE_CURRENT_SOURCE_DIR}/Sources/PSTouchLauncher/NativeLauncher.swift"
    "${CMAKE_CURRENT_SOURCE_DIR}/Sources/PSTouchLauncher/GameStorage.swift"
    "${CMAKE_CURRENT_SOURCE_DIR}/Sources/PSTouchLauncher/MenuInput.swift"
    "${CMAKE_CURRENT_SOURCE_DIR}/Sources/PSTouchLauncher/PS3Menu.swift"
    "${CMAKE_CURRENT_SOURCE_DIR}/Sources/PSTouchLauncher/PS3Icons.swift"
    "${CMAKE_CURRENT_SOURCE_DIR}/Sources/PSTouchLauncher/PS3Wave.swift"
    "${CMAKE_CURRENT_SOURCE_DIR}/Sources/PSTouchLauncher/PS2Menu.swift"
    "${CMAKE_CURRENT_SOURCE_DIR}/Sources/PSTouchLauncher/PS2Objects.swift"
    "${CMAKE_CURRENT_SOURCE_DIR}/Sources/PSTouchLauncher/DiscArt.swift"
    "${CMAKE_CURRENT_SOURCE_DIR}/Sources/PSTouchLauncher/DiscIcons.swift"
    "${CMAKE_CURRENT_SOURCE_DIR}/Sources/PSTouchLauncher/DiscReader.swift")
set(launcher_archive "${CMAKE_CURRENT_BINARY_DIR}/libPSTouchLauncher.a")
add_custom_command(OUTPUT "${launcher_archive}"
    COMMAND xcrun swiftc -swift-version 5 -O -parse-as-library -emit-library -static
        -module-name PSTouchLauncher -sdk "${CMAKE_OSX_SYSROOT}"
        -target "${launcher_arch}-apple-${launcher_os}${CMAKE_OSX_DEPLOYMENT_TARGET}${launcher_variant}"
        ${launcher_sources} -o "${launcher_archive}"
    DEPENDS ${launcher_sources} VERBATIM)
add_custom_target(PSTouchLauncherArchive DEPENDS "${launcher_archive}")
add_library(PSTouchLauncher STATIC IMPORTED GLOBAL)
set_target_properties(PSTouchLauncher PROPERTIES IMPORTED_LOCATION "${launcher_archive}")
add_dependencies(PSTouchLauncher PSTouchLauncherArchive)

# Cross-device saves: a Swift static library plus an Objective-C header (PSTouchSaves-Swift.h) for
# Objective-C++ hosts such as the PS3 launcher. Built with swiftc directly, like the launcher above.
file(GLOB saves_sources CONFIGURE_DEPENDS "${CMAKE_CURRENT_SOURCE_DIR}/Sources/PSTouchSaves/*.swift")
set(saves_archive "${CMAKE_CURRENT_BINARY_DIR}/libPSTouchSaves.a")
set(saves_header_dir "${CMAKE_CURRENT_BINARY_DIR}/include")
add_custom_command(OUTPUT "${saves_archive}" "${saves_header_dir}/PSTouchSaves-Swift.h"
    COMMAND ${CMAKE_COMMAND} -E make_directory "${saves_header_dir}"
    COMMAND xcrun swiftc -swift-version 5 -O -parse-as-library -emit-library -static
        -module-name PSTouchSaves -sdk "${CMAKE_OSX_SYSROOT}"
        -target "${launcher_arch}-apple-${launcher_os}${CMAKE_OSX_DEPLOYMENT_TARGET}${launcher_variant}"
        -emit-objc-header -emit-objc-header-path "${saves_header_dir}/PSTouchSaves-Swift.h"
        ${saves_sources} -o "${saves_archive}"
    DEPENDS ${saves_sources} VERBATIM)
add_custom_target(PSTouchSavesArchive DEPENDS "${saves_archive}")
add_library(PSTouchSaves STATIC IMPORTED GLOBAL)
set_target_properties(PSTouchSaves PROPERTIES IMPORTED_LOCATION "${saves_archive}"
    INTERFACE_INCLUDE_DIRECTORIES "${saves_header_dir}"
    INTERFACE_LINK_LIBRARIES "-framework CloudKit")
add_dependencies(PSTouchSaves PSTouchSavesArchive)

# Signs code made on the device with the player's own certificate (shared by the PS1, PS2 and PS3 apps).
add_library(PSTouchCodeSign STATIC
    Sources/PSTouchCodeSign/nfs_codesign.c
    Sources/PSTouchCodeSign/nfs_codesign_store.c)
target_include_directories(PSTouchCodeSign PUBLIC Sources/PSTouchCodeSign/include)
target_link_libraries(PSTouchCodeSign PUBLIC "-framework Security" "-framework CoreFoundation")

# The "Signing certificate" screen: file picker, password and status (iPhone and iPad).
if(CMAKE_SYSTEM_NAME STREQUAL "iOS")
    add_library(PSTouchCodeSignUI STATIC Sources/PSTouchCodeSignUI/PSTouchSigningCertificate.m)
    target_include_directories(PSTouchCodeSignUI PUBLIC Sources/PSTouchCodeSignUI/include)
    target_compile_options(PSTouchCodeSignUI PRIVATE -fobjc-arc)
    target_link_libraries(PSTouchCodeSignUI PUBLIC PSTouchCodeSign "-framework UIKit" "-framework UniformTypeIdentifiers")
endif()
