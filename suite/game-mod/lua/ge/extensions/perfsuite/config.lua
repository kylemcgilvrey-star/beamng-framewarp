-- BeamNG Performance Suite: settings, presets and profiles.
-- Settings live in <user folder>/settings/perfsuite/config.json.
-- Everything read from disk or the clipboard is checked against the schema below:
-- unknown keys are dropped, wrong types fall back to defaults, numbers are clamped.

local M = {}

local function U() return extensions.perfsuite_util end

M.DIR = '/settings/perfsuite/'
M.FILE = M.DIR .. 'config.json'
M.PROFILE_DIR = M.DIR .. 'profiles/'
M.SCHEMA_VERSION = 2

-- LOD values are multipliers on the game's own values for the current map (1.0 = unchanged),
-- except shadowCascades which is a count (0 = leave the game's value).
M.defaults = {
  version = 2,
  menu = {
    accent = 'teal',        -- teal, blue, orange, green, pink
    opacity = 0.86,
    uiScale = 1.0,
    tab = 'lod',
    firstRunDone = false,
    keyFallback = true,     -- also open the menu on F3 through ImGui
  },
  lod = {
    enabled = true,
    preset = 'Balanced',
    meshDetail = 1.0,       -- buildings, props, trees, rocks (global mesh LOD bias)
    terrainDetail = 1.0,
    foliageDistance = 1.0,  -- grass and small plants (GroundCover)
    foliageDensity = 1.0,
    drawDistance = 1.0,     -- map view distance
    shadowDistance = 1.0,
    shadowCascades = 0,
  },
  dlss = {
    mode = 'Quality',       -- DLAA, Quality, Balanced, Performance, UltraPerformance, Custom
    renderScale = 0.67,
    sharpness = 0.25,
    frameGen = 'off',       -- off, 2x, 3x, 4x (needs the native add-on)
    rayReconstruction = false,
    modelPreset = 'default',
  },
  reflex = {
    mode = 'off',           -- off, on, boost (needs the native add-on)
    frameWarp = true,
    frameWarpStrength = 0.5,      -- BeamNG Frame Warp "latency reduction": 0 only smooths (no lower latency), 1 most
    frameWarpMouseTurns = false,  -- raw mouse turns (lowest latency, smears edges with BeamNG's eased cameras)
    frameWarpEdgeBlur = 1.5,      -- 0 off .. 2
    frameWarpCleanWarp = 2,       -- 0 off, 1 auto, 2 prefer for small turns
    frameWarpWithFrameGen = true, -- also warp frame-generated pictures
    frameWarpSeq = 0,             -- bumped on every change so the add-on sends it on
    fpsLimit = 0,           -- 0 = no limit
  },
  overlay = {
    enabled = true,
    fps = true,
    frametime = true,
    renderResolution = true,
    latency = true,
    gpuUsage = true,
    corner = 'topright',    -- topleft, topright, bottomleft, bottomright
  },
}

M.ranges = {
  ['menu.opacity'] = { 0.4, 1.0 },
  ['menu.uiScale'] = { 0.75, 1.5 },
  ['lod.meshDetail'] = { 0.25, 8.0 },
  ['lod.terrainDetail'] = { 0.25, 4.0 },
  ['lod.foliageDistance'] = { 0.25, 3.0 },
  ['lod.foliageDensity'] = { 0.0, 1.0 },
  ['lod.drawDistance'] = { 0.25, 3.0 },
  ['lod.shadowDistance'] = { 0.25, 3.0 },
  ['lod.shadowCascades'] = { 0, 4 },
  ['dlss.renderScale'] = { 0.33, 1.0 },
  ['dlss.sharpness'] = { 0.0, 1.0 },
  ['reflex.frameWarpStrength'] = { 0.0, 1.0 },
  ['reflex.frameWarpEdgeBlur'] = { 0.0, 2.0 },
  ['reflex.frameWarpCleanWarp'] = { 0, 2 },
  ['reflex.frameWarpSeq'] = { 0, 1e9 },
  ['reflex.fpsLimit'] = { 0, 1000 },
}

M.choices = {
  ['menu.accent'] = { teal = true, blue = true, orange = true, green = true, pink = true },
  ['menu.tab'] = { dlss = true, reflex = true, lod = true, overlay = true, profiles = true, about = true },
  ['lod.preset'] = { Performance = true, Balanced = true, Quality = true, Ultra = true, Custom = true },
  ['dlss.mode'] = { DLAA = true, Quality = true, Balanced = true, Performance = true, UltraPerformance = true, Custom = true },
  ['dlss.frameGen'] = { off = true, ['2x'] = true, ['3x'] = true, ['4x'] = true },
  ['dlss.modelPreset'] = { default = true, latest = true, K = true, L = true, M = true },
  ['reflex.mode'] = { off = true, on = true, boost = true },
  ['overlay.corner'] = { topleft = true, topright = true, bottomleft = true, bottomright = true },
}

M.lodPresets = {
  Performance = { meshDetail = 0.75, terrainDetail = 0.75, foliageDistance = 0.7, foliageDensity = 0.6, drawDistance = 0.8, shadowDistance = 0.6, shadowCascades = 2 },
  Balanced    = { meshDetail = 1.0,  terrainDetail = 1.0,  foliageDistance = 1.0, foliageDensity = 1.0, drawDistance = 1.0, shadowDistance = 1.0, shadowCascades = 0 },
  Quality     = { meshDetail = 2.0,  terrainDetail = 1.5,  foliageDistance = 1.3, foliageDensity = 1.0, drawDistance = 1.25, shadowDistance = 1.3, shadowCascades = 4 },
  Ultra       = { meshDetail = 5.0,  terrainDetail = 2.0,  foliageDistance = 1.75, foliageDensity = 1.0, drawDistance = 1.5, shadowDistance = 1.6, shadowCascades = 4 },
}

M.dlssModes = {
  { id = 'DLAA', label = 'DLAA', scale = 1.0 },
  { id = 'Quality', label = 'Quality', scale = 0.667 },
  { id = 'Balanced', label = 'Balanced', scale = 0.58 },
  { id = 'Performance', label = 'Performance', scale = 0.5 },
  { id = 'UltraPerformance', label = 'Ultra Perf.', scale = 0.333 },
  { id = 'Custom', label = 'Custom', scale = nil },
}

M.data = nil
local dirty, saveTimer = false, 0
local listeners = {}

-- Merge `src` into a copy of `def`, keeping only known keys of the right type.
local function sanitize(def, src, prefix)
  local out = {}
  for k, dv in pairs(def) do
    local path = prefix and (prefix .. '.' .. k) or k
    local sv = nil
    if type(src) == 'table' then sv = src[k] end
    if type(dv) == 'table' then
      out[k] = sanitize(dv, sv, path)
    elseif type(sv) == type(dv) then
      if type(dv) == 'number' then
        if sv ~= sv then sv = dv end -- NaN
        local r = M.ranges[path]
        if r then sv = math.max(r[1], math.min(r[2], sv)) end
        out[k] = sv
      elseif type(dv) == 'string' then
        local c = M.choices[path]
        if c and not c[sv] then out[k] = dv else out[k] = sv:sub(1, 64) end
      else
        out[k] = sv
      end
    else
      out[k] = dv
    end
  end
  return out
end
M.sanitize = sanitize

function M.load()
  local raw = U().readJson(M.FILE)
  M.data = sanitize(M.defaults, raw)
  -- Version 2 (Dec 21, 2026): the overlay starts on, and Frame Warp's latency reduction starts at 0.5
  -- (0 only smoothed between frames, which is why it didn't lower latency).
  if type(raw) == 'table' and (tonumber(raw.version) or 1) < 2 then
    M.data.overlay.enabled = true
    if (M.data.reflex.frameWarpStrength or 0) == 0 then M.data.reflex.frameWarpStrength = 0.5 end
    dirty, saveTimer = true, 0.5
  end
  M.data.version = M.SCHEMA_VERSION
  return M.data
end

function M.get(section, key)
  if not M.data then M.load() end
  local s = M.data[section]
  if key == nil then return s end
  return s and s[key]
end

-- Changes one value, clamps it, marks the file for saving and tells listeners.
function M.set(section, key, value)
  if not M.data then M.load() end
  local probe = { [section] = { [key] = value } }
  local def = { [section] = { [key] = M.defaults[section][key] } }
  local clean = sanitize(def, probe)[section][key]
  if M.data[section][key] == clean then return clean end
  M.data[section][key] = clean
  dirty = true
  saveTimer = 0.5
  for _, l in ipairs(listeners) do pcall(l.f, section, key, clean) end
  return clean
end

-- Registers a change listener under a name; registering the same name again replaces it,
-- so a Lua reload never leaves two copies of a module listening.
function M.onChange(name, f)
  for i, l in ipairs(listeners) do
    if l.name == name then listeners[i] = { name = name, f = f }; return end
  end
  table.insert(listeners, { name = name, f = f })
end

function M.save()
  if not M.data then return end
  U().ensureDir(M.DIR)
  U().writeJson(M.FILE, M.data)
  dirty = false
end

-- Saves at most every half second while sliders are being dragged.
function M.tick(dt)
  if dirty then
    saveTimer = saveTimer - dt
    if saveTimer <= 0 then M.save() end
  end
end

function M.resetAll()
  M.data = U().deepcopy(M.defaults)
  M.save()
  for _, l in ipairs(listeners) do pcall(l.f, '*', '*', nil) end
end

function M.applyLodPreset(name)
  local p = M.lodPresets[name]
  if not p then return end
  for k, v in pairs(p) do M.data.lod[k] = v end
  M.data.lod.preset = name
  dirty, saveTimer = true, 0.5
  for _, l in ipairs(listeners) do pcall(l.f, 'lod', '*', nil) end
end

-- ---------------------------------------------------------------- profiles

local SHARED_SECTIONS = { 'dlss', 'reflex', 'lod', 'overlay' }

local function cleanName(name)
  name = tostring(name or ''):gsub('[^%w %-_]', ''):gsub('^%s+', ''):gsub('%s+$', '')
  return name:sub(1, 40)
end
M.cleanProfileName = cleanName

function M.profileData()
  local d = { perfsuiteProfile = M.SCHEMA_VERSION }
  for _, s in ipairs(SHARED_SECTIONS) do d[s] = U().deepcopy(M.data[s]) end
  return d
end

-- Applies a profile table (from a file or a friend). Only the shared sections are used.
function M.applyProfile(t)
  if type(t) ~= 'table' or not t.perfsuiteProfile then return false, 'That is not a Performance Suite profile.' end
  for _, s in ipairs(SHARED_SECTIONS) do
    if type(t[s]) == 'table' then
      M.data[s] = sanitize(M.defaults[s], t[s], s)
    end
  end
  M.save()
  for _, l in ipairs(listeners) do pcall(l.f, '*', '*', nil) end
  return true
end

function M.saveProfile(name)
  name = cleanName(name)
  if name == '' then return false, 'Type a name first.' end
  U().ensureDir(M.PROFILE_DIR)
  local ok = U().writeJson(M.PROFILE_DIR .. name .. '.json', M.profileData())
  return ok, ok and ('Saved "' .. name .. '".') or 'Could not write the profile file.'
end

function M.listProfiles()
  local out = {}
  if not (FS and FS.findFiles) then return out end
  local ok, files = pcall(function() return FS:findFiles(M.PROFILE_DIR, '*.json', 0, false, false) end)
  if not ok or type(files) ~= 'table' then return out end
  for _, f in ipairs(files) do
    local n = tostring(f):match('([^/\\]+)%.json$')
    if n then table.insert(out, n) end
  end
  table.sort(out)
  return out
end

function M.loadProfile(name)
  local t = U().readJson(M.PROFILE_DIR .. cleanName(name) .. '.json')
  if not t then return false, 'Could not read that profile.' end
  return M.applyProfile(t)
end

function M.deleteProfile(name)
  local ok = pcall(function() FS:removeFile(M.PROFILE_DIR .. cleanName(name) .. '.json') end)
  return ok
end

function M.exportString()
  return 'PERFSUITE1:' .. jsonEncode(M.profileData())
end

function M.importString(s)
  if type(s) ~= 'string' then return false, 'The clipboard is empty.' end
  s = s:gsub('^%s+', ''):gsub('%s+$', '')
  if #s > 20000 then return false, 'That text is too long to be a profile.' end
  local body = s:match('^PERFSUITE1:(.*)$')
  if not body then return false, 'The clipboard does not hold a Performance Suite profile.' end
  local ok, t = pcall(jsonDecode, body)
  if not ok then return false, 'The profile text is damaged.' end
  return M.applyProfile(t)
end

function M.onExtensionLoaded() M.load() end

return M
