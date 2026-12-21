-- DDMap 1 and DDMap.Delta 1. Keep receipts inside this login.
local json = require("yajl")
local function token(v)
  return type(v) == "string" and #v == 32 and v:match("^[a-f0-9]+$")
end
local function key(v)
  return type(v) == "string" and #v <= 64 and v:match("^[a-z0-9_-]+$")
end
local function integer(v, lo, hi)
  return type(v) == "number" and v >= lo and v <= hi and v == math.floor(v)
end
local function decimal(v)
  return type(v) == "string" and #v <= 20 and v:match("^%d+$")
     and (#v == 1 or v:sub(1,1) ~= "0")
     and (#v < 20 or v <= "18446744073709551615")
end
local function earlier(a,b)
  return #a < #b or (#a == #b and a < b)
end
local function checksum(h, data)
  local fields = h.base and {h.session,h.id,h.area,h.base,h.layout,h.revision}
    or {h.session,h.id,h.kind,h.area,h.layout,h.revision}
  local all = table.concat(fields,"|") .. "\n" .. data
  local a,b = 1,0
  for i=1,#all do
    a = (a + all:byte(i)) % 65521
    b = (b + a) % 65521
  end
  return b * 65536 + a
end

local function verify(h, data, old, preview)
  local gone, deleted = {}, {}
  local rooms, edges, areas, handles = {}, {}, {}, {}
  local nr, ne, na = 0,0,0
  local pos = 1
  while pos <= #data do
    local last = assert(data:find("\n",pos,true))
    local row = data:sub(pos,last-1)
    assert(row:sub(1,1) == "[" and row:sub(-1) == "]")
    local r = json.to_value(row)
    pos = last + 1
    if old and r[1] == "d" then
      assert(#r == 3 and integer(r[2],1,2147483647) and type(r[3]) == "string" and r[3]:match("^[neswud]$"))
      local k = r[2] .. r[3]
      assert((old.edges[k] or old.pending[k]) and not deleted[k])
      deleted[k] = true
    elseif old and r[1] == "x" then
      assert(#r == 3 and old.rooms[r[2]] and old.rooms[r[2]][3] == r[3] and not gone[r[2]])
      gone[r[2]] = true
    elseif h.kind == "access" then
      assert(#r==3 and key(r[2]) and not areas[r[2]] and decimal(r[3]))
      assert((r[1]=="l" and r[3]=="0") or (r[1]=="m" and r[3]~="0" and tonumber(r[3])<=2147483647))
      areas[r[2]],na = r,na+1
    elseif r[1] == "a" then
      assert(h.kind == "list" and #r == 4 and key(r[2]) and type(r[3]) == "string" and token(r[4]))
      assert(not areas[r[2]] and not handles[r[4]])
      areas[r[2]], handles[r[4]], na = r, true, na+1
    elseif r[1] == "r" then
      assert((old or h.kind == "area") and #r == 10 and not rooms[r[2]])
      assert(integer(r[2],1,2147483647) and integer(r[3],1,2147483647))
      for j=4,6 do assert(integer(r[j],-1000000,1000000)) end
      assert(integer(r[7],0,255) and type(r[8]) == "string" and integer(r[9],0,1)
        and type(r[10]) == "string")
      rooms[r[2]], nr = r, nr+1
    else
      assert((r[1] == "e" or (r[1]=="p" and preview)) and (old or h.kind == "area") and integer(r[2],1,2147483647))
      assert(type(r[3]) == "string" and r[3]:match("^[neswud]$"))
      assert(integer(r[4],1,2147483647) and integer(r[5],1,2147483647))
      assert(r[6] == "" or (key(r[6]) and r[6] ~= h.area))
      if #r ~= 6 then
        assert(r[6] == "" and #r >= 9 and #r <= 137 and #r % 2 == 1)
        for j=7,9 do assert(integer(r[j],0,1)) end
        for j=10,#r do assert(integer(r[j],-1000000,1000000)) end
      end
      local k = r[2] .. r[3]
      assert(not edges[k])
      edges[k],ne = r,ne+1
    end
  end
  if old then
    -- Merge into new tables. A rejected batch cannot alter a saved copy.
    for _,set in ipairs({old.edges,old.pending}) do
      for k,e in pairs(set) do
        assert(not (edges[k] and deleted[k]))
        if not deleted[k] and not edges[k] then edges[k] = e end
      end
    end
    for k,r in pairs(old.rooms) do
      assert(not rooms[k] or (not gone[k] and rooms[k][3] == r[3]))
      if not gone[k] and not rooms[k] then rooms[k] = r end
    end
  else
    assert(nr == h.rooms and ne == h.links and na == h.areas)
  end
  local pending = {}
  for k,e in pairs(edges) do
    assert(rooms[e[2]])
    if e[6] == "" then
      assert(rooms[e[4]] and rooms[e[4]][3] == e[5])
    else
      -- Hold this direction until the matching remote generation is available.
      pending[k] = e
    end
  end
  for k in pairs(pending) do edges[k] = nil end
  return {session=h.session,id=h.id,revision=h.revision,layout=h.layout,rooms=rooms,edges=edges,pending=pending,areas=areas}
end


local function same(a,b)
  for k,v in pairs(a) do if b[k] ~= v then return false end end
  for k,v in pairs(b) do if a[k] ~= v then return false end end
  return true
end

local receiver = {}
DD_GUI.MapReceiver = receiver

function receiver.new(session, draw, send)
  local stage, target, timeout
  local seen, store, blocked = {}, {}, {}
  local self = {copies=store, blocked=blocked}
  local function discard()
    if timeout then killTimer(timeout) end
    stage, timeout = nil,nil
  end
  self.close = discard

  local function fail(h,err)
    discard()
    self.error = tostring(err)
    if not h or not token(h.id) then return end
    local area = h.area
    if h.kind=="access" and draw.requiresAccess then
      draw:hold()
      send(self.repairing and "Cancel" or "Repair",h.id)
      self.repairing = true
      return
    end
    if area ~= "" and not key(area) then return send("Cancel",h.id) end
    local retry = not blocked[area]
    blocked[area] = true
    draw:pause(area)
    send(retry and "Repair" or "Cancel",h.id)
    if not retry then cecho("<yellow>Map update paused. Try ddmap refresh.<reset>\n") end
  end

  local function accept(h,copy,msg)
    if h.kind == "access" then
      draw:permissions(copy.areas)
      self.repairing = nil
    elseif h.kind == "list" then
      draw:directory(copy.areas)
    else
      draw:commit(h.area,copy)
    end
    self.error = nil
    copy.last = msg
    store[h.area],blocked[h.area] = copy,nil
    discard()
    send("Ack",h.id)
  end
  local function receive(event,msg)
    target = stage and stage.h
    if event == "Retry" and draw.requiresAccess then
      if key(msg.area) and draw.allowed and draw.allowed[msg.area] then
        draw:pause(msg.area)
        blocked[msg.area] = true
        cecho("<yellow>Map update paused. Use ddmap refresh if it doesn't recover.<reset>\n")
      end
      return
    end
    if event == "Unavailable" and draw.requiresAccess then return end
    if event == "Unavailable" then
      if key(msg.area) then
        blocked[msg.area] = true
        if stage and stage.h.area == msg.area then discard() end
        draw:pause(msg.area)
        draw:withdraw(msg.area)
      end
      return
    end
    assert(token(msg.id))
    if event == "Cancel" then
      if stage and stage.h.id == msg.id then discard() end
      return
    end
    if event == "Delta" or event == "End" then
      if stage and msg.id ~= stage.h.id and not seen[msg.id] then error("Interleaved map updates") end
      local old = store[msg.area]
      if old and old.session == session and old.id == msg.id then
        target = msg
        assert(same(msg,old.last) and not blocked[msg.area])
        return send("Ack",msg.id)
      end
      if event == "Delta" then
        if seen[msg.id] then return end
        target = msg
        assert(not stage and key(msg.area) and token(msg.base))
        seen[msg.id] = true
        assert(old and old.session == session and old.id == msg.base and not blocked[msg.area])
        assert(decimal(msg.layout) and not earlier(msg.layout,old.layout))
        assert(decimal(msg.revision) and not earlier(msg.revision,old.revision))
        assert(type(msg.data) == "string" and #msg.data <= 3072 and msg.data:sub(-1) == "\n" and not msg.data:find("[^\n -~]"))
        assert(msg.kind == nil and msg.checksum == checksum(msg,msg.data))
        return accept(msg,verify(msg,msg.data,old,draw.slot and draw.slot.preview),msg)
      end
    end
    if event == "Begin" then
      if seen[msg.id] then
        if stage and stage.h.id == msg.id then assert(same(stage.h,msg)) end
        return
      end
      assert(not stage)
      target = msg
      seen[msg.id] = true
      assert(integer(msg.pages,0,128) and integer(msg.bytes,0,3072*msg.pages))
      assert(integer(msg.areas,0,512) and integer(msg.rooms,0,65536) and integer(msg.links,0,msg.rooms*6))
      assert(msg.base == nil and decimal(msg.layout) and decimal(msg.revision))
      if msg.kind=="access" then
        assert(draw.requiresAccess)
        draw:hold()
      end
      assert(((msg.kind == "list" or msg.kind=="access") and msg.area == "" and msg.layout == "0" and msg.rooms == 0)
          or (msg.kind == "area" and key(msg.area) and msg.layout ~= "0" and msg.areas == 0 and msg.rooms > 0))
      local previous = store[msg.area]
      assert(not previous or previous.session ~= session or
        (not earlier(msg.revision,previous.revision) and not earlier(msg.layout,previous.layout)))
      stage = {h=msg,parts={},bytes=0}
      timeout = tempTimer(45,function()
        if stage and stage.h == msg then fail(msg,"Incomplete map") end
      end)
      return
    end
    if not stage or msg.id ~= stage.h.id then
      if event == "End" and (key(msg.area) or msg.kind=="access") and not seen[msg.id] then
        target = msg
        error("missing Begin")
      end
      return
    end
    local h,parts = stage.h,stage.parts
    if event == "Page" then
      assert(integer(msg.page,1,h.pages) and type(msg.data) == "string" and msg.data:sub(-1) == "\n")
      assert(not msg.data:find("[^\n -~]"))
      if parts[msg.page] then
        assert(parts[msg.page] == msg.data)
      else
        assert(msg.page == #parts+1)
        stage.bytes = stage.bytes + #msg.data
        assert(#msg.data <= 3072 and stage.bytes <= h.bytes)
        parts[msg.page] = msg.data
      end
      return
    end
    assert(event == "End" and #parts == h.pages)
    for k,v in pairs(h) do assert(msg[k] == v) end
    local data = table.concat(parts)
    assert(#data == h.bytes and msg.checksum == checksum(h,data))
    return accept(h,verify(h,data,nil,draw.slot and draw.slot.preview),msg)
  end

  function self.packet(event, data)
    if type(data) ~= "table" or data.session ~= session then return end
    -- Mudlet reuses the GMCP tables. Hold a private copy of the flat fields.
    local msg = {}
    for k,v in pairs(data) do msg[k] = v end
    local ok,err = pcall(receive,event,msg)
    if not ok then fail(target,err) end
    return ok
  end
  return self
end
