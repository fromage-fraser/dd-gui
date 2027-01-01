-- Run from the repository root with Lua 5.1. No network or filesystem writes.
local handlers, timers, next_id = {}, {}, 0
local function noop() end
function tempTimer(_, fn)
  next_id = next_id + 1
  timers[next_id] = fn
  return next_id
end
function killTimer(id) timers[id] = nil end
local function fire(id) local fn = assert(timers[id]); killTimer(id); fn() end
function registerAnonymousEventHandler(key, fn) handlers[key] = fn; return key end
function getMudletHomeDir() return "/profile" end
local disk = {}
package.loaded.lfs = { mkdir = noop, attributes = function(path, key)
  if key == "mode" then return disk[path] and "file" end
  if key == "size" then return disk[path] or 32 end
end }
cecho, raiseWindow = noop, noop
local rows = {"32|cached.png"}
function file_exists() return true end
function lines_from() return rows end
local requested
local manifest_requests = 0
function downloadFile(path, url)
  requested = {path = path, url = url}
  if url == FILELIST_URL then manifest_requests = manifest_requests + 1 end
  if url:find("rejected", 1, true) then return nil, "invalid URL" end
  return true, url
end

dofile("src/scripts/DD/folder.lua")
dofile("src/scripts/DD/AssetPaths.lua")
dofile("src/scripts/DD/MediaFiles.lua")
dofile("src/scripts/DD/Inspection.lua")
-- The stub keeps only one handler per event. Save this one before bootstrap.
local inspectionRoomChanged = handlers["gmcp.Room.Info"]
dofile("src/scripts/DD/DD_GUI.AffectsBox.lua")
dofile("src/scripts/DD/GetCustomContent.lua")
local f, tabs = DD_GUI.Files, DD_GUI.Affects
local function widget()
  return { hide = function(w) w.hidden = true end, show = function(w) w.hidden = false end,
    move = noop, resize = function(w, width) w.width = width end, echo = noop,
    raiseAll = noop, setStyleSheet = noop }
end
tabs.tab_buttons = { affects = widget(), quest = widget(), files = widget() }
tabs.consoles = { affects = widget(), quest = widget(), files = widget() }
tabs.tab_labels = {}
local function bar()
  local w = widget()
  w.text = {setFontSize = noop, setAlignment = noop}
  w.back, w.front = widget(), widget()
  function w:setValue(n, _, label) self.percent, self.label = n, label end
  function w:setToolTip(tip) self.tip = tip end
  return w
end
Geyser = {Gauge = {new = bar}}
DD_GUI.Theme = {gauge_front_css = noop, gauge_back_css = noop, tab_css = noop}
f.rows, f.gauge = {}, bar()
tabs:switch_tab("quest")
local function manifest()
  get_custom_content()
  onDownloadDone("sysDownloadDone", FILELIST_LOCAL)
  fire(DD_GUI.content_download_timer)
end
manifest()
assert(tabs.tab_buttons.files.hidden and not f.available and not DD_GUI.content_download_active)
rows = {"2048|first.png", "1024|sound.ogg", "128|rejected.png"}
gmcp = {Char = {Base = {name = "test"}}}
manifest()
assert(f.active.name == "first.png" and tabs.current_tab == "quest" and #f.rows == 0)
assert(not tabs.tab_buttons.files.hidden and tabs.tab_buttons.quest.width ~= "50%")
handlers.sysDownloadFileProgress(nil, "unrelated", 45, 100)
assert(f.active.received == 0)
handlers.sysDownloadFileProgress(nil, f.active.url, 1024, nil)
tabs:switch_tab("files")
assert(f.gauge.percent == 32 and f.gauge.label:find("0/3 files") and f.gauge.tip:find("3 remaining"))
assert(#f.rows == 1 and f.rows[1].percent == 50 and f.rows[1].label:find("first.png", 1, true))
assert(f.rows[1].tip:find("Remote: https://") and f.rows[1].tip:find("Local: "))
onDownloadError("sysDownloadError", "unrelated", "/some/other/path")
assert(f.active.name == "first.png")
onDownloadDone(nil, f.active.path, 2048)
fire(DD_GUI.content_download_timer)
onDownloadError("sysDownloadError", "HTTP 404", f.active.path)
fire(DD_GUI.content_download_timer)
fire(DD_GUI.content_download_timer)
assert(not DD_GUI.content_download_active and f.failed == 2 and f.saved == 1)
assert(#f.rows == 3 and f.rows[2].tip:find("HTTP 404") and f.rows[1].tip:find("invalid URL"))
assert(f.rows[3].percent == 100 and f.gauge.percent == 64 and f.gauge.label:find("2 failed"))
assert(f.gauge.tip:find("0 remaining") and f.gauge.tip:find("2048 B / 3200 B"))
fire(f.expiry)
assert(tabs.current_tab == "files" and not tabs.tab_buttons.files.hidden)
tabs:switch_tab("quest")
assert(tabs.tab_buttons.files.hidden and tabs.tab_buttons.quest.width == "50%")
gmcp = {Client = {Media = {Play = {name = "bell.ogg", url = "https://example.test/audio/"}}}}
handlers["gmcp.Client.Media.Play"]("gmcp.Client.Media.Play")
assert(not f.available)
onDownloadDone(nil, "/profile/media/bell.ogg", 256)
assert(f.available and tabs.current_tab == "quest")
tabs:switch_tab("files")
assert(f.rows[1].tip:find("https://example.test/audio/bell.ogg", 1, true))
assert(f.rows[2].hidden and f.rows[3].hidden and f.gauge.percent == 100)
tabs:switch_tab("affects")
fire(f.expiry)
assert(tabs.tab_buttons.files.hidden and tabs.current_tab == "affects")
DD_GUI.content_download_active = true
DD_GUI.content_download_path = ms_path .. "/old.png"
downloadQueue[1] = {url = CONTENT_BASE .. "next.ogg", saveto = ms_path .. "/next.ogg"}
dofile("src/scripts/DD/GetCustomContent.lua")
assert(f.active.name == "old.png" and f.total == 2 and f.available)
local watchdog = next_id
handlers.sysDownloadFileProgress(nil, f.active.url, 100, 200)
fire(watchdog)
assert(f.active.name == "old.png")
fire(next_id)
assert(f.failed == 1)
fire(DD_GUI.content_download_timer)
assert(f.active.name == "next.ogg")
onDownloadDone(nil, f.active.path, 512)
fire(DD_GUI.content_download_timer)
assert(not DD_GUI.content_download_active and f.saved == 1)

local cached, escaped = DD_GUI.media_cache_relative, DD_GUI.media_url_path
local rooms = {"39002_a__gforest_w?_x.png", "39003_what_s_this?.png", "39039_a...hallway??.png"}
for _, room in ipairs(rooms) do
  local rel = "custom_rooms/" .. room
  assert(cached(rel, false) == rel and not cached(rel, true):find("?", 1, true))
  assert(cached(rel, true) ~= cached(rel:gsub("%?", "_"), true))
  assert(escaped(rel):find("%%3F") and not escaped(rel):find("?", 1, true))
  rows = {"2048|" .. rel}
  manifest()
  assert(requested.url == CONTENT_BASE .. escaped(rel))
  assert(requested.path == ms_path .. "/" .. cached(rel))
  disk[requested.path] = 2048
  onDownloadDone(nil, requested.path, 2048)
  fire(DD_GUI.content_download_timer)
  assert(DD_GUI.asset_path(rel) == requested.path)
  manifest()
  assert(not f.active and not DD_GUI.content_download_active)
end
assert(escaped("a %3F/#|.png") == "a%20%253F/%23%7C.png")
assert(cached("a/~3F?.png", true) ~= cached("a/?~3F.png", true))
assert(cached("aux/CON.txt", true) == ".dd-escaped/~61ux/~43ON.txt")
assert(cached("img/end. ", true) == ".dd-escaped/img/end~2E~20")
assert(not cached("../escape.png", true) and not cached("/abs.png", false))
assert(not cached(".DD-ESCAPED/image.png", true))
local raw = "custom_rooms/legacy?|.png"
DD_GUI.content_download_active = true
downloadQueue[1] = {saveto = ms_path .. "/" .. raw, url = CONTENT_BASE .. raw}
start_next_download()
assert(requested.url == CONTENT_BASE .. "custom_rooms/legacy%3F%7C.png")
assert(requested.path == ms_path .. "/" .. cached(raw))
tabs:switch_tab("files")
assert(f.gauge.tip:find("unknown total"))
handlers.sysDownloadFileProgress(nil, requested.url, 80, 160)
handlers.sysDownloadFileProgress(nil, requested.url, 100, 200)
fire(f.repaint)
assert(f.gauge.percent == 50 and f.rows[1].percent == 50 and f.expected_bytes == 200)
for i = 1, 20 do onDownloadDone(nil, "/profile/media/native&" .. i .. ".ogg", 10) end
assert(#f.history == 16 and #f.rows == 16 and f.history[1] == f.active)
assert(f.rows[1].percent == 50 and f.rows[2].tip:find("native&amp;20.ogg", 1, true))
assert(f.total == 21 and f.gauge.percent == 75 and f.gauge.tip:find("1 remaining"))
onDownloadDone(nil, requested.path, 200)
assert(f.gauge.percent == 100 and f.gauge.tip:find("400 B / 400 B"))
fire(DD_GUI.content_download_timer)

local art = DD_GUI.Inspection
local show_art = art.show
local displayed, fields
art.show = function(self, path, metadata) self:stop(); displayed, fields = path, metadata end
rows = {"70|mobs/1_test.png", "287928|items/916_a_lute.png",
  "500|items/extras/item/916_runes.png", "123|custom_rooms/extras/room/22_runes.png"}
gmcp.Room = {Info={vnum=22}}
manifest()
local item = {owner="item", vnum=916, detail="", name="{Ga <red> lute{x", type="instrument", weight=3, value=0, level=12}
art:inspect(item)
item.value = 900
assert(art.wanted == "items/916_a_lute.png" and downloadQueue[1].relative == art.wanted)
onDownloadDone(nil, f.active.path, 70)
fire(DD_GUI.content_download_timer)
local lute = f.active.path
disk[lute] = 287928
onDownloadDone(nil, lute, 287928)
assert(displayed == lute)
assert(fields.name == "A <red> lute" and fields.type == "Instrument" and fields.value == "0")
local columns, printed = 46, ""
art.fields = fields
color_table, setFgColor = {ansi_white={192,192,192}}, noop
art.caption = {getColumnCount=function() return columns end, clear=function() printed="" end,
  cecho=function(_, s) printed=printed..s:gsub("<white>", "") end,
  echo=function(_, s) printed=printed..s end, hide=noop}
art:draw_caption()
assert(printed:match("^Name: A <red> lute +Type: Instrument\nWeight: 3 +Value: 0 +Level: 12$"))
columns = 31
art:draw_caption()
assert(printed:match("^Name: A <red> lute\nType: Instrument\n"))
for line in printed:gmatch("[^\n]+") do assert(#line <= columns-1, line) end
art.caption=nil
item.name, item.type = "'oTA's Lute'", "magic Instrument"
art:inspect(item)
assert(fields.name == "'OTA's Lute'" and fields.type == "Magic Instrument")
displayed=nil
art:inspect({owner="room", vnum=22, detail="missing"})
assert(not displayed and not art.wanted)
art:inspect({owner="item", vnum=916, detail="missing"})
assert(displayed == lute and not fields)
art:inspect({owner="item", vnum=916, detail="runes"})
assert(art.wanted == "items/extras/item/916_runes.png")
art:inspect({owner="room", vnum=22, detail="runes"})
assert(art.wanted == "custom_rooms/extras/room/22_runes.png")
assert(downloadQueue[1].url == CONTENT_BASE .. art.wanted)
gmcp.Room.Info.vnum = 24
art:resolve()
assert(not art.request)
art:inspect({owner="item", vnum=111, detail=""})
assert(not art.wanted and not art.request)
disk[lute] = nil
art:inspect({owner="item", vnum=916, detail=""})
assert(downloadQueue[1].relative == "items/916_a_lute.png" and f.total == 5)

-- A manual refresh during a batch must not interrupt it or lose new uploads.
-- Nothing below inspects an item to trigger its download.
local before = manifest_requests
local message
cecho = function(s) message = s end
art:stop()
tabs:switch_tab("quest")
dofile("src/aliases/DD/gcc.lua")
dofile("src/aliases/DD/gcc.lua")
assert(tabs.current_tab == "files" and DD_GUI.content_sync_again and manifest_requests == before)
local function save_active()
  local e = assert(f.active)
  disk[e.path] = e.size
  onDownloadDone(nil, e.path, e.size)
  fire(DD_GUI.content_download_timer)
end
if not f.active then fire(DD_GUI.content_download_timer) end
while f.active do save_active() end
assert(manifest_requests == before+1 and requested.url == FILELIST_URL)
rows = {"287928|items/916_a_lute.png", "209|items/927_a_cell_key.png"}
onDownloadDone(nil, FILELIST_LOCAL)
fire(DD_GUI.content_download_timer)
assert(f.total == 1 and f.active.name == "927_a_cell_key.png")
assert(message:find("object images: 1", 1, true))
save_active()
assert(not DD_GUI.content_download_active and manifest_requests == before+1)

-- Bootstrap on an existing GUI also syncs. Focus recovery only redraws;
-- login refreshes in the background; explicit sync selects Files if needed.
dofile("src/scripts/DD/UpdateFunctions/bootstrap.lua")
DD_GUI.bootstrap_ready, DD_GUI.bootstrap_version = true, DD_GUI.package_version
DD_GUI.remove_conflicting_generic_mapper = noop
tabs:switch_tab("quest")
bootstrap("focus")
assert(manifest_requests == before+1)
bootstrap("login")
assert(manifest_requests == before+2)
rows[3] = "400|items/928_ring.png"
onDownloadDone(nil, FILELIST_LOCAL)
fire(DD_GUI.content_download_timer)
assert(tabs.current_tab == "quest" and f.active.name == "928_ring.png")
save_active()
bootstrap()
rows[4] = "800|items/929_bracelet.png"
onDownloadDone(nil, FILELIST_LOCAL)
fire(DD_GUI.content_download_timer)
assert(tabs.current_tab == "files" and f.active.name == "929_bracelet.png")
save_active()
tabs:switch_tab("quest")
dofile("src/aliases/DD/gcc.lua")
onDownloadDone(nil, FILELIST_LOCAL)
fire(DD_GUI.content_download_timer)
assert(message:find("All 4 published object images are cached", 1, true))
assert(tabs.current_tab == "quest" and not f.active)

local room_extra, object_extra = "custom_rooms/extras/room/910_throne.png", "items/extras/item/910_throne.png"
local catalog = {}
for _,path in ipairs({"items/extras/room/910_throne.png", "custom_rooms/910_throne.png", "custom_rooms/extras/item/910_throne.png"}) do
  art:index(catalog, path, 123)
end
assert(not next(catalog))
art:index(catalog, room_extra, 123)
art:index(catalog, object_extra, 123)
assert(catalog["room:910:throne"].path == room_extra and catalog["item:910:throne"].path == object_extra)
-- Cached art works before the manifest arrives, without resolving to an
-- object extra with the same vnum and keyword.
art.catalog = nil
for owner, path in pairs({item=object_extra, room=room_extra}) do
  disk[ms_path .. "/" .. path] = 123
  art:inspect({owner=owner, vnum=910, detail="throne"})
  assert(displayed == ms_path .. "/" .. path)
end
-- A mob's instance health and name are independent of the combat surface.
local portrait = "mobs/3123_the_guard.png"
art.catalog = {}
art:index(art.catalog, portrait, 4096)
disk[ms_path .. "/" .. portrait] = 4096
local mob = {owner="mob", vnum=3123, name="the guard", hp=7, maxhp=20, level=85}
art:inspect(mob)
assert(displayed == ms_path.."/"..portrait and fields.name=="The guard" and fields.ratio==0.35 and not fields.level)
art:index(art.catalog, "mobs/3123_a_second_guard.png", 500)
art:inspect(mob)
assert(displayed == ms_path.."/"..portrait)
mob.name, mob.hp, mob.maxhp = "someone else", -1, 0
art:inspect(mob)
assert(displayed == DD_GUI.asset_path("mobs/0_default.png") and fields.ratio==0)
mob.name, mob.hp, mob.maxhp = "the guard", 27, 20
art:inspect(mob)
assert(fields.ratio==1)
local metadata=fields
local function layer()
  local w=widget()
  w.raise, w.raiseAll, w.setStyleSheet=noop,noop,noop
  return w
end
art.canvas,art.picture,art.caption,art.shade,art.health=layer(),layer(),layer(),layer(),layer()
art.caption.getColumnCount=function() return 45 end
art.caption.clear=function() printed="" end
art.caption.cecho=function(_,s) printed=printed..s:gsub("<white>", "") end
art.caption.echo=function(_,s) printed=printed..s end
art.health.front=layer()
art.health.setValue=function(w,hp,max,text) w.hp,w.max,w.text=hp,max,text end
DD_GUI.EnemyBox, DD_GUI.ImageFit, DD_GUI.enemy_panel_mode = {}, {set=noop}, "combat"
DD_GUI.Theme.colors, DD_GUI.Theme.gauge_fill_color = {hp="red"}, noop
getImageSize=function() return 560,300 end
art.show=show_art
art:show(displayed, metadata)
assert(art.health.hidden)
while art.shade.hidden==false do fire(art.timer) end
assert(not art.health.hidden and art.health.hp==100 and art.health.text=="HITS")
assert(printed=="Name: The guard" and DD_GUI.enemy_panel_mode=="combat")
while art.timer do fire(art.timer) end
assert(art.health.hidden and art.caption.hidden and art.canvas.hidden and DD_GUI.enemy_panel_mode=="combat")

-- One LOOK must be enough, even if the file list or transfer takes over 15s.
do
  local paintings = {}
  DD_GUI.ImageFit.set = function(_, _, _, path) paintings[#paintings+1] = path end
  local guard = {owner="mob", vnum=780, name="a guard?", hp=5, maxhp=20}
  local sword = {owner="item", vnum=780, name="a sword", type="weapon", weight=2, value=6, level=8}
  local mob_art = "mobs/780_a_guard?.png"
  local object_art = "items/780_a_sword.png"
  gmcp.Char = {}
  local function inspect(data)
    gmcp.Char.Inspection = data
    handlers["gmcp.Char.Inspection"]()
  end
  local function slow()
    if art.expiry then fire(art.expiry) end
    assert(art.request and not art.displayed, "keep waiting for the requested image")
  end
  local function finish()
    local e = assert(f.active)
    disk[e.path] = e.size
    onDownloadDone("sysDownloadDone", (e.path:gsub("/", "\\")), e.size)
    return e.path
  end
  rows = {"330|"..object_art, "710|"..mob_art, "410|items/extras/item/780_hilt.png"}
  get_custom_content()
  inspect(mob)
  assert(art.displayed == ms_path.."/"..portrait, "cached art works during a catalogue refresh")
  inspect(guard)
  slow()
  onDownloadDone(nil, FILELIST_LOCAL)
  fire(DD_GUI.content_download_timer)
  assert(f.active.path == ms_path.."/"..cached(mob_art))
  slow()
  local completed = finish()
  assert(paintings[1] == completed and not art.canvas.hidden and art.shade.hidden)
  assert(not art.health.hidden and art.health.hp == 25 and printed == "Name: A guard?")
  assert(not art.request and not art.wanted)
  inspect(sword)
  sword.value = 200
  slow()
  fire(DD_GUI.content_download_timer)
  slow()
  completed = finish()
  assert(paintings[2] == completed and art.fields.value == "6" and not art.caption.hidden and art.health.hidden)
  while art.timer do fire(art.timer) end
  assert(art.canvas.hidden and art.caption.hidden and DD_GUI.enemy_panel_mode == "combat")

  -- A new inspection wins even with matching vnums. The old file still caches.
  fire(DD_GUI.content_download_timer)
  sword.detail = "hilt"
  inspect(sword)
  disk[ms_path.."/"..cached(mob_art)] = nil
  inspect(guard)
  finish()
  assert(art.wanted == mob_art and #paintings == 2)
  fire(DD_GUI.content_download_timer)
  local original = gmcp.Room.Info.vnum
  gmcp.Room.Info.vnum = 99
  inspectionRoomChanged()
  gmcp.Room.Info.vnum = original
  inspectionRoomChanged()
  finish()
  assert(not art.request and #paintings == 2)
  fire(DD_GUI.content_download_timer)

  disk[ms_path.."/"..object_art] = nil
  sword.detail = ""
  inspect(sword)
  fire(DD_GUI.content_download_timer)
  onDownloadError(nil, "HTTP 404", f.active.path)
  fire(DD_GUI.content_download_timer)
  assert(not art.request and not art.displayed and not DD_GUI.content_download_active)
  inspect(sword)
  fire(DD_GUI.content_download_timer)
  disk[f.active.path] = 12
  onDownloadDone(nil, f.active.path, 12)
  fire(DD_GUI.content_download_timer)
  assert(not art.request and #paintings == 2 and not f.active, "do not requeue a truncated file forever")
  inspect(sword)
  fire(DD_GUI.content_download_timer)
  gmcp.Room.Visibility = {visible=false}
  handlers["gmcp.Room.Visibility"]()
  gmcp.Room.Visibility = nil
  assert(not art.request)
  inspect(sword)
  handlers.sysDisconnectionEvent()
  finish()
  fire(DD_GUI.content_download_timer)
  assert(not art.displayed and #paintings == 2)
  DD_GUI.ImageFit.set = noop
end
print("Delayed inspection downloads passed")

-- The same vnum and keyword can have separate room and object illustrations.
-- A general portrait in the cache must not swallow the more specific LOOK.
do
  local general = "items/910_a_throne.png"
  local illustrated = {owner="item", vnum=910, detail="throne", name="a throne",
    type="furniture", weight=50, value=99, level=5}
  local scenery = {owner="room", vnum=910, detail="throne"}
  local here = gmcp.Room.Info.vnum
  gmcp.Room.Info.vnum = 910
  local paintings = {}
  DD_GUI.ImageFit.set = function(_, _, _, path) paintings[#paintings+1] = path end
  local function look(data)
    gmcp.Char.Inspection = data
    handlers["gmcp.Char.Inspection"]()
  end
  local function path(rel) return ms_path.."/"..rel end
  disk[path(general)] = 450
  disk[path(room_extra)], disk[path(object_extra)] = nil, nil
  rows = {"450|"..general, "700|"..room_extra, "800|"..object_extra}
  art.catalog = {}
  art:index(art.catalog, general, 450)
  get_custom_content()
  look(illustrated)
  assert(art.request and not art.displayed, "wait for the refreshed list before choosing the default portrait")
  fire(art.expiry)
  onDownloadDone(nil, FILELIST_LOCAL)
  fire(DD_GUI.content_download_timer)
  assert(f.active.path == path(object_extra))
  save_active()
  assert(paintings[1] == path(object_extra) and art.shade.hidden and not art.caption.hidden)
  assert(art.fields.name == "A throne" and art.fields.value == "99")
  look(scenery)
  fire(art.expiry)
  assert(art.wanted == room_extra and f.active.path == path(room_extra))
  save_active()
  assert(paintings[2] == path(room_extra) and not art.canvas.hidden and art.shade.hidden)
  assert(art.caption.hidden and art.health.hidden and not art.fields)
  while art.timer do fire(art.timer) end
  assert(art.canvas.hidden and #paintings == 2)

  -- A late object detail cannot replace a room detail with the same key.
  disk[path(object_extra)] = nil
  look(illustrated)
  fire(DD_GUI.content_download_timer)
  look(scenery)
  save_active()
  assert(art.displayed == path(room_extra))
  art:stop()
  look({owner="item", vnum=910, detail="unillustrated"})
  assert(art.displayed == path(general))
  look({owner="room", vnum=910, detail="unillustrated"})
  assert(not art.displayed and not art.request)
  -- At login we may only have the general item on disk. If the file list
  -- fails, use that picture rather than leaving the request pending.
  local lfs = require "lfs"
  local attributes, dir, previous = lfs.attributes, lfs.dir, art.catalog
  lfs.attributes = function(file, key)
    if file == path("items") and key == "mode" then return "directory" end
    if disk[file] then return attributes(file, key) end
  end
  lfs.dir = function() return string.gmatch("910_a_throne.png", "%S+") end
  disk[path(object_extra)] = nil
  art.catalog = nil
  get_custom_content()
  look(illustrated)
  assert(art.request and not art.displayed)
  onDownloadError(nil, "offline", FILELIST_LOCAL)
  assert(art.displayed == path(general) and not art.request)
  art:stop()
  lfs.attributes, lfs.dir, art.catalog = attributes, dir, previous
  gmcp.Room.Info.vnum = here
  DD_GUI.ImageFit.set = noop
end
print("Room and object extra description checks passed")

-- DD4's autocoin look-in event can race the combat-to-room fade. Even a
-- cached portrait for the shared corpse must not cover the dying mob.
dofile("src/scripts/DD/EnemyConsole.lua")
Geyser.Label, EnemyFadeLayer = {}, layer()
local replaced = false
DD_GUI.start_enemy_defeat_transition(function() replaced = DD_GUI.enemy_defeat_alpha == 255 end)
assert(DD_GUI.enemy_defeat_phase == "fade_out")
art:index(art.catalog, "items/10_a_corpse.png", 400)
disk[ms_path .. "/items/10_a_corpse.png"] = 400
art:index(art.catalog, "items/571_remains.png", 500)
local fade_timer = next_id
gmcp.Char = {}
for _, id in ipairs({10, "571"}) do
  gmcp.Char.Inspection = {owner="item", vnum=id, detail=""}
  handlers["gmcp.Char.Inspection"]()
  assert(not art.request and not art.displayed and not art.wanted and next_id == fade_timer)
end
while DD_GUI.enemy_defeat_active do fire(next_id) end
assert(replaced and EnemyFadeLayer.hidden and DD_GUI.enemy_panel_mode == "travel")

-- The same number in a different namespace is still a valid inspection.
art:inspect({owner="mob", vnum=10, name="a guard", hp=7, maxhp=20})
assert(art.displayed and art.fields.mob)
art:stop()
art:index(art.catalog, "items/916_a_lute.png", 287928)
art:inspect({owner="item", vnum=916})
assert(art.displayed == lute)
art:stop()
print("Media Files checks passed")

-- Exercise a real queue completion without another Room.Info or LOOK.
DD_GUI.ImageFit = nil
dofile("src/scripts/DD/ImageFit.lua")
dofile("src/scripts/DD/UpdateFunctions/update_travel.lua")
local paintings, captions = {}, 0
local function panel(name)
  local p = widget()
  p.name, p.clear, p.raise = name, noop, noop
  p.get_width, p.get_height = function() return 560 end, function() return 300 end
  return p
end
EnemyConsole, EnemyInfoConsole, EnemyTPConsoleTop = panel("base"), panel("caption"), panel("picture")
EnemyInfoConsole.cecho = function() captions = captions + 1 end
EnemyTPConsoleTop.setBackgroundImage = function(_, path) paintings[#paintings+1] = path end
DD_GUI.enemy_panel_mode, DD_GUI.flash_enemy_panel = "travel", noop
DD_GUI.set_enemy_panel_border, DD_GUI.set_enemy_hitpoints_visible = noop, noop
function file_exists(name) return name == FILELIST_LOCAL or disk[name] ~= nil end
local hall = {vnum="720", name="An Owl's Hall?", sector=1}
local road = {vnum=721, name="West Road", sector=2}
local picture = "custom_rooms/720_an_owl_s_hall?.png"
local image = ms_path .. "/" .. cached(picture)
gmcp.Room.Info, gmcp.Char.Vitals = hall, {position=8}
update_travel()
assert(paintings[1]:match("1_sect_city.png$"))
rows = {"400|custom_rooms/720_old_title.png", "900|" .. picture}
manifest()
assert(f.active.path == image)
disk[image] = 900
onDownloadDone("sysDownloadDone", (image:gsub("/", "\\")), 900)
assert(#paintings == 2 and paintings[2] == image, "the downloaded room should replace the sector immediately")
assert(captions == 1 and #downloadQueue == 1)
fire(DD_GUI.content_download_timer)
save_active()
assert(#paintings == 2, "another picture for the same vnum must not replace the room")

-- An updated painting can arrive at the same cache path.
local function start_room()
  rows = {tostring(disk[image]+1) .. "|" .. picture}
  manifest()
  assert(f.active.path == image)
end
start_room()
save_active()
assert(#paintings == 3 and paintings[3] == image and captions == 1)
start_room()
gmcp.Room.Info = road
update_travel()
save_active()
assert(#paintings == 4 and paintings[4]:match("2_sect_field.png$"))
gmcp.Room.Info = hall
update_travel()
assert(#paintings == 5 and paintings[5] == image)
for _, mode in ipairs({"paused", "combat", "camp", "travel"}) do
  start_room()
  DD_GUI.enemy_panel_mode = mode
  DD_GUI.room_withheld = mode == "travel"
  save_active()
  assert(#paintings == 5, mode)
end
DD_GUI.room_withheld = false
start_room()
gmcp.Char.Vitals.position = "6"
save_active()
gmcp.Char.Vitals.position = 8
start_room()
onDownloadError(nil, "HTTP 404", image)
fire(DD_GUI.content_download_timer)
assert(#paintings == 5 and not DD_GUI.content_download_active)
-- A new background must stay underneath a fade or an inspection.
dofile("src/scripts/DD/RoomFade.lua")
local layers = {}
DD_GUI.RoomFade.panels.travel = {run=true, layer={raise=function() table.insert(layers, "travel") end}}
DD_GUI.enemy_defeat_phase = "fade_in"
EnemyFadeLayer.raise = function() table.insert(layers, "enemy") end
art.displayed = true
art.raise = function() table.insert(layers, "inspection") end
start_room()
save_active()
assert(#paintings == 6 and paintings[6] == image)
assert(table.concat(layers, ",") == "enemy,travel,inspection")
assert(captions == 3 and not DD_GUI.content_download_active)
print("Immediate room image refresh checks passed")

-- A combat portrait should appear even if there is no further combat update.
dofile("src/scripts/DD/HelperFunctions/string_functions.lua")
dofile("src/scripts/DD/UpdateFunctions/update_enemy.lua")
DD_GUI.enemy_defeat_phase, DD_GUI.RoomFade.panels.travel = nil, nil
local pulses, hp_updates = 0, 0
DD_GUI.start_enemy_combat_pulse = function() pulses = pulses + 1 end
EnemyConsoleHitpointsContainer = {raise=function() table.insert(layers, "bar") end}
EnemyConsoleHitpoints = {raise=function() table.insert(layers, "hp") end,
  setValue=function(_, value) assert(value == 750); hp_updates = hp_updates+1 end}
EnemyHitpointsLabel = {raise=function() table.insert(layers, "label") end}
local guard = {isnpc="460",name="an owl's guard?",level="30",hp="15",maxhp="20"}
local knight = {vnum=460,name="a knight",level=30,hp=15,maxhp=20}
local portrait = "mobs/460_an_owl_s_guard?.png"
local guard_file = ms_path .. "/" .. cached(portrait)
local knight_file = ms_path .. "/mobs/460_a_knight.png"
gmcp.Char.Vitals.position, gmcp.Char.Enemies = "6", {{guard}}
paintings, captions = {}, 0
update_enemy()
assert(paintings[1]:match("/mobs/0_default.png$"))
rows = {"700|mobs/460_a_knight.png", "812|"..portrait}
manifest()
assert(f.active.path == guard_file)
layers = {}
disk[guard_file] = 812
onDownloadDone("sysDownloadDone", (guard_file:gsub("/", "\\")), 812)
assert(#paintings == 2 and paintings[2] == guard_file, "the active mob portrait should appear immediately")
assert(captions == 2 and hp_updates == 1 and pulses == 1 and #downloadQueue == 1)
assert(table.concat(layers, ",") == "bar,hp,label,inspection")
fire(DD_GUI.content_download_timer)
save_active()
assert(#paintings == 2, "same vnum, different name")

local function request_guard()
  rows = {tostring(disk[guard_file]+1) .. "|" .. portrait}
  manifest()
  assert(f.active.path == guard_file)
end
request_guard()
gmcp.Char.Enemies = {knight, guard}
update_enemy()
save_active()
assert(#paintings == 3 and paintings[3] == knight_file, "the first enemy changed")
gmcp.Char.Enemies = {{vnum=460,name=guard.name,level=30,hp=15,maxhp=20}}
update_enemy()
assert(paintings[4] == guard_file)
request_guard()
save_active()
assert(#paintings == 5 and paintings[5] == guard_file, "refresh an updated file at the same path")
for _, mode in ipairs({"travel","camp","paused"}) do
  DD_GUI.enemy_panel_mode = mode
  request_guard()
  save_active()
  assert(#paintings == 5, mode)
end
DD_GUI.enemy_panel_mode = "combat"
request_guard()
DD_GUI.enemy_defeat_active = true
save_active()
DD_GUI.enemy_defeat_active = false
request_guard()
gmcp.Char.Vitals.position = 8
save_active()
gmcp.Char.Vitals.position = 6
for _, enemies in ipairs({{}, {{vnum=0,name=guard.name}}, {guard}}) do
  request_guard()
  gmcp.Char.Enemies = enemies
  if enemies[1] == guard then
    onDownloadError(nil, "HTTP 404", guard_file)
    fire(DD_GUI.content_download_timer)
  else
    save_active()
  end
end
assert(#paintings == 5 and not DD_GUI.content_download_active)
print("Immediate combat portrait checks passed")
