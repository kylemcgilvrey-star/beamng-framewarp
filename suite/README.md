# BeamNG Performance Suite (work in progress)

One installer that adds frame generation, NVIDIA Reflex, Frame Warp, an LOD and draw-distance
overhaul, and an in-game settings menu (F3) to BeamNG.drive.

The full research and design notes are in [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

## Status

| Component | State |
|---|---|
| Game mod: LOD overhaul, F3 menu, overlay, profiles, diagnostics | Tested in game by Kyle (LOD and menu work) |
| Native add-on: Reflex, FPS limiter, GPU check, live stats, Frame Warp and frame gen status | Written, compile-checked, waiting for an in-game test |
| Installer | Not started |

## Folder layout

```
suite/
  game-mod/        BeamNG mod, packed into perfsuite.zip
    scripts/perfsuite/modScript.lua          loads the modules below
    lua/ge/extensions/perfsuite/
      main.lua          game events -> modules, every call guarded
      config.lua        settings file, presets, profiles, input checking
      lod.lua           LOD and draw-distance knobs, with restore
      gamesettings.lua  finds the game's own DLSS / render scale / sharpness settings
      bridge.lua        JSON link to the native add-on
      overlay.lua       FPS / frametime overlay
      menu.lua          F3 menu and its theme
      diagnostics.lua   writes settings/perfsuite/diagnostics.json
      util.lua          guarded engine calls
    lua/ge/extensions/core/input/actions/perfsuite.json   menu key actions
    settings/inputmaps/keyboard_perfsuite.json            F3 default binding
  native/          ReShade add-on BNGPerfSuite.addon64 (C++17, CMake, MSVC)
    src/main.cpp        Reflex, GPU check, stats, status file
    src/json_lite.hpp   small JSON reader/writer for the two link files
  tests/           LuaJIT tests with stand-ins for the game's APIs
  tools/           build_mod_zip.py
  docs/            architecture and test steps
```

## Building

The GitHub Actions workflow `.github/workflows/perfsuite.yml` checks syntax, runs the tests and
uploads `perfsuite.zip` as a build artifact on every push to the `perf-suite` branch.

To build by hand you need LuaJIT and Python 3:

```
luajit suite/tests/run_tests.lua suite/game-mod
python3 suite/tools/build_mod_zip.py perfsuite.zip
```

### Native add-on

Visual Studio 2022 or newer (Desktop C++), CMake 3.20+, and two header checkouts:

```
git clone --depth 1 --branch v6.9.1 https://github.com/crosire/reshade deps/reshade
git clone --depth 1 https://github.com/NVIDIA/nvapi deps/nvapi
cmake -S suite/native -B build -A x64 -DRESHADE_DIR=deps/reshade -DNVAPI_DIR=deps/nvapi
cmake --build build --config Release
```

The ReShade tag must not be newer than the ReShade the installer puts in the game, or ReShade
refuses the add-on. NVAPI is MIT-licensed; no NVIDIA DLLs are built into or shipped with the add-on.

## Files the mod writes

All in the BeamNG user folder, under `settings/perfsuite/`:
`config.json` (settings), `profiles/*.json`, `lod_base.json` (the game's original LOD values),
`diagnostics.json`, `native_request.json` (read by the native add-on). Deleting the folder resets everything.
