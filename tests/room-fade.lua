-- Run from the checkout with Lua 5.1. No Mudlet profile is needed.
local src = "src/scripts/DD/"
local time, timers = 10, {}
function getEpoch() return time end
function tempTimer(_, callback)
        timers[#timers + 1] = callback
        return #timers
end
function killTimer(id) timers[id] = false end
local function advance(seconds)
        time = time + seconds
        local last = #timers
        for i = 1, last do
                local callback = timers[i]
                timers[i] = false
                if callback then callback() end
        end
end
local function widget()
        return {
                show = function(self) self.hidden = false end,
                hide = function(self) self.hidden = true end,
                clear = function() end,
                raise = function() end,
                setStyleSheet = function(self, css)
                        self.shade = tonumber(css:match("rgba%(0,0,0,(%d+)%)"))
                        assert(self.shade ~= 1, "Qt treats 1 as opaque")
                end,
        }
end
Geyser = {Label = {new = widget}}
DD_GUI = {Mapper = widget(), MapBox = {}, EnemyBox = {}, enemy_panel_mode = "travel"}
EnemyTPConsoleTop = widget()
EnemyInfoConsole = widget()
EnemyConsole = widget()
EnemyInfoConsole.cecho = function() end
DD_GUI.ImageFit = {set = function(_, top) top:show() end}
DD_GUI.asset_path = function() return "synthetic.png" end
function file_exists() return false end
gmcp = {Room = {}, Char = {Vitals = {position = 8}}}
dofile(src .. "RoomFade.lua")
dofile(src .. "CompassExits.lua")
dofile(src .. "UpdateFunctions/update_travel.lua")

local function see()
        gmcp.Room.Info = {vnum = 3001, name = "Temple", area = "Midgaard", sector = 1}
        assert(DD_GUI.resume_room_view())
end
local function hidden(value)
        assert((not not DD_GUI.Mapper.hidden) == value)
        assert((not not EnemyTPConsoleTop.hidden) == value)
end
local panels = DD_GUI.RoomFade.panels
see()
DD_GUI.pending_exit_move = {}
DD_GUI.pause_room_view()
assert(not gmcp.Room.Info and not DD_GUI.pending_exit_move and DD_GUI.room_withheld)
hidden(false)
advance(0.18)
assert(panels.map.layer.shade == 127 or panels.map.layer.shade == 128)
assert(panels.map.layer.shade == panels.travel.layer.shade)
DD_GUI.pause_room_view()
update_travel()
advance(0.2)
hidden(true)
see()
hidden(false)
assert(panels.map.layer.shade == 255 and panels.travel.layer.shade == 255)
advance(0.23)
assert(panels.map.layer.shade > 0 and panels.map.layer.shade < 255)
advance(0.205)
assert(panels.map.layer.shade == 0)
advance(0.1)
assert(panels.map.layer.hidden and panels.travel.layer.hidden)
-- A wake-up during the fade must invalidate even an already queued callback.
DD_GUI.pause_room_view()
advance(0.1)
local stale = timers[panels.map.timer]
local alpha = panels.map.layer.shade
see()
assert(panels.map.layer.shade == alpha)
stale()
advance(0.5)
hidden(false)
-- Combat takes over the left panel and a second blackout still covers the map.
DD_GUI.pause_room_view()
advance(0.12)
gmcp.Char.Vitals.position = 6
DD_GUI.enemy_panel_mode = "combat"
DD_GUI.RoomFade:cancel("travel")
update_travel()
advance(0.6)
assert(DD_GUI.Mapper.hidden and not EnemyTPConsoleTop.hidden)
gmcp.Char.Vitals.position = 8
update_travel()
advance(0.5)
hidden(true)
-- Invalid room data continues to withhold both views.
gmcp.Room.Info = {vnum = 0}
assert(not DD_GUI.resume_room_view())
hidden(true)
see()
advance(0.5)
hidden(false)
-- Voluntary sleep and meditation share the same travel-only picture.
local picture
DD_GUI.ImageFit.set = function(_, top, _, path) picture = path top:show() end
DD_GUI.asset_path = function(path) return path end
DD_GUI.pause_room_view(true)
advance(0.4)
advance(0.5)
assert(DD_GUI.camp_visible and picture=="environments/campfire.png")
assert(DD_GUI.Mapper.hidden and not EnemyTPConsoleTop.hidden)
assert(not gmcp.Room.Info and DD_GUI.room_withheld)
DD_GUI.pause_room_view(true)
assert(not panels.travel.run)
see()
advance(0.15)
assert(DD_GUI.camp_visible)
advance(0.25)
advance(0.5)
assert(not DD_GUI.camp_visible and not DD_GUI.camping)
hidden(false)
-- A spell takes precedence even if the first fade is still running.
DD_GUI.pause_room_view(true)
advance(0.1)
DD_GUI.pause_room_view(false)
advance(0.5)
hidden(true)
assert(not DD_GUI.camp_visible)
DD_GUI.pause_room_view(true)
advance(0.5)
assert(DD_GUI.camp_visible)
DD_GUI.pause_room_view(false)
advance(0.5)
hidden(true)
see()
advance(0.5)
DD_GUI.pause_room_view()
DD_GUI.RoomFade:reset()
advance(0.5)
hidden(true)
assert(not next(DD_GUI.RoomFade.panels))
print("PASS room fades, immediate data clearing, reversals, combat and cleanup")
