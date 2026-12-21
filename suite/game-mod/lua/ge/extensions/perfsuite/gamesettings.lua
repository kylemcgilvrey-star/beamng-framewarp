-- BeamNG Performance Suite: bridge to the game's own graphics settings.
-- Since v0.40 BeamNG has its own DLSS with a render-resolution and sharpness setting.
-- The names of those settings aren't documented, so this module finds them by name
-- at runtime and only offers controls for the ones it finds. Diagnostics reports what it found.

local M = {}

local function U() return extensions.perfsuite_util end

-- Patterns are matched against lower-case setting names. First match wins.
local WANTED = {
  antialias   = { 'antialias', 'upscaler$', 'upscalermode', 'aamode' },
  renderScale = { 'renderscale', 'resolutionscal', 'renderresolution', 'upscalerscale', 'upscalerrenderscale' },
  sharpness   = { 'sharpness', 'sharpen' },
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

function M.discover()
  M.keys = {}
  local state = getState()
  local names = {}
  if state then
    for k, v in pairs(state) do
      if type(k) == 'string' and type(v) ~= 'table' and type(v) ~= 'function' then table.insert(names, k) end
    end
  end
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
M.ZIP = { nr = 'BeamNGNativeNR', fg = 'BeamNGNativeFG', fgMode = 'BeamNGNativeFGMode' }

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
  if v == nil then return nil end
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
