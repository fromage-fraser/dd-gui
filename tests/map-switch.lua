-- Run once in a fresh disposable Mudlet profile. See the developer guide.
local source = ...
if not getMudletHomeDir then return end
assert(source)
local scripts=source.."src/scripts/DD/"
local home=getMudletHomeDir():gsub("\\","/")
assert(home==os.getenv("DD4_MAP_TEST_HOME") and home:match("/profiles/DD4%-G01%-"))
local lfs=require "lfs"
local sent, commands = {}, {}
sendGMCP=function(data) table.insert(sent,data) end
send=function(data) table.insert(commands,data) end
expandAlias=function() end
local function boot()
 for _,name in ipairs({"folder","MapStorage","MapReceiver","MapLandmarks","MapDrawing","MapSession","CompassExits","MapTravel","GMCPMapper","MudSchool","InitialiseMapper"}) do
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

local legacy=home.."/dragons_domain_mapper.dat"
assert(not lfs.attributes(legacy) and not lfs.attributes(home.."/DD4Maps"))
assert(loadMap(source.."src/resources/maps/mud_school.dat"))
assert(addRoom(8001) and saveMap(legacy))
local s=boot()
local base=home.."/DD4Maps/v2"
local dir=base.."/00000001"
local owner=("a"):rep(32).."/"..("b"):rep(32)
local function exists(path) return lfs.attributes(path,"mode")~=nil end
local function contents(path)
 local f=assert(io.open(path,"rb"))
 local result=f:read("*a")
 f:close()
 return result
end
local function incompatible()
 event("DDMap","Ready",{version=2,world=("a"):rep(32),character=("b"):rep(32),
     session=("a"):rep(32),mode="player",temporary=false})
 assert(not s.active and not save_dd_mapper() and not map.speedwalk(3701))
end
local function active()
 assert(s.active and s.guard() and s.slot.path==dir,s.blocked)
 assert(getMapUserData("dd_gui.map_owner")==owner and not roomExists(8001))
 assert(exists(dir..".done") and not exists(dir..".start"))
end

assert(not exists(base) and roomExists(8001))
incompatible()
assert(roomExists(8001) and not exists(base))
-- Fail the native reopen after all bytes have reached the disk.
local native=loadMap
loadMap=function(path)
 if path:find("/v2/",1,true) and path:match("/native%.dat$") then return false end
 return native(path)
end
ready("a","b","1")
loadMap=native
assert(s.blocked and roomExists(8001) and not exists(dir..".done"))
assert(not exists(dir.."/00000001.ok") and exists(dir.."/00000001/pending"))
assert(s.retry(),s.blocked)
active()
assert(s.slot.generation=="00000002" and not exists(home.."/DD4Maps/unsaved/00000002"))
assert(setRoomUserData(3700,"my_note","new"))
assert(setRoomUserData(3701,"dd_gui.avoid","1"))
room(3001)
assert(s.save())
local old=s.slot.file
local bytes=contents(old)
assert(s.save())
local latest=s.slot.file
local newer=contents(latest)

-- An older save from this same character must not replace the current one.
assert(loadMap(old))
assert(not map.speedwalk(3701) and s.blocked and not s.active)
assert(contents(old)==bytes and contents(latest)==newer)
assert(s.retry(),s.blocked)
active()
assert(getRoomUserData(3700,"my_note")=="new" and getRoomUserData(3701,"dd_gui.avoid")=="1")
-- Reopening even the latest checkpoint must invalidate unsaved state.
assert(loadMap(latest))
assert(not s.save() and s.blocked)
assert(s.retry(),s.blocked)
active()
-- Change the map between an unlock and the next route step.
assert(addRoom(3003))
local info=gmcp.Room.Info
info.exit_details={u={state="locked",to=3003}}
info.exits={u="3003"}
event("Room","Info",info)
assert(setExit(3001,3003,"up"))
assert(setRoomUserData(3003,"dd_gui.map.local","1"))
assert(map.speedwalk(3003) and commands[1]=="unlock up")
assert(loadMap(legacy))
info.exit_details.u.state="open"
event("Room","Info",info)
assert(not s.active and s.blocked and not DD_GUI.MapperState.route and #commands==1)
assert(not s.save() and contents(latest)==newer)
assert(s.retry(),s.blocked)
active()
assert(not roomExists(8001) and roomExists(3001))
local activeSlot=s.slot
reset("1")
incompatible()
assert(not roomExists(8001))

-- Losing just the latest committed manifest must not roll back silently.
local missing=dir.."/"..activeSlot.generation.."/manifest.json"
assert(os.rename(missing,missing..".lost"))
ready("a","b","2")
assert(s.blocked and not s.active)
assert(os.rename(missing..".lost",missing))
assert(s.retry(),s.blocked)
active()
reset("2")

-- Even an empty slot still belongs to this character.
assert(os.rename(dir,dir..".held"))
ready("a","b","3")
assert(s.blocked and not exists(dir))
assert(lfs.mkdir(dir) and lfs.mkdir(dir.."/u"))
assert(not s.retry() and not exists(dir.."/00000001"))
assert(os.rename(dir,dir..".empty"))
assert(os.rename(dir..".held",dir))
assert(s.retry(),s.blocked)
active()
assert(getRoomUserData(3700,"my_note")=="new" and getRoomUserData(3701,"dd_gui.avoid")=="1")
local function testRecord(n)
 return {data={area="fixture",rooms={},links={},layout="1",revision=tostring(n)},edits={}}
end
local store=DD_GUI.MapStorage
assert(s.save())
store.stage(s.slot,testRecord(1))()
store.stage(s.slot,{ignored=true})
store.stage(s.slot,testRecord(3))()
local function play()
 local copy={path=dir,owner=owner,areas={}}
 local sequence={}
 store.replay(copy,nil,function(record) sequence[#sequence+1]=record.data.revision end)
 return table.concat(sequence,",")
end
assert(play()=="1,3")
local update=dir.."/u/00000001/manifest.json"
assert(os.rename(update,update..".lost"))
assert(not pcall(play))
assert(os.rename(update..".lost",update))
local first=dir.."/u/00000001"
assert(os.rename(first,first..".held"))
assert(os.rename(first..".ok",first..".held.ok"))
assert(not pcall(play))
assert(os.rename(first..".held",first))
assert(os.rename(first..".held.ok",first..".ok"))
assert(play()=="1,3")
reset("3")
local duplicate=base.."/00000002.done"
local f=assert(io.open(duplicate,"wb"))
assert(f:write(contents(dir..".done")) and f:close())
ready("a","b","4")
assert(s.blocked and not s.active)
assert(os.remove(duplicate))
assert(s.retry(),s.blocked)
active()
s.shutdown()

-- An actual edit after restoration is different from a room-order change.
assert(store.restoreResident(s.residentBackup))
assert(setRoomUserData(8001,"note","edited while paused"))
local updated=store.preserve()
assert(updated~=s.residentBackup and loadMap(updated))
assert(getRoomUserData(8001,"note")=="edited while paused")
assert(loadMap(s.residentBackup))
assert((getRoomUserData(8001,"note") or "")=="")
return "PASS switch, failed reopen, late loads, interrupted route, missing saves, update gaps and duplicate owner"
