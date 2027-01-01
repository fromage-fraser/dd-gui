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
dofile(src .. "AssetPaths.lua")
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
-- Run the real fitter with the usual caption area and asymmetric margins.
local function geometry(w, parent)
        function w:move(x,y) self.x,self.y = x,y end
        function w:resize(width,height) self.w,self.h = width,height end
        function w:get_x() return self.x + (parent and parent:get_x() or 0) end
        function w:get_y() return self.y + (parent and parent:get_y() or 0) end
        function w:get_width() return self.w end
        function w:get_height() return self.h end
        function w:setBackgroundImage() end
        w:move(0,0)
        return w
end
local box = geometry(DD_GUI.EnemyBox)
box:move(15,10)
geometry(EnemyConsole,box)
local function panel(w,h)
        box:resize(w,h)
        EnemyConsole:move(w*0.04,h*0.06)
        EnemyConsole:resize(w*0.92,h*0.91)
end
panel(387,286)
local art = geometry(EnemyTPConsoleTop,EnemyConsole)
art.name = "art"
art:resize(EnemyConsole:get_width(),EnemyConsole:get_height()*0.69)
EnemyImageFrame = geometry(widget(),EnemyConsole)
function Geyser.Label:new(_,parent) return geometry(widget(),parent) end
function registerAnonymousEventHandler() end
getImageSize = nil
DD_GUI.ImageFit = nil
dofile(src .. "ImageFit.lua")
DD_GUI.asset_path = function(path) return path end
DD_GUI.pause_room_view(true)
advance(0.4)
advance(0.5)
assert(DD_GUI.camp_visible and EnemyInfoConsole.hidden)
assert(DD_GUI.ImageFit.widgets.art.path=="environments/campfire.png")
local function checkCamp()
        local f = EnemyImageFrame
        assert(math.abs(f:get_x()+f.w/2-box:get_x()-box.w/2)<=1)
        assert(math.abs(f:get_y()+f.h/2-box:get_y()-box.h/2)<=1)
        assert(math.abs(art.h-art.w*2/3)<=1)
        assert(art.x-f.x==14 and art.y-f.y==14 and f.w==art.w+28 and f.h==art.h+28)
        assert(f.x>=0 and f.y>=0 and f.x+f.w<=EnemyConsole.w and f.y+f.h<=EnemyConsole.h)
end
checkCamp()
assert(art.w>300 and math.abs((box.w-EnemyImageFrame.w)-(box.h-EnemyImageFrame.h))<=6)
for _,size in ipairs({{280,410},{660,260},{340,185}}) do
        panel(size[1],size[2])
        DD_GUI.ImageFit:refresh_all()
        checkCamp()
end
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
assert(not EnemyInfoConsole.hidden and math.abs(art.h-EnemyConsole.h*0.69)<=1)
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
assert(not next(DD_GUI.RoomFade.panels) and not EnemyInfoConsole.hidden)
print("PASS room fades, immediate data clearing, reversals, combat and cleanup")
