-- BeamNG Performance Suite: entry point. Wires the game's events to the other modules.
-- Every event handler is wrapped so one failing part can never stop the game or the others.

local M = {}

local function U() return extensions.perfsuite_util end
local function C() return extensions.perfsuite_config end
local function L() return extensions.perfsuite_lod end
local function B() return extensions.perfsuite_bridge end
local function O() return extensions.perfsuite_overlay end
local function D() return extensions.perfsuite_diagnostics end
local function MENU() return extensions.perfsuite_menu end

local errorCount = {}
local function guarded(name, f, ...)
  if (errorCount[name] or 0) > 20 then return end -- stop retrying something that keeps failing
  local ok, err = pcall(f, ...)
  if not ok then
    errorCount[name] = (errorCount[name] or 0) + 1
    U().log('E', name .. ': ' .. tostring(err))
  end
end

function M.toggleMenu() guarded('toggleMenu', function() MENU().toggle() end) end

function M.toggleOverlay()
  guarded('toggleOverlay', function() C().set('overlay', 'enabled', not C().get('overlay', 'enabled')) end)
end

-- The input files ship inside the mod. Tell the input system about them in case it
-- read its action list before the mod was mounted.
local function refreshInput()
  pcall(function()
    if core_input_actions and core_input_actions.onFileChanged then
      core_input_actions.onFileChanged('/lua/ge/extensions/core/input/actions/perfsuite.json')
    end
    if core_input_bindings and core_input_bindings.onFileChanged then
      core_input_bindings.onFileChanged('/settings/inputmaps/keyboard_perfsuite.json')
    end
  end)
end

function M.onExtensionLoaded()
  guarded('load', function()
    if not C().data then C().load() end
    refreshInput()
    B().requestWrite()
    U().log('I', 'BeamNG Performance Suite ' .. tostring(MENU().VERSION) .. ' loaded on game ' .. tostring(beamng_versionb))
  end)
end

function M.onUpdate(dtReal, dtSim, dtRaw)
  local dt = dtRaw or dtReal or 0
  guarded('overlay stats', function() O().pushFrame(dtRaw or dtReal) end)
  guarded('config', function() C().tick(dt) end)
  guarded('bridge', function() B().tick(dt) end)
  guarded('lod', function() L().tick(dt) end)
  guarded('menu', function() MENU().render(dt) end)
  guarded('overlay', function() O().render() end)
end

function M.onClientPostStartMission(levelPath)
  guarded('level loaded', function() L().onLevelLoaded(levelPath) end)
  guarded('diagnostics', function() D().onLevelLoaded() end)
end

function M.onClientEndMission()
  guarded('level unloaded', function() L().onLevelUnloaded() end)
end

function M.onSettingsChanged()
  guarded('settings changed', function()
    L().onSettingsChanged()
    if extensions.perfsuite_gamesettings then extensions.perfsuite_gamesettings.discover() end
  end)
end

function M.onExtensionUnloaded()
  guarded('unload', function()
    C().save()
    L().restoreAll()
  end)
end

-- Game shutting down: put the game's own $pref values back so they aren't saved as ours.
function M.onExit() M.onExtensionUnloaded() end
function M.onPreExit() M.onExtensionUnloaded() end

return M
