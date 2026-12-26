-- Number the labels that belong to DD4. Room symbols and personal labels
-- belong to the player and the mapper, so a bank can still show its $.
local previous = DD_GUI.MapLandmarks
if previous and previous.destroy then previous.destroy() end
local pins = {}
DD_GUI.MapLandmarks = pins

function pins.matches(area, pin)
  local actual = getMapLabel(area,pin.id)
  -- Mudlet saves map coordinates as floats.
  return actual and actual.Text==pin.text and actual.Z==pin.z
    and math.abs(actual.X-pin.x)<0.001 and math.abs(actual.Y-pin.y)<0.001
end

function pins.create(area, xyz, number, title)
  -- The corner leaves the room and the horizontal and vertical paths clear.
  local pin = {x=xyz[1]+0.26,y=xyz[2]+0.76,z=xyz[3],text=tostring(number),title=title}
  pin.id = assert(createMapLabel(area,pin.text,pin.x,pin.y,pin.z,
                               255,219,108,30,19,4,28,11,true,false))
  return pin
end

-- Keep familiar numbers as players explore. Allocate gaps in vnum order,
-- using only this character's known rooms on each floor.
function pins.numbers(edits, titles)
  local ids, used, result = {},{},{}
  for n,title in pairs(titles) do
    local edit = edits[tostring(n)]
    if title~="" and edit and not edit.private.label then ids[#ids+1]=n end
  end
  table.sort(ids)
  for _,n in ipairs(ids) do
    local e = edits[tostring(n)]
    local floor = e.xyz[3]
    local i = e.label and e.label.title and tonumber(e.label.text)
    used[floor] = used[floor] or {}
    if i and not used[floor][i] then
      used[floor][i],result[n] = true,i
    end
  end
  local nextNumber = {}
  for _,n in ipairs(ids) do
    if not result[n] then
      local floor = edits[tostring(n)].xyz[3]
      local i = nextNumber[floor] or 1
      while used[floor][i] do i=i+1 end
      used[floor][i],result[n],nextNumber[floor] = true,i,i+1
    end
  end
  return result
end

-- Older character maps already have full-size captions. Convert only
-- unchanged DD4 labels. A moved, edited or deleted label stays personal.
function pins.upgrade(edits)
  local titles = {}
  for id,e in pairs(edits) do
    if e.label then titles[tonumber(id)]=e.label.title or e.label.text end
  end
  for n,i in pairs(pins.numbers(edits,titles)) do
    local e = edits[tostring(n)]
    if not e.label.title and roomExists(n) then
      local a = getRoomArea(n)
      if pins.matches(a,e.label) then
        local pin = pins.create(a,e.xyz,i,e.label.text)
        deleteMapLabel(a,e.label.id)
        e.label = pin
      else
        e.private.label,e.label = true,nil
      end
    end
  end
end

local panel, parent, last, resize, displayed
local collapsed = true
local rows = {}
function pins.hide()
  if not last then return end
  last,displayed = nil,nil
  panel:hide()
  if DD_GUI.Mapper and DD_GUI.MapBox==parent then DD_GUI.Mapper:resize("96%","96%") end
end

function pins.destroy()
  pins.hide()
  if resize then killAnonymousEventHandler(resize) end
end

function pins.entries(n)
  local session = DD_GUI.MapSession
  local view = DD_GUI.map_trial and session and session.view
  if not n or not roomExists(n) or DD_GUI.map_on_hold or DD_GUI.room_withheld or
     (DD_GUI.map_trial and (not view or not session.active or not session.located or not DD_GUI.mapper_loaded or view.waiting)) then return {} end
  local area,z = getRoomArea(n),select(3,getRoomCoordinates(n))
  local list = {}
  local function add(pin,room)
    if pin and pin.title and pin.z==z and room and roomExists(room) and
       getRoomArea(room)==area and pins.matches(area,pin) then
      list[#list+1]={text=pin.text,title=pin.title,room=room,id=pin.id}
    end
  end
  if DD_GUI.school_landmarks and roomExists(3725) and area==getRoomArea(3725) then
    for _,pin in pairs(DD_GUI.school_landmarks(area)) do add(pin,pin.room) end
  elseif view then
    local key = view.ids[n]
    if key and view.confirmed[key] then
      for id,e in pairs(view.slot.personal[key] or {}) do
        local room = tonumber(id)
        if not e.withdrawn and view.ids[room]==key then add(e.label,room) end
      end
    end
  end
  table.sort(list,function(a,b) return tonumber(a.text)<tonumber(b.text) end)
  return list
end

-- Keep text from an area file out of the label's HTML.
local function escape(text)
  return text:gsub("&","&amp;"):gsub("<","&lt;"):gsub(">","&gt;")
end

local function linesFor(pin,limit)
  local lines, line = {}, ""
  for word in pin.title:gmatch("%S+") do
    if line~="" and utf8.len(line)+utf8.len(word)+1>limit then
      lines[#lines+1],line = line,""
    end
    while utf8.len(word)>limit do
      lines[#lines+1],word = utf8.sub(word,1,limit),utf8.sub(word,limit+1)
    end
    line = line=="" and word or line.." "..word
  end
  lines[#lines+1] = line
  return lines
end

-- Page within the space left by the map. A short, wide panel can use
-- two columns underneath it instead of squeezing the paths together.
local function pagesFor(list,width,height)
  local columns = width>=280 and 2 or 1
  local limit = math.max(4,math.floor((width/columns-32)/7.4))
  local rows = math.max(1,math.floor((height-25)/16))
  local pages, column, used = {{}},1,0
  for _,pin in ipairs(list) do
    local lines = linesFor(pin,limit)
    for i,line in ipairs(lines) do
      if used==rows or (i==1 and used>0 and used+#lines>rows) then
        column,used = column+1,0
        if column>columns then column=1 pages[#pages+1]={} end
      end
      local page = pages[#pages]
      page[column] = page[column] or {}
      local number = (i==1 or used==0) and pin.text or ""
      table.insert(page[column],{pin=pin,number=number,line=line})
      used = used+1
    end
  end
  return pages,columns
end

local pages,columns,current

-- A map update can arrive between the two clicks. Check the current
-- character's list again before handing the trip to the normal walker.
local function visit(row,event)
  if event and event.button~="LeftButton" then return end
  if not last or collapsed or DD_GUI.MapLandmarks~=pins or not row.pin or
     DD_GUI.MapBox~=parent or row.hidden or row.auto_hidden then return end
  local n = map and map.room_info and tonumber(map.room_info.vnum)
  if not n or n~=displayed or not map.speedwalk then return end
  for _,pin in ipairs(pins.entries(n)) do
    if pin.room==row.pin.room and pin.id==row.pin.id and
       pin.text==row.pin.text and pin.title==row.pin.title then
      return map.speedwalk(pin.room)
    end
  end
end

-- Reuse the same labels when the character changes floors or turns a page.
local function cell(i,x,y,width)
  local row = rows[i]
  if not row then
    row = Geyser.Label:new({
      name="DD_GUI.Landmarks."..i,x=x,y=y,width=width,height=16,
    },panel)
    rows[i] = row
    row:setStyleSheet("background-color: #100e0b; font-family: Consolas; font-size: 12px; color: #eee3ce;")
    if i==1 then
      row:setClickCallback(pins.toggle)
    else
      row:setDoubleClickCallback(function(event) visit(row,event) end)
    end
  else
    row:move(x,y)
    row:resize(width,16)
    row:show()
  end
  return row
end

local function clearRows()
  for _,row in ipairs(rows) do
    row.pin = nil
    row:hide()
  end
end

local function render()
  clearRows()
  local page = pages[current]
  local header = #pages>1 and ("Key  "..current.."/"..#pages) or "Landmarks"
  header = header..(current<#pages and "  ›" or "  −")
  local width = math.floor(panel:get_width())-6
  local head = cell(1,3,3,width)
  head:setToolTip(current<#pages and "Click for the next page" or "Click to fold the key away")
  head:echo('<b style="color:#ffcf5c;">'..header..'</b>')
  local index,span = 1,math.floor(width/columns)
  for col=1,columns do
    for line,entry in ipairs(page[col] or {}) do
      index = index+1
      local row = cell(index,3+(col-1)*span,21+16*(line-1),span)
      row.pin = entry.pin
      row:setToolTip("Double-click to speedwalk to room "..entry.pin.room)
      row:echo('<table cellspacing="0" cellpadding="0"><tr><td width="22" align="center">'..
        '<b style="color:#ffcf5c;">'..entry.number..'</b></td><td>'..
        escape(entry.line)..'</td></tr></table>')
    end
  end
end

function pins.toggle()
  if not last then return end
  if not collapsed and current<#pages then
    current = current+1
    return render()
  end
  collapsed = not collapsed
  last = nil
  pins.refresh(displayed)
end

function pins.refresh(n)
  local box,mapper = DD_GUI.MapBox,DD_GUI.Mapper
  if not box or not mapper then return end
  n = n or (map and map.room_info and tonumber(map.room_info.vnum))
  local list = pins.entries(n)
  if #list==0 then return pins.hide() end
  local width = math.floor(box:get_width())
  local height = math.floor(box:get_height())
  local names = {tostring(width),tostring(height)}
  for _,pin in ipairs(list) do names[#names+1]=pin.room.." "..pin.id.." "..pin.text.." "..pin.title end
  local key = table.concat(names,"\n")
  displayed = n
  if last==key and parent==box then return end
  if parent~=box then
    clearRows()
    if panel then panel:hide() end
    rows = {}
    parent = box
    panel = Geyser.Label:new({
      name="DD_GUI.Landmarks",x="68%",y="2%",width="30%",height="96%",
    },box)
    panel:setClickCallback(function() if collapsed then pins.toggle() end end)
  end
  if collapsed then
    clearRows()
    last = key
    mapper:resize("96%","-23px")
    panel:move("2%","-22px")
    panel:resize("96%",18)
    panel:setStyleSheet("background-color: #100e0b; font-family: Consolas;")
    panel:setToolTip("Click to show the landmarks")
    panel:echo('<center style="color:#ffcf5c; font-size:12px;">+ Landmarks ('..#list..')</center>')
    panel:show()
    return
  end
  panel:echo("")
  panel:setToolTip("Double-click a landmark to speedwalk there")
  local side = width>=380
  if side then
    local share = math.min(34,math.ceil(15800/width))
    mapper:resize((95-share).."%","96%")
    panel:move((98-share).."%","2%")
    panel:resize(share.."%","96%")
  else
    local h = math.min(36,math.ceil(100*(26+17*math.ceil(#list/2))/math.max(1,height)))
    mapper:resize("96%",(95-h).."%")
    panel:move("2%",(98-h).."%")
    panel:resize("96%",h.."%")
  end
  panel:setStyleSheet("background-color: #100e0b; padding: 3px; font-family: Consolas; border-"..
    (side and "left" or "top")..": 1px solid #74552b;")
  pages,columns = pagesFor(list,panel:get_width(),panel:get_height())
  current,last = 1,key
  render()
  panel:show()
end

resize = registerAnonymousEventHandler("sysWindowResizeEvent",function()
  if last then pins.refresh(displayed) end
end)
