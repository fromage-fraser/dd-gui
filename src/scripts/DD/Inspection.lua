DD_GUI = DD_GUI or {}
local lfs = require "lfs"
local Art = DD_GUI.Inspection or {}
DD_GUI.Inspection = Art

-- Index only catalogued images. The slug is descriptive; the identity is the
-- prototype vnum (plus the owner and first matched keyword for extra art).
function Art:index(catalog, path, size)
  local id = path:match("^items/(%d+)_[^/]+%.png$")
  local owner, detail = "item", ""
  if not id then
    owner, id, detail = path:match("^items/extras/(%a+)/(%d+)_([a-z0-9_%-]+)%.png$")
  end
  if not id or (owner ~= "room" and owner ~= "item") then return end
  local key = owner .. ":" .. id .. ":" .. detail
  if not catalog[key] or path < catalog[key].path then
    catalog[key] = {path = path, size = size}
  end
end

function Art:stop()
  if self.timer then killTimer(self.timer); self.timer = nil end
  if self.expiry then killTimer(self.expiry); self.expiry = nil end
  self.request, self.wanted, self.displayed = nil, nil, nil
  if self.canvas then self.canvas:hide(); self.shade:hide() end
end

function Art:clear_layers()
  self:stop()
  if self.canvas then
    DD_GUI.ImageFit.widgets[self.picture.name] = nil
    self.canvas:delete()
    self.shade:delete()
    self.canvas, self.picture, self.shade = nil, nil, nil
  end
end

function Art:layers()
  if self.canvas then return end
  local function label(name, parent, x, y, width, height)
    local w = Geyser.Label:new({name = "DD_GUI.Inspection." .. name,
      x=x, y=y, width=width, height=height}, parent)
    w:setStyleSheet("background-color:black; border:0; margin:0;")
    if DD_GUI.set_widget_clickthrough then DD_GUI.set_widget_clickthrough(w, true) end
    return w
  end
  self.canvas = label("Canvas", DD_GUI.EnemyBox, "4%", "6%", "92%", "63%")
  self.picture = Geyser.MiniConsole:new({name="DD_GUI.Inspection.Picture", x=0, y=0,
    width="100%", height="100%", color="black", scrollBar=false, autoWrap=false}, self.canvas)
  self.shade = label("Shade", DD_GUI.EnemyBox, "4%", "6%", "92%", "63%")
  self.canvas:hide()
  self.shade:hide()
end

function Art:raise()
  if not self.displayed then return end
  if not self.canvas.hidden then self.canvas:raiseAll() end
  if not self.shade.hidden then self.shade:raise() end
end

function Art:show(path)
  if not DD_GUI.EnemyBox then return end
  local w,h = getImageSize(path)
  if not (tonumber(w) and w > 0 and tonumber(h) and h > 0) then return end
  self:stop()
  self:layers()
  self.displayed = path
  local function after(t, fn)
    self.timer = tempTimer(t, function() self.timer = nil; fn() end)
  end
  -- Match the combat portrait's 15 frames at 60 ms per fade. The room or
  -- combat surface stays live underneath, including during the hold.
  local function fade(from, to, done)
    local frame = 0
    self.shade:show()
    self.shade:raise()
    local function step()
      local alpha = math.floor(from + (to - from) * frame / 15 + 0.5)
      self.shade:setStyleSheet(("background-color:rgba(0,0,0,%d); border:0;"):format(alpha))
      if frame == 15 then done(); return end
      frame = frame + 1
      after(0.06, step)
    end
    step()
  end
  fade(0, 255, function()
    DD_GUI.ImageFit:set(self.picture, self.canvas, path, {
      x_ratio=0, y_ratio=0, width_ratio=1, height_ratio=1, align_x="center", align_y="center", stretch=false})
    self.canvas:show()
    self:raise()
    fade(255, 0, function()
      self.shade:hide()
      after(4, function()
        fade(0, 255, function()
          self.canvas:hide()
          fade(255, 0, function() self:stop() end)
        end)
      end)
    end)
  end)
end

local function room_id()
  return gmcp and gmcp.Room and gmcp.Room.Info and gmcp.Room.Info.vnum
end

function Art:resolve()
  local r = self.request
  if not r or not self.catalog then return end
  if r.room ~= room_id() then self:stop(); return end
  local base = r.owner .. ":" .. r.id .. ":"
  local asset = self.catalog[base .. r.detail] or (r.owner == "item" and self.catalog[base])
  if not asset then self:stop(); return end
  local path = DD_GUI.asset_path(asset.path)
  if path ~= "" and lfs.attributes(path, "size") == asset.size then
    self:show(path)
  else
    self.wanted = asset.path
    DD_GUI.request_inspection_media(asset.path, asset.size)
  end
end

function Art:downloaded(path)
  if self.wanted and DD_GUI.asset_path(self.wanted) == path:gsub("\\","/") then self:resolve() end
end

-- Offline or during an upgrade the queue can predate this index. Existing
-- profile art remains usable without waiting for a full manifest download.
local function cached_entry(owner, id, detail)
  local root = DD_GUI.content_path .. "/items"
  local function entry(p)
    local size = lfs.attributes(DD_GUI.content_path .. "/" .. p, "size")
    if size and size > 0 then return {path=p, size=size} end
  end
  if detail ~= "" then
    local asset = entry("items/extras/" .. owner .. "/" .. id .. "_" .. detail .. ".png")
    if asset then return asset end
  end
  if owner ~= "item" or lfs.attributes(root, "mode") ~= "directory" then return end
  local best
  for file in lfs.dir(root) do
    if file:match("^" .. id .. "_.*%.png$") and (not best or file < best) then best = file end
  end
  if best then return entry("items/" .. best) end
end

function Art:inspect(data)
  if type(data) ~= "table" then return end
  local owner, id, detail = data.owner, tostring(data.vnum or ""), data.detail or ""
  if (owner ~= "room" and owner ~= "item") or not id:match("^%d+$")
      or type(detail) ~= "string" or not detail:match("^[a-z0-9_%-]*$") then return end
  self:stop()
  self.request = {owner=owner, id=id, detail=detail, room=room_id()}
  if not self.catalog then
    local asset = cached_entry(owner, id, detail)
    if asset then self:show(DD_GUI.asset_path(asset.path)); return end
  end
  self.expiry = tempTimer(15, function() self.expiry=nil; self:stop() end)
  self:resolve()
end

function Art:unload()
  self:clear_layers()
  for _, id in ipairs(self.handlers or {}) do killAnonymousEventHandler(id) end
  self.handlers = {}
end

Art:unload()
Art.handlers = {
  registerAnonymousEventHandler("gmcp.Char.Inspection", function() Art:inspect(gmcp.Char.Inspection) end),
  registerAnonymousEventHandler("sysDisconnectionEvent", function() Art:stop() end),
}
