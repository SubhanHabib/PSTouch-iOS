cmake_minimum_required(VERSION 3.25)
project(RecompSaves LANGUAGES C)
# Swift static library plus an Objective-C header (RecompSaves-Swift.h) for Objective-C++ hosts such as the
# PS3 launcher. Built with swiftc directly, like RecompGamepad's launcher, so a C++ host needs no Swift toolchain setup.
if(CMAKE_SYSTEM_NAME STREQUAL "iOS")
    set(saves_os ios)
elseif(CMAKE_SYSTEM_NAME STREQUAL "tvOS")
    set(saves_os tvos)
else()
    set(saves_os macosx)
endif()
if(CMAKE_OSX_SYSROOT MATCHES "[Ss]imulator")
    set(saves_variant "-simulator")
endif()
set(saves_arch "${CMAKE_OSX_ARCHITECTURES}")
if(NOT saves_arch)
    set(saves_arch "${CMAKE_SYSTEM_PROCESSOR}")
endif()
file(GLOB saves_sources CONFIGURE_DEPENDS "${CMAKE_CURRENT_SOURCE_DIR}/Sources/RecompSaves/*.swift")
set(saves_archive "${CMAKE_CURRENT_BINARY_DIR}/libRecompSaves.a")
set(saves_header_dir "${CMAKE_CURRENT_BINARY_DIR}/include")
add_custom_command(OUTPUT "${saves_archive}" "${saves_header_dir}/RecompSaves-Swift.h"
    COMMAND ${CMAKE_COMMAND} -E make_directory "${saves_header_dir}"
    COMMAND xcrun swiftc -swift-version 5 -O -parse-as-library -emit-library -static
        -module-name RecompSaves -sdk "${CMAKE_OSX_SYSROOT}"
        -target "${saves_arch}-apple-${saves_os}${CMAKE_OSX_DEPLOYMENT_TARGET}${saves_variant}"
        -emit-objc-header -emit-objc-header-path "${saves_header_dir}/RecompSaves-Swift.h"
        ${saves_sources} -o "${saves_archive}"
    DEPENDS ${saves_sources} VERBATIM)
add_custom_target(RecompSavesArchive DEPENDS "${saves_archive}")
add_library(RecompSaves STATIC IMPORTED GLOBAL)
set_target_properties(RecompSaves PROPERTIES IMPORTED_LOCATION "${saves_archive}"
    INTERFACE_INCLUDE_DIRECTORIES "${saves_header_dir}"
    INTERFACE_LINK_LIBRARIES "-framework CloudKit")
add_dependencies(RecompSaves RecompSavesArchive)
