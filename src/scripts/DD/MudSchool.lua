-- The old starter used local IDs, including two that belong to Limbo.
-- Keep these IDs only to recognise the original map during an upgrade.
-- DD4 vnum = {old ID, x, y, z, name, exits}. See server/area/school.are.
local legacyRooms = {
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

local directions = {n = "north", s = "south", e = "east", w = "west", u = "up", d = "down"}
-- The area resets one side of each door. Room.Info takes over on arrival.
local legacyDoors = {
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
        for _, row in pairs(legacyRooms) do legacy[row[1]] = true end
        local env = {[12] = 258, [13] = 268, [20] = 266, [24] = 266, [26] = 268, [42] = 268}
        for vnum, row in pairs(legacyRooms) do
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
                                if id ~= 20 then special["enter portal"] = legacyRooms[to][1] end
                        elseif legacyRooms[to] then
                                exits[directions[dir]] = legacyRooms[to][1]
                                if hasExitLock(id, dir) then return false end
                        end
                end
                -- The old store stairs and the Loremaster's west exit both led to 26.
                if id == 42 then exits.down = 26 end
                if id == 26 then exits.west = 26 end
                for dir in pairs(legacyDoors[vnum] or {}) do old_doors[dir] = 2 end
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

-- Begin published school
local revision = "2"
local digest = "f5d0cd7e52ada02c4309107644e9fe2dc616977c2262c00da90b1dae63160d7a"
local rooms = {
        [3700] = {0, 1, 4, "Floating in Space", {d = 3701}, 0, "Starting point"},
        [3701] = {0, 1, 3, "Falling through Space", {d = 3702}, 0, ""},
        [3702] = {0, 1, 2, "Hurtling towards Earth", {d = 3703}, 0, ""},
        [3703] = {0, 1, 1, "Approaching a City", {d = 3704}, 0, ""},
        [3704] = {0, 1, 0, "Training Begins", {n = 3705}, 0, ""},
        [3705] = {0, 2, 0, "Obstacle Course", {e = 3706, s = 3704}, 0, ""},
        [3706] = {1, 2, 0, "Obstacle Course", {u = 3707, w = 3705}, 0, ""},
        [3707] = {1, 2, 1, "Obstacle Course", {d = 3706, w = 3708}, 0, ""},
        [3708] = {-1, 2, 1, "Obstacle Course", {e = 3707, s = 3709}, 0, ""},
        [3709] = {-1, 1, 1, "Obstacle Course", {d = 3710, n = 3708}, 0, ""},
        [3710] = {-1, 1, 0, "End of the Obstacle Course", {portal = 3711}, 0, ""},
        [3711] = {5, 0, 0, "Exercise Yard", {n = 3721}, 1, "Exercise Yard"},
        [3712] = {5, 2, 0, "Combat Training", {e = 3713, n = 3715, s = 3721, w = 3714}, 1, ""},
        [3713] = {6, 2, 0, "Combat Training", {w = 3712}, 1, ""},
        [3714] = {4, 2, 0, "Combat Training", {e = 3712}, 1, ""},
        [3715] = {5, 3, 0, "Advanced Combat Training", {e = 3718, n = 3716, s = 3712, w = 3717}, 0, ""},
        [3716] = {5, 4, 0, "Advanced Combat Training", {e = 3720, n = 3722, s = 3715, w = 3719}, 0, ""},
        [3717] = {4, 3, 0, "Advanced Combat Training", {e = 3715}, 0, ""},
        [3718] = {6, 3, 0, "Advanced Combat Training", {w = 3715}, 0, ""},
        [3719] = {4, 4, 0, "Advanced Combat Training", {e = 3716}, 0, ""},
        [3720] = {6, 4, 0, "Advanced Combat Training", {w = 3716}, 0, ""},
        [3721] = {5, 1, 0, "Sanctuary", {n = 3712}, 0, "Sanctuary"},
        [3722] = {5, 5, 0, "Final Combat", {n = 3723, s = 3716}, 0, ""},
        [3723] = {5, 6, 0, "Victory", {portal = 3724, s = 3722}, 0, ""},
        [3724] = {0, 0, 1, "General Supplies", {d = 3725}, 0, "General Supplies"},
        [3725] = {0, 0, 0, "The Entrance to the Mud School", {e = 3726, n = 3704, s = 3728, u = 3724}, 0, "Exit to Midgaard"},
        [3726] = {1, 0, 0, "The Loremaster", {w = 3725}, 0, "Loremaster"},
        [3728] = {0, -1, 0, "The Mud School Arena", {e = 3730, s = 3732, u = 3737, w = 3729}, 0, ""},
        [3729] = {-1, -1, 0, "The Mud School Arena", {e = 3728, s = 3731, u = 3737}, 0, ""},
        [3730] = {1, -1, 0, "The Mud School Arena", {s = 3733, u = 3737, w = 3728}, 0, ""},
        [3731] = {-1, -2, 0, "The Mud School Arena", {e = 3732, n = 3729, s = 3734, u = 3737}, 0, ""},
        [3732] = {0, -2, 0, "The Mud School Arena", {e = 3733, n = 3728, s = 3735, w = 3731}, 0, ""},
        [3733] = {1, -2, 0, "The Mud School Arena", {n = 3730, s = 3736, u = 3737, w = 3732}, 0, ""},
        [3734] = {-1, -3, 0, "The Mud School Arena", {e = 3735, n = 3731, u = 3737}, 0, ""},
        [3735] = {0, -3, 0, "The Mud School Arena", {e = 3736, n = 3732, u = 3737, w = 3734}, 0, ""},
        [3736] = {1, -3, 0, "The Mud School Arena", {n = 3733, u = 3737, w = 3735}, 0, ""},
        [3737] = {0, -1, 1, "Safety", {portal = 3725}, 0, "Safety"},
}
local doors = {
        [3707] = {w = 2},
        [3708] = {e = 1, s = 2},
        [3709] = {n = 1},
        [3712] = {n = 2},
        [3715] = {e = 2, s = 1, w = 2},
        [3716] = {e = 2, n = 2, w = 2},
        [3717] = {e = 1},
        [3718] = {w = 1},
        [3719] = {e = 1},
        [3720] = {w = 1},
        [3722] = {n = 3, s = 1},
        [3723] = {s = 1},
        [3725] = {e = 1, n = 2, s = 2},
}
-- End published school

DD_GUI.school_digest = digest

function DD_GUI.school_room(n)
        return rooms[tonumber(n)] ~= nil
end

function DD_GUI.school_exit(from, direction, to)
    local row = rooms[tonumber(from)]
    return row and direction ~= "portal" and row[5][direction] == tonumber(to)
end

-- Only the three routes printed on the starter map are public.
function DD_GUI.school_portal(from, to)
        local row = rooms[tonumber(from)]
        return row and row[5].portal and row[5].portal == tonumber(to)
end

local function populate(area)
        local added = {}
        local occupants = getRoomsByPosition1 or getRoomsByPosition
        for id = 3700, 3737 do
                local row = rooms[id]
                if row and not roomExists(id) then
                        local x, y, z = row[1], row[2], row[3]
                        -- Keep any room the player has already placed here.
                        while next(occupants(area, x, y, z) or {}) do x = x + 5 end
                        assert(addRoom(id, area))
                        setRoomName(id, row[4])
                        assert(setRoomCoordinates(id, x, y, z))
                        setRoomEnv(id, 20 + row[6])
                        added[id] = true
                end
        end

        for id, row in pairs(rooms) do
                local exits = getRoomExits(id)
                for dir, to in pairs(row[5]) do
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
        if added[3725] then
                setExitStub(3725, "d", true)
                if setRoomUserData then setRoomUserData(3725, "dd_gui.stub.d", "1") end
        end
        setAreaUserData(area, "dd_gui.server_area_id", "3700")
        setMapUserData(marker, "1")
end

local function each_label(visit)
        local cues = {[3710]="Enter portal", [3723]="Enter portal"}
        for id = 3700, 3737 do
                local row = rooms[id]
                if row then
                        local label = cues[id] or row[7]
                        if id == 3737 then label = label.." · enter portal" end
                        if label ~= "" then
                                local dx = id == 3710 and -2.8 or 0.48
                                local dy = id == 3725 and 0.66 or 0.22
                                visit(id, row, label, dx, dy)
                        end
                end
        end
end

local function starter_labels(area)
        each_label(function(id, row, label, dx, dy)
                assert(createMapLabel(area, label, row[1]+dx, row[2]+dy, row[3],
                        240, 218, 165, 48, 40, 33, 30, 9, true, false))
        end)
end

-- The starter has its own public labels, including the portal cues.
-- Upgrade the original positions once per loaded map, leaving player labels alone.
local pinKey = "dd_gui.school.pins"
function DD_GUI.school_landmarks(area)
        if getMapUserData("dd_gui.school.digest") ~= digest then return {} end
        local saved = getMapUserData(pinKey)
        if saved and saved ~= "" then
                local ok, list = pcall(yajl.to_value, saved)
                if not ok or type(list)~="table" then return {} end
                -- Older starters saved the pin without its room number. Two
                -- portals share a caption, so match the position as well.
                each_label(function(id, row, title)
                        for _,pin in pairs(list) do
                                if not pin.room and pin.title==title and roomExists(id) then
                                        local x,y,z = getRoomCoordinates(id)
                                        if z==pin.z and math.abs(x+0.26-pin.x)<0.001 and
                                           math.abs(y+0.76-pin.y)<0.001 then pin.room=id end
                                end
                        end
                end)
                return list
        end
        local old, list, numbers = getMapLabels(area), {}, {}
        each_label(function(id, row, title, dx, dy)
                if not roomExists(id) or getRoomArea(id)~=area then return end
                for key, text in pairs(old) do
                        local l = {id=key, text=title, x=row[1]+dx, y=row[2]+dy, z=row[3]}
                        if text==title and DD_GUI.MapLandmarks.matches(area,l) then
                                local xyz = {getRoomCoordinates(id)}
                                local z = xyz[3]
                                numbers[z] = (numbers[z] or 0)+1
                                list[#list+1] = DD_GUI.MapLandmarks.create(area,xyz,numbers[z],title)
                                list[#list].room = id
                                deleteMapLabel(area,key)
                                break
                        end
                end
        end)
        setMapUserData(pinKey,yajl.to_string(list))
        return list
end

-- Run this in an empty development profile to rebuild maps/mud_school.dat.
function DD_GUI.build_mud_school(path)
        assert(not next(getRooms()), "Use an empty map to build the starter")
        local area = assert(addAreaName("Mud School"))
        populate(area)
        setCustomEnvColor(20, 144, 144, 144, 255)
        setCustomEnvColor(21, 100, 100, 100, 255)
        setMapUserData("dd_gui.school.revision", revision)
        setMapUserData("dd_gui.school.digest", digest)
        starter_labels(area)
        return saveMap(path)
end

function DD_GUI.upgrade_mud_school(backup)
        if getMapUserData(marker) == "1" then return false end
        local area = getAreaTable()["Mud School"]
        if not area then return false end
        -- IDs 1 and 2 may already have been visited in Limbo.
        local anchors = 0
        for _, vnum in ipairs({3701, 3703, 3710, 3723, 3725, 3726}) do
                local row = legacyRooms[vnum]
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
        for id in pairs(legacyRooms) do
                if roomExists(id) and getRoomArea(id) ~= area then return false end
        end
        local checked, pristine = pcall(original_starter, area)
        backup()
        if checked and pristine then
                for _, row in pairs(legacyRooms) do assert(deleteRoom(row[1])) end
        end
        populate(area)
        return true
end
