local function first_enemy(enemies)
        if type(enemies) ~= "table" or type(enemies[1]) ~= "table" then
                return nil
        end

        -- Older GMCP payloads wrapped the enemy rows one level deeper;
        -- the current web-gate payload sends a flat array of enemy objects.
        if enemies[1].name ~= nil or enemies[1].hp ~= nil or
           enemies[1].maxhp ~= nil then
                return enemies[1]
        end

        if type(enemies[1][1]) == "table" then
                return enemies[1][1]
        end

        return nil
end

local function mob_portrait(enemy)
        -- DD4 sends the vnum as isnpc on some connections. Zero is a player.
        local id = tonumber(enemy.vnum) or tonumber(enemy.isnpc) or 0
        if id > 0 then return DD_GUI.enemy_portrait_path(id, enemy.name) end
end

local function paint_enemy(path)
        EnemyTPConsoleTop:clear()
        DD_GUI.ImageFit:set(EnemyTPConsoleTop, EnemyConsole, path, {
                fallback = { width = 560, height = 300 },
                frame = EnemyImageFrame,
                align_x = "center",
                stretch = true,
        })
end

local function raise_hitpoints()
        -- The gauge and caption share the panel with the picture.
        if EnemyConsoleHitpointsContainer and EnemyConsoleHitpointsContainer.raise then
                EnemyConsoleHitpointsContainer:raise()
        end
        if EnemyConsoleHitpoints and EnemyConsoleHitpoints.raise then
                EnemyConsoleHitpoints:raise()
        end
        if EnemyHitpointsLabel and EnemyHitpointsLabel.raise then
                EnemyHitpointsLabel:raise()
        end
end

function DD_GUI.refresh_enemy_image(path)
        -- A download can finish after a switch of opponent or during the death fade.
        local char = gmcp and gmcp.Char
        if DD_GUI.enemy_panel_mode ~= "combat" or DD_GUI.enemy_defeat_active or
           DD_GUI.enemy_defeat_phase or not char or not char.Vitals or
           tonumber(char.Vitals.position) ~= 6 or not EnemyTPConsoleTop or
           not EnemyConsole or not DD_GUI.ImageFit then return end

        local enemy = first_enemy(char.Enemies)
        local portrait = enemy and mob_portrait(enemy)
        if not portrait or DD_GUI.asset_path(portrait) ~= path or not file_exists(path) then return end

        paint_enemy(path)
        raise_hitpoints()
        if DD_GUI.Inspection then DD_GUI.Inspection:raise() end
end

function update_enemy()
        local asset_path = DD_GUI.asset_path or function(relative_path)
                return ms_path .. "/" .. relative_path
        end

        local enemies = gmcp and gmcp.Char and gmcp.Char.Enemies
        local enemy = first_enemy(enemies)
        local position = gmcp and gmcp.Char and gmcp.Char.Vitals and
                tonumber(gmcp.Char.Vitals.position)

        if DD_GUI.prioritize_content_queue then
                DD_GUI.prioritize_content_queue()
        end

        if type(enemy) == "table" and
           position == 6 then

                local transition_in_progress = DD_GUI.enemy_defeat_active or
                        DD_GUI.enemy_defeat_phase == "replacement"
                if transition_in_progress and
                   DD_GUI.cancel_enemy_defeat_transition then
                        -- A live enemy takes priority over the previous
                        -- defeat transition. Do not leave the new image and
                        -- hitpoint bar hidden behind its fade layer.
                        DD_GUI.cancel_enemy_defeat_transition()
                        transition_in_progress = false
                end

                local entering_combat = DD_GUI.enemy_panel_mode ~= "combat"
                if entering_combat and DD_GUI.cancel_enemy_panel_flash then
                        DD_GUI.cancel_enemy_panel_flash()
                end
                if entering_combat and DD_GUI.cancel_enemy_combat_pulse then
                        DD_GUI.cancel_enemy_combat_pulse()
                end
                DD_GUI.camp_visible = nil
                if DD_GUI.camp_frame then DD_GUI.camp_frame(false) end
                DD_GUI.enemy_panel_mode = "combat"
                if DD_GUI.RoomFade then DD_GUI.RoomFade:cancel("travel") end
                local room = gmcp.Room and gmcp.Room.Info
                if type(room) == "table" and room.vnum ~= nil then
                        DD_GUI.enemy_panel_room_vnum = tostring(room.vnum)
                end
                if DD_GUI.start_enemy_combat_pulse then
                        DD_GUI.start_enemy_combat_pulse()
                elseif DD_GUI.set_enemy_panel_border then
                        DD_GUI.set_enemy_panel_border(
                                DD_GUI.Theme and DD_GUI.Theme.colors.bright_frame or
                                        "rgb(205,48,60)"
                        )
                end
                if EnemyInfoConsole and EnemyInfoConsole.resize then
                        EnemyInfoConsole:resize("92%", "14%")
                end
                if DD_GUI.set_enemy_hitpoints_visible then
                        DD_GUI.set_enemy_hitpoints_visible(true)
                end
                EnemyConsole:clear()
                EnemyInfoConsole:clear()
                local portrait = mob_portrait(enemy) or "mobs/20412_the_destroyer.png"
                local image = asset_path(portrait)
                paint_enemy(file_exists(image) and image or asset_path("mobs/0_default.png"))

                if enemy.name ~= nil then
                        EnemyInfoConsole:cecho("<white>Enemy: <reset>"..string.format("%-22s", firstToUpper(enemy.name)))
                        EnemyInfoConsole:cecho("\n<white>Lvl: <reset>" ..string.format("%-3s", enemy.level))

                        local enemy_hp = tonumber(enemy.hp) or 0
                        local enemy_maxhp = tonumber(enemy.maxhp) or 0
                        if enemy_maxhp > 0 then
                                enemy_hp = math.max(0, math.min(enemy_hp, enemy_maxhp))
                                EnemyConsoleHitpoints:setValue(
                                        (enemy_hp * 1000) / enemy_maxhp,
                                        1000
                                )
                        else
                                EnemyConsoleHitpoints:setValue(0, 1000)
                        end

                        raise_hitpoints()
                end
                if DD_GUI.Inspection then DD_GUI.Inspection:raise() end
        elseif DD_GUI.maybe_start_enemy_defeat_transition and
               DD_GUI.maybe_start_enemy_defeat_transition() then
                return
        end
end
