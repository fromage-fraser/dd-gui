DD_GUI = DD_GUI or {}

DD_GUI.exit_status_by_room = DD_GUI.exit_status_by_room or {}
DD_GUI.exit_status_meta_by_room = DD_GUI.exit_status_meta_by_room or {}
DD_GUI.exit_status_text_by_room = DD_GUI.exit_status_text_by_room or {}

local compass_exit_aliases = {
        n = "n",
        north = "n",
        ne = "ne",
        northeast = "ne",
        nw = "nw",
        northwest = "nw",
        u = "u",
        up = "u",
        w = "w",
        west = "w",
        e = "e",
        east = "e",
        s = "s",
        south = "s",
        se = "se",
        southeast = "se",
        sw = "sw",
        southwest = "sw",
        d = "d",
        down = "d",
        ["in"] = "in",
        out = "out",
}

local function short_direction(direction)
        return compass_exit_aliases[tostring(direction or ""):lower()]
end

local function copy_statuses(statuses)
        local copy = {}
        for direction, status in pairs(statuses or {}) do
                local short = short_direction(direction)
                if short then
                        copy[short] = tonumber(status) or 0
                end
        end
        return copy
end

local function truthy(value)
        if value == true or value == 1 then
                return true
        end
        local text = tostring(value or ""):lower()
        return text == "true" or text == "yes" or text == "on" or text == "1"
end

local function decode_table(value)
        if type(value) ~= "string" then
                return value
        end

        local text = value:gsub("^%s+", ""):gsub("%s+$", "")
        if text == "" then
                return nil
        end

        -- Mudlet normally exposes nested GMCP objects as tables. Keep a
        -- guarded fallback for profiles or protocol bridges that leave an
        -- object as its JSON string instead.
        if type(yajl) == "table" and type(yajl.to_value) == "function" then
                local ok, decoded = pcall(yajl.to_value, text)
                if ok and type(decoded) == "table" then
                        return decoded
                end
        end
        if type(json_to_value) == "function" then
                local ok, decoded = pcall(json_to_value, text)
                if ok and type(decoded) == "table" then
                        return decoded
                end
        end
        if type(json) == "table" and type(json.decode) == "function" then
                local ok, decoded = pcall(json.decode, text)
                if ok and type(decoded) == "table" then
                        return decoded
                end
        end
        if type(decodeJson) == "function" then
                local ok, decoded = pcall(decodeJson, text)
                if ok and type(decoded) == "table" then
                        return decoded
                end
        end
        return value
end

local function normalise_status(value)
        value = decode_table(value)
        if type(value) == "table" then
                if truthy(value.wall) or truthy(value.blocked) then
                        return 4
                elseif truthy(value.locked) or truthy(value.is_locked) or
                       truthy(value.isLocked) then
                        return 3
                elseif truthy(value.closed) or truthy(value.is_closed) or
                       truthy(value.isClosed) then
                        return 2
                elseif truthy(value.open) or truthy(value.is_open) or
                       truthy(value.isOpen) then
                        return 1
                end
                value = value.status or value.state or value.door_state or
                        value.door_status or value.exit_state
        end

        local numeric = tonumber(value)
        if numeric then
                return math.max(0, math.min(4, math.floor(numeric)))
        end

        local text = tostring(value or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
        if text == "sensed" then
                return 5
        elseif text == "wall" or text == "blocked" then
                return 4
        elseif text == "locked" or text == "lock" then
                return 3
        elseif text == "closed" or text == "close" then
                return 2
        elseif text == "open" or text == "opened" then
                return 1
        end
        return nil
end

local function embedded_direction(value)
        if type(value) ~= "table" then
                return nil
        end

        return short_direction(
                value.direction or value.dir or value.name or value.exit or
                        value.command or value.move
        )
end

-- DD4's COLOR_CODE_FIX representation makes GMCP object members arrive in
-- Mudlet as one or more anonymous array layers, for example:
--     exit_details = { { { n = { state = "closed" } } } }
-- Walk those layers as well as the ordinary direction-keyed object form.
local function walk_exit_detail_tree(source, callback, visited)
        source = decode_table(source)
        if type(source) ~= "table" or type(callback) ~= "function" then
                return false
        end

        visited = visited or {}
        if visited[source] then
                return false
        end
        visited[source] = true

        local found = false
        for direction, value in pairs(source) do
                local short = short_direction(direction)
                if short then
                        callback(short, value)
                        found = true
                end
        end

        local direction = embedded_direction(source)
        if direction then
                callback(direction, source)
                found = true
        end

        if not found then
                for _, value in pairs(source) do
                        if type(value) == "table" or type(value) == "string" then
                                if walk_exit_detail_tree(value, callback, visited) then
                                        found = true
                                end
                        end
                end
        end

        return found
end

function DD_GUI.walk_gmcp_exit_details(source, callback)
        return walk_exit_detail_tree(source, callback, {})
end

local function current_room_id()
        if DD_GUI.room_withheld then return nil end
        -- GMCP is the freshest source during a room transition. The mapper
        -- cache can be one event behind while the room text is still arriving.
        if gmcp and gmcp.Room and type(gmcp.Room.Info) == "table" then
                local room_id = tonumber(gmcp.Room.Info.vnum)
                if room_id then
                        return room_id
                end
        end

        if type(map) == "table" and type(map.room_info) == "table" then
                return tonumber(map.room_info.vnum)
        end

        return nil
end

-- Room.Info is a complete view. A remembered door or an older text
-- message must never fill in a direction DD4 left out.
local last_room, last_details, snapshot
local states = {"open","closed","locked","wall","sensed"}
function DD_GUI.visible_ways(info)
        if info == last_room and last_details == info.exit_details then return snapshot end
        local ways = {}
        DD_GUI.walk_gmcp_exit_details(info.exit_details, function(d,value)
                if type(value) ~= "table" then return end
                local state = states[normalise_status(value)]
                if not state then return end
                local temporary = state == "sensed" or truthy(value.temporary)
                local unstable = truthy(value.unstable)
                local way = {state=state, temporary=temporary, unstable=unstable,
                        fly=truthy(value.fly), door=value.door}
                if not temporary and not unstable and state ~= "wall" then
                        way.to, way.cost = tonumber(value.to), tonumber(value.cost)
                end
                ways[d] = way
        end)
        last_room, last_details, snapshot = info, info.exit_details, ways
        return ways
end

local function gmcp_exit_statuses(info)
        if info and type(info) == "table" and info.visibility == "visible" then
                local result = {}
                for d, detail in pairs(DD_GUI.visible_ways(info)) do
                        result[d] = normalise_status(detail)
                end
                return result, true
        end
        if type(info) ~= "table" then
                return {}, false
        end

        local statuses = {}
        local rich_sources = {}
        local fallback_sources = {}
        local has_rich_status = false

        local function add_source(collection, source)
                source = decode_table(source)
                if type(source) == "table" then
                        table.insert(collection, source)
                end
        end

        local function add_rich_source(source)
                source = decode_table(source)
                if type(source) ~= "table" then
                        return
                end

                -- Accept both a direction-keyed object and a wrapper used by
                -- a few GMCP bridges (`{ exits = { ... } }`).
                local nested = source.exit_details or source.exitDetails or
                        source.exit_detail or source.exits or source.data
                add_source(rich_sources, nested or source)
        end

        add_rich_source(info.exit_details or info.exitDetails or info.exit_detail)
        if gmcp and gmcp.Room then
                add_rich_source(gmcp.Room.ExitDetails or gmcp.Room.exit_details or
                        gmcp.Room.exitDetails or gmcp.Room.ExitDetail)
        end
        add_source(fallback_sources, info.exits)
        if gmcp and gmcp.Room then
                add_source(fallback_sources, gmcp.Room.Exits or gmcp.Room.exits)
        end

        local has_rich_payload = #rich_sources > 0

        local function read(source, allow_scalar)
                DD_GUI.walk_gmcp_exit_details(source, function(short, value)
                        -- Room.Info.exits is historically a direction -> room
                        -- id table. Only its nested rich form may contribute
                        -- a scalar state; otherwise a destination such as
                        -- "3025" would look like a blocked status.
                        value = decode_table(value)
                        if not allow_scalar and type(value) ~= "table" then
                                return
                        end
                        local status = normalise_status(value)
                        if status ~= nil then
                                statuses[short] = status
                                has_rich_status = true
                        end
                end)
        end

        for _, source in ipairs(rich_sources) do
                read(source, true)
        end

        -- Keep compatibility with a future/alternate Room.Info shape that
        -- embeds state directly in `exits` instead of `exit_details`.
        if not has_rich_status then
                for _, source in ipairs(fallback_sources) do
                        read(source, false)
                end
        end

        -- DD4 sends exit_details as a complete object, including an empty
        -- object for a room with no traversable exits. An empty rich object
        -- is authoritative only when there is no legacy exit list alongside
        -- it; otherwise preserve the text/native fallback for partial GMCP.
        local has_legacy_exits = false
        for _, source in ipairs(fallback_sources) do
                DD_GUI.walk_gmcp_exit_details(source, function()
                        has_legacy_exits = true
                end)
                if has_legacy_exits then
                        break
                end
        end

        local complete = has_rich_status or
                (has_rich_payload and not has_legacy_exits)
        return statuses, complete
end

DD_GUI.get_gmcp_exit_statuses = gmcp_exit_statuses

local function apply_statuses(room_id, statuses, source, complete)
        room_id = tonumber(room_id)
        if not room_id or type(statuses) ~= "table" then
                return false
        end

        local previous = DD_GUI.exit_status_by_room[room_id]
        local normalised = {}
        if complete == true then
                normalised = copy_statuses(statuses)
        else
                normalised = copy_statuses(previous)
                for direction, status in pairs(copy_statuses(statuses)) do
                        normalised[direction] = status
                end
        end
        DD_GUI.exit_status_by_room[room_id] = normalised
        DD_GUI.exit_status_meta_by_room[room_id] = {
                source = source or "unknown",
                complete = complete == true,
        }
        DD_GUI.exit_status_room = room_id

        if DD_GUI.mapper_set_exit_status then
                pcall(
                        DD_GUI.mapper_set_exit_status,
                        room_id,
                        normalised,
                        source ~= "gmcp",
                        complete == true,
                        previous
                )
        end
        return true
end

local function apply_text_overrides(room_id)
        local snapshot = DD_GUI.exit_status_text_by_room[room_id]
        if type(snapshot) ~= "table" or type(snapshot.explicit) ~= "table" then
                return false
        end

        local has_override = false
        for _ in pairs(snapshot.explicit) do
                has_override = true
                break
        end
        if not has_override then
                return false
        end

        -- The text line is especially useful when a profile receives a
        -- delayed or incomplete GMCP object. Keep explicit `(closed)` and
        -- `[locked]` markers visible to the compass during the click that
        -- follows the room description.
        return apply_statuses(room_id, snapshot.explicit, "text", false)
end

-- GMCPMapper uses this same path when it reconciles a fresh Room.Info
-- snapshot. Keep it public so the mapper and the compass cannot drift apart.
DD_GUI.apply_exit_status = apply_statuses

local function clear_pending_exit_move()
        if DD_GUI.exit_move_timer and type(killTimer) == "function" then
                pcall(killTimer, DD_GUI.exit_move_timer)
        end
        DD_GUI.exit_move_timer = nil
        DD_GUI.pending_exit_move = nil
end

-- Room.Visibility has no location. Never manufacture a native room for it.
function DD_GUI.pause_room_view(camp)
        if DD_GUI.MapLandmarks then DD_GUI.MapLandmarks.hide() end
        DD_GUI.camping = camp == true
        last_room, last_details, snapshot = nil, nil, nil
        if DD_GUI.travel then DD_GUI.travel:stop() end
        DD_GUI.room_withheld = true
        if gmcp and gmcp.Room then gmcp.Room.Info = nil end
        clear_pending_exit_move()
        DD_GUI.exit_status_room = nil
        if compass and compass.refresh_way_labels then compass.refresh_way_labels() end
        local mapper = DD_GUI.Mapper
        if mapper and mapper.hide then
                local function hide()
                        if DD_GUI.room_withheld and DD_GUI.Mapper == mapper then mapper:hide() end
                        local session = DD_GUI.map_trial and DD_GUI.MapSession
                        if session and session.finishBlackout then session.finishBlackout() end
                end
                if DD_GUI.RoomFade then DD_GUI.RoomFade:darken("map", hide) else hide() end
        end
        if update_travel then update_travel() end
end

function DD_GUI.resume_room_view()
        local info = gmcp and gmcp.Room and gmcp.Room.Info
        if type(info) ~= "table" or (tonumber(info.vnum) or 0) <= 0 or
           (info.visibility and info.visibility ~= "visible") then
                DD_GUI.pause_room_view()
                return false
        end
        DD_GUI.camping = false
        gmcp.Room.Visibility = nil
        if DD_GUI.room_withheld then
                DD_GUI.room_withheld = false
                if DD_GUI.Mapper and DD_GUI.Mapper.show and not DD_GUI.map_on_hold and
                   (not DD_GUI.map_trial or (DD_GUI.MapSession and DD_GUI.MapSession.active and DD_GUI.MapSession.located and DD_GUI.mapper_loaded)) then
                        DD_GUI.Mapper:show()
                        if DD_GUI.RoomFade then DD_GUI.RoomFade:reveal("map") end
                end
                if update_travel then update_travel() end
        end
        return true
end

function DD_GUI.current_way(direction)
        local info = gmcp and gmcp.Room and gmcp.Room.Info
        if DD_GUI.room_withheld or not info or info.visibility ~= "visible" then return nil end
        return DD_GUI.visible_ways(info)[short_direction(direction)]
end

function DD_GUI.note_exit_move(direction, room_id)
        local short = compass_exit_aliases[tostring(direction or ""):lower()]
        local source_room = tonumber(room_id) or current_room_id()
        if not short or not source_room then
                return false
        end

        clear_pending_exit_move()
        DD_GUI.pending_exit_move = {
                room_id = source_room,
                direction = short,
        }
        if type(tempTimer) == "function" then
                DD_GUI.exit_move_timer = tempTimer(3, function()
                        clear_pending_exit_move()
                end)
        end
        return true
end

function DD_GUI.clear_pending_exit_move(current_room)
        local pending = DD_GUI.pending_exit_move
        if not pending then
                return
        end
        if current_room == nil or tonumber(current_room) ~= pending.room_id then
                clear_pending_exit_move()
        end
end

function DD_GUI.mark_pending_exit_failed(state)
        local info = gmcp and gmcp.Room and gmcp.Room.Info
        if DD_GUI.room_withheld or (info and info.visibility == "visible") then
                clear_pending_exit_move()
                return false
        end
        local pending = DD_GUI.pending_exit_move
        local status = normalise_status(state)
        if not pending or not status then
                return false
        end
        apply_statuses(
                pending.room_id,
                {[pending.direction] = status},
                "failure",
                false
        )
        clear_pending_exit_move()
        return true
end

function DD_GUI.refresh_exit_status_from_gmcp(preserve_text_overrides)
        if DD_GUI.map_on_hold or (DD_GUI.map_trial and not (DD_GUI.MapSession
                and DD_GUI.MapSession.located and DD_GUI.MapSession.guard())) then return end
        local info = gmcp and gmcp.Room and gmcp.Room.Info
        local room_id = type(info) == "table" and tonumber(info.vnum)
        if not room_id then
                return false
        end

        DD_GUI.clear_pending_exit_move(room_id)

        local statuses, complete = gmcp_exit_statuses(info)
        if complete then
                local applied = apply_statuses(room_id, statuses, "gmcp", true)
                if preserve_text_overrides == true and info.visibility ~= "visible" then
                        apply_text_overrides(room_id)
                else
                        -- A fresh Room.Info event is newer than the last
                        -- room-description line. Let it replace text-only
                        -- state, while compass clicks explicitly preserve
                        -- marked doors until the server confirms a change.
                        DD_GUI.exit_status_text_by_room[room_id] = nil
                end
                return applied
        end

        -- Do not let a rich snapshot from an earlier connection suppress the
        -- text fallback when this session is using an older/partial payload.
        local metadata = DD_GUI.exit_status_meta_by_room[room_id]
        if metadata and metadata.source == "gmcp" and
           type(DD_GUI.exit_status_text_by_room[room_id]) ~= "table" then
                DD_GUI.exit_status_meta_by_room[room_id] = nil
                DD_GUI.exit_status_by_room[room_id] = nil
        end
        return false
end

function DD_GUI.update_exit_status(exit_text, complete_snapshot)
        local info = gmcp and gmcp.Room and gmcp.Room.Info
        if DD_GUI.room_withheld or (info and info.visibility == "visible") then return false end
        local room_id = current_room_id()
        if not room_id then
                return false
        end

        local text = tostring(exit_text or "")
        text = text:gsub("\27%[[0-9;]*m", ""):lower()

        -- Accept either the trigger capture (`north east (south)`) or the
        -- complete matched line (`[Exits: north east (south)]`). This keeps
        -- the parser working across Mudlet trigger-capture variations.
        local marker_start = text:find("%[exits:%s*")
        if marker_start then
                text = text:sub(marker_start)
                        :gsub("^%[exits:%s*", "")
                        :gsub("%]%s*$", "")
        end

        -- [Exits: ...] is a complete snapshot. Start empty so a door which
        -- was just opened/closed cannot retain its previous state forever.
        local statuses = {}
        local found = 0

        local function record(direction, status)
                local short = compass_exit_aliases[direction:lower()]
                if short then
                        statuses[short] = status
                        found = found + 1
                end
        end

        for direction in text:gmatch("%(%s*([%a]+)%s*%)") do
                record(direction, 2)
        end
        for direction in text:gmatch("%[%s*([%a]+)%s*%]") do
                record(direction, 3)
        end

        -- Remove marked tokens before reading plain exits, so `(down)` and
        -- `[east]` cannot be reclassified as open exits.
        local plain_text = text:gsub("%(%s*[%a]+%s*%)", " ")
                :gsub("%[%s*[%a]+%s*%]", " ")
        for token in plain_text:gmatch("%S+") do
                token = token:gsub("^[,;:]+", ""):gsub("[,;%.]+$", "")
                token = token:gsub("^exits:?$", "")
                local short = compass_exit_aliases[token]
                if short then
                        statuses[short] = 1
                        found = found + 1
                end
        end

        if found == 0 and complete_snapshot ~= true then
                return false
        end
        DD_GUI.exit_status_text_by_room[room_id] = {
                statuses = copy_statuses(statuses),
                explicit = {},
        }
        for direction, status in pairs(statuses) do
                if tonumber(status) == 2 or tonumber(status) == 3 then
                        DD_GUI.exit_status_text_by_room[room_id].explicit[direction] = status
                end
        end

        return apply_statuses(room_id, statuses, "text", true)
end

function DD_GUI.get_current_exit_status(direction, preserve_text_overrides)
        if DD_GUI.room_withheld then return nil end
        local current = gmcp and gmcp.Room and gmcp.Room.Info
        if current and current.visibility == "visible" then
                local detail = DD_GUI.current_way(direction)
                return detail and normalise_status(detail)
        end
        local short = short_direction(direction)
        if not short then
                return nil
        end

        if DD_GUI.refresh_exit_status_from_gmcp then
                pcall(
                        DD_GUI.refresh_exit_status_from_gmcp,
                        preserve_text_overrides == true
                )
        end

        local room_id = current_room_id()
        if not room_id then
                return nil
        end

        local parsed_status = DD_GUI.exit_status_by_room and
                DD_GUI.exit_status_by_room[room_id]
        if parsed_status and parsed_status[short] ~= nil then
                return tonumber(parsed_status[short]) or 0
        end

        if type(getDoors) ~= "function" then
                return nil
        end
        local ok, doors = pcall(getDoors, room_id)
        if not ok or type(doors) ~= "table" then
                return nil
        end

        local status = doors[short]
        if status == nil then
                local long_names = {
                        n = "north", ne = "northeast", nw = "northwest",
                        e = "east", se = "southeast", s = "south",
                        sw = "southwest", w = "west", u = "up", d = "down",
                        ["in"] = "in", out = "out",
                }
                status = doors[long_names[short]]
        end
        return tonumber(status)
end

local function kill_handler(handler_id)
        if handler_id and type(killAnonymousEventHandler) == "function" then
                pcall(killAnonymousEventHandler, handler_id)
        end
end

local function schedule_exit_status_refresh(delay)
        if DD_GUI.exit_status_refresh_timer and type(killTimer) == "function" then
                pcall(killTimer, DD_GUI.exit_status_refresh_timer)
        end
        DD_GUI.exit_status_refresh_timer = nil
        if type(tempTimer) ~= "function" then
                return
        end
        DD_GUI.exit_status_refresh_timer = tempTimer(delay or 0.05, function()
                DD_GUI.exit_status_refresh_timer = nil
                DD_GUI.refresh_exit_status_from_gmcp()
        end)
end

-- Replace handlers left by an older live package tree. This matters during
-- reinstallgui/bootstrap, where globals survive package removal.
kill_handler(DD_GUI.exit_status_event_handler)
for _, handler_id in pairs(DD_GUI.exit_status_handlers or {}) do
        kill_handler(handler_id)
end
if DD_GUI.exit_status_refresh_timer and type(killTimer) == "function" then
        pcall(killTimer, DD_GUI.exit_status_refresh_timer)
end
DD_GUI.exit_status_refresh_timer = nil

DD_GUI.exit_status_handlers = {}
if type(registerAnonymousEventHandler) == "function" then
        DD_GUI.exit_status_handlers.visibility = registerAnonymousEventHandler(
                "gmcp.Room.Visibility", function()
                        if gmcp.Room.Visibility and gmcp.Room.Visibility.visible == false then
                                DD_GUI.pause_room_view(gmcp.Room.Visibility.camp)
                        end
                end
        )
        DD_GUI.exit_status_handlers.room = registerAnonymousEventHandler(
                "gmcp.Room.Info",
                function()
                        if not DD_GUI.resume_room_view() then return end
                        -- A manual door can open while the mapper is paused.
                        local travel = DD_GUI.travel
                        if travel and travel.pending and travel.pending.manual then
                                travel:room(gmcp.Room.Info)
                        end
                        if compass and compass.refresh_way_labels then compass.refresh_way_labels() end
                        DD_GUI.refresh_exit_status_from_gmcp()
                        schedule_exit_status_refresh(0.05)
                end
        )
        DD_GUI.exit_status_event_handler = DD_GUI.exit_status_handlers.room

        DD_GUI.exit_status_handlers.connection = registerAnonymousEventHandler(
                "sysConnectionEvent",
                function()
                        DD_GUI.pause_room_view()
                end
        )
end

DD_GUI.refresh_exit_status_from_gmcp()
schedule_exit_status_refresh(0.05)
