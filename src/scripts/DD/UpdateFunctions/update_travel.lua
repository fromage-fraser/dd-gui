-- Use the same braided sides and square joints as the rest of DD-GUI.
local trim, parent, hidden_caption = {}, nil, nil
function DD_GUI.camp_frame(visible, x, y, w, h)
    -- Even an empty caption console paints black over the bottom of the fire.
    if visible and EnemyInfoConsole and not EnemyInfoConsole.hidden then
        hidden_caption = EnemyInfoConsole
        hidden_caption:hide()
    elseif not visible and hidden_caption then
        if hidden_caption == EnemyInfoConsole then hidden_caption:show() end
        hidden_caption = nil
    end
    if not visible or parent ~= EnemyConsole then
        for _,label in ipairs(trim) do label:hide() end
    end
    if not visible or not x or not Geyser or not Geyser.Label then return end
    if parent ~= EnemyConsole then trim,parent = {},EnemyConsole end
    local function part(i, image, left, top, width, height)
        local label = trim[i]
        if not label then
            label = Geyser.Label:new({name="DD_GUI.CampBorder"..i,x=0,y=0,width=1,height=1},parent)
            label:setStyleSheet("background-color: transparent; border: none;")
            local file = DD_GUI.asset_path("frame/"..image..".png")
            if i<=4 and label.setTiledBackgroundImage then label:setTiledBackgroundImage(file)
            else label:setBackgroundImage(file,"border") end
            if DD_GUI.set_widget_clickthrough then DD_GUI.set_widget_clickthrough(label,true) end
            trim[i] = label
        end
        label:move(math.floor(left+0.5),math.floor(top+0.5))
        label:resize(math.max(1,math.floor(width+0.5)),math.max(1,math.floor(height+0.5)))
        label:show()
        label:raise()
    end
    part(1,"horizontal",x,y,w,10)
    part(2,"horizontal",x,y+h-10,w,10)
    part(3,"vertical",x,y,10,h)
    part(4,"vertical",x+w-10,y,10,h)
    part(5,"node",x,y,14,14)
    part(6,"node",x+w-14,y,14,14)
    part(7,"node",x,y+h-14,14,14)
    part(8,"node",x+w-14,y+h-14,14,14)
end

local function leaveCamp()
    DD_GUI.camp_visible = nil
    DD_GUI.camp_frame(false)
end

function update_travel()

    local asset_path = DD_GUI.asset_path or function(relative_path)
            return ms_path .. "/" .. relative_path
    end

    local vitals = gmcp and gmcp.Char and gmcp.Char.Vitals
    local room = gmcp and gmcp.Room and gmcp.Room.Info
    if DD_GUI.room_withheld then
            -- The travel picture shares a panel with the current opponent.
            if vitals and tonumber(vitals.position) == 6 and DD_GUI.enemy_panel_mode == "combat" then
                    return
            end
            if DD_GUI.cancel_enemy_defeat_transition then DD_GUI.cancel_enemy_defeat_transition() end
            if DD_GUI.set_enemy_hitpoints_visible then DD_GUI.set_enemy_hitpoints_visible(false) end
            if DD_GUI.camping and DD_GUI.camp_visible and DD_GUI.enemy_panel_mode=="camp" then
                if DD_GUI.RoomFade then DD_GUI.RoomFade:reveal("travel") end
                return
            end
            DD_GUI.enemy_panel_mode = "paused"
            local function hide()
                    if DD_GUI.enemy_panel_mode ~= "paused" then return end
                    if EnemyInfoConsole then EnemyInfoConsole:clear() end
                    if EnemyConsole then EnemyConsole:clear() end
                    if EnemyTPConsoleTop then
                            EnemyTPConsoleTop:clear()
                            if DD_GUI.room_withheld and DD_GUI.camping and DD_GUI.ImageFit then
                                DD_GUI.enemy_panel_mode = "camp"
                                DD_GUI.camp_visible = true
                                DD_GUI.ImageFit:set(EnemyTPConsoleTop,EnemyConsole,
                                    asset_path("environments/campfire.png"),
                                    {fallback={width=1536,height=1024}, frame=EnemyImageFrame,
                                     full_panel=DD_GUI.EnemyBox, align_x="center", stretch=false, inset=14})
                                if DD_GUI.RoomFade then DD_GUI.RoomFade:reveal("travel") end
                            else
                                leaveCamp()
                                EnemyTPConsoleTop:hide()
                            end
                    end
            end
            if DD_GUI.RoomFade then DD_GUI.RoomFade:darken("travel", hide) else hide() end
            return
    end
    if type(vitals) ~= "table" or type(room) ~= "table" or (tonumber(room.vnum) or 0) <= 0 then
            return
    end

    if DD_GUI.camp_visible then
        local function restoreRoom()
            if DD_GUI.room_withheld or not DD_GUI.camp_visible then return end
            leaveCamp()
            update_travel()
        end
        if DD_GUI.RoomFade then DD_GUI.RoomFade:darken("travel",restoreRoom) else restoreRoom() end
        return
    end

    if DD_GUI.prioritize_content_queue then
            DD_GUI.prioritize_content_queue()
    end

    if (tonumber(vitals.position) ~= 6) then

            if DD_GUI.set_enemy_hitpoints_visible then
                    DD_GUI.set_enemy_hitpoints_visible(false)
            end

            if DD_GUI.maybe_start_enemy_defeat_transition and
               DD_GUI.maybe_start_enemy_defeat_transition() then
                    return
            end

            local previous_mode = DD_GUI.enemy_panel_mode
            local room_changed = false
            if DD_GUI.enemy_panel_room_changed then
                    room_changed = DD_GUI.enemy_panel_room_changed(
                            gmcp.Room.Info.vnum
                    )
            end
            DD_GUI.enemy_panel_mode = "travel"
            if previous_mode == "combat" then
                    if DD_GUI.cancel_enemy_combat_pulse then
                            DD_GUI.cancel_enemy_combat_pulse()
                    end
                    if DD_GUI.cancel_enemy_panel_flash then
                            DD_GUI.cancel_enemy_panel_flash()
                    end
            end
            if room_changed and DD_GUI.flash_enemy_panel then
                    DD_GUI.flash_enemy_panel()
            elseif not DD_GUI.enemy_panel_flash_active and
                   DD_GUI.set_enemy_panel_border then
                    DD_GUI.set_enemy_panel_border(
                            DD_GUI.Theme and DD_GUI.Theme.colors.frame or
                                    "rgb(151,27,39)"
                    )
            end

            -- Travel mode has three lines of room metadata. The info console
            -- shares the panel with the combat summary, so give it the
            -- unused lower space while the enemy gauge is hidden.
            if EnemyInfoConsole and EnemyInfoConsole.resize then
                    EnemyInfoConsole:resize("92%", "22%")
            end

            EnemyConsole:clear()
            if not DD_GUI.enemy_panel_flash_active and
               DD_GUI.set_enemy_panel_border then
                    DD_GUI.set_enemy_panel_border(
                            DD_GUI.Theme and DD_GUI.Theme.colors.frame or
                                    "rgb(151,27,39)"
                    )
            end
            EnemyInfoConsole:clear()
            if DD_GUI.set_enemy_hitpoints_visible then
                    DD_GUI.set_enemy_hitpoints_visible(false)
            end
            local room_image = asset_path("avatars/default_char.png")
            local sector_name = "Unknown"

            --Room images based on sector types
            if (tonumber(gmcp.Room.Info.sector) == 0) then
            room_image = asset_path("environments/0_sect_inside.png")
            sector_name = "Inside"
            elseif (tonumber(gmcp.Room.Info.sector) == 1) then
            room_image = asset_path("environments/1_sect_city.png")
            sector_name = "City"
            elseif (tonumber(gmcp.Room.Info.sector) == 2) then
            room_image = asset_path("environments/2_sect_field.png")
            sector_name = "Field"
            elseif (tonumber(gmcp.Room.Info.sector) == 3) then
            room_image = asset_path("environments/3_sect_forest.png")
            sector_name = "Forest"
            elseif (tonumber(gmcp.Room.Info.sector) == 4) then
            room_image = asset_path("environments/4_sect_hills.png")
            sector_name = "Hills"
            elseif (tonumber(gmcp.Room.Info.sector) == 5) then
            room_image = asset_path("environments/5_sect_mountain.png")
            sector_name = "Mountain"
            elseif (tonumber(gmcp.Room.Info.sector) == 6) then
            room_image = asset_path("environments/6_sect_water_swim.png")
            sector_name = "Water (Swimmable)"
            elseif (tonumber(gmcp.Room.Info.sector) == 7) then
            room_image = asset_path("environments/7_sect_water_noswim.png")
            sector_name = "Water (Unswimmable)"
            elseif (tonumber(gmcp.Room.Info.sector) == 8) then
            room_image = asset_path("environments/8_sect_underwater.png")
            sector_name = "Underwater"
            elseif (tonumber(gmcp.Room.Info.sector) == 9) then
            room_image = asset_path("environments/9_sect_air.png")
            sector_name = "Air"
            elseif (tonumber(gmcp.Room.Info.sector) == 10) then
            room_image = asset_path("environments/10_sect_desert.png")
            sector_name = "Desert"
            elseif (tonumber(gmcp.Room.Info.sector) == 11) then
            room_image = asset_path("environments/11_sect_swamp.png")
            sector_name = "Swamp"
            elseif (tonumber(gmcp.Room.Info.sector) == 12) then
            room_image = asset_path("environments/12_sect_underwater_ground.png")
            sector_name = "Underwater (Ground)"
            end

            -- Custom room images.  If a custom room image exists, use it.

            local custom_room_path
            local room_name = string.lower(tostring(gmcp.Room.Info.name or ""))
            room_name = string.gsub(room_name, "/", "_")
            room_name = string.gsub(room_name, " ", "_")
            -- Sanitize the relative filename before asset_path() checks the
            -- profile-owned content directory. Sanitizing the resolved path
            -- afterward makes asset_path() fall back to the package folder.
            room_name = string.gsub(room_name, "'", "_")
            room_name = string.gsub(room_name, "<", "_")
            room_name = string.gsub(room_name, ">", "_")
            room_name = string.gsub(room_name, "{", "_")

            if (tonumber(gmcp.Room.Info.vnum) ~= 0) then
                    custom_room_path = asset_path("custom_rooms/"
                    ..tonumber(gmcp.Room.Info.vnum)
                    .."_"
                    ..room_name
                    ..".png")
            end

            if (custom_room_path and file_exists(custom_room_path)) then
                    room_image = custom_room_path
            end

            --display(ri_filename)

            --if (tonumber(gmcp.Room.Info.vnum) == 20695) then
            --        room_image = ms_path .. "/custom_rooms/20695_zeldas_cabin.png"
            --end

            --display(room_image)

            --if (tonumber(gmcp.Room.Info.vnum) == 20695) then
            --        room_image = ms_path .. "/custom_rooms/20695_zeldas_cabin.png"
            --end

            --display(room_image)

            EnemyTPConsoleTop:clear()
            --EnemyTPConsoleTop:setBackgroundImage([[
            --background-image: url(]] .. room_image .. [[);
            --border: 4px solid;
            --background-position: top left;
            --background-repeat: no-repeat;]],
            --"style")

            DD_GUI.ImageFit:set(
                    EnemyTPConsoleTop,
                    EnemyConsole,
                    room_image,
                    {
                            fallback = { width = 560, height = 300 },
                            frame = EnemyImageFrame,
                            align_x = "center",
                            stretch = true,
                    }
            )

            local stripped_room_name = string.gsub(gmcp.Room.Info.name, "\{[a-zA-Z]", "")
            stripped_room_name = string.gsub(stripped_room_name, "\<%d+\>", "")

            if (#stripped_room_name) > 31 then
                    for i = #stripped_room_name, 32, -1 do
                            stripped_room_name = replace_char(i, stripped_room_name, "")
                    end
                    stripped_room_name = replace_char(31, stripped_room_name, '.')
                    stripped_room_name = replace_char(30, stripped_room_name, '.')
            end

            local trimmed_area_name = tostring(gmcp.Room.Info.area or "Unknown")

            if (#trimmed_area_name) > 14 then
                    for i = #trimmed_area_name, 15, -1 do
                            trimmed_area_name = replace_char(i, trimmed_area_name, "")
                    end
                    trimmed_area_name = replace_char(14, trimmed_area_name, '.')
                    trimmed_area_name = replace_char(13, trimmed_area_name, '.')
            end

            EnemyInfoConsole:clear()
            local room_flags = {}
            local raw_flags = gmcp.Room.Info.flags
            if type(raw_flags) == "string" then
                    for _, value in ipairs(split_str(raw_flags)) do
                            if value ~= "" and value ~= "no_mob" then
                                    value = firstToUpper(value)
                                    value = string.gsub(value, "_", " ")
                                    table.insert(room_flags, value)
                            end
                    end
            elseif type(raw_flags) == "table" then
                    for _, value in ipairs(raw_flags) do
                            value = tostring(value)
                            if value ~= "" and value ~= "no_mob" then
                                    value = firstToUpper(value)
                                    value = string.gsub(value, "_", " ")
                                    table.insert(room_flags, value)
                            end
                    end
            end

            local room_flags_text = #room_flags > 0 and
                    table.concat(room_flags, ", ") or "None"

            EnemyInfoConsole:cecho(
            string.format("<white>Area: <ansi_white>%-15s",
            trimmed_area_name)
            ..string.format("<white>Type: <ansi_white>%-10s\n",
            sector_name)
            ..string.format("<white>Room: <ansi_white>%-30s\n",
            stripped_room_name)
            ..string.format("<white>Room flags: <ansi_white>%s",
            room_flags_text)
            )
            if DD_GUI.RoomFade then DD_GUI.RoomFade:reveal("travel") end
            if DD_GUI.Inspection then DD_GUI.Inspection:raise() end
    end
end
