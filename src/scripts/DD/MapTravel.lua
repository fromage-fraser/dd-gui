-- Only DD4 can say whether a door opened or a move succeeded.
-- The map proposes a path. Every command still needs a current, usable way.
DD_GUI.MapTravel = {}

local dirs = {"n","e","s","w","u","d"}
local names = {n="north",e="east",s="south",w="west",u="up",d="down"}
local portal = "enter portal"
local takeover = {open=true,unlock=true,close=true,lock=true,enter=true,climb=true,
  flee=true,recall=true,follow=true,leave=true,run=true,ride=true,fly=true,
  push=true,pull=true,pick=true,bash=true,stand=true,sleep=true,rest=true}
for d,name in pairs(names) do
  for i=1,#name do takeover[name:sub(1,i)]=true end
end

local function live()
  return gmcp and gmcp.Room and gmcp.Room.Info
end

-- DD4 checks the character's level in move_char_reason. Immortals can
-- walk straight through a shut door without unlocking it for everybody.
local function walksThroughDoors()
  local worth = gmcp and gmcp.Char and gmcp.Char.Worth
  return (tonumber(worth and worth.level) or 0) > 100
end

local function exits(n)
  return getRoomExits(n) or {}
end

local function destination(n,d,native)
  if d==portal then
    local specials = getSpecialExitsSwap and getSpecialExitsSwap(n)
    local to = specials and tonumber(specials[portal])
    if to and DD_GUI.school_portal(n,to) then return to end
  elseif names[d] then
    native = native or exits(n)
    return tonumber(native[names[d]] or native[d])
  end
end

local function stable(way)
  return way and not way.temporary and not way.unstable and
    (way.state=="open" or way.state=="closed" or way.state=="locked")
end

-- Mudlet sometimes prefers a personal shortcut we can't safely execute.
-- Search the remaining directed graph without changing any of its weights.
local function alternative(start,goal,allowed)
  local cost,via,heap = {[start]=0},{},{}
  local function push(n,w)
    local i = #heap+1
    while i>1 do
      local parent = math.floor(i/2)
      if heap[parent][2]<=w then break end
      heap[i],i = heap[parent],parent
    end
    heap[i]={n,w}
  end
  local function pop()
    local min,last = heap[1],table.remove(heap)
    if #heap>0 then
      local i = 1
      while i*2<=#heap do
        local j = i*2
        if heap[j+1] and heap[j+1][2]<heap[j][2] then j=j+1 end
        if last[2]<=heap[j][2] then break end
        heap[i],i = heap[j],j
      end
      heap[i]=last
    end
    return min[1],min[2]
  end
  push(start,0)
  while #heap>0 do
    local n,w = pop()
    if n==goal then
      local path = {}
      while n~=start do
        path[#path+1]=via[n]
        n=via[n].from
      end
      for i=1,math.floor(#path/2) do
        local j = #path-i+1
        path[i],path[j]=path[j],path[i]
      end
      return path
    end
    if w==cost[n] then
      local native,weights = exits(n),getExitWeights and getExitWeights(n) or {}
      local function visit(d)
        local to = destination(n,d,native)
        if not to or (cost[to] and cost[to]<=w) then return end
        local edge = {from=n,direction=d,to=to}
        if not allowed(edge,native) then return end
        local weight = tonumber(weights[d] or weights[names[d]]) or 0
        if weight<=0 then weight = getRoomWeight and getRoomWeight(to) or 1 end
        local total = w+math.max(1,weight)
        if not cost[to] or total<cost[to] then
          cost[to],via[to]=total,edge
          push(to,total)
        end
      end
      for _,d in ipairs(dirs) do visit(d) end
      if DD_GUI.school_portal and n>=3700 and n<=3737 then visit(portal) end
    end
  end
end

function DD_GUI.MapTravel.new(opts)
  local self,state,session = {},opts.state,opts.session
  -- A single step needs a visible room. Only a route needs a working map.
  local function ready(manual)
    local info = live()
    return (manual or not opts.locked()) and not DD_GUI.room_withheld and info and
      (not info.visibility or info.visibility=="visible") and
      (tonumber(info.vnum) or 0)>0 and tonumber(info.vnum)
  end

  local function avoided(n)
    return getRoomUserData and getRoomUserData(n,"dd_gui.avoid")=="1"
  end
  local function avoidMessage(n)
    return "Room "..n.." is marked Avoid. Choose Allow to walk through it automatically."
  end
  local function permitted(a,current,native)
    local n,d,to = a.from,a.direction,a.to
    if not to or not roomExists(n) or not roomExists(to) or destination(n,d,native)~=to then return false end
    if avoided(to) then return false,avoidMessage(to) end
    if roomLocked and roomLocked(to) then return false end
    if d==portal then
      if hasSpecialExitLock and hasSpecialExitLock(n,to,d) then return false end
    elseif hasExitLock and hasExitLock(n,d) then return false end
    if session and session.view and not session.view:canWalk(n,d,to) then return false end
    if current and d~=portal and live().visibility=="visible" then
      local way = DD_GUI.current_way(d)
      if stable(way) and not tonumber(way.to) then
        return false,"DD4 hasn't confirmed where "..names[d].." leads. Walk that way first."
      end
      if not stable(way) or tonumber(way.to)~=to then return false end
    end
    return true
  end

  local function plan(start,goal)
    local reason
    local function allowed(a,native)
      local ok,why = permitted(a,a.from==start,native)
      reason = reason or why
      return ok
    end
    if getPath(start,goal) then
      local path,commands = speedWalkPath or {},speedWalkDir or {}
      local offset = tonumber(path[1])==start and 1 or 0
      if #commands>0 and #commands+offset==#path then
        local actions,n = {},start
        for i,command in ipairs(commands) do
          local d = command==portal and portal or opts.short(command)
          local a = {from=n,direction=d,to=tonumber(path[i+offset])}
          if not allowed(a) then break end
          actions[i],n = a,a.to
        end
        if #actions==#commands and n==goal then return actions end
      end
    end
    local preferred = reason
    local route = alternative(start,goal,allowed)
    return route,preferred
  end

  local function disarm()
    local p = self.pending
    self.pending = nil
    if p and p.timer then pcall(killTimer,p.timer) end
    if DD_GUI.clear_pending_exit_move then DD_GUI.clear_pending_exit_move() end
  end
  local function endRoute()
    if state.route then opts.clear() end
    state.route,map.walkPath,map.walkDirs = nil,nil,nil
  end
  function self:stop(message)
    local active = self.pending or state.route
    disarm()
    endRoute()
    if message and active then opts.say(message,true) end
    return false
  end
  function self:outgoing(text)
    if self.sending or not self.pending or type(text)~="string" then return end
    for line in text:gmatch("[^\r\n;]+") do
      local verb = line:match("^%s*(%a+)")
      if verb and takeover[verb:lower()] then self:stop() return end
    end
  end
  function self:areaChanged(k)
    if not session or not session.view or not self.pending then return end
    local ids = session.view.ids
    local function touches(a)
      return ids[a.from]==k or ids[a.to]==k
    end
    local route = state.route
    if touches(self.pending) or self.pending.area==k then
      return self:stop("The map changed along your route.")
    end
    if route then
      for i=route.index,#route.actions do
        if touches(route.actions[i]) then return self:stop("The map changed along your route.") end
      end
    end
  end

  local function issue(p,phase)
    if not p.manual and session and not session.guard() then return self:stop() end
    local command = names[p.direction] or portal
    if phase~="move" then command = phase.." "..command end
    p.phase = phase
    self.sending = true
    local ok,result = pcall(send,command)
    self.sending = nil
    if not ok or result==false then return self:stop("Could not send the movement command.") end
    return true
  end

  local function dispatch(a)
    local manual = not state.route
    if ready(manual)~=a.from then return self:stop() end
    if state.route then
      local ok,why = permitted(a,true)
      if not ok then return self:stop(why or "The next exit has changed. Travel stopped.") end
      state.route.awaiting = a.to
      opts.paint()
    end
    local info = live()
    local p = {manual=manual,from=a.from,direction=a.direction,to=a.to,epoch=session and session.epoch,
      area=info.map and info.map.area,generation=info.map and info.map.generation,
      filtered=info.visibility=="visible"}
    self.pending = p
    p.timer = tempTimer(8,function()
      if self.pending==p then self:stop("Travel stopped. No confirmation from DD4.") end
    end)
    if p.direction==portal then return issue(p,"move") end
    DD_GUI.note_exit_move(p.direction,p.from)
    local status = DD_GUI.get_current_exit_status(p.direction)
    if status==4 then return self:stop("A wall blocks that route.") end
    if (status==2 or status==3) and walksThroughDoors() then
      p.throughDoor = true
      return issue(p,"move")
    end
    if status==3 then return issue(p,"unlock") end
    if status==2 then return issue(p,"open") end
    return issue(p,"move")
  end

  local function fighting()
    local vitals = gmcp and gmcp.Char and gmcp.Char.Vitals
    return vitals and tonumber(vitals.position)==6
  end

  function self:vitals()
    if fighting() and (state.route or self.pending) then self:stop("Combat interrupted your walk.") end
  end

  function self:start(target)
    self:stop()
    if fighting() then opts.say("Finish fighting before starting a walk.",true) return false end
    local n,goal = ready(),tonumber(target)
    if not n or not roomExists(n) then return false end
    if not goal or not roomExists(goal) then opts.say("That room is not mapped.",true) return false end
    if goal==n then opts.say("Already in that room.") return true end
    if avoided(goal) then opts.say(avoidMessage(goal),true) return false end
    local actions,reason = plan(n,goal)
    if not actions then
      opts.say(reason or "No confirmed route to room "..goal..". Walk the missing direction first.",true)
      return false
    end
    -- Keep the explicit fast preference for legacy connections only.
    -- DD4 sends visibility even when the list of visible ways is empty.
    if not session and not live().visibility and not map.configs.dd_safe_speedwalk then
      for _,a in ipairs(actions) do
        local doors = getDoors and getDoors(a.from) or {}
        local known = DD_GUI.exit_status_by_room and DD_GUI.exit_status_by_room[a.from]
        local d = a.direction
        local status = names[d] and ((known and known[d]) or doors[d] or doors[names[d]])
        if status==4 then return false end
        if not walksThroughDoors() then
          if status==3 then send("unlock "..names[d]) end
          if status==3 or status==2 then send("open "..names[d]) end
        end
        send(names[d] or portal)
      end
      return true
    end
    local route = {target=goal,index=1,actions=actions,visited={n}}
    state.route,map.walkPath,map.walkDirs = route,{},{}
    for i,a in ipairs(actions) do
      map.walkPath[i],map.walkDirs[i]=a.to,a.direction
    end
    return dispatch(actions[1])
  end

  function self:click(d,command)
    local n,p = ready(true),self.pending
    if not n or not names[d] then return self:stop() end
    if p and p.from==n and p.direction==d then
      -- Finish this one request. A second click never queues another step.
      endRoute()
      p.manual = true
      return
    end
    self:stop()
    local way = DD_GUI.current_way(d)
    if way and way.state=="wall" and not way.fly then return end
    if live().visibility=="visible" and not stable(way) then return send(command) end
    local status = DD_GUI.get_current_exit_status(d)
    if status==4 then return end
    if status~=2 and status~=3 then
      DD_GUI.note_exit_move(d,n)
      return send(command)
    end
    return dispatch({from=n,direction=d,to=way and tonumber(way.to)})
  end

  local function arrived(p,raw)
    if p.phase~="move" or tonumber(raw.vnum)~=p.to then return false end
    if not p.filtered then return true end
    local a = raw.arrival
    if type(a)~="table" then return false end
    if p.direction==portal then
      -- The GMCP decoder keeps JSON null as a userdata value.
      local noDirection = a.direction==nil or (yajl and a.direction==yajl.null)
      return DD_GUI.school_portal(p.from,p.to) and a.kind=="portal" and
        tonumber(a.from)==0 and noDirection and a.cause==nil
    end
    -- Older servers don't distinguish a push along the very same exit.
    return a.kind=="walk" and (a.cause==nil or a.cause=="walk") and
      tonumber(a.from)==p.from and opts.short(a.direction)==p.direction
  end

  function self:room(raw)
    self:vitals()
    local p,route = self.pending,state.route
    if not p then return end
    local n = ready(p.manual)
    if not n or (session and p.epoch~=session.epoch) or
       p.filtered~=(raw.visibility=="visible") then return self:stop() end
    if route then
      local ok,why = permitted(p,n==p.from)
      if not ok then return self:stop(why or "The route has changed. Travel stopped.") end
    end
    if n~=p.from then
      if not route then return self:stop() end
      if not arrived(p,raw) then return self:stop("Unexpected arrival. Travel stopped.") end
      disarm()
      route.index = route.index+1
      table.insert(route.visited,n)
      local nextAction = route.actions[route.index]
      if not nextAction then return endRoute() end
      return dispatch(nextAction)
    end

    -- A same-room refresh can acknowledge a door, never a crossing.
    local hint = raw.map or {}
    if p.area~=hint.area or p.generation~=hint.generation then
      return self:stop("The map has changed. Travel stopped.")
    end
    if p.direction==portal then return end
    local way = DD_GUI.current_way(p.direction)
    if p.filtered and (not stable(way) or tonumber(way.to)~=p.to) then
      return self:stop("The exit has changed. Travel stopped.")
    end
    local status = DD_GUI.get_current_exit_status(p.direction)
    -- A repeated door status isn't a movement acknowledgement.
    if p.throughDoor and (status==2 or status==3) then return end
    if status==3 and p.phase=="unlock" then return end
    if status==2 and p.phase=="unlock" then return issue(p,"open") end
    if status==2 and p.phase=="open" then return end
    if status==1 or (not p.filtered and not status) then
      if p.phase~="move" then return issue(p,"move") end
      return
    end
    return self:stop("The way is blocked. Travel stopped.")
  end
  return self
end
