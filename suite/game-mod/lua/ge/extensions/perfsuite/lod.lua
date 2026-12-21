-- BeamNG Performance Suite: LOD and draw-distance overhaul.
-- Works only through the game's own variables and level objects, so it survives
-- game updates: every knob checks that its variable or field exists before it writes,
-- remembers the game's original value, and puts it back when you turn the knob back to 1.0,
-- turn the LOD mod off, or quit.
--
-- Two kinds of knob:
--   pref:   a TorqueScript $pref variable (global for the whole game)
--   object: a field on level objects (LevelInfo, GroundCover, the sun), set per map

local M = {}

local function U() return extensions.perfsuite_util end
local function C() return extensions.perfsuite_config end

local BASE_FILE = '/settings/perfsuite/lod_base.json'

-- mode: 'mult' writes base * value, 'inverse' writes base / value (for "screen error" style
-- variables where smaller means more detail), 'count' writes the value itself (0 = leave alone).
M.knobs = {
  { id = 'meshDetail', kind = 'pref', mode = 'mult', vars = { '$pref::TS::detailAdjust' },
    label = 'Mesh detail', hint = 'Buildings, props, trees and rocks. Higher keeps detailed models further away.' },
  { id = 'terrainDetail', kind = 'pref', mode = 'inverse', vars = { '$pref::Terrain::lodScale' },
    label = 'Terrain detail', hint = 'Higher keeps the ground detailed further away.' },
  { id = 'foliageDensity', kind = 'pref', mode = 'mult', vars = { '$pref::GroundCover::densityScale' }, max = 1.0,
    label = 'Grass and plant density', hint = 'Lower draws fewer grass clumps and small plants.' },
  { id = 'foliageDistance', kind = 'object', mode = 'mult', classes = { 'GroundCover' },
    fields = { 'radius', 'dissolveRadius', 'shapeCullRadius' },
    label = 'Grass and plant distance', hint = 'How far away grass and small plants are drawn.' },
  { id = 'drawDistance', kind = 'object', mode = 'mult', classes = { 'LevelInfo' }, names = { 'theLevelInfo' },
    fields = { 'visibleDistance' },
    label = 'Draw distance', hint = 'How far the map is drawn before it fades out.' },
  { id = 'shadowDistance', kind = 'object', mode = 'mult', classes = { 'ScatterSky', 'Sun' },
    fields = { 'shadowDistance' },
    label = 'Shadow distance', hint = 'How far from the camera sun shadows are drawn.' },
  { id = 'shadowCascades', kind = 'object', mode = 'count', classes = { 'ScatterSky', 'Sun' },
    fields = { 'numSplits' }, min = 1, max = 4,
    label = 'Shadow cascades', hint = 'More cascades give sharper shadows nearby and further away, at a GPU cost. 0 keeps the map value.' },
}

M.status = {}        -- knob id -> { found = bool, active = bool, var = name, base = n, applied = n, objects = n }
local prefBase = {}  -- var -> { base = n, applied = n }
local objOrig = {}   -- knob id -> objId -> field -> original number
local levelLoaded = false
local watchdog = 0

local function knobById(id)
  for _, k in ipairs(M.knobs) do if k.id == id then return k end end
end
M.knobById = knobById

-- ---------------------------------------------------------------- base values on disk
-- If the game saves our changed $pref value into its own settings, the next launch would
-- read our value as the "original". The file below remembers the true original and what we wrote.

local function loadBases()
  local t = U().readJson(BASE_FILE)
  if type(t) == 'table' and type(t.prefs) == 'table' then
    for var, v in pairs(t.prefs) do
      if type(v) == 'table' and type(v.base) == 'number' then prefBase[var] = { base = v.base, applied = v.applied } end
    end
  end
end

local function saveBases()
  U().ensureDir('/settings/perfsuite/')
  U().writeJson(BASE_FILE, { gameVersion = beamng_versionb, prefs = prefBase })
end

local function capturePrefBase(var)
  local cur = U().tsGetNumber(var)
  if cur == nil then return nil end
  local stored = prefBase[var]
  if stored then
    -- Current value is what we wrote last time (or the stored base): keep the stored base.
    if (stored.applied and math.abs(cur - stored.applied) < 1e-4) or math.abs(cur - stored.base) < 1e-4 then
      return stored.base
    end
    -- The game moved it to something else (a graphics preset changed): that is the new base.
  end
  prefBase[var] = { base = cur, applied = nil }
  saveBases()
  return cur
end

-- ---------------------------------------------------------------- pref knobs

local function targetFor(knob, base, value)
  local t
  if knob.mode == 'inverse' then t = base / math.max(value, 0.01)
  elseif knob.mode == 'count' then t = value
  else t = base * value end
  if knob.max then t = math.min(t, knob.max) end
  if knob.min then t = math.max(t, knob.min) end
  return t
end

local function isNeutral(knob, value)
  if knob.mode == 'count' then return value == 0 end
  return math.abs(value - 1.0) < 1e-3
end

local function applyPref(knob, value, enabled)
  local st = { found = false, active = false }
  for _, var in ipairs(knob.vars) do
    local base = capturePrefBase(var)
    if base then
      st.found, st.var, st.base = true, var, base
      if enabled and not isNeutral(knob, value) then
        local target = targetFor(knob, base, value)
        if U().tsSet(var, target) then
          prefBase[var].applied = target
          st.active, st.applied = true, target
        end
      else
        if prefBase[var].applied then
          U().tsSet(var, base)
          prefBase[var].applied = nil
        end
      end
      saveBases()
      break
    end
  end
  return st
end

-- ---------------------------------------------------------------- object knobs

local function objectsFor(knob)
  local list, seen = {}, {}
  local function add(o)
    if o then
      local id = U().objId(o)
      if not seen[id] then seen[id] = true; table.insert(list, o) end
    end
  end
  for _, cls in ipairs(knob.classes or {}) do
    for _, o in ipairs(U().findObjectsByClass(cls)) do add(o) end
  end
  for _, n in ipairs(knob.names or {}) do add(U().findObject(n)) end
  return list
end

local function applyObject(knob, value, enabled)
  local st = { found = false, active = false, objects = 0 }
  if not levelLoaded then st.waiting = true; return st end
  objOrig[knob.id] = objOrig[knob.id] or {}
  local origs = objOrig[knob.id]
  for _, obj in ipairs(objectsFor(knob)) do
    local id = U().objId(obj)
    origs[id] = origs[id] or {}
    local anyField = false
    for _, field in ipairs(knob.fields) do
      local orig = origs[id][field]
      if orig == nil then
        orig = U().getFieldNumber(obj, field)
        origs[id][field] = orig or false
      end
      if orig then
        anyField = true
        st.found = true
        st.base = st.base or orig
        if enabled and not isNeutral(knob, value) then
          local target = targetFor(knob, orig, value)
          if U().setField(obj, field, target) then st.active = true; st.applied = st.applied or target end
        else
          U().setField(obj, field, orig)
        end
      end
    end
    if anyField then st.objects = st.objects + 1 end
  end
  return st
end

-- ---------------------------------------------------------------- public

function M.apply(onlyId)
  local cfg = C().get('lod')
  for _, knob in ipairs(M.knobs) do
    if not onlyId or onlyId == knob.id then
      local value = cfg[knob.id]
      local ok, st = pcall(function()
        if knob.kind == 'pref' then return applyPref(knob, value, cfg.enabled) end
        return applyObject(knob, value, cfg.enabled)
      end)
      if ok then M.status[knob.id] = st
      else
        M.status[knob.id] = { found = false, active = false, error = tostring(st) }
        U().log('W', 'LOD knob ' .. knob.id .. ' failed: ' .. tostring(st))
      end
    end
  end
end

function M.restoreAll()
  for var, v in pairs(prefBase) do
    if v.applied then U().tsSet(var, v.base); v.applied = nil end
  end
  saveBases()
  if levelLoaded then
    for _, knob in ipairs(M.knobs) do
      if knob.kind == 'object' and objOrig[knob.id] then
        for _, obj in ipairs(objectsFor(knob)) do
          local o = objOrig[knob.id][U().objId(obj)]
          if o then for field, val in pairs(o) do if val then U().setField(obj, field, val) end end end
        end
      end
    end
  end
end

-- The game resets some $pref values when you change its own graphics options.
-- Every 2 seconds, put ours back if that happened.
function M.tick(dt)
  watchdog = watchdog + dt
  if watchdog < 2 then return end
  watchdog = 0
  local cfg = C().get('lod')
  if not cfg.enabled then return end
  for _, knob in ipairs(M.knobs) do
    if knob.kind == 'pref' then
      local st = M.status[knob.id]
      if st and st.active and st.var then
        local cur = U().tsGetNumber(st.var)
        if cur and math.abs(cur - (prefBase[st.var].applied or cur)) > 1e-4 then
          U().log('I', 'Game changed ' .. st.var .. ' to ' .. cur .. ', applying LOD settings again')
          M.apply(knob.id)
        end
      end
    end
  end
end

function M.onLevelLoaded()
  levelLoaded = true
  objOrig = {}
  M.apply()
end

function M.onLevelUnloaded()
  levelLoaded = false
  objOrig = {}
end

function M.onSettingsChanged() watchdog = 2 end

function M.onExtensionLoaded()
  loadBases()
  levelLoaded = (scenetree and U().findObject('theLevelInfo') ~= nil) or false
  M.apply()
  C().onChange('lod', function(section, key)
    if section == 'lod' or section == '*' then
      if key == '*' or key == 'enabled' or key == nil then M.apply() else M.apply(key) end
    end
  end)
end

function M.onExtensionUnloaded() M.restoreAll() end

return M
