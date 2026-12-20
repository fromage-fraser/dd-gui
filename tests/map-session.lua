-- Native Mudlet integration test. Use only the disposable launcher described
-- in the developer guide. The second run reopens the first run's checkpoint.
local source = ...
if not source or not getMudletHomeDir then
 print("SKIP character map test. Run in a disposable Mudlet profile.")
 return
end
local scripts=source.."src/scripts/DD/"
local home=getMudletHomeDir():gsub("\\","/")
assert(home==os.getenv("DD4_MAP_TEST_HOME"))
local lfs=require "lfs"
assert(home:match("/profiles/DD4%-G01%-[%w_-]+$"))
local sent, commands = {}, {}
sendGMCP=function(data) table.insert(sent,data) end
send=function(data) table.insert(commands,data) end
expandAlias=function() end
local function boot()
 for _,name in ipairs({"folder","MapStorage","MapSession","CompassExits","MapTravel","GMCPMapper","MudSchool","InitialiseMapper"}) do
   dofile(scripts..name..".lua")
 end
 assert(DD_GUI.map_trial)
 DD_GUI.package_path=source.."src/resources"
 DD_GUI.cancel_generic_mapper_cleanup()
 assert(initialise_mapper(),DD_GUI.MapSession.blocked)
 load_dd_mapper()
 return DD_GUI.MapSession
end
local function event(kind,key,val)
 gmcp[kind]=gmcp[kind] or {}
 gmcp[kind][key]=val
 raiseEvent("gmcp."..kind.."."..key)
end
local function room(n)
 event("Room","Info",{vnum=n,visibility="visible",area="Midgaard",area_id=3001,sector=0,name="Synthetic room "..n,exits={},exit_details={},arrival={kind="login"}})
end
local function ready(world,owner,id,mode,temp)
 event("DDMap","Ready",{version=1,world=world:rep(32),character=owner:rep(32),session=id:rep(32),mode=mode or "player",temporary=temp or false})
end
local function reset(id)
 event("DDMap","Reset",{session=id:rep(32)})
end
gmcp={Room={},Char={}}

local function bytes(path)
 local f=assert(io.open(path,"rb"))
 local data=assert(f:read("*a"))
 assert(f:close())
 return data
end
local function put(path,data)
 local f=assert(io.open(path,"wb"))
 assert(f:write(data))
 assert(f:close())
end

local note="personal.note"
local function checkA(s)
 assert(s.active and roomExists(3001) and not roomExists(3005))
 assert(getRoomUserData(3001,note)=="A")
 assert(s.slot.personal["3001"].text=="A")
 assert(s.slot.areas["midgaard"].revision=="18446744073709551612")
end

local legacy=home.."/dragons_domain_mapper.dat"
local autosave=home.."/map/autosave.dat"
local marker=home.."/completed-g01"
if lfs.attributes(marker) then
 -- Mudlet can load its own autosave before the package starts.
 local resident = table.size(getRooms())
 local s=boot()
 assert(not s.active and not dd_mapper_save_path() and table.size(getRooms())==resident)
 room(3001)
 ready("a","b","1")
 checkA(s)
 assert(not roomExists(8001) and not roomExists(8003))
 s.shutdown()
 assert(not next(getRooms()))
 return "Cold reopen passed"
end
assert(not lfs.attributes(home.."/DD4Maps") and not lfs.attributes(legacy))
assert(not lfs.attributes(autosave))
assert(loadMap(source.."src/resources/maps/mud_school.dat"))
assert(saveMap(legacy))
assert(addRoom(8001) and addRoom(8002))
assert(setRoomUserData(8001,note,"unassigned"))
if not lfs.attributes(home.."/map") then assert(lfs.mkdir(home.."/map")) end
assert(saveMap(autosave))
local first,second=bytes(legacy),bytes(autosave)
assert(addRoom(8003))
assert(openMapWidget())
local s=boot()
assert(roomExists(8003) and not dd_mapper_save_path() and not save_dd_mapper())
assert(not s.residentBackup and not lfs.attributes(home.."/DD4Maps"))
assert(bytes(legacy)==first and bytes(autosave)==second)
assert(not DD_GUI.quarantine_legacy_mapper_autosave())
assert(not DD_GUI.mapper_make_room() and not map.speedwalk(3701))
raiseEvent("sysProtocolDisabled","GMCP")
ready("a","b","1")
assert(not s.active)
raiseEvent("sysProtocolEnabled","GMCP")
assert(sent[#sent]=='Core.Supports.Add ["DDMap 1"]')
ready("x","b","1")
ready("a","b","1","test",false)
assert(not s.active and roomExists(8003) and not s.residentBackup)
gmcp.Char.Base={name="Example"}
room(3002)
room(3001)
assert(not roomExists(3001))
ready("a","b","1")
assert(s.active and s.located and roomExists(3001) and not roomExists(3002),s.blocked)
assert(not roomExists(8001) and not roomExists(8003) and s.residentBackup)
assert(setRoomUserData(3001,note,"A"))
s.slot.personal["3001"]={text="A"}
s.slot.areas.midgaard={revision="18446744073709551612"}
assert(save_dd_mapper(),s.blocked)
local fileA=dd_mapper_save_path()
assert(fileA and not pcall(DD_GUI.MapStorage.open,{world=("a"):rep(32),character=("b"):rep(32)}))
local epoch=s.epoch
ready("a","b","1")
assert(s.epoch==epoch)
local sentBefore=#sent
event("DDMap","Begin",{session=("1"):rep(32),id=("e"):rep(32)})
assert(#sent==sentBefore+1 and sent[#sent]:find("DDMap.Cancel ",1,true)==1)

-- Hold actual speedwalk timers until the next character is in the room.
assert(addRoom(3003))
local info=gmcp.Room.Info
info.exits={u="3003"}
info.exit_details={u={state="locked",to=3003}}
event("Room","Info",info)
assert(setExit(3001,3003,"up"))
local timer,queued=tempTimer,{}
tempTimer=function(_,fn) queued[#queued+1]=fn return -1 end
assert(map.speedwalk(3003))
tempTimer=timer
assert(#queued>=2 and DD_GUI.MapperState.route)
assert(#commands==1 and commands[1]=="unlock up")
local state=DD_GUI.MapperState
state.pending_area_reset={area_id=123}
state.quest_marker=3001
state.auto_fit_jobs.fake=true
DD_GUI.exit_status_by_room[3001]={u=3}
DD_GUI.exit_status_meta_by_room[3001]={source="gmcp"}
DD_GUI.exit_status_text_by_room[3001]={u=3}
ready("a","c","2")
assert(s.active and not s.located and not roomExists(3001) and not roomExists(3003),s.blocked)
assert(not state.route and not state.pending_area_reset and not state.quest_marker and not state.auto_fit_jobs.fake)
assert(not DD_GUI.pending_exit_move and not next(DD_GUI.exit_status_by_room))
assert(not next(DD_GUI.exit_status_meta_by_room) and not next(DD_GUI.exit_status_text_by_room))
room(3001)
assert((getRoomUserData(3001,note) or '')=='' and not next(s.slot.personal) and not next(s.slot.areas))
assert(setRoomUserData(3001,note,"B"))
for _,callback in ipairs(queued) do callback() end
assert(#commands==1 and commands[1]=="unlock up" and not DD_GUI.travel.pending)
room(3005)
event("DDMap","Begin",{session=("1"):rep(32),id=("f"):rep(32)})
event("DDMap","Page",{session=("1"):rep(32),data="stale"})
reset("1")
ready("a","b","1")
assert(#sent==sentBefore+1 and s.active and roomExists(3005))
assert(getRoomUserData(3001,note)=="B")
ready("d","b","3")
assert(s.active and not roomExists(3001) and not roomExists(3005))
room(3001)
assert(setRoomUserData(3001,note,"world two"))
gmcp.Char.Base.name="Renamed"
ready("a","b","4")
checkA(s)
event("Room","Visibility",{visible=false})
assert(not s.active and not next(getRooms()))
ready("a","b","5","test",true)
assert(s.active and not dd_mapper_save_path() and not roomExists(3001))
room(3010)
assert(save_dd_mapper() and not dd_mapper_save_path())
ready("a","b","6","player",true)
assert(not roomExists(3010))
room(3011)
reset("6")
room(3001)
ready("a","b","7")
assert(not roomExists(3011))
checkA(s)
local residentBackup=s.residentBackup
local old=s
s=boot()
assert(not s.active and not old.active and not next(getRooms()))
assert(sent[#sent]=="DDMap.Hello {}")
ready("a","b","7")
assert(not s.active)
ready("a","b","8")
checkA(s)
assert(not s.located and not DD_GUI.mapper_make_room())
room(3001)

-- Fail an outgoing save, then the replacement save. Keep all unsaved edits
-- and the original writer lock until retry succeeds.
local save=saveMap
local original=bytes(fileA)
assert(addRoom(3012))
saveMap=function() return false,"disk full" end
ready("a","c","9")
assert(s.blocked and not s.active and roomExists(3012) and bytes(fileA)==original)
local held=s.slot.path
saveMap=function(path) put(path,"") return true end
assert(not s.retry() and s.blocked and roomExists(3012))
saveMap=save
local open=io.open
io.open=function(path,mode)
 if path:match("/personal.json$") and mode=="wb" then return nil,"read-only" end
 return open(path,mode)
end
assert(not s.retry() and s.blocked and roomExists(3012))
io.open=open
assert(s.retry(),s.blocked)
assert(roomExists(3005) and not roomExists(3012) and getRoomUserData(3001,note)=="B")
assert(lfs.mkdir(held.."/00009999"))
ready("a","b","a")
assert(roomExists(3012))
checkA(s)
assert(save_dd_mapper())
local previous=dd_mapper_save_path():match("/(%d+)/native.dat$")
reset("a")
local last=held.."/"..("%08d"):format(tonumber(previous)+1)
local manifest=last.."/manifest.json"
local good=bytes(manifest)
local bad=yajl.to_value(good)
bad.owner="wrong"
put(manifest,yajl.to_string(bad))
ready("a","b","b")
assert(s.blocked and not s.active and not next(getRooms()))
put(manifest,good)
local load=loadMap
loadMap=function(path)
 assert(load(path))
 assert(setMapUserData("dd_gui.map_owner","different"))
 return true
end
assert(not s.retry() and s.blocked and not next(getRooms()))
loadMap=function() return false,"bad map" end
assert(not s.retry() and s.blocked)
loadMap=load
put(last.."/areas.json","corrupt")
assert(not s.retry() and s.blocked)
assert(not s.retry("00009999") and s.blocked)
assert(s.retry(previous),s.blocked)
checkA(s)
assert(save_dd_mapper())
assert(bytes(fileA)==original and bytes(legacy)==first and bytes(autosave)==second)
raiseEvent("sysDisconnectionEvent")
assert(not s.active and not next(getRooms()))
assert(loadMap(s.residentBackup or residentBackup))
assert(table.size(getRooms())==40 and roomExists(8003) and getRoomUserData(8001,note)=="unassigned")
assert(deleteMap())
put(marker,"passed")
return "Isolation, movement, reload and recovery passed"
