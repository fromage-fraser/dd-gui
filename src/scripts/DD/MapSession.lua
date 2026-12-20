if not DD_GUI.map_trial then return end

-- Mudlet keeps globals alive across package updates. Finish the old session
-- before accepting events from this copy of the package.
local old = DD_GUI.MapSession
if old then old.shutdown() end
local store = DD_GUI.MapStorage
local session = {
        epoch = old and old.epoch or 0,
        retired = old and old.retired or {},
        blocked = old and old.blocked,
        slot = old and old.slot,
}
DD_GUI.MapSession = session

local handlers = {}
local started, bound, offline, disabled = false, false, false, false
local identity, pending, resetMapper, configureMapper
local function hide()
        if DD_GUI.Mapper then DD_GUI.Mapper:hide() end
        if closeMapWidget then pcall(closeMapWidget) end
        if closeAllMapViews then
                pcall(closeAllMapViews)
        elseif getMapViewIds and closeMapView then
                for _, id in pairs(getMapViewIds() or {}) do pcall(closeMapView, id) end
        end
end

hide()

local function freeze(err)
        session.active, session.located = false, false
        session.epoch = session.epoch + 1
        session.blocked = tostring(err)
        DD_GUI.mapper_loaded = false
        hide()
        if resetMapper then resetMapper() end
        cecho("<red>Map paused. " .. session.blocked .. "\nUse ddmap retry after fixing the problem.<reset>\n")
        return false
end

local function clearMap()
        assert(deleteMap(), "Could not detach the map")
        assert(not next(getRooms()), "Map still in use")
end

-- Leave the resident map and its lock in place if the checkpoint fails.
local function detach()
        if session.slot then
                store.save(session.slot)
                clearMap()
                store.close(session.slot)
                session.slot = nil
        end
end

local function finishDetach()
        session.finishBlackout = nil
        hide()
        if session.blocked then return false end
        local ok, err = pcall(detach)
        if not ok then return freeze(err) end
        return true
end

local function retire(blackout)
        session.epoch = session.epoch + 1
        if identity then session.retired[identity.session] = true end
        identity, pending, session.active, session.quest = nil, nil, false, nil
        session.located = false
        DD_GUI.mapper_loaded = false
        if resetMapper then resetMapper() end
        -- Only a loss of sight may leave the old drawing on screen briefly.
        -- A new login or a disconnect always detaches it straight away.
        if blackout and session.slot and DD_GUI.RoomFade and DD_GUI.Mapper and DD_GUI.pause_room_view then
                session.finishBlackout = finishDetach
                DD_GUI.pause_room_view()
                return
        end
        return finishDetach()
end

function session.save()
        if not session.active then return false end
        local ok, err = pcall(store.save, session.slot)
        if not ok then return freeze(err) end
        return true
end

local function deliverRoom()
        if not session.active or not bound or not pending then return end
        local room = pending
        pending = nil
        if gmcp.Room and gmcp.Room.Info == room then
                session.located = true
                map.eventHandler("gmcp.Room.Info")
                if session.active and DD_GUI.refresh_exit_status_from_gmcp then
                        DD_GUI.refresh_exit_status_from_gmcp()
                end
        end
end

local function activate(recovery)
        if not started or not identity or session.blocked or session.active then return end
        -- A user can open another native map while waiting for login.
        if next(getRooms()) then
                local saved, path = pcall(store.preserve)
                if not saved then return freeze(path) end
                session.residentBackup = path
        end
        local slot
        local ok, err = pcall(function()
                slot = store.open(identity)
                store.load(slot, recovery)
                if configureMapper then configureMapper() end
        end)
        if not ok then
                store.close(slot)
                pcall(clearMap)
                return freeze(err)
        end
        session.slot, session.active = slot, true
        DD_GUI.mapper_loaded = true
        if DD_GUI.Mapper and not DD_GUI.room_withheld then
                DD_GUI.Mapper:show()
                if DD_GUI.RoomFade then DD_GUI.RoomFade:reveal("map") end
        end
        deliverRoom()
        return true
end

function session.bootstrap()
        if started then return not session.blocked end
        hide()
        if session.blocked then return false end
        local ok, err = pcall(function()
                session.residentBackup = store.preserve()
                clearMap()
        end)
        if not ok then return freeze(err) end
        started = true
        activate()
        return not session.blocked
end

function session.bind(reset, configure)
        bound, resetMapper, configureMapper = true, reset, configure
        if not session.active then hide() end
        deliverRoom()
end

function session.retry(recovery)
        if not session.blocked then return false end
        if session.slot and recovery then return false end
        if session.slot then
                local ok, err = pcall(detach)
                if not ok then return freeze(err) end
        end
        session.blocked = nil
        if not started then return session.bootstrap() end
        return activate(recovery)
end

local function on(event, callback)
        table.insert(handlers, registerAnonymousEventHandler(event, function(...)
                if DD_GUI.MapSession == session then callback(...) end
        end))
end

local function ready()
        local r = gmcp.DDMap and gmcp.DDMap.Ready
        if offline or disabled then return end
        if type(r) ~= "table" or r.version ~= 1 or not store.token(r.world) or
           not store.token(r.character) or not store.token(r.session) or
           type(r.temporary) ~= "boolean" or
           not (r.mode == "player" or (r.mode == "test" and r.temporary)) then
                retire()
                return
        end
        if session.retired[r.session] then return end
        if session.finishBlackout then finishDetach() end
        if identity then
                if r.session == identity.session then
                        if identity.world ~= r.world or identity.character ~= r.character or
                           identity.temporary ~= r.temporary or identity.mode ~= r.mode then retire() end
                        return
                end
                retire()
        end
        session.epoch = session.epoch + 1
        identity = {world = r.world, character = r.character, mode = r.mode,
                temporary = r.temporary, session = r.session}
        activate()
end

local function current(packet)
        return identity and type(packet) == "table" and identity.session == packet.session
end

on("gmcp.DDMap.Ready", ready)
on("gmcp.DDMap.Reset", function()
        if gmcp.DDMap and current(gmcp.DDMap.Reset) then retire() end
end)
on("gmcp.DDMap.Begin", function()
        -- G02 will receive geography. Never acknowledge unsaved pages.
        local packet = gmcp.DDMap and gmcp.DDMap.Begin
        if current(packet) and store.token(packet.id) then
                sendGMCP("DDMap.Cancel " .. yajl.to_string({session = identity.session, id = packet.id}))
        end
end)
on("gmcp.Room.Info", function()
        if offline or disabled then return end
        local room = gmcp.Room and gmcp.Room.Info
        if type(room) ~= "table" or room.visibility ~= "visible" or (tonumber(room.vnum) or 0) <= 0 then
                retire()
                return
        end
        pending = room
        deliverRoom()
end)
on("gmcp.Room.Visibility", function()
        if gmcp.Room.Visibility and gmcp.Room.Visibility.visible == false and
           not session.finishBlackout then retire(true) end
end)
on("sysConnectionEvent", function()
        retire()
        offline = false
end)
local function disconnected()
        offline = true
        retire()
end
on("sysDisconnectionEvent", disconnected)
on("sysExitEvent", disconnected)
on("sysProtocolDisabled", function(_, protocol)
        if protocol == "GMCP" then disconnected() end
end)

local function subscribe(refresh)
        if disabled then return end
        offline = false
        sendGMCP('Core.Supports.Add ["DDMap 1"]')
        if refresh then sendGMCP("DDMap.Hello {}") end
end
on("sysProtocolEnabled", function(_, protocol)
        if protocol == "GMCP" then subscribe(false) end
end)
if type(gmcp) == "table" and gmcp.Room and sendGMCP then subscribe(true) end

function session.disable()
        disabled = true
        disconnected()
        bound = false
end

function session.enable()
        disabled = false
        subscribe(true)
end

function session.shutdown()
        disconnected()
        bound = false
        for _, id in ipairs(handlers) do pcall(killAnonymousEventHandler, id) end
        handlers = {}
end
