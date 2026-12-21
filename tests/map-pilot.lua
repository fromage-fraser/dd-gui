-- Run once per empty portable test profile. Make the normal GUI path
-- handle the handshake, without using a real server or player map.
local source,scenario = ...
if not source or not getMudletHomeDir then return "SKIP native Mudlet test" end
local home = getMudletHomeDir():gsub("\\","/")
assert(home==os.getenv("DD4_MAP_TEST_HOME") and home:match("/profiles/DD4%-G01%-"))
local sent = {}
sendGMCP=function(m) sent[#sent+1]=m end
send=function() error("Unexpected movement") end
expandAlias=function() end
gmcp={Room={},DDMap={},Char={}}
for _,n in ipairs({"folder","MapStorage","MapReceiver","MapLandmarks","MapDrawing","MapSession",
        "CompassExits","MapTravel","GMCPMapper","MudSchool","InitialiseMapper"}) do
        dofile(source.."src/scripts/DD/"..n..".lua")
        if n=="folder" then DD_GUI.map_trial = false end
end
DD_GUI.package_path=source.."src/resources"
DD_GUI.cancel_generic_mapper_cleanup()
assert(initialise_mapper())
load_dd_mapper()
local pilot=DD_GUI.MapPilot
local function command(action)
        matches={"ddmap pilot "..action,"pilot "..action}
        dofile(source.."src/aliases/DD/mapper/ddmap.lua")
end
local world,player,token=("a"):rep(32),("b"):rep(32),("c"):rep(32)
local function response(state)
        gmcp.DDMap.Pilot={state=state,world=world,character=player,token=token}
        raiseEvent("gmcp.DDMap.Pilot")
end
local function ready(id,mask,who)
        gmcp.DDMap.Ready={version=1,world=world,character=who or player,
                session=id:rep(32),temporary=false,mode="player",withdrawn=mask,access=mask==32 and 1 or nil}
        raiseEvent("gmcp.DDMap.Ready")
end
local function start()
        command("on")
        response("offer")
        command("confirm")
        assert(sent[#sent]=='DDMap.Pilot "'..token..'"')
        response("started")
        assert(DD_GUI.map_trial)
end
if scenario=="access" then
        return assert(loadfile(source.."tests/map-access.lua"))(start,response,ready,sent)
end
command("status")
response("eligible")
ready("0",0)
assert(not DD_GUI.MapSession and DD_GUI.MapStorage.legacyAllowed())
command("on")
response("denied")
command("confirm")
assert(not DD_GUI.MapSession and DD_GUI.MapStorage.legacyAllowed())
command("on")
response("offer")
raiseEvent("sysDisconnectionEvent")
raiseEvent("sysConnectionEvent")
command("confirm")
response("started")
assert(not DD_GUI.MapSession and DD_GUI.MapStorage.legacyAllowed())
start()
ready("1",0,("d"):rep(32))
assert(not DD_GUI.MapSession.active and DD_GUI.MapStorage.legacyAllowed())
start()
ready("2",0)
local s=DD_GUI.MapSession
assert(s.active and s.slot.path)
local drawing={rooms={
        [3054]={"r",3054,1,0,0,0,0,"Healer",0,""},
        [3001]={"r",3001,1,0,-1,0,0,"Temple",0,""}},
        edges={["3054s"]={"e",3054,"s",3001,1,"",0,0}},pending={},revision="1",layout="2"}
s.view:commit("midgaard",drawing)
assert(roomExists(3054) and roomExists(3001))
setRoomUserData(3001,"personal.note","meet here")
setRoomUserData(3001,"dd_gui.avoid","1")
local stops=0
local stop=DD_GUI.travel.stop
DD_GUI.travel.stop=function(self,...) stops=stops+1 return stop(self,...) end
response("refresh")
assert(stops>0 and not s.active)
ready("3",2)
assert(s.active and not roomExists(3054) and not roomExists(3001) and roomExists(3700))
assert(not pcall(s.view.commit,s.view,"midgaard",drawing))
command("off")
assert(not DD_GUI.map_trial and DD_GUI.map_on_hold and not s.slot)
start()
ready("4",0)
s=DD_GUI.MapSession
assert(s.active and not roomExists(3001))
s.view:commit("midgaard",drawing)
assert(getRoomUserData(3001,"personal.note")=="meet here" and getRoomUserData(3001,"dd_gui.avoid")=="1")
local path=s.slot.file
local save=DD_GUI.MapStorage.save
DD_GUI.MapStorage.save=function() error("Injected checkpoint failure") end
response("stopped")
assert(not s.active and s.blocked and s.slot.file==path and roomExists(3001))
assert(DD_GUI.map_on_hold and not save_dd_mapper())
DD_GUI.MapStorage.save=save
s.retry()
assert(not s.blocked and not s.slot)
start()
ready("5",2)
assert(not roomExists(3001))
raiseEvent("sysDisconnectionEvent")
assert(not DD_GUI.map_trial and DD_GUI.map_on_hold)
ready("6",0)
assert(not DD_GUI.MapSession.active and not save_dd_mapper())
return "PASS status, denial, stale offer, owner check, travel stop, withdrawal, notes, Avoid and checkpoint retry"
