cmake_minimum_required(VERSION 3.25)
project(RecompGamepad LANGUAGES OBJC)
add_library(RecompGamepadCore STATIC
    Sources/RecompGamepadCore/ControllerView.m
    Sources/RecompGamepadCore/GameLayout.m)
target_include_directories(RecompGamepadCore PUBLIC Sources/RecompGamepadCore/include)
target_compile_options(RecompGamepadCore PRIVATE -fobjc-arc)
target_link_libraries(RecompGamepadCore PUBLIC "-framework QuartzCore")
if(CMAKE_SYSTEM_NAME STREQUAL "iOS")
    target_link_libraries(RecompGamepadCore PUBLIC "-framework UIKit")
else()
    target_link_libraries(RecompGamepadCore PUBLIC "-framework AppKit")
endif()
