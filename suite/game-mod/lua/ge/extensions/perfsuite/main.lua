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
M.lastErrors = {}   -- newest error per part, shown on the Help tab
local function guarded(name, f, ...)
  if (errorCount[name] or 0) > 20 then return end -- stop retrying something that keeps failing
  local ok, err = pcall(f, ...)
  if not ok then
    errorCount[name] = (errorCount[name] or 0) + 1
    M.lastErrors[name] = tostring(err)
    U().log('E', name .. ': ' .. tostring(err))
  end
end
function M.errorStopped(name) return (errorCount[name] or 0) > 20 end

-- Both the game's input action and the ImGui key check below can see the same F3 press,
-- so a second toggle within a moment is ignored.
local clock, lastToggle = 0, -1

function M.toggleMenu(source)
  guarded('toggleMenu', function()
    if clock - lastToggle < 0.25 then return end
    lastToggle = clock
    MENU().toggle()
    U().log('I', 'Menu ' .. (MENU().isOpen() and 'opened' or 'closed') .. ' (' .. tostring(source or 'input action') .. ')')
  end)
end

-- Backup for the menu key: ImGui sees F3 even where the game's own controls
-- don't pass it to the suite (Kyle found F3 worked in the main menu but not while driving).
local function pollMenuKey()
  if not C().get('menu', 'keyFallback') then return end
  local im = ui_imgui
  if not (im and im.IsKeyPressed and im.Key_F3) then return end
  local ok, pressed = pcall(im.IsKeyPressed, im.Key_F3, false)
  if ok and pressed then M.toggleMenu('F3 backup check') end
end

function M.toggleOverlay()
  guarded('toggleOverlay', function() C().set('overlay', 'enabled', not C().get('overlay', 'enabled')) end)
end

-- The menu key. The action and its default binding ship inside the mod, and are also written to
-- the user folder at load (the way BeamMP registers its keys), because the game only reads input
-- files from disk. They are removed again when the mod unloads.
local ACTIONS_FILE = '/lua/ge/extensions/core/input/actions/perfsuite.json'
local BINDINGS_FILE = '/settings/inputmaps/keyboard_perfsuite.json'
local ACTIONS = {
  perfsuite_toggleMenu = { cat = 'perfsuite', order = 0, ctx = 'tlua', isBasic = true, actionMap = 'Global',
    onDown = 'local e = perfsuite_main or (extensions and extensions.perfsuite_main); if e then e.toggleMenu() end',
    title = 'Performance Suite menu', desc = 'Open or close the Performance Suite settings menu' },
  perfsuite_toggleOverlay = { cat = 'perfsuite', order = 1, ctx = 'tlua', actionMap = 'Global',
    onDown = 'local e = perfsuite_main or (extensions and extensions.perfsuite_main); if e then e.toggleOverlay() end',
    title = 'Performance Suite overlay', desc = 'Show or hide the FPS and frametime overlay' },
}
local BINDINGS = { name = 'Keyboard', vendor = '', vidpid = '', devicetype = 'keyboard',
  bindings = { { control = 'f3', action = 'perfsuite_toggleMenu' } } }

local function refreshInput()
  pcall(function()
    if writeFile and jsonEncode then
      writeFile(ACTIONS_FILE, jsonEncode(ACTIONS))
      writeFile(BINDINGS_FILE, jsonEncode(BINDINGS))
    end
  end)
  pcall(function()
    if core_input_actions and core_input_actions.onFileChanged then core_input_actions.onFileChanged(ACTIONS_FILE) end
    if core_input_bindings and core_input_bindings.onFileChanged then core_input_bindings.onFileChanged(BINDINGS_FILE) end
  end)
end

local toastShown = false
local function toast(msg)
  pcall(function() guihooks.trigger('toastrMsg', { type = 'info', title = 'Performance Suite', msg = msg }) end)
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
  clock = clock + dt
  guarded('menu key', pollMenuKey)
  guarded('overlay stats', function() O().pushFrame(dtRaw or dtReal) end)
  guarded('config', function() C().tick(dt) end)
  guarded('bridge', function() B().tick(dt) end)
  guarded('lod', function() L().tick(dt) end)
  guarded('menu', function() MENU().render(dt) end)
  guarded('overlay', function() O().render() end)
end

function M.onClientPostStartMission(levelPath)
  if not toastShown then
    toastShown = true
    toast('Loaded. Press F3 for the menu (change the key in Options > Controls > Performance Suite).')
  end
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
    -- Take the key files out of the user folder; the copies inside the mod zip go with the mod.
    if FS and FS.removeFile then
      pcall(function() FS:removeFile(ACTIONS_FILE) end)
      pcall(function() FS:removeFile(BINDINGS_FILE) end)
    end
  end)
end

-- Game shutting down: put the game's own $pref values back so they aren't saved as ours.
function M.onExit() M.onExtensionUnloaded() end
function M.onPreExit() M.onExtensionUnloaded() end

return M
