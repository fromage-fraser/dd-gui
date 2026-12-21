-- Run in a fresh disposable Mudlet profile with the ordinary login path.
local source=...
if not source or not getMudletHomeDir then return "SKIP native Mudlet test" end
local home=getMudletHomeDir():gsub("\\","/")
assert(home==os.getenv("DD4_MAP_TEST_HOME") and home:match("/profiles/DD4%-G01%-"))
local sent={}
sendGMCP=function(m) sent[#sent+1]=m end
send=function() error("Unexpected movement") end
expandAlias=function() end
gmcp={Room={},DDMap={},Char={}}
for _,n in ipairs({"folder","MapStorage","MapReceiver","MapLandmarks","MapDrawing","MapSession",
                   "CompassExits","MapTravel","GMCPMapper","MudSchool","InitialiseMapper"}) do
        dofile(source.."src/scripts/DD/"..n..".lua")
        if n=="folder" then DD_GUI.map_trial=false DD_GUI.map_on_hold=true end
end
DD_GUI.package_path=source.."src/resources"
DD_GUI.cancel_generic_mapper_cleanup()
assert(not initialise_mapper() and not save_dd_mapper())
load_dd_mapper()
local pilot=DD_GUI.MapPilot
local function login()
        raiseEvent("sysConnectionEvent")
        raiseEvent("sysProtocolEnabled","GMCP")
        return assert(sent[#sent]:match('^DDMap.Auto "watch:(%x+)"$'))
end
local world,player,ticket=("a"):rep(32),("b"):rep(32),("c"):rep(32)
local function reply(probe,state)
        gmcp.DDMap.Auto={probe=probe,state=state,recording=true,world=world,character=player,token=ticket}
        raiseEvent("gmcp.DDMap.Auto")
end
local function ready(id,t)
        gmcp.DDMap.Ready={version=1,mode="player",temporary=false,access=1,withdrawn=32,
                         session=id:rep(32),world=world,character=player,ticket=t}
        raiseEvent("gmcp.DDMap.Ready")
end
local a=login()
assert(pilot.control("off"))
reply(a,"offer")
reply(a,"started")
assert(DD_GUI.map_on_hold and not DD_GUI.MapSession)
local b=login()
assert(a~=b)
local n=#sent
reply(a,"offer")
reply(b,"saving")
gmcp.DDMap.Pilot={state="offer",token=ticket,world=world,character=player}
raiseEvent("gmcp.DDMap.Pilot")
assert(n==#sent and not DD_GUI.MapSession)
reply(b,"offer")
assert(sent[#sent]=='DDMap.Auto "accept:'..ticket..'"')
n=#sent
reply(b,"offer")
assert(#sent==n)
reply(b,"started")
local s=DD_GUI.MapSession
ready("1",a)
assert(not s.active and not s.slot)
ready("2",ticket)
assert(s.active and not s.located and s.view.holdAccess and not DD_GUI.mapper_loaded)
local slot=s.slot.path
ready("2",ticket)
assert(s.slot.path==slot)
gmcp.Room.Info={vnum=3700,visibility="visible",map={area="school",mode="managed",generation=1,session=("1"):rep(32)}}
raiseEvent("gmcp.Room.Info")
assert(not s.located and not DD_GUI.mapper_loaded)
assert(s.command("refresh") and sent[#sent]=="DDMap.Hello {}")
assert(pilot.control("off"))
assert(not s.active and not s.slot and DD_GUI.map_on_hold)
local c=login()
reply(c,"offer")
assert(not DD_GUI.map_trial and sent[#sent]=='Core.Supports.Remove ["DDMap.Auto"]')
assert(pilot.control("on"))
local d=assert(sent[#sent]:match('^DDMap.Auto "watch:(%x+)"$'))
reply(d,"offer")
reply(d,"started")
ready("3",ticket)
s=DD_GUI.MapSession
assert(s.active and s.slot.path==slot and not DD_GUI.MapStorage.disabled({world=world,character=player}))
local save=DD_GUI.MapStorage.save
DD_GUI.MapStorage.save=function() error("injected save failure") end
reply(d,"stopped")
assert(DD_GUI.map_on_hold and s.blocked and s.slot and not save_dd_mapper())
DD_GUI.MapStorage.save=save
s.retry()
assert(not s.blocked and not s.slot)
raiseEvent("sysDisconnectionEvent")
ready("4",ticket)
assert(not s.active and not save_dd_mapper())
return "PASS automatic login, manual offer, stale and duplicate replies, location binding, off, retry and failed save"
