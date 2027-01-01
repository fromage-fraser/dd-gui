DD_GUI = DD_GUI or {}

local function looks_like_file(relPath)
  -- has a basename with a dot extension and does not end with '/'
  return relPath:match("[^/]+%.[^/]+$") ~= nil
end

-- Globals / constants
local lfs = require "lfs"

downloadQueue = DD_GUI.content_download_queue or downloadQueue or {}
DD_GUI.content_download_queue = downloadQueue
DD_GUI.Files:resume_counts(downloadQueue)
isDownloadingFileList = DD_GUI.content_download_list_active == true
local active_download_path = DD_GUI.content_download_path

-- A previous package source can leave a manifest scan timer alive while
-- Mudlet replaces the package. Cancel that callback before installing the
-- new handler set; otherwise two scanners can walk the same 8,000+ rows.
if DD_GUI.content_manifest_timer and type(killTimer) == "function" then
  pcall(killTimer, DD_GUI.content_manifest_timer)
end
if DD_GUI.content_manifest_scan and not DD_GUI.content_download_path then
  DD_GUI.content_download_active = false
end
DD_GUI.content_manifest_timer = nil
DD_GUI.content_manifest_scan = nil

-- Large first-run content sets can contain thousands of files. Keep one
-- request active and yield between completion callbacks so the client can
-- continue painting and processing input. Persist the state on DD_GUI so a
-- package reload can replace handlers without losing the queue.
local CONTENT_DOWNLOAD_DELAY = 0.05
local CONTENT_MANIFEST_CHUNK_SIZE = 80
local CONTENT_MANIFEST_DELAY = 0.01

local function set_list_download_active(active)
  isDownloadingFileList = active == true
  DD_GUI.content_download_list_active = isDownloadingFileList
end

local function set_active_download(path)
  active_download_path = path
  DD_GUI.content_download_path = path
end

local function clear_content_download_queue()
  downloadQueue = {}
  DD_GUI.content_download_queue = downloadQueue
end

local function schedule_next_download(delay)
  if DD_GUI.content_download_timer then
    return
  end

  if type(tempTimer) ~= "function" then
    start_next_download()
    return
  end

  DD_GUI.content_download_timer = tempTimer(
    delay or CONTENT_DOWNLOAD_DELAY,
    function()
      DD_GUI.content_download_timer = nil
      start_next_download()
    end
  )
end

local function schedule_manifest_chunk(delay, callback)
  if DD_GUI.content_manifest_timer then
    return
  end

  if type(tempTimer) ~= "function" then
    callback()
    return
  end

  DD_GUI.content_manifest_timer = tempTimer(
    delay or CONTENT_MANIFEST_DELAY,
    function()
      DD_GUI.content_manifest_timer = nil
      callback()
    end
  )
end

-- Make the file list path/URL visible to all handlers
FILELIST_LOCAL = ms_path .. "/custom_filelist.txt"
FILELIST_URL   = "https://www.dragons-domain.org/main/gui/custom/files.php"
CONTENT_BASE   = "https://www.dragons-domain.org/main/gui/custom/"

local function normalise_download_path(path)
  return tostring(path or ""):gsub("\\", "/")
end

local function is_dd_gui_download(path)
  local candidate = normalise_download_path(path)
  local root = normalise_download_path(ms_path)

  if candidate == "" or root == "" then
    return false
  end

  return candidate == root or candidate:sub(1, #root + 1) == root .. "/"
end

local function is_same_download(path_a, path_b)
  return normalise_download_path(path_a) == normalise_download_path(path_b)
end

local function relative_content_path(path)
  return normalise_download_path(path):sub(#normalise_download_path(ms_path) + 2)
end

local function media_item(relative, size)
  local cached = DD_GUI.media_cache_relative(relative)
  if not cached then return nil end
  return {relative = relative, saveto = ms_path .. "/" .. cached,
    url = CONTENT_BASE .. DD_GUI.media_url_path(relative), size = size}
end

local environment_assets = {
  [0] = "0_sect_inside.png",
  [1] = "1_sect_city.png",
  [2] = "2_sect_field.png",
  [3] = "3_sect_forest.png",
  [4] = "4_sect_hills.png",
  [5] = "5_sect_mountain.png",
  [6] = "6_sect_water_swim.png",
  [7] = "7_sect_water_noswim.png",
  [8] = "8_sect_underwater.png",
  [9] = "9_sect_air.png",
  [10] = "10_sect_desert.png",
  [11] = "11_sect_swamp.png",
  [12] = "12_sect_underwater_ground.png",
}

local function character_asset_name(name)
  return tostring(name or ""):lower()
    :gsub("[^%w]+", "_")
    :gsub("^_+", "")
    :gsub("_+$", "")
end

local function add_exact_priority(exact, path, priority)
  if path == "" then
    return
  end

  if exact[path] == nil or priority < exact[path] then
    exact[path] = priority
  end
end

local function current_content_prefixes()
  local exact = {}
  local prefixes = {}
  local signature = {}
  local character = gmcp and gmcp.Char
  local room = gmcp and gmcp.Room and gmcp.Room.Info
  if type(room) == "table" then
    local room_vnum = tonumber(room.vnum)
    signature[#signature + 1] = "room:" .. tostring(room_vnum or "")
    signature[#signature + 1] = tostring(room.name or "")
    signature[#signature + 1] = tostring(room.sector or "")
    if room_vnum and room_vnum ~= 0 then
      prefixes[#prefixes + 1] = {
        value = "custom_rooms/" .. room_vnum .. "_",
        priority = 1,
      }
    end

    local sector = tonumber(room.sector)
    if environment_assets[sector] then
      add_exact_priority(exact, "environments/" .. environment_assets[sector], 2)
    end
  end

  local enemies = gmcp and gmcp.Char and gmcp.Char.Enemies
  local enemy = nil
  if type(enemies) == "table" and type(enemies[1]) == "table" then
    enemy = enemies[1]
    if enemy.name == nil and type(enemy[1]) == "table" then
      enemy = enemy[1]
    end
  end
  if type(enemy) == "table" then
    local enemy_vnum = tonumber(enemy.vnum) or tonumber(enemy.isnpc)
    signature[#signature + 1] = "enemy:" .. tostring(enemy_vnum or "")
    signature[#signature + 1] = tostring(enemy.name or "")
    if enemy_vnum and enemy_vnum ~= 0 then
      prefixes[#prefixes + 1] = {
        value = "mobs/" .. enemy_vnum .. "_",
        priority = 1,
      }
      add_exact_priority(exact,
        DD_GUI.enemy_portrait_path(enemy_vnum, enemy.name), 0)
    end
  end

  local picture = type(room) == "table" and DD_GUI.room_image_path(room)
  if picture then add_exact_priority(exact, picture, 0) end

  local base = type(character) == "table" and character.Base
  local vitals = type(character) == "table" and character.Vitals
  if type(base) == "table" then
    local character_name = character_asset_name(base.name)
    signature[#signature + 1] = "character:" .. character_name
    signature[#signature + 1] = tostring(base.race or "")
    signature[#signature + 1] = tostring(base.class or "")
    signature[#signature + 1] = tostring(base.subclass or "")
    signature[#signature + 1] = tostring(base.sex or "")
    if character_name ~= "" then
      add_exact_priority(exact, "avatars/" .. character_name .. ".png", 0)
    end

    local sex_name = "male"
    if tonumber(base.sex) == 0 then
      sex_name = "neuter"
    elseif tonumber(base.sex) == 2 then
      sex_name = "female"
    end

    local race_name = tostring(base.race or "unknown"):lower():gsub("-", "_")
    add_exact_priority(exact, "avatars/" .. race_name .. "_" .. sex_name .. "_1.png", 1)

    -- Form portraits override normal and character-named portraits in
    -- update_vitals(), so promote the active form to the front of the queue.
    local form = type(vitals) == "table" and tostring(vitals.form or ""):lower() or ""
    signature[#signature + 1] = "form:" .. form
    if form ~= "" and form ~= "normal" then
      if tostring(base.class or "") == "Shape Shifter" or
         tostring(base.subclass or "") == "Werewolf" or
         tostring(base.subclass or "") == "Vampire" then
        add_exact_priority(exact, "avatars/" .. form .. "_form.png", -1)
      end
    end
  end

  return exact, prefixes, table.concat(signature, "|")
end

function DD_GUI.prioritize_content_queue(force)
  if type(downloadQueue) ~= "table" or #downloadQueue < 2 then
    return
  end

  local exact, prefixes, signature = current_content_prefixes()
  if not force and DD_GUI.content_download_priority_key == signature then
    return
  end
  DD_GUI.content_download_priority_key = signature

  for sequence, item in ipairs(downloadQueue) do
    local relative = (item.relative or relative_content_path(item.saveto)):lower()

    local priority = exact[relative] or 100
    if DD_GUI.Inspection and DD_GUI.Inspection.wanted == item.relative then priority = -2 end
    for _, candidate in ipairs(prefixes) do
      if relative:sub(1, #candidate.value) == candidate.value then
        priority = math.min(priority, candidate.priority)
      end
    end
    item.priority = priority
    item.sequence = item.sequence or sequence
  end

  table.sort(downloadQueue, function(left, right)
    if left.priority ~= right.priority then
      return left.priority < right.priority
    end
    return left.sequence < right.sequence
  end)
  DD_GUI.content_download_queue = downloadQueue
end

-- Ensure all parent directories for a path exist (cross-platform)
local function ensure_dir_for(path)
  local norm = path:gsub("\\", "/")
  local dir = norm:match("^(.*)/[^/]+$") or ""
  local build = dir:sub(1,1) == "/" and "/" or ""

  for part in dir:gmatch("([^/]+)") do
    if part ~= "" and part ~= "." then
      build = (build == "" or build == "/") and (build .. part) or (build .. "/" .. part)
      -- ignore mkdir errors (already exists)
      pcall(lfs.mkdir, build)
    end
  end
end

-- Event handlers
function onDownloadDone(_, filename, bytes)
  if not is_dd_gui_download(filename) then
    DD_GUI.Files:native_result(filename, bytes)
    return
  end

  -- Was it the file list?
  if isDownloadingFileList and is_same_download(filename, FILELIST_LOCAL) then
    set_list_download_active(false)
    set_active_download(nil)
    process_file_list()
    return
  end

  if not is_same_download(filename, active_download_path) then
    return
  end

  DD_GUI.Files:finish(bytes, nil, #downloadQueue)
  set_active_download(nil)
  -- Keep the queue moving even if the panel is being rebuilt.
  schedule_next_download()
  local path = normalise_download_path(filename)
  if DD_GUI.Inspection then DD_GUI.Inspection:downloaded(path) end
  if DD_GUI.refresh_room_image and path:match("/custom_rooms/[^/]+%.png$") then
    DD_GUI.refresh_room_image(path)
  elseif DD_GUI.refresh_enemy_image and path:match("/mobs/[^/]+%.png$") then
    DD_GUI.refresh_enemy_image(path)
  end
end

function onDownloadError(_, reason, badFile)
  if not is_dd_gui_download(badFile) then
    DD_GUI.Files:native_result(badFile, nil, reason)
    return
  end

  if isDownloadingFileList and not is_same_download(badFile, FILELIST_LOCAL) then
    return
  end

  if not isDownloadingFileList and not is_same_download(badFile, active_download_path) then
    return
  end

  cecho(string.format("\n<white>Download failed for %s: %s\n", badFile or "<unknown>", reason or ""))
  if isDownloadingFileList and is_same_download(badFile, FILELIST_LOCAL) then
    set_list_download_active(false)
    DD_GUI.content_sync_interactive = nil
    clear_content_download_queue()
    set_active_download(nil)
    DD_GUI.content_download_active = false
    -- A pending detail can now fall back to its cached item picture.
    if DD_GUI.Inspection then DD_GUI.Inspection:resolve() end
    return
  end

  DD_GUI.Files:finish(nil, reason or "Download failed", #downloadQueue)
  set_active_download(nil)
  schedule_next_download()
  if DD_GUI.Inspection then DD_GUI.Inspection:downloaded(normalise_download_path(badFile), true) end
end

local function request_download(path, url)
  local ok, accepted, detail = pcall(downloadFile, path, url)
  if not ok or not accepted then
    onDownloadError(nil, (ok and detail or accepted) or "Request rejected", path)
  elseif DD_GUI.Files.active then
    DD_GUI.Files.active.wire_url = detail
  end
end

-- Kick-off
local function select_files()
  local tabs = DD_GUI.Affects
  if tabs and tabs.consoles and tabs.consoles.files then
    DD_GUI.Files:reveal()
    tabs:switch_tab("files")
  end
end

function get_custom_content(interactive)
  if interactive then DD_GUI.content_sync_interactive = true end
  if isDownloadingFileList or DD_GUI.content_manifest_scan then
    if interactive then cecho("\n<white>Already checking the custom media list.\n") end
    return
  end
  if active_download_path or #downloadQueue > 0 or DD_GUI.content_download_timer then
    -- Do not interrupt a transfer or discard queued files. Coalesce refreshes
    -- into one fresh manifest after this snapshot has finished downloading.
    DD_GUI.content_sync_again = true
    if interactive then
      select_files()
      cecho("\n<white>Media downloads in progress. Will check for new files again afterward.\n")
    end
    if not active_download_path then schedule_next_download(0) end
    return
  end

  cecho("\n<white>Checking for new custom media...\n")
  DD_GUI.content_download_active = true
  set_list_download_active(true)
  set_active_download(FILELIST_LOCAL)
  ensure_dir_for(FILELIST_LOCAL)
  request_download(FILELIST_LOCAL, FILELIST_URL)
end

-- Read, queue, and start
local function process_file_list_chunk(scan)
  if DD_GUI.content_manifest_scan ~= scan then
    return
  end

  local first = scan.index
  local last = math.min(#scan.lines, first + CONTENT_MANIFEST_CHUNK_SIZE - 1)
  for index = first, last do
    local v = scan.lines[index]
    local sizeStr, relPath = v:match("^(%d+)|([^\r\n]+)\r?$")

    -- Ignore blank lines, directory entries, and malformed rows. The
    -- persistent profile cache is checked before the package fallback so
    -- existing content avoids an unnecessary download.
    if relPath and not relPath:find("\\", 1, true) and looks_like_file(relPath) then
      local existing_path = DD_GUI.asset_path(relPath)
      if existing_path ~= "" then
        local size = tonumber(sizeStr)
        local missing = size ~= lfs.attributes(existing_path, "size")
        if DD_GUI.Inspection then DD_GUI.Inspection:index(scan.art, relPath, size) end
        if relPath:match("^items/.+%.png$") then
          scan.items = scan.items + 1
          if missing then scan.missing_items = scan.missing_items + 1 end
        end
        if missing then
          table.insert(downloadQueue, media_item(relPath, size))
        end
      end
    end
  end

  scan.index = last + 1
  if scan.index <= #scan.lines then
    schedule_manifest_chunk(CONTENT_MANIFEST_DELAY, function()
      process_file_list_chunk(scan)
    end)
    return
  end

  DD_GUI.content_manifest_scan = nil
  if DD_GUI.Inspection then DD_GUI.Inspection.catalog = scan.art end
  if DD_GUI.content_sync_interactive then
    if #downloadQueue > 0 then
      cecho(("\n<white>Media files queued: %d (object images: %d).\n"):format(#downloadQueue, scan.missing_items))
      select_files()
    else
      cecho(("\n<white>Custom media is up to date. All %d published object images are cached.\n"):format(scan.items))
    end
    DD_GUI.content_sync_interactive = nil
  end
  DD_GUI.prioritize_content_queue(true)
  if DD_GUI.Inspection then DD_GUI.Inspection:resolve() end
  schedule_next_download(0)
end

function process_file_list()
  if not file_exists(FILELIST_LOCAL) then
    cecho("\n<white>Custom media unable to be checked.\n")
    DD_GUI.content_download_active = false
    DD_GUI.content_sync_interactive = nil
    if DD_GUI.Inspection then DD_GUI.Inspection:resolve() end
    return
  end

  clear_content_download_queue()
  local scan = {
    lines = lines_from(FILELIST_LOCAL),
    index = 1,
    art = {},
    items = 0, missing_items = 0,
  }
  DD_GUI.content_manifest_scan = scan

  -- Yield between small batches. The old implementation performed every
  -- filesystem stat in the download-completion callback, which could freeze
  -- Mudlet for a large profile even when the cache was already complete.
  process_file_list_chunk(scan)
end

function DD_GUI.inspection_media_pending(path)
  if is_same_download(path, active_download_path) then return true end
  for _, queued in ipairs(downloadQueue) do
    if queued.saveto == path then return true end
  end
  return false
end

-- Return the exact cache destination even when we're already downloading it.
-- Promote a manifest entry, or re-fetch it if its cached copy disappeared.
function DD_GUI.request_inspection_media(relative, size)
  local item = media_item(relative, size)
  if not item then return end
  if is_same_download(item.saveto, active_download_path) then return item.saveto end
  for i, queued in ipairs(downloadQueue) do
    if queued.saveto == item.saveto then
      table.insert(downloadQueue, 1, table.remove(downloadQueue, i))
      return item.saveto
    end
  end
  if DD_GUI.content_manifest_scan or isDownloadingFileList then return end
  if DD_GUI.Files.batch then
    DD_GUI.Files.total = DD_GUI.Files.total + 1
    DD_GUI.Files.expected_bytes = DD_GUI.Files.expected_bytes + size
  end
  table.insert(downloadQueue, 1, item)
  DD_GUI.content_download_active = true
  schedule_next_download(0)
  return item.saveto
end

function start_next_download()
  if active_download_path then
    return
  end

  if #downloadQueue == 0 then
    set_active_download(nil)
    DD_GUI.content_download_active = false
    -- An upgrade can inherit a batch whose manifest predates item indexing.
    if DD_GUI.content_sync_again then
      DD_GUI.content_sync_again = nil
      get_custom_content()
    elseif DD_GUI.Inspection and not DD_GUI.Inspection.catalog and not DD_GUI.content_index_retry then
      DD_GUI.content_index_retry = true
      get_custom_content()
    end
    return
  end
  local nextDownload = table.remove(downloadQueue, 1)
  DD_GUI.content_download_queue = downloadQueue
  -- Entries already queued by an older release still contain raw URLs/paths.
  if not nextDownload.relative then
    nextDownload = media_item(relative_content_path(nextDownload.saveto), nextDownload.size)
    if not nextDownload then schedule_next_download(); return end
  end
  set_active_download(nextDownload.saveto)
  ensure_dir_for(nextDownload.saveto)
  DD_GUI.Files:start(nextDownload, downloadQueue)
  request_download(nextDownload.saveto, nextDownload.url)
end

-- Replace the previous callbacks when local source files are reloaded. Without
-- this, every reload can make one completed download advance the queue several
-- times and leave the downloader in a corrupt state.
DD_GUI.download_event_handlers = DD_GUI.download_event_handlers or {}
for _, handler_id in pairs(DD_GUI.download_event_handlers) do
  if handler_id and type(killAnonymousEventHandler) == "function" then
    pcall(killAnonymousEventHandler, handler_id)
  end
end

DD_GUI.download_event_handlers = {
  done = registerAnonymousEventHandler("sysDownloadDone", "onDownloadDone"),
  error = registerAnonymousEventHandler("sysDownloadError", "onDownloadError"),
  progress = registerAnonymousEventHandler("sysDownloadFileProgress", function(_, url, received, total)
    DD_GUI.Files:progress(url, received, total)
  end),
  play = registerAnonymousEventHandler("gmcp.Client.Media.Play", function(event) DD_GUI.Files:native_request(event) end),
  load = registerAnonymousEventHandler("gmcp.Client.Media.Load", function(event) DD_GUI.Files:native_request(event) end),
}

-- A pre-Files package can leave a path marked active after losing its error
-- event. Adopt any real in-flight request without issuing a second download.
if active_download_path and not isDownloadingFileList and not DD_GUI.Files.active then
  local path = active_download_path
  local item = media_item(relative_content_path(path))
  if not item or not is_same_download(item.saveto, path) then
    if item then table.insert(downloadQueue, 1, item) end
    set_active_download(nil)
    schedule_next_download()
  else
    DD_GUI.Files:start(item, downloadQueue)
    local adopted = DD_GUI.Files.active
    local previous = -1
    local function check_adopted()
      if DD_GUI.Files.active ~= adopted or DD_GUI.content_download_path ~= path then return end
      if adopted.received == previous then
        onDownloadError(nil, "Previous download stopped reporting progress", path)
      else
        previous = adopted.received
        tempTimer(30, check_adopted)
      end
    end
    check_adopted()
  end
end
