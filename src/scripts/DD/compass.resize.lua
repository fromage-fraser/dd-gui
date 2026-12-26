local function compass_surface_css()
  return [[
    background-color: rgb(0,0,0);
    border: 0px;
    border-radius: 0px;
    margin: 0px;
  ]]
end

local compass_action_commands = {
  nw = "equipment",
  sw = "scan",
}

function dd_gui_compass_handle_click(event)
  if not DD_GUI.Layout or not DD_GUI.Layout.enabled or
     not event or event.button ~= "LeftButton" or
     not compass or not compass.back then
    return
  end

  local mouse_x, mouse_y = getMousePosition()
  compass.handle_drag = {
    mouse_x = mouse_x,
    mouse_y = mouse_y,
    x = compass.back:get_x(),
    y = compass.back:get_y(),
    width = compass.back:get_width(),
    height = compass.back:get_height(),
  }

  if DD_GUI.set_adjustable_drag_outline then
    DD_GUI.set_adjustable_drag_outline(compass.back, true)
  end
  compass.handle:setCursor("ClosedHand")
end

function dd_gui_compass_handle_move(event)
  if not DD_GUI.Layout or not DD_GUI.Layout.enabled or
     not compass or not compass.back or not compass.handle_drag then
    return
  end

  local mouse_x, mouse_y = getMousePosition()
  local drag = compass.handle_drag
  local win_width, win_height = getMainWindowSize()
  if win_width <= 0 or win_height <= 0 then return end
  local x = math.max(0, math.min(win_width - drag.width,
    drag.x + mouse_x - drag.mouse_x))
  local y = math.max(0, math.min(win_height - drag.height,
    drag.y + mouse_y - drag.mouse_y))

  -- Keep the pad proportional when the player gives it a new position.
  local was_default = tostring(compass.back.y):match("^91%%%-%d+$")
  compass.back:move(
    string.format("%.5f%%", (x / win_width) * 100),
    string.format("%.5f%%", (y / win_height) * 100))
  if was_default then
    compass.back:resize(string.format("%.5f%%", drag.width * 100 / win_width), drag.height)
  end
end

function dd_gui_compass_handle_release(event)
  if not DD_GUI.Layout or not DD_GUI.Layout.enabled or
     not event or event.button ~= "LeftButton" or
     not compass or not compass.back then
    return
  end

  compass.handle_drag = nil
  if DD_GUI.set_adjustable_drag_outline then
    DD_GUI.set_adjustable_drag_outline(compass.back, false)
  end
  if compass.handle then
    compass.handle:setCursor("OpenHand")
  end
  if compass.back.save then
    compass.back:save()
  end
end

function build_compass()
  local previous_geometry
  if compass and compass.back and compass.back._dd_gui_adjustable then
    previous_geometry = {
      x = compass.back.x,
      y = compass.back.y,
      width = compass.back.width,
      height = compass.back.height,
    }
  end
  if compass and compass.back and compass.back.delete then
    if compass.highlight_timer then killTimer(compass.highlight_timer) end
    compass.refresh = nil
    compass.back:delete()
  end

  compass = {
    buttons = {"nw", "n", "u", "w", "look", "e", "sw", "s", "d"},
    commands = {
      nw = compass_action_commands.nw,
      n = "north",
      u = "up",
      w = "west",
      look = "look",
      e = "east",
      sw = compass_action_commands.sw,
      s = "south",
      d = "down",
    },
    door_directions = {
      n = "n",
      u = "up",
      w = "w",
      e = "e",
      s = "s",
      d = "down",
    },
    labels = {
      nw = "EQ",
      n = "N",
      u = "UP",
      w = "W",
      look = "LOOK",
      e = "E",
      sw = "SCAN",
      s = "S",
      d = "DOWN",
    },
  }

  local compass_constraints = {
    name = "compass.back",
    x = "54%",
    y = "70%",
    width = "11%",
    height = "11%",
    padding = 4,
  }

  if previous_geometry then
    for key, value in pairs(previous_geometry) do
      compass_constraints[key] = value
    end
  end

  compass.back = DD_GUI.new_adjustable_container and
    DD_GUI.new_adjustable_container(compass_constraints, main) or
    Geyser.Label:new(compass_constraints, main)

  local compass_parent = compass.back
  if compass.back._dd_gui_adjustable then
    local go_inside = compass.back.goInside
    compass.back.goInside = false
    compass.handle = Geyser.Label:new({
      name = "compass.handle",
      x = 0,
      y = 0,
      width = "100%",
      height = 16,
    }, compass.back)
    compass.back.goInside = go_inside
    compass.handle:setClickCallback("dd_gui_compass_handle_click")
    compass.handle:setReleaseCallback("dd_gui_compass_handle_release")
    compass.handle:setMoveCallback("dd_gui_compass_handle_move")

    compass.surface = Geyser.Label:new({
      name = "compass.surface",
      x = 0,
      y = 0,
      width = "100%",
      height = "100%",
    }, compass.back.Inside)
    compass.surface:setStyleSheet(compass_surface_css())
    if DD_GUI.set_widget_clickthrough then
      DD_GUI.set_widget_clickthrough(compass.surface, true)
    end
    compass_parent = compass.back.Inside
  else
    compass.back:setStyleSheet(compass_surface_css())
  end

  compass.box = Geyser.Container:new({name = "compass.box"}, compass_parent)
  for _, name in ipairs(compass.buttons) do
    compass[name] = Geyser.Label:new({name = "compass." .. name}, compass.box)
  end

  local theme = DD_GUI.Theme

  function compass.door_status(name)
    if DD_GUI.room_withheld then return nil end
    local direction = compass.door_directions[name]
    if not direction then
      return nil
    end

    if DD_GUI.get_current_exit_status then
      return DD_GUI.get_current_exit_status(name, true)
    end

    -- Compatibility fallback for a profile that still has an older
    -- CompassExits script loaded during a live rebuild.
    local room_id
    if gmcp and gmcp.Room and type(gmcp.Room.Info) == "table" then
      room_id = tonumber(gmcp.Room.Info.vnum)
    end
    if not room_id and type(map) == "table" and
       type(map.room_info) == "table" then
      room_id = tonumber(map.room_info.vnum)
    end
    if not room_id then
      return nil
    end

    local parsed_status = DD_GUI.exit_status_by_room and
      DD_GUI.exit_status_by_room[room_id]
    if parsed_status and parsed_status[name] ~= nil then
      return tonumber(parsed_status[name]) or 0
    end

    if type(getDoors) ~= "function" then
      return nil
    end

    local ok, doors = pcall(getDoors, room_id)
    if not ok or type(doors) ~= "table" then
      return nil
    end

    local status = doors[direction]
    if status == nil then
      status = doors[compass.commands[name]]
    end
    return tonumber(status)
  end

  function compass.send_movement(name, command)
    if DD_GUI.room_withheld then return end
    if DD_GUI.travel then return DD_GUI.travel:click(name, command) end
    -- With the mapper off there's nobody to confirm a door change.
    local way = DD_GUI.current_way and DD_GUI.current_way(name)
    if not DD_GUI.map_trial and not (way and way.state=="wall" and not way.fly) then
      send(command)
    end
  end

  function compass.click(name)
    local command = compass.commands[name]
    if not command then
      return
    end

    if compass.activate then
      compass.activate(name)
    end
    if compass.door_directions[name] then
      compass.send_movement(name, command)
    else
      send(command)
    end
  end

  -- Match AUTOEXIT without adding a temporary way to the player's map.
  function compass.way_label(name)
    local label = compass.labels[name]
    local way = DD_GUI.current_way and DD_GUI.current_way(name)
    if not way then return label end
    if way.temporary then return "?" .. label end
    if way.unstable then return "~" .. label end
    if way.state == "wall" then return "!" .. label end
    if way.state == "closed" then return "(" .. label .. ")" end
    if way.state == "locked" then return "[" .. label .. "]" end
    return label
  end

  function compass.paint_way(name)
    local info = gmcp and gmcp.Room and gmcp.Room.Info
    local visible = info and info.visibility == "visible"
    local dim = compass.door_directions[name] and
      (DD_GUI.room_withheld or (visible and not DD_GUI.current_way(name)))
    compass[name]:echo(compass.way_label(name), dim and "grey" or "white", "c")
  end

  function compass.refresh_way_labels()
    for name in pairs(compass.door_directions) do
      compass.paint_way(name)
      if compass[name].setToolTip then
        local way = DD_GUI.current_way(name)
        compass[name]:setToolTip(way and way.unstable and
          "This way can change. Try it manually." or "")
      end
    end
  end

  function compass.onEnter(name)
    compass[name]:setStyleSheet(theme and
      theme:compass_cell_css(true, false) or
      [[background-color: black; color: white; border: 2px solid white;]])
    compass.paint_way(name)
  end

  function compass.onLeave(name)
    compass[name]:setStyleSheet(theme and
      theme:compass_cell_css(false, false) or
      [[background-color: black; color: white; border: 1px solid grey;]])
    compass.paint_way(name)
  end

  function compass.activate(name)
    if not compass[name] then
      return
    end

    if compass.highlight_timer then
      killTimer(compass.highlight_timer)
      compass.highlight_timer = nil
    end

    if compass.active_name and compass.active_name ~= name then
      compass.onLeave(compass.active_name)
    end

    compass.active_name = name
    compass.onEnter(name)
    compass.highlight_timer = tempTimer(0.45, function()
      if compass and compass.active_name == name then
        compass.active_name = nil
        compass.onLeave(name)
      end
    end)
  end

  DD_GUI = DD_GUI or {}
  function DD_GUI.compass_press(name)
    if compass and compass.click then
      compass.click(name)
      return
    end

    local command = compass_action_commands[name]
    if command then
      send(command)
    end
  end

  for _, direction in ipairs(compass.buttons) do
    local cell = compass[direction]
    compass.onLeave(direction)
    if theme then
      theme:style_label(cell, 8, true)
    else
      cell:setFontSize(8)
      cell:setBold(1)
    end
    -- Route clicks through the stable public callback. This survives a live
    -- compass rebuild and keeps action cells interactive above frame layers.
    cell:setClickCallback("DD_GUI.compass_press", direction)
    if DD_GUI.set_widget_clickthrough then
      DD_GUI.set_widget_clickthrough(cell, false)
    end
    setLabelOnEnter("compass." .. direction, "compass.onEnter", direction)
    setLabelOnLeave("compass." .. direction, "compass.onLeave", direction)
  end

  -- The old defaults saved a percentage width alongside a fixed pixel height.
  -- Anchor the bottom just above the gauges, even when the window gets wider.
  local function default_position(back)
    local x, y = tostring(back.x), tostring(back.y)
    if x == "54%" and y:match("^91%%%-%d+$") then return true end
    if x == "60%" and y == "82%" then return true end
    return (x == "52%" or x == "54%") and y == "70%" and
      (back.width == "8%" or back.width == "9%" or back.width == "11%")
  end

  local function place(widget, x, y, width, height)
    if widget.x == x and widget.y == y and
       widget.width == width and widget.height == height then return end
    widget.x, widget.y, widget.width, widget.height = x, y, width, height
    widget:set_constraints()
  end

  local function px(n) return n .. "px" end

  local function fit_compass()
    local back = compass.back
    local mw, mh = getMainWindowSize()
    if mw <= 0 or mh <= 0 or back.minimized then return end

    if default_position(back) then
      local side = math.floor(math.min(math.max(102, mw * 0.11), mh * 0.24, mw * 0.17) + 0.5)
      place(back, "54%", "91%-" .. side, px(side), px(side))
    else
      -- Keep the player's own position and width. Geyser rounds each edge
      -- separately, so use the width that actually made it onto the screen.
      local left = back:get_x()
      local width = math.floor(left + back:get_width() + 0.5) - math.floor(left + 0.5)
      place(back, back.x, back.y, back.width, px(width))
    end

    -- Adjustable reserves extra space at the top. A percentage grid inside
    -- that rectangle would still squash the keys even in a square frame.
    local w, h = compass_parent:get_width(), compass_parent:get_height()
    local key = math.max(1, math.floor(math.min(w, h) * 0.94 / 3))
    local grid = key * 3
    place(compass.box, px(math.max(0, math.floor((w - grid) / 2))),
      px(math.max(0, math.floor((h - grid) / 2))), px(grid), px(grid))
    for i, name in ipairs(compass.buttons) do
      if compass.key_size ~= key then
        compass[name]:setFontSize(math.max(6, math.min(8, math.floor(key / 5))))
      end
      place(compass[name], px((i - 1) % 3 * key), px(math.floor((i - 1) / 3) * key), px(key), px(key))
    end
    compass.key_size = key
  end

  function compass.refresh()
    -- Changing an Adjustable container raises another reposition event.
    if compass.fitting then return end
    compass.fitting = true
    fit_compass()
    compass.fitting = false
    if compass.surface then
      compass.surface:setStyleSheet(compass_surface_css())
    elseif compass.back and compass.back.setStyleSheet then
      compass.back:setStyleSheet(compass_surface_css())
    end

    if compass.box then
      if compass.box.raiseAll then
        compass.box:raiseAll()
      elseif compass.box.raise then
        compass.box:raise()
      end
    end

    if DD_GUI.Layout then
      DD_GUI.Layout:apply_compass()
    end
  end

  compass.resize = compass.refresh

  if not DD_GUI.compass_handlers_registered then
    registerAnonymousEventHandler("sysWindowResizeEvent", function()
      if compass and compass.refresh then
        compass.refresh()
      end
    end)
    registerAnonymousEventHandler("AdjustableContainerReposition", function(_, name)
      if name == "compass.back" and compass and compass.refresh then
        compass.refresh()
      end
    end)
    DD_GUI.compass_handlers_registered = true
  end

  compass.refresh_way_labels()
  compass.resize()
end
