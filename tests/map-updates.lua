-- Run twice in the same isolated Mudlet profile. See the developer guide.
local source,testroot,mode = ...
if not getMudletHomeDir then return end
assert(source and testroot)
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

local s=boot()
local function visit(n,k,gen)
 event("Room","Info",{vnum=n,visibility="visible",area="Lemming Caves",area_id=29950,sector=0,name="Workshop",tags={"shop"},exits={},exit_details=n==29958 and {n={to=29959,state="open",cost=3}} or {},arrival={kind="login"},map=k and {mode="managed",area=k,generation=gen or 1} or {mode="local"}})
end
local function replay(file)
 for line in io.lines(testroot.."/"..file..".txt") do
  local ev,rest=line:match("^DDMap%.(%a+) (.*)")
  local msg=yajl.to_value(rest)
  local old=#sent
  event("DDMap",ev,msg)
  assert(s.active,s.blocked)
  if ev=="Delta" or ev=="End" then
   assert(#sent>old and sent[#sent]:match("DDMap.Ack"),ev.." "..msg.area.." "..tostring(s.receiver.error).." "..tostring(sent[#sent]))
  end
 end
end

local w,b,k=29959,29958,"lemmings"

local function faults()
 local expected,rows={},{}
 for line in io.lines(testroot.."/oracle.txt") do
  local kind,payload=line:match("^DDMap%.(%a+) (.*)")
  local o=yajl.to_value(payload)
  if kind=="Begin" then rows={}
  elseif kind=="Page" then
   for raw in o.data:gmatch("[^\n]+") do rows[raw]=true end
  elseif kind=="End" then expected[#expected+1]=rows end
 end
 local seen,i,acks,temporary={},0,0,nil
 for line in io.lines(testroot.."/updates.txt") do
  local kind,payload=line:match("^DDMap%.(%a+) (.*)")
  local msg=yajl.to_value(payload)
  if kind=="Ready" then
   temporary=msg.temporary
   if msg.withdrawn~=nil then assert(temporary==false) end
  end
  event("DDMap",kind,msg)
  if kind=="End" or kind=="Delta" then
   acks=acks+1
   assert(sent[#sent]:find("DDMap.Ack") and sent[#sent]:find(msg.id),s.receiver.error)
   if not seen[msg.id] then
    seen[msg.id]=true
    i=i+1
    local expectedRows={}
    for row in pairs(expected[i]) do expectedRows[yajl.to_string(yajl.to_value(row))]=true end
    local c=s.receiver.copies[msg.area]
    for _,set in ipairs({c.rooms,c.edges,c.pending}) do
     for _,row in pairs(set) do
      local key=yajl.to_string(row)
      assert(expectedRows[key],key)
      expectedRows[key]=nil
     end
    end
    assert(not next(expectedRows))
    if i==7 then setRoomUserData(3005,"note","Old identity") end
    if i==11 then assert(getRoomUserData(3005,"note")=="") end
   end
  end
 end
 assert(i==13 and acks==15)
 -- Old captures started before the first save. Pilot grants require a saved ID.
 assert(type(temporary)=="boolean" and (not s.slot.path)==temporary)
 assert(not getRoomExits(3725).down and not roomExists(3001))
 local frames={}
 for line in io.lines(testroot.."/pilots.txt") do
  local kind,payload=line:match("^DDMap%.(%a+) (.*)")
  local msg=yajl.to_value(payload)
  if kind=="Begin" and msg.area==k or #frames>0 then
   frames[#frames+1]={kind,msg}
  end
 end
 local function packet(index)
  event("DDMap",unpack(frames[index]))
 end
 visit(b,k)
 ready("1","4","a","test",true)
 visit(b,k)
 local v=s.view
 local c={rooms={[b]={"r",b,1,1,0,-2,0,"Approach",0,""}},edges={},pending={},layout="1",revision="1"}
 v:commit(k,c)
 assert(roomExists(b) and not roomExists(w) and not getRoomExits(b).north)
 c={rooms={[b]=c.rooms[b],[w]={"r",w,1,1,1,-2,0,"Workshop",0,""}},edges={},pending={},layout="1",revision="2"}
 v:commit(k,c)
 assert(not getPath(b,w) and not getPath(w,b))
 local drawn={rooms=c.rooms,edges={[b.."n"]={"e",b,"n",w,1,"",0,1,1,4,0}},pending={},layout="1",revision="3"}
 v:commit(k,drawn)
 assert(getCustomLines(b).n and getPath(b,w) and not getPath(w,b))
 v:commit(k,c)
 assert(not getCustomLines(b).n and not getPath(b,w))
 visit(w,k)
 setRoomChar(w," ")
 visit(w,k)
 assert(getRoomChar(w)~="$")
 packet(1)
 visit(62100)
 setRoomName(w,"While walking")
 for j=2,#frames do packet(j) end
 assert(sent[#sent]:find("DDMap.Ack"),s.receiver.error)
 assert(map.room_info.vnum==62100 and getRoomName(w)=="While walking")
 assert(v:canWalk(b,"n",w) and getRoomChar(w)~="$")
 local stored=s.receiver.copies[k]
 local count=#sent
 local bad={session=("a"):rep(32),area=k,id=("f"):rep(32),base=stored.id,
     revision=stored.revision,layout=stored.layout,data='["x",29959,1]'.."\n",checksum=0}
 event("DDMap","Delta",bad)
 event("DDMap","Delta",bad)
 assert(#sent==count+1 and sent[#sent]:find("DDMap.Repair"))
 assert(s.receiver.copies[k]==stored and not v:canWalk(b,"n",w) and roomExists(w))
 event("DDMap","Unavailable",{session=bad.session,area=k})
 assert(not roomExists(w) and roomExists(62100))
 reset("a")
 ready("1","5","b","test",true)
 event("Room","Info",{visibility="visible",vnum=62009,name="Secret",area="Outside",map={mode="excluded"}})
 assert(not roomExists(62009) and s.view.waiting)
 assert(addRoom(w))
 setRoomName(w,"Custom")
 setRoomUserData(w,"dd_gui.managed","1")
 s.view:commit(k,c)
 assert(s.view.conflicts[w] and getRoomName(w)=="Custom")
 local h=frames[1][2]
 h.session=("b"):rep(32)
 packet(1)
 local count=#sent
 local old=s.view
 local mapper,pause,fade=DD_GUI.Mapper,DD_GUI.pause_room_view,DD_GUI.RoomFade
 DD_GUI.Mapper={hide=function() end,show=function() end}
 DD_GUI.RoomFade={reveal=function() end}
 DD_GUI.pause_room_view=function() end
 event("Room","Visibility",{visible=false})
 assert(s.finishBlackout and not s.receiver and not s.active)
 ready("1","6","c","test",true)
 assert(not s.finishBlackout and s.view~=old and not roomExists(w))
 for j=2,#frames do packet(j) end
 assert(#sent==count and not roomExists(w))
 DD_GUI.Mapper,DD_GUI.pause_room_view,DD_GUI.RoomFade=mapper,pause,fade
 reset("c")
 assert(#commands==0)
end

if mode=="faults" then
 faults()
 return "PASS 13 independent comparisons, duplicates, damage, isolation, partial drawings and owner change"
end
local function cpos(n)
 return table.concat({getRoomCoordinates(n)},",")
end
local function personal()
 assert(getRoomName(w)=="My workshop" and getRoomEnv(w)==118 and getRoomChar(w)=="K","override")
 assert(table.concat({getRoomCharColor(w)},",")=="77,88,99")
 assert(getRoomWeight(w)==100 and getRoomUserData(w,"dd_gui.avoid_weight")=="7")
 assert(getRoomUserData(w,"dd_gui.avoid")=="1")
 assert(getRoomUserData(w,"note")=="buy a saw" and getRoomUserData(w,"visits")=="5")
 assert(getExitWeights(b).n==11 and getSpecialExitsSwap(b)["ring bell"]==w,yajl.to_string(getExitWeights(b))..yajl.to_string(getSpecialExitsSwap(b)))
 assert(getCustomLines(b).n,"personal artwork")
end

local function changed(x)
 local original = s.view.layers[k]
 local rooms = {}
 for n,r in pairs(original.rooms) do rooms[n]={unpack(r)} end
 rooms[w][4] = x
 rooms[w][8] = "New workshop"
 return {rooms=rooms,edges=original.edges,pending={},revision="12",layout="3"}
end

visit(w,k)
ready("1","2","a")
assert(s.active,s.blocked)
local v=s.view
local function check()
 assert(table.size(getRooms())==(roomExists(61001) and 297 or 296))
 assert(getRoomExits(29953).west==29954 and getRoomExits(29954).up==29955 and getRoomExits(29955).east==29953)
 assert(getRoomExits(3725).down==3001 and getRoomExits(3001).up==3725)
 assert(v:canWalk(b,"n",w) and not v:canWalk(b,"ring bell",w))
 assert(getPath(b,w))
end
if roomExists(w) then
 assert(not getRoomExits(3725).down and not v:canWalk(b,"n",w))
 assert(getExitStubs1(3725)[1]==10)
 personal()
 assert(cpos(w)=="6,1,-2",cpos(w))
 assert(getRoomUserData(w,"journal")=="after checkpoint")
 replay("pilots")
 check()
 personal()
 assert(cpos(w)=="1,1,-2")
 reset("a")
 assert(#commands==0)
 return "PASS cold restore, pending write ignored, confirmation after rollback, personal edits"
end

assert(v.waiting and not roomExists(w))
replay("pilots")
check()
assert(getRoomChar(w)=="$")
local labels,tints=0,0
for key,area in pairs(v.layers) do
 for n,r in pairs(area.rooms) do
  if key~="school" then
   local e=s.slot.personal[key][tostring(n)]
   if r[10]~="" then
    local marker=getMapLabel(getRoomArea(n),e.label.id)
    assert(marker.Text==e.label.text and marker.Text:match("^%d+$"))
    assert(e.label.title:find(r[10],1,true))
    labels=labels+1
   end
   if r[9]==1 then assert(getRoomEnv(n)>400) tints=tints+1 end
  end
 end
end
assert(labels>0 and tints>0)

-- The key follows this floor, preserves the shop symbol, and folds away.
local pins=DD_GUI.MapLandmarks
local list=pins.entries(w)
assert(#list>0 and getRoomChar(w)=="$")
local seen={}
for _,entry in ipairs(list) do
 assert(select(3,getRoomCoordinates(entry.room))==-2 and not seen[entry.text])
 seen[entry.text]=true
end
assert(#pins.entries(265)==4)
assert(#pins.entries(3725)==6 and #pins.entries(3725)==6)
DD_GUI.MapBox=Geyser.Label:new({name="keyTest",width=460,height=280,x=0,y=0})
DD_GUI.Mapper=Geyser.Mapper:new({name="keyMap",width="96%",height="96%"},DD_GUI.MapBox)
-- Even on a wide map, start folded. Keep the player's choice as they move.
pins.refresh(265)
assert(DD_GUI.Mapper:get_width()>430)
pins.toggle()
assert(DD_GUI.Mapper:get_width()<330)
pins.refresh(3725)
assert(DD_GUI.Mapper:get_width()<330)
pins.toggle()
assert(DD_GUI.Mapper:get_width()>430)
pins.refresh(265)
assert(DD_GUI.Mapper:get_width()>430)
DD_GUI.MapBox:resize(320,280)
pins.refresh(265)
assert(DD_GUI.Mapper:get_height()>240)
pins.toggle()
assert(DD_GUI.Mapper:get_height()<230)
DD_GUI.MapBox:resize(460,280)
pins.refresh(265)
assert(DD_GUI.Mapper:get_width()<330)
DD_GUI.room_withheld=true
pins.refresh(265)
assert(#pins.entries(265)==0 and DD_GUI.Mapper:get_width()>430)
DD_GUI.room_withheld=false
DD_GUI.MapBox:hide()
DD_GUI.MapBox,DD_GUI.Mapper=nil,nil

-- Simulate a cached full caption and one the player moved by hand.
local a=getRoomArea(w)
local old=createMapLabel(a,"Original name",3,2,-2,255,210,1,10,20,30)
local moved=createMapLabel(a,"Player moved this",4,2,-2,255,210,1,10,20,30)
local legacy={
 ["29959"]={private={},xyz={3,1,-2},label={id=old,text="Original name",x=3,y=2,z=-2}},
 ["29958"]={private={},xyz={4,1,-2},label={id=moved,text="Player moved this",x=4,y=1,z=-2}}
}
pins.upgrade(legacy)
local pin=legacy["29959"].label
assert(pin.title=="Original name" and getMapLabel(a,pin.id).Text:match("^%d+$"))
assert(legacy["29958"].private.label and getMapLabel(a,moved).Text=="Player moved this")
deleteMapLabel(a,pin.id)
deleteMapLabel(a,moved)

visit(b,k)
assert(getExitWeights(b).n==2)
assert(setRoomName(w,"My workshop"))
setRoomChar(w,"K")
setRoomCharColor(w,77,88,99)
setRoomEnv(w,118)
setRoomUserData(w,"note","buy a saw")
setRoomUserData(w,"visits","5")
setRoomWeight(w,7)
local selection = getMapSelection
getMapSelection = function() return {rooms={w}} end
raiseEvent("DD_GUI.MapperMenu","avoid",w)
raiseEvent("DD_GUI.MapperMenu","avoid",w)
getMapSelection = selection
setExitWeight(b,"n",11)
addSpecialExit(b,w,"ring bell")
assert(addCustomLine(b,{{2,0,-2},{2,1,-2},{1,1,-2}},"n","solid line",{200,180,100},true))
local a=getRoomArea(w)
local label=createMapLabel(a,"Meeting spot",1,1,-2,255,210,1,10,20,30)
visit(w,k)
visit(b,k)
personal()
v:commit(k,changed(6))
assert(cpos(w)=="6,1,-2",cpos(w))
assert(getMapLabel(a,label).X==1)
personal()
assert(setRoomCoordinates(w,9,8,-2))
local c=changed(7)
c.rooms[b][4],c.rooms[b][5]=9,8
v:commit(k,c)
assert(cpos(w)=="9,8,-2" and cpos(b)~="9,8,-2")
assert(s.slot.personal[k][tostring(b)].displaced)
assert(v:follow(w))
assert(cpos(w)=="7,1,-2" and cpos(b)=="9,8,-2")
personal()
local function failure(name,replacement)
 local old=_G[name]
 _G[name]=replacement
 local ok=pcall(v.commit,v,k,changed(12))
 _G[name]=old
 assert(not ok and cpos(w)=="7,1,-2" and v.layers[k].rooms[w][4]==7)
 personal()
end
local coords=setRoomCoordinates
failure("setRoomCoordinates",function(n,...) if n==w then return false end return coords(n,...) end)
local rename=os.rename
os.rename=function() return nil,"disk full" end
local ok=pcall(v.commit,v,k,changed(12))
os.rename=rename
assert(not ok and cpos(w)=="7,1,-2")
personal()
visit(61001)
assert(roomExists(61001))
setRoomName(61001,"Personal local name")
setRoomEnv(61001,118)
visit(61001)
assert(getRoomName(61001)=="Personal local name" and getRoomEnv(61001)==118)
visit(w,k)
personal()
assert(s.save())
setRoomUserData(w,"journal","after checkpoint")
v:commit(k,changed(6))
personal()
DD_GUI.MapStorage.stage(s.slot,{unfinished=true})
assert(#commands==0)
-- The harness stops Mudlet without a disconnect checkpoint here.
return "PASS pilots, native changes, pins, failure recovery, local travel and journal"
