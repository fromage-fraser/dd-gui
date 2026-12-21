-- Supply the source root ending in / in a fresh standalone Mudlet profile.
local source,count=...
local home=getMudletHomeDir():gsub("\\","/")
assert(home==os.getenv("DD4_MAP_TEST_HOME") and home:match("/profiles/DD4%-G01%-P05"))
local lfs=require "lfs"
local scripts=source.."src/scripts/DD/"
for _,name in ipairs({"folder","MapStorage","MapLandmarks","MapDrawing"}) do
 dofile(scripts..name..".lua")
end
DD_GUI.package_path=source.."src/resources"
DD_GUI.cancel_generic_mapper_cleanup()
local m=DD_GUI.MapStorage
local tok={world=("a"):rep(32),character=("b"):rep(32),session=("c"):rep(32)}
local s,v
local function open(recovery)
 if s then v:close() m.close(s) end
 s=m.open(tok)
 m.load(s,recovery)
 v=DD_GUI.MapDrawing.new(s,{environment=function() return 1 end,checkpoint=function() end},recovery)
 m.finish(s)
 assert(m.matches(s))
end
local function paint(i)
 local a,b=6001,6002
 local c={layout="1",revision=tostring(i),rooms={
  [a]={"r",a,1,0,0,0,0,"Entry",0,""},
  [b]={"r",b,1,0,1,0,0,"Study "..i,0,""}},
  edges={[a.."n"]={"e",a,"n",b,1,"",0,1,1,4,0}},pending={}}
 v:commit("lemmings",c)
end
local function equal(n)
 assert(getRoomName(6002)=="Study "..n and getRoomExits(6001).north==6002)
 assert(table.size(getRooms())==39)
 assert(getRoomUserData(3700,"note")=="home" and getRoomUserData(6001,"note")=="private")
 assert(getRoomUserData(6001,"dd_gui.avoid")=="1" and getRoomWeight(6001)==999)
end
local function receipts(path)
 local n=0
 for f in lfs.dir(path) do if f:match("^%d+%.ok$") then n=n+1 end end
 return n
end
assert(not lfs.attributes(home.."/DD4Maps"))
assert(loadMap(source.."src/resources/maps/mud_school.dat") and addRoom(8001))
local original=m.preserve()
local function bytes(path)
 local f=assert(io.open(path,"rb"))
 local b=f:read("*a")
 f:close()
 return b
end
local before=bytes(original)
open()
local path=s.path
local function measure()
 local count,size=0,0
 local function walk(dir)
  for name in lfs.dir(dir) do
   if name~="." and name~=".." then
    local file=dir.."/"..name
    local stat={mode=assert(lfs.symlinkattributes(file,"mode")),size=lfs.attributes(file,"size")}
    if stat.mode=="directory" then walk(file) else
     assert(stat.mode=="file")
     count,size=count+1,size+stat.size
    end
   end
  end
 end
 walk(path)
 trace("files and bytes",count,size)
end
local total=count or 2005
local now=getEpoch()
local longest=0
local samples={}
for i=1,total do
 local t=getEpoch()
 paint(i)
 samples[i]=getEpoch()-t
 longest=math.max(longest,samples[i])
 if i==total-6 then
  assert(setRoomUserData(3700,"note","home"))
  assert(setRoomUserData(6001,"note","private"))
  assert(setRoomUserData(6001,"dd_gui.avoid","1"))
  setRoomWeight(6001,999)
 end
 if i%100==0 then m.save(s) end
end
equal(total)
table.sort(samples)
trace("commit median p95 p99 seconds",samples[math.floor(total*.5)],samples[math.floor(total*.95)],samples[math.floor(total*.99)])
trace("writes",total,"elapsed",getEpoch()-now,"max commit",longest)
local start=getEpoch()
open()
equal(total)
trace("before",receipts(path),receipts(path.."/u"),getEpoch()-start,s.cleanupWarning)
assert(s.todo,s.cleanupWarning)
measure()
local function gc()
 local n,max=0,0
 repeat
  local t=getEpoch()
  local more=m.clean(s,1)
  max=math.max(max,getEpoch()-t)
  n=n+1
 until not more
 trace("cleanup batches",n,"max",max)
end
-- Simulate a crash after one file is gone. The intent must survive the retry.
local remove=os.remove
local once=true
os.remove=function(file)
 if once and file:find("/00000001/personal.json",1,true) then once=false return nil,"interrupted" end
 return remove(file)
end
local ok=pcall(m.clean,s,1)
os.remove=remove
assert(not once and not ok and lfs.attributes(path.."/retire"))
open()
equal(total)
assert(not lfs.attributes(path.."/retire"))
gc()
local n=math.floor(total/100)+1
assert(receipts(path)==3 and receipts(path.."/u")==205)
local function id(i) return ("%08d"):format(i) end
trace("after",receipts(path),receipts(path.."/u"))
measure()
start=getEpoch()
open()
trace("reopen",getEpoch()-start)
equal(total)
assert(bytes(original)==before)
m.close(s)
v:close()
s=nil
for i=n-2,n do
 local slot=m.open(tok)
 local arg={name=id(i)}
 m.load(slot,arg)
 local test=DD_GUI.MapDrawing.new(slot,{environment=function() return 1 end},arg)
 equal(total)
 assert(slot.areas.through==total)
 test:close()
 m.close(slot)
 trace("catchup",i,total)
end
open()
local function take(i)
 local f=path.."/u/"..id(i)
 assert(os.rename(f,path.."/move"))
 assert(os.rename(f..".ok",path.."/move.ok"))
 return function()
  assert(os.rename(path.."/move",f))
  assert(os.rename(path.."/move.ok",f..".ok"))
 end
end
for _,i in ipairs({total,total-1}) do
 local undo=take(i)
 assert(not pcall(m.replay,{owner=s.owner,path=s.path,areas={through=total-5}},nil,function()end))
 undo()
end
local function check()
 return m.backups(tok,s)
end
assert(check():find("linked to "..total))
local bad=path.."/"..id(n).."/native.dat"
assert(os.rename(bad,bad..".held"))
assert(check():find("damaged save"))
open({name=id(n-2)})
equal(total)
assert(s.areas.recovery.first==n+1 and bytes(original)==before)
assert(os.rename(bad..".held",bad))
local intact=bytes(bad)
open(id(n-2))
assert(s.areas.through==total+1 and getRoomName(6002)=="Study "..(total-205))
assert((getRoomUserData(3700,"note") or "")=="")
paint(total+2)
open()
assert(getRoomName(6002)=="Study "..(total+2))
assert(bytes(bad)==intact and bytes(original)==before)
m.close(s)
trace("PASS tail, middle, damaged newest, catch-up, rollback and protected backup")
return true
