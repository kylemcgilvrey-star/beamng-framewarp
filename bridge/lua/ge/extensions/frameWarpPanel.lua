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
local VERSION = '3.1.3'
local DIR = '/settings/framewarp/'
local STATUS_FILE = DIR .. 'fw_status.json'
local REQUEST_FILE = DIR .. 'fw_request.json'
local OLD_REQUEST_FILE = DIR .. 'dlss_request.json' -- written by the 2.x hub's ReShade panel
local NATIVE_STATUS_FILE = '/settings/beamngNative/status.json'
local PREFS_FILE = DIR .. 'panel.json'          -- the panel's own choices: overlay on/off and corner

-- LOD and detail values (frameWarpLod.lua next to this file); the panel draws its menu.
local lod = nil
local vramGuard   -- defined with the LOD functions
local lastSessionText   -- defined with the Frame Warp tab
local overlayState, overlayStateAt = nil, 0   -- what the overlay shows, rebuilt five times a second
do
  local ok, m = pcall(require, 'ge/extensions/frameWarpLod')
  if ok and type(m) == 'table' then lod = m else log('W', 'FrameWarp', 'LOD settings unavailable: ' .. tostring(m)) end
end

-- ---------------------------------------------------------------------------------------------------------------
-- DLSS 5 options (ZipNativeDLSS). Values and labels match the mod's own graphics options.
-- ---------------------------------------------------------------------------------------------------------------
local dlss = {
  {key = 'BeamNGNativeNR', kind = 'bool', label = 'DLSS 5 neural rendering', default = true},
  {key = 'BeamNGNativeNRStrength', kind = 'float', min = 0, max = 1, step = 0.05, pct = true, label = 'Intensity', default = 1.0,
    parent = 'BeamNGNativeNR', help = 'How strongly DLSS 5 reworks the picture. Lower it if surfaces look too processed.'},
  {key = 'BeamNGNativeNRScale', kind = 'float', min = 0.5, max = 1.0, step = 0.05, pct = true, label = 'Resolution', default = 0.75,
    parent = 'BeamNGNativeNR', applyOnRelease = true, levels = true,
    help = 'The resolution DLSS 5 works at, as a share of your screen. Higher looks sharper and costs more fps.'},
  {key = 'BeamNGNativeNRStyle', kind = 'choice', label = 'Style', default = 0, parent = 'BeamNGNativeNR',
    choices = {{0, 'A'}, {1, 'B'}, {2, 'C'}}},
  {key = 'BeamNGNativeNRModel', kind = 'choice', label = 'Model', default = 2, parent = 'BeamNGNativeNR',
    choices = {{1, 'Full'}, {2, 'Lightweight'}}},
  {key = 'BeamNGNativeNRLibrary', kind = 'choice', label = 'Library', default = 0, parent = 'BeamNGNativeNR',
    choices = {{0, 'New - 310.9.16'}, {1, 'Old - 310.8.0'}}},
  {key = 'BeamNGNativeFG', kind = 'choice', label = 'Frame generation', default = 0,
    help = 'Off applies at once. Turning it on applies the next time you start BeamNG, because turning it on mid-drive made the graphics card reset.',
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
  {key = 'PresentLowLatencyQueue', kind = 'bool', label = 'Priority for Frame Warp on the GPU', default = true,
    showIf = {'PresentMode', 1},
    help = "Asks NVIDIA's driver to run Frame Warp's frames ahead of the game's. Without it, Frame Warp waits behind "
      .. 'the game and misses refreshes, which shows as stutter when you turn the camera.'},
  {key = 'PresentQueuedFrames', kind = 'int', min = 1, max = 3, step = 1, label = 'Queued frames', default = 2, fmt = '%d',
    showIf = {'PresentMode', 1}, help = 'More frames absorb GPU hiccups; each one adds a refresh of delay'},
  {key = 'CleanWarp', kind = 'choice', label = 'Clean warp', default = 1,
    choices = {{0, 'Off'}, {1, 'Auto (default)'}, {2, 'Prefer for small turns'}}},
  {key = 'EdgeBlur', kind = 'float', min = 0, max = 2, step = 0.1, fmt = '%.1f', label = 'Edge fill', default = 1.0,
    help = 'Fills the screen edges a turn uncovers with nearby scenery. Lower it if edges look mushy; 0 leaves them stretched.'},
  {key = 'MaxAngle', kind = 'float', min = 1, max = 45, step = 1, fmt = '%.0f deg', label = 'Largest warp', default = 20.0},
  {key = 'WarpMovementThirdPerson', kind = 'bool', label = 'Warp chase-camera movement', default = false},
  {key = 'ProtectCharacter', kind = 'bool', label = 'Keep the car steady in chase view', default = true},
  {key = 'HudEnable', kind = 'bool', label = 'Keep the HUD still', default = true},
  {key = 'FrameGenerationSupport', kind = 'bool', label = 'Warp generated frames', default = true},
  {key = 'SkipWhenCursorVisible', kind = 'bool', label = 'Pause while the mouse cursor shows', default = false,
    help = 'Off for BeamNG: it shows the mouse cursor while you turn the camera, so this paused Frame Warp every few '
      .. "seconds and made mouse look stutter. Menus still pause it, because the camera doesn't follow the mouse there."},
  {key = 'SkipWhenCameraIgnoresMouse', kind = 'bool', label = "Pause when the camera doesn't follow the mouse", default = true,
    help = 'Keeps Frame Warp from turning the picture in menus. Keep this on while the cursor pause above is off.'},
  {key = 'FollowGameCamera', kind = 'bool', label = 'Follow the game camera (controller and wheel)', default = true,
    help = 'Controller and wheel turns are warped by following the camera BeamNG draws. Keep this on.'},
}
local warpByKey = {}
for _, o in ipairs(warp) do warpByKey[o.key] = o end

-- Optional ray-traced lighting (added by the installer's "Add ray tracing"): NiceGuy Lighting, a screen-space ReShade
-- effect, with Vortigern's motion vectors. The hub turns the two effects on and sets them; it reports them as hub.rt.
local rtOpts = {
  {key = 'RTEnabled', field = 'enabled', kind = 'bool', label = 'Ray-traced lighting', default = false,
    help = 'Traces rays through what is on screen for bounce light and reflections. It starts off each time BeamNG starts, and turns on in three steps over about six seconds.'},
  {key = 'RTMode', field = 'mode', kind = 'choice', label = 'Mode', default = 1, parent = 'RTEnabled',
    choices = {{1, 'Bounce light'}, {0, 'Reflections'}}},
  {key = 'RTQuality', field = 'quality', kind = 'choice', label = 'Quality', default = 1, parent = 'RTEnabled',
    choices = {{0, 'Low'}, {1, 'Medium'}, {2, 'High'}, {3, 'Very high'}, {4, 'Extreme'}},
    help = 'Rays per pixel. Medium costs roughly 10 to 25% of the rendered frame rate; High and up cost a lot more.'},
  {key = 'RTStrength', field = 'strength', kind = 'float', min = 0, max = 3, step = 0.1, fmt = '%.1f', label = 'Strength', default = 1.0,
    parent = 'RTEnabled'},
  {key = 'RTDepthFade', field = 'depthFade', kind = 'float', min = 0, max = 1, step = 0.05, pct = true, label = 'Fade with distance',
    default = 0.8, parent = 'RTEnabled', help = 'Higher fades the effect on distant scenery, which hides problems with fog.'},
  {key = 'RTDebug', field = 'debug', kind = 'bool', label = 'Show only the lighting', default = false, parent = 'RTEnabled',
    help = 'A check view: the picture shows just what the effect adds. Turns itself off when the game restarts.'},
  {key = 'RTDepthReversed', field = 'depthReversed', kind = 'bool', label = 'Depth fix: reversed depth', default = true,
    help = 'Change this if the lighting sits on the wrong things or the sky goes dark. The effects reload for a moment.'},
  {key = 'RTDepthUpsideDown', field = 'depthUpsideDown', kind = 'bool', label = 'Depth fix: upside down', default = false,
    help = 'Turn on if the lighting looks mirrored top to bottom.'},
  {key = 'RTLoadWithGame', field = 'preloadWanted', kind = 'bool', label = 'Load it with the game', default = true,
    help = 'Builds the ray tracing effects while BeamNG starts, so it can run with frame generation on. Applies at the next start. If a start with it doesn\'t get going, it switches itself off.'},
}
local rtByKey = {}
for _, o in ipairs(rtOpts) do rtByKey[o.key] = o end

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
local lodOpen = false        -- LOD menu window shown
local pendingStale = false   -- a frame generation change from the last run that didn't get written
local lastLodSeq = nil
local htmlAliveAt = -10      -- last heartbeat from the HTML app
local pollTimer, pushTimer = 0, 0
local lastOldSeq = nil
local imguiFailed = false
local message, messageAt = nil, 0

local clock = 0             -- seconds since load, from onUpdate's real frame time
local function now() return clock end
local localFps = nil         -- BeamNG's own frame rate, counted here, for when no hub reports one (Vulkan)
local fpsFrames, fpsTime = 0, 0
-- Frame pacing of the rendered frames: the last few seconds of frame times, summed up once a second as the
-- 1% low (the average frame rate of the slowest 1% of frames) and a count of hitches (frames over 2.5x the median).
local PACE_N = 600
local paceBuf, paceHead, paceCount, paceTimer = {}, 0, 0, 0
local pacing = nil            -- {low1 = fps, hitches = n, median = ms}
local function addFrameTime(dt)
  if not dt or dt <= 0 or dt > 0.5 then return end           -- loading screens and pauses are not frames to judge
  paceHead = paceHead % PACE_N + 1
  paceBuf[paceHead] = dt
  if paceCount < PACE_N then paceCount = paceCount + 1 end
end
local function updatePacing(dt)
  paceTimer = paceTimer + (dt or 0)
  if paceTimer < 1 then return end
  paceTimer = 0
  if paceCount < 60 then pacing = nil return end
  local sorted = {}
  for i = 1, paceCount do sorted[i] = paceBuf[i] end
  table.sort(sorted)
  local median = sorted[math.floor(paceCount / 2) + 1]
  local n1, slow = math.max(1, math.floor(paceCount * 0.01)), 0
  for i = paceCount - n1 + 1, paceCount do slow = slow + sorted[i] end
  local hitches = 0
  for i = paceCount, 1, -1 do
    if sorted[i] > median * 2.5 and sorted[i] > 0.025 then hitches = hitches + 1 else break end
  end
  pacing = {low1 = math.floor(n1 / slow + 0.5), hitches = hitches, median = median * 1000}
end
local renderer = nil         -- 'vulkan' or 'dx12' when the game tells us; nil when it doesn't
local splitOn = false        -- split screen running (several players)
local lastSession = nil      -- what was running when BeamNG last stopped without closing normally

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

-- Names for the resolution slider, so 0.75 reads as something.
local function resolutionName(v)
  v = tonumber(v) or 0
  if v >= 0.97 then return 'Native' end
  if v >= 0.74 then return 'Quality' end
  if v >= 0.6 then return 'Balanced' end
  return 'Performance'
end
M.resolutionName = resolutionName

-- ---------------------------------------------------------------------------------------------------------------
-- Panel preferences (kept in /settings/framewarp/panel.json)
-- ---------------------------------------------------------------------------------------------------------------
local prefs = {overlay = true, corner = 'topright', pendingFg = nil, matchCap = true, capBase = nil,
  splitPause = true, splitPaused = false, overlayStyle = 'full'}
local STYLES = {{'full', 'Full'}, {'compact', 'Compact'}}
local CORNERS = {{'topleft', 'Top left'}, {'topright', 'Top right'}, {'bottomleft', 'Bottom left'}, {'bottomright', 'Bottom right'}}

local function loadPrefs()
  if not FS:fileExists(PREFS_FILE) then return end
  local text = readFile(PREFS_FILE)
  local ok, data = pcall(jsonDecode, text or '')
  if not ok or type(data) ~= 'table' then return end
  if type(data.overlay) == 'boolean' then prefs.overlay = data.overlay end
  for _, c in ipairs(CORNERS) do if data.corner == c[1] then prefs.corner = c[1] end end
  for _, c in ipairs(STYLES) do if data.overlayStyle == c[1] then prefs.overlayStyle = c[1] end end
  if tonumber(data.pendingFg) then prefs.pendingFg = math.floor(tonumber(data.pendingFg)) end
  if type(data.matchCap) == 'boolean' then prefs.matchCap = data.matchCap end
  if type(data.splitPause) == 'boolean' then prefs.splitPause = data.splitPause end
  prefs.splitPaused = data.splitPaused == true
  if type(data.capBase) == 'table' then
    prefs.capBase = {enabled = data.capBase.enabled == true, value = tonumber(data.capBase.value)}
  end
end

local function savePrefs()
  pcall(jsonWriteFile, PREFS_FILE, {overlay = prefs.overlay, corner = prefs.corner, pendingFg = prefs.pendingFg,
    matchCap = prefs.matchCap, capBase = prefs.capBase, splitPause = prefs.splitPause, splitPaused = prefs.splitPaused,
    overlayStyle = prefs.overlayStyle}, true)
end

-- ---------------------------------------------------------------------------------------------------------------
-- Frame cap matched to the display. With frame generation on, every rendered frame becomes 2 to 6 pictures; once
-- rendered fps x multiplier passes the refresh rate, the extra pictures are never shown but the GPU still makes them.
-- Capping the rendered rate just under refresh / multiplier keeps the GPU from running flat out for nothing, which
-- lowers load, heat and power spikes. Uses BeamNG's own frame limiter and puts the player's limiter back when frame
-- generation stops or this is turned off.
-- ---------------------------------------------------------------------------------------------------------------
local CAP_ON, CAP_VALUE = 'FPSLimiterEnabled', 'FPSLimiter'
local capTimer, capInfo = 99, {}

local function getSetting(key)
  local ok, v = pcall(function() return settings.getValue(key) end)
  if ok then return v end
end

local function setSetting(key, v)
  return pcall(function() settings.setValue(key, v) end)
end

local function restoreCap()
  if not prefs.capBase then return end
  local b = prefs.capBase
  prefs.capBase = nil
  savePrefs()
  if b.value then setSetting(CAP_VALUE, b.value) end
  setSetting(CAP_ON, b.enabled == true)
  log('I', TAG, 'Frame limit put back to ' .. tostring(b.enabled and b.value or 'off'))
end

-- Reflex2Warp's own advice: cap the game so rendered fps x multiplier matches the refresh rate (40 x 6 at 240 Hz). Uncapped,
-- the GPU stays fully busy, Frame Warp's presenter misses refreshes and turning the camera stutters. 3.1.0 and earlier
-- left the game uncapped whenever that cap was under 60, which is exactly the low-fps case that stutters most.
local MIN_CAP_FPS = 30
local function updateCap(dt)
  capTimer = capTimer + (dt or 0)
  if capTimer < 2 then return end
  capTimer = 0
  local hz = hub and tonumber(hub.refreshHz)
  local active = native and tonumber(native.activeMultiplier)
  local mode = tonumber(settings.getValue('BeamNGNativeFGMode')) or 0
  local picked = tonumber(settings.getValue('BeamNGNativeFG')) or 0
  local supported = tonumber(getSetting(CAP_VALUE)) ~= nil
  local target, why
  -- Only a fixed multiplier can be matched to the display. In Dynamic and Auto, DLSS picks the multiplier from
  -- the rendered frame rate: a cap would push it up, the cap would follow it down, and it would end up stuck at
  -- the highest multiplier with very few rendered frames (that was 3.0.4 to 3.0.6).
  if active and active > 1 and mode ~= 0 then why = 'dynamic'
  elseif hz and hz > 0 and active and active > 1 and picked > 1 then
    target = math.floor(hz * 0.97 / picked)
    -- Under 30 the cap would cost more in reaction time than it gains in smoothness.
    if target < MIN_CAP_FPS then target, why = nil, 'low' end
  end
  capInfo = {refresh = hz, mult = picked > 1 and math.floor(picked + 0.5) or (active and math.floor(active + 0.5)),
    target = target, supported = supported, on = prefs.matchCap, why = why}
  if not supported then return end
  if prefs.matchCap and target then
    if not prefs.capBase then
      prefs.capBase = {enabled = getSetting(CAP_ON) == true, value = tonumber(getSetting(CAP_VALUE))}
      savePrefs()
    end
    -- never raise a lower limit the player set themselves
    local b = prefs.capBase
    if b.enabled and b.value and b.value > 0 and b.value < target then target = b.value end
    capInfo.target = target
    if getSetting(CAP_ON) ~= true then setSetting(CAP_ON, true) end
    if tonumber(getSetting(CAP_VALUE)) ~= target then setSetting(CAP_VALUE, target) end
    capInfo.applied = true
  else
    restoreCap()
  end
end

function M.setMatchCap(v)
  prefs.matchCap = v and true or false
  savePrefs()
  capTimer = 99
  updateCap(0)
  say(prefs.matchCap and 'Frame rate matched to your display' or 'Frame limit back to your own setting')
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

-- Ray tracing gate (see M.setRt). 3.1 takes ray tracing out for now: every way of loading it crashed with DLSS frame
-- generation on the owner's PC. The code stays for a later version; the tab is hidden and turning it on is refused.
local RT_AVAILABLE = false
M._setRtAvailable = function(v) RT_AVAILABLE = v and true or false end
-- Frame generation as the game is running now (a change made in the panel applies at the next start).
local function rtNeedsFgOff()
  if not dlssInstalled() then return false end
  if hub and hub.rt and hub.rt.preload == true then return false end  -- loaded with the game: no mid-game reload
  local ok, v = pcall(function() return settings.getValue('BeamNGNativeFG') end)
  return ok and (tonumber(v) or 1) > 1
end
local inLevel = false
local rtRetryOk = false
local RT_GUARD = '/settings/framewarp/rt_guard.txt'
local function rtCrashInfo()
  local r = hub and hub.rt
  if not r or type(r.crash) ~= 'string' or r.crash == '' then return nil end
  return {step = r.crash, fault = type(r.fault) == 'string' and r.fault ~= '' and r.fault or nil, count = tonumber(r.crashes) or 1}
end
local function sendRequest()
  local set, any = {}, false
  for k, p in pairs(pending) do set[k] = p.value; any = true end
  if not any then return end
  seq = (seq or (os.time() % 100000) * 1000) + 1
  jsonWriteFile(REQUEST_FILE, {seq = seq, set = set}, false)
end

local function rtValue(o)
  local p = pending[o.key]
  if p then return p.value end
  local r = hub and hub.rt
  local v = r and r[o.field]
  if v == nil then return o.default end
  if o.kind == 'bool' then return v == true or v == 1 end
  return tonumber(v) or o.default
end

local function setWarpValue(key, value)
  local o = warpByKey[key] or rtByKey[key]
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
  local r = hub and hub.rt or {}
  for k, p in pairs(pending) do
    local v = s[k]
    if rtByKey[k] then v = r[rtByKey[k].field] end
    local same = (type(p.value) == 'boolean' and v == p.value) or
                 (type(p.value) == 'number' and tonumber(v) and math.abs(tonumber(v) - p.value) < 1e-4)
    -- Ray tracing that switched itself off stays off: don't send the old "on" again with the next change.
    local failedOff = k == 'RTEnabled' and p.value == true and r.enabled == false and type(r.failed) == 'string' and r.failed ~= ''
      and now() - p.at > 1
    if same or failedOff or now() - p.at > 3 then pending[k] = nil end
  end
end

-- ---------------------------------------------------------------------------------------------------------------
-- State for the UI
-- ---------------------------------------------------------------------------------------------------------------
local function keyName(vk)
  vk = tonumber(vk) or 0
  -- Reflex2Warp's own key picker can save modifier keys in the bits above the key code (for example 376 = F9).
  if vk > 0xFF then return keyName(vk % 256) .. ' (with modifier keys)' end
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

local function lodKeyText()
  local text = keyName(hub and hub.lodKey or 0x72)
  if hub and hub.lodShift then text = 'Shift+' .. text end
  if not hub or hub.lodCtrl ~= false then text = 'Ctrl+' .. text end
  return text
end

-- What the performance overlay shows. Frame rates come from ZipNativeDLSS when it reports them (it knows the
-- rendered and generated frame rates), otherwise from the hub, which counts the frames ReShade presents.
local function perf(st)
  local h, n = st.hub, st.native
  local p = {}
  local enabled = st.warp.values.Enabled == true
  if prefs.splitPaused and splitOn then
    p.warp, p.warpTone = 'Paused (split screen)', 'off'
  elseif renderer == 'vulkan' then
    p.warp, p.warpTone = 'Needs DirectX 12', 'warn'
    p.warpHint = 'BeamNG is running with Vulkan. Frame Warp and DLSS 5 only work with DirectX 12: pick '
      .. 'Launch (DirectX 12) in the BeamNG launcher. The LOD menu, the frame cap hint and this overlay still work.'
  elseif not h.running then
    p.warp, p.warpTone = 'Not running', 'warn'
    if now() > 20 then
      p.warpHint = 'The Frame Warp add-on is not running. If you started BeamNG with Vulkan, Frame Warp and DLSS 5 '
        .. 'need Launch (DirectX 12) instead. Otherwise run the installer again.'
    end
  elseif not h.reflex2warp then
    p.warp, p.warpTone = 'Not loaded', 'warn'
    p.warpHint = 'The Reflex2Warp add-on is not loaded. Run the Frame Warp installer again.'
  elseif not h.runtimeLoaded then
    p.warp, p.warpTone = 'Not loaded', 'warn'
    if not h.runtime then
      p.warpHint = "NVIDIA's Frame Warp file (nvngx_latewarp.dll) is missing. Run the Frame Warp installer again."
    elseif h.runtimeNextToDlss == true then
      p.warpHint = "NVIDIA's Frame Warp file is in place. Restart BeamNG so DLSS picks it up."
    else
      p.warp = 'Needs fix'
      p.warpHint = "NVIDIA's Frame Warp file has to sit next to DLSS 5's own DLSS files. Run the latest installer again, "
        .. 'then restart BeamNG.'
    end
  elseif enabled then p.warp, p.warpTone = 'On', 'on'
  else p.warp, p.warpTone = 'Off', 'off' end
  p.warpOn = p.warpTone == 'on'

  local mult = n and tonumber(n.multiplier) or nil
  local fgSetting = st.dlss.installed and tonumber(st.dlss.values.BeamNGNativeFG) or 0
  p.fgOn = mult ~= nil and mult > 1
  local fgMode = st.dlss.installed and tonumber(st.dlss.values.BeamNGNativeFGMode) or 0
  p.fgMode = (fgMode == 1 and 'Dynamic') or (fgMode == 2 and 'Auto') or 'Fixed'
  p.fgSet = fgSetting and fgSetting > 1 and math.floor(fgSetting + 0.5) or nil
  if p.fgOn then
    p.fgMult = math.floor(mult + 0.5)
    p.fg = string.format('%dx', p.fgMult)
    -- Say what runs and how it was picked, so a multiplier that moves on its own or doesn't follow the panel is clear.
    if fgMode ~= 0 then
      p.fgDetail = string.format('%s, up to %dx', p.fgMode, p.fgSet or p.fgMult)
    elseif p.fgSet and p.fgSet ~= p.fgMult then
      p.fgDetail = string.format('picked %dx', p.fgSet)
      p.fgMismatch = true
    else
      p.fgDetail = 'Fixed'
    end
  elseif fgSetting and fgSetting > 1 then p.fg = 'Waiting'   -- picked, but not running (e.g. DLSS not selected)
  else p.fg = 'Off' end

  local out = n and tonumber(n.outputFps) or h.presentFps or localFps
  local base = n and tonumber(n.renderFps) or nil
  if not base and out then base = (p.fgOn and mult) and out / mult or out end
  p.baseFps = base and math.floor(base + 0.5) or nil
  p.outFps = out and math.floor(out + 0.5) or nil
  p.baseMs = p.baseFps and p.baseFps > 0 and (1000 / base) or nil
  p.outMs = p.outFps and p.outFps > 0 and (1000 / out) or nil
  -- Video memory BeamNG uses on the NVIDIA card, against what Windows lets it use. Near the budget the driver
  -- starts moving memory out, which stutters and can end in the GPU being reset.
  local used, budget = tonumber(h.vramUsedMB), tonumber(h.vramBudgetMB)
  if used and budget and budget > 0 then
    p.vram = string.format('%.1f / %.1f GB', used / 1024, budget / 1024)
    p.vramPct = math.floor(used * 100 / budget + 0.5)
    p.vramTone = p.vramPct >= 95 and 'bad' or (p.vramPct >= 85 and 'warn' or 'on')
  end
  -- Frame generation and Frame Warp both make up frames from the rendered ones: with few rendered frames the
  -- made-up ones show it, most of all at the screen edges a turn uncovers.
  p.exclusiveFs = h.exclusiveFullscreen == true
  if p.exclusiveFs and p.warpOn and tonumber(st.warp.values.PresentMode) ~= 0 then
    p.smearHint = 'BeamNG is in exclusive fullscreen. Frame Warp draws on top of the game and stutters there: set '
      .. 'Display mode to Borderless in Options > Graphics.'
  elseif p.fgOn and p.baseFps and p.baseFps < 50 then
    p.baseLow = true
    p.smearHint = string.format('Only %d rendered fps with %s frame generation: edges smear and the car reacts late. '
      .. '"Clean up edges" sets frame generation to 2x Fixed and Frame Warp to its calmest settings.', p.baseFps, p.fg)
  elseif p.warpOn and p.baseFps and p.baseFps < 45 then
    p.smearHint = string.format('Only %d rendered fps: Frame Warp turns the picture further between frames, so the '
      .. 'edges it uncovers smear. Lower the DLSS 5 resolution or the LOD settings for more fps, or Edge fill for '
      .. 'less blur.', p.baseFps)
  elseif p.fgMismatch then
    p.smearHint = string.format('Frame generation runs at %s, not the %dx you picked. Restart BeamNG if it stays that way.',
      p.fg, p.fgSet)
  end
  if pacing then
    p.low1Fps = pacing.low1
    p.hitches = pacing.hitches
    -- Smooth when the slowest frames still run at most half again as long as a typical one.
    p.paceTone = (pacing.low1 * 1.5 >= 1000 / pacing.median) and 'on' or 'warn'
  end
  p.dlss5 = st.dlss.installed and (n and n.nrActive and 'On' or (st.dlss.values.BeamNGNativeNR and 'Waiting' or 'Off')) or nil
  return p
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
      runtimeNextToDlss = hub and hub.latewarpNextToDlss,   -- nil with a hub older than 3.0.3
      vramUsedMB = hub and tonumber(hub.vramUsedMB),         -- nil with a hub older than 3.0.4
      vramBudgetMB = hub and tonumber(hub.vramBudgetMB),
      exclusiveFullscreen = fresh and hub and hub.exclusiveFullscreen == true or nil,  -- hub 3.1.1 and later
      lodKey = hub and lodKeyText() or 'Ctrl+F3',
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
    rt = {
      installed = fresh and hub.rt ~= nil and hub.rt.installed == true,
      known = fresh and hub.rt ~= nil,        -- false with a hub older than 3.0.9
      found = fresh and hub.rt ~= nil and hub.rt.found == true,
      on = fresh and hub.rt ~= nil and hub.rt.on == true,
      note = hub and hub.rt and hub.rt.note or nil,
      crash = fresh and hub.rt ~= nil and type(hub.rt.crash) == 'string' and hub.rt.crash ~= '' and hub.rt.crash or nil,
      fault = fresh and hub.rt ~= nil and type(hub.rt.fault) == 'string' and hub.rt.fault ~= '' and hub.rt.fault or nil,
      crashes = fresh and hub.rt ~= nil and tonumber(hub.rt.crashes) or 0,
      inLevel = inLevel,
      needsFgOff = rtNeedsFgOff(),
      preload = fresh and hub.rt ~= nil and hub.rt.preload == true,
      preloadFailed = fresh and hub.rt ~= nil and hub.rt.preloadFailed == true,
      failed = fresh and hub.rt ~= nil and type(hub.rt.failed) == 'string' and hub.rt.failed ~= '' and hub.rt.failed or nil,
      needsRetry = rtCrashInfo() ~= nil and not rtRetryOk,
      values = {},
    },
    native = native and {
      renderFps = tonumber(native.renderFps), outputFps = tonumber(native.outputFps),
      multiplier = tonumber(native.activeMultiplier), nrActive = native.nrActive == true,
    } or nil,
    rtAvailable = RT_AVAILABLE,
    options = {dlss = dlss, warp = warp, rt = rtOpts, presets = presets, corners = CORNERS, overlayStyles = STYLES,
      lod = lod and lod.options() or {}, lodPresets = lod and lod.presets() or {}},
    prefs = {overlay = prefs.overlay, corner = prefs.corner, overlayStyle = prefs.overlayStyle, matchCap = prefs.matchCap, splitPause = prefs.splitPause},
    cap = capInfo,
    renderer = renderer,
    split = {on = splitOn, paused = prefs.splitPaused and splitOn, pause = prefs.splitPause},
    lastSession = lastSession,
    pendingFg = prefs.pendingFg,
    pendingStale = pendingStale,
    lod = lod and lod.state() or {enabled = false, values = {}, available = false},
    lodOpen = lodOpen,
  }
  for _, o in ipairs(dlss) do st.dlss.values[o.key] = dlssValue(o) end
  for _, o in ipairs(warp) do st.warp.values[o.key] = warpValue(o) end
  for _, o in ipairs(rtOpts) do st.rt.values[o.key] = rtValue(o) end
  st.perf = perf(st)
  return st
end

-- The windows draw every frame; building the whole state ten times a second is enough for them.
local frameStateCache, frameStateAt = nil, -1
local function frameState()
  local t = now()
  if not frameStateCache or t - frameStateAt >= 0.1 or t < frameStateAt then frameStateCache, frameStateAt = state(), t end
  return frameStateCache
end

local function push()
  frameStateCache = nil
  guihooks.trigger('FrameWarpState', state())
end

-- ---------------------------------------------------------------------------------------------------------------
-- Public functions (called by the UI app through bngApi.engineLua)
-- ---------------------------------------------------------------------------------------------------------------
function M.requestState() push() end

-- Turning DLSS frame generation back on while driving hung the GPU (the driver reset it and BeamNG stopped:
-- "The GPU stopped responding" in d3d12GpuCrashBreadcrumbs.cpp). Turning it off live worked. So off applies at once,
-- on is kept and written when the game closes, to take effect at the next start; multiplier changes stay live.
local function fgIsOn(v) v = tonumber(v) or 1 return v > 1 end

local function deferFg(value)
  value = math.floor((tonumber(value) or 1) + 0.5)
  local cur = settings.getValue('BeamNGNativeFG')
  if not fgIsOn(cur) == not fgIsOn(value) then return false end   -- not an on/off change
  -- Turning it off works while you play. Turning it back on live made the graphics card reset (3.0.2), so that waits
  -- for the next start.
  if fgIsOn(cur) and not fgIsOn(value) then
    if prefs.pendingFg ~= nil then prefs.pendingFg = nil; savePrefs() end
    return false
  end
  if prefs.pendingFg ~= nil and fgIsOn(prefs.pendingFg) == fgIsOn(value) then
    prefs.pendingFg = value
  elseif prefs.pendingFg ~= nil then
    prefs.pendingFg = nil                                          -- picked back what is running now
    savePrefs()
    say('Frame generation stays ' .. (fgIsOn(cur) and 'on' or 'off'))
    return true
  else
    prefs.pendingFg = value
  end
  savePrefs()
  say('Saved: frame generation turns ' .. (fgIsOn(value) and ('on (' .. value .. 'x)') or 'off')
    .. ' the next time you start BeamNG')
  return true
end

local function applyPendingFg(reason)
  if prefs.pendingFg == nil then return end
  local v = prefs.pendingFg
  prefs.pendingFg = nil
  savePrefs()
  local ok = pcall(function() settings.setValue('BeamNGNativeFG', v) end)
  log('I', TAG, 'Frame generation set to ' .. tostring(v) .. ' (' .. reason .. ')' .. (ok and '' or ' failed'))
end
M._applyPendingFg = applyPendingFg

function M.setDlss(key, value)
  if key == 'BeamNGNativeFG' and dlssInstalled() and validDlss(dlssByKey.BeamNGNativeFG, value and math.floor((tonumber(value) or -1) + 0.5)) and deferFg(value) then
    push()
    return
  end
  if key == 'BeamNGNativeFG' and prefs.pendingFg ~= nil then prefs.pendingFg = nil; savePrefs() end
  local wasOn = key == 'BeamNGNativeFG' and fgIsOn(settings.getValue('BeamNGNativeFG'))
  if not setDlssValue(key, value) then log('W', TAG, 'Ignored DLSS 5 value for ' .. tostring(key))
  elseif wasOn and not fgIsOn(settings.getValue('BeamNGNativeFG')) then
    say('Frame generation is off now. Turning it back on applies the next time you start BeamNG')
  end
  push()
end

function M.setWarp(key, value)
  if not setWarpValue(key, value) then log('W', TAG, 'Ignored Frame Warp value for ' .. tostring(key)) end
  push()
end

-- Ray tracing is turned on only in a loaded map (menus have no depth for it to trace), and after a crash only once the
-- player has chosen to try again.
local function rtBlockedReason(turningOn)
  if not turningOn then return nil end
  if not RT_AVAILABLE then return 'Ray tracing is out in this version' end
  if not inLevel then return 'Load a map first: ray tracing can only be turned on while you drive' end
  if rtNeedsFgOff() then
    return 'With frame generation on, ray tracing has to load with the game. Turn on "Load it with the game" and '
      .. 'restart BeamNG, or turn frame generation off in the DLSS 5 tab (that applies at once)'
  end
  if rtCrashInfo() and not rtRetryOk then return 'Ray tracing closed the game last time. Press "Try again at Low quality" first' end
  return nil
end
M._setInLevel = function(v) inLevel = v and true or false end

function M.setRt(key, value)
  if key == 'RTEnabled' then
    local why = rtBlockedReason(value == true or value == 1 or value == 'true')
    if why then say(why); push(); return end
  end
  if not rtByKey[key] or not setWarpValue(key, value) then log('W', TAG, 'Ignored ray tracing value for ' .. tostring(key)) end
  push()
end

function M.retryRt()
  rtRetryOk = true
  say('Ray tracing will turn on in steps at Low quality')
  push()
end

local function rtSwitchOffForMenu()
  if pending.RTEnabled and pending.RTEnabled.value == true or (hub and hub.rt and hub.rt.enabled == true) then
    pending.RTEnabled = {value = false, at = now()}
    sendRequest()
    log('I', TAG, 'Ray tracing switched off: the map was closed')
  end
end

function M.resetRt()
  for _, o in ipairs(rtOpts) do
    if o.key ~= 'RTEnabled' and o.key ~= 'RTLoadWithGame' then pending[o.key] = {value = o.default, at = now()} end
  end
  sendRequest()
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
          if not (k == 'BeamNGNativeFG' and deferFg(v)) then setDlssValue(k, v) end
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

function M.setOverlay(v)
  prefs.overlay = v and true or false
  savePrefs()
  push()
end

function M.toggleOverlay() M.setOverlay(not prefs.overlay) end

function M.setOverlayStyle(v)
  for _, x in ipairs(STYLES) do if x[1] == v then prefs.overlayStyle = v end end
  overlayState = nil
  savePrefs()
  push()
end

function M.setOverlayCorner(c)
  for _, x in ipairs(CORNERS) do if x[1] == c then prefs.corner = c end end
  savePrefs()
  push()
end

-- LOD menu
function M.lodSet(key, v)
  if lod then lod.set(key, v) end
  push()
end
-- Video memory guard: when BeamNG stays at 95% or more of what Windows lets it use for 10 seconds, raised LOD
-- values are the one thing this mod adds to memory use, so they go back to the game's own, once per session.
local vramHigh, vramGuardDone = 0, false
vramGuard = function(dt)
  local used, budget = hub and tonumber(hub.vramUsedMB), hub and tonumber(hub.vramBudgetMB)
  if not used or not budget or budget <= 0 or used / budget < 0.95 then vramHigh = 0 return end
  vramHigh = vramHigh + (dt or 0)
  if vramHigh < 10 or vramGuardDone then return end
  vramGuardDone = true
  local st = lod and lod.state()
  if st and st.enabled then
    lod.setEnabled(false)
    say('Video memory is almost full, so the LOD menu went back to the game\'s own values')
  else
    say('Video memory is almost full. Lower DLSS 5 Resolution or the texture quality to avoid stutters and crashes')
  end
  log('W', TAG, string.format('Video memory high: %d of %d MB', used, budget))
end

-- ---------------------------------------------------------------------------------------------------------------
-- Renderer. BeamNG doesn't document how a mod can tell Vulkan from DirectX 12, so this asks in a few ways the engine
-- may answer and stays nil when none does. The hub only runs with DirectX 12, so its absence is the other clue.
-- ---------------------------------------------------------------------------------------------------------------
local function detectRenderer()
  local function classify(v)
    v = type(v) == 'string' and v:lower() or nil
    if not v then return nil end
    if v:find('vulkan', 1, true) or v == 'vk' or v:find('%-gfx%s+vk') then return 'vulkan' end
    if v:find('d3d12', 1, true) or v:find('dx12', 1, true) or v:find('direct3d 12', 1, true) or v:find('%-gfx%s+d3d12') then return 'dx12' end
  end
  local probes = {
    function() return type(cmdArgs) == 'table' and table.concat(cmdArgs, ' ') or cmdArgs end,
    function() return Engine and Engine.getCommandLine and Engine.getCommandLine() end,
    function() return Engine and Engine.Render and Engine.Render.getAdapterType and Engine.Render.getAdapterType() end,
    function() return Engine and Engine.Render and Engine.Render.getRendererName and Engine.Render.getRendererName() end,
    function() return settings.getValue('GraphicDisplayDriver') end,
  }
  for _, f in ipairs(probes) do
    local ok, v = pcall(f)
    local r = ok and classify(v) or nil
    if r then return r end
  end
end

-- ---------------------------------------------------------------------------------------------------------------
-- Split screen (BeamNG 0.40). Frame Warp turns the whole picture with one camera, and split screen draws one camera
-- per player, so warping would turn every player's view with player 1's camera. While split screen runs, Frame Warp
-- pauses by itself; DLSS 5 and frame generation keep running. It comes back when split screen ends.
-- ---------------------------------------------------------------------------------------------------------------
local SPLIT_EXTENSIONS = {'core_splitScreen', 'gameplay_splitScreen', 'core_splitscreen', 'gameplay_splitscreen'}
local function splitActive()
  local players = 0
  pcall(function()
    for i = 0, 7 do if be:getPlayerVehicle(i) then players = players + 1 end end
  end)
  if players > 1 then return true end
  local ok, yes = pcall(function()
    for _, name in ipairs(SPLIT_EXTENSIONS) do
      local e = rawget(_G, name) or (extensions and extensions[name])
      if type(e) == 'table' then
        for _, fn in ipairs({'isActive', 'isEnabled', 'isRunning', 'getPlayerCount'}) do
          if type(e[fn]) == 'function' then
            local v = e[fn]()
            if v == true or (type(v) == 'number' and v > 1) then return true end
          end
        end
      end
    end
    return false
  end)
  return ok and yes or false
end

local splitTimer = 0
local function updateSplit(dt)
  splitTimer = splitTimer + (dt or 0)
  if splitTimer < 1 then return end
  splitTimer = 0
  local on = splitActive()
  if on and not splitOn then
    splitOn = true
    log('I', TAG, 'Split screen started')
    if prefs.splitPause and hubFresh() and warpValue(warpByKey.Enabled) == true then
      setWarpValue('Enabled', false)
      prefs.splitPaused = true
      savePrefs()
      say('Split screen: Frame Warp paused. DLSS 5 and frame generation keep running.')
    end
  elseif not on and splitOn then
    splitOn = false
    log('I', TAG, 'Split screen ended')
  end
  -- back from split screen (also after a restart in the middle of it): turn Frame Warp on again
  if not splitOn and prefs.splitPaused and hubFresh() then
    prefs.splitPaused = false
    savePrefs()
    if warpValue(warpByKey.Enabled) ~= true then
      setWarpValue('Enabled', true)
      say('Split screen ended: Frame Warp is back on')
    end
  end
end

function M.setSplitPause(v)
  prefs.splitPause = v and true or false
  if not prefs.splitPause and prefs.splitPaused then
    prefs.splitPaused = false
    if hubFresh() then setWarpValue('Enabled', true) end
  end
  savePrefs()
  splitTimer = 99
  push()
end

-- ---------------------------------------------------------------------------------------------------------------
-- Last session. Every few seconds the panel notes what is running; a clean exit marks it closed. If BeamNG stops
-- without that (a crash, the GPU being reset), the next start shows what was running, to help find the cause.
-- ---------------------------------------------------------------------------------------------------------------
local SESSION_FILE = DIR .. 'session.json'
local sessionTimer, vramPeak = 0, 0
local function sessionNow(running)
  local st = state()
  local p = st.perf or {}
  local mult = native and tonumber(native.activeMultiplier)
  return {
    running = running, time = os.time(), version = VERSION,
    fg = p.fg, warp = p.warp, dlss5 = p.dlss5, baseFps = p.baseFps, outFps = p.outFps,
    vramPeakMB = vramPeak > 0 and vramPeak or nil, vramBudgetMB = hub and tonumber(hub.vramBudgetMB) or nil,
    multiplier = mult, lod = st.lod and st.lod.enabled or false, cap = capInfo and capInfo.applied and capInfo.target or nil,
    split = splitOn, renderer = renderer,
  }
end

local function updateSession(dt)
  local used = hub and tonumber(hub.vramUsedMB)
  if used and used > vramPeak then vramPeak = used end
  sessionTimer = sessionTimer + (dt or 0)
  if sessionTimer < 5 then return end
  sessionTimer = 0
  pcall(jsonWriteFile, SESSION_FILE, sessionNow(true), true)
end

local function closeSession()
  pcall(function() jsonWriteFile(SESSION_FILE, sessionNow(false), true) end)
end

local function loadLastSession()
  local s = readJson(SESSION_FILE)
  if type(s) == 'table' and s.running == true and math.abs(os.time() - (tonumber(s.time) or 0)) < 3 * 86400 then
    lastSession = s
    log('W', TAG, 'BeamNG did not close normally last time. It was running: ' .. tostring(jsonEncode and jsonEncode(s) or ''))
  end
end

-- Smeary edges: more rendered frames and smaller warps. Frame generation 2x Fixed (a live change while it is on),
-- Frame Warp aiming along the game's own timeline (Latency reduction 0) with a lighter edge fill.
function M.cleanUpEdges()
  local done = {}
  if tonumber(settings.getValue('BeamNGNativeFGMode')) ~= 0 then
    setDlssValue('BeamNGNativeFGMode', 0)
    done[#done + 1] = 'frame generation Fixed'
  end
  local fg = tonumber(settings.getValue('BeamNGNativeFG')) or 0
  if fg > 2 then
    M.setDlss('BeamNGNativeFG', 2)
    done[#done + 1] = 'frame generation 2x'
  end
  if hubFresh() then
    if (tonumber(warpValue(warpByKey.LatencyReduction)) or 0) > 0 then
      setWarpValue('LatencyReduction', 0)
      done[#done + 1] = 'Latency reduction 0'
    end
    if (tonumber(warpValue(warpByKey.EdgeBlur)) or 0) > 0.6 then
      setWarpValue('EdgeBlur', 0.5)
      done[#done + 1] = 'Edge fill 0.5'
    end
    if tonumber(warpValue(warpByKey.CleanWarp)) == 2 then
      setWarpValue('CleanWarp', 1)
      done[#done + 1] = 'Clean warp Auto'
    end
  end
  capTimer = 99
  say(#done > 0 and ('Cleaner edges: ' .. table.concat(done, ', ')) or 'Already on the cleanest settings')
  push()
end

-- After a crash: the settings least likely to load the GPU, kept until the player changes them.
function M.useSaferSettings()
  local done = {}
  local fg = tonumber(settings.getValue('BeamNGNativeFG')) or 0
  if fg > 2 then
    M.setDlss('BeamNGNativeFG', 2)
    done[#done + 1] = 'frame generation 2x'
  end
  if hubFresh() and warpValue(warpByKey.Enabled) == true then
    setWarpValue('Enabled', false)
    done[#done + 1] = 'Frame Warp off (F4 turns it back on)'
  end
  if lod and lod.state and lod.state().enabled then
    pcall(lod.setEnabled, false)
    done[#done + 1] = 'LOD menu back to game values'
  end
  if not prefs.matchCap then
    M.setMatchCap(true)
    done[#done + 1] = 'frame rate matched to your display'
  end
  M.dismissLastSession()
  say(#done > 0 and ('Safer settings: ' .. table.concat(done, ', ')) or 'Your settings are already the safer ones')
  push()
end

function M.dismissLastSession()
  lastSession = nil
  push()
end

function M.lodEnable(v)
  if lod then lod.setEnabled(v) end
  push()
end
function M.lodPreset(id)
  if lod then lod.applyPreset(id) end
  push()
end
function M.setLodOpen(v)
  lodOpen = v and true or false
  push()
end
function M.toggleLod() M.setLodOpen(not lodOpen) end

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
local drawLod   -- defined below, used by the panel's LOD tab and the LOD window
local GREEN = {0.463, 0.725, 0.0, 1}
local GREEN_HI = {0.62, 0.86, 0.18, 1}
local GREEN_DIM = {0.30, 0.47, 0.0, 1}
local ORANGE = {1.0, 0.62, 0.2, 1}
local GREY = {0.55, 0.57, 0.6, 1}
local WHITE = {0.95, 0.95, 0.96, 1}
local LABEL = {0.66, 0.68, 0.72, 1}   -- labels (BeamNG's own "disabled" text colour is red, so it is not used)
local HELP = {0.50, 0.52, 0.56, 1}    -- help lines under options
local pushedColors, pushedVars = 0, 0
local ui = nil   -- the ImGui calls used here, with plain fallbacks for any this BeamNG version lacks
local ptrs = {}  -- ImGui value boxes, one per option
local drag = {}  -- slider values being dragged: key -> {value, sentAt}

local function makeUi()
  local u = {}
  local function v4(c) return im.ImVec4(c[1], c[2], c[3], c[4]) end
  u.v4 = v4
  u.text = function(t) im.Text(t) end
  u.wrapped = im.TextWrapped and function(t) im.TextWrapped(t) end or u.text
  u.colored = im.TextColored and function(c, t) im.TextColored(v4(c), t) end or function(_, t) im.Text(t) end
  u.dim = function(t) u.colored(LABEL, t) end
  u.dimWrapped = function(t)
    if im.PushTextWrapPos and im.PopTextWrapPos and im.TextColored then
      im.PushTextWrapPos(0); im.TextColored(v4(HELP), t); im.PopTextWrapPos()
    else u.wrapped(t) end
  end
  u.width = im.CalcTextSize and function(t)
    local ok, sz = pcall(im.CalcTextSize, t)
    return ok and sz and tonumber(sz.x) or nil
  end or function() return nil end
  u.fontScale = im.SetWindowFontScale and function(x) pcall(im.SetWindowFontScale, x) end or function() end
  u.sameLine = function(x) if x then im.SameLine(x) else im.SameLine() end end
  u.separator = im.Separator and function() im.Separator() end or function() end
  u.spacing = im.Spacing and function() im.Spacing() end or function() end
  u.button = function(t, w)
    if w and im.ImVec2 then return im.Button(t, im.ImVec2(w, 0)) end
    return im.Button(t)
  end
  if im.PushStyleColor2 and im.PopStyleColor then
    u.push = function(col, c) if im[col] then im.PushStyleColor2(im[col], v4(c)); pushedColors = pushedColors + 1 end end
    u.pop = function(n) if pushedColors > 0 then n = math.min(n, pushedColors); im.PopStyleColor(n); pushedColors = pushedColors - n end end
  else
    u.push, u.pop = function() end, function() end
  end
  -- Style values (rounding, padding). Every one is optional.
  u.var1 = function(name, v)
    if im.PushStyleVar1 and im[name] then im.PushStyleVar1(im[name], v); pushedVars = pushedVars + 1 end
  end
  u.var2 = function(name, x, y)
    if im.PushStyleVar2 and im[name] and im.ImVec2 then im.PushStyleVar2(im[name], im.ImVec2(x, y)); pushedVars = pushedVars + 1 end
  end
  u.popVars = function(n)
    if im.PopStyleVar and pushedVars > 0 then n = math.min(n, pushedVars); im.PopStyleVar(n); pushedVars = pushedVars - n end
  end
  u.tabs = im.BeginTabBar and im.EndTabBar and im.BeginTabItem and im.EndTabItem
  u.sliders = im.SliderFloat and im.FloatPtr and true or false
  u.checkbox = im.Checkbox and im.BoolPtr and true or false
  u.released = im.IsItemDeactivatedAfterEdit and function() return im.IsItemDeactivatedAfterEdit() end or nil
  u.header = im.CollapsingHeader1 and function(t, openByDefault)
    local flags = (openByDefault and im.TreeNodeFlags_DefaultOpen) or 0
    return im.CollapsingHeader1(t, flags)
  end or function(t) u.colored(GREEN, t); return true end
  u.tooltip = (im.IsItemHovered and im.SetTooltip) and function(t) if im.IsItemHovered() then im.SetTooltip(t) end end or function() end
  u.flags = function(...)
    local f = 0
    for _, name in ipairs({...}) do if im[name] then f = bit.bor(f, im[name]) end end
    return f
  end
  return u
end

local function boxFor(o, current, kind)
  local p = ptrs[o.key]
  if not p then
    if kind == 'bool' then p = im.BoolPtr(current) else p = im.FloatPtr(current) end
    ptrs[o.key] = p
  end
  return p
end

local function choiceRow(o, current, onPick, allowed)
  ui.text(o.label)
  for i, c in ipairs(o.choices) do
    if i > 1 then ui.sameLine() end
    local selected = c[1] == current
    local ok = not allowed or allowed(c)
    local before = pushedColors
    if selected then
      ui.push('Col_Button', GREEN); ui.push('Col_ButtonHovered', GREEN_HI); ui.push('Col_Text', {0.04, 0.05, 0.03, 1})
    elseif not ok then
      ui.push('Col_Text', {0.4, 0.42, 0.45, 1})
    end
    if ui.button(c[2] .. '##' .. o.key) and not selected and ok then onPick(c[1]) end
    ui.pop(pushedColors - before)
    if not ok then ui.tooltip('Needs an RTX 50 card') end
  end
end

local function valueText(o, v)
  if o.offAt ~= nil and v == o.offAt then return 'Off' end
  if o.zeroText and v == 0 then return o.zeroText end
  if o.pct then
    local t = string.format('%d%%', math.floor(v * 100 + 0.5))
    if o.levels then t = t .. '  ' .. resolutionName(v) end
    return t
  end
  return string.format(o.fmt or '%.2f', v)
end

-- A slider where ImGui has one, otherwise - and + buttons.
local function numberRow(o, current, onSet)
  if not ui.sliders then
    ui.text(o.label .. ': ' .. valueText(o, current))
    ui.sameLine()
    if ui.button(' - ##' .. o.key) then onSet(math.max(o.min, current - o.step)) end
    ui.sameLine()
    if ui.button(' + ##' .. o.key) then onSet(math.min(o.max, current + o.step)) end
    return
  end
  local d = drag[o.key]
  local shown = d and d.value or current
  local box = boxFor(o, shown, 'float')
  if not d then box[0] = current end
  ui.text(o.label)
  ui.sameLine(170)
  ui.colored(GREEN, valueText(o, d and d.value or current))
  if im.PushItemWidth then im.PushItemWidth(-1) end
  local changed = im.SliderFloat('##' .. o.key, box, o.min, o.max, '')
  if im.PopItemWidth then im.PopItemWidth() end
  local v = tonumber(box[0]) or current
  v = math.floor(v / o.step + 0.5) * o.step
  v = math.max(o.min, math.min(o.max, v))
  if changed then
    d = d or {sentAt = -1}
    d.value = v
    drag[o.key] = d
    -- Light settings follow the slider while it moves; heavy ones (resolution) wait for the release.
    if not o.applyOnRelease and now() - d.sentAt > 0.12 then onSet(v); d.sentAt = now() end
  end
  local active = im.IsItemActive and im.IsItemActive()
  if d and not active then
    if d.value ~= current then onSet(d.value) end
    drag[o.key] = nil
  end
end

local function boolRow(o, current, onSet)
  if ui.checkbox then
    local box = boxFor(o, current, 'bool')
    box[0] = current
    if im.Checkbox(o.label .. '##' .. o.key, box) then onSet(box[0] == true) end
    return
  end
  local before = pushedColors
  if current then ui.push('Col_Text', GREEN) end
  if ui.button((current and 'ON   ' or 'OFF  ') .. o.label .. '##' .. o.key) then onSet(not current) end
  ui.pop(pushedColors - before)
end

local function row(o, current, onSet, allowed)
  if o.kind == 'bool' then boolRow(o, current, onSet)
  elseif o.kind == 'choice' then choiceRow(o, current, onSet, allowed)
  else numberRow(o, current, onSet) end
  if o.help then ui.dimWrapped(o.help) end
  ui.spacing()
end

local function visible(o, values)
  if o.parent then
    local pv = values[o.parent]
    if pv == false or pv == 0 then return false end
  end
  if o.showIf and values[o.showIf[1]] ~= o.showIf[2] then return false end
  return true
end

-- One line of status: label, then the value in its colour.
local function statusPair(label, value, tone, x)
  ui.dim(label)
  ui.sameLine(x)
  local c = tone == 'on' and GREEN or tone == 'warn' and ORANGE or tone == 'off' and GREY or WHITE
  ui.colored(c, value or '-')
end

local function drawStatusStrip(st)
  local p = st.perf
  statusPair('Frame Warp', p.warp, p.warpTone, 90); ui.sameLine(200)
  statusPair('Frame gen', p.fgOn and p.fgDetail and (p.fg .. '  (' .. p.fgDetail .. ')') or p.fg,
    p.fgMismatch and 'warn' or (p.fgOn and 'on' or 'off'), 280)
  statusPair('Base fps', p.baseFps and tostring(p.baseFps) or '-', p.baseLow and 'warn' or nil, 90); ui.sameLine(200)
  statusPair('Output fps', p.outFps and tostring(p.outFps) or '-', p.fgOn and 'on' or nil, 280)
  if p.low1Fps then
    statusPair('1% low', tostring(p.low1Fps), p.paceTone == 'warn' and 'warn' or nil, 90); ui.sameLine(200)
    statusPair('Hitches', tostring(p.hitches or 0), (p.hitches or 0) > 0 and 'warn' or nil, 280)
  end
end

local GROUPS_DLSS = {
  {title = 'Neural rendering', keys = {'BeamNGNativeNR', 'BeamNGNativeNRStrength', 'BeamNGNativeNRScale'}, open = true},
  {title = 'Frame generation', keys = {'BeamNGNativeFG', 'BeamNGNativeFGMode', 'BeamNGNativeFGTarget', 'BeamNGNativeFGReflex'}, open = true},
  {title = 'More DLSS 5 options', keys = {'BeamNGNativeNRStyle', 'BeamNGNativeNRModel', 'BeamNGNativeNRLibrary', 'BeamNGNativeFGWheelStability'}},
}
local GROUPS_WARP = {
  {title = 'Essentials', keys = {'Enabled', 'LatencyReduction', 'CleanWarp', 'EdgeBlur', 'FollowGameCamera'}, open = true},
  {title = 'Chase camera and HUD', keys = {'ProtectCharacter', 'WarpMovementThirdPerson', 'HudEnable', 'SkipWhenCursorVisible', 'SkipWhenCameraIgnoresMouse'}},
  {title = 'Advanced', keys = {'PresentMode', 'PresentFpsCap', 'PresentLowLatencyQueue', 'PresentQueuedFrames', 'MaxAngle', 'FrameGenerationSupport'}},
}

local GROUPS_RT = {
  {title = 'Ray-traced lighting', keys = {'RTEnabled', 'RTMode', 'RTQuality', 'RTStrength', 'RTDepthFade'}, open = true},
  {title = 'Depth fixes and check view', keys = {'RTDebug', 'RTDepthReversed', 'RTDepthUpsideDown'}},
  {title = 'Starting with the game', keys = {'RTLoadWithGame'}},
}

local function rtStatusText(r)
  if not r.known then return 'Needs the 3.0.9 installer', 'warn' end
  if not r.installed then return 'Not installed', 'off' end
  if r.on then return 'On', 'on' end
  if r.values.RTEnabled and r.note and r.note ~= 'off' then return r.note, 'warn' end
  if r.crash then return 'Closed the game last time', 'warn' end
  if r.failed then return 'Switched itself off', 'warn' end
  if r.needsFgOff then return 'Off (see below)', 'off' end
  if not r.inLevel then return 'Off (load a map to use it)', 'off' end
  return 'Off', 'off'
end
M._rtStatusText = rtStatusText

local function drawGroups(groups, byKey, values, set, allowedFor)
  for _, g in ipairs(groups) do
    if ui.header(g.title .. '##' .. g.title, g.open) then
      ui.spacing()
      for _, k in ipairs(g.keys) do
        local o = byKey[k]
        if o and visible(o, values) then row(o, values[k], function(v) set(k, v) end, allowedFor and allowedFor(o)) end
      end
    end
  end
end

local capPtr = nil
local function capText(c)
  c = c or {}
  if c.why == 'dynamic' then
    return 'Not capping: in Dynamic and Auto frame generation, DLSS picks the multiplier itself, and a cap would '
      .. 'push it to the highest one. Pick Fixed to use this.'
  elseif c.why == 'low' then
    return string.format('Not capping: %dx on a %d Hz display would leave fewer than 30 rendered fps, which '
      .. 'smears edges and adds lag. Pick a lower multiplier to use this.', c.mult or 0, c.refresh or 0)
  end
  if not c.target then
    return 'With frame generation on, caps the rendered frame rate so the generated frames fit your display. '
      .. 'Less GPU load and heat, no frames you would see are lost.'
  end
  local line = string.format('%d fps x %dx = %d of your %d Hz.', c.target, c.mult, c.target * c.mult, c.refresh)
  if not c.supported then return 'Set Limit frame rate to ' .. c.target .. ' in Options > Graphics: ' .. line end
  if not c.on then return 'Off. Suggested limit: ' .. line end
  return 'Capped at ' .. line .. ' Your own limit comes back when frame generation is off.'
end

local function drawDlss(st)
  local h = st.hub
  if not st.dlss.installed then
    ui.wrapped("DLSS 5 (ZipNativeDLSS by Zip) is not installed. Run the Frame Warp installer and pick Add DLSS 5.")
    return
  end
  if not st.dlss.selected then ui.colored(ORANGE, 'Pick DLSS as anti-aliasing in Options > Graphics.') end
  if st.pendingFg ~= nil then
    ui.colored(ORANGE, 'Frame generation turns ' .. (st.pendingFg > 1 and ('on (' .. st.pendingFg .. 'x)') or 'off')
      .. ' after you restart BeamNG.')
    if st.pendingStale then
      ui.dimWrapped("It didn't get saved when the game closed. Set Frame generation in Options > Graphics from the "
        .. 'main menu instead, before you load a map.')
    else
      ui.dimWrapped('Switching it on or off while driving can make the GPU driver reset, so it waits for a restart. '
        .. 'Changing 2x to 6x while it is on applies right away.')
    end
  end
  drawGroups(GROUPS_DLSS, dlssByKey, st.dlss.values, M.setDlss, function(o)
    if o.key == 'BeamNGNativeFG' and not h.rtx50 then return function(c) return c[1] <= 2 end end
  end)
  ui.separator()
  if ui.checkbox then
    capPtr = capPtr or im.BoolPtr(prefs.matchCap)
    capPtr[0] = prefs.matchCap
    if im.Checkbox('Match frame rate to my display##fwcap', capPtr) then M.setMatchCap(capPtr[0] == true) end
  elseif ui.button((prefs.matchCap and 'ON   ' or 'OFF  ') .. 'Match frame rate to my display##fwcap') then
    M.setMatchCap(not prefs.matchCap)
  end
  ui.dimWrapped(capText(st.cap))
  ui.spacing()
  if ui.button('Reset DLSS 5 to defaults') then M.resetDlss() end
end

local splitPtr = nil
lastSessionText = function(ls)
  local parts = {}
  if ls.fg then parts[#parts + 1] = 'frame generation ' .. tostring(ls.fg) end
  if ls.warp then parts[#parts + 1] = 'Frame Warp ' .. tostring(ls.warp) end
  if ls.dlss5 then parts[#parts + 1] = 'DLSS 5 ' .. tostring(ls.dlss5) end
  if ls.baseFps then parts[#parts + 1] = tostring(ls.baseFps) .. ' fps rendered' end
  if ls.vramPeakMB and ls.vramBudgetMB then
    parts[#parts + 1] = string.format('video memory peak %.1f of %.1f GB', ls.vramPeakMB / 1024, ls.vramBudgetMB / 1024)
  end
  if ls.cap then parts[#parts + 1] = 'capped at ' .. tostring(ls.cap) .. ' fps' end
  if ls.lod then parts[#parts + 1] = 'LOD menu on' end
  if ls.split then parts[#parts + 1] = 'split screen' end
  return "BeamNG didn't close normally last time. Running then: " .. table.concat(parts, ', ') .. '.'
end
local function drawWarp(st)
  if st.split and st.split.paused then ui.colored(ORANGE, 'Paused while split screen runs. It comes back on when split screen ends.') end
  drawGroups(GROUPS_WARP, warpByKey, st.warp.values, M.setWarp)
  ui.separator()
  if ui.checkbox then
    splitPtr = splitPtr or im.BoolPtr(prefs.splitPause)
    splitPtr[0] = prefs.splitPause
    if im.Checkbox('Pause Frame Warp in split screen##fwsplit', splitPtr) then M.setSplitPause(splitPtr[0] == true) end
  elseif ui.button((prefs.splitPause and 'ON   ' or 'OFF  ') .. 'Pause Frame Warp in split screen##fwsplit') then
    M.setSplitPause(not prefs.splitPause)
  end
  ui.dimWrapped('Frame Warp turns the whole screen with one camera, so in split screen it would turn every player '
    .. "with player 1's view. DLSS 5 and frame generation keep running.")
  ui.spacing()
  if ui.button('Reset Frame Warp to defaults') then M.resetWarp() end
end

local function drawRt(st)
  local r = st.rt
  local text, tone = rtStatusText(r)
  statusPair('Ray tracing', text, tone, 110)
  ui.dimWrapped('BeamNG has no ray tracing of its own. This is NiceGuy Lighting, a ReShade effect that traces rays '
    .. 'through what is on screen, so reflections fade near the edges and off-screen objects cast no light.')
  ui.spacing()
  if not r.installed then
    ui.dimWrapped('To add it, close the game, open the Frame Warp installer and click "Add ray tracing". It downloads '
      .. 'about 4 MB and starts switched off.')
    return
  end
  if r.crash and not r.on then
    local when = r.crash == 'running' and 'while ray tracing was on' or ('during ' .. r.crash)
    ui.colored(ORANGE, 'The game closed last time ' .. when .. (r.fault and (' (' .. r.fault .. ')') or '') .. '.')
    if (r.crashes or 0) >= 2 then
      ui.dimWrapped('That has happened ' .. r.crashes .. ' times in a row, so ray tracing may not work on this PC. '
        .. 'ReShade.log in the Bin64 folder says what went wrong. Send it to whoever helps you with this mod.')
    else
      ui.dimWrapped('Quality is back on Low. ReShade.log in the Bin64 folder says what went wrong.')
    end
    if r.needsRetry and ui.button(((r.crashes or 0) >= 2 and 'Try anyway' or 'Try again at Low quality') .. '##fwrtretry') then M.retryRt() end
    ui.spacing()
  elseif r.failed and not r.on then
    ui.colored(ORANGE, 'It switched itself off: ' .. r.failed .. '.')
    ui.spacing()
  elseif r.needsFgOff then
    ui.colored(ORANGE, r.preloadFailed and 'Loading it with the game stopped BeamNG from starting, so that is off again.'
      or 'With frame generation on, ray tracing has to load with the game.')
    ui.dimWrapped(r.preloadFailed
      and 'Turn frame generation off in the DLSS 5 tab (that applies at once), then turn ray tracing on in a map.'
      or 'Turn on "Load it with the game" below and restart BeamNG. Or turn frame generation off in the DLSS 5 tab, which applies at once.')
    ui.spacing()
  elseif not r.inLevel then
    ui.dimWrapped('Load a map to turn it on. Menus have no 3D scene for it to trace.')
    ui.spacing()
  end
  drawGroups(GROUPS_RT, rtByKey, r.values, M.setRt)
  ui.separator()
  if ui.button('Reset ray tracing settings##fwrtreset') then M.resetRt() end
end

local overlayPtr = nil
local function drawDisplay(st)
  ui.text('Performance overlay')
  if ui.checkbox then
    overlayPtr = overlayPtr or im.BoolPtr(prefs.overlay)
    overlayPtr[0] = prefs.overlay
    if im.Checkbox('Show it while driving##fwoverlay', overlayPtr) then M.setOverlay(overlayPtr[0] == true) end
  elseif ui.button((prefs.overlay and 'ON   ' or 'OFF  ') .. 'Show it while driving##fwoverlay') then
    M.toggleOverlay()
  end
  ui.dimWrapped('Shows whether Frame Warp and frame generation are on, the base frame rate and the frame rate you see.')
  choiceRow({key = 'fwcorner', label = 'Position', choices = CORNERS}, prefs.corner, M.setOverlayCorner)
  choiceRow({key = 'fwstyle', label = 'Style', choices = STYLES}, prefs.overlayStyle, M.setOverlayStyle)
  ui.dimWrapped('Compact shows the frame rate and one line for frame generation and Frame Warp. The 1% low is the '
    .. 'average frame rate of the slowest 1% of rendered frames over the last few seconds: close to the frame rate means smooth.')
end

local function drawSetup(st)
  local h = st.hub
  drawDisplay(st)
  ui.separator()
  ui.text('Keys')
  statusPair(h.panelKey, 'this panel', nil, 90)
  statusPair(h.toggleKey, 'Frame Warp on/off', nil, 90)
  statusPair(h.calibrateKey, 'calibrate the mouse', nil, 90)
  statusPair(h.lodKey, 'LOD menu', nil, 90)
  statusPair('Shift+F3', 'ReShade menu', nil, 90)
  ui.separator()
  ui.text('Calibrate once (and again if you change mouse sensitivity)')
  ui.wrapped('1. Switch to the driver or orbit camera you turn with the mouse.')
  ui.wrapped('2. Press ' .. h.calibrateKey .. ', turn the camera exactly one full circle, then press ' .. h.calibrateKey .. ' again.')
  ui.wrapped('3. Flick the mouse left and right: the picture should stay glued to it.')
  ui.separator()
  ui.dimWrapped('Edges smear when you turn fast: raise Edge fill. Still feels laggy: raise Latency reduction. Car wobbles in chase view: keep "Keep the car steady" on.')
end

local GROUPS_LOD = {
  {title = 'Objects', keys = {'detail', 'cull'}, open = true},
  {title = 'Terrain', keys = {'terrain', 'terrainTex'}, open = true},
  {title = 'Vegetation', keys = {'grass'}, open = true},
  {title = 'View', keys = {'draw'}, open = true},
}
local lodEnabledPtr = nil

drawLod = function(st, inPanel)
  local l = st.lod
  if not lod then ui.colored(ORANGE, 'The LOD settings did not load. Run the installer again.') return end
  if not l.available then ui.colored(ORANGE, "This BeamNG version doesn't let mods change LOD values.") return end
  if l.message then ui.colored(GREEN, l.message) end
  if ui.checkbox then
    lodEnabledPtr = lodEnabledPtr or im.BoolPtr(l.enabled)
    lodEnabledPtr[0] = l.enabled
    if im.Checkbox('Use these LOD settings##fwlodon', lodEnabledPtr) then M.lodEnable(lodEnabledPtr[0] == true) end
  elseif ui.button((l.enabled and 'ON   ' or 'OFF  ') .. 'Use these LOD settings##fwlodon') then
    M.lodEnable(not l.enabled)
  end
  ui.dimWrapped(l.enabled and 'Values are multiples of the game\'s own, and stay applied when a map loads or a graphics option changes.'
    or "Off: BeamNG uses its own LOD values. Moving any slider or picking a preset turns this on.")
  ui.spacing()
  ui.dim('Presets')
  for i, p in ipairs(st.options.lodPresets) do
    if i > 1 then ui.sameLine() end
    if ui.button(p.name .. '##lodpreset', 104) then M.lodPreset(p.id) end
    ui.tooltip(p.desc)
  end
  ui.spacing()
  local byKey = {}
  for _, o in ipairs(st.options.lod) do byKey[o.key] = o end
  local sts = l.status or {}
  for _, g in ipairs(GROUPS_LOD) do
    if ui.header(g.title .. '##' .. g.title, g.open) then
      ui.spacing()
      for _, k in ipairs(g.keys) do
        local o, s = byKey[k], sts[k] or {}
        if o and s.state == 'missing' then
          ui.dim(o.label)
          ui.dimWrapped(s.note)
          ui.spacing()
        elseif o then
          row(o, l.values[k], function(v) M.lodSet(k, v) end)
          if s.note then
            if s.state == 'failed' then ui.colored(ORANGE, s.note) else ui.dimWrapped(s.note) end
            ui.spacing()
          end
        end
      end
    end
  end
  ui.spacing()
  if inPanel then
    if ui.button('Open as its own window (' .. st.hub.lodKey .. ')') then M.setLodOpen(true) end
    ui.sameLine()
  end
  if ui.button('Back to game defaults##lodreset') then M.lodPreset('default') end
end

local function pushTheme()
  ui.push('Col_WindowBg', {0.055, 0.059, 0.066, 0.97})
  ui.push('Col_TitleBg', {0.07, 0.08, 0.06, 1})
  ui.push('Col_TitleBgActive', {0.10, 0.14, 0.05, 1})
  ui.push('Col_Border', {0.17, 0.18, 0.2, 1})
  ui.push('Col_FrameBg', {0.12, 0.13, 0.14, 1})
  ui.push('Col_FrameBgHovered', {0.16, 0.18, 0.15, 1})
  ui.push('Col_FrameBgActive', {0.18, 0.22, 0.12, 1})
  ui.push('Col_SliderGrab', GREEN)
  ui.push('Col_SliderGrabActive', GREEN_HI)
  ui.push('Col_CheckMark', GREEN)
  ui.push('Col_Button', {0.12, 0.13, 0.14, 1})
  ui.push('Col_ButtonHovered', GREEN_DIM)
  ui.push('Col_ButtonActive', GREEN)
  ui.push('Col_Header', {0.13, 0.15, 0.11, 1})
  ui.push('Col_HeaderHovered', {0.20, 0.28, 0.08, 1})
  ui.push('Col_HeaderActive', GREEN_DIM)
  ui.push('Col_Separator', {0.17, 0.18, 0.2, 1})
  ui.push('Col_Tab', {0.10, 0.11, 0.12, 1})
  ui.push('Col_TabHovered', {0.38, 0.60, 0.0, 1})
  ui.push('Col_TabActive', GREEN_DIM)
  ui.var1('StyleVar_WindowRounding', 8)
  ui.var1('StyleVar_FrameRounding', 4)
  ui.var1('StyleVar_GrabRounding', 4)
  ui.var1('StyleVar_TabRounding', 4)
  ui.var1('StyleVar_GrabMinSize', 14)
  ui.var2('StyleVar_WindowPadding', 14, 12)
  ui.var2('StyleVar_FramePadding', 8, 5)
  ui.var2('StyleVar_ItemSpacing', 8, 6)
end

local function drawWindow()
  im = im or ui_imgui
  if not im then error('ImGui is not available') end
  ui = ui or makeUi()
  openPtr = openPtr or im.BoolPtr(true)
  openPtr[0] = true
  local st = frameState()
  local h = st.hub
  pushedColors, pushedVars = 0, 0
  if im.SetNextWindowSize and im.ImVec2 then im.SetNextWindowSize(im.ImVec2(470, 660), im.Cond_FirstUseEver) end
  pushTheme()
  local shown = im.Begin('Frame Warp for BeamNG##fwpanel', openPtr)
  local ok, err = pcall(function()
    if not shown then return end
    drawStatusStrip(st)
    if st.perf.warpHint then
      if im.PushTextWrapPos then im.PushTextWrapPos(0) end
      ui.colored(ORANGE, st.perf.warpHint)
      if im.PopTextWrapPos then im.PopTextWrapPos() end
    elseif not h.live then ui.dimWrapped('Frame Warp changes apply after a restart (' .. (h.liveReason or '') .. ').') end
    if st.perf.smearHint then
      if im.PushTextWrapPos then im.PushTextWrapPos(0) end
      ui.colored(ORANGE, st.perf.smearHint)
      if im.PopTextWrapPos then im.PopTextWrapPos() end
      if st.perf.baseLow and ui.button('Clean up edges##fwclean') then M.cleanUpEdges() end
    end
    if st.lastSession then
      if im.PushTextWrapPos then im.PushTextWrapPos(0) end
      ui.colored(ORANGE, lastSessionText(st.lastSession))
      if im.PopTextWrapPos then im.PopTextWrapPos() end
      if ui.button('Use safer settings##fwsafe') then M.useSaferSettings() end
      ui.sameLine()
      if ui.button('Dismiss##fwlast') then M.dismissLastSession() end
    end
    if st.message then ui.colored(GREEN, st.message) end
    ui.separator()
    ui.dim('Presets')
    local w = 140
    for i, p in ipairs(presets) do
      if i > 1 then ui.sameLine() end
      if ui.button(p.name .. '##preset', w) then M.applyPreset(p.id) end
      ui.tooltip(p.desc)
    end
    ui.spacing()
    if ui.tabs then
      if im.BeginTabBar('fwtabs') then
        if im.BeginTabItem('DLSS 5') then drawDlss(st); im.EndTabItem() end
        if im.BeginTabItem('Frame Warp') then drawWarp(st); im.EndTabItem() end
        if im.BeginTabItem('LOD') then drawLod(st, true); im.EndTabItem() end
        if RT_AVAILABLE and im.BeginTabItem('Ray tracing') then drawRt(st); im.EndTabItem() end
        if im.BeginTabItem('Overlay and keys') then drawSetup(st); im.EndTabItem() end
        im.EndTabBar()
      end
    else
      ui.colored(GREEN, 'DLSS 5'); drawDlss(st); ui.separator()
      ui.colored(GREEN, 'Frame Warp'); drawWarp(st); ui.separator()
      ui.colored(GREEN, 'LOD'); drawLod(st, true); ui.separator()
      if RT_AVAILABLE then ui.colored(GREEN, 'Ray tracing'); drawRt(st); ui.separator() end
      ui.colored(GREEN, 'Overlay and keys'); drawSetup(st)
    end
  end)
  im.End()
  ui.popVars(pushedVars)
  ui.pop(pushedColors)
  if not ok then error(err) end
  if not openPtr[0] then M.setOpen(false) end
end

-- ---------------------------------------------------------------------------------------------------------------
-- Performance overlay: a small box in a corner of the screen that ignores the mouse
-- ---------------------------------------------------------------------------------------------------------------
local overlayFailed = false

local function displaySize()
  local ok, w, hgt = pcall(function()
    local io = im.GetIO()
    return io.DisplaySize.x, io.DisplaySize.y
  end)
  if ok and tonumber(w) and tonumber(w) > 0 then return w, hgt end
  return nil
end

local lodPtr = nil
local lodFailed = false
local function drawLodWindow()
  im = im or ui_imgui
  if not im then error('ImGui is not available') end
  ui = ui or makeUi()
  lodPtr = lodPtr or im.BoolPtr(true)
  lodPtr[0] = true
  local st = frameState()
  pushedColors, pushedVars = 0, 0
  if im.SetNextWindowSize and im.ImVec2 then im.SetNextWindowSize(im.ImVec2(430, 600), im.Cond_FirstUseEver) end
  pushTheme()
  local shown = im.Begin('Detail and LOD##fwlod', lodPtr)
  local ok, err = pcall(function()
    if not shown then return end
    local p = st.perf
    statusPair('Output fps', p.outFps and tostring(p.outFps) or '-', nil, 100); ui.sameLine(200)
    statusPair('Base fps', p.baseFps and tostring(p.baseFps) or '-', nil, 280)
    ui.separator()
    drawLod(st, false)
  end)
  im.End()
  ui.popVars(pushedVars)
  ui.pop(pushedColors)
  if not ok then error(err) end
  if not lodPtr[0] then M.setLodOpen(false) end
end

local function drawOverlay()
  im = im or ui_imgui
  if not im then error('ImGui is not available') end
  ui = ui or makeUi()
  if not overlayState or now() - overlayStateAt > 0.2 then overlayState, overlayStateAt = state(), now() end
  local p = overlayState.perf
  pushedColors, pushedVars = 0, 0
  local w, hgt = displaySize()
  if w and im.SetNextWindowPos and im.ImVec2 then
    local right = prefs.corner == 'topright' or prefs.corner == 'bottomright'
    local bottom = prefs.corner == 'bottomleft' or prefs.corner == 'bottomright'
    local pad = 14
    im.SetNextWindowPos(im.ImVec2(right and (w - pad) or pad, bottom and (hgt - pad) or (pad + 40)), im.Cond_Always,
      im.ImVec2(right and 1 or 0, bottom and 1 or 0))
  end
  if im.SetNextWindowBgAlpha then im.SetNextWindowBgAlpha(0.78) end
  ui.push('Col_WindowBg', {0.02, 0.022, 0.025, 0.78})
  ui.push('Col_Border', {0, 0, 0, 0})
  ui.push('Col_Separator', {0.463, 0.725, 0.0, 0.9})
  ui.var1('StyleVar_WindowRounding', 3)
  ui.var1('StyleVar_WindowBorderSize', 0)
  ui.var2('StyleVar_WindowPadding', 12, 9)
  ui.var2('StyleVar_ItemSpacing', 8, 2)
  local flags = ui.flags('WindowFlags_NoTitleBar', 'WindowFlags_NoResize', 'WindowFlags_NoMove', 'WindowFlags_NoScrollbar',
    'WindowFlags_AlwaysAutoResize', 'WindowFlags_NoSavedSettings', 'WindowFlags_NoFocusOnAppearing', 'WindowFlags_NoNav',
    'WindowFlags_NoInputs', 'WindowFlags_NoMouseInputs', 'WindowFlags_NoBringToFrontOnFocus', 'WindowFlags_NoCollapse')
  local shown = im.Begin('##fwoverlay', nil, flags)
  local ok, err = pcall(function()
    if not shown then return end
    -- Big frame rate first, the way GPU overlays show it, then the details in two tidy columns.
    local fps = p.outFps and tostring(p.outFps) or '--'
    ui.fontScale(2.0)
    ui.colored(WHITE, fps)
    ui.fontScale(1.0)
    ui.sameLine()
    ui.colored(GREEN, 'FPS')
    if p.outMs then ui.sameLine(); ui.colored(LABEL, string.format('%.1f ms', p.outMs)) end
    ui.separator()
    if prefs.overlayStyle == 'compact' then
      local fgText = p.fgOn and (string.upper(p.fg) .. ' FG' .. (p.fgMode ~= 'Fixed' and (' ' .. string.upper(p.fgMode)) or ''))
        or 'FG OFF'
      ui.colored(p.fgMismatch and ORANGE or (p.fgOn and GREEN or GREY), fgText)
      if p.baseLow then ui.sameLine(); ui.colored(ORANGE, p.baseFps .. ' RENDERED') end
      ui.sameLine()
      ui.colored(p.warpTone == 'on' and GREEN or p.warpTone == 'warn' and ORANGE or GREY,
        p.warpTone == 'on' and 'WARP ON' or ('WARP ' .. string.upper(p.warp or '--')))
      if p.vramTone and p.vramTone ~= 'on' then ui.colored(ORANGE, 'VRAM ' .. p.vram) end
      return
    end
    local rows = {
      {'RENDERED', p.baseFps and (p.baseFps .. ' fps') or '--', p.baseLow and ORANGE or WHITE},
      {'FRAME GEN', p.fgOn and (string.upper(p.fg) .. (p.fgDetail and ('  ' .. string.upper(p.fgDetail)) or ''))
        or (p.fg == 'Waiting' and 'WAITING' or 'OFF'),
        p.fgMismatch and ORANGE or (p.fgOn and GREEN or (p.fg == 'Waiting' and ORANGE or GREY))},
      {'FRAME WARP', string.upper(p.warp or '--'), p.warpTone == 'on' and GREEN or p.warpTone == 'warn' and ORANGE or GREY},
    }
    if p.low1Fps and prefs.overlayStyle ~= 'compact' then
      rows[#rows + 1] = {'1% LOW', p.low1Fps .. ' fps', p.paceTone == 'on' and WHITE or ORANGE}
    end
    if p.dlss5 then rows[#rows + 1] = {'DLSS 5', string.upper(p.dlss5), p.dlss5 == 'On' and GREEN or GREY} end
    if p.vram then rows[#rows + 1] = {'VRAM', p.vram, p.vramTone == 'on' and WHITE or ORANGE} end
    local x = 0
    for _, r in ipairs(rows) do x = math.max(x, ui.width(r[1]) or (#r[1] * 8)) end
    x = x + 22
    for _, r in ipairs(rows) do
      ui.colored(LABEL, r[1])
      ui.sameLine(x)
      ui.colored(r[3], r[2])
    end
  end)
  im.End()
  ui.popVars(pushedVars)
  ui.pop(pushedColors)
  if not ok then error(err) end
end

-- ---------------------------------------------------------------------------------------------------------------
-- Hooks
-- ---------------------------------------------------------------------------------------------------------------
local pollCount = 0
local function poll()
  pollCount = pollCount + 1
  local s = readJson(STATUS_FILE)
  if s then
    hub, hubReadAt = s, now()
    local ps = tonumber(s.panelSeq)
    if ps then
      if lastPanelSeq ~= nil and ps ~= lastPanelSeq and hubFresh() then M.toggle() end
      lastPanelSeq = ps
    end
    local ls = tonumber(s.lodSeq)
    if ls then
      if lastLodSeq ~= nil and ls ~= lastLodSeq and hubFresh() then M.toggleLod() end
      lastLodSeq = ls
    end
    settlePending()
  end
  -- DLSS 5's own status changes about once a second, so a third of the polls is plenty.
  if pollCount % 3 == 1 then native = readJson(NATIVE_STATUS_FILE) or native end

  -- 2.x compatibility: an older hub's ReShade panel asking for DLSS 5 changes. Rare, so every few seconds.
  local old = (pollCount % 20 == 1) and readJson(OLD_REQUEST_FILE) or nil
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
  fpsFrames, fpsTime = fpsFrames + 1, fpsTime + dtReal
  addFrameTime(dtReal)
  do
    local ok, err = pcall(updatePacing, dtReal)
    if not ok then log('W', TAG, 'frame pacing: ' .. tostring(err)) end
  end
  if fpsTime >= 0.5 then
    localFps = fpsFrames / fpsTime
    fpsFrames, fpsTime = 0, 0
  end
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
  if prefs.overlay and not overlayFailed then
    local ok, err = pcall(drawOverlay)
    if not ok then
      overlayFailed = true
      log('E', TAG, 'The performance overlay failed (' .. tostring(err) .. ')')
    end
  end
  if lod then
    local ok, err = pcall(lod.update, dtReal)
    if not ok then log('W', TAG, 'LOD: ' .. tostring(err)) end
  end
  do
    local ok, err = pcall(updateCap, dtReal)
    if not ok then log('W', TAG, 'frame cap: ' .. tostring(err)) end
    ok, err = pcall(vramGuard, dtReal)
    if not ok then log('W', TAG, 'video memory: ' .. tostring(err)) end
    ok, err = pcall(updateSplit, dtReal)
    if not ok then log('W', TAG, 'split screen: ' .. tostring(err)) end
    ok, err = pcall(updateSession, dtReal)
    if not ok then log('W', TAG, 'session: ' .. tostring(err)) end
  end
  if lodOpen and not lodFailed then
    local ok, err = pcall(drawLodWindow)
    if not ok then
      lodFailed = true
      log('E', TAG, 'The LOD window failed (' .. tostring(err) .. '). The LOD tab in the F3 panel still works.')
    end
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

-- Frame generation on/off picked in the panel is written as the game closes, so it starts with the new value.
-- A normal exit isn't a crash: remove the hub's ray tracing note so the next start doesn't count one.
local function clearRtGuard() pcall(function() if FS.removeFile and FS:fileExists(RT_GUARD) then FS:removeFile(RT_GUARD) end end) end
function M.onExit() applyPendingFg('game closing'); restoreCap(); closeSession(); clearRtGuard() end
function M.onPreExit() applyPendingFg('game closing'); restoreCap(); closeSession(); clearRtGuard() end

function M.onClientPostStartMission()
  inLevel = true
  if lod then pcall(lod.levelLoaded) end
end
function M.onClientEndMission()
  inLevel = false
  rtSwitchOffForMenu()
end

function M.onExtensionLoaded()
  pcall(function() if getMissionFilename and getMissionFilename() ~= '' then inLevel = true end end)
  pcall(loadPrefs)
  pcall(loadLastSession)
  local okR, r = pcall(detectRenderer)
  renderer = okR and r or nil
  if renderer then log('I', TAG, 'Renderer: ' .. renderer) end
  if lod then
    local ok, err = pcall(lod.init)
    if not ok then log('W', TAG, 'LOD: ' .. tostring(err)) end
  end
  if prefs.pendingFg ~= nil then
    if tonumber(settings.getValue('BeamNGNativeFG')) == prefs.pendingFg then
      prefs.pendingFg = nil
      savePrefs()
    else
      pendingStale = true   -- the game didn't let us write it on the way out
    end
  end
  local ok = pcall(poll)
  if not ok then hub = nil end
  local old = readJson(OLD_REQUEST_FILE)
  lastOldSeq = old and old.seq or nil
  log('I', TAG, 'Frame Warp panel ' .. VERSION .. ' ready (' .. panelKeyText() .. ' opens it)')
end

return M
