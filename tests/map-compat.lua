-- Use only a fresh disposable DD4-G01 profile, as described in the guidebook.
local source = ...
if not source or not getMudletHomeDir then return "SKIP native Mudlet test" end
local home = getMudletHomeDir():gsub("\\","/")
assert(home==os.getenv("DD4_MAP_TEST_HOME") and home:match("/profiles/DD4%-G01%-"))
local sent={}
sendGMCP=function(m) sent[#sent+1]=m end
send=function() error("Unexpected travel command") end
expandAlias=function() end
gmcp={Room={},DDMap={},Char={}}
for _,n in ipairs({"folder","MapStorage","MapReceiver","MapLandmarks","MapDrawing","MapSession",
        "CompassExits","MapTravel","GMCPMapper","MudSchool","InitialiseMapper"}) do
        dofile(source.."src/scripts/DD/"..n..".lua")
end
DD_GUI.package_path=source.."src/resources"
DD_GUI.cancel_generic_mapper_cleanup()
local session=DD_GUI.MapSession
assert(initialise_mapper())
load_dd_mapper()
local function room(n,visible)
        gmcp.Room.Info={vnum=n,name="Old room",area="Midgaard",area_id=3001,sector=0,
                arrival={kind="login"},exits={},exit_details={},visibility=visible}
        raiseEvent("gmcp.Room.Info")
end
local function ready(id,temp)
        gmcp.DDMap.Ready={version=1,world=("a"):rep(32),character=id:rep(32),
                session=id:rep(32),temporary=temp,mode="player"}
        raiseEvent("gmcp.DDMap.Ready")
end
room(0)
assert(not session.legacy and not session.slot)
room(3005)
assert(session.legacy and not session.slot and roomExists(3005))
assert(save_dd_mapper())
local function legacy()
        local f=assert(io.open(home.."/dragons_domain_mapper.dat","rb"))
        local data=f:read("*a")
        f:close()
        return data
end
local before=legacy()
raiseEvent("sysDisconnectionEvent")
raiseEvent("sysConnectionEvent")
room(3054,"visible")
assert(not session.legacy and not session.slot)
ready("b",true)
assert(session.active and session.located and not session.slot.path)
gmcp.DDMap.Reset={session=("b"):rep(32)}
raiseEvent("gmcp.DDMap.Reset")
local count=#sent
ready("c",false)
assert(#sent==count+1 and sent[#sent]=='Core.Supports.Add ["Room 1"]')
assert(session.active and not session.located and not roomExists(3005))
room(3054,"visible")
assert(session.located and session.slot.path)
raiseEvent("sysDisconnectionEvent")
raiseEvent("sysConnectionEvent")
room(3005)
assert(not session.legacy and not session.active and not session.slot)
assert(not save_dd_mapper() and before==legacy())
return "PASS old mapper, delayed Ready, first-save refresh and protected downgrade"
