-- Frame Warp for BeamNG: LOD and detail settings. Unofficial community mod.
--
-- Changes the engine's level-of-detail values live (object LOD bias, small-object culling, terrain and detail-texture
-- distance, grass density, draw distance) and keeps them applied: BeamNG resets some of them whenever a graphics
-- option changes or a level loads, so they are checked every few seconds and put back.
--
-- The menu itself is drawn by frameWarpPanel (Ctrl+F3, or the LOD tab in the F3 panel); this file holds the values.

local M = {}
local TAG = 'frameWarpLod'
local FILE = '/settings/framewarp/lod.json'

-- kind: 'var' = engine console variable, 'level' = a field of the level's LevelInfo object.
-- scale: shown to the player as a multiple of the game's own value (1.0x = unchanged).
local OPTIONS = {
  {key = 'detail', var = '$pref::TS::detailAdjust', kind = 'var', min = 0.5, max = 8, step = 0.25, default = 1.0,
    label = 'Object detail', fmt = '%.2fx', group = 'Objects',
    help = 'How far cars, buildings and props keep their detailed models. Higher means less pop-in and costs fps.'},
  {key = 'cull', var = '$pref::TS::smallestVisiblePixelSize', kind = 'var', min = -1, max = 12, step = 1, default = -1,
    label = 'Hide tiny objects', fmt = '%d px', zeroText = 'Off', offAt = -1, group = 'Objects',
    help = 'Stops drawing objects smaller than this many pixels. Off draws everything; 2 to 4 saves fps on busy maps.'},
  {key = 'terrain', var = '$pref::Terrain::lodScale', kind = 'var', min = 0.25, max = 2, step = 0.05, default = 1.0,
    label = 'Terrain detail', fmt = '%.2fx', inverse = true, group = 'Terrain',
    help = 'How sharp distant terrain shapes are. Higher is sharper hills and roads in the distance and costs fps.'},
  {key = 'terrainTex', var = '$pref::Terrain::detailScale', kind = 'var', min = 0.25, max = 4, step = 0.25, default = 1.0,
    label = 'Terrain texture distance', fmt = '%.2fx', group = 'Terrain',
    help = 'How far the ground keeps its close-up detail textures.'},
  {key = 'grass', var = '$pref::GroundCover::densityScale', kind = 'var', min = 0, max = 2, step = 0.05, default = 1.0,
    label = 'Grass density', fmt = '%.0f%%', pct = true, group = 'Vegetation',
    help = 'How much grass and small plants are drawn. Lower it for a big fps gain in fields and forests.'},
  {key = 'draw', kind = 'level', field = 'visibleDistance', min = 0.5, max = 3, step = 0.1, default = 1.0,
    label = 'Draw distance', fmt = '%.1fx', group = 'View',
    help = "How far the map is drawn, as a multiple of the level's own distance. Applies to the level you're on."},
}
local byKey = {}
for _, o in ipairs(OPTIONS) do byKey[o.key] = o end

local PRESETS = {
  {id = 'performance', name = 'Performance', desc = 'More fps, earlier pop-in',
    values = {detail = 0.75, cull = 3, terrain = 0.75, terrainTex = 0.75, grass = 0.5, draw = 0.8}},
  {id = 'default', name = 'Game default', desc = "BeamNG's own values",
    values = {detail = 1.0, cull = -1, terrain = 1.0, terrainTex = 1.0, grass = 1.0, draw = 1.0}},
  {id = 'sharp', name = 'Sharper', desc = 'Less pop-in, small fps cost',
    values = {detail = 2.0, cull = -1, terrain = 1.5, terrainTex = 2.0, grass = 1.0, draw = 1.3}},
  {id = 'ultra', name = 'Ultra', desc = 'Least pop-in, for fast GPUs',
    values = {detail = 5.0, cull = -1, terrain = 2.0, terrainTex = 3.0, grass = 1.25, draw = 1.8}},
}

-- Saved: what the player picked (multiples of the game's own values) and the game's values from before we changed them.
local saved = {enabled = false, values = {}, base = {}}
local levelBase = {}       -- level name -> the level's own visibleDistance
local lastCheck = 0
local message, messageAt = nil, 0

local clock = 0   -- advanced by update(dt), the game's own frame time
local function now() return clock end
local function say(m) message, messageAt = m, now() end

-- ---- engine access (each BeamNG version names these a little differently) ------------------------------------
local function getVar(name)
  local ok, v = pcall(function()
    if TorqueScriptLua and TorqueScriptLua.getVar then return TorqueScriptLua.getVar(name) end
    if getConsoleVariable then return getConsoleVariable(name) end
    if VariableRegistry and VariableRegistry.get then return VariableRegistry.get(name) end
    return nil
  end)
  return ok and tonumber(v) or nil
end

local function setVar(name, v)
  local text = string.format('%.4f', v)
  local ok, done = pcall(function()
    if TorqueScriptLua and TorqueScriptLua.setVar then TorqueScriptLua.setVar(name, text) return true end
    if setConsoleVariable then setConsoleVariable(name, text) return true end
    if VariableRegistry and VariableRegistry.set then VariableRegistry.set(name, v) return true end
    return false
  end)
  return ok and done
end

local function levelInfo()
  local ok, obj = pcall(function() return scenetree and scenetree.findObject and scenetree.findObject('theLevelInfo') end)
  return ok and obj or nil
end

local function levelName()
  local ok, n = pcall(function() return getMissionFilename and getMissionFilename() or '' end)
  return ok and n or ''
end

local function getLevelField(field)
  local li = levelInfo()
  if not li then return nil end
  local ok, v = pcall(function() return li:getField(field, 0) end)
  return ok and tonumber(v) or nil
end

local function setLevelField(field, v)
  local li = levelInfo()
  if not li then return false end
  return pcall(function()
    li:setField(field, 0, string.format('%.2f', v))
    if li.postApply then li:postApply() end
  end)
end

-- ---- values --------------------------------------------------------------------------------------------------
local function clamp(o, v)
  v = tonumber(v)
  if not v or v ~= v then return nil end
  if v < o.min then v = o.min elseif v > o.max then v = o.max end
  if o.step and o.step > 0 then v = o.min + math.floor((v - o.min) / o.step + 0.5) * o.step end
  return v
end

local function value(key)
  local o = byKey[key]
  local v = saved.values[key]
  if v == nil then return o.default end
  return v
end

-- The game's own value of a console variable, recorded the first time we change it.
local function base(o)
  if saved.base[o.var] == nil then
    local cur = getVar(o.var)
    saved.base[o.var] = cur or (o.key == 'cull' and -1 or 1.0)
  end
  return saved.base[o.var]
end

-- What the engine should hold for an option, or nil for "leave it alone".
local function target(o)
  if not saved.enabled then return nil end
  local v = value(o.key)
  if o.kind == 'level' then
    local lb = levelBase[levelName()]
    return lb and lb * v or nil
  end
  if o.key == 'cull' then return v end                 -- pixels, not a multiple
  local b = base(o)
  if b == 0 then b = 1 end
  if o.inverse then return b / v end                   -- terrain lodScale: lower is sharper
  return b * v
end

local function save()
  pcall(jsonWriteFile, FILE, saved, true)
end

local function load()
  if not (FS and FS:fileExists(FILE)) then return end
  local ok, data = pcall(jsonReadFile, FILE)
  if not ok or type(data) ~= 'table' then return end
  saved.enabled = data.enabled == true
  saved.values = {}
  if type(data.values) == 'table' then
    for k, v in pairs(data.values) do
      local o = byKey[k]
      if o then saved.values[k] = clamp(o, v) end
    end
  end
  saved.base = {}
  if type(data.base) == 'table' then
    for k, v in pairs(data.base) do if type(k) == 'string' and tonumber(v) then saved.base[k] = tonumber(v) end end
  end
end

local function near(a, b) return a and b and math.abs(a - b) <= math.max(1e-3, math.abs(b) * 1e-3) end

-- Put our values back where the game reset them. force: also when they already match.
local function apply(force)
  local n = 0
  for _, o in ipairs(OPTIONS) do
    if o.kind == 'level' then
      local name = levelName()
      if name ~= '' and levelInfo() then
        if levelBase[name] == nil then levelBase[name] = getLevelField(o.field) end
        local t = target(o)
        if t == nil and levelBase[name] then t = levelBase[name] end   -- switched off: back to the level's own
        if t and (force or not near(getLevelField(o.field), t)) then
          if setLevelField(o.field, t) then n = n + 1 end
        end
      end
    else
      local t = target(o)
      if t == nil and saved.base[o.var] ~= nil then t = saved.base[o.var] end   -- switched off: restore
      if t and (force or not near(getVar(o.var), t)) then
        if setVar(o.var, t) then n = n + 1 end
      end
    end
  end
  return n
end

-- ---- API used by the panel ------------------------------------------------------------------------------------
function M.options() return OPTIONS end
function M.presets() return PRESETS end
function M.resolve(key) return byKey[key] end

function M.state()
  local values = {}
  for _, o in ipairs(OPTIONS) do values[o.key] = value(o.key) end
  return {
    enabled = saved.enabled,
    values = values,
    available = (TorqueScriptLua ~= nil) or (getConsoleVariable ~= nil) or (VariableRegistry ~= nil),
    level = levelName() ~= '',
    message = (message and now() - messageAt < 6) and message or nil,
  }
end

function M.set(key, v)
  local o = byKey[key]
  if not o then log('W', TAG, 'Ignored LOD value for ' .. tostring(key)) return false end
  v = clamp(o, v)
  if v == nil then return false end
  saved.values[key] = v
  if not saved.enabled then saved.enabled = true end
  save()
  apply(true)
  return true
end

-- Off: put the game's own values back once, then stop touching them (a graphics option may change them later).
local function switchOff()
  saved.enabled = false
  apply(true)
  saved.base = {}
  save()
end

function M.setEnabled(on)
  if on then
    saved.enabled = true
    save()
    apply(true)
  else
    switchOff()
  end
  say(saved.enabled and 'LOD settings on' or "LOD settings off: the game's own values are back")
end

function M.toggleEnabled() M.setEnabled(not saved.enabled) end

function M.applyPreset(id)
  for _, p in ipairs(PRESETS) do
    if p.id == id then
      for k, v in pairs(p.values) do saved.values[k] = clamp(byKey[k], v) end
      if id == 'default' then switchOff() else saved.enabled = true; save(); apply(true) end
      say('LOD preset: ' .. p.name)
      return true
    end
  end
  return false
end

function M.reset() return M.applyPreset('default') end

-- ---- hooks (called by frameWarpPanel, so one extension drives both) --------------------------------------------
function M.init()
  pcall(load)
  if saved.enabled then apply(true) end
end

function M.update(dt)
  clock = clock + (tonumber(dt) or 0)
  if now() - lastCheck < 3 then return end
  lastCheck = now()
  if saved.enabled then apply(false) end
end

function M.levelLoaded()
  lastCheck = 0
  if saved.enabled then apply(true) end
end

M._test = {setVar = setVar, getVar = getVar, apply = apply, saved = function() return saved end, levelBase = levelBase}
return M
