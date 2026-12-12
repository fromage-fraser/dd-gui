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
package.loaded.lfs = { mkdir = noop, attributes = function() return 32 end }
ms_path = "/profile/content"
cecho, raiseWindow = noop, noop
local rows = {"32|cached.png"}
function file_exists() return true end
function lines_from() return rows end
function split_str(line) return { line:match("^(%d+)|(.+)$") } end
function downloadFile(_, url)
  if url:find("rejected", 1, true) then return nil, "invalid URL" end
  return true, url
end

dofile("src/scripts/DD/MediaFiles.lua")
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
local log, label = "", ""
f.log = {echo = function(_, s) log = log .. s end, clear = function() log = "" end}
f.gauge = {setValue = function(_, _, _, s) label = s end}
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
assert(f.active.name == "first.png" and tabs.current_tab == "quest" and log == "")
assert(not tabs.tab_buttons.files.hidden and tabs.tab_buttons.quest.width ~= "50%")
handlers.sysDownloadFileProgress(nil, "unrelated", 45, 100)
assert(f.active.received == 0)
handlers.sysDownloadFileProgress(nil, f.active.url, 1024, nil)
tabs:switch_tab("files")
assert(label:find("50%%") and label:find("1/3") and log:find("Remote: https://"))
assert(log:find("first.png", 1, true) and log:find("Local: ", 1, true))
onDownloadError("sysDownloadError", "unrelated", "/some/other/path")
assert(f.active.name == "first.png")
onDownloadDone(nil, f.active.path, 2048)
fire(DD_GUI.content_download_timer)
onDownloadError("sysDownloadError", "HTTP 404", f.active.path)
fire(DD_GUI.content_download_timer)
fire(DD_GUI.content_download_timer)
assert(not DD_GUI.content_download_active and f.failed == 2 and f.saved == 1)
assert(log:find("HTTP 404") and log:find("invalid URL") and label:find("1/3 saved"))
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
assert(log:find("https://example.test/audio/bell.ogg", 1, true))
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
print("Media Files checks passed")
