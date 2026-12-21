# Architecture (v1)

Agreed with Kyle on 2026-12-20. Full research write-up: the "BeamNG Performance Suite: research
and architecture plan" doc.

## Findings that shaped the design

- Since v0.39 BeamNG runs on Direct3D 12 by default (Vulkan is the alternative, D3D11 is obsolete).
- Since v0.40 the game has its own DLSS (NGX) with render-resolution and sharpness settings, and it
  feeds DLSS its own depth and motion vectors. So the suite never rebuilds motion vectors.
- The game has no frame generation, Reflex or Frame Warp.

## Decisions

1. Build in `kylemcgilvrey-star/beamng-framewarp`, branch `perf-suite`.
2. Frame generation and DLSS 5 neural rendering come from Zip's ZipNativeDLSS mod, which the user
   downloads themselves. Its licence bars bundling or changing it.
3. No Ray Reconstruction in v1: BeamNG has no ray-traced lighting for it to denoise.
4. Native code is one ReShade add-on (`BNGPerfSuite.addon64`). Reflex2Warp already needs ReShade.
5. The F3 menu uses BeamNG's built-in ImGui from Lua. The key is a normal input action, rebindable
   in Options > Controls.
6. Native features are Direct3D 12 only. LOD and menu work on every renderer.
7. Installer: WPF on .NET Framework 4.8, a single small exe.
8. GitHub Actions builds everything.

## Game mod <-> native add-on

Two JSON files in `<user folder>/settings/perfsuite/`:

- `native_request.json` (Lua writes): `{ seq, dlss{...}, reflex{...}, overlay{...} }`, same shape as
  those sections of `config.json`.
- `native_status.json` (add-on writes a few times a second):
  `{ frame, gpu{ name, driver, arch }, features{ reflex, frameWarp, frameGeneration, presetOverride, fpsLimiter }, stats{ renderWidth, renderHeight, pcLatencyMs, gpuUsage, presentedFps } }`.
  A feature is `true` or `{ supported = false, reason = "..." }`. The menu treats the add-on as
  missing when `frame` stops changing for 3 seconds.

## LOD overhaul

Knobs are multipliers on the game's and map's own values (1.0 = unchanged), so they work on any
map and survive game updates. Each knob checks that its variable or field exists first, remembers
the original, and restores it when set back to 1.0, when the LOD mod is turned off, and on unload.
`lod_base.json` keeps the true original of each `$pref` so a crash can't make values compound.

| Knob | Writes | Confirmed |
|---|---|---|
| Mesh detail | `$pref::TS::detailAdjust` x value | community-confirmed, check on 0.41 |
| Terrain detail | `$pref::Terrain::lodScale` / value | Torque3D name, unconfirmed |
| Grass density | `$pref::GroundCover::densityScale` x value | Torque3D name, unconfirmed |
| Grass distance | GroundCover `radius`, `dissolveRadius`, `shapeCullRadius` | Torque3D fields, unconfirmed |
| Draw distance | LevelInfo `visibleDistance` | used by BeamNG.Earth |
| Shadow distance | ScatterSky / Sun `shadowDistance` | Torque3D field, unconfirmed |
| Shadow cascades | ScatterSky / Sun `numSplits` | Torque3D field, unconfirmed |

The engine has one mesh LOD bias for buildings, props and trees, and none for vehicles, so the
spec's separate sliders for those aren't possible through supported APIs.
v0.40 moved LOD choice for instanced objects onto the GPU; whether `detailAdjust` still reaches
them is one of the in-game checks.
