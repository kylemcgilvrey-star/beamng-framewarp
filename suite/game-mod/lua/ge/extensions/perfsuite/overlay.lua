-- BeamNG Performance Suite: on-screen performance overlay.
-- FPS and frametime are measured here in Lua. Render resolution, PC latency and GPU use
-- come from the native add-on when it's installed.

local M = {}

local im = ui_imgui
local function U() return extensions.perfsuite_util end
local function C() return extensions.perfsuite_config end
local function B() return extensions.perfsuite_bridge end
local function T() return extensions.perfsuite_menu end

local HISTORY = 120
M.frametimes = {}     -- ms, newest last
M.fps, M.avgMs, M.minMs, M.maxMs, M.p99Ms = 0, 0, 0, 0, 0
local sumTimer, plotBuf = 0, nil

function M.pushFrame(dtRaw)
  if not dtRaw or dtRaw <= 0 then return end
  local ms = dtRaw * 1000
  table.insert(M.frametimes, ms)
  if #M.frametimes > HISTORY then table.remove(M.frametimes, 1) end
  sumTimer = sumTimer + dtRaw
  if sumTimer >= 0.25 then
    sumTimer = 0
    local n, sum, mn, mx = #M.frametimes, 0, math.huge, 0
    local sorted = {}
    for i = 1, n do
      local v = M.frametimes[i]
      sum = sum + v
      if v < mn then mn = v end
      if v > mx then mx = v end
      sorted[i] = v
    end
    table.sort(sorted)
    M.avgMs = sum / n
    M.fps = 1000 / M.avgMs
    M.minMs, M.maxMs = mn, mx
    M.p99Ms = sorted[math.max(1, math.ceil(n * 0.99))]
  end
end

-- Frametime graph. Uses ImGui's line plot when the game's ImGui has it, else min/avg/max text.
function M.drawGraph(width, height)
  local plot = im.PlotLines1 or im.PlotLines
  if plot and im.ArrayFloat then
    local ok = pcall(function()
      plotBuf = plotBuf or im.ArrayFloat(HISTORY)
      local n = #M.frametimes
      for i = 0, HISTORY - 1 do plotBuf[i] = M.frametimes[n - HISTORY + 1 + i] or 0 end
      local top = math.max(33.4, M.maxMs * 1.15)
      plot('##psFrametime', plotBuf, HISTORY, 0, nil, 0, top, im.ImVec2(width, height))
    end)
    if ok then return end
  end
  im.Text(U().esc(string.format('min %.1f  avg %.1f  max %.1f ms', M.minMs, M.avgMs, M.maxMs)))
end

local function line(label, value)
  im.TextColored(im.ImVec4(0.62, 0.66, 0.72, 1), label)
  im.SameLine(92)
  im.Text(U().esc(value))
end

function M.render()
  local cfg = C().get('overlay')
  if not cfg.enabled then return end
  local io = im.GetIO and im.GetIO()
  local dw = io and io.DisplaySize and io.DisplaySize.x or 1920
  local dh = io and io.DisplaySize and io.DisplaySize.y or 1080
  local w, h = 230, 0
  local pad = 14
  local corner = cfg.corner
  local x = (corner == 'topleft' or corner == 'bottomleft') and pad or (dw - w - pad)
  local y = (corner == 'topleft' or corner == 'topright') and (pad + 40) or (dh - 190)
  im.SetNextWindowPos(im.ImVec2(x, y))
  im.SetNextWindowSize(im.ImVec2(w, h))
  local theme = T() and T().theme
  local pushed = theme and theme.pushOverlay() or nil
  -- Any flag this game's ImGui doesn't have counts as 0 (a missing one used to stop the overlay).
  local flags = 0
  for _, n in ipairs({ 'NoTitleBar', 'NoResize', 'NoMove', 'NoInputs', 'NoSavedSettings', 'AlwaysAutoResize',
                       'NoDocking', 'NoFocusOnAppearing', 'NoNav', 'NoBringToFrontOnFocus' }) do
    flags = flags + (tonumber(im['WindowFlags_' .. n]) or 0)
  end
  if im.Begin('##psOverlay', nil, flags) then
    pcall(function()
      if cfg.fps then
        line('Rendered', string.format('%.0f fps', M.fps))
        local shown = B().stat('presentedFps')
        line('Shown', shown and string.format('%.0f fps', shown) or 'needs add-on')
      end
      if cfg.frametime then
        line('Frametime', string.format('%.1f ms (1%% low %.0f fps)', M.avgMs, M.p99Ms > 0 and 1000 / M.p99Ms or 0))
        M.drawGraph(w - 24, 36)
      end
      local b = B()
      if cfg.renderResolution then
        local rw, rh = b.stat('renderWidth'), b.stat('renderHeight')
        local ow, oh = b.stat('outputWidth'), b.stat('outputHeight')
        local g = extensions.perfsuite_gamesettings
        local scale = g and g.isDlssActive() and g.getRenderScale() or nil
        if not rw and ow and ow > 0 then
          rw, rh = ow * (scale or 1), oh * (scale or 1)
        end
        if rw and rh then
          line('Render', string.format('%dx%d', math.floor(rw + 0.5), math.floor(rh + 0.5)))
          if ow and ow > 0 and math.abs(rw - ow) > 1 then line('Output', string.format('%dx%d', ow, oh)) end
        else line('Render', 'needs add-on') end
      end
      if cfg.latency then
        local l = b.stat('pcLatencyMs')
        line('Latency', l and string.format('%.1f ms', l) or 'needs add-on')
      end
      if cfg.gpuUsage then
        local g = b.stat('gpuUsage')
        line('GPU', g and string.format('%.0f%%', g) or 'needs add-on')
      end
    end)
  end
  im.End()
  if pushed then theme.pop(pushed) end
end

return M
