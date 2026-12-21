# BeamNG Frame Warp

This folder is a fork of [Reflex2Warp](https://github.com/JeanueOW/reflex2warp) by JeanueOW (MIT licence,
see `LICENSE` and `THIRD_PARTY_NOTICES.md`), taken at commit `6fc86254bda6ed6ed694a2086c6067dc5973b05c`
(Dec 19, 2026), for BeamNG Performance Suite.

Changes from upstream:

- Built as `BNGFrameWarp.addon64` with helper `BNGFrameWarp_input.exe`; shared-memory and window names
  changed so it can't clash with a Reflex2Warp left installed.
- Settings in `BNGFrameWarp.ini`. On first start it takes over an existing `Reflex2Warp.ini` (and its mouse
  calibration) from the same folder.
- `poll_external_control()` (settings.cpp) applies `BNGFrameWarp.control.ini`, which the Performance Suite
  native add-on writes from the F3 menu: on/off, latency reduction, edge blur, clean warp, frame generation.
- BeamNG defaults: clean warp "prefer for small turns", edge blur 1.5, toggle key F6 (BeamNG uses F8 to drop
  the camera at the car; a carried-over F8 moves to F6), no trace key.

No NVIDIA runtime files are included. `nvngx_latewarp.dll` still comes from the user's own copy, as upstream.
