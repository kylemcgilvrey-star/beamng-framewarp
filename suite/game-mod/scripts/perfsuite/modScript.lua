-- BeamNG Performance Suite: game-side mod loader.
-- Loads the suite's Lua extensions. Every module is defensive: if an engine API
-- is missing on this game version, that feature turns itself off and the rest keeps working.

local modules = {
  "perfsuite/util",
  "perfsuite/config",
  "perfsuite/gamesettings",
  "perfsuite/lod",
  "perfsuite/bridge",
  "perfsuite/overlay",
  "perfsuite/diagnostics",
  "perfsuite/menu",
  "perfsuite/main", -- last, so it can reach the others
}

for _, name in ipairs(modules) do
  local ok, err = pcall(function()
    load(name)
    setExtensionUnloadMode(name, "manual")
  end)
  if not ok then
    log('E', 'PerfSuite', 'Could not load ' .. name .. ': ' .. tostring(err))
  end
end

-- Own category in Options > Controls, so the F3 key can be found and rebound.
pcall(function()
  extensions.core_input_categories.perfsuite = { order = 998, icon = "settings", title = "Performance Suite", desc = "BeamNG Performance Suite" }
end)
