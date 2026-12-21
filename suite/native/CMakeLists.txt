# BeamNG Performance Suite native add-on (BNGPerfSuite.addon64), a ReShade add-on.
# Needs Visual Studio 2022 or newer (MSVC, x64) and two header checkouts:
#   RESHADE_DIR  https://github.com/crosire/reshade at the release tag the installer ships (include/)
#   NVAPI_DIR    https://github.com/NVIDIA/nvapi (nvapi.h, amd64/nvapi64.lib, MIT licence)
cmake_minimum_required(VERSION 3.20)
project(BNGPerfSuite LANGUAGES CXX)

set(RESHADE_DIR "" CACHE PATH "Path to a crosire/reshade checkout")
set(NVAPI_DIR "" CACHE PATH "Path to an NVIDIA/nvapi checkout")
if(NOT EXISTS "${RESHADE_DIR}/include/reshade.hpp")
  message(FATAL_ERROR "Set RESHADE_DIR to a crosire/reshade checkout")
endif()
if(NOT EXISTS "${NVAPI_DIR}/nvapi.h")
  message(FATAL_ERROR "Set NVAPI_DIR to an NVIDIA/nvapi checkout")
endif()

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
# Static runtime, so players don't need the Visual C++ redistributable.
set(CMAKE_MSVC_RUNTIME_LIBRARY "MultiThreaded$<$<CONFIG:Debug>:Debug>")

add_library(BNGPerfSuite SHARED src/main.cpp src/json_lite.hpp)
target_include_directories(BNGPerfSuite PRIVATE "${RESHADE_DIR}/include" "${NVAPI_DIR}")
target_compile_definitions(BNGPerfSuite PRIVATE UNICODE _UNICODE NOMINMAX WIN32_LEAN_AND_MEAN)
target_compile_options(BNGPerfSuite PRIVATE /W4 /permissive- /utf-8)
target_link_libraries(BNGPerfSuite PRIVATE "${NVAPI_DIR}/amd64/nvapi64.lib" dxgi shell32 ole32)
set_target_properties(BNGPerfSuite PROPERTIES PREFIX "" SUFFIX ".addon64")
