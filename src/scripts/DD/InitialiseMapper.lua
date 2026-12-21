local lfs = require "lfs"

function dd_mapper_save_path()
        if DD_GUI.map_on_hold then return nil end
        if DD_GUI.map_trial and not (DD_GUI.MapSession and DD_GUI.MapSession.legacy) then
                local s = DD_GUI.MapSession
                if s and s.guard() then return s.slot.file end
                return nil
        end
        if not DD_GUI.shared_map_allowed() then return nil end
        return (getMudletHomeDir():gsub("\\", "/")) .. "/dragons_domain_mapper.dat"
end

local map_info_title_name = "DD_GUI.MapTitle"
local map_info_accent_name = "DD_GUI.MapTitleAccent"

local function compact_map_title(room_id)
        local id = tonumber(room_id)
        if not id or type(roomExists) ~= "function" then
                return ""
        end

        local exists_ok, exists = pcall(roomExists, id)
        if not exists_ok or not exists then
                return ""
        end

        local name_ok, name = pcall(getRoomName, id)
        if not name_ok or not name or tostring(name) == "" then
                return tostring(id)
        end

        local title = tostring(name):gsub("[\r\n]+", " ") .. " / " .. tostring(id)
        -- The native mapper wraps map-info fragments. Keep the title on one
        -- line so north rooms remain visible in the small embedded viewport.
        if #title > 40 then
                title = title:sub(1, 37):gsub("%s+%S*$", "") .. "..."
        end
        return title
end

function DD_GUI.apply_mapper_theme()
        if type(setConfig) == "function" then
                pcall(function()
                        -- Keep northern room symbols visible if the native
                        -- title reaches into the top of the map.
                        setConfig("mapInfoColor", {0, 0, 0, 0})
                end)
        end

        if type(registerMapInfo) ~= "function" or
           type(enableMapInfo) ~= "function" then
                return
        end

        pcall(function()
                registerMapInfo(map_info_title_name, function(room_id)
                        local title = compact_map_title(room_id)
                        if title == "" then
                                return ""
                        end
                        return title, false, false, 255, 255, 255
                end)
                disableMapInfo("Short")
                -- Older builds registered a red rule beneath the title. Hide
                -- that persisted map-info entry so it cannot cover northern
                -- rooms after an upgrade.
                disableMapInfo(map_info_accent_name)
                enableMapInfo(map_info_title_name)
        end)
end

function save_dd_mapper()
        if DD_GUI.map_on_hold then return false end
        if DD_GUI.map_trial then
                local s = DD_GUI.MapSession
                if not s then return false end
                if not s.legacy then return s.save() end
                if not s.guard() then return false end
        end
        if DD_GUI.mapper_load_error or DD_GUI.mapper_load_in_progress then return false end
        local path=dd_mapper_save_path()
        if not path then return false end
        local saved, error_message = saveMap(path)
        if not saved then
                cecho(string.format("<red>Unable to save Dragons Domain map: %s<reset>\n", error_message or "unknown error"))
        end

        return saved
end

local function safe_load_map(path)
        if type(loadMap) ~= "function" then
                return false, "Mudlet loadMap() is unavailable"
        end

        local ok, loaded, error_message = pcall(loadMap, path)
        if not ok then
                return false, tostring(loaded)
        end

        return loaded == true, error_message
end

-- Keep the exact file we opened. A second migration must never replace the first backup.
local function backup_mapper(source)
        local base = dd_mapper_save_path():gsub("%.dat$", ".before-school")
        local path = base .. ".dat"
        local suffix = 1
        while lfs.attributes(path) do
                suffix = suffix + 1
                path = base .. "-" .. suffix .. ".dat"
        end

        if source then
                local input = assert(io.open(source, "rb"))
                local data = input:read("*a")
                input:close()
                assert(data and #data > 0 and #data == lfs.attributes(source, "size"))
                local output = assert(io.open(path, "wb"))
                local wrote = output:write(data)
                local closed = output:close()
                assert(wrote and closed and lfs.attributes(path, "size") == #data)
        else
                assert(saveMap(path))
        end
        return path
end

local function load_player_map()
        local saved = dd_mapper_save_path()
        local home = getMudletHomeDir():gsub("\\", "/")
        local package = DD_GUI.package_path or (home .. "/DD_GUI")
        local source
        for _, path in ipairs({
                saved,
                package .. "/maps/dragons_domain_mapper.dat",
                home .. "/DD_GUI_Content/maps/dragons_domain_mapper.dat",
        }) do
                if lfs.attributes(path) then
                        source = path
                        break
                end
        end

        -- A package update can run while the player is already mapping.
        -- Never replace that session with the starter or an older disk copy.
        local resident = (DD_GUI.mapper_loaded or not source) and next(getRooms()) ~= nil
        if not resident then
                -- Read the distributed file directly. An old cached copy may have the same size.
                local path = source or (package .. "/maps/mud_school.dat")
                local loaded, err = safe_load_map(path)
                assert(loaded, err or ("Couldn't open " .. path))
                DD_GUI.mapper_loaded_path = path
        end

        local changed = DD_GUI.upgrade_mud_school(function()
                local backup = backup_mapper(source)
                DD_GUI.mapper_school_backup = backup
        end)
        if changed or (source and source ~= saved and not resident) then
                assert(saveMap(saved), "Couldn't save your upgraded map")
                DD_GUI.mapper_loaded_path = saved
        end
end

function initialise_mapper()
        if DD_GUI.map_on_hold then
                if DD_GUI.Mapper then DD_GUI.Mapper:hide() end
                DD_GUI.mapper_loaded=false
                return false
        end
        if DD_GUI.map_trial and not (DD_GUI.MapSession and DD_GUI.MapSession.legacy) then
                return DD_GUI.MapSession and DD_GUI.MapSession.bootstrap()
        end
        if not DD_GUI.shared_map_allowed() or DD_GUI.mapper_load_in_progress then return false end
        if DD_GUI.school_load_attempted then return DD_GUI.mapper_loaded == true end
        DD_GUI.school_load_attempted = true
        DD_GUI.mapper_load_in_progress = true
        expandAlias("ignores")
        local ok, err = pcall(load_player_map)
        DD_GUI.mapper_load_in_progress = false
        DD_GUI.mapper_loaded = ok
        if not ok then
                -- A later Room.Info event must never save a blank map over a failed load.
                DD_GUI.mapper_load_error = tostring(err)
                cecho("<red>Couldn't load or update your map. Map saving is paused: " ..
                        tostring(err) .. "<reset>\n")
                return false
        end
        return true
end
