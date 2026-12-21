-- Use a fresh trial profile for each run. Supply a directory from DD4's routes.py.
local source,testroot,mode,role=...
if not getMudletHomeDir then return end
assert(source and testroot)
local full = mode=="full"
local prefix = full and "full-" or ""
local world = full and "full-" or "pilots-"
role = role or "staff"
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
gmcp={Room={},Char={}}

local s=boot()

local function openFile(name)
 local f=assert(io.open(testroot.."/"..name..".json","rb"))
 local data=yajl.to_value(f:read("*a")) f:close()
 return data
end
local current
local function replay(file)
 for line in io.lines(testroot.."/"..file..".txt") do
  local ev,rest=line:match("^DDMap%.(%a+) (.*)")
  local msg=yajl.to_value(rest)
  if ev=="Ready" then current=msg.session end
  event("DDMap",ev,msg)
  assert(s.active,s.blocked)
  if ev=="End" then assert(s.view.layers.midgaard,s.receiver.error) end
 end
end
local function show(r) event("Room","Info",r) end
local selected=3505
getMapSelection=function() return {rooms={selected},center=selected} end
local function menu(label,r)
 commands={}
 local m=getMapEvents()["DD_GUI.Mapper.route"]
 if label=="menu" then raiseEvent(m["event name"],unpack(m.arguments)) else assert(getPath(3054,selected)) doSpeedWalk() end
 if r then
  for i=2,#r do
    if not DD_GUI.MapperState.route then break end
    show(r[i])
  end
 end
 DD_GUI.travel:stop()
end


replay(prefix..role.."-learned")
local first=openFile(world..role.."-first")
local rows=openFile(world..role.."-reload")
assert(not s.view:canWalk(3030,"s",3504))
-- A sweep may contain a private drawing that the pilot has withheld.
-- Older captures that actually serve both areas still exercise both paths.
local withheld=full and rows[#rows].map and rows[#rows].map.mode=="excluded"
if withheld then
 for _,r in ipairs(first) do show(r) end
 assert(not s.view:canWalk(3030,"s",3504) and not roomExists(3504))
 show(rows[1])
 menu("menu",rows)
 assert(#commands==0)
 if role=="mortal" then return "PASS no route into a withheld drawing" end
else
 if full and rows[#rows].map and rows[#rows].map.mode=="managed" then replay(prefix..role.."-far") end
 for _,r in ipairs(first) do show(r) end
 assert(s.view:canWalk(3030,"s",3504) and s.view:canWalk(3504,"n",3030))
 for _,goal in ipairs({3504,3505}) do
  selected=goal
  for _,method in ipairs({"menu","double"}) do
   show(rows[1])
   menu(method,rows)
   local steps = goal==3504 and 6 or 7
   assert(#commands==steps and tonumber(gmcp.Room.Info.vnum)==goal)
   for _,cmd in ipairs(commands) do assert(cmd=="south") end
   for i=goal==3504 and 10 or 9,15 do show(first[i]) end
  end
 end
end
if role=="mortal" then return "PASS both Miden'nir destinations" end
assert(s.command("showall"))
assert(sent[#sent]:match("DDMap.ShowAll"))
event("DDMap","Reset",{session=current})
replay(prefix.."staff-preview")
assert(s.slot.preview and not s.slot.path)
local p,e=0,0
for _,r in pairs(s.view.layers.midgaard.edges) do
 if r[1]=="p" then
  p=p+1
  assert(not s.view:canWalk(r[2],r[3],r[4]))
 else
  e=e+1
  assert(s.view:canWalk(r[2],r[3],r[4]))
 end
end
assert(p>0 and e==10)
assert(s.command("showall off"))
assert(sent[#sent]:match("DDMap.HideAll"))
event("DDMap","Reset",{session=current})
assert(not s.active)
return "PASS both destinations, both controls and staff preview"
