-- Disposable Mudlet only. See the developer guide for the pilot capture.
local source,testroot = ...
if not getMudletHomeDir then return end
assert(source and testroot)
local scripts=source.."src/scripts/DD/"
local home=getMudletHomeDir():gsub("\\","/")
assert(home==os.getenv("DD4_MAP_TEST_HOME") and home:match("/profiles/DD4%-G01%-"))
local sent, commands = {}, {}
sendGMCP=function(data) table.insert(sent,data) end
send=function(data)
 raiseEvent("sysDataSendRequest",data)
 table.insert(commands,data)
end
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
local function ready(world,owner,id,mode,temp)
 event("DDMap","Ready",{version=1,world=world:rep(32),character=owner:rep(32),session=id:rep(32),mode=mode or "player",temporary=temp or false})
end
gmcp={Room={},Char={}}

local s=boot()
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

ready('4','5','a','test',true)
assert(s.active and not s.slot.path)
local function show(n,ways,arrival,k)
 event("Room","Info",{vnum=tostring(n),visibility="visible",area="Fixture",area_id="3700",sector="0",name="room "..n,exits={},exit_details=ways or {},arrival=arrival or {kind="login",from=0},map=k=="local" and {mode="local"} or {mode="managed",area=k or "school",generation=1}})
end
local function way(to,state,extra)
 local w=extra or {}
 w.state,w.to=state or 'open',to
 if state=="closed" or state=="locked" then w.door="door" end
 return w
end
local function walk(n,d) return {kind="walk",from=n,direction=d} end
local function route() return DD_GUI.MapperState.route end
local function commandsSoFar() return table.concat(commands,",") end
local function begin()
 DD_GUI.travel:stop()
 commands={}
end
local f=assert(io.open(scripts.."compass.resize.lua"))
local code=f:read("*a") f:close()
compass={door_directions={n="north",e="east",s="south",w="west",u="up",d="down"},labels={n="N",u="UP",d="DN",s="S",w="W",e="E"},commands={n="north",e="east",w="west",s="south",d="down",u="up"}}
assert(loadstring(code:match("(function compass.door_status.-)function compass.refresh_way_labels")))()
local function failure(text)
 matches={text}
 dofile(source.."src/triggers/DD/Mapping/FailedMove.lua")
end
local function click(d) compass.click(d) end
local function locked() show(3722,{n=way(3723,"locked"),s=way(3716)}) end

local timers,tick,seq={},0,0
local oldTimer,oldKill=tempTimer,killTimer
tempTimer=function(t,cb)
 seq=seq+1
 timers[-seq]={time=tick+t,cb=cb}
 return -seq
end
killTimer=function(id)
 if type(id)=="number" and id<0 then timers[id]=nil return true end
 return oldKill(id)
end
local function wait(t)
 local at=tick+t
 for i=1,1000 do
  local next,first
  for id,j in pairs(timers) do if j.time<=at and (not first or j.time<first or j.time==first and id>next) then next,first=id,j.time end end
  if not next then tick=at return end
  tick=first
  local callback=timers[next].cb
  timers[next]=nil
  if type(callback)=='string' then callback=assert(loadstring(callback)) end
  callback()
 end
 error("timer loop")
end

local function expect(text,active)
 assert(commandsSoFar()==text,"expected "..text..", got "..commandsSoFar())
 assert((DD_GUI.travel.pending~=nil)==active,text.." pending")
 if not active then
  assert(not route() and not map.walkPath and not map.walkDirs)
  assert(not next(DD_GUI.MapperState.highlights))
 end
end
local function door(state)
 show(3722,{n=way(3723,state,{door="door"})})
end
local function down()
 show(3700,{d=way(3701)})
end
local function option(name)
 matches={"ddmap "..name,name}
 dofile(source.."src/aliases/DD/mapper/ddmap.lua")
end

-- The landmark key uses actual Geyser labels in this disposable profile.
local function testLandmarks()
 local pins=DD_GUI.MapLandmarks
 local previousBox,previousMapper=DD_GUI.MapBox,DD_GUI.Mapper
 local box=Geyser.Container:new({name="LandmarkFixture",x=4,y=7,width=430,height=290})
 DD_GUI.MapBox,DD_GUI.Mapper=box,{resize=function() end}
 local function find(room)
  local panel=box.windowList["DD_GUI.Landmarks"]
  for _,w in pairs(panel.windowList) do
   if not w.hidden and w.pin and w.pin.room==room then return w end
  end
  error("Missing visible landmark "..room)
 end
 local left={button="LeftButton"}
 begin()
 event("Char","Worth",{level=2})
 locked()
 pins.refresh(3722)
 local panel=box.windowList["DD_GUI.Landmarks"]
 panel.clickCallback(left)
 local header=panel.windowList["DD_GUI.Landmarks.1"]
 local old=yajl.to_value(getMapUserData("dd_gui.school.pins"))
 for _,pin in pairs(old) do pin.room=nil end
 setMapUserData("dd_gui.school.pins",yajl.to_string(old))
 assert(find(3710).pin.title==find(3723).pin.title)
 local row=find(3723)
 row.doubleClickCallback({button="RightButton"})
 expect("",false)
 setRoomUserData(3723,"dd_gui.avoid","1")
 row.doubleClickCallback(left)
 expect("",false)
 clearRoomUserDataItem(3723,"dd_gui.avoid")
 lockExit(3722,"n",true)
 row.doubleClickCallback(left)
 expect("",false)
 lockExit(3722,"n",false)
 DD_GUI.map_on_hold=true
 row.doubleClickCallback(left)
 DD_GUI.map_on_hold=false
 expect("",false)
 header.clickCallback(left)
 row.doubleClickCallback(left)
 expect("",false)
 panel.clickCallback(left)
 find(3723).doubleClickCallback(left)
 expect("unlock north",true)
 door("closed")
 door("open")
 expect("unlock north,open north,north",true)
 show(3723,{s=way(3722)},walk(3722,"n"))
 expect("unlock north,open north,north",false)
 begin()
 local parts={}
 for _,cell in pairs(panel.windowList) do
  if cell.pin and cell.pin.room==3725 then parts[#parts+1]=cell end
 end
 assert(#parts==2)
 for _,part in ipairs(parts) do
  begin()
  part.doubleClickCallback(left)
  assert(route() and commandsSoFar()~='')
 end
 begin()
 box:resize(345,235)
 pins.refresh(3723)
 local right=find(3723)
 assert(right:get_x()>find(3710):get_x())
 right.doubleClickCallback(left)
 expect("",false)
 box:resize(430,290)
 pins.refresh(3723)
 header.clickCallback(left)
 pins.hide()
 box:hide()
 DD_GUI.MapBox,DD_GUI.Mapper=previousBox,previousMapper
end
testLandmarks()

-- A typed destination follows the same door sequence as a map click.
begin()
event("Char","Worth",{level=2})
locked()
option("go  3723 ")
expect("unlock north",true)
for _,bad in ipairs({"go","go  ","go 0","go -1","go 1.5","go 1e2","go 0x10",
                      "go 2147483648","go 3723 south","go 3723;quit"}) do
 option(bad)
 expect("unlock north",true)
end
door("closed")
expect("unlock north,open north",true)
door("open")
expect("unlock north,open north,north",true)
show(3723,{s=way(3722)},walk(3722,"n"))
expect("unlock north,open north,north",false)
option("go 3723")
option("go 999999")
expect("unlock north,open north,north",false)
begin()
locked()
setRoomUserData(3723,"dd_gui.avoid","1")
option("go 3723")
expect("",false)
setRoomUserData(3723,"dd_gui.avoid","")
option("go 3723")
expect("unlock north",true)
option("stop")
door("open")
expect("unlock north",false)

-- Staff can pass through a closed or locked exit without changing it.
-- The next step must still wait for the matching arrival.
for _,level in ipairs({101,"106"}) do
 for _,state in ipairs({"locked","closed"}) do
  for _,manual in ipairs({true,false}) do
   begin()
   event("Char","Worth",{level=level})
   door(state)
   if manual then click("n") else assert(map.speedwalk(3723)) end
   door(state)
   expect("north",true)
   show(3723,{s=way(3722,state)},walk(3722,"n"))
   expect("north",false)
  end
 end
end
for _,worth in ipairs({{level=100},{},{level="unknown"}}) do
 begin()
 event("Char","Worth",worth)
 locked()
 click("n")
 expect("unlock north",true)
end
begin()

-- A fight interrupts a door sequence even if the door opens afterwards.
locked()
assert(map.speedwalk(3724))
event("Char","Vitals",{position="6"})
door("closed")
expect("unlock north",false)
assert(not map.speedwalk(3724))
option("go 3724")
expect("unlock north",false)
event("Char","Vitals",{position="8"})
commands={}

-- Delayed and duplicate updates never issue duplicate commands.
option("fast")
locked()
assert(map.speedwalk(3724))
wait(2) locked()
assert(getDoors(3722).n==3)
expect("unlock north",true)
door("closed") door("closed")
assert(getDoors(3722).n==2)
wait(3)
expect("unlock north,open north",true)
door("open") door("open")
assert(getDoors(3722).n==1)
expect("unlock north,open north,north",true)
show(3723,{s=way(3722)},walk(3722,"n"))
expect("unlock north,open north,north,enter portal",true)
show(3724,{d=way(3725)},{kind="portal",from=0})
expect("unlock north,open north,north,enter portal",false)
for _,manual in ipairs({true,false}) do
 local function start()
  begin() locked()
  if manual then click("n") else assert(map.speedwalk(3723)) end
 end
 start() wait(.6) failure("You lack the key.") door("closed") wait(8)
 expect("unlock north",false)
 start() wait(7) door("closed") wait(1.01) door("open")
 expect("unlock north,open north",false)
 start() click("n") door("open") wait(.3)
 expect("unlock north,north",true)
 start() click("s") door("open")
 expect("unlock north,south",false)
 start() door("closed") locked() door("open")
 expect("unlock north,open north",false)
 start() show(3722,{n=way(3716,"closed")})
 expect("unlock north",false)
 start() show(3722,{n=way(nil,"sensed",{temporary=true})})
 expect("unlock north",false)
 start() option("cancel")
 expect("unlock north",true)
 option("stop") door("open")
 expect("unlock north",false)
 start() raiseEvent("sysDataSendRequest","look")
 raiseEvent("sysDataSendRequest","say east")
 expect("unlock north",true)
 raiseEvent("sysDataSendRequest","open west")
 expect("unlock north",false)
end

for _,a in ipairs({{kind="transfer"},{kind="recall"},walk(3700,"u"),walk(3710,"d"),
 {kind="climb",from=3700,direction="d"},{kind="portal",from=0}}) do
 begin() down() assert(map.speedwalk(3702))
 show(3701,{d=way(3702)},a)
 expect("down",false)
end
for _,cause in ipairs({"push","fall","flee","follow","walk","unknown"}) do
 begin() down() assert(map.speedwalk(3702))
 local a = walk(3700,"d")
 a.cause = cause
 show(3701,{d=way(3702)},a)
 if cause=="walk" then
  expect("down,down",true)
  show(3702,{},walk(3701,"d"))
  expect("down,down",false)
 else expect("down",false) end
end
begin() down()
assert(not map.speedwalk(9255))
assert(setRoomUserData(3701,"dd_gui.avoid","1"))
assert(not map.speedwalk(3702) and not map.speedwalk(3701))
click("d")
assert(commandsSoFar()=="down")
clearRoomUserDataItem(3701,"dd_gui.avoid")
addSpecialExit(3700,3702,"jump")
begin()
assert(map.speedwalk(3702))
expect("down",true)
assert(getSpecialExitsSwap(3700).jump==3702)
lockRoom(3702,true)
show(3701,{d=way(3702)},walk(3700,"d"))
expect("down",false)
lockRoom(3702,false)
assert(not map.speedwalk(3700))
begin() down() assert(map.speedwalk(3702))
lockExit(3701,"d",true)
show(3701,{d=way(3702)},walk(3700,"d"))
expect("down",false)
lockExit(3701,"d",false)
for _,pair in ipairs({{3710,3711},{3723,3724},{3737,3725}}) do
 begin() show(pair[1],{})
 lockSpecialExit(pair[1],pair[2],"enter portal",true)
 assert(not map.speedwalk(pair[2]))
 lockSpecialExit(pair[1],pair[2],"enter portal",false)
 assert(map.speedwalk(pair[2]))
 expect("enter portal",true)
end
begin() show(3710,{}) assert(map.speedwalk(3721))
show(3711,{n=way(3721)},{kind="portal",from=0,direction=yajl.null})
expect("enter portal,north",true)
begin() show(3710,{}) assert(map.speedwalk(3721))
show(3711,{n=way(3721)},{kind="transfer",from=0})
expect("enter portal",false)
-- A familiar number alone can't make a different generation valid.
begin() down() assert(map.speedwalk(3702))
event("Room","Info",{vnum=3701,visibility="visible",area="Fixture",area_id=3700,
 name="Changed",exit_details={d=way(3702)},arrival=walk(3700,"d"),
 map={mode="managed",area="school",generation=2}})
expect("down",false)
begin() show(3725,{d=way(nil)})
assert(not map.speedwalk(3001))
replay("pilots")
show(3725,{d=way(3001)})
assert(map.speedwalk(3001))
show(3001,{u=way(3725)},walk(3725,"d"),"midgaard")
expect("down",false)
-- The server's list uses the room number from this character's drawing.
do
 local savedCommands=commands
 begin()
 local box=Geyser.Container:new({name="LandmarkServer",x=2,y=5,width=430,height=155})
 local prevBox,prevMapper=DD_GUI.MapBox,DD_GUI.Mapper
 DD_GUI.MapBox,DD_GUI.Mapper=box,{resize=function() end}
 show(3001,{n=way(3054),s=way(3005),u=way(3725)},nil,"midgaard")
 local pins=DD_GUI.MapLandmarks
 pins.refresh(3001)
 pins.toggle()
 local panel=box.windowList["DD_GUI.Landmarks"]
 local function cell(i) return panel.windowList["DD_GUI.Landmarks."..i] end
 local row=cell(3)
 assert(row.pin.room==3005)
 local left={button="LeftButton"}
 local key=s.view.ids[3001]
 local confirmed=s.view.confirmed[key]
 s.view.confirmed[key]=nil
 row.doubleClickCallback(left)
 s.view.confirmed[key]=confirmed
 expect("",false)
 row.doubleClickCallback(left)
 expect("south",true)
 begin()
 cell(1).clickCallback(left)
 assert(cell(2).pin.room~=3001)
 pins.hide()
 cell(2).doubleClickCallback(left)
 expect("",false)
 box:hide()
 DD_GUI.MapBox,DD_GUI.Mapper=prevBox,prevMapper
 commands=savedCommands
end
assert(map.speedwalk(3725))
event("DDMap","Unavailable",{area="school",session=("a"):rep(32)})
expect("down,up",false)
assert(not getRoomExits(3001).up)
begin()
show(29953,{w=way(29954)},nil,"lemmings")
assert(map.speedwalk(29955))
show(29954,{u=way(29955)},walk(29953,"w"),"lemmings")
expect("west,up",true)
show(29955,{},walk(29954,"u"),"lemmings")
expect("west,up",false)

local function hint(w)
 show(29959,{u=w},nil,"lemmings")
end
begin()
show(29958,{n=way(29959)},nil,"lemmings")
assert(map.speedwalk(29959))
local layer=s.view.layers.lemmings
local renamed={}
for id,row in pairs(layer.rooms) do renamed[id]={unpack(row)} end
renamed[29959][8]="A new label"
s.view:commit("lemmings",{rooms=renamed,edges=layer.edges,pending=layer.pending,
 revision="12",layout="3"})
expect("north",true)
show(29959,{},walk(29958,"n"),"lemmings")
expect("north",false)
hint(way())
assert(getExitStubs1(29959)[1]==9)
hint(way(nil,"open",{unstable=true}))
assert(compass.way_label("u")=="~UP" and not next(getExitStubs1(29959)))
hint(way()) hint(nil)
assert(not next(getExitStubs1(29959)))
setExitStub(29959,"u",true)
hint(way()) hint(nil)
assert(getExitStubs1(29959)[1]==9)
begin()
show(29959,{s=way(29958,"locked")},nil,"lemmings")
click("s")
s.view:pause("lemmings")
expect("unlock south",false)
-- Exercise the weighted fallback when Mudlet prefers a custom command.
begin()
for _,n in ipairs({60000,60001,60002,60003}) do show(n,{},nil,"local") end
setExit(60000,60001,"n") setExit(60001,60003,"e")
setExit(60000,60002,"e") setExit(60002,60003,"n")
addSpecialExit(60000,60003,"jump")
show(60000,{n=way(60001),e=way(60002)},nil,"local")
setRoomWeight(60001,8) setRoomWeight(60002,4)
assert(getPath(60000,60003) and speedWalkDir[1]=="jump")
assert(map.speedwalk(60003))
assert(commandsSoFar()=="east",commandsSoFar())
begin()
setExitWeight(60000,"n",2)
assert(map.speedwalk(60003))
assert(commandsSoFar()=="north",commandsSoFar())
begin()
setRoomUserData(60001,"dd_gui.avoid","1")
assert(map.speedwalk(60003))
assert(commandsSoFar()=="east",commandsSoFar())
assert(getRoomWeight(60001)==8 and getExitWeights(60000).n==2 and getSpecialExitsSwap(60000).jump==60003)
-- A paused map must not swallow manual directions. Exercise both sets of
-- keypad bindings and the same callback the compass uses.
local press = assert(code:match("(function DD_GUI.compass_press.-)\n  for _, direction"))
assert(loadstring(press))()
compass.commands.nw,compass.commands.look,compass.commands.sw = "equipment","look","scan"
local function key(name)
 dofile(source.."src/keys/DD_GUI/"..name..".lua")
end
begin()
gmcp.Char.Vitals={position=8}
gmcp.Char.Worth={level=50}
show(3722,{n=way(3723)})
DD_GUI.map_on_hold=true
for _,name in ipairs({"Numpad8","Numpad6","Numpad2","Numpad4","Numpad9","Numpad3",
                      "North","East","South","West","Up","Down",
                      "Numpad7","Numpad5","Numpad1","Numpad7Home","Look","Numpad1End","Scan"}) do
 key(name)
end
assert(commandsSoFar()=="north,east,south,west,up,down,north,east,south,west,up,down,equipment,look,scan,equipment,look,scan,scan",commandsSoFar())
assert(not map.speedwalk(3723))
begin()
locked()
key("Numpad8")
key("Numpad8")
door("closed")
door("open")
expect("unlock north,open north,north",true)
show(3723,{s=way(3722)},walk(3722,"n"))
expect("unlock north,open north,north",false)
begin()
locked()
key("Numpad8")
failure("You lack the key.")
door("closed")
expect("unlock north",false)
begin()
locked()
gmcp.Char.Worth.level=106
key("Numpad8")
expect("north",true)
begin()
show(3722,{n=way(3723,"wall")})
key("North")
expect("",false)
DD_GUI.map_on_hold=false
gmcp.Char.Worth.level=50
begin()
locked()
s.view.waiting=true
key("North")
assert(commandsSoFar()=="unlock north")
assert(not map.speedwalk(3723))
s.view.waiting=false

begin() locked() click("n")
event("Room","Visibility",{visible=false})
wait(9)
expect("unlock north",false)
key("Numpad8")
expect("unlock north",false)
return "PASS compass, door confirmations, arrival causes, routes, locks, takeover and cancellation"
