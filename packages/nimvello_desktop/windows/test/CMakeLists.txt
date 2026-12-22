# Builds the startup tests without Flutter:
#
#   cmake -S windows/test -B build/startup_test
#   cmake --build build/startup_test --config Release
#   build/startup_test/Release/startup_test.exe
cmake_minimum_required(VERSION 3.14)
project(nimvello_desktop_startup_test LANGUAGES CXX)

add_executable(startup_test "../startup.cpp" "startup_test.cpp")
# The same settings a Flutter app gives its plugins.
target_compile_features(startup_test PRIVATE cxx_std_17)
target_compile_options(startup_test PRIVATE /W4 /WX /wd4100 /EHsc)
target_compile_definitions(startup_test PRIVATE
  UNICODE _UNICODE NOMINMAX FLUTTER_PLUGIN_IMPL _HAS_EXCEPTIONS=0)
