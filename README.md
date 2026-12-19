# Frame Warp for BeamNG

An unofficial community mod. One Windows installer adds DLSS 5 and Reflex 2 Frame Warp to BeamNG.drive, plus an in-game panel to change both live.

Not affiliated with or endorsed by NVIDIA or BeamNG GmbH. NVIDIA, GeForce RTX, DLSS and Reflex are trademarks of NVIDIA Corporation.

## For players

1. Close BeamNG.drive.
2. Download `FrameWarp-for-BeamNG-Setup.exe` from the Releases page and run it. Windows SmartScreen may warn because the file isn't code-signed: click More info, then Run anyway.
3. Click Install. If you don't own THE FINALS, scan the QR code with the Steam app so the installer can fetch NVIDIA's Frame Warp file (THE FINALS itself isn't installed).
4. Start BeamNG and press **F3** for the panel. Pick Balanced, then calibrate once with **F9**.

| Key | Does |
| --- | --- |
| F3 | Open or close the Frame Warp panel |
| F4 | Turn Frame Warp on or off |
| F9 | Calibrate: press, turn one full circle with the mouse, press again |
| Ctrl+F3 | Detail and LOD menu (also the LOD tab in the panel) |
| Shift+F3 | ReShade menu |

Turning frame generation on or off is saved and applied the next time BeamNG starts, because switching it live can make the GPU stop responding. Changing the multiplier while it's on stays live.

With frame generation on, **Match frame rate to my display** (DLSS 5 tab, on by default) caps BeamNG's rendered frame rate just under refresh rate ÷ multiplier, so the GPU doesn't make pictures the screen can't show. Your own frame limit comes back when frame generation is off. The overlay shows video memory use, and if it stays near full the LOD menu goes back to the game's own values.

### Ray tracing (optional)

BeamNG has no ray tracing of its own, and real hardware ray tracing (DXR) can't be added from outside the game. What this adds is screen-space ray tracing: [NiceGuy Lighting](https://github.com/mj-ehsan/NiceGuy-Shaders), a ReShade effect that traces rays through the depth and colour of what's on screen for bounce light or reflections, steadied over time with [Vortigern's motion vectors](https://github.com/vortigern11/vort_Shaders). It can only bounce light from things you can see, so light from behind the camera or off screen is missing, and it can sometimes light the HUD.

It isn't installed by default. After installing, click **Add ray tracing** in the installer. It downloads about 4 MB from GitHub at fixed versions, checks every file against a known hash before anything is copied, and puts them in `Bin64\reshade-shaders\Shaders\FrameWarpRT` and `Textures\FrameWarpRT`. **Remove ray tracing** takes them out again, and Uninstall removes them too.

It starts off every time BeamNG starts. **Load it with the game** (on by default) leaves its effect files in place, so ReShade builds them with its other effects while BeamNG starts, and turning ray tracing on in a map just switches them on. That's the way it can run with DLSS frame generation on, because every try that loaded the effects mid-game with frame generation on closed the game. The hub writes `settings\framewarp\rt_preload.txt` at start and removes it once BeamNG has run 15 seconds. If a start doesn't get that far, the next start keeps the files renamed (`.fx.off`) again, turns the option off and says so in the panel, and ray tracing then needs frame generation off. With the option off, the files stay renamed until you turn ray tracing on, and it can only be turned on with frame generation off. It only turns on with a map loaded, and switches off when you leave the map. The installer keeps the two techniques out of ReShade's preset so ReShade never turns them on by itself.

Frame generation can be turned off while you play, and that applies at once. Turning it back on applies at the next start, because turning it on mid-drive made the graphics card reset. Turn it on in game with F3 > Ray tracing once the map has loaded. You can pick bounce light or reflections, the quality preset, strength and depth fade, live. The settings are kept in `settings\framewarp\fw_raytracing.ini`.

Turning it on makes ReShade load the two effects, then it comes on in three steps about two seconds apart: the motion vectors effect, then the lighting at Low quality, then your settings. Before the first step it checks that the graphics card has about 170 bytes a pixel of video memory free (about 660 MB at 1440p) and switches off with a note if it doesn't. Each step is written to `ReShade.log` and to `settings\framewarp\rt_guard.txt` before it runs, and the note stays while ray tracing runs (the panel removes it when the game closes normally). While ray tracing is in use, a crash recorder writes the exception code and the file it happened in to `settings\framewarp\fw_crash.txt`. If the game closes, the next start shows the step and the crash in the F3 panel and in `ReShade.log`, puts the quality back on Low, and asks you to press **Try again at Low quality** before it can be turned on. After two crashes in a row it says ray tracing may not work on that PC.

Cost: expect roughly 10 to 25% fewer rendered frames at Medium on an RTX 5060 Ti or 5070, more at High and above. Frame generation then multiplies the lower rendered rate, so the picture on screen drops by a similar share.

If the lighting looks wrong (dark everywhere, or shapes upside down), the Depth fixes group has **Reversed depth** and **Upside-down depth** switches, and **Show only the lighting** shows just what the effect adds. This hasn't been tested in BeamNG yet, including with DLSS 5 frame generation and Frame Warp at the same time.

### LOD menu

Ctrl+F3 (or the LOD tab) changes object detail, small-object culling, terrain detail, terrain texture distance, grass density and draw distance, as multiples of BeamNG's own values. Each value is read back from the game after it's set, and the menu shows what the game holds now. A setting that this BeamNG version doesn't have is shown greyed out instead of a slider that does nothing, and a value the game refuses is shown in orange. Grass density changes the map's own grass objects, the way the World Editor does, so the grass is rebuilt when you let go of the slider and the game can pause for a moment.

To remove everything, run the installer again and click Uninstall. Files it replaced are restored from `.framewarp-backup` copies.

Single-player only. Don't use it on BeamMP or any server with anti-cheat.

### Vulkan

Frame Warp and DLSS 5 need DirectX 12. Reflex2Warp hooks D3D12 only, and DLSS 5 (ZipNativeDLSS) loads through D3D12 too, so neither runs when BeamNG starts with the Vulkan renderer (`-gfx vk`). Start BeamNG with "Launch (DirectX 12)" for them.

What still works under Vulkan:

- The in-game panel, the stats overlay (with the game's own frame rate) and the LOD menu. The panel says that BeamNG runs with Vulkan.
- BeamNG's own DLSS Super Resolution, where the game offers it for Vulkan.
- NVIDIA Smooth Motion, the driver's own frame generation, which the NVIDIA App can turn on for Vulkan games.

The F3, F4 and Ctrl+F3 keys come from the Frame Warp add-on, which doesn't run under Vulkan. Bind "Frame Warp panel", "Frame Warp performance overlay" and "Detail and LOD menu" in Options > Controls (under Menu extra), or add the "Frame Warp" UI app, to open the panel there.

### Controllers and split screen

Controllers and wheels work: the warp follows the game's camera rather than the mouse ("Follow the game camera" in the panel, on by default).

Split screen: DLSS 5 and frame generation keep running. Frame Warp turns the whole screen with one camera per frame, so in split screen it would turn every player with player 1's view. The panel pauses Frame Warp while split screen runs and turns it back on afterwards ("Pause Frame Warp in split screen", on by default). Warping each player's view on its own would need changes deep inside Reflex2Warp and NVIDIA's Latewarp, which this mod doesn't attempt.

### Frame generation and smeary edges

"Match frame rate to my display" caps the rendered frame rate only with a Fixed multiplier, and never below 60 rendered fps. In Dynamic and Auto, DLSS picks the multiplier from the rendered frame rate, so a cap would push it to the highest multiplier (3.0.4 to 3.0.6 could get stuck at 4x to 6x this way).

Frame generation and Frame Warp both make frames from the rendered ones. Below about 50 rendered fps the made-up frames show it, most of all at the screen edges a turn uncovers. The overlay shows the rendered rate in orange then, and the panel offers "Clean up edges": frame generation 2x Fixed, Latency reduction 0, Edge fill 0.5 and Clean warp Auto. The overlay also says how frame generation was picked (Fixed, Dynamic up to a multiplier) and marks it in orange when the running multiplier isn't the one picked.

### Performance overlay

The overlay shows the frame rate you see, the rendered frame rate, frame generation, Frame Warp, DLSS 5, video memory and the 1% low: the average frame rate of the slowest 1% of rendered frames over the last few seconds. Close to the rendered frame rate means smooth; far below it means hitches, which the panel also counts. A Compact style shows only the frame rate and one line for frame generation and Frame Warp.

### If the game crashes

The panel keeps a short record of what was running (frame generation, Frame Warp, DLSS 5, frame rate, video memory peak). If BeamNG doesn't close normally, the panel shows that record the next time it starts, which helps tell what was on when it crashed. "Use safer settings" there sets frame generation to 2x if it was higher, turns Frame Warp off (F4 turns it back on), puts the LOD menu back to game values and matches the frame rate to your display.

### What you need

- Windows 10 or 11, 64-bit, NVIDIA GeForce RTX card, recent driver
- BeamNG.drive on Steam, DirectX 12
- DLSS 5 (optional): ZipNativeDLSS by Zip, downloaded from Zip's page; an RTX 50 card. Frame generation 3x to 6x needs RTX 50.

## What's in this repository

| Folder | What it is |
| --- | --- |
| `installer/` | The Windows installer (C#, .NET Framework 4.8, WinForms) |
| `hub/` | `FrameWarpHub.addon64`, a ReShade add-on that lets the in-game panel change Reflex2Warp settings live |
| `bridge/` | The BeamNG mod: the F3 panel (UI app, with an ImGui fallback) and its Lua extension |
| `website/` | The download page |
| `dist/` | Built files |

### How the live panel works

- **DLSS 5 options** are BeamNG settings that ZipNativeDLSS reads, so the panel sets them with `settings.setValue` and they apply at once.
- **Frame Warp options** live inside Reflex2Warp. The panel writes `settings/framewarp/fw_request.json` in the BeamNG user folder. The hub add-on reads it, finds Reflex2Warp's settings block in memory (checked against two known layouts and validated field by field), changes the value on the render thread, and also saves it to `Reflex2Warp.ini`. If it can't find the block safely it only saves to the ini, and the panel says the change applies after a restart.
- The hub writes `settings/framewarp/fw_status.json` four times a second (frame rate, what's installed, current values) for the panel to show.

### Building

- Hub: `sh hub/build.sh` (MinGW-w64 posix, C++17; needs ReShade's `include` and Dear ImGui headers in `hub/third_party`).
- Bridge mod: zip the contents of `bridge/` to `dist/framewarp_bridge.zip`.
- Installer: `dotnet build installer -c Release` (works on Windows or Linux with the .NET 8 SDK; it embeds the hub and the bridge zip).

## Where the NVIDIA files come from

None are included here or in the installer.

- `nvngx_latewarp.dll` (Frame Warp runtime) is copied from the player's own THE FINALS install, or downloaded from Steam with the player's own account using DepotDownloader.
- DLSS 5 comes from ZipNativeDLSS, which each player downloads from Zip.

## Credits

- [Reflex2Warp](https://github.com/JeanueOW/reflex2warp) by JeanueOW (MIT)
- ZipNativeDLSS by Zip — [Ko-fi](https://ko-fi.com/zipkiev), [Patreon](https://www.patreon.com/c/ZipKiev)
- [ReShade](https://reshade.me) by crosire
- [DepotDownloader](https://github.com/SteamRE/DepotDownloader) by SteamRE
- [NiceGuy Shaders](https://github.com/mj-ehsan/NiceGuy-Shaders) by Ehsan (mj-ehsan) (CC0), optional ray tracing
- [vort_Shaders](https://github.com/vortigern11/vort_Shaders) by Vortigern (MIT), motion vectors for the optional ray tracing
- [reshade-shaders](https://github.com/crosire/reshade-shaders) `ReShade.fxh` and `ReShadeUI.fxh` by crosire (CC0)
