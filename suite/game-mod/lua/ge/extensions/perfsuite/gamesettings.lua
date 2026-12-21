-- BeamNG Performance Suite: bridge to the game's own graphics settings.
-- Since v0.40 BeamNG has its own DLSS with a render-resolution and sharpness setting.
-- The names of those settings aren't documented, so this module finds them by name
-- at runtime and only offers controls for the ones it finds. Diagnostics reports what it found.

local M = {}

local function U() return extensions.perfsuite_util end

-- Patterns are matched against lower-case setting names. First match wins.
local WANTED = {
  antialias   = { '^graphicantialias$', 'antialias', 'upscaler$', 'upscalermode', 'aamode' },
  renderScale = { 'resolutionscal', 'renderscale', 'renderresolution', 'upscalerscale', 'upscalerrenderscale', 'resscale' },
  sharpness   = { 'upscalersharp', 'sharpness', 'sharpen' },
  fpsLimit    = { 'fpslimit', 'framerate.*limit', 'maxfps', 'framelimit' },
  fpsLimitOn  = { 'fpslimiterenabled', 'framelimiterenabled', 'limitfps' },
  renderer    = { 'renderer', 'gfxdevice', 'graphicsapi' },
}

local GUESSES = {
  antialias   = { 'GraphicAntialias', 'GraphicAntialiasType', 'GraphicUpscaler', 'AntiAliasing' },
  renderScale = { 'GraphicRenderScale', 'GraphicResolutionScale', 'RenderScale', 'GraphicUpscalerRenderScale' },
  sharpness   = { 'GraphicUpscalerSharpness', 'GraphicSharpness', 'UpscalerSharpness' },
  fpsLimit    = { 'FPSLimiter', 'GraphicFPSLimit', 'fpsLimit' },
  fpsLimitOn  = { 'FPSLimiterEnabled', 'GraphicFPSLimiterEnabled' },
}

M.keys = {}       -- role -> setting name that was found
M.allKeys = nil   -- every setting name the game reported (for diagnostics)

local function getState()
  if not settings then return nil end
  for _, fname in ipairs({ 'getState', 'getValues', 'getAll' }) do
    local f = settings[fname]
    if type(f) == 'function' then
      local ok, t = pcall(f)
      if ok and type(t) == 'table' and next(t) then return t end
    end
  end
  return nil
end

-- Settings files the game may keep. Only the key names are used, to learn what the
-- game calls its settings; values are always read live through settings.getValue.
local SETTINGS_FILES = { '/settings/cloud/settings.json', '/settings/settings.json', '/settings/defaults.json', '/settings/cloud/defaults.json' }
M.filesFound = {}

local function keysFromFiles(seen, names)
  M.filesFound = {}
  local files = {}
  for _, f in ipairs(SETTINGS_FILES) do files[f] = true end
  if FS and FS.findFiles then
    for _, dir in ipairs({ '/settings/', '/settings/cloud/' }) do
      local ok, list = pcall(function() return FS:findFiles(dir, '*.json', 0, false, false) end)
      if ok and type(list) == 'table' then for _, f in ipairs(list) do files[tostring(f)] = true end end
    end
  end
  for f in pairs(files) do
    if not f:find('perfsuite') and not f:find('inputmaps') then
      local t = U().readJson(f)
      if type(t) == 'table' then
        local n = 0
        for k, v in pairs(t) do
          if type(k) == 'string' and type(v) ~= 'table' then
            n = n + 1
            if not seen[k] then seen[k] = true; table.insert(names, k) end
          end
        end
        if n > 0 then table.insert(M.filesFound, f .. ' (' .. n .. ')') end
      end
    end
  end
end

function M.discover()
  M.keys = {}
  local state = getState()
  local names, seen = {}, {}
  if state then
    for k, v in pairs(state) do
      if type(k) == 'string' and type(v) ~= 'table' and type(v) ~= 'function' and not seen[k] then seen[k] = true; table.insert(names, k) end
    end
  end
  pcall(keysFromFiles, seen, names)
  table.sort(names)
  M.allKeys = names
  for role, pats in pairs(WANTED) do
    for _, pat in ipairs(pats) do
      for _, name in ipairs(names) do
        if name:lower():find(pat) then M.keys[role] = name; break end
      end
      if M.keys[role] then break end
    end
  end
  -- If the game can't list its settings, try names it has used before.
  if settings and settings.getValue then
    for role, list in pairs(GUESSES) do
      if not M.keys[role] then
        for _, name in ipairs(list) do
          local ok, v = pcall(settings.getValue, name)
          if ok and v ~= nil then M.keys[role] = name; break end
        end
      end
    end
  end
  return M.keys
end

function M.get(role)
  local key = M.keys[role]
  if not key or not settings or not settings.getValue then return nil end
  local ok, v = pcall(settings.getValue, key)
  if ok then return v end
  return nil
end

function M.has(role) return M.keys[role] ~= nil end

-- Writes a game setting. setState applies graphics changes; setValue is the fallback.
function M.set(role, value)
  local key = M.keys[role]
  if not key or not settings then return false end
  if settings.setState then
    local ok = pcall(settings.setState, { [key] = value })
    if ok then return true end
  end
  if settings.setValue then
    local ok = pcall(settings.setValue, key, value)
    if ok then return true end
  end
  return false
end

-- Render scale as a 0..1 fraction, whichever unit the game uses.
function M.getRenderScale()
  local v = tonumber(M.get('renderScale'))
  if not v then return nil end
  if v > 1.5 then return v / 100, 'percent' end
  return v, 'fraction'
end

function M.setRenderScale(fraction)
  local _, unit = M.getRenderScale()
  if not unit then return false end
  fraction = U().clamp(fraction, 0.33, 1.0)
  if unit == 'percent' then return M.set('renderScale', math.floor(fraction * 100 + 0.5)) end
  return M.set('renderScale', fraction)
end

function M.getSharpness()
  local v = tonumber(M.get('sharpness'))
  if not v then return nil end
  if v > 1.5 then return v / 100, 'percent' end
  return v, 'fraction'
end

function M.setSharpness(fraction)
  local _, unit = M.getSharpness()
  if not unit then return false end
  fraction = U().clamp(fraction, 0, 1)
  if unit == 'percent' then return M.set('sharpness', math.floor(fraction * 100 + 0.5)) end
  return M.set('sharpness', fraction)
end

-- true when the game's anti-aliasing setting reads as DLSS, false when it clearly reads as
-- another mode, nil when the value can't be read or isn't recognisable (for example a number).
local OTHER_MODES = { 'fxaa', 'smaa', 'fsr', 'xess', 'taa', 'off', 'none', 'msaa' }
-- Zip's DLSS 5 mod keeps its own settings under these names.
M.ZIP = {
  nr = 'BeamNGNativeNR', nrLibrary = 'BeamNGNativeNRLibrary', nrModel = 'BeamNGNativeNRModel', nrStyle = 'BeamNGNativeNRStyle',
  nrScale = 'BeamNGNativeNRScale', nrStrength = 'BeamNGNativeNRStrength',
  fg = 'BeamNGNativeFG', fgMode = 'BeamNGNativeFGMode', fgReflex = 'BeamNGNativeFGReflex', fgTarget = 'BeamNGNativeFGTarget',
  fgWheelStability = 'BeamNGNativeFGWheelStability',
}

-- True when Zip's DLSS 5 mod is installed (its settings exist).
function M.hasZip()
  return M.getRaw and (M.getRaw('BeamNGNativeNR') ~= nil or M.getRaw('BeamNGNativeFG') ~= nil)
end

-- Writes one of Zip's settings the same way the game's own Graphics menu does.
-- setState is what the Graphics menu uses: it saves the value and tells every mod (Zip's included) that
-- settings changed, so its runtime gets the new value. setValue alone only stores it.
function M.setZip(role, value)
  local key = M.ZIP[role]
  if not key or not settings then return false end
  if settings.setState and pcall(settings.setState, { [key] = value }) then return true end
  if not settings.setValue then return false end
  local ok = pcall(settings.setValue, key, value)
  if ok and extensions and extensions.hook then pcall(extensions.hook, 'onSettingsChanged') end
  return ok
end

-- A Zip percentage setting as a 0..1 fraction, whichever unit it uses.
function M.getZipFraction(role)
  local v = tonumber(M.getRaw(M.ZIP[role]))
  if not v then return nil end
  if v > 1.5 then return v / 100, 'percent' end
  return v, 'fraction'
end

function M.setZipFraction(role, f)
  local _, unit = M.getZipFraction(role)
  if not unit then return false end
  f = U().clamp(f, 0, 1)
  return M.setZip(role, unit == 'percent' and math.floor(f * 100 + 0.5) or f)
end

function M.getRaw(key)
  if not settings or not settings.getValue then return nil end
  local ok, v = pcall(settings.getValue, key)
  if ok then return v end
  return nil
end

function M.isDlssActive()
  -- Best evidence first: the native add-on sees the DLSS library loaded in the game.
  local b = extensions.perfsuite_bridge
  local mods = b and b.get and b.get('mods')
  if type(mods) == 'table' and (mods.dlssLoaded or mods.dlss5Loaded) then return true end
  local v = M.get('antialias')
  -- Seen on BeamNG 0.41 (Dec 21, 2026): GraphicAntialias = 4 while the game's menu shows DLSS.
  if M.keys.antialias == 'GraphicAntialias' and tonumber(v) == 4 then return true end
  -- Zip's DLSS 5 options only work with DLSS picked, so its settings being on point to DLSS.
  local nr, fg = M.getRaw(M.ZIP.nr), tonumber(M.getRaw(M.ZIP.fg))
  if v == nil then
    if nr == true or (fg and fg > 1) then return true end
    return nil
  end
  local s = tostring(v):lower()
  if s:find('dlss') or s:find('dlaa') or s:find('nvidia') then return true end
  for _, m in ipairs(OTHER_MODES) do if s:find(m) then return false end end
  return nil
end

-- The raw setting, for the menu and diagnostics.
function M.describe(role)
  local key = M.keys[role]
  if not key then return nil end
  return key .. ' = ' .. tostring(M.get(role))
end

function M.onExtensionLoaded() U().try('settings discovery', M.discover) end

return M
