local auto={}
local function newSession(consent)
local starter = consent and consent.starter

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
local modern, warned, firstSave = false, false, false
local function hide()
        if DD_GUI.MapLandmarks then DD_GUI.MapLandmarks.hide() end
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
        if session.cleanup then killTimer(session.cleanup) session.cleanup=nil end
        session.deadline,session.confirm=nil,nil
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
        session.problem=session.slot and
                "Your map couldn't be saved. Leave Mudlet open, check space and permissions, then use ddmap retry." or
                "Your saved map couldn't be opened. Use ddmap backups to check your recovery options."
        cecho("<red>"..session.problem.."<reset>\n")
        return false
end

-- Native map loads can come from outside DD-GUI. Never let a pending
-- door confirmation or an old route continue on a different drawing.
function session.guard()
        if session.legacy then
                local ok, allowed = pcall(store.legacyAllowed)
                if not session.blocked and ok and allowed then return true end
                return freeze("Character maps are present or could not be checked.")
        end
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
        if session.legacy then
                session.legacy = nil
                DD_GUI.school_load_attempted = nil
        end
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

local function walking()
        return (DD_GUI.travel and DD_GUI.travel.pending) or
                (DD_GUI.MapperState and DD_GUI.MapperState.route)
end

local function cancelSave()
        if session.timer then killTimer(session.timer) end
        session.timer,session.deadline,session.saveDue=nil,nil,nil
end

function session.save()
        if not session.guard() then return false end
        local ok, err = pcall(store.save, session.slot)
        if not ok then return freeze(err) end
        cancelSave()
        return true
end

function session.checkpoint()
        if not updates then return session.save() end
        local slot=session.slot
        if not slot or not slot.path then return end
        if session.saveDue and session.timer then return end
        if session.timer then killTimer(session.timer) end
        local now=getEpoch()
        session.deadline=session.deadline or now+300
        if (slot.changes or 0)>=100 then session.deadline=math.min(session.deadline,now) end
        session.saveDue=session.deadline<=now
        local function due()
                if session.slot~=slot or not session.active then return end
                session.saveDue=true
                if (session.view and session.view.busy) or walking() then
                        session.timer=tempTimer(0.25,due)
                        return
                end
                session.timer=nil
                session.save()
        end
        session.timer=tempTimer(math.max(0.05,math.min(60,session.deadline-now)),due)
end

local function maintenance(slot)
        if slot.cleanupWarning then
                echo("Keeping older map saves because cleanup couldn't finish.\n")
        end
        if not slot.todo then return end
        local function tick()
                if not session.active or session.slot~=slot then return end
                if not walking() and not (session.view and session.view.busy) then
                        local ok,more=pcall(store.clean,slot,1)
                        if not ok then echo("Map cleanup paused. "..tostring(more).."\n") end
                        if not ok or not more then session.cleanup=nil return end
                end
                session.cleanup=tempTimer(0.05,tick)
        end
        session.cleanup=tempTimer(1,tick)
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
        if starter or not identity or not session.active then return end
        sendGMCP("DDMap."..kind.." "..yajl.to_string({session=identity.session,id=id,handle=handle}))
end

function session.command(target)
        if session.active and not session.guard() then return false end
        local restore=target:match("^restore (%d%d%d%d%d%d%d%d)$")
        local recover=target:match("^recover (%d%d%d%d%d%d%d%d)$")
        local confirm=target:match("^recover (%d%d%d%d%d%d%d%d) confirm$")
        if target=="backups" or restore or recover or confirm then
                if not identity or identity.temporary or (session.slot and not session.active) then
                        echo("Use ddmap retry for unsaved work. Recovery needs your permanent map.\n")
                elseif target=="backups" then
                        local ok,result=pcall(store.backups,identity,session.slot)
                        echo(ok and result or "Cannot read your backups. Check your map folder and permissions.\n")
                elseif session.active then
                        echo("Your map is open. Use recovery only when a saved map fails to open.\n")
                elseif recover then
                        session.confirm={name=recover,id=identity.session}
                        echo("Exact rollback skips later edits and keeps the old files separately.\n"..
                                "Use ddmap restore "..recover.." to catch up, or ddmap recover "..
                                recover.." confirm to roll back.\n")
                elseif restore then
                        session.confirm=nil
                        session.retry({name=restore})
                elseif session.confirm and session.confirm.id==identity.session and session.confirm.name==confirm then
                        session.confirm=nil
                        session.retry(confirm)
                else
                        echo("First run ddmap recover with the eight-digit save number.\n")
                end
                return true
        end
        local v = session.view
        if not v and not target:match("^showall") then return end
        local k = target:match("^get ([a-z0-9_-]+)$")
        if starter and target=="refresh" then
                sendGMCP('Core.Supports.Add ["Room 1"]')
                return true
        end
        if starter and (target=="list" or k or target:match("^showall")) then
                echo("Only the Mud School map is available before your first save.\n")
                return true
        end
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
        elseif target=="refresh" then
                if v.requiresAccess and v.holdAccess then
                        if DD_GUI.travel then DD_GUI.travel:stop() end
                        sendGMCP("DDMap.Hello {}")
                else send("Get") end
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

function session.cover()
        DD_GUI.mapper_loaded = false
        hide()
end

local function reveal()
        DD_GUI.mapper_loaded = true
        if DD_GUI.Mapper and not DD_GUI.room_withheld then
                DD_GUI.Mapper:show()
                if DD_GUI.RoomFade then DD_GUI.RoomFade:reveal("map") end
        end
end

local function deliverRoom()
        if not bound or not pending or not session.guard() then return end
        local room = pending
        if not starter and consent and consent.auto and (not identity or type(room.map)~="table" or
           room.map.session~=identity.session) then
                if DD_GUI.travel then DD_GUI.travel:stop() end
                session.located=false
                session.cover()
                pending=nil
                if not session.requestedLocation then
                        session.requestedLocation=true
                        sendGMCP('Core.Supports.Add ["Room 1"]')
                end
                return
        end
        session.requestedLocation=nil
        if session.view and session.view.requiresAccess and not session.view:accepts(room.map) then
                if session.located and DD_GUI.travel then DD_GUI.travel:stop() end
                session.located = false
                session.cover()
                return
        end
        if session.timer then session.checkpoint() end
        pending = nil
        if gmcp.Room and gmcp.Room.Info == room then
                session.located = true
                map.eventHandler("gmcp.Room.Info")
                if starter and session.active and not DD_GUI.mapper_loaded then reveal() end
                if session.view and session.view.requiresAccess then
                        if session.view.waiting then session.cover()
                        elseif not DD_GUI.mapper_loaded then reveal() end
                end
                if session.active and DD_GUI.refresh_exit_status_from_gmcp then
                        DD_GUI.refresh_exit_status_from_gmcp()
                end
        end
end

function session.resumeMap()
        if not session.active then return end
        if pending then deliverRoom()
        elseif session.located and not session.view.waiting and session.view:accepts(session.view.hint) then
                reveal()
        end
end

local function activate(recovery)
        if not started or not identity or session.blocked or session.active or (updates and not bound) then return end
        local slot,backup,touched,first,original
        local ok, err = pcall(function()
                -- Check every storage path before replacing the resident map.
                -- The school has no character identity or files of its own.
                slot = starter and {personal={}, areas={}} or store.open(identity)
                if consent and slot.starting then original=store.original(slot) end
                backup = store.preserve()
                session.residentBackup = backup or session.residentBackup
                touched = true
                store.load(slot, recovery)
                if starter then
                        assert(getMapUserData("dd_gui.school.digest")==starter, "Unexpected school drawing")
                end
                first=slot.starting and not recovery and slot.generation=="starting"
                if not identity.access and slot.areas.accessRequired then
                        error("This map needs a DD4 server with area access support. Your saved copy is safe.")
                end
                if configureMapper then configureMapper() end
                if updates then
                        session.view = DD_GUI.MapDrawing.new(slot,session,recovery)
                        if recovery then store.finish(slot) end
                        if identity.access then
                                session.view.requiresAccess = true
                                session.view:hold()
                        elseif identity.withdrawn then
                                session.view:reconcile(identity.withdrawn)
                        end
                        if not starter then session.receiver = updates.new(identity.session,session.view,send) end
                elseif slot.legacy or recovery then
                        store.replay(slot,recovery,function()
                                error("The old trial has pending drawings. Load the full mapper before retrying.")
                        end)
                end
                store.finish(slot)
                if slot.path and consent and consent.enable then
                        store.preference(slot,false)
                        consent.enable=nil
                end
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
        if first and consent and consent.auto then
                echo(((original or backup) and "Your old map is backed up. " or "")..
                     "You start with Mud School and the places DD4 remembers. Walk other paths to learn them again.\n")
        end
        maintenance(slot)
        if recovery then
                if slot.oldChoices then
                        echo("This earlier save has no separate room preferences. Check your notes and Avoid settings.\n")
                elseif slot.applied then
                        echo("Applied room preferences to "..slot.applied.." matching rooms. Skipped "..slot.missed..".\n")
                end
                echo("Opened a new checkpoint. Earlier files are protected. "..
                        "Check any local rooms, drawing changes and artwork.\n")
        end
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
        if missed or recovery then
                missed = nil
                if identity.access then sendGMCP("DDMap.Hello {}") else send("Get") end
        end
        if not starter and not identity.access then reveal() end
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
        if starter then return end
        local r = gmcp.DDMap and gmcp.DDMap.Ready
        if offline or disabled then return end
        if type(r) ~= "table" or r.version ~= 1 or not store.token(r.world) or
           not store.token(r.character) or not store.token(r.session) or
           type(r.temporary) ~= "boolean" or
           not (r.mode == "player" or ((r.mode == "test" or r.mode == "preview") and r.temporary)) then
                retire()
                return
        end
        if consent and consent.auto and (r.ticket~=consent.token or r.access~=1 or r.withdrawn~=32) then return end
        if session.retired[r.session] then return end
        if consent and (r.world~=consent.world or (not consent.opened and r.mode~="player") or (r.mode=="player" and
           (r.temporary or r.character~=consent.character)) or
           type(r.withdrawn)~="number" or r.withdrawn<0 or (r.withdrawn>31 and not (r.withdrawn==32 and r.access==1)) or r.withdrawn%1~=0) then
                DD_GUI.MapPilot.command("off")
                return
        end
        if consent then consent.opened = true end
        modern = true
        local refresh = firstSave and not r.temporary and r.mode == "player" and not pending
        firstSave = false
        if session.legacy then retire() end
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
                temporary = r.temporary, session = r.session, withdrawn = r.withdrawn, access = r.withdrawn==32 and r.access==1}
        activate()
        -- A first save can change a temporary identity without moving.
        -- Ask DD4 for a fresh location instead of trusting the previous one.
        if (refresh or consent) and session.active and not session.located then
                sendGMCP('Core.Supports.Add ["Room 1"]')
        end
end

local function current(packet)
        return identity and type(packet) == "table" and identity.session == packet.session
end

on("mapOpenEvent", function() if session.active then session.guard() end end)
on("gmcp.DDMap.Ready", ready)
on("gmcp.DDMap.Reset", function()
        if gmcp.DDMap and current(gmcp.DDMap.Reset) then
                firstSave = identity.temporary and identity.mode == "player" and session.located
                retire()
        end
end)
if updates then
        for _,kind in ipairs({"Begin","Page","End","Delta","Cancel","Unavailable","Retry"}) do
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
-- Old DD4 sends real Room.Info records with arrivals and exit details,
-- but no visibility or map fields. Silence alone tells us nothing.
local function legacyRoom(room)
        if consent or modern or identity or session.slot or session.blocked or not started or not bound
           or room.visibility ~= nil or room.map ~= nil or (tonumber(room.vnum) or 0) <= 0
           or type(room.arrival) ~= "table" or type(room.arrival.kind) ~= "string"
           or type(room.exit_details) ~= "table" or type(room.exits) ~= "table" then return false end
        if not session.legacy then
                local ok, allowed = pcall(store.legacyAllowed)
                if not ok or not allowed then
                        if not warned then
                                warned = true
                                cecho("<yellow>This server uses the old mapper. Your character maps are safe. Mapping is paused here.<reset>\n")
                        end
                        return true
                end
                session.legacy = true
                if not initialise_mapper() then
                        session.legacy = nil
                        freeze(DD_GUI.mapper_load_error or "Could not open the local map.")
                        return true
                end
                if configureMapper then configureMapper() end
                if DD_GUI.Mapper and not DD_GUI.room_withheld then DD_GUI.Mapper:show() end
        end
        pending = room
        deliverRoom()
        return true
end

on("gmcp.Room.Info", function()
        if offline or disabled then return end
        local room = gmcp.Room and gmcp.Room.Info
        if type(room) == "table" then
                if legacyRoom(room) then return end
                if room.visibility ~= nil or room.map ~= nil then modern = true end
        end
        if session.legacy then retire() end
        if type(room) ~= "table" or room.visibility ~= "visible" or (tonumber(room.vnum) or 0) <= 0 then
                retire()
                return
        end
        if starter then
                -- Only a new, visible Room.Info can locate us. A late packet
                -- from a saved character must never become a school visit.
                if room.map or not DD_GUI.school_room(room.vnum) then
                        if identity then retire() end
                        return
                end
                if session.finishBlackout then finishDetach() end
                if not identity then
                        identity = consent
                        activate()
                end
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
        modern, warned, firstSave = false, false, false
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
        if disabled or consent then return end
        offline = false
        sendGMCP(updates and 'Core.Supports.Add ["DDMap 1","DDMap.Delta 1","DDMap.Access 1"]' or 'Core.Supports.Add ["DDMap 1"]')
        if refresh then sendGMCP("DDMap.Hello {}") end
end
on("sysProtocolEnabled", function(_, protocol)
        if protocol == "GMCP" then subscribe(false) end
end)
if type(gmcp) == "table" and gmcp.Room and sendGMCP then subscribe(true) end

function session.refreshPilot()
        retire()
        sendGMCP('Core.Supports.Add ["Room 1"]')
end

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

end

-- The private compatibility launcher still exercises the older receiver.
local disposable = DD_GUI.map_trial == true
local previous = DD_GUI.MapPilot
if previous and previous.unload then previous.unload() end
if disposable then newSession() end
local pilot = {}
DD_GUI.MapPilot = pilot
local handlers, request, offer, consent = {}
local function watch(event,fn)
        handlers[#handlers+1] = registerAnonymousEventHandler(event,function(...)
                if DD_GUI.MapPilot == pilot then fn(...) end
        end)
end

local function cancel()
        if pilot.timeout then killTimer(pilot.timeout) end
        pilot.timeout, request, offer = nil, nil, nil
end

local function say(text)
        cecho("<yellow>"..text.."<reset>\n")
end

local function unsubscribe()
        sendGMCP('DDMap.Pilot "off"')
        sendGMCP('Core.Supports.Remove ["DDMap.Delta","DDMap","DDMap.Pilot","DDMap.Access"]')
end

local function pause(connected)
        cancel()
        local automatic=consent and consent.auto
        local running = consent ~= nil
        consent = nil
        if running then
                if DD_GUI.travel then DD_GUI.travel:stop() end
                local session = DD_GUI.MapSession
                if session then session.shutdown() end
                DD_GUI.map_on_hold = true
                DD_GUI.map_trial = false
                if not automatic then say("Pilot paused.") end
        end
        if connected then unsubscribe() end
end

local function cover()
        DD_GUI.map_on_hold=true
        if DD_GUI.travel then DD_GUI.travel:stop() end
        if DD_GUI.MapLandmarks then DD_GUI.MapLandmarks.hide() end
        if DD_GUI.Mapper then DD_GUI.Mapper:hide() end
        if closeMapWidget then pcall(closeMapWidget) end
        if closeAllMapViews then pcall(closeAllMapViews)
        elseif getMapViewIds and closeMapView then
                for _,id in pairs(getMapViewIds() or {}) do pcall(closeMapView,id) end
        end
end

local function message(reason,quiet)
        if auto.reason~=reason and not quiet then say(reason) end
        auto.reason=reason
end

local function cancelClock()
        if auto.timer then killTimer(auto.timer) end
        auto.timer=nil
end

local function stopWatching(connected)
        cancelClock()
        if auto.probe and connected then sendGMCP('Core.Supports.Remove ["DDMap.Auto"]') end
        auto.probe,auto.waiting=nil,nil
end

local function reset()
        stopWatching(false)
        pause(false)
        auto={}
        if not disposable then cover() end
end

local function legacy()
        if consent or auto.off or auto.converted or request then return end
        DD_GUI.map_on_hold=false
        if not DD_GUI.shared_map_allowed() then cover() return end
        if DD_GUI.mapper_loaded then
                if DD_GUI.Mapper and not DD_GUI.room_withheld then DD_GUI.Mapper:show() end
                return
        end
        DD_GUI.school_load_attempted=nil
        if initialise_mapper() then
                load_dd_mapper()
                if DD_GUI.Mapper and not DD_GUI.room_withheld then DD_GUI.Mapper:show() end
        end
end

local begin
local function timeout()
        cancelClock()
        local probe=auto.probe
        auto.timer=tempTimer(8,function()
                auto.timer=nil
                if DD_GUI.MapPilot~=pilot or probe~=auto.probe or auto.off or request then return end
                if consent and consent.opened then return end
                if auto.replied and not auto.retried then
                        auto.retried=true
                        if consent then pause(true) end
                        begin(true)
                elseif auto.replied then
                        stopWatching(true)
                        if consent then pause(true) end
                        message("Map startup paused. Use ddmap on to try again.")
                elseif auto.room then
                        message("This server hasn't offered automatic maps.",true)
                        legacy()
                end
        end)
end

begin=function(force)
        if disposable or consent or request or auto.off or (auto.probe and not force) then return end
        if DD_GUI.MapSession and DD_GUI.MapSession.blocked then cover() return end
        cover()
        DD_GUI.mapWatchNumber=(DD_GUI.mapWatchNumber or 0)+1
        local clock=tostring(getEpoch()):gsub("%D","")
        auto.probe=(string.rep("0",32)..clock..string.format("%08x",DD_GUI.mapWatchNumber)):sub(-32)
        auto.waiting=nil
        sendGMCP('Core.Supports.Add ["DDMap.Auto 1"]')
        sendGMCP('DDMap.Auto "watch:'..auto.probe..'"')
        if auto.room then timeout() end
end

local function openSession(id)
        consent=id
        cancel()
        DD_GUI.map_on_hold,DD_GUI.map_trial=false,true
        newSession(consent)
        DD_GUI.MapSession.bootstrap()
        load_dd_mapper()
        sendGMCP('Core.Supports.Add ["Room 1"]')
end

function pilot.control(action)
        if disposable then return false end
        local s=DD_GUI.MapSession
        if action=="status" then
                if s and s.blocked then say(s.problem or "Map paused. Use ddmap retry.")
                elseif consent then
                        if s and s.receiver and s.receiver.error then say("Map update interrupted. Try ddmap refresh if it stays paused.")
                        elseif DD_GUI.room_withheld then say("Your map is hidden until you can see again.")
                        elseif consent.starter then say("Mud School is available. Your own map opens after your first save.")
                        elseif s and s.located and s.active and DD_GUI.mapper_loaded then say("Your character map is open.")
                        else say("Waiting for a visible room and current map access.") end
                else say(auto.reason or "Waiting for DD4 to identify this character.") end
                return true
        end
        if action=="refresh" and auto.failed and not auto.off then action="on" end
        if action~="off" and action~="on" then return false end
        if not consent and not DD_GUI.map_on_hold and not auto.off and not auto.replied then return false end
        if action=="off" then
                local saved=false
                if consent and s and s.slot and s.slot.path then
                        saved=pcall(DD_GUI.MapStorage.preference,s.slot,true)
                elseif consent and consent.opened then
                        saved=pcall(function()
                                local slot=DD_GUI.MapStorage.open(consent)
                                local ok=pcall(DD_GUI.MapStorage.preference,slot,true)
                                DD_GUI.MapStorage.close(slot)
                                assert(ok)
                        end)
                end
                auto.off=true
                stopWatching(true)
                pause(true)
                cover()
                message(saved and "Your map is off. Use ddmap on to open it." or
                        "Mapping is off for this login only. Use ddmap on to try again.")
        elseif consent or (s and s.blocked) then
                pilot.control("status")
        else
                auto.off,auto.retried,auto.enable,auto.failed=nil,nil,true,nil
                message("Requesting your map from DD4.")
                begin(true)
        end
        return true
end

watch("gmcp.DDMap.Auto",function()
        local r=gmcp.DDMap and gmcp.DDMap.Auto
        if disposable or auto.off or not auto.probe or request or type(r)~="table"
           or r.probe~=auto.probe or type(r.recording)~="boolean" then return end
        if r.state=="stopped" or r.state=="failed" then
                if not consent or consent.token~=r.token or not consent.auto then return end
                pause(false)
                cover()
                if r.state=="failed" then
                        stopWatching(true)
                        auto.failed=true
                        message("Map access paused. Try ddmap refresh.")
                else
                        message("Map delivery is paused. You can keep playing.")
                end
                return
        end
        local token=DD_GUI.MapStorage.token
        if consent and consent.starter then
                if r.state=="saving" and r.school==consent.starter then return end
                if r.state=="offer" then
                        if not token(r.token) or not token(r.world) or not token(r.character) then return end
                elseif r.state~="saving" and r.state~="off" and r.state~="manual" and
                       r.state~="restricted" and r.state~="hidden" then return end
                -- Keep watching this connection for the first permanent offer.
                pause(false)
                cover()
        end
        if consent then return end
        auto.replied=true
        if r.state=="saving" and type(r.school)=="string" and not auto.waiting then
                cancelClock()
                cover()
                if r.school~=DD_GUI.school_digest then
                        message("The school drawing has changed. Check for a DD-GUI update.")
                        return
                end
                if DD_GUI.MapSession and DD_GUI.MapSession.blocked then return end
                auto.converted=true
                openSession({auto=true,starter=r.school,temporary=true,mode="school",session=auto.probe})
                return
        end
        if r.state=="started" then
                if not auto.waiting or r.token~=auto.waiting.token then return end
                local id=auto.waiting
                auto.waiting=nil
                auto.converted=true
                auto.enable=nil
                openSession(id)
                timeout()
                return
        end
        if r.state=="offer" then
                if not token(r.token) or not token(r.world) or not token(r.character) or
                   (auto.waiting and auto.waiting.token==r.token) then return end
                cover()
                if DD_GUI.MapSession and DD_GUI.MapSession.blocked then
                        stopWatching(true)
                        auto.failed=true
                        message("Resolve the paused save with ddmap retry, then use ddmap on.")
                        return
                end
                local id={auto=true,token=r.token,world=r.world,character=r.character,enable=auto.enable}
                local ok,off=pcall(DD_GUI.MapStorage.disabled,id)
                if ok and off and not id.enable then
                        auto.off=true
                        stopWatching(true)
                        message("Your map is off. Use ddmap on to open it.")
                        return
                end
                auto.waiting=id
                sendGMCP('Core.Supports.Add ["DDMap 1","DDMap.Pilot 1","DDMap.Delta 1","DDMap.Access 1"]')
                sendGMCP('DDMap.Auto "accept:'..id.token..'"')
                timeout()
                return
        end
        local reasons={
                manual="Automatic maps are off. Pilot testers can use ddmap pilot on.",
                off="Map delivery is paused. You can keep playing.",
                restricted="Automatic maps aren't enabled for this character.",
                saving="Your character map will open after your first save.",
                hidden="Waiting for a visible room.",
                expired="The map offer expired. Use ddmap on to try again."
        }
        if not reasons[r.state] then return end
        cancelClock()
        auto.waiting=nil
        local fallback=r.state=="manual" or r.state=="off" or r.state=="restricted"
        message(reasons[r.state],r.state=="hidden" or (fallback and not auto.enable and not auto.converted))
        if fallback then legacy() else cover() end
end)

function pilot.unload()
        stopWatching(true)
        pause(consent or request)
        for _,id in ipairs(handlers) do pcall(killAnonymousEventHandler,id) end
        handlers = {}
end

local function waitFor(kind,seconds)
        request = kind
        if pilot.timeout then killTimer(pilot.timeout) end
        pilot.timeout = tempTimer(seconds,function()
                pilot.timeout = nil
                if request ~= kind then return end
                cancel()
                if kind=="confirm" then unsubscribe() end
                say("No current pilot offer. Your saved maps haven't changed.")
        end)
end

function pilot.command(action)
        if consent and consent.auto then
                if action=="off" then pilot.control("off") else pilot.control("status") end
                return
        end
        if action=="on" or action=="off" then stopWatching(true) end
        if action=="off" then
                pause(true)
                return
        end
        if action=="confirm" then
                if not offer or request~="offer" then
                        say("Use ddmap pilot on first.")
                        return
                end
                waitFor("confirm",10)
                sendGMCP('Core.Supports.Add ["DDMap 1","DDMap.Delta 1","DDMap.Access 1"]')
                sendGMCP('DDMap.Pilot "'..offer.token..'"')
                return
        end
        if action~="on" and action~="status" then
                say("Use ddmap pilot status, on, confirm or off.")
                return
        end
        if consent and action=="on" then say("The pilot is on for this login.") return end
        if request then say("A pilot request is pending. Use ddmap pilot off to cancel.") return end
        if action=="on" and DD_GUI.MapSession and DD_GUI.MapSession.blocked then
                say("Resolve the paused map first. Use ddmap retry after fixing the problem.")
                return
        end
        waitFor(action,8)
        sendGMCP('Core.Supports.Add ["DDMap.Pilot 1","DDMap.Access 1"]')
        sendGMCP('DDMap.Pilot "'..action..'"')
end

watch("gmcp.DDMap.Pilot",function()
        local r = gmcp.DDMap and gmcp.DDMap.Pilot
        if type(r)~="table" then return end
        if r.state=="stopped" then
                if consent and consent.auto then return end
                local running = consent or request=="confirm"
                pause(false)
                if running then sendGMCP('Core.Supports.Remove ["DDMap.Delta","DDMap","DDMap.Pilot","DDMap.Access"]') end
        elseif r.state=="refresh" and consent then
                DD_GUI.MapSession.refreshPilot()
        elseif r.state=="denied" and request then
                pause(true)
                say("DD4 hasn't enabled this character for the pilot here.")
        elseif request=="status" and (r.state=="eligible" or r.state=="active") then
                cancel()
                say("DD4 pilot "..r.state..". Rendering "..(consent and "on." or "off."))
        elseif request=="on" and r.state=="offer" then
                local token = DD_GUI.MapStorage.token
                if not token(r.world) or not token(r.character) or not token(r.token) then return end
                offer = {world=r.world,character=r.character,token=r.token}
                waitFor("offer",55)
                say("Your new map starts with Mud School and places DD4 remembers you exploring. Walk other paths again. Your old shortcuts, notes and Avoid choices won't be imported. Use ddmap pilot confirm to switch for this login or ddmap pilot off to cancel.")
        elseif request=="confirm" and offer and r.state=="started" then
                openSession(offer)
        end
end)

watch("sysConnectionEvent",reset)
watch("sysDisconnectionEvent",reset)
watch("sysExitEvent",reset)
watch("sysProtocolDisabled",function(_,protocol)
        if tostring(protocol):lower()=="gmcp" then reset() end
end)
watch("sysProtocolEnabled",function(_,protocol)
        if tostring(protocol):lower()=="gmcp" then begin() end
end)
watch("gmcp.Room.Info",function()
        if disposable or request or consent or auto.off then return end
        if not auto.room then
                auto.room=true
                if not auto.replied then
                        if auto.probe then timeout() else begin() end
                        -- A legacy server never replies to DDMap.Auto.
                        if not auto.replied and auto.probe then
                                local probe=auto.probe
                                tempTimer(2,function()
                                        if DD_GUI.MapPilot==pilot and auto.probe==probe and not auto.replied then
                                                legacy()
                                        end
                                end)
                        end
                end
        end
end)
if not disposable and gmcp and gmcp.Room and gmcp.Room.Info and getConnectionInfo then
        local _,_,connected=getConnectionInfo()
        if connected then
                auto.room=true
                tempTimer(0,function() if DD_GUI.MapPilot==pilot then begin() end end)
        end
end
