DD_GUI = DD_GUI or {}
DD_GUI.Files = DD_GUI.Files or { history = {}, saved = 0, failed = 0, total = 0 }
local Files = DD_GUI.Files

local function bytes(n)
  if n < 1024 then return ("%d B"):format(n) end
  if n < 1048576 then return ("%.1f KiB"):format(n / 1024) end
  return ("%.1f MiB"):format(n / 1048576)
end

local function selected()
  return DD_GUI.Affects and DD_GUI.Affects.current_tab == "files" and Files.log
end

function Files:build(parent)
  if self.page then self.page:hide() end
  self.page = Geyser.Container:new({name = "DD_GUI.Files.Page",
    x = 0, y = 0, width = "100%", height = "100%"}, parent)
  self.gauge = Geyser.Gauge:new({name = "DD_GUI.Files.Progress",
    x = 0, y = 0, width = "100%", height = 18}, self.page)
  self.gauge.back:setStyleSheet(DD_GUI.Theme:gauge_back_css())
  self.gauge.front:setStyleSheet(DD_GUI.Theme:gauge_front_css("rgb(113,23,36)"))
  self.gauge.text:setFontSize(8)
  self.log = Geyser.MiniConsole:new({name = "DD_GUI.Files.Log",
    x = 0, y = 21, width = "100%", height = "-0px", autoWrap = true,
    scrollBar = true, horizontalScrollBar = false, color = "black", fontSize = 9}, self.page)
  DD_GUI.Theme:style_console(self.log, 9)
  self.log:setBufferSize(500, 100)
  return self.page
end

local function write_entry(log, entry)
  local path = entry.path
  if package.config:sub(1, 1) == "\\" then path = path:gsub("/", "\\") end
  log:echo(entry.name .. "\nRemote: " .. entry.url .. "\nLocal: " .. path .. "\n")
  if entry.result then log:echo(entry.result .. "\n\n") end
end

function Files:draw_progress()
  if not selected() then return end
  local ratio, label = 0, ""
  if self.active then
    local e = self.active
    if e.size and e.size > 0 then
      ratio = math.min(1, e.received / e.size)
      label = ("%d%%   %s / %s"):format(math.floor(ratio * 100), bytes(e.received), bytes(e.size))
    else
      label = bytes(e.received) .. " received"
    end
    label = ("File %d/%d   "):format(self.saved + self.failed + 1, self.total) .. label
  elseif self.total > 0 then
    ratio = (self.saved + self.failed) / self.total
    label = ("%d/%d saved"):format(self.saved, self.total)
    if self.failed > 0 then label = label .. ("   %d failed"):format(self.failed) end
  else
    label = "Media activity"
  end
  self.gauge:setValue(ratio * 100, 100, label)
end

function Files:replay()
  self.log:clear()
  for _, e in ipairs(self.history) do write_entry(self.log, e) end
  self:draw_progress()
end

function Files:reveal()
  if self.expiry then killTimer(self.expiry); self.expiry = nil end
  if not self.available then
    self.available = true
    if DD_GUI.Affects then DD_GUI.Affects:layout_tabs() end
  end
end

function Files:linger()
  if self.expiry then killTimer(self.expiry) end
  self.expiry = tempTimer(12, function()
    self.expiry = nil
    self.available = false
    if DD_GUI.Affects then DD_GUI.Affects:layout_tabs() end
  end)
end

function Files:record(url, path, result)
  local e = {url = url, path = path, name = path:match("[^/\\]+$") or path, result = result}
  self.history[#self.history + 1] = e
  if #self.history > 16 then table.remove(self.history, 1) end
  if selected() then write_entry(self.log, e) end
  return e
end

function Files:start(item, remaining)
  self:reveal()
  if not self.batch then
    self.batch, self.saved, self.failed, self.total = true, 0, 0, remaining + 1
    self.history = {}
    if selected() then self.log:clear() end
  end
  self.active = self:record(item.url, item.saveto)
  self.active.size, self.active.received = item.size, 0
  self:draw_progress()
end

function Files:progress(url, received, total)
  local e = self.active
  if not e or (url ~= e.url and url ~= e.wire_url) then return end
  e.received = math.max(0, tonumber(received) or 0)
  if tonumber(total) and tonumber(total) > 0 then e.size = tonumber(total) end
  -- Keep frequent network callbacks off the drawing path until the next frame.
  if selected() and not self.repaint then
    self.repaint = tempTimer(0.1, function()
      self.repaint = nil
      self:draw_progress()
    end)
  end
end

function Files:finish(size, err, remaining)
  local e = self.active
  if not e then return end
  if err then
    self.failed = self.failed + 1
    e.result = "Failed: " .. tostring(err)
  else
    self.saved = self.saved + 1
    local n = tonumber(size) or e.size
    e.result = n and ("Saved " .. bytes(n)) or "Saved"
  end
  self.active = nil
  if selected() then
    if self.history[#self.history] == e then
      self.log:echo(e.result .. "\n\n")
      self:draw_progress()
    else
      self:replay()
    end
  end
  if remaining == 0 then self.batch = false; self:linger() end
end

-- Mudlet's built-in GMCP media player reports its cache writes separately.
-- It provides completion and error events, but no intermediate byte counts.
function Files:native_result(path, size, err)
  local root = getMudletHomeDir():gsub("\\", "/") .. "/media/"
  path = tostring(path or ""):gsub("\\", "/")
  if path:sub(1, #root) ~= root then return end
  local relative = path:sub(#root + 1)
  local media = gmcp and gmcp.Client and gmcp.Client.Media
  local url = self.native_urls and self.native_urls[relative]
  local base = media and media.Default and media.Default.url
  if not url and type(base) == "string" then url = base:gsub("/+$", "") .. "/" .. relative end
  self:reveal()
  self:record(url or "(not reported by Mudlet)", path,
    err and ("Failed: " .. tostring(err)) or (tonumber(size) and ("Saved " .. bytes(tonumber(size))) or "Saved"))
  self:draw_progress()
  if not self.batch then self:linger() end
end

function Files:native_request(event)
  local media = gmcp and gmcp.Client and gmcp.Client.Media
  local request = media and media[event:match("[^.]+$")]
  if type(request) ~= "table" or type(request.name) ~= "string" then return end
  local base = request.url or (media.Default and media.Default.url)
  if type(base) ~= "string" or base == "" then return end
  self.native_urls = self.native_urls or {}
  self.native_order = self.native_order or {}
  if not self.native_urls[request.name] then
    self.native_order[#self.native_order + 1] = request.name
    if #self.native_order > 64 then self.native_urls[table.remove(self.native_order, 1)] = nil end
  end
  self.native_urls[request.name] = base:gsub("/+$", "") .. "/" .. request.name
end
