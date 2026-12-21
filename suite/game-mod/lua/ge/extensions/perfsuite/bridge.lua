-- BeamNG Performance Suite: link to the native add-on (BNGPerfSuite.addon64).
-- The native add-on does DLSS frame generation, Reflex and Frame Warp. This Lua side and the
-- add-on talk through two small JSON files in <user folder>/settings/perfsuite/:
--   native_request.json  written here: the DLSS, Reflex and overlay settings the add-on should use
--   native_status.json   written by the add-on: GPU, what it supports, live stats
-- If the add-on isn't installed, the status file never appears and the menu says so.

local M = {}

local function U() return extensions.perfsuite_util end
local function C() return extensions.perfsuite_config end

M.REQUEST_FILE = '/settings/perfsuite/native_request.json'
M.STATUS_FILE = '/settings/perfsuite/native_status.json'
M.STALE_SECONDS = 3

M.status = nil       -- last status table from the add-on
M.connected = false
local readTimer, writePending, writeTimer = 0, true, 0
local lastStamp, sinceChange = nil, 99
local seq = 0

local function buildRequest()
  seq = seq + 1
  return {
    seq = seq,
    dlss = U().deepcopy(C().get('dlss')),
    reflex = U().deepcopy(C().get('reflex')),
    overlay = U().deepcopy(C().get('overlay')),
  }
end

function M.requestWrite() writePending, writeTimer = true, 0.1 end

local function readStatus()
  local t = U().readJson(M.STATUS_FILE)
  if type(t) ~= 'table' then
    M.connected = false
    return
  end
  -- The add-on rewrites the file a few times a second with a new frame counter.
  local stamp = t.frame or t.timestamp
  if stamp ~= lastStamp then lastStamp, sinceChange = stamp, 0 end
  M.status = t
  M.connected = sinceChange < M.STALE_SECONDS
end

-- Features the add-on says this PC supports. Missing add-on means nothing is supported.
function M.supports(feature)
  if not M.connected or not M.status or type(M.status.features) ~= 'table' then return false end
  local f = M.status.features[feature]
  return f == true or (type(f) == 'table' and f.supported == true)
end

-- Why a feature is off, as the add-on reported it (for example "Needs an RTX 40 series or newer").
function M.reason(feature)
  if not M.connected then return 'Needs the Performance Suite native add-on (installed by the installer).' end
  local f = M.status and M.status.features and M.status.features[feature]
  if type(f) == 'table' and f.reason then return tostring(f.reason) end
  return 'Not supported on this PC.'
end

-- Extra text for a supported feature, such as how to switch it.
function M.note(feature)
  if not M.connected or not M.status or type(M.status.features) ~= 'table' then return nil end
  local f = M.status.features[feature]
  if type(f) == 'table' and f.note then return tostring(f.note) end
  return nil
end

function M.get(key)
  if not M.connected or not M.status then return nil end
  return M.status[key]
end

function M.stat(name)
  if not M.connected or not M.status or type(M.status.stats) ~= 'table' then return nil end
  return M.status.stats[name]
end

function M.tick(dt)
  sinceChange = sinceChange + dt
  readTimer = readTimer - dt
  if readTimer <= 0 then
    readTimer = 0.25
    U().try('read native status', readStatus)
  end
  if writePending then
    writeTimer = writeTimer - dt
    if writeTimer <= 0 then
      writePending = false
      U().ensureDir('/settings/perfsuite/')
      U().writeJson(M.REQUEST_FILE, buildRequest())
    end
  end
end

function M.onExtensionLoaded()
  C().onChange('bridge', function(section)
    if section == 'dlss' or section == 'reflex' or section == 'overlay' or section == '*' then M.requestWrite() end
  end)
end

return M
