# Test round 2: native add-on (Reflex, GPU check, live stats)

Takes about 10 minutes. You need the setup from your Frame Warp installer: ReShade with full
add-on support, installed for BeamNG.

## Install

1. On GitHub, open **Actions**, then the newest **Performance Suite build** run.
2. Download **perfsuite-game-mod** and **perfsuite-native-addon**.
3. Replace `perfsuite.zip` in your mods folder with the new one.
4. Unzip **perfsuite-native-addon** and put `BNGPerfSuite.addon64` in the same folder as
   `ReShade64.dll` / `dxgi.dll` (BeamNG's `Bin64` folder, next to `BeamNG.drive.x64.exe`).
5. Start the game with the Direct3D 12 renderer and load a map.

## Checks

1. **Add-on found:** press Home for the ReShade menu, open the **Add-ons** tab. "BeamNG Performance
   Suite" should be listed and ticked.
2. **Help tab (F3):** "Native add-on connected" with your GPU and driver, add-on version 0.2.0,
   renderer d3d12, and whether Zip's DLSS 5 mod and Reflex2Warp were found.
3. **Overlay:** turn it on. Render and Output resolution, PC latency and GPU use should now show
   numbers. With Zip's frame generation on, **Shown** should be about 2x (or 3x, 4x) **Rendered**.
4. **Reflex tab:**
   - Without Zip's mod: switch Reflex On, then On + Boost. "Reflex is running" should appear and
     PC latency should drop a little, most clearly when the GPU is near 100%.
   - With Zip's mod: Reflex shows as run by Zip's mod. That's expected.
   - FPS limit: set 60. The rendered FPS should hold at 60.
5. **Frame Warp:** the Reflex tab says whether Frame Warp is on, and which key switches it.
6. **DLSS tab:** with Zip's frame generation on, it says Frame Generation is running.

## What to send me

- What the Help tab shows under Status.
- The lines with `[PerfSuite]` from `ReShade.log` (next to `ReShade64.dll`).
- Anything that crashed, stuttered or looked wrong.

## Remove

Delete `BNGPerfSuite.addon64`. The game mod keeps working without it.
