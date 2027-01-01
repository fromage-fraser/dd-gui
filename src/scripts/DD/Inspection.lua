DD_GUI = DD_GUI or {}
local lfs = require "lfs"
local Art = DD_GUI.Inspection or {}
DD_GUI.Inspection = Art
local extra_root = {room = "custom_rooms/extras/room/", item = "items/extras/item/"}
-- DD4's autocoin look-in reports the same two item prototypes for every
-- defeated mob (OBJ_VNUM_CORPSE_NPC and OBJ_VNUM_REMAINS in merc.h).
local shared_remains = {["10"] = true, ["571"] = true}

-- Index only catalogued images. The slug is descriptive; the identity is the
-- prototype vnum (plus the owner and first matched keyword for extra art).
function Art:index(catalog, path, size)
  local mob = path:match("^mobs/(%d+)_[^/]+%.png$")
  if mob then
    local entry = {path=path, size=size}
    catalog[path] = entry
    -- Some vnums have multiple portraits. Only fall back by ID if unambiguous.
    local key = "mob:" .. mob
    if catalog[key] == nil then catalog[key] = entry
    elseif catalog[key] and catalog[key].path ~= path then catalog[key] = false end
    return
  end
  local id = path:match("^items/(%d+)_[^/]+%.png$")
  local owner, detail = "item", ""
  if not id then
    local root
    root, owner, id, detail = path:match("^([^/]+/extras/(%a+)/)(%d+)_([a-z0-9_%-]+)%.png$")
    if not id or extra_root[owner] ~= root then return end
  end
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
  if self.caption then self.caption:hide() end
  if self.health then self.health:hide() end
  self.fields, self.columns, self.caption_mode = nil, nil, nil
end

function Art:clear_layers()
  self:stop()
  if self.canvas then
    DD_GUI.ImageFit.widgets[self.picture.name] = nil
    self.canvas:delete()
    self.shade:delete()
    if self.caption then self.caption:delete(); self.caption = nil end
    if self.health then self.health:delete(); self.health = nil end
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
  self.caption = Geyser.MiniConsole:new({name="DD_GUI.Inspection.Caption", x="4%", y="72%",
    width="92%", height="25%", fontSize=10, color="black", autoWrap=false, scrollBar=false}, DD_GUI.EnemyBox)
  if DD_GUI.Theme then DD_GUI.Theme:style_console(self.caption, 10) end
  self.health = Geyser.Gauge:new({name="DD_GUI.Inspection.Health", x="4%", y="85%",
    width="92%", height="10%", strict=true}, DD_GUI.EnemyBox)
  local theme = DD_GUI.Theme
  self.health.back:setStyleSheet(theme:gauge_back_css())
  theme:style_label(self.health.text, 9, true)
  self.health.text:setFgColor("white")
  self.health.text:setAlignment("center")
  self.health:hide()
  self.caption:hide()
  self.canvas:hide()
  self.shade:hide()
end

local function caption_fields(data)
  if type(data.name) ~= "string" then return end
  local function plain(s)
    return (s:gsub("\27%[[%d;]*m", ""):gsub("{[xXrRgGyYbBmMcCwWD]", ""):gsub("%s+", " "):match("^%s*(.-)%s*$"))
  end
  local function display_title(s)
    local text = utf8 and utf8.gsub and utf8.upper and utf8 or string
    return (text.gsub(plain(s), "^([%p%s]*)(%a)", function(prefix, first)
      return prefix .. text.upper(first)
    end))
  end
  if data.owner == "mob" then
    local hp, max = tonumber(data.hp), tonumber(data.maxhp)
    if hp and max then
      return {mob=true, name=display_title(data.name),
        ratio=max > 0 and math.max(0, math.min(1, hp / max)) or 0}
    end
    return
  end
  if data.owner ~= "item" or type(data.type) ~= "string"
      or not tonumber(data.weight) or not tonumber(data.value) or not tonumber(data.level) then return end
  return {name=display_title(data.name), type=display_title(data.type),
    weight=tostring(data.weight), value=tostring(data.value), level=tostring(data.level)}
end

-- Lay out in the same monospace cells as the room console. Keep values literal
-- (an item named "<red>" is text, not a Mudlet colour instruction).
local function cells(s) return (s:gsub("[\128-\191]", "")):len() end
local function fit(s, width)
  if cells(s) <= width then return s end
  local out = {}
  for c in s:gmatch("[^\128-\191][\128-\191]*") do
    if #out >= width-2 then break end
    out[#out+1] = c
  end
  return table.concat(out) .. ".."
end

function Art:draw_caption()
  local c, f = self.caption, self.fields
  local cols = math.max(1, c:getColumnCount()-1)
  if self.columns == cols then return end
  self.columns = cols
  c:clear()
  local pos = 0
  local function newline() c:echo("\n"); pos = 0 end
  local function field(label, value, start)
    local gap = math.max(0, (start or 0) - pos)
    c:cecho(string.rep(" ",gap) .. "<white>" .. label .. ": ")
    setFgColor(c.name, unpack(color_table.ansi_white))
    c:echo(value)
    pos = pos + gap + #label + 2 + cells(value)
  end
  if f.mob then field("Name", fit(f.name, cols-6)); return end
  local typewidth = 6 + cells(f.type)
  local mid = math.floor(cols * 0.40)
  local typecol = math.max(mid, 8 + cells(f.name))
  if typecol + typewidth <= cols or self.caption_mode == "combat" then
    typecol = math.min(typecol, math.max(mid, cols-typewidth))
    field("Name", fit(f.name, typecol-7)); field("Type", fit(f.type, cols-typecol-6), typecol)
  else
    field("Name", fit(f.name, cols-6)); newline(); field("Type", fit(f.type, cols-6))
  end
  newline()
  field("Weight", f.weight)
  local valuecol = math.max(pos+2, mid)
  local levelcol = math.max(valuecol+9+#f.value, math.floor(cols * 0.73))
  if levelcol + 7 + #f.level > cols then
    valuecol = pos+1
    levelcol = valuecol + 8 + #f.value
  end
  if valuecol + 7 + #f.value > cols then newline(); valuecol = 0 end
  field("Value", f.value, valuecol)
  if levelcol + 7 + #f.level > cols then newline(); levelcol = 0 end
  field("Level", f.level, levelcol)
end

function Art:raise()
  if not self.displayed then return end
  if self.fields and self.caption_mode ~= DD_GUI.enemy_panel_mode then
    self.caption_mode, self.columns = DD_GUI.enemy_panel_mode, nil
    local keep_combat_bar = self.caption_mode == "combat" and not self.fields.mob
    self.caption:resize("92%", keep_combat_bar and "13%" or "25%")
    self.shade:resize("92%", keep_combat_bar and "79%" or "91%")
  end
  if not self.canvas.hidden then self.canvas:raiseAll() end
  if self.fields and not self.caption.hidden then self:draw_caption(); self.caption:raise() end
  if self.fields and self.fields.mob and not self.caption.hidden then self.health:raiseAll() end
  if not self.shade.hidden then self.shade:raise() end
end

function Art:show(path, fields, just_downloaded)
  self:stop()
  if not DD_GUI.EnemyBox then return end
  local w,h = getImageSize(path)
  if not (tonumber(w) and w > 0 and tonumber(h) and h > 0) then return end
  self:layers()
  self.displayed = path
  self.fields = fields
  self.shade:resize("92%", fields and "91%" or "63%")
  self:raise()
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
  local function hold()
    self.shade:hide()
    after(4, function()
      fade(0, 255, function()
        self.canvas:hide()
        self.caption:hide()
        self.health:hide()
        fade(255, 0, function() self:stop() end)
      end)
    end)
  end
  local function reveal()
    DD_GUI.ImageFit:set(self.picture, self.canvas, path, {
      x_ratio=0, y_ratio=0, width_ratio=1, height_ratio=1, align_x="center", align_y="center", stretch=false})
    self.canvas:show()
    if fields then self.caption:show() end
    if fields and fields.mob then
      local theme = DD_GUI.Theme
      self.health.front:setStyleSheet(theme:gauge_front_css(theme:gauge_fill_color(theme.colors.hp, fields.ratio)))
      self.health:setValue(fields.ratio * 100, 100, "HITS")
      self.health:show()
    end
    self:raise()
    if just_downloaded then hold() else fade(255, 0, hold) end
  end
  -- We've already waited for the download. Give the new picture its full
  -- four seconds on screen without waiting through another transition.
  if just_downloaded then reveal() else fade(0, 255, reveal) end
end

local function room_id()
  local id = gmcp and gmcp.Room and gmcp.Room.Info and gmcp.Room.Info.vnum
  return id and tostring(id)
end

local function checking_catalog()
  return DD_GUI.content_download_list_active or DD_GUI.content_manifest_scan
end

function Art:missing()
  local r = self.request
  if r and r.owner == "mob" and r.room == room_id() then
    self:show(DD_GUI.asset_path("mobs/0_default.png"), r.fields)
  else
    self:stop()
  end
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
    local asset = entry(extra_root[owner] .. id .. "_" .. detail .. ".png")
    if asset or checking_catalog() then return asset end
  end
  if owner ~= "item" or lfs.attributes(root, "mode") ~= "directory" then return end
  local best
  for file in lfs.dir(root) do
    if file:match("^" .. id .. "_.*%.png$") and (not best or file < best) then best = file end
  end
  if best then return entry("items/" .. best) end
end

function Art:resolve()
  local r = self.request
  if not r then return end
  if r.room ~= room_id() then self:stop(); return end
  if not self.catalog then
    if r.owner == "mob" then
      local rel = r.portrait
      if rel:match("^mobs/%d+_[^/\\]+%.png$") then
        local path = DD_GUI.asset_path(rel)
        if lfs.attributes(path, "mode") == "file" then self:show(path, r.fields) end
      end
    else
      local cached = cached_entry(r.owner, r.id, r.detail)
      if cached then self:show(DD_GUI.asset_path(cached.path), r.fields) end
    end
    return
  end
  local asset
  if r.owner == "mob" then
    asset = self.catalog[r.portrait] or self.catalog["mob:" .. r.id]
  else
    local base = r.owner .. ":" .. r.id .. ":"
    asset = self.catalog[base .. r.detail]
    -- The new list may have a picture for the detail. Showing the ordinary
    -- item here would end the request before that picture can arrive.
    if not asset and r.owner == "item" and not checking_catalog() then
      asset = self.catalog[base]
    end
  end
  if not asset then
    if not checking_catalog() then self:missing() end
    return
  end
  local path = DD_GUI.asset_path(asset.path)
  if path ~= "" and lfs.attributes(path, "size") == asset.size then
    self:show(path, r.fields)
  elseif not checking_catalog() then
    self.wanted = asset.path
    r.size = asset.size
    r.target = DD_GUI.request_inspection_media(asset.path, asset.size)
  end
end

function Art:downloaded(path, failed)
  local r = self.request
  if not r or not r.target or r.target ~= path then return end
  if r.room ~= room_id() then self:stop(); return end
  -- Resolving a short transfer again would queue the same file indefinitely.
  if failed or lfs.attributes(path, "size") ~= r.size then self:missing(); return end
  self:show(path, r.fields, true)
end

function Art:inspect(data)
  if type(data) ~= "table" then return end
  local owner, id, detail = data.owner, tostring(data.vnum or ""), data.detail or ""
  if owner == "item" and shared_remains[id] then return end
  if (owner ~= "room" and owner ~= "item" and owner ~= "mob") or not id:match("^%d+$")
      or type(detail) ~= "string" or not detail:match("^[a-z0-9_%-]*$") then return end
  local fields = caption_fields(data)
  if owner == "mob" and (not fields or detail ~= "" or tonumber(id) == 0) then return end
  self:stop()
  self.request = {owner=owner, id=id, detail=detail, room=room_id(), fields=fields}
  if owner == "mob" then self.request.portrait = DD_GUI.enemy_portrait_path(id, data.name) end
  local r = self.request
  local function expire()
    if self.request ~= r then return end
    self.expiry = nil
    if r.room ~= room_id() then self:stop(); return end
    -- The catalogue or a download ahead of us can take longer than 15 seconds.
    if checking_catalog() or (r.target and DD_GUI.inspection_media_pending(r.target)) then
      self.expiry = tempTimer(15, expire)
    else
      self:missing()
    end
  end
  self.expiry = tempTimer(15, expire)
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
  registerAnonymousEventHandler("gmcp.Room.Info", function()
    if Art.request and Art.request.room ~= room_id() then Art:stop() end
  end),
  registerAnonymousEventHandler("gmcp.Room.Visibility", function()
    local visibility = gmcp.Room and gmcp.Room.Visibility
    if Art.request and visibility and visibility.visible == false then Art:stop() end
  end),
  registerAnonymousEventHandler("sysDisconnectionEvent", function() Art:stop() end),
}
