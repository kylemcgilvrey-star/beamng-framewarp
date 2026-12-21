-- Test harness for the Performance Suite game mod.
-- Runs the mod's Lua in plain LuaJIT with stand-ins for the BeamNG APIs it uses
-- (extensions, TorqueScript variables, level objects, settings, files, ImGui).
-- It checks the mod's own logic. It can't prove the real game's API names; the in-game
-- diagnostics report does that.
--
-- Usage: luajit suite/tests/run_tests.lua <path to suite/game-mod>

local MOD = arg[1] or 'suite/game-mod'
local TESTDIR = arg[0]:match('^(.*)[/\\]') or '.'
package.path = TESTDIR .. '/?.lua;' .. package.path
local json = require('json')

local USERDIR = os.tmpname() .. '_userdir'
os.execute('rm -rf "' .. USERDIR .. '" && mkdir -p "' .. USERDIR .. '"')

local failures, passes = 0, 0
local function check(cond, what)
  if cond then passes = passes + 1 else failures = failures + 1; print('FAIL: ' .. what) end
end
local function near(a, b) return type(a) == 'number' and type(b) == 'number' and math.abs(a - b) < 1e-6 end

-- ---------------------------------------------------------------- engine stand-ins
local logs = {}
function log(level, tag, msg) table.insert(logs, { level, msg }); if level == 'E' then print('  [log E] ' .. tostring(msg)) end end

beamng_versionb = '0.41.0.0'

local function realPath(p) return USERDIR .. '/' .. p:gsub('^/', '') end
local function fileExists(p) local f = io.open(p, 'r'); if f then f:close(); return true end; return false end

FS = {}
function FS:fileExists(p) return fileExists(realPath(p)) end
function FS:directoryExists(p) return os.execute('test -d "' .. realPath(p) .. '"') == 0 or os.execute('test -d "' .. realPath(p) .. '"') == true end
function FS:directoryCreate(p) os.execute('mkdir -p "' .. realPath(p) .. '"') end
function FS:removeFile(p) os.remove(realPath(p)) end
function FS:findFiles(dir, pattern, depth)
  local out = {}
  local h = io.popen('ls "' .. realPath(dir) .. '" 2>/dev/null')
  for line in h:lines() do if line:match('%.json$') then table.insert(out, dir .. line) end end
  h:close()
  return out
end

jsonEncode = json.encode
function writeFile(p, text)
  local dir = realPath(p):match('^(.*)/')
  os.execute('mkdir -p "' .. dir .. '"')
  local f = assert(io.open(realPath(p), 'w')); f:write(text); f:close(); return true
end
local toasts = {}
guihooks = { trigger = function(name, data) if name == 'toastrMsg' then table.insert(toasts, data) end end }
jsonDecode = json.decode
function jsonReadFile(p)
  local f = io.open(realPath(p), 'r'); if not f then return nil end
  local s = f:read('*a'); f:close()
  return json.decode(s)
end
function jsonWriteFile(p, data)
  local dir = realPath(p):match('^(.*)/')
  os.execute('mkdir -p "' .. dir .. '"')
  local f = assert(io.open(realPath(p), 'w')); f:write(json.encode(data)); f:close()
  return true
end

-- TorqueScript globals
local tsVars = {}
TorqueScriptLua = {
  getVar = function(name) return tsVars[name] ~= nil and tostring(tsVars[name]) or '' end,
  setVar = function(name, v) tsVars[name] = tonumber(v) or v end,
}

-- Level objects
local objects = {}
local nextId = 1000
local function makeObj(class, name, fields)
  nextId = nextId + 1
  local o = { _class = class, _name = name, _id = nextId, _fields = fields, applies = 0 }
  function o:getId() return self._id end
  function o:getField(f) local v = self._fields[f]; if v == nil then return '' end; return tostring(v) end
  function o:setField(f, _, v) self._fields[f] = tonumber(v) or v end
  function o:postApply() self.applies = self.applies + 1 end
  table.insert(objects, o)
  return o
end
scenetree = {
  findClassObjects = function(cls)
    local names = {}
    for _, o in ipairs(objects) do if o._class == cls then table.insert(names, o._name) end end
    return names
  end,
  findObject = function(name)
    for _, o in ipairs(objects) do if o._name == name then return o end end
    return nil
  end,
}

-- Game settings
local gameSettings = { BeamNGNativeNR = true, BeamNGNativeNRStrength = 100, BeamNGNativeNRScale = 100, BeamNGNativeNRStyle = 0, BeamNGNativeFG = 6, BeamNGNativeFGTarget = 240, GraphicAntialias = 'dlss', GraphicRenderScale = 100, GraphicUpscalerSharpness = 25, FPSLimiter = 144, userLanguage = 'en-US' }
local settingsWrites = 0
settings = {
  getState = function() local t = {}; for k, v in pairs(gameSettings) do t[k] = v end; return t end,
  getValue = function(k) return gameSettings[k] end,
  setState = function(t) for k, v in pairs(t) do gameSettings[k] = v end; settingsWrites = settingsWrites + 1 end,
  setValue = function(k, v) gameSettings[k] = v end,
}

-- ImGui stand-in: tracks Begin/End and style push/pop balance, and can "click" a button by label.
local imState = { begins = 0, ends = 0, vars = 0, colors = 0, clicks = {}, sliders = {}, labels = {} }
local function vec2(x, y) return { x = x or 0, y = y or 0 } end
local im = {
  ImVec2 = vec2,
  ImVec4 = function(x, y, z, w) return { x = x, y = y, z = z, w = w } end,
  FloatPtr = function(v) return { [0] = v } end,
  BoolPtr = function(v) return { [0] = v } end,
  ArrayChar = function(n) return { n = n, value = 'My Setup' } end,
  ArrayFloat = function(n) return {} end,
  GetIO = function() return { DisplaySize = vec2(1920, 1080) } end,
  GetWindowPos = function() return vec2(100, 100) end,
  GetWindowWidth = function() return 600 end,
  GetContentRegionAvail = function() return vec2(560, 400) end,
  Begin = function() imState.begins = imState.begins + 1; return true end,
  End = function() imState.ends = imState.ends + 1 end,
  PushStyleVar1 = function() imState.vars = imState.vars + 1 end,
  PushStyleVar2 = function() imState.vars = imState.vars + 1 end,
  PopStyleVar = function(n) imState.vars = imState.vars - (n or 1) end,
  PushStyleColor2 = function() imState.colors = imState.colors + 1 end,
  PopStyleColor = function(n) imState.colors = imState.colors - (n or 1) end,
  Button = function(label) imState.labels[label] = true; if imState.clicks[label] then imState.clicks[label] = nil; return true end; return false end,
  SliderFloat = function(label, p) imState.labels[label] = true; local v = imState.sliders[label]; if v then imState.sliders[label] = nil; p[0] = v; return true end; return false end,
  Checkbox = function(label, p) imState.labels[label] = true; local v = imState.sliders[label]; if v ~= nil then imState.sliders[label] = nil; p[0] = v; return true end; return false end,
  InputText = function() return false end,
  PlotLines1 = function() end,
  IsItemHovered = function() return false end,
  IsKeyPressed = function(key) if imState.keyDown == key then imState.keyDown = nil; return true end; return false end,
  Key_F3 = 572,
  GetClipboardText = function() return imState.clipboard end,
  SetClipboardText = function(s) imState.clipboard = s end,
}
for _, f in ipairs({ 'Text', 'TextColored', 'TextWrapped', 'SameLine', 'Separator', 'Spacing', 'SetNextWindowPos', 'SetNextWindowSize', 'PushItemWidth', 'PopItemWidth', 'SetTooltip' }) do
  im[f] = function() end
end
local enumNames = { 'StyleVar_Alpha', 'StyleVar_WindowRounding', 'StyleVar_ChildRounding', 'StyleVar_FrameRounding', 'StyleVar_GrabRounding',
  'StyleVar_PopupRounding', 'StyleVar_ScrollbarRounding', 'StyleVar_TabRounding', 'StyleVar_WindowBorderSize', 'StyleVar_FrameBorderSize',
  'StyleVar_WindowPadding', 'StyleVar_FramePadding', 'StyleVar_ItemSpacing', 'StyleVar_GrabMinSize',
  'Col_WindowBg', 'Col_ChildBg', 'Col_PopupBg', 'Col_Border', 'Col_Text', 'Col_TextDisabled', 'Col_FrameBg', 'Col_FrameBgHovered',
  'Col_FrameBgActive', 'Col_SliderGrab', 'Col_SliderGrabActive', 'Col_CheckMark', 'Col_Button', 'Col_ButtonHovered', 'Col_ButtonActive',
  'Col_Header', 'Col_HeaderHovered', 'Col_HeaderActive', 'Col_Separator', 'Col_ScrollbarBg', 'Col_ScrollbarGrab', 'Col_ScrollbarGrabHovered',
  'Col_ScrollbarGrabActive', 'Col_PlotLines', 'Col_TitleBg', 'Col_TitleBgActive',
  'WindowFlags_NoTitleBar', 'WindowFlags_NoResize', 'WindowFlags_NoMove', 'WindowFlags_NoInputs', 'WindowFlags_NoSavedSettings',
  'WindowFlags_AlwaysAutoResize', 'WindowFlags_NoCollapse', 'WindowFlags_NoDocking', 'Cond_FirstUseEver' }
for i, n in ipairs(enumNames) do im[n] = i end
ui_imgui = im
ffi = { string = function(buf) return type(buf) == 'table' and buf.value or tostring(buf) end }

-- Extension loader, like BeamNG's: lua/ge/extensions/a/b.lua becomes extension a_b.
extensions = { core_input_categories = {} }
local loadOrder = {}
function load(path)
  local file = MOD .. '/lua/ge/extensions/' .. path .. '.lua'
  local chunk = assert(loadfile(file))
  local mod = chunk()
  local name = path:gsub('/', '_')
  extensions[name] = mod
  _G[name] = mod
  table.insert(loadOrder, name)
end
function setExtensionUnloadMode() end
local function fire(event, ...)
  for _, name in ipairs(loadOrder) do
    local m = extensions[name]
    if m and m[event] then m[event](...) end
  end
end
local function frame(dt) fire('onUpdate', dt, dt, dt) end
local function frames(n, dt) for _ = 1, n do frame(dt or 1 / 60) end end
local function errors()
  local n = 0
  for _, l in ipairs(logs) do if l[1] == 'E' then n = n + 1 end end
  return n
end

-- ---------------------------------------------------------------- the game before the mod loads
tsVars['$pref::TS::detailAdjust'] = 1.0
tsVars['$pref::Terrain::lodScale'] = 1.0
tsVars['$pref::GroundCover::densityScale'] = 1.0
makeObj('LevelInfo', 'theLevelInfo', { visibleDistance = 1000 })
local grass = makeObj('GroundCover', 'grass1', { radius = 150, dissolveRadius = 100, shapeCullRadius = 75 })
local sky = makeObj('ScatterSky', 'sunsky', { shadowDistance = 400, numSplits = 3 })

-- ---------------------------------------------------------------- 1. loading
local ok, err = pcall(function() assert(loadfile(MOD .. '/scripts/perfsuite/modScript.lua'))() end)
check(ok, 'modScript runs: ' .. tostring(err))
for _, n in ipairs(loadOrder) do pcall(function() if extensions[n].onExtensionLoaded then extensions[n].onExtensionLoaded() end end) end
check(#loadOrder == 9, 'all 9 modules load, got ' .. #loadOrder)
check(extensions.core_input_categories.perfsuite ~= nil, 'input category registered')
check(errors() == 0, 'no errors while loading')
local keyFile = jsonReadFile('/settings/inputmaps/keyboard_perfsuite.json')
check(keyFile and keyFile.bindings[1].control == 'f3' and keyFile.bindings[1].action == 'perfsuite_toggleMenu', 'F3 binding written to the user folder')
local actFile = jsonReadFile('/lua/ge/extensions/core/input/actions/perfsuite.json')
check(actFile and actFile.perfsuite_toggleMenu and actFile.perfsuite_toggleMenu.cat == 'perfsuite', 'menu action written to the user folder')
fire('onClientPostStartMission', 'levels/test/main.level.json')
check(#toasts == 1 and toasts[1].msg:find('F3'), 'a toast says the suite loaded')
perfsuite_main.toggleMenu()
check(perfsuite_menu.isOpen(), 'toggleMenu opens the menu')
frames(20)
perfsuite_main.toggleMenu()
check(not perfsuite_menu.isOpen(), 'toggleMenu closes it again')
frames(20)
imState.keyDown = 572
frames(1)
check(perfsuite_menu.isOpen(), 'F3 backup check opens the menu')
imState.keyDown = 572
perfsuite_main.toggleMenu()
frames(1)
check(perfsuite_menu.isOpen(), 'one F3 press seen twice only toggles once')
frames(20)
perfsuite_main.toggleMenu()
check(not perfsuite_menu.isOpen(), 'and it closes on the next press')
frames(20)
frames(5)

-- ---------------------------------------------------------------- 2. LOD presets
local C, L = perfsuite_config, perfsuite_lod
check(near(tsVars['$pref::TS::detailAdjust'], 1.0), 'Balanced leaves mesh detail at the game value')
C.applyLodPreset('Ultra')
check(near(tsVars['$pref::TS::detailAdjust'], 5.0), 'Ultra sets mesh detail to 5x, got ' .. tostring(tsVars['$pref::TS::detailAdjust']))
check(near(tsVars['$pref::Terrain::lodScale'], 0.5), 'Ultra halves terrain screen error, got ' .. tostring(tsVars['$pref::Terrain::lodScale']))
check(near(scenetree.findObject('theLevelInfo')._fields.visibleDistance, 1500), 'Ultra draw distance 1.5x')
check(near(grass._fields.radius, 262.5) and near(grass._fields.dissolveRadius, 175), 'Ultra grass distance 1.75x')
check(near(sky._fields.shadowDistance, 640), 'Ultra shadow distance 1.6x, got ' .. tostring(sky._fields.shadowDistance))
check(sky._fields.numSplits == 4, 'Ultra uses 4 shadow cascades')
check(L.status.meshDetail.found and L.status.meshDetail.active, 'mesh detail reported active')

C.applyLodPreset('Performance')
check(near(tsVars['$pref::TS::detailAdjust'], 0.75), 'Performance uses the original base, not Ultra value (no compounding)')
check(near(grass._fields.radius, 105), 'Performance grass distance from original radius, got ' .. tostring(grass._fields.radius))
check(near(tsVars['$pref::GroundCover::densityScale'], 0.6), 'Performance grass density 0.6')

C.applyLodPreset('Balanced')
check(near(tsVars['$pref::TS::detailAdjust'], 1.0) and near(grass._fields.radius, 150) and sky._fields.numSplits == 3, 'Balanced restores every game value')

-- one slider, then turning the LOD mod off
C.set('lod', 'meshDetail', 3.0)
check(near(tsVars['$pref::TS::detailAdjust'], 3.0), 'single slider applies live')
C.set('lod', 'meshDetail', 99)
check(near(C.get('lod', 'meshDetail'), 8.0), 'slider value clamped to 8')
C.set('lod', 'enabled', false)
check(near(tsVars['$pref::TS::detailAdjust'], 1.0), 'turning LOD off restores the game value')
C.set('lod', 'enabled', true)
check(near(tsVars['$pref::TS::detailAdjust'], 8.0), 'turning LOD back on reapplies')

-- the game resets a pref (for example after the player changes a graphics option)
tsVars['$pref::TS::detailAdjust'] = 1.5
frames(130, 1 / 60) -- a bit over 2 seconds
check(near(tsVars['$pref::TS::detailAdjust'], 12.0), 'watchdog takes the new game value as base and reapplies (1.5 x 8), got ' .. tostring(tsVars['$pref::TS::detailAdjust']))

-- missing variable on a future game version
tsVars['$pref::Terrain::lodScale'] = nil
L.apply('terrainDetail')
check(L.status.terrainDetail.found == false, 'missing terrain variable reported as not found')
tsVars['$pref::Terrain::lodScale'] = 1.0

-- quitting restores the game's values, so they aren't saved as ours
fire('onExtensionUnloaded')
check(near(tsVars['$pref::TS::detailAdjust'], 1.5), 'unload restores mesh detail to the game value')

-- game saved our value and was restarted without us restoring (crash): base file prevents compounding
C.applyLodPreset('Ultra')
local applied = tsVars['$pref::TS::detailAdjust']
local L2 = assert(loadfile(MOD .. '/lua/ge/extensions/perfsuite/lod.lua'))()
extensions.perfsuite_lod = L2
L2.onExtensionLoaded()
check(near(tsVars['$pref::TS::detailAdjust'], applied), 'after a crash and restart the value is not multiplied again, got ' .. tostring(tsVars['$pref::TS::detailAdjust']))
L2.restoreAll()
check(near(tsVars['$pref::TS::detailAdjust'], 1.5), 'and the true original is still known after a restart')
L = L2

-- ---------------------------------------------------------------- 3. config and profiles
C.applyLodPreset('Quality')
local okSave = C.saveProfile('My Setup!!')
check(okSave, 'profile saved')
local list = C.listProfiles()
check(#list == 1 and list[1] == 'My Setup', 'profile listed with a cleaned name, got ' .. tostring(list[1]))
C.applyLodPreset('Performance')
check(C.loadProfile('My Setup') and C.get('lod', 'preset') == 'Quality', 'profile loads back')

local share = C.exportString()
check(share:sub(1, 11) == 'PERFSUITE1:', 'export string has a header')
C.resetAll()
check(C.importString(share) and C.get('lod', 'preset') == 'Quality', 'shared settings import')
local evil = 'PERFSUITE1:' .. json.encode({ perfsuiteProfile = 1, lod = { meshDetail = 1e9, preset = 'Hacked', extra = 'x' }, menu = { opacity = 0 }, dlss = { frameGen = '9x' } })
check(C.importString(evil), 'odd profile still imports the safe parts')
check(near(C.get('lod', 'meshDetail'), 8.0) and C.get('lod', 'preset') == 'Balanced' and C.get('lod', 'extra') == nil, 'odd values clamped, unknown keys dropped')
check(C.get('dlss', 'frameGen') == 'off', 'unknown frame gen value falls back to off')
check(not C.importString('hello'), 'random clipboard text refused')
check(not C.importString(('x'):rep(30000)), 'huge clipboard text refused')

-- config persists
C.set('menu', 'accent', 'orange')
frames(60)
local onDisk = jsonReadFile('/settings/perfsuite/config.json')
check(onDisk and onDisk.menu.accent == 'orange', 'config saved to disk within a second')

-- ---------------------------------------------------------------- 4. game settings
local G = perfsuite_gamesettings
G.discover()
check(G.keys.antialias == 'GraphicAntialias' and G.keys.renderScale == 'GraphicRenderScale', 'game settings found by name')
check(G.isDlssActive() == true, 'DLSS detected as active')
gameSettings.GraphicAntialias = 4
check(G.isDlssActive() == true, 'GraphicAntialias 4 reads as DLSS (seen on 0.41)')
gameSettings.GraphicAntialias = 9
check(G.isDlssActive() == nil, 'an unknown number is "can\'t tell", not "off"')
gameSettings.GraphicAntialias = 'SMAA'
check(G.isDlssActive() == false, 'another named mode reads as off')
gameSettings.GraphicAntialias = 'dlss'
check(G.describe('antialias') == 'GraphicAntialias = dlss', 'raw setting shown for the menu')
local rs, unit = G.getRenderScale()
check(near(rs, 1.0) and unit == 'percent', 'render scale read as percent')
G.setRenderScale(0.5)
check(gameSettings.GraphicRenderScale == 50, 'render scale written in the game\'s unit')

local realGetState = settings.getState
settings.getState = nil
jsonWriteFile('/settings/cloud/settings.json', { GraphicAntialias = 4, GraphicResolutionScaling = 100, GraphicUpscalerSharpness = 75 })
gameSettings.GraphicResolutionScaling = 100
G.discover()
check(G.keys.antialias == 'GraphicAntialias' and G.keys.renderScale == 'GraphicResolutionScaling', 'setting names learned from the settings file, got ' .. tostring(G.keys.renderScale))
settings.getState = realGetState
gameSettings.GraphicResolutionScaling = nil
os.remove(realPath('/settings/cloud/settings.json'))
gameSettings.GraphicRenderScale = 100
G.discover()
check(G.keys.renderScale == 'GraphicRenderScale', 'back to the stand-in names')

-- ---------------------------------------------------------------- 5. menu on every tab
local menu = perfsuite_menu
menu.setOpen(true)
for _, tab in ipairs({ 'dlss', 'reflex', 'lod', 'overlay', 'profiles', 'about' }) do
  C.set('menu', 'tab', tab)
  frames(15)
end
check(imState.begins == imState.ends, 'every ImGui Begin has an End')
check(imState.vars == 0 and imState.colors == 0, 'style stack balanced (vars ' .. imState.vars .. ', colors ' .. imState.colors .. ')')
check(errors() == 0, 'no errors while drawing every tab')

-- clicking through the menu
C.set('menu', 'tab', 'lod')
imState.clicks['Ultra##lodpresetUltra'] = true
frames(2)
check(C.get('lod', 'preset') == 'Ultra' and near(tsVars['$pref::TS::detailAdjust'], 7.5), 'clicking Ultra in the menu applies it (1.5 x 5)')
imState.sliders['Mesh detail##lodmeshDetail'] = 2.0
frames(2)
check(C.get('lod', 'preset') == 'Custom' and near(tsVars['$pref::TS::detailAdjust'], 3.0), 'dragging a slider switches to Custom and applies')
C.set('menu', 'tab', 'dlss')
imState.clicks['Performance##dlssmodePerformance'] = true
frames(2)
check(gameSettings.GraphicRenderScale == 50 and C.get('dlss', 'mode') == 'Performance', 'DLSS Performance sets 50% render resolution')
imState.clicks['3x##zipfg3x'] = true
frames(2)
check(gameSettings.BeamNGNativeFG == 3, 'picking 3x sets Zip\'s frame generation to 3')
imState.sliders['Intensity##zipstrength'] = 0.5
frames(2)
check(gameSettings.BeamNGNativeNRStrength == 50, 'DLSS 5 intensity written in Zip\'s percent unit')
imState.sliders['Neural rendering##zipnr'] = false
frames(2)
check(gameSettings.BeamNGNativeNR == false, 'neural rendering switch writes Zip\'s setting')
gameSettings.BeamNGNativeNR = true
C.set('menu', 'tab', 'profiles')
imState.clicks['Copy my settings##psCopy'] = true
frames(2)
check(type(imState.clipboard) == 'string' and imState.clipboard:find('^PERFSUITE1:'), 'copy puts settings on the clipboard')
C.set('menu', 'tab', 'about')
imState.clicks['Run diagnostics##psDiag'] = true
frames(2)
local diag = jsonReadFile('/settings/perfsuite/diagnostics.json')
check(diag and diag.gameVersion == '0.41.0.0' and diag.classes.GroundCover.count == 1, 'diagnostics report written')
check(diag and diag.prefs['$pref::TS::detailAdjust'] ~= nil, 'diagnostics lists LOD variables')

-- closing animates out and stops drawing (overlay off so only the menu counts)
C.set('overlay', 'enabled', false)
menu.setOpen(false)
local before = imState.begins
frames(30)
local after = imState.begins
frames(5)
check(imState.begins == after and after > before, 'menu fades out, then stops drawing')

-- ---------------------------------------------------------------- 6. native add-on link
local B = perfsuite_bridge
local req = jsonReadFile('/settings/perfsuite/native_request.json')
check(req and req.dlss and req.reflex, 'request file for the native add-on written')
check(B.connected == false and B.supports('reflex') == false, 'no add-on means nothing is offered')
for i = 1, 3 do
  jsonWriteFile('/settings/perfsuite/native_status.json', { frame = i, addonVersion = '0.2.0', api = 'd3d12', gpu = { name = 'RTX 5070' }, mods = { zipDlss5 = true, dlssLoaded = true },
    features = { reflex = true, frameGeneration = { supported = false, reason = 'Needs RTX 40 or newer' }, frameWarp = { supported = true, note = 'Press F8 to switch it.' } },
    frameWarp = { installed = true, live = true, enabled = true, latencyReduction = 0, edgeBlur = 1.5, cleanWarp = 2, withFrameGen = true }, reflexRunning = true,
    stats = { pcLatencyMs = 12.5, outputWidth = 2560, outputHeight = 1440, presentedFps = 144, frameGenActive = true } })
  frames(20)
end
check(B.connected and B.supports('reflex') and not B.supports('frameGeneration'), 'add-on status read')
check(B.reason('frameGeneration') == 'Needs RTX 40 or newer', 'add-on reason passed to the menu')
check(B.supports('frameWarp') and B.note('frameWarp') == 'Press F8 to switch it.', 'add-on note passed to the menu')
gameSettings.GraphicAntialias = 7
check(perfsuite_gamesettings.isDlssActive() == true, 'DLSS counts as on when the add-on sees the DLSS library loaded')
gameSettings.GraphicAntialias = 'dlss'
for _, tab in ipairs({ 'dlss', 'reflex', 'about' }) do C.set('menu', 'tab', tab); menu.setOpen(true); frames(3) end
C.set('overlay', 'enabled', true); frames(3); C.set('overlay', 'enabled', false)
check(errors() == 0 and imState.vars == 0 and imState.colors == 0, 'menu and overlay draw the add-on status without errors')
C.set('menu', 'tab', 'reflex'); menu.setOpen(true); frames(3)
local seq0 = C.get('reflex', 'frameWarpSeq')
imState.sliders['Edge blur##fwedge'] = 2.0
frames(12)
local req2 = jsonReadFile('/settings/perfsuite/native_request.json')
check(req2.reflex.frameWarpEdgeBlur == 2 and req2.reflex.frameWarpSeq == seq0 + 1 and req2.reflex.frameWarp == true, 'Frame Warp edge blur sent with a new number and the current on/off')
imState.clicks['Off##fwclean0'] = true
frames(12)
req2 = jsonReadFile('/settings/perfsuite/native_request.json')
check(req2.reflex.frameWarpCleanWarp == 0 and req2.reflex.frameWarpSeq == seq0 + 2, 'clean warp choice sent')
frames(60 * 4)
check(B.connected == false, 'a status file that stops updating counts as disconnected')

-- overlay
C.set('overlay', 'enabled', true)
local b0 = imState.begins
frames(10)
check(imState.begins > b0 and imState.vars == 0 and imState.colors == 0, 'overlay draws with a balanced style stack')
check(perfsuite_overlay.fps > 50 and perfsuite_overlay.fps < 70, 'overlay measures about 60 FPS, got ' .. perfsuite_overlay.fps)

-- one broken part doesn't take the rest down
local realRender = perfsuite_overlay.render
perfsuite_overlay.render = function() error('boom') end
frames(3)
perfsuite_overlay.render = realRender
check(errors() > 0, 'errors are logged')

-- the overlay still draws when this game's ImGui lacks a window flag
local savedFlag = ui_imgui.WindowFlags_NoInputs
ui_imgui.WindowFlags_NoInputs = nil
local e0 = errors()
frames(3)
ui_imgui.WindowFlags_NoInputs = savedFlag
check(errors() == e0, 'overlay draws without the NoInputs flag')

-- Frame Warp's mouse option is sent with the other settings
C.set('menu', 'tab', 'reflex'); menu.setOpen(true)
for i = 1, 3 do
  jsonWriteFile('/settings/perfsuite/native_status.json', { frame = 1000 + i, addonVersion = '0.4.0', api = 'd3d12', gpu = { name = 'RTX 5070' },
    mods = { zipDlss5 = true }, features = { frameWarp = true, reflex = true },
    frameWarp = { installed = true, live = true, enabled = true, latencyReduction = 0, edgeBlur = 1.5, cleanWarp = 2, withFrameGen = true, mouseTurns = false },
    zipFrameGen = { logFound = true, seen = true, requested = 6, generated = 0, presents = 7200, working = 0 } })
  frames(20)
end
local seqM = C.get('reflex', 'frameWarpSeq')
imState.sliders['Use newest raw mouse input##fwmouse'] = true
frames(12)
local reqM = jsonReadFile('/settings/perfsuite/native_request.json')
check(reqM.reflex.frameWarpMouseTurns == true and reqM.reflex.frameWarpSeq == seqM + 1, 'raw mouse option sent to Frame Warp')
C.set('menu', 'tab', 'dlss'); frames(3)
check(errors() == e0, 'DLSS tab shows Zip\'s frame generation status without errors')

-- settings saved by version 1 start the overlay and get Frame Warp latency reduction 0.5
local old = jsonReadFile('/settings/perfsuite/config.json')
old.version = 1; old.overlay.enabled = false; old.reflex.frameWarpStrength = 0
jsonWriteFile('/settings/perfsuite/config.json', old)
C.load()
check(C.get('overlay', 'enabled') == true and C.get('reflex', 'frameWarpStrength') == 0.5 and C.data.version == 2, 'version 1 settings move to version 2 defaults')
old.version = 2; old.overlay.enabled = false
jsonWriteFile('/settings/perfsuite/config.json', old)
C.load()
check(C.get('overlay', 'enabled') == false, 'version 2 settings keep the overlay choice')

os.execute('rm -rf "' .. USERDIR .. '"')
print(string.format('%d passed, %d failed', passes, failures))
os.exit(failures == 0 and 0 or 1)
