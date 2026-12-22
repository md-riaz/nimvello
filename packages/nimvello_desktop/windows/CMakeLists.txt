cmake_minimum_required(VERSION 3.14)
project(nimvello_desktop LANGUAGES CXX)

set(PLUGIN_NAME "nimvello_desktop_plugin")
add_library(${PLUGIN_NAME} SHARED
  "nimvello_desktop_plugin.cpp"
  "startup.cpp"
)
apply_standard_settings(${PLUGIN_NAME})
target_compile_definitions(${PLUGIN_NAME} PRIVATE FLUTTER_PLUGIN_IMPL NOMINMAX)
target_include_directories(${PLUGIN_NAME} INTERFACE "${CMAKE_CURRENT_SOURCE_DIR}/include")
target_link_libraries(${PLUGIN_NAME} PRIVATE flutter flutter_wrapper_plugin)
set(nimvello_desktop_bundled_libraries "" PARENT_SCOPE)
