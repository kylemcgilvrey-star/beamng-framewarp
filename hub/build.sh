#!/bin/sh
# Builds FrameWarpHub.addon64 with mingw-w64 (Linux) or MSYS2 (Windows).
set -e
cd "$(dirname "$0")"
CXX=${CXX:-x86_64-w64-mingw32-g++-posix}
$CXX -std=c++17 -O2 -shared -static -static-libgcc -static-libstdc++ \
  -DWIN32_LEAN_AND_MEAN -DNOMINMAX -DImTextureID=ImU64 \
  -Ithird_party/mingw_shim -Ithird_party/reshade/include -Ithird_party/imgui \
  -Wall -Wno-unknown-pragmas -Wno-missing-field-initializers \
  src/hub.cpp -o FrameWarpHub.addon64 -Wl,--subsystem,windows -s
echo "built $(pwd)/FrameWarpHub.addon64"
