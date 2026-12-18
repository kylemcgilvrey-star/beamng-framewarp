# Test checklist (version 3.0)

None of this could be run where it was built (no Windows, GPU or BeamNG there). Please check on a real PC:

1. **Installer opens** and the system check shows your GPU, driver and BeamNG folder.
2. **Install** finishes without errors. In `Bin64` you should see `dxgi.dll`, `reflex2warp.addon64`, `FrameWarpHub.addon64`, `FrameWarpHub.ini`, `Reflex2Warp.ini`, `nvngx_latewarp.dll`. In `mods`, `framewarp_bridge.zip`.
3. **F3 opens the panel** in game (the nice HTML panel; if only a plainer window appears, the UI app didn't load and the fallback kicked in, tell me).
4. Panel header shows a frame rate and "Frame Warp" with a green dot (means the hub is talking to the panel).
5. **DLSS 5 tab**: change Strength and Frame generation. The picture or fps should change right away.
6. **Frame Warp tab**: turn Frame Warp off and on in the panel. Then move Latency reduction. Status should say "live", not "applies after restart".
7. **F4** turns Frame Warp on and off. **F9** calibration works as before.
8. **Shift+F3** opens ReShade. F8 and Home still do BeamNG's camera and recover.
9. Close and restart the game: your Frame Warp changes are kept.
10. **Uninstall**: Bin64 and mods go back to how they were, and BeamNG starts normally.

If something fails, the useful files are `BeamNG.drive.log` in the user folder, `ReShade.log` in `Bin64`, and `settings/framewarp/fw_status.json`.
