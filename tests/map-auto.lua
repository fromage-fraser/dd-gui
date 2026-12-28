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
-- A new character gets the public drawing without opening a player slot.
local school=login()
local oldMapper,shown=DD_GUI.Mapper,false
DD_GUI.Mapper={hide=function() shown=false end, show=function() shown=true end}
local function hint(digest)
        gmcp.DDMap.Auto={probe=school,state="saving",recording=true,token="",school=digest}
        raiseEvent("gmcp.DDMap.Auto")
end
local function visit(n)
        gmcp.Room.Info={vnum=tostring(n),visibility="visible",area="Mud School",area_id="3700",
                sector="0",name="School",tags={},exits={d=tostring(n+1)},
                exit_details={d={state="open",to=n+1,cost=2}},arrival={kind="login"}}
        raiseEvent("gmcp.Room.Info")
end
local digest=assert(DD_GUI.school_digest)
visit(3700)
hint(("0"):rep(64))
assert(DD_GUI.map_on_hold and not DD_GUI.MapSession)
hint(digest)
local first=assert(DD_GUI.MapSession)
assert(not first.located and not DD_GUI.mapper_loaded and not shown)
visit(3727)
assert(not first.active and not shown)
visit(3700)
assert(shown and first.active and first.located and DD_GUI.mapper_loaded,first.blocked)
assert(not first.receiver and not first.slot.path and table.size(getRooms())==37)
assert(first.command("refresh") and sent[#sent]=='Core.Supports.Add ["Room 1"]')
ready("4",ticket)
assert(first.active and not first.slot.path)
assert(tonumber(map.room_info.vnum)==3700 and getPath(3700,3726) and first.view:canWalk(3700,"d",3701))
hint(digest)
visit(3701)
assert(DD_GUI.MapSession==first and tonumber(map.room_info.vnum)==3701)
gmcp.Room.Visibility={visible=false}
raiseEvent("gmcp.Room.Visibility")
assert(not DD_GUI.mapper_loaded and not first.active)
visit(3701)
assert(first.active and first.located and DD_GUI.mapper_loaded)
visit(3001)
assert(not shown and not DD_GUI.mapper_loaded and not roomExists(3001))
hint(nil)
assert(DD_GUI.map_on_hold and not first.slot)
hint(digest)
visit(3700)
assert(DD_GUI.mapper_loaded)
assert(pilot.control("off"))
hint(digest)
assert(not DD_GUI.mapper_loaded and DD_GUI.map_on_hold)
school=login()
hint(digest)
visit(3700)
assert(DD_GUI.mapper_loaded)
-- The first save replaces the temporary drawing even without a move.
reply(school,"offer")
assert(sent[#sent]=='DDMap.Auto "accept:'..ticket..'"' and not DD_GUI.mapper_loaded)
reply(school,"started")
ready("5",ticket)
assert(DD_GUI.MapSession.active and DD_GUI.MapSession.slot.path and not DD_GUI.MapSession.located)
raiseEvent("sysDisconnectionEvent")
assert(not DD_GUI.MapSession.active)
DD_GUI.Mapper=oldMapper
local a=login()
assert(pilot.control("off"))
reply(a,"offer")
reply(a,"started")
assert(DD_GUI.map_on_hold and not DD_GUI.MapSession.active)
local b=login()
assert(a~=b)
local n=#sent
reply(a,"offer")
reply(b,"saving")
gmcp.DDMap.Pilot={state="offer",token=ticket,world=world,character=player}
raiseEvent("gmcp.DDMap.Pilot")
assert(n==#sent and not DD_GUI.MapSession.active)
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
return "PASS level-one school, handover, automatic login, manual offer, stale and duplicate replies, location binding, off, retry and failed save"
