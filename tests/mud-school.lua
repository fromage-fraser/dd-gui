-- Run from the checkout root with Lua 5.1. All rooms and files are in memory.
local function start()
        -- Exercise the legacy profile. The native switch test covers character slots.
        DD_GUI = {shared_map_allowed = function() return true end}
        dofile("src/scripts/DD/MudSchool.lua")
        dofile("src/scripts/DD/InitialiseMapper.lua")
end

local files, rooms, area_data, map_data, snapshots = {}, {}, {}, {}, 0
local profile = "/test/dragons_domain_mapper.dat"
local blocked, loaded
package.loaded.lfs = {
        attributes = function(path, key)
                if files[path] then return key == "size" and #files[path] or "file" end
        end,
}
function getMudletHomeDir() return "/test" end
function expandAlias() end
function cecho() end
function getRooms() return rooms end
function getMapUserData(k) return map_data[k] end
function setMapUserData(k, v) map_data[k] = v end
function getAreaUserData(_, k) return area_data[k] end
function setAreaUserData(_, k, v) area_data[k] = v end
function getAreaTable() return {["Mud School"] = 1} end
function roomExists(id) return rooms[id] ~= nil end
function getRoomName(id) return rooms[id].name end
function getRoomArea(id) return rooms[id].area end
function getRoomsByPosition1() return {} end
function getRoomExits(id) return rooms[id].exits end
function getDoors(id) return rooms[id].doors end
function getSpecialExitsSwap(id) return rooms[id].special end
function setExitStub(id, dir) rooms[id].stub = dir end
function setExit(id, to, dir) rooms[id].exits[dir] = to return true end
function setRoomCoordinates(id, x, y, z) rooms[id].x = x return true end
function setRoomName(id, name) rooms[id].name = name end
function setRoomEnv() end
function setDoor(id, d, state) rooms[id].doors[d] = state end
function addSpecialExit(id, to, cmd) rooms[id].special[cmd] = to end
function addRoom(id, area)
        assert(not rooms[id])
        rooms[id] = {area = area, exits = {}, doors = {}, special = {}}
        return true
end
function saveMap(path)
        snapshots = snapshots + 1
        files[path] = "updated"
        return true
end
function loadMap(path)
        loaded = path
        return files[path] ~= "broken"
end
local open = io.open
io.open = function(path, mode)
        if mode == "wb" and blocked then return nil, "read-only" end
        return {
                read = function() return files[path] end,
                write = function(_, text) files[path] = text return true end,
                close = function() return true end,
        }
end

-- A fresh install ignores the old content cache. Don't overwrite a bad save.
start()
files["/test/DD_GUI_Content/maps/mud_school.dat"] = "stale"
assert(initialise_mapper() and loaded == "/test/DD_GUI/maps/mud_school.dat")
start()
files[profile] = "broken"
assert(not initialise_mapper() and not save_dd_mapper())
assert(files[profile] == "broken" and snapshots == 0)

-- A player has notes, a custom direction, and some of the original area.
local anchors = {[4]="Falling through Space", [3]="Approaching a City",
        [24]="End of the Obstacle Course", [12]="Victory",
        [25]="The Entrance to the Mud School", [26]="The Loremaster"}
for id, name in pairs(anchors) do
        addRoom(id, 1)
        setRoomName(id, name)
end
addRoom(3001, 2)
addRoom(3700, 1)
rooms[3001].note = "Temple"
rooms[3700].name = "My starting room"
rooms[3700].x = 42
rooms[3700].exits.east = 3001
files[profile] = "real map"
local backup = "/test/dragons_domain_mapper.before-school.dat"
files[backup] = "older"
blocked = true
start()
assert(not initialise_mapper() and not save_dd_mapper())
assert(not rooms[3701] and files[profile] == "real map")
blocked = false
start()
assert(initialise_mapper(), DD_GUI.mapper_load_error)
assert(files[backup] == "older" and files[DD_GUI.mapper_school_backup] == "real map")
assert(rooms[3001].note == "Temple" and rooms[3700].x == 42)
assert(rooms[3700].name == "My starting room" and rooms[3700].exits.east == 3001)
assert(rooms[3700].exits.d == 3701 and rooms[3725].stub == "d" and not rooms[3725].exits.d)
assert(rooms[3724].exits.d == 3725 and rooms[3726].exits.w == 3725)
assert(rooms[3722].doors.n == 3 and rooms[3707].doors.w == 2)
assert(rooms[3710].special["enter portal"] == 3711)
assert(rooms[3723].special["enter portal"] == 3724)
assert(rooms[3737].special["enter portal"] == 3725)
for id = 3700, 3737 do assert(roomExists(id) == (id ~= 3727)) end
for id, name in pairs(anchors) do assert(rooms[id].name == name) end
start()
assert(initialise_mapper() and snapshots == 1)
io.open = open
print("Mud School map and upgrade checks passed")
