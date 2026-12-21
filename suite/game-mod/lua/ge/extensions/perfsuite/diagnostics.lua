-- BeamNG Performance Suite: diagnostics.
-- Writes <user folder>/settings/perfsuite/diagnostics.json with what this game version
-- exposes: which LOD variables and level fields exist, which graphics settings were found,
-- which ImGui functions are available, and anything else bound to the menu key.
-- Nothing is changed by running it.

local M = {}

local im = ui_imgui
local function U() return extensions.perfsuite_util end
local function C() return extensions.perfsuite_config end
local function L() return extensions.perfsuite_lod end
local function G() return extensions.perfsuite_gamesettings end
local function B() return extensions.perfsuite_bridge end

M.FILE = '/settings/perfsuite/diagnostics.json'
M.lastRun = nil

-- Extra $pref names worth knowing about, beyond the ones the LOD mod uses.
local EXTRA_PREFS = {
  '$pref::TS::detailAdjust', '$pref::TS::smallestVisiblePixelSize', '$pref::TS::skipRenderDLs',
  '$pref::TS::skipLoadDLs', '$pref::Terrain::lodScale', '$pref::Terrain::detailScale',
  '$pref::GroundCover::densityScale', '$pref::Shadows::textureScalar', '$pref::Shadows::filterMode',
  '$pref::Shadows::disable', '$pref::lightManager::sgMaxLights', '$pref::Video::displayDevice',
  '$pref::Video::mode', '$pref::Video::disableVerticalSync', '$pref::Video::defaultFenceCount',
  '$pref::Reflect::refractTexScale', '$pref::Water::disableTrueReflections',
  '$pref::Forest::smForceImposters', '$pref::imposter::canShadow', '$pref::windEffectRadius',
}

local CLASSES = { 'LevelInfo', 'GroundCover', 'ScatterSky', 'Sun', 'Forest', 'TerrainBlock', 'TSStatic', 'TimeOfDay' }
local FIELDS = {
  LevelInfo = { 'visibleDistance', 'visibleGhostDistance', 'nearClip', 'fogDensity' },
  GroundCover = { 'radius', 'dissolveRadius', 'shapeCullRadius', 'maxElements', 'gridSize' },
  ScatterSky = { 'shadowDistance', 'numSplits', 'logWeight', 'texSize', 'fadeStartDistance', 'lastSplitTerrainOnly', 'castShadows' },
  Sun = { 'shadowDistance', 'numSplits', 'logWeight', 'texSize', 'fadeStartDistance', 'castShadows' },
  Forest = { 'lodReflectScalar' },
  TerrainBlock = { 'screenError', 'lightMapSize', 'baseTexSize' },
}

local IMGUI_FUNCS = { 'Begin', 'End', 'Button', 'Checkbox', 'SliderFloat', 'SliderInt', 'PlotLines', 'PlotLines1',
  'BeginTabBar', 'BeginTabItem', 'PushStyleVar1', 'PushStyleVar2', 'PushStyleColor2', 'SetTooltip', 'IsItemHovered',
  'InputText', 'ArrayChar', 'ArrayFloat', 'FloatPtr', 'BoolPtr', 'GetIO', 'SetNextWindowPos', 'SetNextWindowSize', 'BeginChild1' }

local function findKeyBindings(keyName)
  local hits = {}
  local seen = {}
  local function walk(t, depth, path)
    if depth > 6 or type(t) ~= 'table' or seen[t] then return end
    seen[t] = true
    if type(t.control) == 'string' and t.control:lower() == keyName and t.action then
      table.insert(hits, tostring(t.action))
    end
    for k, v in pairs(t) do if type(v) == 'table' then walk(v, depth + 1, path .. '.' .. tostring(k)) end end
  end
  pcall(function() walk(extensions.core_input_bindings and extensions.core_input_bindings.bindings, 0, 'bindings') end)
  return hits
end

function M.run()
  local r = {
    suiteVersion = '0.1.0',
    gameVersion = beamng_versionb or beamng_version or 'unknown',
    time = os.date and os.date('!%Y-%m-%dT%H:%M:%SZ') or nil,
    prefs = {}, classes = {}, settingsFound = {}, imgui = {}, menuKeyAlsoUsedBy = {},
  }
  for _, var in ipairs(EXTRA_PREFS) do
    local v = U().tsGet(var)
    r.prefs[var] = (v == nil) and '(no TorqueScript API)' or ((v == '') and '(not defined)' or v)
  end
  for _, cls in ipairs(CLASSES) do
    local objs = U().findObjectsByClass(cls)
    local entry = { count = #objs, fields = {} }
    local first = objs[1]
    if first and FIELDS[cls] then
      for _, f in ipairs(FIELDS[cls]) do
        local v = U().getField(first, f)
        entry.fields[f] = v == nil and '(missing)' or tostring(v)
      end
    end
    r.classes[cls] = entry
  end
  r.levelInfoByName = U().findObject('theLevelInfo') ~= nil
  pcall(function() G().discover() end)
  for role, key in pairs(G().keys) do r.settingsFound[role] = { key = key, value = tostring(G().get(role)) } end
  r.settingsKeyCount = G().allKeys and #G().allKeys or 0
  r.settingsFiles = G().filesFound
  -- Graphics-looking setting names, so new names can be added after a game update.
  r.graphicsSettings = {}
  for _, k in ipairs(G().allKeys or {}) do
    local lk = k:lower()
    if lk:find('graphic') or lk:find('render') or lk:find('antialias') or lk:find('upscal') or lk:find('sharp')
      or lk:find('fps') or lk:find('shadow') or lk:find('lod') or lk:find('detail') or lk:find('vsync') then
      local ok, v = pcall(settings.getValue, k)
      r.graphicsSettings[k] = ok and tostring(v) or '?'
    end
  end
  for _, f in ipairs(IMGUI_FUNCS) do r.imgui[f] = im and im[f] ~= nil or false end
  r.menuKeyAlsoUsedBy = findKeyBindings('f3')
  r.lodStatus = U().deepcopy(L().status)
  r.nativeAddon = { connected = B().connected, status = B().status }
  U().ensureDir('/settings/perfsuite/')
  U().writeJson(M.FILE, r)
  M.lastRun = r
  U().log('I', 'Diagnostics written to ' .. M.FILE)
  return r
end

-- Runs once automatically the first time a map loads on a new game version.
function M.onLevelLoaded()
  local prev = U().readJson(M.FILE)
  local ver = beamng_versionb or beamng_version or 'unknown'
  if not prev or prev.gameVersion ~= ver then U().try('diagnostics', M.run) end
end

return M
