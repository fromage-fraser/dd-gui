-- Pass "access" to map-pilot.lua from an empty portable test profile.
-- This runs the real receiver and native mapper with deterministic receipts.
local start,response,ready,sent = ...
local serial = 0
local function access(id)
        ready(id,32)
        local s = DD_GUI.MapSession
        assert(s.active and s.view.holdAccess and not DD_GUI.mapper_loaded)
        return s
end
local function sendList(s,rows,kind,action)
        serial = serial+1
        local data = ""
        for _,r in ipairs(rows) do data = data..yajl.to_string(r).."\n" end
        local msg = {session=gmcp.DDMap.Ready.session,id=string.format("%032x",serial),
                kind=kind or "access",area="",layout="0",revision=tostring(serial),
                rooms=0,links=0,areas=#rows,bytes=#data,pages=#data>0 and 1 or 0}
        local a,b = 1,0
        local content=table.concat({msg.session,msg.id,msg.kind,"","0",msg.revision},"|").."\n"..data
        for i=1,#content do
                a=(a+content:byte(i))%65521
                b=(b+a)%65521
        end
        local function packet(event,value) return s.receiver.packet(event,value or msg) end
        assert(packet("Begin"))
        if action=="interrupt" then return msg end
        if #data>0 and action~="drop" then
                local page={session=msg.session,id=msg.id,page=1,data=data}
                assert(packet("Page",page))
                assert(packet("Page",page))
        end
        msg.checksum=b*65536+a
        if action=="corrupt" then msg.checksum=msg.checksum+1 end
        if action then
                assert(not packet("End"))
                assert(sent[#sent]:find("DDMap.Repair",1,true))
                return
        end
        assert(packet("End"))
        assert(sent[#sent]:find("DDMap.Ack",1,true))
        assert(packet("End"))
end

local function drawing(gen,layout)
        return {rooms={
                [6000]={"r",6000,gen,0,0,0,0,"Edge",0,""},
                [6001]={"r",6001,1,1,0,0,0,"Trail",0,""}},
                edges={["6000w"]={"e",6000,"w",6001,1,"",0,0}},
                pending={},revision="1",layout=layout or "1"}
end
local school={"m","school","2"}
local all={school,{"m","haon","1"}}
start()
local s=access("1")
sendList(s,{school,{"l","haon","0"}})
assert(addRoom(6000))
setRoomUserData(6000,"dd_gui.map.local","1")
setRoomUserData(6000,"dd_gui.map.source","haon")
setRoomUserData(6000,"dd_gui.map.version","1")
setRoomUserData(6000,"personal.note","Local visit")
s.slot.areas.localEdits={["6000"]={private={}}}
local save=DD_GUI.MapStorage.save
DD_GUI.MapStorage.save=function() error("Injected failure at local adoption") end
sendList(s,all,nil,"save")
assert(s.view.holdAccess and roomExists(6000))
DD_GUI.MapStorage.save=save
sendList(s,all)
s.view:commit("haon",drawing(1))
assert(getRoomUserData(6000,"personal.note")=="Local visit")
assert(s.view:canWalk(6000,"w",6001) and not s.view:canWalk(6001,"e",6000))
setRoomUserData(6000,"personal.note","walk here")
setRoomUserData(6000,"dd_gui.avoid","1")
setRoomCoordinates(6000,18,27,1)
setRoomChar(6000,"X")
assert(s.save())
sendList(s,{},"list")
assert(s.view:canWalk(6000,"w",6001))
for _,why in ipairs({"drop","corrupt","duplicate"}) do
        sendList(s,why=="duplicate" and {school,school} or {school},nil,why)
        assert(roomExists(6000) and s.view.holdAccess and not s.view:canWalk(6000,"w",6001))
        sendList(s,all)
        assert(s.view:canWalk(6000,"w",6001))
end
local old=sendList(s,{school},nil,"interrupt")
assert(s.view.holdAccess and roomExists(6000))
raiseEvent("sysDisconnectionEvent")
raiseEvent("sysConnectionEvent")
start()
s=access("2")
s.receiver.packet("End",old)
assert(roomExists(6000) and s.view.holdAccess)
assert(not s.view:canWalk(6000,"w",6001))
sendList(s,{school})
assert(not roomExists(6000) and roomExists(3700) and s.slot.areas.retained.haon)
assert(not pcall(s.view.commit,s.view,"haon",drawing(1)))
assert(s.save())
response("refresh")
s=access("3")
sendList(s,all)
s.view:commit("haon",drawing(1))
assert(getRoomUserData(6000,"personal.note")=="walk here")
assert(getRoomUserData(6000,"dd_gui.avoid")=="1" and getRoomChar(6000)=="X")
local x,y,z=getRoomCoordinates(6000)
assert(x==18 and y==27 and z==1)
s.receiver.packet("Retry",{session=gmcp.DDMap.Ready.session,area="haon"})
assert(roomExists(6000) and not s.view:canWalk(6000,"w",6001))
s.view:commit("haon",drawing(1))
assert(s.view:canWalk(6000,"w",6001))
response("refresh")
s=access("4")
sendList(s,{{"m","haon","2"}})
assert(roomExists(3700) and not s.view:canWalk(3700,"n",3701))
assert(not roomExists(6000) and not pcall(s.view.commit,s.view,"haon",drawing(1)))
s.view:commit("haon",drawing(2,"2"))
assert(getRoomUserData(6000,"personal.note")~="walk here")
assert(getRoomUserData(6000,"dd_gui.avoid")~="1" and getRoomChar(6000)~="X")
assert(s.save())
response("refresh")
ready("5",0)
assert(not s.active and s.blocked and not DD_GUI.mapper_loaded)
return "PASS partial, duplicate, malformed and stale access, offline withdrawal, note, coordinates, Avoid, symbol, retry, revision, reuse and downgrade"
