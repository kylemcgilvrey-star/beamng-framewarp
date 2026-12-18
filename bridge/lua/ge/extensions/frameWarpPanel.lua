-- Frame Warp for BeamNG: the in-game settings panel (unofficial community mod).
--
-- * DLSS 5 (ZipNativeDLSS by Zip): read and changed with settings.getValue / settings.setValue, the same way
--   BeamNG's own graphics menu does, so changes apply live.
-- * Frame Warp (Reflex2Warp): the Frame Warp Hub add-on in the game folder reports its state in
--   /settings/framewarp/fw_status.json and takes changes from /settings/framewarp/fw_request.json.
-- * The panel opens with F3 (the hub watches the key) or any key bound to "Frame Warp panel" in Options > Controls.
--   It is the "Frame Warp" UI app when that app is on screen, otherwise a built-in window.
local M = {}

local TAG = 'FrameWarp'
local VERSION = '3.0.0'
local DIR = '/settings/framewarp/'
local STATUS_FILE = DIR .. 'fw_status.json'
local REQUEST_FILE = DIR .. 'fw_request.json'
local OLD_REQUEST_FILE = DIR .. 'dlss_request.json' -- written by the 2.x hub's ReShade panel
local NATIVE_STATUS_FILE = '/settings/beamngNative/status.json'

-- ---------------------------------------------------------------------------------------------------------------
-- DLSS 5 options (ZipNativeDLSS). Values and labels match the mod's own graphics options.
-- ---------------------------------------------------------------------------------------------------------------
local dlss = {
  {key = 'BeamNGNativeNR', kind = 'bool', label = 'DLSS 5 neural rendering', default = true},
  {key = 'BeamNGNativeNRStrength', kind = 'float', min = 0, max = 1, step = 0.05, fmt = '%.2f', label = 'Strength', default = 1.0, parent = 'BeamNGNativeNR'},
  {key = 'BeamNGNativeNRScale', kind = 'float', min = 0.5, max = 1.0, step = 0.05, fmt = '%.2fx', label = 'Processing resolution', default = 0.75, parent = 'BeamNGNativeNR'},
  {key = 'BeamNGNativeNRStyle', kind = 'choice', label = 'Style', default = 0, parent = 'BeamNGNativeNR',
    choices = {{0, 'A'}, {1, 'B'}, {2, 'C'}}},
  {key = 'BeamNGNativeNRModel', kind = 'choice', label = 'Model', default = 2, parent = 'BeamNGNativeNR',
    choices = {{1, 'Full'}, {2, 'Lightweight'}}},
  {key = 'BeamNGNativeNRLibrary', kind = 'choice', label = 'Library', default = 0, parent = 'BeamNGNativeNR',
    choices = {{0, 'New - 310.9.16'}, {1, 'Old - 310.8.0'}}},
  {key = 'BeamNGNativeFG', kind = 'choice', label = 'Frame generation', default = 0,
    choices = {{0, 'Off'}, {2, '2x'}, {3, '3x'}, {4, '4x'}, {5, '5x'}, {6, '6x'}}},
  {key = 'BeamNGNativeFGMode', kind = 'choice', label = 'Frame generation mode', default = 0, parent = 'BeamNGNativeFG',
    choices = {{0, 'Fixed'}, {1, 'Dynamic'}, {2, 'Auto (legacy)'}}},
  {key = 'BeamNGNativeFGTarget', kind = 'int', min = 0, max = 360, step = 5, label = 'Dynamic target', default = 0,
    parent = 'BeamNGNativeFG', showIf = {'BeamNGNativeFGMode', 1}, zeroText = 'Refresh rate', fmt = '%d fps'},
  {key = 'BeamNGNativeFGReflex', kind = 'choice', label = 'Reflex', default = 1, parent = 'BeamNGNativeFG',
    choices = {{1, 'On'}, {2, 'On + Boost'}}},
  {key = 'BeamNGNativeFGWheelStability', kind = 'bool', label = 'Steering wheel stability', default = false, parent = 'BeamNGNativeFG'},
}
local dlssByKey = {}
for _, o in ipairs(dlss) do dlssByKey[o.key] = o end

-- ---------------------------------------------------------------------------------------------------------------
-- Frame Warp options (Reflex2Warp). Only these can be changed from the panel; the hub enforces the same list.
-- ---------------------------------------------------------------------------------------------------------------
local warp = {
  {key = 'Enabled', kind = 'bool', label = 'Frame Warp', default = true},
  {key = 'LatencyReduction', kind = 'float', min = 0, max = 1, step = 0.05, fmt = '%.2f', label = 'Latency reduction', default = 0.0,
    help = '0 = smoothest camera, 1 = newest mouse position (Reflex 2 style, larger warps at low fps)'},
  {key = 'PresentMode', kind = 'choice', label = 'Presentation', default = 1,
    choices = {{1, 'Own presentation'}, {0, "In the game's frames"}}},
  {key = 'PresentFpsCap', kind = 'int', min = 0, max = 500, step = 5, label = 'Presentation fps cap', default = 0,
    zeroText = 'Display refresh', fmt = '%d fps', showIf = {'PresentMode', 1}},
  {key = 'PresentQueuedFrames', kind = 'int', min = 1, max = 3, step = 1, label = 'Queued frames', default = 2, fmt = '%d',
    showIf = {'PresentMode', 1}, help = 'More frames absorb GPU hiccups; each one adds a refresh of delay'},
  {key = 'CleanWarp', kind = 'choice', label = 'Clean warp', default = 1,
    choices = {{0, 'Off'}, {1, 'Auto (default)'}, {2, 'Prefer for small turns'}}},
  {key = 'EdgeBlur', kind = 'float', min = 0, max = 2, step = 0.1, fmt = '%.1f', label = 'Edge fill', default = 1.0,
    help = 'Softens the screen edges a turn uncovers (0 = off)'},
  {key = 'MaxAngle', kind = 'float', min = 1, max = 45, step = 1, fmt = '%.0f deg', label = 'Largest warp', default = 20.0},
  {key = 'WarpMovementThirdPerson', kind = 'bool', label = 'Warp chase-camera movement', default = false},
  {key = 'ProtectCharacter', kind = 'bool', label = 'Keep the car steady in chase view', default = true},
  {key = 'HudEnable', kind = 'bool', label = 'Keep the HUD still', default = true},
  {key = 'FrameGenerationSupport', kind = 'bool', label = 'Warp generated frames', default = true},
  {key = 'SkipWhenCursorVisible', kind = 'bool', label = 'Pause while the mouse cursor shows', default = true},
}
local warpByKey = {}
for _, o in ipairs(warp) do warpByKey[o.key] = o end

local presets = {
  {id = 'smooth', name = 'Smoothest', desc = 'Calm camera, no extra latency cut',
    warp = {Enabled = true, PresentMode = 1, LatencyReduction = 0.0, CleanWarp = 1, EdgeBlur = 1.0},
    dlss = {BeamNGNativeFG = 2, BeamNGNativeFGMode = 0, BeamNGNativeFGReflex = 1}},
  {id = 'balanced', name = 'Balanced', desc = 'Recommended for most PCs',
    warp = {Enabled = true, PresentMode = 1, LatencyReduction = 0.5, CleanWarp = 1, EdgeBlur = 1.0},
    dlss = {BeamNGNativeFG = 2, BeamNGNativeFGMode = 0, BeamNGNativeFGReflex = 1}},
  {id = 'latency', name = 'Lowest latency', desc = 'Newest mouse position every refresh',
    warp = {Enabled = true, PresentMode = 1, LatencyReduction = 1.0, CleanWarp = 2, EdgeBlur = 1.5},
    dlss = {BeamNGNativeFG = 0, BeamNGNativeFGReflex = 2}},
}

-- ---------------------------------------------------------------------------------------------------------------
-- State
-- ---------------------------------------------------------------------------------------------------------------
local hub = nil              -- last fw_status.json
local hubReadAt = -1         -- os.clock() of the last successful read
local native = nil           -- ZipNativeDLSS status.json
local lastPanelSeq = nil
local pending = {}           -- Frame Warp values sent and not yet seen in the hub's status: key -> {value, at}
local seq = nil
local open = false           -- panel shown
local htmlAliveAt = -10      -- last heartbeat from the HTML app
local pollTimer, pushTimer = 0, 0
local lastOldSeq = nil
local imguiFailed = false
local message, messageAt = nil, 0

local clock = 0             -- seconds since load, from onUpdate's real frame time
local function now() return clock end

local function say(text)
  message, messageAt = text, now()
  log('I', TAG, text)
end

local function readJson(path)
  if not FS:fileExists(path) then return nil end
  local text = readFile(path)
  if type(text) ~= 'string' or text == '' then return nil end
  local ok, data = pcall(jsonDecode, text)
  if ok and type(data) == 'table' then return data end
  return nil
end

-- ---------------------------------------------------------------------------------------------------------------
-- DLSS 5
-- ---------------------------------------------------------------------------------------------------------------
local function dlssInstalled()
  return settings.getValue('BeamNGNativeNR') ~= nil or settings.getValue('BeamNGNativeFG') ~= nil
end

local function dlssValue(o)
  local v = settings.getValue(o.key)
  if v == nil then return o.default end
  if o.kind == 'bool' then return v == true or v == 1 or v == '1' or v == 'true' end
  return tonumber(v) or o.default
end

local function validDlss(o, v)
  if o.kind == 'bool' then return type(v) == 'boolean' end
  v = tonumber(v)
  if not v then return false end
  if o.kind == 'choice' then
    for _, c in ipairs(o.choices) do if c[1] == v then return true end end
    return false
  end
  return v >= o.min and v <= o.max
end

local function setDlssValue(key, value)
  local o = dlssByKey[key]
  if not o then return false end
  if o.kind ~= 'bool' then value = tonumber(value) end
  if o.kind == 'int' or o.kind == 'choice' then value = value and math.floor(value + 0.5) end
  if not validDlss(o, value) then return false end
  if settings.getValue(key) ~= value then settings.setValue(key, value) end
  return true
end

local function dlssSelected()
  local aa = settings.getValue('GraphicAntialiasType')
  return aa == nil or tostring(aa):lower():find('dlss') ~= nil
end

-- ---------------------------------------------------------------------------------------------------------------
-- Frame Warp (through the hub)
-- ---------------------------------------------------------------------------------------------------------------
local function hubFresh()
  if not hub or not hub.time then return false end
  return math.abs(os.time() - (tonumber(hub.time) or 0)) <= 4
end

local function warpValue(o)
  local p = pending[o.key]
  if p then return p.value end
  local s = hub and hub.settings
  local v = s and s[o.key]
  if v == nil then return o.default end
  if o.kind == 'bool' then return v == true or v == 1 end
  return tonumber(v) or o.default
end

local function sendRequest()
  local set, any = {}, false
  for k, p in pairs(pending) do set[k] = p.value; any = true end
  if not any then return end
  seq = (seq or (os.time() % 100000) * 1000) + 1
  jsonWriteFile(REQUEST_FILE, {seq = seq, set = set}, false)
end

local function setWarpValue(key, value)
  local o = warpByKey[key]
  if not o then return false end
  if o.kind == 'bool' then
    value = value == true or value == 1 or value == 'true'
  else
    value = tonumber(value)
    if not value then return false end
    if o.kind == 'choice' then
      local ok = false
      for _, c in ipairs(o.choices) do if c[1] == value then ok = true end end
      if not ok then return false end
    else
      value = math.max(o.min, math.min(o.max, value))
      if o.kind == 'int' then value = math.floor(value + 0.5) end
    end
  end
  pending[key] = {value = value, at = now()}
  sendRequest()
  return true
end

-- Drop pending values once the hub reports them (or after a while, so a stuck value never hides the real one).
local function settlePending()
  local s = hub and hub.settings or {}
  for k, p in pairs(pending) do
    local v = s[k]
    local same = (type(p.value) == 'boolean' and v == p.value) or
                 (type(p.value) == 'number' and tonumber(v) and math.abs(tonumber(v) - p.value) < 1e-4)
    if same or now() - p.at > 3 then pending[k] = nil end
  end
end

-- ---------------------------------------------------------------------------------------------------------------
-- State for the UI
-- ---------------------------------------------------------------------------------------------------------------
local function keyName(vk)
  vk = tonumber(vk) or 0
  if vk >= 0x70 and vk <= 0x87 then return 'F' .. (vk - 0x6F) end
  if vk == 0x24 then return 'Home' end
  if vk == 0x2D then return 'Insert' end
  if vk >= 0x30 and vk <= 0x5A then return string.char(vk) end
  return 'key ' .. vk
end

local function panelKeyText()
  local text = keyName(hub and hub.panelKey or 0x72)
  if hub and hub.panelShift then text = 'Shift+' .. text end
  if hub and hub.panelCtrl then text = 'Ctrl+' .. text end
  return text
end

local function state()
  local fresh = hubFresh()
  local s = hub and hub.settings or {}
  local st = {
    version = VERSION,
    open = open,
    message = (message and now() - messageAt < 6) and message or nil,
    hub = {
      running = fresh,
      version = hub and hub.hub or nil,
      reflex2warp = fresh and hub.reflex2warp == true,
      runtime = fresh and (hub.latewarpRuntime == true or hub.latewarpFile == true),
      runtimeLoaded = fresh and hub.latewarpRuntime == true,
      live = fresh and hub.live == true,
      liveReason = hub and hub.liveReason or '',
      presentFps = fresh and tonumber(hub.presentFps) or nil,
      rtx50 = hub and hub.rtx50 == true,
      panelKey = panelKeyText(),
      toggleKey = keyName(s.ToggleKey or 0x73),
      calibrateKey = keyName(s.CalibrateKey or 0x78),
      sensitivityAuto = s.SensitivityAuto ~= false,
      sensitivityYaw = tonumber(s.SensitivityYaw),
    },
    dlss = {installed = dlssInstalled(), selected = dlssSelected(), values = {}},
    warp = {values = {}},
    native = native and {
      renderFps = tonumber(native.renderFps), outputFps = tonumber(native.outputFps),
      multiplier = tonumber(native.activeMultiplier), nrActive = native.nrActive == true,
    } or nil,
    options = {dlss = dlss, warp = warp, presets = presets},
  }
  for _, o in ipairs(dlss) do st.dlss.values[o.key] = dlssValue(o) end
  for _, o in ipairs(warp) do st.warp.values[o.key] = warpValue(o) end
  return st
end

local function push()
  guihooks.trigger('FrameWarpState', state())
end

-- ---------------------------------------------------------------------------------------------------------------
-- Public functions (called by the UI app through bngApi.engineLua)
-- ---------------------------------------------------------------------------------------------------------------
function M.requestState() push() end

function M.setDlss(key, value)
  if not setDlssValue(key, value) then log('W', TAG, 'Ignored DLSS 5 value for ' .. tostring(key)) end
  push()
end

function M.setWarp(key, value)
  if not setWarpValue(key, value) then log('W', TAG, 'Ignored Frame Warp value for ' .. tostring(key)) end
  push()
end

function M.applyPreset(id)
  for _, p in ipairs(presets) do
    if p.id == id then
      for k, v in pairs(p.warp) do pending[k] = {value = v, at = now()} end
      sendRequest()
      if dlssInstalled() then
        for k, v in pairs(p.dlss) do
          -- 3x and up need an RTX 50; never pick them for an older card.
          if k == 'BeamNGNativeFG' and v > 2 and not (hub and hub.rtx50) then v = 2 end
          setDlssValue(k, v)
        end
      end
      say('Preset applied: ' .. p.name)
    end
  end
  push()
end

function M.resetWarp()
  for _, o in ipairs(warp) do pending[o.key] = {value = o.default, at = now()} end
  sendRequest()
  say('Frame Warp settings reset to defaults')
  push()
end

function M.resetDlss()
  if dlssInstalled() then
    for _, o in ipairs(dlss) do setDlssValue(o.key, o.default) end
    say('DLSS 5 settings reset to defaults')
  end
  push()
end

function M.setOpen(v)
  open = v and true or false
  push()
end

function M.toggle()
  M.setOpen(not open)
end

-- The HTML app calls this every second while it is on screen.
function M.uiHeartbeat()
  htmlAliveAt = now()
end

local function htmlAlive() return now() - htmlAliveAt < 2.5 end

-- ---------------------------------------------------------------------------------------------------------------
-- Built-in window (when the "Frame Warp" UI app is not on screen)
-- ---------------------------------------------------------------------------------------------------------------
local im = nil
local openPtr = nil
local GREEN = {0.463, 0.725, 0.0, 1}
local ORANGE = {1.0, 0.62, 0.2, 1}
local pushedColors = 0
local ui = nil   -- the ImGui calls used here, with plain fallbacks for any this BeamNG version lacks

local function makeUi()
  local u = {}
  local function v4(c) return im.ImVec4(c[1], c[2], c[3], c[4]) end
  u.text = function(t) im.Text(t) end
  u.wrapped = im.TextWrapped and function(t) im.TextWrapped(t) end or u.text
  u.dim = im.TextDisabled and function(t) im.TextDisabled(t) end or u.text
  u.colored = im.TextColored and function(c, t) im.TextColored(v4(c), t) end or function(_, t) im.Text(t) end
  u.sameLine = function() im.SameLine() end
  u.separator = im.Separator and function() im.Separator() end or function() end
  u.button = function(t) return im.Button(t) end
  if im.PushStyleColor2 and im.PopStyleColor then
    u.push = function(col, c) if im[col] then im.PushStyleColor2(im[col], v4(c)); pushedColors = pushedColors + 1 end end
    u.pop = function(n) if pushedColors > 0 then n = math.min(n, pushedColors); im.PopStyleColor(n); pushedColors = pushedColors - n end end
  else
    u.push, u.pop = function() end, function() end
  end
  u.tabs = im.BeginTabBar and im.EndTabBar and im.BeginTabItem and im.EndTabItem
  return u
end

local function choiceRow(o, current, onPick)
  ui.text(o.label)
  for i, c in ipairs(o.choices) do
    if i > 1 then ui.sameLine() end
    local selected = c[1] == current
    local before = pushedColors
    if selected then ui.push('Col_Button', GREEN); ui.push('Col_Text', {0, 0, 0, 1}) end
    if ui.button(c[2] .. '##' .. o.key) and not selected then onPick(c[1]) end
    ui.pop(pushedColors - before)
  end
end

local function numberRow(o, current, onSet)
  local text
  if o.zeroText and current == 0 then text = o.zeroText else text = string.format(o.fmt or '%.2f', current) end
  ui.text(o.label .. ': ' .. text)
  ui.sameLine()
  if ui.button(' - ##' .. o.key) then onSet(math.max(o.min, current - o.step)) end
  ui.sameLine()
  if ui.button(' + ##' .. o.key) then onSet(math.min(o.max, current + o.step)) end
end

local function boolRow(o, current, onSet)
  local before = pushedColors
  if current then ui.push('Col_Text', GREEN) end
  if ui.button((current and 'ON   ' or 'OFF  ') .. o.label .. '##' .. o.key) then onSet(not current) end
  ui.pop(pushedColors - before)
end

local function row(o, current, onSet)
  if o.kind == 'bool' then boolRow(o, current, onSet)
  elseif o.kind == 'choice' then choiceRow(o, current, onSet)
  else numberRow(o, current, onSet) end
  if o.help then ui.dim('    ' .. o.help) end
end

local function visible(o, values)
  if o.parent then
    local pv = values[o.parent]
    if pv == false or pv == 0 then return false end
  end
  if o.showIf and values[o.showIf[1]] ~= o.showIf[2] then return false end
  return true
end

local function drawDlss(st)
  local h = st.hub
  if not st.dlss.installed then
    ui.wrapped("DLSS 5 (ZipNativeDLSS by Zip) is not installed. Run the Frame Warp installer and pick Add DLSS 5.")
    return
  end
  if not st.dlss.selected then ui.colored(ORANGE, 'Pick DLSS as anti-aliasing in Options > Graphics.') end
  if st.native then
    local n = st.native
    ui.dim(string.format('Rendered %s fps, shown %s fps%s', n.renderFps and string.format('%.0f', n.renderFps) or '-',
      n.outputFps and string.format('%.0f', n.outputFps) or '-', n.nrActive and ', neural rendering on' or ''))
  end
  for _, o in ipairs(dlss) do
    if visible(o, st.dlss.values) then
      local shown = o
      if o.key == 'BeamNGNativeFG' and not h.rtx50 then
        shown = {key = o.key, kind = 'choice', label = o.label, choices = {{0, 'Off'}, {2, '2x'}}, help = '3x to 6x need an RTX 50 card'}
      end
      row(shown, st.dlss.values[o.key], function(v) M.setDlss(o.key, v) end)
    end
  end
  if ui.button('Reset DLSS 5 to defaults') then M.resetDlss() end
end

local function drawWarp(st)
  for _, o in ipairs(warp) do
    if visible(o, st.warp.values) then row(o, st.warp.values[o.key], function(v) M.setWarp(o.key, v) end) end
  end
  if ui.button('Reset Frame Warp to defaults') then M.resetWarp() end
end

local function drawSetup(st)
  local h = st.hub
  ui.wrapped('Keys: ' .. h.panelKey .. ' this panel, ' .. h.toggleKey .. ' Frame Warp on/off, ' .. h.calibrateKey ..
    ' calibrate, Shift+F3 ReShade menu.')
  ui.separator()
  ui.wrapped('Calibrate once (and again if you change mouse sensitivity):')
  ui.wrapped('1. Switch to the driver or orbit camera you turn with the mouse.')
  ui.wrapped('2. Press ' .. h.calibrateKey .. ', turn the camera exactly one full circle, then press ' .. h.calibrateKey .. ' again.')
  ui.wrapped('3. Flick the mouse left and right: the picture should stay glued to it.')
  ui.separator()
  ui.wrapped('Edges smear when you turn fast: raise Edge fill. Still feels laggy: raise Latency reduction. Car wobbles in chase view: keep "Keep the car steady" on.')
end

local function drawWindow()
  im = im or ui_imgui
  if not im then error('ImGui is not available') end
  ui = ui or makeUi()
  openPtr = openPtr or im.BoolPtr(true)
  openPtr[0] = true
  local st = state()
  local h = st.hub
  pushedColors = 0
  if im.SetNextWindowSize and im.ImVec2 then im.SetNextWindowSize(im.ImVec2(460, 640), im.Cond_FirstUseEver) end
  ui.push('Col_TitleBgActive', {0.10, 0.13, 0.06, 1})
  ui.push('Col_TabActive', {0.30, 0.47, 0.0, 1})
  ui.push('Col_TabHovered', {0.38, 0.60, 0.0, 1})
  local windowColors = pushedColors
  local shown = im.Begin('Frame Warp for BeamNG##fwpanel', openPtr)
  local ok, err = pcall(function()
    if not shown then return end
    local fps = st.native and st.native.outputFps or h.presentFps
    ui.colored(GREEN, 'FRAME WARP') ui.sameLine()
    ui.text(fps and string.format('   %.0f fps', fps) or '')
    if not h.running then ui.colored(ORANGE, 'The Frame Warp add-on is not running. Run the installer again.')
    elseif not h.reflex2warp then ui.colored(ORANGE, 'Reflex2Warp is not loaded. Run the installer again.')
    elseif not h.runtime then ui.colored(ORANGE, "NVIDIA's Frame Warp file is missing. Run the installer again.")
    elseif not h.live then ui.dim('Frame Warp changes apply after a restart (' .. (h.liveReason or '') .. ').') end
    if st.message then ui.colored(GREEN, st.message) end
    ui.separator()
    ui.text('Presets')
    for i, p in ipairs(presets) do
      if i > 1 then ui.sameLine() end
      if ui.button(p.name .. '##preset') then M.applyPreset(p.id) end
    end
    ui.separator()
    if ui.tabs then
      if im.BeginTabBar('fwtabs') then
        if im.BeginTabItem('DLSS 5') then drawDlss(st); im.EndTabItem() end
        if im.BeginTabItem('Frame Warp') then drawWarp(st); im.EndTabItem() end
        if im.BeginTabItem('Setup guide') then drawSetup(st); im.EndTabItem() end
        im.EndTabBar()
      end
    else
      ui.colored(GREEN, 'DLSS 5'); drawDlss(st); ui.separator()
      ui.colored(GREEN, 'Frame Warp'); drawWarp(st); ui.separator()
      ui.colored(GREEN, 'Setup guide'); drawSetup(st)
    end
  end)
  ui.pop(pushedColors - windowColors)
  im.End()
  ui.pop(pushedColors)
  if not ok then error(err) end
  if not openPtr[0] then M.setOpen(false) end
end

-- ---------------------------------------------------------------------------------------------------------------
-- Hooks
-- ---------------------------------------------------------------------------------------------------------------
local function poll()
  local s = readJson(STATUS_FILE)
  if s then
    hub, hubReadAt = s, now()
    local ps = tonumber(s.panelSeq)
    if ps then
      if lastPanelSeq ~= nil and ps ~= lastPanelSeq and hubFresh() then M.toggle() end
      lastPanelSeq = ps
    end
    settlePending()
  end
  native = readJson(NATIVE_STATUS_FILE) or native

  -- 2.x compatibility: an older hub's ReShade panel asking for DLSS 5 changes.
  local old = readJson(OLD_REQUEST_FILE)
  if old and old.seq ~= lastOldSeq then
    if lastOldSeq ~= nil then
      for _, o in ipairs(dlss) do if old[o.key] ~= nil then setDlssValue(o.key, old[o.key]) end end
    end
    lastOldSeq = old.seq
  end
end

function M.onUpdate(dtReal)
  dtReal = dtReal or 0
  clock = clock + dtReal
  pollTimer = pollTimer + dtReal
  if pollTimer >= 0.15 then
    pollTimer = 0
    local ok, err = pcall(poll)
    if not ok then log('W', TAG, 'poll: ' .. tostring(err)) end
  end
  if open or htmlAlive() then
    pushTimer = pushTimer + dtReal
    if pushTimer >= 0.25 then pushTimer = 0; push() end
  end
  if open and not htmlAlive() and not imguiFailed then
    local ok, err = pcall(drawWindow)
    if not ok then
      imguiFailed = true
      log('E', TAG, 'The built-in Frame Warp window failed (' .. tostring(err) .. '). Add the "Frame Warp" UI app instead.')
    end
  end
end

function M.onSettingsChanged()
  if open or htmlAlive() then push() end
end

function M.onExtensionLoaded()
  local ok = pcall(poll)
  if not ok then hub = nil end
  local old = readJson(OLD_REQUEST_FILE)
  lastOldSeq = old and old.seq or nil
  log('I', TAG, 'Frame Warp panel ' .. VERSION .. ' ready (' .. panelKeyText() .. ' opens it)')
end

return M
