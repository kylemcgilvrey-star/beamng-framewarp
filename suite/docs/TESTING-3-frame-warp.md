# Test round 3: BeamNG Frame Warp (our own Frame Warp)

## Install

1. From the newest **Performance Suite build**, download **perfsuite**, **BNGPerfSuite-addon-for-Bin64**
   and **BNGFrameWarp-for-Bin64**.
2. Put `perfsuite.zip` in the mods folder as it is.
3. In BeamNG's `Bin64` folder:
   - put `BNGPerfSuite.addon64`, `BNGFrameWarp.addon64` and `BNGFrameWarp_input.exe` there
   - move `reflex2warp.addon64` and `reflex2warp_input.exe` out (keep them on the desktop for now).
     Leave `Reflex2Warp.ini`: BeamNG Frame Warp takes over its settings and mouse calibration once.
   - keep `nvngx_latewarp.dll` where it is
4. Start the game on Direct3D 12 and load a map.

## Checks

1. Shift+F3 (ReShade menu) > Add-ons lists **BeamNG Frame Warp** and **BeamNG Performance Suite**.
2. F3 > Reflex > Frame Warp shows live controls: on/off, latency reduction, edge blur, clean warp and
   "Also warp frame-generated frames".
3. Each change applies within a second, without a restart. F6 also switches Frame Warp.
4. Edges: with 6x frame generation, compare
   - default settings
   - edge blur 2.0 and clean warp "Small turns"
   - "Also warp frame-generated frames" off
   and tell me which looks cleanest and where the smearing is: screen borders, around the car, or both.

## Send me

The `[BeamNG Frame Warp]` and `[PerfSuite]` lines from `ReShade.log`.
