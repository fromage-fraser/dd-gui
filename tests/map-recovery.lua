-- Native Mudlet fixture. Supply the source tree in a fresh disposable profile.
local root=...
local home=getMudletHomeDir():gsub("\\","/")
assert(home==os.getenv("DD4_MAP_TEST_HOME") and home:match("/profiles/DD4%-G01%-P05"))
local lfs=require "lfs"
local sent={}
sendGMCP=function(line) sent[#sent+1]=line end
send=function() error("Unexpected travel during recovery") end
gmcp={Room={},Char={},DDMap={}}
for _,n in ipairs({"folder","MapStorage","MapReceiver","MapLandmarks","MapDrawing","MapSession",
  "CompassExits","MapTravel","GMCPMapper","MudSchool","InitialiseMapper"}) do
 dofile(root.."src/scripts/DD/"..n..".lua")
end
DD_GUI.package_path=root.."src/resources"
DD_GUI.cancel_generic_mapper_cleanup()
local s=DD_GUI.MapSession
assert(initialise_mapper())
load_dd_mapper()
local function ready(n)
 gmcp.DDMap.Ready={version=1,world=("a"):rep(32),character=("b"):rep(32),session=n:rep(32),
  mode="player",temporary=false}
 raiseEvent("gmcp.DDMap.Ready")
end
local function reset(id)
 gmcp.DDMap.Reset={session=id:rep(32)}
 raiseEvent("gmcp.DDMap.Reset")
end
local function run(arg)
 local out={}
 local original=echo
 echo=function(v) out[#out+1]=v end
 matches={"ddmap "..arg,arg}
 dofile(root.."src/aliases/DD/mapper/ddmap.lua")
 echo=original
 return table.concat(out)
end
ready("1")
assert(s.active,s.blocked)
local slot=s.slot
local path=slot.path
assert(run("backups"):match("00000001"))
local fake,timer,kill=getEpoch,tempTimer,killTimer
local now,delay,due=1000
getEpoch=function() return now end
tempTimer=function(seconds,fn) delay,due=seconds,fn return -1 end
killTimer=function() end
s.checkpoint()
assert(delay==60)
now=1299
s.checkpoint()
assert(delay==1)
now=1300
s.checkpoint()
assert(delay<0.1)
DD_GUI.MapperState.route={1}
local original=slot.generation
due()
assert(slot.generation==original and delay==0.25)
DD_GUI.MapperState.route=nil
due()
assert(slot.generation~=original and not s.timer)
for i=1,100 do
 DD_GUI.MapStorage.stage(slot,{data={area="fixture",rooms={},links={},revision=tostring(i),layout="1"},edits={}})()
 s.checkpoint()
 if i==99 then assert(delay==60) end
end
assert(delay<0.1)
due()
assert(slot.changes==0 and not s.timer)
getEpoch,tempTimer,killTimer=fake,timer,kill
trace("PASS idle, 5 minutes, 100 updates, route deferral")
assert(setRoomUserData(3700,"note","test"))
assert(s.save())
local selected=slot.generation
assert(setRoomUserData(3700,"note","later"))
reset("1")
local file=slot.file
assert(os.rename(file,file..".held"))
ready("2")
assert(s.blocked and not s.active)
assert(run("backups"):find("damaged save"))
run("restore "..selected)
assert(s.active,s.blocked)
assert(getRoomUserData(3700,"note")=="later")
assert(os.rename(file..".held",file))
slot=s.slot
reset("2")
local lost=slot.file
assert(os.rename(lost,lost..".held"))
ready("3")
assert(s.blocked and not s.active)
run("recover "..selected.." confirm")
assert(s.blocked)
assert(run("recover "..selected):find("confirm"))
run("recover "..selected.." confirm")
assert(s.active,s.blocked)
assert(getRoomUserData(3700,"note")=="test")
assert(os.rename(lost..".held",lost))
trace("PASS list, restore, confirmation, exact rollback, protected files")
local owner=s.slot
reset("3")
ready("4")
assert(s.active,s.blocked)
assert(getRoomUserData(3700,"note")=="test")
local last=s.slot
reset("4")
local id=last.generation
assert(os.rename(path.."/"..id,path.."/moved"))
assert(os.rename(path.."/"..id..".ok",path.."/moved.ok"))
ready("5")
assert(s.blocked and not s.active)
assert(os.rename(path.."/moved",path.."/"..id))
assert(os.rename(path.."/moved.ok",path.."/"..id..".ok"))
run("retry")
assert(s.active,s.blocked)
trace("PASS missing checkpoint pair and retry")
s.shutdown()
return true
