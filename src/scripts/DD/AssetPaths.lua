DD_GUI = DD_GUI or {}

-- Keep escaped Windows names separate from existing (and user-supplied)
-- assets. An escape in a filename must not collide with a literal escape.
local escaped_root = ".dd-escaped"
local windows = package.config:sub(1, 1) == "\\"
local function hex(c) return ("%02X"):format(c:byte()) end

function DD_GUI.media_url_path(relative)
  return (relative:gsub("([^A-Za-z0-9/_.~%-])", function(c) return "%" .. hex(c) end))
end

-- Queue priority, travel and download completion all use the same room name.
function DD_GUI.room_image_path(room)
  local id = tonumber(room.vnum)
  if not id or id <= 0 or not room.name then return nil end
  local name = tostring(room.name):lower():gsub("[/ '<>{]", "_")
  return "custom_rooms/" .. id .. "_" .. name .. ".png"
end

local function device_name(part)
  local stem = part:match("^[^.]*"):upper():gsub(" +$", "")
  return stem == "CON" or stem == "PRN" or stem == "AUX" or stem == "NUL"
    or stem:match("^COM[1-9]$") or stem:match("^LPT[1-9]$")
end

local invalid = '[<>:"|?*%c]'
function DD_GUI.media_cache_relative(relative, on_windows)
  if type(relative) ~= "string" or relative == "" or relative:find("\\", 1, true)
      or relative:find("%z") or relative:match("^/") or relative:match("/$")
      or relative:find("//", 1, true) then return nil end
  local first = relative:match("^[^/]+")
  if first:lower() == escaped_root then return nil end
  if on_windows == nil then on_windows = windows end
  local escape = false
  for part in relative:gmatch("[^/]+") do
    if part == "." or part == ".." then return nil end
    if on_windows and (part:find(invalid) or part:find("[. ]$") or device_name(part)) then escape = true end
  end
  if not escape then return relative end
  local encoded = relative:gsub("[^/]+", function(part)
    local reserved = device_name(part)
    part = part:gsub('[~<>:"|?*%c]', function(c) return "~" .. hex(c) end)
    part = part:gsub("[. ]+$", function(s)
      return (s:gsub(".", function(c) return "~" .. hex(c) end))
    end)
    if reserved then part = "~" .. hex(part:sub(1, 1)) .. part:sub(2) end
    return part
  end)
  return escaped_root .. "/" .. encoded
end
