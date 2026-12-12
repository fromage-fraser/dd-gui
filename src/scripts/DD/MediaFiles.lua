DD_GUI = DD_GUI or {}
DD_GUI.Files = DD_GUI.Files or { history = {}, saved = 0, failed = 0, total = 0 }
local Files = DD_GUI.Files
local HISTORY_LIMIT = 16
local BAR_HEIGHT = 18

local function bytes(n)
  if n < 1024 then return ("%d B"):format(n) end
  if n < 1048576 then return ("%.1f KiB"):format(n / 1024) end
  if n < 1073741824 then return ("%.1f MiB"):format(n / 1048576) end
  return ("%.1f GiB"):format(n / 1073741824)
end

local function selected()
  return DD_GUI.Affects and DD_GUI.Affects.current_tab == "files" and Files.rows
end

local function escape(s)
  return (tostring(s):gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"))
end

local function new_bar(name, parent, y, width, color, back_css)
  local bar = Geyser.Gauge:new({name = "DD_GUI.Files." .. name, x = 0, y = y,
    width = width, height = BAR_HEIGHT}, parent)
  bar.back:setStyleSheet(back_css or DD_GUI.Theme:gauge_back_css())
  bar.front:setStyleSheet(DD_GUI.Theme:gauge_front_css(color))
  bar.text:setFontSize(8)
  bar.text:setAlignment("left")
  return bar
end

function Files:build(parent)
  if self.page then
    if self.page.delete then self.page:delete() else self.page:hide() end
  end
  self.log = nil
  self.page = Geyser.Container:new({name = "DD_GUI.Files.Page",
    x = 0, y = 0, width = "100%", height = "100%"}, parent)
  self.gauge = new_bar("Progress", self.page, 0, "100%", "rgb(113,23,36)")
  self.list = Geyser.ScrollBox:new({name = "DDGuiFilesList", x = 0, y = 21,
    width = "100%", height = "-0px"}, self.page)
  self.rows = {}
  return self.page
end

local function paint(bar, ratio, label, tip)
  bar:setValue(math.max(0, math.min(1, ratio)) * 100, 100, "<nobr>&nbsp;" .. escape(label) .. "</nobr>")
  bar:setToolTip(tip, 10)
end

local function paint_entry(bar, e)
  local received, size = e.received or 0, e.size
  local ratio = size and size > 0 and math.min(1, received / size) or 0
  local status = e.result
  if not status then status = size and size > 0 and ("%d%%"):format(math.floor(100 * ratio)) or "Receiving" end
  local short = status
  if e.result and e.result:match("^Saved") then ratio, short = 1, "Saved"
  elseif e.result then short = "Failed" end
  local path = e.path
  if package.config:sub(1, 1) == "\\" then path = path:gsub("/", "\\") end
  local detail = ("%s B / %s"):format(received, size and (size .. " B") or "unknown")
  local tip = ("<b>%s</b><br>%s &nbsp; %s<br>Remote: %s<br>Local: %s"):format(
    escape(e.name), escape(status), detail, escape(e.url), escape(path))
  paint(bar, ratio, ("%s  %s  %s"):format(short, bytes(received), e.name), tip)
end

function Files:draw_progress()
  if not selected() then return end
  local done = self.saved + self.failed
  local received = (self.finished_bytes or 0) + (self.active and self.active.received or 0)
  local known = self.unknown_sizes == 0 and self.expected_bytes ~= nil
  local ratio = known and self.expected_bytes > 0 and received / self.expected_bytes
    or (self.total > 0 and done / self.total or 0)
  local pct = math.floor(100 * math.min(1, ratio))
  local left = math.max(0, self.total - done)
  local amounts = bytes(received) .. (known and (" / " .. bytes(self.expected_bytes)) or " received")
  local label = ("%d%%   %d/%d files   %s"):format(pct, done, self.total, amounts)
  if self.failed > 0 then label = label .. ("   %d failed"):format(self.failed) end
  paint(self.gauge, ratio, label, ("Overall: %d saved, %d failed, %d remaining<br>%s B / %s"):format(
    self.saved, self.failed, left, received, known and (self.expected_bytes .. " B") or "unknown total"))
  if self.active and self.rows[1] then paint_entry(self.rows[1], self.active) end
end

function Files:replay()
  if not selected() then return end
  local index = 0
  local function show(e)
    index = index + 1
    local row = self.rows[index]
    if not row then
      -- Adjacent one-pixel black edges form the divider even when a row is only partly filled.
      row = new_bar("Row" .. index, self.list, (index - 1) * BAR_HEIGHT, "-16px", "rgb(76,14,23)",
        "background-color: black; border: 1px solid black;")
      self.rows[index] = row
    end
    if row.hidden then row:show() end
    if e ~= self.active and (row.entry ~= e or row.result ~= e.result) then paint_entry(row, e) end
    row.entry, row.result = e, e.result
  end
  if self.active then show(self.active) end
  for i = #self.history, 1, -1 do
    if self.history[i] ~= self.active then show(self.history[i]) end
  end
  for i = index + 1, #self.rows do
    if not self.rows[i].hidden then self.rows[i]:hide() end
  end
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
  if #self.history > HISTORY_LIMIT then
    table.remove(self.history, self.history[1] == self.active and 2 or 1)
  end
  return e
end

local function expected(self, size)
  if size then self.expected_bytes = self.expected_bytes + size
  else self.unknown_sizes = self.unknown_sizes + 1 end
end

function Files:reset_counts()
  self.saved, self.failed, self.total = 0, 0, 0
  self.expected_bytes, self.unknown_sizes, self.finished_bytes = 0, 0, 0
  self.history = {}
end

-- An older GUI only retained sixteen outcomes, so historical batch bytes
-- cannot be reconstructed. On that one upgrade, meter the remaining work.
function Files:resume_counts(queue)
  if self.expected_bytes ~= nil or not self.batch then return end
  self:reset_counts()
  self.total = #queue
  if self.active then
    self.history[1] = self.active
    self.total = self.total + 1
    expected(self, self.active.size)
  end
  for _, queued in ipairs(queue) do expected(self, queued.size) end
end

function Files:start(item, queue)
  self:reveal()
  if not self.batch then
    self:reset_counts()
    self.batch, self.total = true, #queue + 1
    expected(self, item.size)
    for _, queued in ipairs(queue) do expected(self, queued.size) end
  end
  self.active = self:record(item.url, item.saveto)
  self.active.size, self.active.received = item.size, 0
  if item.relative then self.active.name = item.relative:match("[^/]+$") or self.active.name end
  self:replay()
end

local function revise_size(self, e, n)
  if n and n >= 0 and n ~= e.size then
    if self.expected_bytes then
      if not e.size then self.unknown_sizes = self.unknown_sizes - 1 end
      self.expected_bytes = self.expected_bytes + n - (e.size or 0)
    end
    e.size = n
  end
end

function Files:progress(url, received, total)
  local e = self.active
  if not e or (url ~= e.url and url ~= e.wire_url) then return end
  e.received = math.max(0, tonumber(received) or 0)
  if tonumber(total) and tonumber(total) > 0 then revise_size(self, e, tonumber(total)) end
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
    local n = tonumber(size) or e.size or e.received
    revise_size(self, e, n)
    e.received = n
    e.result = n and ("Saved " .. bytes(n)) or "Saved"
  end
  self.finished_bytes = (self.finished_bytes or 0) + (e.received or 0)
  self.active = nil
  self:replay()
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
  if not self.batch and not self.available then self:reset_counts() end
  self:reveal()
  size = tonumber(size)
  self.total = self.total + 1
  if self.expected_bytes then expected(self, size) end
  if err then self.failed = self.failed + 1 else self.saved = self.saved + 1 end
  self.finished_bytes = (self.finished_bytes or 0) + (size or 0)
  local e = self:record(url or "(not reported by Mudlet)", path,
    err and ("Failed: " .. tostring(err)) or "Saved")
  e.size, e.received = size, size or 0
  self:replay()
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
