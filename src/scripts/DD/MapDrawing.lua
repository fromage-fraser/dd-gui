
local store = DD_GUI.MapStorage
local drawing = {}
DD_GUI.MapDrawing = drawing

local directions = {n="north",s="south",e="east",w="west",u="up",d="down"}
local tag = "dd_gui.map."
local function same(a,b)
  if a == b then return true end
  if type(a) ~= "table" or type(b) ~= "table" then return false end
  for k,v in pairs(a) do if not same(v,b[k]) then return false end end
  for k in pairs(b) do if a[k] == nil then return false end end
  return true
end

local function copy(t)
  local result = {}
  for k,v in pairs(t or {}) do result[k] = type(v)=="table" and copy(v) or v end
  return result
end

local function point(n) return {getRoomCoordinates(n)} end
local function cell(p) return table.concat(p,":") end
local function owner(n)
  if roomExists(n) then
    local k = getRoomUserData(n,tag.."area")
    if k and k ~= "" then return k,tonumber(getRoomUserData(n,tag.."generation")) end
  end
end

local function starter(n)
  return n >= 3700 and n <= 3737 and n ~= 3727 and getMapUserData("dd_gui.mud_school_vnums") == "1"
end

local function matches(area,r)
  local k,gen = owner(r[2])
  return (k == area and gen == r[3]) or
    (area=="school" and r[3]==1 and starter(r[2]) and roomExists(r[2]))
end

local function field(edit,key,actual)
  if edit[key] ~= nil and not same(actual,edit[key]) then edit.private[key] = true end
  if edit.private[key] then edit[key] = actual end
  return not edit.private[key]
end

local function capture(n,e)
  field(e,"xyz",point(n))
  field(e,"name",getRoomName(n))
  field(e,"env",getRoomEnv(n))
  field(e,"symbol",getRoomChar(n))
  field(e,"ink",{getRoomCharColor(n)})
  e.weight,e.locked = getRoomWeight(n),roomLocked(n)
  e.notes = getAllRoomUserData(n)
  e.costs = getExitWeights(n)
end

-- Native edits are reversible until the area record has been sealed.
local function change(tx,undo)
  tx[#tx+1] = undo
end

local function free(used,p)
  if not used[cell(p)] then return p end
  for radius=1,64 do
    for dx=-radius,radius do
      for dy=-radius,radius do
        if math.max(math.abs(dx),math.abs(dy)) == radius then
          local q = {p[1]+dx,p[2]+dy,p[3]}
          if not used[cell(q)] then return q end
        end
      end
    end
  end
  error("No free cell on this floor")
end

local function positions(a,rows,edits,retire)
  local used, order, fixed = {}, {}, {}
  for _,n in pairs(getAreaRooms(a) or {}) do
    if not retire[n] and not rows[n] then used[cell(point(n))] = true end
  end
  for n,r in pairs(rows) do
    local e = edits[tostring(n)]
    local goal = {r[4],r[5],r[6]}
    if e.private.xyz then
      assert(not used[cell(e.xyz)],"Two personal positions overlap")
      used[cell(e.xyz)] = true
    else
      -- Give unchanged rooms priority over incoming moves.
      if same(e.xyz,goal) then fixed[n] = true end
      order[#order+1] = n
    end
  end
  table.sort(order,function(l,r)
    if fixed[l] ~= fixed[r] then return fixed[l] == true end
    return l < r
  end)
  -- Reserve all free official cells before looking for alternatives.
  local displaced = {}
  for _,n in ipairs(order) do
    local e,r = edits[tostring(n)],rows[n]
    local goal = {r[4],r[5],r[6]}
    e.xyz,e.displaced = goal,nil
    if used[cell(goal)] then displaced[#displaced+1] = e else used[cell(goal)] = true end
  end
  for _,e in ipairs(displaced) do
    e.xyz,e.displaced = free(used,e.xyz),true
    used[cell(e.xyz)] = true
  end
end

local function paintRoom(tx,a,k,r,e,replay,adopt)
  local n = r[2]
  local fresh = not roomExists(n)
  if fresh then
    assert(addRoom(n))
    change(tx,function() assert(deleteRoom(n)) end)
    assert(setRoomArea(n,a))
    assert(setRoomUserData(n,tag.."area",k))
    assert(setRoomUserData(n,tag.."generation",tostring(r[3])))
  end
  if adopt then
    local before = getRoomArea(n)
    change(tx,function()
      assert(setRoomArea(n,before))
      clearRoomUserDataItem(n,tag.."area")
      clearRoomUserDataItem(n,tag.."generation")
      setRoomUserData(n,tag.."local","1")
    end)
    if before~=a then assert(setRoomArea(n,a)) end
    assert(setRoomUserData(n,tag.."area",k))
    assert(setRoomUserData(n,tag.."generation",tostring(r[3])))
    clearRoomUserDataItem(n,tag.."local")
  end
  assert(matches(k,r) and getRoomArea(n)==a,"Unconfirmed room number")
  local function set(get,put,value)
    local old = get(n)
    if value ~= nil and old ~= value then
      change(tx,function() put(n,old) end)
      put(n,value)
      assert(get(n)==value,"Native room field rejected")
    end
  end
  local old = point(n)
  if not same(old,e.xyz) then
    change(tx,function() setRoomCoordinates(n,unpack(old)) end)
    assert(setRoomCoordinates(n,unpack(e.xyz)))
    assert(same(point(n),e.xyz),"Native placement failed")
  end
  set(getRoomName,setRoomName,e.name)
  set(getRoomEnv,setRoomEnv,e.env)
  if replay then
    for key,value in pairs(e.notes or {}) do setRoomUserData(n,key,value) end
    if e.weight then setRoomWeight(n,e.weight) end
    if e.locked ~= nil then lockRoom(n,e.locked) end
    if e.symbol then setRoomChar(n,e.symbol) end
    if e.ink then setRoomCharColor(n,unpack(e.ink)) end
  end
  if fresh then
    e.symbol,e.ink = getRoomChar(n),{getRoomCharColor(n)}
  end
end

local pins = DD_GUI.MapLandmarks

local function caption(tx,a,e,title,number)
  local l = e.label
  if l then
    if not pins.matches(a,l) then
      e.label,e.private.label = nil,true
      return
    end
    if number and l.text==tostring(number) and e.xyz[1]+0.26==l.x
       and e.xyz[2]+0.76==l.y and e.xyz[3]==l.z then
      l.title = title
      return
    end
    tx.cleanup[#tx.cleanup+1] = function() deleteMapLabel(a,l.id) end
    e.label = nil
  end
  if number and not e.private.label then
    local label = pins.create(a,e.xyz,number,title)
    change(tx,function() deleteMapLabel(a,label.id) end)
    e.label = label
  end
end

local function nativeExit(n,d)
  return (getRoomExits(n) or {})[directions[d]]
end

local function link(tx,n,d,to)
  local old = nativeExit(n,d)
  if old == to then return end
  local weight = getExitWeights(n)[d]
  local door = getDoors(n)[d]
  local key = "dd_gui.stub."..d
  local stub = to and not old and getRoomUserData(n,key)=="1"
  change(tx,function()
    setExit(n,old or -1,d)
    if stub then
      setExitStub(n,d,true)
      setRoomUserData(n,key,"1")
    end
    if weight then setExitWeight(n,d,weight) end
    if door then setDoor(n,d,door) end
  end)
  assert(setExit(n,to or -1,d))
  assert(nativeExit(n,d)==to,"Exit rejected")
  if stub then clearRoomUserDataItem(n,key) end
  if n==3725 and d=="d" and starter(n) and not to and old then
    setExitStub(n,d,true)
    setRoomUserData(n,key,"1")
    change(tx,function()
      setExitStub(n,d,false)
      clearRoomUserDataItem(n,key)
    end)
  end
end

-- Only replace a line if it is still the one we drew. Mudlet keeps
-- the bends in absolute map coordinates, even when an endpoint moves.
local function inkLine(n,d,spec)
  if not spec then return end
  assert(addCustomLine(n,spec.points,d,spec.style,spec.colour,true))
  spec.drawn = assert(getCustomLines(n)[d])
end

-- A wrap still has a real destination for walking. Draw a short arrow
-- towards the edge instead of a line across the rooms in between.
local compass = {"n","e","s","w"}
local step = {n={0,1},e={1,0},s={0,-1},w={-1,0}}
local function artwork(tx,n,d,edit,edge,target)
  local key = "line."..d
  local old = edit[key]
  local level = edge and edit.xyz[3]==target[3]
  local bent = level and #edge>9 and edge[7]==0
  local wrap = level and edge[7]==1 and step[d]
  if not old and not bent and not wrap then return end
  local actual = getCustomLines(n)[d]
  if edit.private[key] or (old and not same(actual,old.drawn)) or (actual and not old) then
    edit.private[key],edit[key] = true,nil
    return
  end
  local spec
  if bent or wrap then
    local x,y,z = unpack(edit.xyz)
    local points = {edit.xyz}
    if wrap then
      points[2] = {x+wrap[1]*0.65,y+wrap[2]*0.65,z}
    else
      -- DD4 sends half-square offsets from the source, already north-up.
      for i=10,#edge,2 do
        points[#points+1] = {x+edge[i]/2,y+edge[i+1]/2,z}
      end
      points[#points+1] = target
    end
    spec = {points=points,style=edge[8]==1 and "dash line" or "solid line",
            colour=edge[9]==1 and {255,221,143} or {184,173,143}}
    if old and same(spec.points,old.points) and spec.style==old.style and same(spec.colour,old.colour) then return end
  end
  change(tx,function()
    if getCustomLines(n)[d] then removeCustomLine(n,d) end
    inkLine(n,d,old)
  end)
  if old then assert(removeCustomLine(n,d)) end
  inkLine(n,d,spec)
  edit[key] = spec
end

local function flatten(area,c)
  local data = {area=area,layout=c.layout,revision=c.revision,rooms={},links={}}
  for _,r in pairs(c.rooms) do data.rooms[#data.rooms+1]=r end
  for _,set in ipairs({c.edges,c.pending}) do
    for _,r in pairs(set) do data.links[#data.links+1]=r end
  end
  return data
end

local function index(data)
  local layer = {rooms={},edges={},pending={},layout=data.layout,revision=data.revision}
  for _,r in ipairs(data.rooms) do layer.rooms[r[2]]=r end
  for _,r in ipairs(data.links) do
    local dest = r[6]=="" and layer.edges or layer.pending
    dest[r[2]..r[3]]=r
  end
  return layer
end

function drawing.new(slot,session,recovery)
  local view = {layers={},confirmed={},names={},conflicts={},ids={},slot=slot}
  local layers,confirmed = view.layers,view.confirmed
  slot.areas.drawings = slot.areas.drawings or {}
  for k,data in pairs(slot.areas.drawings) do layers[k]=index(data) end

  local function localRoom(n)
    return roomExists(n) and not view.ids[n] and not owner(n) and
      getRoomUserData(n,tag.."local")=="1"
  end

  local original = {school=true,midgaard=true,gloomy=true,lemmings=true,abyss=true}
  local function endpoint(n)
    if not view.requiresAccess then return true end
    if view.holdAccess or not view.allowed then return false end
    if starter(n) then return view.allowed.school~=nil and not view.paused.school end
    local k = view.ids[n] or owner(n)
    local row = view.allowed[k or getRoomUserData(n,tag.."source")]
    if not row or view.paused[row[2]] then return false end
    if k then return row[1]=="m" and confirmed[k] and layers[k] and layers[k].layout==row[3] end
    return row[1]=="l" and localRoom(n)
  end
  function view:accepts(hint)
    if not self.requiresAccess then return true end
    if self.holdAccess or not self.allowed or type(hint)~="table" then return false end
    local row = self.allowed[hint.area]
    return row and not self.paused[hint.area] and
      ((hint.mode=="managed" and row[1]=="m") or (hint.mode=="local" and row[1]=="l"))
  end
  local function usable(k,n,gen)
    if view.requiresAccess and not endpoint(n) then return false end
    if localRoom(n) and not layers[k] then
      return getRoomUserData(n,tag.."source")==k and tonumber(getRoomUserData(n,tag.."version"))==gen
    end
    local r = confirmed[k] and layers[k] and layers[k].rooms[n]
    return r and not view.conflicts[n] and gen==r[3] and matches(k,r)
  end

  function view:canWalk(n,d,to)
    if self.busy or self.waiting or not endpoint(n) or not endpoint(to) then return false end
    if self.withdrawn then
      local function stopped(id)
        if starter(id) then return self.withdrawn.school end
        return self.withdrawn[self.ids[id] or owner(id) or getRoomUserData(id,tag.."source")]
      end
      if stopped(n) or stopped(to) then return false end
    end
    if starter(n) and starter(to) then
      return (directions[d] and DD_GUI.school_exit(n,d,to)) or (d=="enter portal" and DD_GUI.school_portal(n,to))
    end
    if self.conflicts[n] or self.conflicts[to] then return false end
    local k = self.ids[n] or owner(n)
    if not k then
      if not directions[d] or not (localRoom(n) or starter(n)) then return false end
      local target = self.ids[to] or owner(to)
      return starter(to) or localRoom(to) or
        (target and confirmed[target] and layers[target].rooms[to] and matches(target,layers[target].rooms[to]))
    end
    local c = confirmed[k] and layers[k]
    local edge = c and (c.edges[n..d] or c.pending[n..d])
    return edge and edge[1]=="e" and c.rooms[n] and matches(k,c.rooms[n]) and edge[4]==to and
      usable(edge[6]=="" and k or edge[6],to,edge[5])
  end

  function view:managedArea(a)
    if a==getRoomArea(3700) and starter(3700) then return true end
    return (getAreaUserData(a,tag.."area") or "") ~= ""
  end

  function view:directory(list)
    self.handles = {}
    for k,row in pairs(list) do
      self.names[k],self.handles[k] = row[3],row[4]
    end
    if self.listRequested then
      local names = {}
      for k in pairs(list) do names[#names+1] = k end
      table.sort(names)
      cecho("<white>Available drawings: "..table.concat(names,", ").."<reset>\n")
      self.listRequested = nil
    end
  end

  local function areaNumber(tx,k,rows)
    if k=="school" and starter(3700) then return getRoomArea(3700) end
    local areas = getAreaTable()
    for _,a in pairs(areas) do
      if getAreaUserData(a,tag.."area")==k then return a end
    end
    if not next(rows) then return end
    local name = view.names[k] or k
    if areas[name] then name = name.." [DDMap "..k.."]" end
    assert(not areas[name],"Area name conflict")
    local a = assert(addAreaName(name))
    change(tx,function() if not next(getAreaRooms(a) or {}) then deleteArea(a) end end)
    assert(setAreaUserData(a,tag.."area",k))
    return a
  end

  -- Recheck incoming crossings too. Other areas' interior exits are untouched.
  local function crossings(tx,changed)
    for k,c in pairs(layers) do
      for _,e in pairs(c.pending) do
        if (not changed or k==changed or e[6]==changed) and matches(k,c.rooms[e[2]]) then
          local to = confirmed[k] and usable(e[6],e[4],e[5]) and e[4] or nil
          local actual = nativeExit(e[2],e[3])
          if not actual or actual==e[4] then link(tx,e[2],e[3],to) end
        end
      end
    end
  end

  -- An area without a drawing can still be the other end of a
  -- confirmed crossing. Never infer the opposite direction.
  function view:localRoom(info,hint)
    local n = info.vnum
    if type(hint)=="table" and hint.mode=="local" and hint.area and hint.generation then
      setRoomUserData(n,tag.."source",hint.area)
      setRoomUserData(n,tag.."version",tostring(hint.generation))
      crossings({},hint.area)
    end
  end

  local function arrival(info)
    local a = info.arrival
    if not a or a.kind~="walk" then return end
    local n,d = tonumber(a.from),a.direction
    if n and directions[d] and (localRoom(n) or (starter(n) and not view.ids[n]))
      and not nativeExit(n,d) then link({},n,d,info.vnum) end
  end

  local function refresh()
    if view.timer then return end
    view.timer = tempTimer(0.04,function()
      view.timer = nil
      if session.view == view and session.active and not DD_GUI.room_withheld then
        pins.refresh()
        updateMap()
      end
    end)
  end

  function view:pause(k)
    if k=="" then return end
    if self.requiresAccess then
      self.paused[k] = true
      if self.hint and self.hint.area==k then session.cover() end
    end
    confirmed[k] = nil
    if session.stopWalk then session.stopWalk(k) end
    if type(self.hint)=="table" and self.hint.area==k then self.waiting = true end
  end

  local function invalidate(k,c,old)
    if not old or not session.stopWalk then return end
    for id,r in pairs(old.rooms) do
      if not c.rooms[id] or c.rooms[id][3]~=r[3] then session.stopWalk(k) return end
    end
    for _,set in ipairs({old.edges,old.pending}) do
      for dir,e in pairs(set) do
        if not same(e,c.edges[dir] or c.pending[dir]) then session.stopWalk(k) return end
      end
    end
  end

  local function install(k,c,recovered,follow,withdrawal)
    assert(store.matches(slot),"Map changed before applying a drawing")
    assert(not view.busy)
    local old,prior = layers[k],confirmed[k]
    local previous = slot.personal[k] or {}
    local edits = recovered and recovered.edits or copy(previous)
    local retire,rows,adopt,tx = {},{},{},{cleanup={}}
    local destructive = false
    if old then
      for _,set in ipairs({old.edges,old.pending}) do
        for dir,e in pairs(set) do
          local nextEdge = c.edges[dir] or c.pending[dir]
          if (not nextEdge or nextEdge[4]~=e[4]) and roomExists(e[2]) and
              ((getCustomLines(e[2]) or {})[e[3]] or getExitWeights(e[2])[e[3]]) then
            destructive = true
          end
        end
      end
      for n,r in pairs(old.rooms) do
        if not c.rooms[n] or c.rooms[n][3]~=r[3] then
          if previous[tostring(n)] and matches(k,r) and not starter(n) then retire[n],destructive = true,true end
          if not recovered and edits[tostring(n)] and edits[tostring(n)].generation==r[3] then
            if withdrawal and retire[n] then
              -- Hide the drawing but keep this generation's personal choices.
              local e = edits[tostring(n)]
              capture(n,e)
              e.withdrawn,e.label = true,nil
            else
              edits[tostring(n)] = nil
            end
          end
        end
      end
    end
    for n,r in pairs(c.rooms) do
      local id = tostring(n)
      -- A locally learned room can gain its first drawing later. Require
      -- both parts of the server identity before taking over its layout.
      adopt[n] = localRoom(n) and getRoomUserData(n,tag.."source")==k and
                 tonumber(getRoomUserData(n,tag.."version"))==r[3]
      if not adopt[n] and not retire[n] and roomExists(n) and (not matches(k,r) or
         (not starter(n) and (not old or not old.rooms[n] or not previous[id]))) then
        view.conflicts[n] = k
      elseif not (k=="school" and starter(n)) then
        local edit = edits[id]
        if not edit or edit.generation~=r[3] then
          edit = {generation=r[3],private={}}
          edits[id] = edit
          if adopt[n] then
            local prior = slot.areas.localEdits and slot.areas.localEdits[id]
            if prior then
              edit = copy(prior)
              edit.generation = r[3]
              edits[id] = edit
            end
            capture(n,edit)
            edit.notes[tag.."local"] = nil
          else
            assert(retire[n] or not roomExists(n),"Missing drawing baseline")
          end
        elseif not recovered and roomExists(n) then capture(n,edit) end
        if follow==n then edit.private.xyz = nil end
        if not edit.private.name then edit.name = r[8] end
        if not edit.private.env then edit.env = session.environment(r[7],r[9]) end
        rows[n] = r
      end
    end
    local data = flatten(k,c)
    local backup
    if destructive and slot.path and not recovered then
      store.save(slot)
      backup = slot.file
    end

    local function apply()
      local a = areaNumber(tx,k,rows)
      if next(rows) then positions(a,rows,edits,retire) end
      -- Prepare the file before touching rooms. A pending record is never replayed.
      local publish
      if not recovered then publish = store.stage(slot,{data=data,edits=edits}) end
      local captions = {}
      if old then
        for _,set in ipairs({old.edges,old.pending}) do
          for dir,e in pairs(set) do
            local n,d = e[2],e[3]
            local nextEdge = c.edges[dir] or c.pending[dir]
            if matches(k,old.rooms[n]) and not (starter(n) and starter(e[4])) and
               (not nextEdge or nextEdge[4]~=e[4] or nextEdge[5]~=e[5] or nextEdge[6]~=e[6]) and
               nativeExit(n,d)==e[4] then
              if rows[n] and not retire[n] then artwork(tx,n,d,edits[tostring(n)]) end
              link(tx,n,d,nil)
            end
          end
        end
      end
      -- Mudlet drops incoming links automatically when a room goes away.
      -- Detach the school's learned stair first so it gets its stub back.
      local stair = layers.school and layers.school.pending["3725d"]
      if retire[3001] and stair and stair[4]==3001 and starter(3725) and
         nativeExit(3725,"d")==3001 then link(tx,3725,"d",nil) end
      for n in pairs(retire) do
        local edit = previous[tostring(n)]
        if edit and edit.label then caption(tx,getRoomArea(n),copy(edit),"") end
        assert(deleteRoom(n))
      end
      for n,r in pairs(rows) do
        local e = edits[tostring(n)]
        paintRoom(tx,a,k,r,e,recovered or e.withdrawn,adopt[n])
      end
      for _,e in pairs(c.edges) do
        local n,d,to = e[2],e[3],e[4]
        if not (starter(n) and starter(to)) and (rows[n] or starter(n)) and
           (rows[to] or starter(to)) and matches(k,c.rooms[n]) and matches(k,c.rooms[to]) then
          link(tx,n,d,to)
          if rows[n] and rows[to] then
            local edit = edits[tostring(n)]
            if recovered then
              local before = previous[tostring(n)]
              edit["line."..d] = before and before["line."..d]
            end
            artwork(tx,n,d,edit,e,edits[tostring(to)].xyz)
          end
          local floor = c.rooms[to][6]
          if rows[n] and step[d] and (e[7]==1 or c.rooms[n][6]~=floor) then
            captions[n] = captions[n] or {}
            local where = c.rooms[n][6]==floor and (" → "..to) or (" to floor "..floor)
            captions[n][d] = d:upper()..where
          end
        end
      end
      layers[k],confirmed[k] = c,not recovered
      crossings(tx,k)
      for n,r in pairs(rows) do
        local e = edits[tostring(n)]
        local text = r[10]
        if captions[n] then
          -- A corner can have two wraps. Keep the key stable across updates.
          local exits = {}
          for _,d in ipairs(compass) do
            if captions[n][d] then exits[#exits+1] = captions[n][d] end
          end
          text = (text=="" and "" or text.." / ")..table.concat(exits," · ")
        end
        if recovered or e.withdrawn then
          if recovered then e.label = previous[tostring(n)] and previous[tostring(n)].label end
          e.withdrawn = nil
          for d,w in pairs(e.costs or {}) do if directions[d] and nativeExit(n,d) then setExitWeight(n,d,w) end end
        end
        captions[n] = text
      end
      local numbers = pins.numbers(edits,captions)
      for n in pairs(rows) do
        local e = edits[tostring(n)]
        caption(tx,a,e,captions[n],numbers[n])
        if e.displaced then setRoomUserData(n,tag.."displaced","1")
        else clearRoomUserDataItem(n,tag.."displaced") end
      end
      if publish then publish() end
    end
    view.busy = true
    local ok,err = pcall(apply)
    if not ok then
      layers[k],confirmed[k] = old,prior
      local restored = true
      if backup then restored = pcall(store.restore,slot)
      else
        for i=#tx,1,-1 do if not pcall(tx[i]) then restored=false end end
      end
      view.busy = nil
      if not restored or (destructive and not backup) then session.rebuildRequired() end
      error(err)
    end
    for _,cleanup in ipairs(tx.cleanup) do pcall(cleanup) end
    view.busy = nil
    if old then for n in pairs(old.rooms) do if view.ids[n]==k then view.ids[n]=nil end end end
    for n,r in pairs(c.rooms) do
      view.ids[n] = k
      if rows[n] then view.conflicts[n] = nil end
      if adopt[n] and slot.areas.localEdits then slot.areas.localEdits[tostring(n)] = nil end
    end
    slot.areas.drawings[k],slot.personal[k] = data,edits
    invalidate(k,c,old)
    if not recovered then
      refresh()
      if slot.path then session.checkpoint() end
    end
  end

  function view:withdraw(k)
    if layers[k] and next(layers[k].rooms) then
      install(k,{rooms={},edges={},pending={},revision="0",layout="0"},nil,nil,true)
      confirmed[k] = nil
    end
  end

  function view:hold()
    self.holdAccess = true
    self.paused = self.paused or {}
    if DD_GUI.travel then DD_GUI.travel:stop() end
    session.cover()
  end

  -- A complete access receipt is the only list that can retire a drawing.
  -- We can reuse personal settings on the same generation after a new Get.
  function view:permissions(rows)
    assert(self.requiresAccess and self.holdAccess)
    local cache = slot.areas
    cache.retained = cache.retained or {}
    for k,row in pairs(rows) do
      if row[1]=="m" and not original[k] then store.requireAccess(slot) end
    end
    for k,c in pairs(layers) do
      local row = rows[k]
      if not row or row[1]~="m" or c.layout~=row[3] then
        if next(c.rooms) then cache.retained[k] = cache.drawings[k] end
        self:withdraw(k)
      end
    end
    -- Only rooms this mapper created and tagged belong to it. A first
    -- publication can replace a previously local area while we are offline.
    local edits = cache.localEdits or {}
    local removing = {}
    for id,edit in pairs(edits) do
      local n = tonumber(id)
      if n and localRoom(n) then
        local k = getRoomUserData(n,tag.."source")
        local row = rows[k]
        if k and k~="" and (not row or row[1]~="l") then
          local gen = tonumber(getRoomUserData(n,tag.."version"))
          if gen then
            local saved = copy(edit)
            capture(n,saved)
            saved.generation,saved.withdrawn = gen,true
            saved.notes[tag.."local"] = nil
            slot.personal[k] = slot.personal[k] or {}
            slot.personal[k][id] = saved
            if not original[k] then store.requireAccess(slot) end
            removing[id] = n
          end
        end
      end
    end
    -- Save both the native rooms and their annotations before detaching
    -- any local room. A failed checkpoint leaves the native map intact.
    if next(removing) and slot.path then store.save(slot) end
    for id,n in pairs(removing) do
      assert(deleteRoom(n))
      edits[id] = nil
    end
    self.allowed,self.holdAccess = rows,false
    crossings({})
    if slot.path then session.checkpoint() end
    session.resumeMap()
  end

  -- The original five positions are only used with the earlier server.
  function view:reconcile(mask)
    self.withdrawn = {}
    for i,k in ipairs({"school","midgaard","gloomy","lemmings","abyss"}) do
      if math.floor(mask / 2^(i-1)) % 2 == 1 then
        self.withdrawn[k] = true
        self:withdraw(k)
      end
    end
  end

  function view:follow(n)
    local k = self.ids[n]
    if k and confirmed[k] and not starter(n) then
      install(k,layers[k],nil,n)
      return true
    end
  end

  function view:commit(k,c)
    assert(not (self.withdrawn and self.withdrawn[k]),"Drawing withdrawn")
    if self.requiresAccess then
      local row = self.allowed and self.allowed[k]
      assert(not self.holdAccess and row and row[1]=="m" and row[3]==c.layout,"Unconfirmed drawing")
      self.paused[k] = nil
    end
    install(k,c)
    if slot.areas.retained then slot.areas.retained[k] = nil end
    if self.current and type(self.hint)=="table" and self.hint.area==k then
      local pending = self.waiting
      self:live(self.current,self.hint)
      if pending and not self.waiting and not DD_GUI.room_withheld then centerview(self.current.vnum) end
    end
    if self.requiresAccess then session.resumeMap() end
    if next(self.conflicts) and not self.warned then
      self.warned = true
      cecho("<yellow>Kept an unverified native room. Use ddmap conflicts to review.<reset>\n")
    end
  end

  function view:localEdit(n)
    slot.areas.localEdits = slot.areas.localEdits or {}
    local set,id = slot.areas.localEdits,tostring(n)
    local e = set[id]
    if not roomExists(n) then
      e = {private={}}
      set[id] = e
    elseif e then
      field(e,"name",getRoomName(n))
      field(e,"env",getRoomEnv(n))
      field(e,"xyz",point(n))
      local weights = getExitWeights(n)
      for d in pairs(directions) do
        local key = "weight."..d
        field(e,key,weights[d] or 0)
      end
    end
    return e,field
  end

  function view:remember(n,e)
    e.name,e.env,e.xyz = getRoomName(n),getRoomEnv(n),point(n)
    e.symbol,e.ink = getRoomChar(n),{getRoomCharColor(n)}
    local weights = getExitWeights(n)
    for d in pairs(directions) do e["weight."..d] = weights[d] or 0 end
  end

  function view:live(info,hint)
    local n = info.vnum
    self.current,self.hint,self.waiting = info,hint,false
    if not self:accepts(hint) then self.waiting=true return true,false end
    if type(hint)=="table" and hint.mode=="managed" and type(hint.area)=="string" then
      local k = hint.area
      self.names[k] = info.area
      if starter(n) and k=="school" and hint.generation==1 then arrival(info) return true,true end
      if usable(k,n,hint.generation) then
        local edit = slot.personal[k][tostring(n)]
        arrival(info)
        session.liveFields(info,edit,field)
        return true,true
      end
    elseif (not hint or (type(hint)=="table" and hint.mode=="local")) and
           not owner(n) and not self.ids[n] then
      if self.slot.preview and self.localNotice~=info.area then
        self.localNotice=info.area
        echo("Show All has no published drawing here. Following explored rooms.\n")
      end
      if starter(n) then arrival(info) return true,true end
      if not roomExists(n) or getRoomUserData(n,tag.."local")=="1" then
        return false
      end
      self.conflicts[n] = "local"
    end
    self.waiting = true
    return true,false
  end

  function view:close()
    if self.timer then killTimer(self.timer) end
  end

  for k,c in pairs(layers) do
    for n in pairs(c.rooms) do view.ids[n]=k end
  end
  store.replay(slot,recovery,function(record)
    install(record.data.area,index(record.data),record)
  end)
  crossings({})
  for _,edits in pairs(slot.personal) do pins.upgrade(edits) end
  return view
end
