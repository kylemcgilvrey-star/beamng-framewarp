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
  {key = 'grass', kind = 'grass', field = 'maxElements', min = 0, max = 2, step = 0.05, default = 1.0,
    label = 'Grass density', fmt = '%.0f%%', pct = true, group = 'Vegetation',
    help = 'How much grass and small plants are drawn. Lower it for a big fps gain in fields and forests. '
      .. 'The grass is rebuilt when you let go, which can pause the game for a moment.'},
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
local grassBase = {}       -- level name -> {object id -> its own maxElements}
local support = {}         -- console variable -> true/false: whether this BeamNG version has it (checked before we write it)
local status = {}          -- option key -> {state = 'ok'|'missing'|'failed'|'noLevel'|'none', note = text}
local grassDue = nil       -- when a grass change waits for the slider to settle
local OLD_GRASS_VAR = '$pref::GroundCover::densityScale'   -- 3.0.7 and older scaled this; it is put back
local lastCheck = 0
local message, messageAt = nil, 0

local clock = 0   -- advanced by update(dt), the game's own frame time
local function now() return clock end
local function say(m) message, messageAt = m, now() end

-- ---- engine access (each BeamNG version names these a little differently) ------------------------------------
-- Every accessor is tried in turn: one that exists but returns nothing must not hide the next one.
local function readers()
  local list = {}
  if TorqueScriptLua and TorqueScriptLua.getVar then list[#list + 1] = function(n) return TorqueScriptLua.getVar(n) end end
  if getConsoleVariable then list[#list + 1] = function(n) return getConsoleVariable(n) end end
  if VariableRegistry and VariableRegistry.get then list[#list + 1] = function(n) return VariableRegistry.get(n) end end
  return list
end

local function getVar(name)
  for _, read in ipairs(readers()) do
    local ok, v = pcall(read, name)
    local n = ok and tonumber(v) or nil
    if n then return n end
  end
  return nil
end

local function near(a, b) return a and b and math.abs(a - b) <= math.max(1e-3, math.abs(b) * 1e-3) end

-- Writes through every accessor there is, then reads the value back. Returns true only when the engine holds it.
local function setVar(name, v)
  local text = string.format('%.4f', v)
  local wrote = false
  if TorqueScriptLua and TorqueScriptLua.setVar then wrote = pcall(TorqueScriptLua.setVar, name, text) or wrote end
  if setConsoleVariable then wrote = pcall(setConsoleVariable, name, text) or wrote end
  if VariableRegistry and VariableRegistry.set then wrote = pcall(VariableRegistry.set, name, v) or wrote end
  if not wrote then return false end
  local back = getVar(name)
  if back == nil then return true end   -- nothing to read it back with: trust the write
  return near(back, v) == true
end

local function levelInfo()
  local ok, obj = pcall(function() return scenetree and scenetree.findObject and scenetree.findObject('theLevelInfo') end)
  return ok and obj or nil
end

local function levelName()
  local ok, n = pcall(function() return getMissionFilename and getMissionFilename() or '' end)
  return ok and n or ''
end

local function getField(obj, field)
  if not obj then return nil end
  local ok, v = pcall(function() return obj:getField(field, 0) end)
  local n = ok and tonumber(v) or nil
  if n then return n end
  ok, v = pcall(function() return obj[field] end)
  return ok and tonumber(v) or nil
end

-- Tells the object its fields changed, the way the World Editor does, so the engine rebuilds what depends on them.
local function refresh(obj)
  for _, m in ipairs({'postApply', 'inspectPostApply'}) do
    local ok, done = pcall(function()
      local f = obj[m]
      if type(f) == 'function' then f(obj) return true end
      return false
    end)
    if ok and done then return true end
  end
  return false
end

local function setField(obj, field, text)
  if not obj then return false end
  local ok = pcall(function() obj:setField(field, 0, text) end)
  if not ok then ok = pcall(function() obj[field] = text end) end
  if not ok then return false end
  refresh(obj)
  return true
end

-- GroundCover objects (grass and small plants) on the loaded map. Their maxElements field is what the World Editor
-- changes, and it takes effect when the object is refreshed; the global density preference only applies when grass
-- cells are rebuilt, which is why it seemed to do nothing.
local function groundCovers()
  local list = {}
  if not (scenetree and scenetree.findClassObjects) then return list end
  local ok, found = pcall(scenetree.findClassObjects, 'GroundCover')
  if not ok or type(found) ~= 'table' then return list end
  for _, n in pairs(found) do
    local obj = nil
    if type(n) == 'table' or type(n) == 'userdata' then obj = n
    else
      pcall(function()
        obj = scenetree.findObject(n)
        if not obj and tonumber(n) and scenetree.findObjectById then obj = scenetree.findObjectById(tonumber(n)) end
      end)
    end
    if obj then
      local id = tostring(n)
      pcall(function() if obj.getID then id = tostring(obj:getID()) end end)
      list[#list + 1] = {obj = obj, id = id}
    end
  end
  return list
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

local function fmt(n)
  if math.abs(n - math.floor(n + 0.5)) < 1e-6 then return string.format('%d', math.floor(n + 0.5)) end
  return string.format('%.2f', n)
end

local function setStatus(key, state, note) status[key] = {state = state, note = note} end

-- Does this BeamNG version have the variable? Asked before we ever write it, because writing an unknown name
-- creates a plain script variable that reads back fine and changes nothing in the engine.
local function supported(o)
  if support[o.var] == nil then support[o.var] = getVar(o.var) ~= nil end
  return support[o.var]
end

-- The game's own value of a console variable, recorded the first time we change it.
local function base(o)
  if saved.base[o.var] == nil then
    saved.base[o.var] = getVar(o.var) or (o.key == 'cull' and -1 or 1.0)
  end
  return saved.base[o.var]
end

-- What the engine should hold for a console variable option, or nil for "leave it alone".
local function target(o)
  if not saved.enabled then return nil end
  local v = value(o.key)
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

-- Older versions scaled the global grass density preference. Put the game's own value back once.
local function undoOldGrass()
  local b = saved.base[OLD_GRASS_VAR]
  if b == nil then return end
  if getVar(OLD_GRASS_VAR) ~= nil then setVar(OLD_GRASS_VAR, b) end
  saved.base[OLD_GRASS_VAR] = nil
  save()
end

local function applyVar(o, force)
  if not supported(o) then
    setStatus(o.key, 'missing', "This BeamNG version doesn't have this setting, so it's left out.")
    return 0
  end
  local t = target(o)
  if t == nil and saved.base[o.var] ~= nil then t = saved.base[o.var] end   -- switched off: restore
  local n = 0
  if t and (force or not near(getVar(o.var), t)) then
    if setVar(o.var, t) then n = 1
    else
      setStatus(o.key, 'failed', "The game didn't take this value. It may need a restart of BeamNG.")
      return 0
    end
  end
  local cur = getVar(o.var)
  if saved.enabled and cur and saved.base[o.var] ~= nil then
    setStatus(o.key, 'ok', 'In the game now: ' .. fmt(cur) .. " (BeamNG's own: " .. fmt(saved.base[o.var]) .. ')')
  else
    setStatus(o.key, 'ok', cur and ('In the game now: ' .. fmt(cur)) or nil)
  end
  return n
end

local function applyDraw(o, force)
  local name = levelName()
  local li = levelInfo()
  if name == '' or not li then setStatus(o.key, 'noLevel', 'Applies once a map is loaded.') return 0 end
  if levelBase[name] == nil then levelBase[name] = getField(li, o.field) end
  local lb = levelBase[name]
  if not lb then setStatus(o.key, 'missing', "This map doesn't let mods change its draw distance.") return 0 end
  local t = saved.enabled and lb * value(o.key) or lb
  local n = 0
  if force or not near(getField(li, o.field), t) then
    setField(li, o.field, string.format('%.2f', t))
    if not near(getField(li, o.field), t) then
      setStatus(o.key, 'failed', "The game didn't take this value on this map.")
      return 0
    end
    n = 1
  end
  setStatus(o.key, 'ok', string.format("This map: %d m (its own %d m)", math.floor(t + 0.5), math.floor(lb + 0.5)))
  return n
end

-- Grass is rebuilt when it changes, which costs a short pause, so it is only written when the value differs.
local function applyGrass(o)
  local name = levelName()
  if name == '' then setStatus(o.key, 'noLevel', 'Applies once a map is loaded.') return 0 end
  local list = groundCovers()
  if #list == 0 then setStatus(o.key, 'none', 'This map has no grass objects to change.') return 0 end
  grassBase[name] = grassBase[name] or {}
  local bases = grassBase[name]
  local v = saved.enabled and value(o.key) or 1
  local n, failed = 0, 0
  for _, g in ipairs(list) do
    if bases[g.id] == nil then bases[g.id] = getField(g.obj, o.field) end
    local b = bases[g.id]
    if b then
      local t = math.max(0, math.floor(b * v + 0.5))
      if getField(g.obj, o.field) ~= t then
        setField(g.obj, o.field, tostring(t))
        if getField(g.obj, o.field) == t then n = n + 1 else failed = failed + 1 end
      end
    else
      failed = failed + 1
    end
  end
  if failed > 0 and failed == #list then
    setStatus(o.key, 'failed', "The game didn't take this value for this map's grass.")
  else
    setStatus(o.key, 'ok', string.format('%d grass object%s on this map at %d%%', #list, #list == 1 and '' or 's',
      math.floor(v * 100 + 0.5)))
  end
  return n
end

-- Put our values back where the game reset them. force: also when they already match.
local function apply(force, skipGrass)
  local n = 0
  for _, o in ipairs(OPTIONS) do
    if o.kind == 'level' then n = n + applyDraw(o, force)
    elseif o.kind == 'grass' then
      if not skipGrass then n = n + applyGrass(o) end
    else n = n + applyVar(o, force) end
  end
  return n
end

-- ---- API used by the panel ------------------------------------------------------------------------------------
function M.options() return OPTIONS end
function M.presets() return PRESETS end
function M.resolve(key) return byKey[key] end

function M.state()
  local values, st = {}, {}
  for _, o in ipairs(OPTIONS) do
    values[o.key] = value(o.key)
    if status[o.key] then st[o.key] = {state = status[o.key].state, note = status[o.key].note} end
  end
  return {
    enabled = saved.enabled,
    values = values,
    status = st,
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
  if o.kind == 'grass' then
    grassDue = now() + 0.4      -- wait for the slider to settle: each change rebuilds the grass
    apply(true, true)
  else
    apply(true, grassDue ~= nil)
  end
  return true
end

-- Off: put the game's own values back once, then stop touching them (a graphics option may change them later).
local function switchOff()
  saved.enabled = false
  grassDue = nil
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
      if id == 'default' then switchOff() else saved.enabled = true; grassDue = nil; save(); apply(true) end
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
  for _, o in ipairs(OPTIONS) do if o.var then supported(o) end end   -- before anything is written this session
  pcall(undoOldGrass)
  apply(saved.enabled)
end

function M.update(dt)
  clock = clock + (tonumber(dt) or 0)
  if grassDue and now() >= grassDue then
    grassDue = nil
    applyGrass(byKey.grass)
  end
  if now() - lastCheck < 3 then return end
  lastCheck = now()
  if saved.enabled then apply(false, grassDue ~= nil) end
end

function M.levelLoaded()
  lastCheck = 0
  grassDue = nil
  apply(saved.enabled)
end

M._test = {setVar = setVar, getVar = getVar, apply = apply, saved = function() return saved end, levelBase = levelBase,
  grassBase = grassBase, status = function() return status end, support = support}
return M
