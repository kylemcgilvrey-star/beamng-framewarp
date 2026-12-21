-- BeamNG Performance Suite: shared helpers.
-- Everything that touches an engine API goes through pcall here, so a missing or
-- renamed API on a new game version turns a feature off instead of breaking the mod.

local M = {}

local TAG = 'PerfSuite'

function M.log(level, msg)
  if log then log(level, TAG, tostring(msg)) else print('[' .. level .. '] ' .. TAG .. ': ' .. tostring(msg)) end
end

function M.clamp(v, lo, hi)
  if v < lo then return lo end
  if v > hi then return hi end
  return v
end

function M.deepcopy(t)
  if type(t) ~= 'table' then return t end
  local r = {}
  for k, v in pairs(t) do r[k] = M.deepcopy(v) end
  return r
end

-- Runs f, logs and swallows any error. Returns ok, result.
function M.try(what, f, ...)
  local ok, res = pcall(f, ...)
  if not ok then M.log('W', what .. ' failed: ' .. tostring(res)) end
  return ok, res
end

-- ---------------------------------------------------------------- TorqueScript globals ($pref::...)

-- Returns the variable as a string, or nil if no API could read it.
-- BeamNG 0.41 logs TorqueScriptLua.getVar as deprecated, so VariableRegistry is tried first.
function M.tsGet(name)
  if VariableRegistry and VariableRegistry.get then
    local ok, v = pcall(VariableRegistry.get, name)
    if ok and v ~= nil then return tostring(v) end
  end
  if TorqueScriptLua and TorqueScriptLua.getVar then
    local ok, v = pcall(TorqueScriptLua.getVar, name)
    if ok then return v end
  end
  return nil
end

function M.tsSet(name, value)
  if VariableRegistry and VariableRegistry.set then
    local ok = pcall(VariableRegistry.set, name, value)
    if ok then return true end
  end
  if TorqueScriptLua and TorqueScriptLua.setVar then
    local ok = pcall(TorqueScriptLua.setVar, name, value)
    if ok then return true end
  end
  return false
end

-- A TorqueScript variable that was never defined reads back as "". Treat that as missing.
function M.tsGetNumber(name)
  local v = M.tsGet(name)
  if v == nil or v == '' then return nil end
  return tonumber(v)
end

-- ---------------------------------------------------------------- scene objects

-- All objects of a class in the loaded level. Tries the APIs BeamNG has had over time.
function M.findObjectsByClass(className)
  local result, seen = {}, {}
  local function add(obj)
    if not obj then return end
    local id = M.objId(obj)
    if id and not seen[id] then seen[id] = true; table.insert(result, obj) end
  end
  if getObjectsByClass then
    local ok, list = pcall(getObjectsByClass, className)
    if ok and type(list) == 'table' then for _, o in pairs(list) do add(o) end end
  end
  if scenetree and scenetree.findClassObjects then
    local ok, names = pcall(scenetree.findClassObjects, className)
    if ok and type(names) == 'table' then
      for _, n in pairs(names) do
        local ok2, o = pcall(scenetree.findObject, n)
        if ok2 then add(o) end
      end
    end
  end
  return result
end

function M.findObject(name)
  if scenetree and scenetree.findObject then
    local ok, o = pcall(scenetree.findObject, name)
    if ok then return o end
  end
  return nil
end

function M.objId(obj)
  local ok, id = pcall(function() return obj:getId() end)
  if ok and id then return id end
  ok, id = pcall(function() return obj:getID() end)
  if ok and id then return id end
  return tostring(obj)
end

function M.getField(obj, field)
  local ok, v = pcall(function() return obj:getField(field, 0) end)
  if ok and v ~= nil and v ~= '' then return v end
  ok, v = pcall(function() return obj[field] end)
  if ok and v ~= nil and v ~= '' and type(v) ~= 'function' then return v end
  return nil
end

function M.getFieldNumber(obj, field)
  local v = M.getField(obj, field)
  if v == nil then return nil end
  return tonumber(v)
end

function M.setField(obj, field, value)
  local ok = pcall(function() obj:setField(field, 0, tostring(value)) end)
  if not ok then ok = pcall(function() obj[field] = value end) end
  if ok then pcall(function() obj:postApply() end) end
  return ok
end

-- ---------------------------------------------------------------- files

function M.ensureDir(path)
  if FS and FS.directoryExists and not FS:directoryExists(path) then
    pcall(function() FS:directoryCreate(path, true) end)
  end
end

function M.readJson(path)
  if FS and FS.fileExists and not FS:fileExists(path) then return nil end
  local ok, data = pcall(jsonReadFile, path)
  if ok then return data end
  return nil
end

function M.writeJson(path, data)
  local ok = pcall(jsonWriteFile, path, data, true)
  return ok
end

-- Escapes % so text is never read as a printf format by ImGui.
function M.esc(s)
  return (tostring(s):gsub('%%', '%%%%'))
end

function M.fmt(v, decimals)
  if type(v) ~= 'number' then return tostring(v) end
  return string.format('%.' .. (decimals or 2) .. 'f', v)
end

return M
