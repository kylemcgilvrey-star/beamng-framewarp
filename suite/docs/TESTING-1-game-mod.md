# Test round 1: game mod (LOD, F3 menu, overlay, profiles)

Takes about 10 minutes. Nothing here touches the game's own files.

## Install

1. On GitHub, open the repo's **Actions** tab, then the newest **Performance Suite build** run.
2. Under **Artifacts**, download **perfsuite**. Don't unzip it: the downloaded `perfsuite.zip` is the mod.
3. In the BeamNG launcher, choose **Manage User Folder > Open in Explorer**, open the `mods`
   folder, and put `perfsuite.zip` there.
4. While testing, turn off your older **Frame Warp for BeamNG - in-game** mod (framewarp_bridge)
   in the game's mod manager, because it also uses F3. The suite replaces it.
5. Start the game with the Direct3D 12 renderer and load any map (West Coast USA has plenty of trees).

## Checks

1. **Menu:** press F3. The menu titled **Performance Suite** fades in, with the tabs DLSS, Reflex,
   LOD, Overlay, Profiles and Help. Press F3 again and it fades out. You can drag it around.
   If F3 does nothing, open Options > Controls, look for **Performance Suite**, and tell me what's
   bound there.
2. **LOD tab:** each slider shows either `game value`, `x -> y` or `not on this game version`.
   Note which ones say `not on this game version`.
3. **Ultra preset:** pick Ultra, then drive somewhere with trees and buildings ahead. Pop-in
   should start much further away. Note the FPS change.
4. **Performance preset:** FPS should go up, with more pop-in and shorter grass.
5. **Off:** untick "Use Performance Suite LOD settings". Everything should look like before.
6. **Survives game options:** with Quality on, change any option in Options > Graphics, then come
   back. Within about 2 seconds the LOD values show as applied again.
7. **DLSS tab:** with DLSS picked in the game's graphics options, click Performance. The game's
   render resolution should drop to 50%. Move Sharpness and check the game's own slider moved too.
8. **Overlay tab:** turn the overlay on and try each corner.
9. **Profiles tab:** save a profile, change something, load it back. Click Copy my settings and
   paste it into Notepad to see it works.
10. **Help tab:** click **Run diagnostics**.

## What to send me

- The file `settings\perfsuite\diagnostics.json` from the user folder (paste its text).
- Lines containing `PerfSuite` from `beamng.log` in the user folder, if any are marked E or W.
- Anything that looked wrong, especially whether you could click the menu while driving.

## Remove

Delete `perfsuite.zip` from the mods folder. To also remove its settings, delete the
`settings\perfsuite` folder.
