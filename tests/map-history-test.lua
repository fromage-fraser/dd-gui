-- Run under Lua 5.1 with lua-filesystem and lua-cjson in a new test directory.
-- Stand in for Mudlet's native map API only. Files, locks and renames are real.
local root,home,prior=...
local fs=require "lfs"
assert(home and not fs.attributes(home))
assert(fs.mkdir(home))
local json=require "cjson"
yajl={to_string=json.encode,to_value=json.decode}
DD_GUI={package_path="/fixture"}
getMudletHomeDir=function() return home end
getEpoch=os.time
local data={}
local rooms={}
for i=3700,3737 do if i~=3727 then rooms[i]="room" end end
table.size=function(t) local n=0 for _ in pairs(t) do n=n+1 end return n end
getRooms=function() return rooms end
roomExists=function(id) return rooms[id] end
getAllRoomUserData=function() return {} end
setMapUserData=function(k,v) data[k]=v return true end
getMapUserData=function(k) return data[k] end
local function read(path)
 local f=assert(io.open(path,"rb"))
 local v=f:read("*a")
 f:close()
 return v
end
local function write(path,v)
 local f=assert(io.open(path,"wb"))
 assert(f:write(v))
 assert(f:close())
end
function loadMap(f)
 if f:find("/fixture",1,true) then data={} else data=json.decode(read(f)) end
 return true
end
function saveMap(f) write(f,json.encode(data)) return true end
local who={world=("b"):rep(32),character=("a"):rep(32)}
local m,s
local function switch(path)
 if s then m.close(s) end
 dofile(path.."/src/scripts/DD/MapStorage.lua")
 m=DD_GUI.MapStorage
 s=m.open(who)
 m.load(s)
 m.replay(s,nil,function(r) s.areas.n=r.n end)
 m.finish(s)
end
local function change(n)
 m.stage(s,{n=n})()
 s.areas.n=n
end
switch(prior)
for i=1,15 do change(i) end
m.save(s)
switch(root)
assert(s.areas.n==15)
for i=16,2015 do
 change(i)
 if i%100==0 then m.save(s) end
end
switch(root)
assert(s.areas.n==2015 and s.todo,s.cleanupWarning)
local pending=s.path.."/u/00002016"
m.stage(s,{n=2016})
assert(fs.attributes(pending.."/pending"))
local function count(path)
 local n=0
 for file in fs.dir(path) do if file:match("^%d+%.ok$") then n=n+1 end end
 return n
end
local outer=home.."/do-not-change"
write(outer,"original")
local first=s.path.."/00000001"
local unknown=first.."/other"
assert(fs.link(outer,unknown,true))
assert(not pcall(m.clean,s,4))
assert(read(outer)=="original" and fs.attributes(first..".ok"))
assert(os.remove(unknown))
switch(root)
while m.clean(s,8) do end
assert(count(s.path)==3 and count(s.path.."/u")==215)
assert(read(outer)=="original" and fs.attributes(pending.."/pending"))
print("PASS migration, 2000 new writes, 3 verified saves, 215 linked entries, interrupted cleanup, link and pending protection")
switch(prior)
assert(s.areas.n==2015)
change(2017)
m.save(s)
switch(root)
assert(s.areas.n==2017)
print("PASS older client reads, writes past a gap and upgrades again")
local rename=os.rename
os.rename=function(a,b)
 if b:match("/u/00002018.ok$") then return nil,"full" end
 return rename(a,b)
end
assert(not pcall(change,2018))
os.rename=rename
switch(root)
assert(s.areas.n==2017)
change(2019)
switch(root)
assert(s.areas.n==2019)
print("PASS failed publication and retry across reserved numbers")
local tail=s.path.."/u/00002019"
assert(rename(tail,tail..".hold") and rename(tail..".ok",tail..".held"))
assert(not pcall(switch,root))
assert(rename(tail..".hold",tail) and rename(tail..".held",tail..".ok"))
switch(root)
assert(s.areas.n==2019)
local current=s.generation
local open=io.open
io.open=function(name,flags)
 if name:match("personal%.json$") and flags=="wb" then return open("/dev/full","wb") end
 return open(name,flags)
end
assert(not pcall(m.save,s))
io.open=open
assert(s.generation==current and m.matches(s))
m.save(s)
switch(root)
assert(s.areas.n==2019)
print("PASS kernel ENOSPC during companion save, retry and reopen")
m.close(s)
print("PASS lost final pair and repair")
