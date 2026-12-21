target = matches[2]
map = map or {}
if DD_GUI.MapPilot and DD_GUI.MapPilot.control and DD_GUI.MapPilot.control(target) then return end

if target == "go" or target:match("^go%s") then
  local room = tonumber(target:match("^go%s+(%d+)%s*$") or "")
  if not room or room < 1 or room > 2147483647 then
    echo("Use ddmap go <room number>. For example, ddmap go 3713.\n")
  elseif not DD_GUI or not DD_GUI.travel or not DD_GUI.mapper_loaded or
         DD_GUI.map_on_hold or DD_GUI.room_withheld or type(map.speedwalk) ~= "function" then
    echo("Your map isn't ready for travel. Try ddmap status.\n")
  else
    map.speedwalk(room)
  end
  return
end

if target=="pilot" or target:match("^pilot ") then
  DD_GUI.MapPilot.command(target:match("^pilot (.+)$") or "status")
  return
end
if target=="retry" and DD_GUI.map_on_hold and DD_GUI.MapSession then
  DD_GUI.MapSession.retry()
  return
end

if target == "stop" or target == "off" then
  if DD_GUI and DD_GUI.travel then DD_GUI.travel:stop("Travel stopped.") end
  if target == "stop" then return end
end

if target:match("^showall") and not (DD_GUI and DD_GUI.map_trial) then
  echo("Show All needs a server map session. This profile uses the local mapper.\n")
  return
end

if DD_GUI and DD_GUI.map_trial then
  local session = DD_GUI.MapSession
  if not session then return end
  if session.command and session.command(target) then return end
  if target == "retry" then session.retry() return end
  if target:match("^recover") or target:match("^restore") then
    echo("Use ddmap backups, ddmap restore 00000003 or ddmap recover 00000003.\n")
    return
  end
  if target == "off" then session.disable()
    if DD_GUI.MapPilot then DD_GUI.MapPilot.command("off") end
  elseif target == "on" then session.enable()
  elseif not session.active then return end
end

if target == "on" then
  enableScript("GMCPMapper")
  cecho("<white>The Dragons Domain GMCPMapper is ON.<reset>\n")
  load_dd_mapper()
elseif target == "off" then
  disableScript("GMCPMapper")
  cecho("<white>The Dragons Domain GMCPMapper is OFF.<reset>\n")
  if DD_GUI then DD_GUI.travel = nil end
  if DD_GUI and DD_GUI.MapperState and DD_GUI.MapperState.handlers then
    for _, handler_id in pairs(DD_GUI.MapperState.handlers) do
      if handler_id then
        pcall(killAnonymousEventHandler, handler_id)
      end
    end
    DD_GUI.MapperState.handlers = {}
  end
  if type(removeMapMenu) == "function" then
    pcall(removeMapMenu, "DD_GUI.Mapper")
  end
elseif target == "cleanup" then
  if DD_GUI and DD_GUI.remove_conflicting_generic_mapper then
    local removed = DD_GUI.remove_conflicting_generic_mapper(true)
    if removed then
      cecho("<yellow>Removed generic_mapper. Restart Mudlet before reconnecting if its map load was freezing this profile.<reset>\n")
    else
      cecho("<white>The conflicting generic_mapper package is not installed, or could not be removed.<reset>\n")
    end
  else
    cecho("<red>DD_GUI mapper cleanup is unavailable until bootstrap completes.<reset>\n")
  end
elseif target == "audit" then
  if DD_GUI and DD_GUI.mapper_audit then
    DD_GUI.mapper_audit()
  else
    cecho("<red>The Dragons Domain mapper is not loaded.<reset>\n")
  end
elseif target == "fit" then
  if DD_GUI and DD_GUI.mapper_fit_area then
    DD_GUI.mapper_fit_area()
  end
elseif target == "info" or target == "room" then
  if DD_GUI and DD_GUI.mapper_show_room_details then
    DD_GUI.mapper_show_room_details()
  else
    cecho("<red>The Dragons Domain mapper is not loaded.<reset>\n")
  end
elseif target == "safe" then
  map.configs = map.configs or {}
  map.configs.dd_safe_speedwalk = true
  cecho("<white>Mapper speedwalk safety is ON.<reset>\n")
elseif target == "fast" then
  map.configs = map.configs or {}
  map.configs.dd_safe_speedwalk = false
  local info = gmcp and gmcp.Room and gmcp.Room.Info
  if DD_GUI.room_withheld or (info and info.visibility == "visible") then
    cecho("<yellow>Fast travel requested. DD4 still checks every step on this connection.<reset>\n")
  else
    cecho("<yellow>Fast travel is on. Routes send without room confirmation.<reset>\n")
  end
elseif target == "reset" then
  if DD_GUI and DD_GUI.mapper_confirm_pending_area_reset then
    DD_GUI.mapper_confirm_pending_area_reset()
  else
    cecho("<red>No mapper area reset is waiting for confirmation.<reset>\n")
  end
elseif target == "cancel" then
  if DD_GUI and DD_GUI.mapper_cancel_area_reset then
    DD_GUI.mapper_cancel_area_reset()
  end
else
  cecho("<red>Do not understand mapper option \"" .. target .. "\"<reset>\n")
end
