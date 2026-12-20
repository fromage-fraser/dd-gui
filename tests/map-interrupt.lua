-- Inject an interruption at each storage boundary. Use only the empty
-- trial profile from the developer guide. No player files are opened.
local source = ...
if not getMudletHomeDir then return end
local home = getMudletHomeDir():gsub("\\","/")
assert(home==os.getenv("DD4_MAP_TEST_HOME") and home:match("/profiles/DD4%-G01%-"))
local lfs = require "lfs"
local scripts = source.."src/scripts/DD/"
dofile(scripts.."folder.lua")
assert(DD_GUI.map_trial)
DD_GUI.cancel_generic_mapper_cleanup()
DD_GUI.package_path = source.."src/resources"
local who = {world=("a"):rep(32),character=("b"):rep(32),session=("c"):rep(32)}
local realHome = getMudletHomeDir
local function storage(path)
 getMudletHomeDir = function() return path end
 dofile(scripts.."MapStorage.lua")
 getMudletHomeDir = realHome
 return DD_GUI.MapStorage
end

local function switch(m)
 local slot,backup
 local ok,err=pcall(function()
  slot=m.open(who)
  backup=m.preserve()
  m.load(slot)
  m.replay(slot)
  m.finish(slot)
  assert(m.matches(slot) and not roomExists(8001) and roomExists(3700))
 end)
 m.close(slot)
 if not ok and backup then assert(m.restoreResident(backup)) end
 return ok,err
end

local function trial(stop)
 local root=home.."/i"..stop
 assert(lfs.mkdir(root))
 local m=storage(root)
 assert(loadMap(DD_GUI.package_path.."/maps/mud_school.dat"))
 assert(addRoom(8001))
 local calls=0
 local function fail()
  calls=calls+1
  return calls==stop
 end
 local mkdir,open,rename,save,load=lfs.mkdir,io.open,os.rename,saveMap,loadMap
 local function interrupt(fn)
  return function(...)
   if fail() then return nil,"injected interruption" end
   return fn(...)
  end
 end
 lfs.mkdir,os.rename,saveMap,loadMap=interrupt(mkdir),interrupt(rename),interrupt(save),interrupt(load)
 io.open=function(path,flags)
  if flags=="wb" then
   if fail() then return nil,"injected read-only folder" end
   local f=assert(open(path,flags))
   if fail() then
    return {write=function() return nil,"injected disk full" end,close=function() return f:close() end}
   end
   return f
  end
  return open(path,flags)
 end
 local ok,err=switch(m)
 lfs.mkdir,io.open,os.rename,saveMap,loadMap=mkdir,open,rename,save,load
 if stop==0 then assert(ok,err) return calls end
 assert(not ok and calls>=stop,"missed interruption "..stop)
 assert(roomExists(8001),"lost resident map at "..stop)
 local slot=root.."/DD4Maps/v2/00000001"
 assert(not lfs.attributes(slot..".done"))
 local resumed,problem=switch(storage(root))
 assert(resumed,"retry "..stop..": "..tostring(problem))
 assert(lfs.attributes(slot..".done") and not roomExists(8001))
end
local total=trial(0)
for n=1,total do trial(n) end
return "PASS recovered from "..total.." interruptions"
