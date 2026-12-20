if not DD_GUI.map_trial then return end

-- Mudlet keeps globals alive across package updates. Finish the old session
-- before accepting events from this copy of the package.
local old = DD_GUI.MapSession
if old then old.shutdown() end
local store = DD_GUI.MapStorage
local updates = DD_GUI.MapDrawing and DD_GUI.MapReceiver
local session = {
        epoch = old and old.epoch or 0,
        retired = old and old.retired or {},
        blocked = old and old.blocked,
        reopen = old and old.reopen,
        slot = old and old.slot,
}
DD_GUI.MapSession = session

local handlers = {}
local started, bound, offline, disabled = false, false, false, false
local identity, pending, resetMapper, configureMapper, missed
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

local function closeUpdates()
        if session.watch then killTimer(session.watch) session.watch = nil end
        if session.receiver then session.receiver.close() end
        if session.view then session.view:close() end
        if session.timer then killTimer(session.timer) end
        session.view, session.receiver, session.timer = nil,nil,nil
end

local function freeze(err)
        if identity and session.located and not pending then pending = gmcp.Room and gmcp.Room.Info end
        if identity and session.receiver then missed = true end
        closeUpdates()
        session.active, session.located = false, false
        session.epoch = session.epoch + 1
        session.blocked = tostring(err)
        DD_GUI.mapper_loaded = false
        hide()
        if resetMapper then resetMapper() end
        cecho("<red>Map paused. " .. session.blocked .. "\nUse ddmap retry after fixing the problem.<reset>\n")
        return false
end

-- Native map loads can come from outside DD-GUI. Never let a pending
-- door confirmation or an old route continue on a different drawing.
function session.guard()
        if not session.active then return false end
        if store.matches(session.slot) then return true end
        session.reopen,missed = true,true
        return freeze("Mudlet opened a different map. Your last checkpoint is safe.")
end

local function clearMap()
        assert(deleteMap(), "Could not detach the map")
        assert(not next(getRooms()), "Map still in use")
end

-- Leave the resident map and its lock in place if the checkpoint fails.
local function detach()
        if session.slot then
                if not session.reopen and not store.matches(session.slot) then
                        session.reopen = true
                        error("Map changed before the save. Reopen the last checkpoint.")
                end
                if not session.reopen then
                        store.save(session.slot)
                        clearMap()
                end
                session.reopen = nil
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
        closeUpdates()
        session.epoch = session.epoch + 1
        if identity then session.retired[identity.session] = true end
        identity, pending, session.active, session.quest = nil, nil, false, nil
        missed = nil
        session.located = false
        DD_GUI.mapper_loaded = false
        if resetMapper then resetMapper() end
        -- Only a loss of sight may leave the old drawing on screen briefly.
        -- A new login or a disconnect always detaches it straight away.
        if blackout and session.slot and DD_GUI.RoomFade and DD_GUI.Mapper and DD_GUI.pause_room_view then
                session.finishBlackout = finishDetach
                DD_GUI.pause_room_view(gmcp.Room and gmcp.Room.Visibility and gmcp.Room.Visibility.camp)
                return
        end
        return finishDetach()
end

function session.save()
        if not session.guard() then return false end
        local ok, err = pcall(store.save, session.slot)
        if not ok then return freeze(err) end
        return true
end

function session.checkpoint()
        if not updates then return session.save() end
        if not session.slot or not session.slot.path then return end
        if session.timer then killTimer(session.timer) end
        session.timer = tempTimer(60,function()
                session.timer = nil
                if session.active and session.slot.path then session.save() end
        end)
end

function session.rebuildRequired()
        if session.slot and not session.slot.path then
                retire()
                sendGMCP("DDMap.Hello {}")
        else
                session.reopen = true
                freeze("Could not restore the native drawing. Reopen the last verified map.")
        end
end

local function send(kind,id,handle)
        if not identity or not session.active then return end
        sendGMCP("DDMap."..kind.." "..yajl.to_string({session=identity.session,id=id,handle=handle}))
end

function session.command(target)
        if session.active and not session.guard() then return false end
        local v = session.view
        if not v and not target:match("^showall") then return end
        local k = target:match("^get ([a-z0-9_-]+)$")
        if target=="showall status" or target=="showall" or target=="showall off" then
                if not session.active or not identity then
                        cecho("<yellow>Wait for DD4 to open your character map.<reset>\n")
                elseif target=="showall status" then
                        echo(identity.mode=="preview" and "Show All is on.\n" or "Show All is off.\n")
                elseif identity.mode=="test" then
                        echo("Turn MAPTEST off before using Show All.\n")
                elseif (target=="showall") == (identity.mode=="preview") then
                        echo(identity.mode=="preview" and "Show All is already on.\n" or "Show All is already off.\n")
                else
                        if DD_GUI.travel then DD_GUI.travel:stop() end
                        send(target=="showall" and "ShowAll" or "HideAll")
                end
        elseif target=="refresh" then send("Get")
        elseif target=="list" then v.listRequested=true send("List")
        elseif k then
                if v.handles and v.handles[k] then send("Get",nil,v.handles[k])
                else cecho("<yellow>Run ddmap list to see available areas.<reset>\n") end
        elseif target=="follow" and v.current then v:follow(v.current.vnum)
        elseif target=="conflicts" then
                for n,area in pairs(v.conflicts) do echo(tostring(n).." ("..area..")\n") end
        else return false end
        return true
end

local function deliverRoom()
        if not bound or not pending or not session.guard() then return end
        local room = pending
        if session.timer then session.checkpoint() end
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
        if not started or not identity or session.blocked or session.active or (updates and not bound) then return end
        local slot,backup,touched
        local ok, err = pcall(function()
                -- Check every storage path before replacing the resident map.
                slot = store.open(identity)
                backup = store.preserve()
                session.residentBackup = backup or session.residentBackup
                touched = true
                store.load(slot, recovery)
                if configureMapper then configureMapper() end
                if updates then
                        session.view = DD_GUI.MapDrawing.new(slot,session,recovery)
                        session.receiver = updates.new(identity.session,session.view,send)
                elseif slot.legacy then
                        store.replay(slot,recovery,function()
                                error("The old trial has pending drawings. Load the full mapper before retrying.")
                        end)
                end
                store.finish(slot)
        end)
        if not ok then
                store.close(slot)
                if touched then
                        if backup then
                                local restored,loaded = pcall(store.restoreResident,backup)
                                if not restored or not loaded then
                                        err = tostring(err).." Recovery copy: "..backup
                                end
                        else
                                pcall(clearMap)
                        end
                end
                return freeze(err)
        end
        session.slot, session.active = slot, true
        -- Some Mudlet versions don't send an event for every native load.
        -- Movement and saves also check synchronously, before doing anything.
        session.watch = tempTimer(1, function()
                if DD_GUI.MapSession == session and session.slot == slot then session.guard() end
        end, true)
        if slot.preview then
                cecho("<yellow>Show All is on. Only routes you know are walkable. Use ddmap showall off to return.<reset>\n")
        elseif session.wasPreview then
                cecho("<yellow>Show All is off. Your character map is back.<reset>\n")
        end
        session.wasPreview = slot.preview
        if missed or recovery then missed = nil send("Get") end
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
        -- Before Ready, leave the native map and every file alone.
        started = true
        activate()
        return not session.blocked
end

function session.bind(reset, configure)
        bound, resetMapper, configureMapper = true, reset, configure
        if not session.active then hide() end
        if updates then activate() end
        deliverRoom()
end

function session.retry(recovery)
        if not session.blocked then return false end
        if recovery and (session.slot or not identity or identity.temporary) then return false end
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
           not (r.mode == "player" or ((r.mode == "test" or r.mode == "preview") and r.temporary)) then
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

on("mapOpenEvent", function() if session.active then session.guard() end end)
on("gmcp.DDMap.Ready", ready)
on("gmcp.DDMap.Reset", function()
        if gmcp.DDMap and current(gmcp.DDMap.Reset) then retire() end
end)
if updates then
        for _,kind in ipairs({"Begin","Page","End","Delta","Cancel","Unavailable"}) do
                on("gmcp.DDMap."..kind,function()
                        if session.receiver and gmcp.DDMap and session.guard() then
                                session.receiver.packet(kind,gmcp.DDMap[kind])
                        elseif kind=="Begin" and gmcp.DDMap and current(gmcp.DDMap.Begin) then
                                missed = true
                        end
                end)
        end
else
        on("gmcp.DDMap.Begin", function()
                -- If an older package lacks the receiver, cancel unsaved pages.
                local packet = gmcp.DDMap and gmcp.DDMap.Begin
                if current(packet) and store.token(packet.id) then
                        sendGMCP("DDMap.Cancel " .. yajl.to_string({session = identity.session, id = packet.id}))
                end
        end)
end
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
        sendGMCP(updates and 'Core.Supports.Add ["DDMap 1","DDMap.Delta 1"]' or 'Core.Supports.Add ["DDMap 1"]')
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
