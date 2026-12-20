-- The old starter used local IDs, including two that belong to Limbo.
-- Keep these IDs only to recognise the original map during an upgrade.
-- DD4 vnum = {old ID, x, y, z, name, exits}. See server/area/school.are.
local rooms = {
        [3700] = { 2, -1, -3, -4, "Floating in Space", {d = 3701}},
        [3701] = { 4, -1, -3, -5, "Falling through Space", {d = 3702}},
        [3702] = { 5, -1, -3, -6, "Hurtling towards Earth", {d = 3703}},
        [3703] = { 3, -1, -3, -7, "Approaching a City", {d = 3704}},
        [3704] = { 7, -1, -3, -8, "Training Begins", {n = 3705}},
        [3705] = { 8, -1, -1, -8, "Obstacle Course", {s = 3704, e = 3706}},
        [3706] = { 9,  0, -1, -8, "Obstacle Course", {w = 3705, u = 3707}},
        [3707] = {10,  0, -1, -7, "Obstacle Course", {d = 3706, w = 3708}},
        [3708] = {11, -1, -1, -7, "Obstacle Course", {e = 3707, s = 3709}},
        [3709] = { 6, -1, -2, -7, "Obstacle Course", {n = 3708, d = 3710}},
        [3710] = {24,  1, -2, -8, "End of the Obstacle Course", {portal = 3711}},
        [3711] = {27,  1,  0, -8, "Exercise Yard", {n = 3721}},
        [3712] = {14,  1,  2, -8, "Combat Training", {w = 3714, e = 3713, n = 3715, s = 3721}},
        [3713] = {15,  2,  2, -8, "Combat Training", {w = 3712}},
        [3714] = {16,  0,  2, -8, "Combat Training", {e = 3712}},
        [3715] = {17,  1,  3, -8, "Advanced Combat Training", {n = 3716, e = 3718, s = 3712, w = 3717}},
        [3716] = { 1,  1,  4, -8, "Advanced Combat Training", {s = 3715, e = 3720, w = 3719, n = 3722}},
        [3717] = {18,  0,  3, -8, "Advanced Combat Training", {e = 3715}},
        [3718] = {19,  2,  3, -8, "Advanced Combat Training", {w = 3715}},
        [3719] = {21,  0,  4, -8, "Advanced Combat Training", {e = 3716}},
        [3720] = {22,  2,  4, -8, "Advanced Combat Training", {w = 3716}},
        [3721] = {13,  1,  1, -8, "Sanctuary", {n = 3712}},
        [3722] = {23,  1,  5, -8, "Final Combat", {n = 3723, s = 3716}},
        [3723] = {12,  1,  6, -8, "Victory", {s = 3722, portal = 3724}},
        [3724] = {42,  1,  7, -8, "General Supplies", {d = 3725}},
        [3725] = {25,  1,  5, -9, "The Entrance to the Mud School", {n = 3704, e = 3726, s = 3728, u = 3724, d = 3001}},
        [3726] = {26,  2,  5, -9, "The Loremaster", {w = 3725}},
        [3728] = {40,  1,  4, -9, "The Mud School Arena", {e = 3730, s = 3732, w = 3729, u = 3737}},
        [3729] = {34,  0,  4, -9, "The Mud School Arena", {u = 3737, e = 3728, s = 3731}},
        [3730] = {28,  2,  4, -9, "The Mud School Arena", {u = 3737, s = 3733, w = 3728}},
        [3731] = {33,  0,  3, -9, "The Mud School Arena", {u = 3737, n = 3729, e = 3732, s = 3734}},
        [3732] = {35,  1,  3, -9, "The Mud School Arena", {n = 3728, e = 3733, s = 3735, w = 3731}},
        [3733] = {29,  2,  3, -9, "The Mud School Arena", {u = 3737, n = 3730, s = 3736, w = 3732}},
        [3734] = {32,  0,  2, -9, "The Mud School Arena", {u = 3737, n = 3731, e = 3735}},
        [3735] = {31,  1,  2, -9, "The Mud School Arena", {u = 3737, n = 3732, e = 3736, w = 3734}},
        [3736] = {30,  2,  2, -9, "The Mud School Arena", {u = 3737, n = 3733, w = 3735}},
        [3737] = {20, -1,  6, -9, "Safety", {portal = 3725}},
}

function DD_GUI.school_exit(from, direction, to)
    local row = rooms[tonumber(from)]
    return row and direction ~= "portal" and row[6][direction] == tonumber(to)
end

-- Only the three routes printed on the starter map are public.
function DD_GUI.school_portal(from, to)
        local row = rooms[tonumber(from)]
        return row and row[6].portal and row[6].portal == tonumber(to)
end

local directions = {n = "north", s = "south", e = "east", w = "west", u = "up", d = "down"}
-- The area resets one side of each door. Room.Info takes over on arrival.
local doors = {
        [3707] = {w = 2}, [3708] = {e = 1, s = 2},
        [3712] = {n = 2}, [3715] = {s = 1, e = 2, w = 2},
        [3716] = {n = 2, e = 2, w = 2},
        [3717] = {e = 1}, [3718] = {w = 1}, [3719] = {e = 1}, [3720] = {w = 1},
        [3722] = {n = 3}, [3725] = {n = 2, s = 2},
}
local marker = "dd_gui.mud_school_vnums"
local function matches(actual, expected)
        for key, value in pairs(actual) do
                if expected[key] ~= value then return false end
        end
        for key, value in pairs(expected) do
                if actual[key] ~= value then return false end
        end
        return true
end

-- Only retire the complete, untouched starter. Keep the whole group if
-- someone has annotated a room, changed a route or linked in from outside.
local function original_starter(area)
        local legacy = {}
        for _, row in pairs(rooms) do legacy[row[1]] = true end
        local env = {[12] = 258, [13] = 268, [20] = 266, [24] = 266, [26] = 268, [42] = 268}
        for vnum, row in pairs(rooms) do
                local id = row[1]
                if not roomExists(id) or getRoomArea(id) ~= area or getRoomName(id) ~= row[5] then
                        return false
                end
                local x, y, z = getRoomCoordinates(id)
                if x ~= row[2] or y ~= row[3] or z ~= row[4] or
                   getRoomEnv(id) ~= (env[id] or -1) or getRoomWeight(id) ~= 1 or
                   getRoomChar(id) ~= "" or roomLocked(id) ~= (id == 20 or id == 27) or getRoomHashByID(id) or
                   next(getAllRoomUserData(id)) or next(getExitWeights(id)) or
                   not matches(getExitStubsNames(id), id == 25 and {"down"} or {}) or next(getCustomLines(id)) or
                   (getRoomHidden and getRoomHidden(id)) or
                   (getRoomBorderColor and getRoomBorderColor(id)) then
                        return false
                end
                for _, from in pairs(getAllRoomEntrances(id)) do
                        if not legacy[from] then return false end
                end

                local exits, special, old_doors = {}, {}, {}
                for dir, to in pairs(row[6]) do
                        if dir == "portal" then
                                if id ~= 20 then special["enter portal"] = rooms[to][1] end
                        elseif rooms[to] then
                                exits[directions[dir]] = rooms[to][1]
                                if hasExitLock(id, dir) then return false end
                        end
                end
                -- The old store stairs and the Loremaster's west exit both led to 26.
                if id == 42 then exits.down = 26 end
                if id == 26 then exits.west = 26 end
                for dir in pairs(doors[vnum] or {}) do old_doors[dir] = 2 end
                if id == 6 then old_doors.n = 2 end
                if id == 23 then old_doors.s = 2 end
                if id == 12 then old_doors.s = 2 end
                if not matches(getRoomExits(id), exits) or not matches(getDoors(id), old_doors) or
                   not matches(getSpecialExitsSwap(id), special) or
                   (special["enter portal"] and hasSpecialExitLock(id, special["enter portal"], "enter portal")) then
                        return false
                end
        end
        return true
end

local function populate(area)
        local added = {}
        local occupants = getRoomsByPosition1 or getRoomsByPosition
        for id = 3700, 3737 do
                local row = rooms[id]
                if row and not roomExists(id) then
                        local x, y, z = row[2], row[3], row[4]
                        -- Keep any room the player has already placed here.
                        while next(occupants(area, x, y, z) or {}) do x = x + 5 end
                        assert(addRoom(id, area))
                        setRoomName(id, row[5])
                        assert(setRoomCoordinates(id, x, y, z))
                        setRoomEnv(id, id >= 3711 and id <= 3714 and 21 or 20)
                        added[id] = true
                end
        end

        for id, row in pairs(rooms) do
                local exits = getRoomExits(id)
                for dir, to in pairs(row[6]) do
                        if dir == "portal" then
                                if not getSpecialExitsSwap(id)["enter portal"] then
                                        addSpecialExit(id, to, "enter portal")
                                end
                        elseif not exits[directions[dir]] then
                                if roomExists(to) then
                                        assert(setExit(id, to, dir))
                                elseif added[id] then
                                        -- The stairs to Midgaard stay a stub until you map the temple.
                                        setExitStub(id, dir, true)
                                end
                                local status = doors[id] and doors[id][dir]
                                if status and not getDoors(id)[dir] then setDoor(id, dir, status) end
                        end
                end
        end
        setAreaUserData(area, "dd_gui.server_area_id", "3700")
        setMapUserData(marker, "1")
end

-- Run this in an empty development profile to rebuild maps/mud_school.dat.
function DD_GUI.build_mud_school(path)
        assert(not next(getRooms()), "Use an empty map to build the starter")
        local area = assert(addAreaName("Mud School"))
        populate(area)
        setCustomEnvColor(20, 144, 144, 144, 255)
        setCustomEnvColor(21, 100, 100, 100, 255)
        local function label(text, x, y, z)
                createMapLabel(area, text, x, y, z, 255, 255, 50, 50, 50, 150, 30, 9)
        end
        label("New character start", -0.3, -2.6, -4)
        label("Obstacle Course Portal", 1.9, -1.6, -8)
        label("Portal out of Combat Training", 1.8, 6.3, -8)
        label("Portal to the School entrance", -0.3, 6.3, -9)
        return saveMap(path)
end

function DD_GUI.upgrade_mud_school(backup)
        if getMapUserData(marker) == "1" then return false end
        local area = getAreaTable()["Mud School"]
        if not area then return false end
        -- IDs 1 and 2 may already have been visited in Limbo.
        local anchors = 0
        for _, vnum in ipairs({3701, 3703, 3710, 3723, 3725, 3726}) do
                local row = rooms[vnum]
                if roomExists(row[1]) and getRoomArea(row[1]) == area and getRoomName(row[1]) == row[5] then
                        anchors = anchors + 1
                end
        end
        if anchors < 5 then
                -- Don't recreate an area deliberately cleared with ddmap reset.
                return false
        end
        local server_id = getAreaUserData(area, "dd_gui.server_area_id")
        if server_id and server_id ~= "" and server_id ~= "3700" then return false end
        for id in pairs(rooms) do
                if roomExists(id) and getRoomArea(id) ~= area then return false end
        end
        local checked, pristine = pcall(original_starter, area)
        backup()
        if checked and pristine then
                for _, row in pairs(rooms) do assert(deleteRoom(row[1])) end
        end
        populate(area)
        return true
end
