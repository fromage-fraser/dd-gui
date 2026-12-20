-- Run with Lua 5.1 from the repository root. All maps and timers are in memory.
local src = "src/scripts/DD/"
local handlers, timers, sent, edits = {}, {}, {}, {}
local hidden, picture, centre
gmcp = {Room = {}, Char = {}}
DD_GUI = {Mapper = {hide = function() hidden = true end, show = function() hidden = false end}}
EnemyTPConsoleTop = {clear = function() end, hide = function() picture = false end}
function cecho() end
function tempAlias() return 1 end
function tempTimer(delay, cb)
        timers[#timers + 1] = {delay, cb}
        return #timers
end
function killTimer(id) if timers[id] then timers[id][2] = nil end end
local function flush()
        local queue = timers
        timers = {}
        table.sort(queue, function(a, b) return a[1] < b[1] end)
        for _, entry in ipairs(queue) do if entry[2] then entry[2]() end end
end
function registerAnonymousEventHandler(event, f)
        handlers[event] = handlers[event] or {}
        table.insert(handlers[event], f)
        return #handlers[event]
end
local function fire(event)
        for _, h in ipairs(handlers[event]) do
                if type(h) == "string" then map.eventHandler(event) else h(event) end
        end
end
function roomExists(v) return v and v > 0 end
function getRoomUserData(_, key)
        if key == "dd_gui.managed" then return "1" end
        if key == "dd_gui.exits" then return "u=473;e=474" end
        return ""
end
function getRoomExits(id) return id == 471 and {up = 473, east = 474} or {} end
function getDoors() return {up = 3, u = 3} end
function getAreaTable() return {Test = 1} end
function addAreaName() return 1 end
function centerview(id) assert(id > 0) centre = id end
function setExit(id, to, dir) edits[dir] = {id, to} end
function setExitStub(id, dir) edits[dir] = {id, "stub"} end
function send(cmd) table.insert(sent, cmd) end
function sendAll(_, ...) for _, cmd in ipairs({...}) do send(cmd) end end
function getPath(_, to)
        speedWalkPath, speedWalkDir = {to}, {test_direction or "up"}
        return true
end
dofile(src .. "CompassExits.lua")
dofile(src .. "MudSchool.lua")
dofile(src .. "MapTravel.lua")
dofile(src .. "GMCPMapper.lua")
dofile(src .. "UpdateFunctions/update_travel.lua")
load_dd_mapper()
-- Load the production click functions without creating the Geyser widgets.
compass = {door_directions = {u = "up", e = "east", n = "north"}}
local file = assert(io.open(src .. "compass.resize.lua"))
local code = file:read("*a")
local click = assert(code:match("(function compass.door_status.-)function compass.click"))
compass.labels = {u = "UP", e = "E", n = "N"}
for name in pairs(compass.labels) do
        compass[name] = {echo = function(self, value, ink) self.text, self.ink = value, ink end}
end
assert(loadstring(code:match("(function compass.way_label.-)function compass.onEnter")))()
file:close()
assert(loadstring(click))()
local function show(info)
        gmcp.Room.Info = info
        fire("gmcp.Room.Info")
end
local function pause()
        gmcp.Room.Visibility = {visible = false}
        fire("gmcp.Room.Visibility")
end
local function view(details)
        return {vnum = 471, area = "Test", name = "Hall", visibility = "visible",
                exits = {u = "473"}, exit_details = details}
end
show({vnum = 471, area = "Test", exits = {u = "473"}})
assert(compass.door_status("u") == 3 and edits.u[2] == 473)
edits = {}
gmcp.Room.ExitDetails = {u = {state = "locked", to = 473}}
show(view({e = {state = "closed"}, n = {state = "open"}}))
DD_GUI.update_exit_status("[Exits: [up]]", true)
assert(compass.door_status("u") == nil and compass.door_status("e") == 2)
assert(compass.u.ink == "grey" and compass.e.ink == "white")
assert(not edits.u and not edits.e and edits.n[2] == "stub")
map.configs.dd_safe_speedwalk = false
assert(not map.speedwalk(473))
compass.send_movement("u", "up")
assert(table.concat(sent) == "up")
sent = {}
show(view({u = {state = "sensed", temporary = true}}))
assert(compass.door_status("u") == 5 and not edits.u and not map.speedwalk(473))
assert(compass.u.text == "?UP")
show(view({}))
assert(compass.door_status("u") == nil)
assert(compass.u.text == "UP")
show(view({u = {state = "open", unstable = true}}))
assert(compass.u.text == "~UP" and compass.u.ink == "white")
assert(not edits.u and not map.speedwalk(473))
show(view({u = {state = "wall"}}))
compass.send_movement("u", "up")
assert(#sent == 0 and not edits.u and not map.speedwalk(473))
show(view({u = {state = "wall", fly = true}}))
compass.send_movement("u", "up")
assert(table.concat(sent) == "up" and not map.speedwalk(473))
sent = {}
show(view({u = {state = "locked", to = 473}}))
assert(getRoomExits(471).up == 473 and not edits.u and map.speedwalk(473))
compass.send_movement("u", "up")
assert(table.concat(sent) == "unlock up")
edits = {}
picture = true
pause()
flush()
assert(hidden and not picture and not gmcp.Room.Info and not map.room_info.vnum)
assert(compass.u.text == "UP")
assert(not DD_GUI.pending_exit_move and not map.speedwalk(473))
assert(table.concat(sent) == "unlock up" and not next(edits))
assert(not compass.door_status("u") and centre == 471)
show({vnum = 0})
assert(hidden and centre == 471)
sent = {}
show(view({u = {state = "locked", to = 473}}))
assert(not hidden)
compass.send_movement("u", "up")
assert(compass.u.text == "[UP]")
assert(table.concat(sent) == "unlock up")
show(view({u = {state = "closed", to = 473}}))
assert(table.concat(sent, ",") == "unlock up,open up")
show(view({u = {state = "open", to = 473}}))
flush()
assert(table.concat(sent, ",") == "unlock up,open up,up")
sent, edits = {}, {}
local next_room = view({})
next_room.vnum = 473
next_room.arrival = {kind = "other", from = 471, direction = "u"}
show(next_room)
assert(not edits.u)
show(view({}))
function getRoomExits() return {} end
next_room.arrival.kind = "walk"
show(next_room)
assert(edits.u[1] == 471 and edits.u[2] == 473)
function getSpecialExitsSwap(n)
        return {["enter portal"] = ({[3710]=3711,[3723]=3724,[3737]=3725})[n]}
end
test_direction = "enter portal"
for _, pair in ipairs({{3710,3711}, {3723,3724}, {3737,3725}}) do
        local school = view({})
        school.vnum = pair[1]
        show(school)
        assert(not map.speedwalk(999))
        assert(map.speedwalk(pair[2]))
        flush()
end
assert(table.concat(sent, ",") == "enter portal,enter portal,enter portal")
print("PASS room visibility, legacy maps, exploration, hidden state, doors, queued clicks and speedwalking")
