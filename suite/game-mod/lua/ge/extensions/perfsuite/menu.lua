-- BeamNG Performance Suite: the in-game settings menu (F3 by default).
-- Drawn with BeamNG's built-in ImGui. Every control applies live; anything that can't
-- apply live says so next to it. Controls for features this PC or game version can't run
-- are shown greyed out with the reason.

local M = {}

local im = ui_imgui
local ffi = ffi
local function U() return extensions.perfsuite_util end
local function C() return extensions.perfsuite_config end
local function L() return extensions.perfsuite_lod end
local function G() return extensions.perfsuite_gamesettings end
local function B() return extensions.perfsuite_bridge end
local function O() return extensions.perfsuite_overlay end
local function D() return extensions.perfsuite_diagnostics end

M.VERSION = "0.2.0"

-- ---------------------------------------------------------------- theme

local ACCENTS = {
  teal   = { 0.20, 0.78, 0.84 },
  blue   = { 0.33, 0.58, 1.00 },
  orange = { 1.00, 0.58, 0.22 },
  green  = { 0.36, 0.84, 0.46 },
  pink   = { 0.96, 0.42, 0.68 },
}

local theme = {}
M.theme = theme

function theme.accent(a)
  local c = ACCENTS[C().get('menu', 'accent')] or ACCENTS.teal
  return im.ImVec4(c[1], c[2], c[3], a or 1)
end

local function pv(t, name, v)
  local idx = im['StyleVar_' .. name]
  if idx == nil then return end
  if type(v) == 'number' then im.PushStyleVar1(idx, v) else im.PushStyleVar2(idx, v) end
  t.v = t.v + 1
end

local function pc(t, name, r, g, b, a)
  local idx = im['Col_' .. name]
  if idx == nil then return end
  im.PushStyleColor2(idx, type(r) == 'number' and im.ImVec4(r, g, b, a) or r)
  t.c = t.c + 1
end

function theme.pop(t)
  if t.c > 0 then im.PopStyleColor(t.c) end
  if t.v > 0 then im.PopStyleVar(t.v) end
end

-- Dark translucent glass, rounded corners, one accent colour.
function theme.push(alpha)
  local t = { v = 0, c = 0 }
  local s = C().get('menu', 'uiScale')
  local op = C().get('menu', 'opacity')
  pv(t, 'Alpha', alpha)
  pv(t, 'WindowRounding', 14 * s)
  pv(t, 'ChildRounding', 10 * s)
  pv(t, 'FrameRounding', 8 * s)
  pv(t, 'GrabRounding', 8 * s)
  pv(t, 'PopupRounding', 8 * s)
  pv(t, 'ScrollbarRounding', 8 * s)
  pv(t, 'TabRounding', 8 * s)
  pv(t, 'WindowBorderSize', 1)
  pv(t, 'FrameBorderSize', 0)
  pv(t, 'WindowPadding', im.ImVec2(18 * s, 16 * s))
  pv(t, 'FramePadding', im.ImVec2(10 * s, 6 * s))
  pv(t, 'ItemSpacing', im.ImVec2(8 * s, 9 * s))
  pv(t, 'GrabMinSize', 12 * s)
  local a = theme.accent()
  pc(t, 'WindowBg', 0.06, 0.07, 0.09, op)
  pc(t, 'ChildBg', 1, 1, 1, 0.03)
  pc(t, 'PopupBg', 0.08, 0.09, 0.11, 0.96)
  pc(t, 'Border', 1, 1, 1, 0.08)
  pc(t, 'Text', 0.92, 0.94, 0.96, 1)
  pc(t, 'TextDisabled', 0.50, 0.53, 0.58, 1)
  pc(t, 'FrameBg', 1, 1, 1, 0.06)
  pc(t, 'FrameBgHovered', 1, 1, 1, 0.10)
  pc(t, 'FrameBgActive', 1, 1, 1, 0.14)
  pc(t, 'SliderGrab', a.x, a.y, a.z, 0.90)
  pc(t, 'SliderGrabActive', a.x, a.y, a.z, 1.00)
  pc(t, 'CheckMark', a.x, a.y, a.z, 1.00)
  pc(t, 'Button', 1, 1, 1, 0.06)
  pc(t, 'ButtonHovered', 1, 1, 1, 0.12)
  pc(t, 'ButtonActive', a.x, a.y, a.z, 0.45)
  pc(t, 'Header', a.x, a.y, a.z, 0.25)
  pc(t, 'HeaderHovered', a.x, a.y, a.z, 0.35)
  pc(t, 'HeaderActive', a.x, a.y, a.z, 0.45)
  pc(t, 'Separator', 1, 1, 1, 0.08)
  pc(t, 'ScrollbarBg', 0, 0, 0, 0)
  pc(t, 'ScrollbarGrab', 1, 1, 1, 0.12)
  pc(t, 'ScrollbarGrabHovered', 1, 1, 1, 0.20)
  pc(t, 'ScrollbarGrabActive', a.x, a.y, a.z, 0.60)
  pc(t, 'PlotLines', a.x, a.y, a.z, 1)
  pc(t, 'TitleBg', 0.06, 0.07, 0.09, op)
  pc(t, 'TitleBgActive', 0.06, 0.07, 0.09, op)
  return t
end

function theme.pushOverlay()
  local t = { v = 0, c = 0 }
  local a = theme.accent()
  pv(t, 'WindowRounding', 10)
  pv(t, 'WindowBorderSize', 0)
  pv(t, 'WindowPadding', im.ImVec2(12, 10))
  pv(t, 'ItemSpacing', im.ImVec2(6, 4))
  pc(t, 'WindowBg', 0.04, 0.05, 0.06, 0.62)
  pc(t, 'FrameBg', 1, 1, 1, 0.05)
  pc(t, 'Text', 0.94, 0.96, 0.98, 1)
  pc(t, 'PlotLines', a.x, a.y, a.z, 1)
  return t
end

-- ---------------------------------------------------------------- state

local state = {
  open = false,
  anim = 0,               -- 0 closed .. 1 open
  pos = nil,              -- where the user left the window
  message = nil, messageTime = 0,
  confirmReset = 0,
  profileName = nil,      -- ImGui text buffer
  ptrs = {},              -- slider and checkbox value holders
}

local ANIM_SECONDS = 0.16

function M.isOpen() return state.open end
function M.toggle() state.open = not state.open end
function M.setOpen(v) state.open = v and true or false end

local function say(msg) state.message, state.messageTime = msg, 6 end

local function fptr(id, v)
  local p = state.ptrs[id]
  if not p then p = im.FloatPtr(v); state.ptrs[id] = p end
  return p
end

local function bptr(id, v)
  local p = state.ptrs[id]
  if not p then p = im.BoolPtr(v); state.ptrs[id] = p end
  return p
end

-- ---------------------------------------------------------------- small widgets

local function muted(text) im.TextColored(im.ImVec4(0.58, 0.62, 0.68, 1), U().esc(text)) end

local function wrapped(text, color)
  if color then im.PushStyleColor2(im.Col_Text, color) end
  im.TextWrapped(U().esc(text))
  if color then im.PopStyleColor(1) end
end

local WARN = function() return im.ImVec4(1.0, 0.74, 0.35, 1) end
local OKC = function() return im.ImVec4(0.45, 0.86, 0.55, 1) end

local function heading(text)
  im.Spacing()
  im.TextColored(theme.accent(), U().esc(text))
  im.Separator()
end

local function tooltip(text)
  if text and im.IsItemHovered and im.IsItemHovered() then im.SetTooltip(U().esc(text)) end
end

local function tag(text, good)
  im.SameLine()
  im.TextColored(good and im.ImVec4(0.45, 0.86, 0.55, 0.9) or im.ImVec4(0.62, 0.66, 0.72, 0.9), U().esc('  ' .. text))
end

local function contentWidth()
  local ok, w = pcall(function() return im.GetContentRegionAvail().x end)
  if ok and w and w > 50 then return w end
  return im.GetWindowWidth() - 36
end

-- A row of buttons where one is selected. Returns the id that was clicked, or nil.
local function segmented(id, options, current, enabled)
  local n = #options
  local spacing = 6
  local w = (contentWidth() - spacing * (n - 1)) / n
  local clicked = nil
  for i, o in ipairs(options) do
    if i > 1 then im.SameLine(0, spacing) end
    local selected = (o.id == current)
    local pushed = 0
    if selected then
      local a = theme.accent()
      im.PushStyleColor2(im.Col_Button, im.ImVec4(a.x, a.y, a.z, 0.55))
      im.PushStyleColor2(im.Col_ButtonHovered, im.ImVec4(a.x, a.y, a.z, 0.65))
      pushed = 2
    end
    if not enabled then im.PushStyleColor2(im.Col_Text, im.ImVec4(0.5, 0.53, 0.58, 1)); pushed = pushed + 1 end
    if im.Button(U().esc(o.label) .. '##' .. id .. o.id, im.ImVec2(w, 0)) and enabled then clicked = o.id end
    if pushed > 0 then im.PopStyleColor(pushed) end
    tooltip(o.hint)
  end
  return clicked
end

local function slider(id, label, value, minV, maxV, format, enabled)
  local p = fptr(id, value)
  p[0] = value
  im.PushItemWidth(contentWidth() * 0.62)
  if not enabled then im.PushStyleVar1(im.StyleVar_Alpha, 0.45) end
  local changed = im.SliderFloat(U().esc(label) .. '##' .. id, p, minV, maxV, format or '%.2f')
  if not enabled then im.PopStyleVar(1) end
  im.PopItemWidth()
  if changed and enabled then return p[0] end
  return nil
end

local function checkbox(id, label, value, enabled)
  local p = bptr(id, value)
  p[0] = value
  if not enabled then im.PushStyleVar1(im.StyleVar_Alpha, 0.45) end
  local changed = im.Checkbox(U().esc(label) .. '##' .. id, p)
  if not enabled then im.PopStyleVar(1) end
  if changed and enabled then return p[0] end
  return nil
end

-- ---------------------------------------------------------------- tabs

local TABS = {
  { id = 'dlss', label = 'DLSS' },
  { id = 'reflex', label = 'Reflex' },
  { id = 'lod', label = 'LOD' },
  { id = 'overlay', label = 'Overlay' },
  { id = 'profiles', label = 'Profiles' },
  { id = 'about', label = 'Help' },
}

local function tabDlss()
  local g, b = G(), B()
  heading('Upscaling')
  local active = g.isDlssActive()
  if active == true then
    im.TextColored(OKC(), 'DLSS is the game\'s active upscaler.')
  elseif active == false then
    wrapped('DLSS isn\'t selected in the game. Pick DLSS under Options > Graphics > Anti-aliasing. It needs the Direct3D 12 or Vulkan renderer and an RTX card.', WARN())
  else
    wrapped('I can\'t tell from the game\'s setting whether DLSS is picked. If Options > Graphics shows DLSS, it is on.', WARN())
  end
  local raw = g.describe('antialias')
  muted(raw and ('Game setting: ' .. raw) or 'Game anti-aliasing setting: not found on this version.')
  local mods = b.get('mods')
  if type(mods) == 'table' then
    if mods.dlssLoaded == nil then
      muted('Add-on sees: nothing yet. It needs add-on version 0.2.1 or newer in Bin64.')
    else
      muted(string.format('Add-on sees: DLSS library %s, DLSS 5 library %s.', mods.dlssLoaded and 'loaded' or 'not seen', mods.dlss5Loaded and 'loaded' or 'not seen'))
    end
  end
  local nr, fgz = g.getRaw(g.ZIP.nr), g.getRaw(g.ZIP.fg)
  if nr ~= nil or fgz ~= nil then
    muted(string.format('Zip\'s DLSS 5 settings: neural rendering %s, frame generation %s.', tostring(nr), tostring(fgz)))
  end

  local scale = g.getRenderScale()
  local canScale = scale ~= nil
  local cfg = C().get('dlss')
  im.Text('Mode')
  local opts = {}
  for _, m in ipairs(C().dlssModes) do
    table.insert(opts, { id = m.id, label = m.label, hint = m.scale and string.format('Renders at %d%% of your screen resolution', math.floor(m.scale * 100 + 0.5)) or 'Set your own render resolution below' })
  end
  local picked = segmented('dlssmode', opts, cfg.mode, canScale)
  if picked then
    C().set('dlss', 'mode', picked)
    for _, m in ipairs(C().dlssModes) do
      if m.id == picked and m.scale then C().set('dlss', 'renderScale', m.scale); g.setRenderScale(m.scale) end
    end
  end
  local v = slider('renderscale', 'Render resolution', scale or cfg.renderScale, 0.33, 1.0, '%.2f', canScale)
  if v then
    C().set('dlss', 'mode', 'Custom')
    C().set('dlss', 'renderScale', v)
    g.setRenderScale(v)
  end
  tag('live', true)
  local sharp = g.getSharpness()
  local s = slider('sharpness', 'Sharpness', sharp or cfg.sharpness, 0, 1, '%.2f', sharp ~= nil)
  if s then C().set('dlss', 'sharpness', s); g.setSharpness(s) end
  tag('live', true)
  if not canScale then
    wrapped('I couldn\'t find the game\'s render resolution setting on this version, so set it in Options > Graphics for now. Running diagnostics on the Help tab tells me its new name.', WARN())
  end

  if g.hasZip() then
    heading('DLSS 5 (Zip\'s DLSS 5 mod)')
    local nr = g.getRaw(g.ZIP.nr)
    local on = checkbox('zipnr', 'Neural rendering', nr == true, nr ~= nil)
    if on ~= nil then g.setZip('nr', on) end
    tag('live', true)
    local st = g.getZipFraction('nrStrength')
    local sv = slider('zipstrength', 'Intensity', st or 1, 0, 1, '%.2f', st ~= nil and nr == true)
    if sv then g.setZipFraction('nrStrength', sv) end
    tooltip('How strongly DLSS 5 changes the lighting and materials. Lower looks closer to the game\'s own image.')
    local sc = g.getZipFraction('nrScale')
    local scv = slider('zipscale', 'Processing resolution', sc or 1, 0.25, 1, '%.2f', sc ~= nil and nr == true)
    if scv then g.setZipFraction('nrScale', scv) end
    tooltip('Lower runs DLSS 5 at a lower resolution for more FPS.')
    local style = tonumber(g.getRaw(g.ZIP.nrStyle))
    muted(string.format('Style: %s. Change it under Options > Graphics > ZipNativeDLSS for now.', style and tostring(style) or 'not found'))

    heading('Frame Generation')
    local fgv = tonumber(g.getRaw(g.ZIP.fg))
    local cur = fgv and (tostring(math.floor(fgv)) .. 'x') or nil
    local pick = segmented('zipfg', {
      { id = '2x', label = '2x' }, { id = '3x', label = '3x' }, { id = '4x', label = '4x' }, { id = '5x', label = '5x' }, { id = '6x', label = '6x' },
    }, cur, fgv ~= nil)
    if pick then g.setZip('fg', tonumber(pick:sub(1, 1))) end
    tag('live', true)
    local tgt = tonumber(g.getRaw(g.ZIP.fgTarget))
    local tv = slider('zipfgtarget', 'Dynamic target FPS', tgt or 240, 30, 480, '%.0f', tgt ~= nil)
    if tv then g.setZip('fgTarget', math.floor(tv + 0.5)) end
    tooltip('Used when the frame generation mode is Auto or Dynamic. Set it to your monitor\'s refresh rate.')
    muted('Turning frame generation off, its mode and its Reflex setting stay in Options > Graphics > ZipNativeDLSS for now.')
    local zfg = b.get('zipFrameGen')
    if type(zfg) == 'table' and zfg.seen then
      if (tonumber(zfg.requested) or 0) <= 0 then
        muted('Zip\'s runtime reports frame generation off right now.')
      elseif tonumber(zfg.working) == 1 then
        im.TextColored(OKC(), U().esc(string.format('Frame generation is making frames (%dx asked).', tonumber(zfg.requested) or 0)))
      elseif tonumber(zfg.working) == 0 then
        wrapped(string.format('Zip\'s frame generation asks for %dx, but no generated frames are being made. The Help tab lists what to try.', tonumber(zfg.requested) or 0), WARN())
      end
    elseif type(zfg) == 'table' and zfg.logFound == false and b.connected then
      muted('Frame generation status shows here about a minute after a map loads.')
    end
    if b.stat('frameGenActive') then im.TextColored(OKC(), U().esc(string.format('Frame Generation is running (%.0f shown FPS).', b.stat('presentedFps') or 0))) end
  else
    heading('Frame Generation')
    muted('DLSS 5 and frame generation up to 6x come from Zip\'s DLSS 5 mod, which isn\'t installed. The installer can add it.')
  end

  heading('Model preset')
  local prOk = b.supports('presetOverride')
  local pr = segmented('preset', {
    { id = 'default', label = 'Game default' }, { id = 'latest', label = 'Latest' },
    { id = 'K', label = 'K' }, { id = 'L', label = 'L' }, { id = 'M', label = 'M' },
  }, cfg.modelPreset, prOk)
  if pr then C().set('dlss', 'modelPreset', pr) end
  if not prOk then muted(b.reason('presetOverride')) else tag('applies on next map load', false) end

  heading('Ray Reconstruction')
  checkbox('rr', 'Ray Reconstruction', false, false)
  muted('Not available: BeamNG has no ray-traced lighting for it to clean up.')
end

local function tabReflex()
  local b, g = B(), G()
  local cfg = C().get('reflex')
  heading('NVIDIA Reflex')
  local rOk = b.supports('reflex')
  local m = segmented('reflexmode', {
    { id = 'off', label = 'Off' }, { id = 'on', label = 'On' }, { id = 'boost', label = 'On + Boost', hint = 'Keeps GPU clocks up. Lowest latency, a little more power use.' },
  }, cfg.mode, rOk)
  if m then C().set('reflex', 'mode', m) end
  if not rOk then muted(b.reason('reflex')) else tag('live', true) end
  if b.get('reflexRunning') then im.TextColored(OKC(), 'Reflex is running.') end
  local pcl = b.stat('pcLatencyMs')
  if pcl then im.Text(U().esc(string.format('PC latency: %.1f ms', pcl))) end

  heading('Frame Warp')
  local fw = b.get('frameWarp') or {}
  if b.supports('frameWarp') and fw.live then
    -- Show what Frame Warp is using now; a change sends all of its settings with a new number.
    local function send(key, value)
      local cfgr = C().get('reflex')
      C().set('reflex', 'frameWarp', fw.enabled == true)
      C().set('reflex', 'frameWarpStrength', tonumber(fw.latencyReduction) or cfgr.frameWarpStrength)
      C().set('reflex', 'frameWarpEdgeBlur', tonumber(fw.edgeBlur) or cfgr.frameWarpEdgeBlur)
      C().set('reflex', 'frameWarpCleanWarp', tonumber(fw.cleanWarp) or cfgr.frameWarpCleanWarp)
      C().set('reflex', 'frameWarpWithFrameGen', fw.withFrameGen ~= false)
      C().set('reflex', 'frameWarpMouseTurns', fw.mouseTurns == true)
      C().set('reflex', key, value)
      C().set('reflex', 'frameWarpSeq', (C().get('reflex', 'frameWarpSeq') or 0) + 1)
    end
    local on = checkbox('fwon', 'Frame Warp', fw.enabled == true, true)
    if on ~= nil then send('frameWarp', on) end
    tag('live', true)
    local st = slider('fwstrength', 'Latency reduction', tonumber(fw.latencyReduction) or 0, 0, 1, '%.2f', fw.enabled == true)
    if st then send('frameWarpStrength', st) end
    tooltip('How much of the delay between your input and the screen Frame Warp takes back. 0 only smooths the camera between frames and doesn\'t lower latency. Higher lowers latency more, with bigger warps at the screen edges.')
    if (tonumber(fw.latencyReduction) or 0) == 0 and fw.enabled == true then
      wrapped('At 0 Frame Warp only smooths the camera; it doesn\'t lower latency. Try 0.5.', WARN())
    end
    local mt = checkbox('fwmouse', 'Use newest raw mouse input', fw.mouseTurns == true, fw.enabled == true)
    if mt ~= nil then send('frameWarpMouseTurns', mt) end
    tooltip('Off (recommended in BeamNG): mouse turns follow the game\'s own camera, the way a controller does, which keeps the edges clean. On: lowest latency with the mouse, but BeamNG eases mouse turns in, so fast turns smear the edges.')
    local eb = slider('fwedge', 'Edge blur', tonumber(fw.edgeBlur) or 1.5, 0, 2, '%.1f', fw.enabled == true)
    if eb then send('frameWarpEdgeBlur', eb) end
    tooltip('Mirrors and softens the strip of screen edge a warp uncovers. Higher hides more smearing at the edges.')
    im.Text('Clean warp')
    local cw = segmented('fwclean', {
      { id = 0, label = 'Off', hint = 'Always warp to the newest camera' },
      { id = 1, label = 'Auto', hint = 'Use the clean picture when the recorded input allows it' },
      { id = 2, label = 'Small turns', hint = 'Prefer the clean picture for small turns. Fewer dotted edges, a little more latency' },
    }, tonumber(fw.cleanWarp) or 2, fw.enabled == true)
    if cw then send('frameWarpCleanWarp', cw) end
    local wf = checkbox('fwfg', 'Also warp frame-generated frames', fw.withFrameGen ~= false, fw.enabled == true)
    if wf ~= nil then send('frameWarpWithFrameGen', wf) end
    tooltip('Off pauses Frame Warp while frame generation runs, which avoids most smeared edges at 4x to 6x.')
    muted(b.note('frameWarp') or '')
  elseif b.supports('frameWarp') then
    im.TextColored(fw.enabled and OKC() or im.ImVec4(0.62, 0.66, 0.72, 1), fw.enabled and 'Frame Warp is on.' or 'Frame Warp is off.')
    wrapped(b.note('frameWarp') or '')
    muted('This is the older Reflex2Warp. Install BeamNG Frame Warp to control it from here.')
  else
    muted(b.reason('frameWarp'))
  end

  heading('FPS limiter')
  local useNative = b.supports('fpsLimiter')
  local gameLimiter = g.has('fpsLimit')
  local lim = slider('fpslimit', 'FPS limit (0 = off)', cfg.fpsLimit, 0, 360, '%.0f', useNative or gameLimiter)
  if lim then
    lim = math.floor(lim + 0.5)
    C().set('reflex', 'fpsLimit', lim)
    if not useNative and gameLimiter then
      if lim > 0 then g.set('fpsLimit', lim) end
      if g.has('fpsLimitOn') then g.set('fpsLimitOn', lim > 0) end
    end
  end
  if useNative then muted('Uses the Reflex limiter, which adds the least latency.')
  elseif gameLimiter then muted('Uses the game\'s own limiter until the native add-on is installed.')
  else muted('No limiter found yet. Use the one in Options > Graphics > Framerate & Sync.') end
  muted('With Frame Generation on, set the limit so game FPS times the multiplier matches your refresh rate.')
end

local function tabLod()
  local cfg = C().get('lod')
  heading('Level of detail and draw distance')
  local en = checkbox('lodon', 'Use Performance Suite LOD settings', cfg.enabled, true)
  if en ~= nil then C().set('lod', 'enabled', en) end
  tooltip('Off puts every value back to what the game and map set.')

  im.Text('Preset')
  local presetOpts = {
    { id = 'Performance', label = 'Performance', hint = 'Less detail and shorter distances for more FPS' },
    { id = 'Balanced', label = 'Balanced', hint = 'The game\'s and map\'s own values' },
    { id = 'Quality', label = 'Quality', hint = 'Less pop-in, longer distances' },
    { id = 'Ultra', label = 'Ultra', hint = 'Much less pop-in. Heavy on the GPU and VRAM' },
    { id = 'Custom', label = 'Custom', hint = 'Your own slider values' },
  }
  local p = segmented('lodpreset', presetOpts, cfg.preset, cfg.enabled)
  if p and p ~= 'Custom' then C().applyLodPreset(p) end

  im.Spacing()
  for _, knob in ipairs(L().knobs) do
    local st = L().status[knob.id] or {}
    local available = st.found or st.waiting
    local enabled = cfg.enabled and available
    local val
    if knob.mode == 'count' then
      val = slider('lod' .. knob.id, knob.label, cfg[knob.id], 0, 4, '%.0f', enabled)
      if val then val = math.floor(val + 0.5) end
    else
      local r = C().ranges['lod.' .. knob.id]
      val = slider('lod' .. knob.id, knob.label, cfg[knob.id], r[1], r[2], 'x %.2f', enabled)
    end
    tooltip(knob.hint)
    if val then
      C().set('lod', knob.id, val)
      if cfg.preset ~= 'Custom' then C().set('lod', 'preset', 'Custom') end
    end
    if st.waiting then tag('applies when a map loads', false)
    elseif not st.found then tag('not on this game version', false)
    elseif st.active and st.base and st.applied then
      tag(string.format('%s -> %s', U().fmt(st.base, 2), U().fmt(st.applied, 2)), true)
    else tag('game value', false) end
  end
  im.Spacing()
  muted('Everything here applies live. Buildings, props and trees share one mesh detail setting because the game has one for all of them. BeamNG has no separate vehicle LOD setting.')
end

local function tabOverlay()
  local cfg = C().get('overlay')
  heading('Performance overlay')
  local main = extensions.perfsuite_main
  local oerr = main and main.lastErrors and main.lastErrors.overlay
  if oerr then wrapped('The overlay hit an error: ' .. oerr, WARN()) end
  local en = checkbox('ovon', 'Show overlay', cfg.enabled, true)
  if en ~= nil then C().set('overlay', 'enabled', en) end
  tooltip('You can also bind a key to it in Options > Controls > Performance Suite.')
  local items = {
    { 'fps', 'FPS' }, { 'frametime', 'Frametime graph' }, { 'renderResolution', 'Render resolution' },
    { 'latency', 'PC latency' }, { 'gpuUsage', 'GPU usage' },
  }
  for _, it in ipairs(items) do
    local v = checkbox('ov' .. it[1], it[2], cfg[it[1]], true)
    if v ~= nil then C().set('overlay', it[1], v) end
  end
  im.Text('Position')
  local c = segmented('ovcorner', {
    { id = 'topleft', label = 'Top left' }, { id = 'topright', label = 'Top right' },
    { id = 'bottomleft', label = 'Bottom left' }, { id = 'bottomright', label = 'Bottom right' },
  }, cfg.corner, true)
  if c then C().set('overlay', 'corner', c) end
  heading('Right now')
  local o = O()
  im.Text(U().esc(string.format('%.0f rendered FPS, %.1f ms average, %.1f ms worst', o.fps, o.avgMs, o.maxMs)))
  muted('Rendered FPS counts the frames the game draws. Frames made by Frame Generation show as Shown, once the native add-on is installed.')
  o.drawGraph(contentWidth(), 54)
  if not B().connected then muted('Render resolution, PC latency and GPU use need the native add-on.') end
end

local function tabProfiles()
  heading('Save this setup')
  if not state.profileName then state.profileName = im.ArrayChar(48) end
  im.PushItemWidth(contentWidth() * 0.62)
  im.InputText('##psProfileName', state.profileName, 48)
  im.PopItemWidth()
  im.SameLine()
  if im.Button('Save##psSaveProfile') then
    local ok, msg = C().saveProfile(ffi.string(state.profileName))
    say(msg)
  end
  muted('Saves your DLSS, Reflex, LOD and overlay settings.')

  heading('Your profiles')
  local list = C().listProfiles()
  if #list == 0 then muted('No saved profiles yet.') end
  for _, name in ipairs(list) do
    im.Text(U().esc(name))
    im.SameLine(contentWidth() - 130)
    if im.Button('Load##psLoad' .. name) then
      local ok, err = C().loadProfile(name)
      say(ok and ('Loaded "' .. name .. '".') or err)
    end
    im.SameLine()
    if im.Button('Delete##psDel' .. name) then
      C().deleteProfile(name)
      say('Deleted "' .. name .. '".')
    end
  end

  heading('Share')
  if im.Button('Copy my settings##psCopy') then
    local s = C().exportString()
    local ok = pcall(im.SetClipboardText, s)
    if not ok then ok = pcall(setClipboard, s) end
    say(ok and 'Copied. Paste it to a friend; they use Paste from clipboard.' or 'Couldn\'t reach the clipboard.')
  end
  im.SameLine()
  if im.Button('Paste from clipboard##psPaste') then
    local s = nil
    local ok, v = pcall(im.GetClipboardText)
    if ok and v ~= nil then
      if type(v) == 'string' then s = v else pcall(function() s = ffi.string(v) end) end
    end
    if type(s) ~= 'string' then
      local ok2, v2 = pcall(getClipboard)
      if ok2 and type(v2) == 'string' then s = v2 end
    end
    local applied, err = C().importString(s)
    say(applied and 'Settings loaded from the clipboard.' or err)
  end

  heading('Reset')
  local label = state.confirmReset > 0 and 'Click again to reset everything##psReset' or 'Reset to defaults##psReset'
  if im.Button(label) then
    if state.confirmReset > 0 then
      C().resetAll()
      state.confirmReset = 0
      say('Everything is back to the defaults.')
    else
      state.confirmReset = 4
    end
  end
end

local function tabAbout()
  heading('Menu key')
  muted('F3 by default. Change it in Options > Controls > Performance Suite.')
  local kf = checkbox('keyfallback', 'Also open the menu with F3 while driving', C().get('menu', 'keyFallback'), true)
  if kf ~= nil then C().set('menu', 'keyFallback', kf) end
  tooltip('A backup check that sees F3 even when the game keeps the key for itself. Turn it off if you rebound the menu and want F3 for something else.')
  heading('Look')
  local acc = segmented('accent', {
    { id = 'teal', label = 'Teal' }, { id = 'blue', label = 'Blue' }, { id = 'orange', label = 'Orange' },
    { id = 'green', label = 'Green' }, { id = 'pink', label = 'Pink' },
  }, C().get('menu', 'accent'), true)
  if acc then C().set('menu', 'accent', acc) end
  local op = slider('opacity', 'Panel opacity', C().get('menu', 'opacity'), 0.4, 1.0, '%.2f', true)
  if op then C().set('menu', 'opacity', op) end
  local sc = slider('uiscale', 'Menu size', C().get('menu', 'uiScale'), 0.75, 1.5, '%.2f', true)
  if sc then C().set('menu', 'uiScale', sc) end

  heading('Status')
  local b = B()
  if b.connected then
    local gpu = b.status and b.status.gpu or {}
    im.TextColored(OKC(), 'Native add-on connected.')
    if gpu.name then im.Text(U().esc('GPU: ' .. tostring(gpu.name) .. (gpu.driver and ('  driver ' .. tostring(gpu.driver)) or ''))) end
    im.Text(U().esc('Add-on version: ' .. tostring(b.get('addonVersion') or '?') .. ', renderer: ' .. tostring(b.get('api') or '?')))
    local mods = b.get('mods') or {}
    muted(string.format('Zip\'s DLSS 5 mod: %s. Reflex2Warp: %s.', mods.zipDlss5 and 'found' or 'not found', mods.reflex2warp and 'found' or 'not found'))
  else
    muted('Native add-on: not installed. DLSS frame generation, Reflex and Frame Warp controls need it.')
  end
  im.Text(U().esc('Game version: ' .. tostring(beamng_versionb or beamng_version or 'unknown')))
  im.Text(U().esc('Suite version: ' .. M.VERSION))
  local main = extensions.perfsuite_main
  if main and main.lastErrors and next(main.lastErrors) then
    heading('Problems seen')
    for name, err in pairs(main.lastErrors) do
      wrapped(name .. (main.errorStopped(name) and ' (stopped)' or '') .. ': ' .. err, WARN())
    end
  end

  heading('If frame generation makes no frames')
  muted('1. In Options > Graphics, check DLSS is picked and the ZipNativeDLSS frame generation is on.')
  muted('2. Play in Borderless or Fullscreen with V-Sync off in the game.')
  muted('3. Quit the game, move BNGFrameWarp.addon64 out of Bin64, and test again. If it works then, BeamNG Frame Warp is the cause. Put the file back and report it with the ReShade.log file in Bin64.')

  heading('Diagnostics')
  if im.Button('Run diagnostics##psDiag') then
    local ok, r = pcall(D().run)
    if ok and r then
      local found = 0
      for _, st in pairs(r.lodStatus or {}) do if st.found then found = found + 1 end end
      say(string.format('Saved settings/perfsuite/diagnostics.json. LOD controls found: %d of %d.', found, #L().knobs))
    else
      say('Diagnostics failed: ' .. tostring(r))
    end
  end
  muted('Saves a report in your BeamNG user folder under settings/perfsuite. Nothing is changed.')
end

local TAB_FUNCS = { dlss = tabDlss, reflex = tabReflex, lod = tabLod, overlay = tabOverlay, profiles = tabProfiles, about = tabAbout }

-- ---------------------------------------------------------------- window

function M.render(dt)
  local target = state.open and 1 or 0
  if state.anim ~= target then
    local step = dt / ANIM_SECONDS
    if target > state.anim then state.anim = math.min(1, state.anim + step) else state.anim = math.max(0, state.anim - step) end
  end
  if state.anim <= 0 then return end
  if state.messageTime > 0 then state.messageTime = state.messageTime - dt end
  if state.confirmReset > 0 then state.confirmReset = state.confirmReset - dt end

  local e = 1 - (1 - state.anim) ^ 3  -- ease out
  local s = C().get('menu', 'uiScale')
  local io = im.GetIO()
  local w, h = 600 * s, 560 * s
  if not state.pos then state.pos = { x = (io.DisplaySize.x - w) / 2, y = math.max(40, (io.DisplaySize.y - h) / 2) } end
  if state.anim < 1 then
    im.SetNextWindowPos(im.ImVec2(state.pos.x, state.pos.y + (1 - e) * 18))
  end
  im.SetNextWindowSize(im.ImVec2(w, h), im.Cond_FirstUseEver)

  local t = theme.push(e)
  local flags = im.WindowFlags_NoTitleBar + im.WindowFlags_NoCollapse + (im.WindowFlags_NoDocking or 0)
  local open = im.Begin('Performance Suite##psMenu', nil, flags)
  if open then
    local ok, err = pcall(function()
      if state.anim >= 1 then
        local p = im.GetWindowPos()
        state.pos = { x = p.x, y = p.y }
      end
      -- header
      im.TextColored(theme.accent(), 'Performance Suite')
      im.SameLine()
      muted('for BeamNG.drive')
      im.SameLine(contentWidth() - 18)
      if im.Button('x##psClose') then state.open = false end
      tooltip('Close (F3)')
      im.Spacing()
      -- tabs
      local tab = C().get('menu', 'tab')
      local picked = segmented('tabs', TABS, tab, true)
      if picked then C().set('menu', 'tab', picked); tab = picked end
      im.Spacing()
      ;(TAB_FUNCS[tab] or tabLod)()
      if state.message and state.messageTime > 0 then
        im.Spacing()
        im.TextColored(theme.accent(), U().esc(state.message))
      end
    end)
    if not ok then
      im.TextColored(im.ImVec4(1, 0.45, 0.45, 1), U().esc('This tab hit an error: ' .. tostring(err)))
      U().log('E', 'Menu error: ' .. tostring(err))
    end
  end
  im.End()
  theme.pop(t)
end

return M
