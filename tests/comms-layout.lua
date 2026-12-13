-- Mudlet can keep a hidden console's old viewport even though Geyser resized it.
DD_GUI = {}
dofile("src/scripts/DD/ChannelConsole.lua")
local comms = DD_GUI.Comms
local width, resizes = 387.3, 0
local function console(name, columns)
        return {
                name = name, columns = columns, wrapAt = 62,
                show = function(self) self.visible = true end,
                hide = function(self) self.visible = false end,
                get_width = function() return width end,
                get_height = function() return 180 end,
                reposition = function(self) self.columns = self.wrapAt - 1 end,
        }
end
comms.consoles = { all = console("all", 61), yell = console("yell", 28), shout = console("shout", 28) }
comms.channel_state = { yell = {access=true, enabled=true}, shout = {access=true, enabled=true} }
function getColumnCount(name) return comms.consoles[name].columns end
function resizeWindow(name, w, h)
        assert(comms.consoles[name].visible and w == math.floor(width) - 1 and h == 180)
        resizes = resizes + 1
end

comms:switch_tab("all")
assert(resizes == 0)
for _, name in ipairs({"yell", "shout"}) do
        comms:switch_tab(name)
        assert(ChannelConsole == comms.consoles[name] and ChannelConsole.columns == 61)
end
comms:switch_tab("yell")
assert(resizes == 2 and not comms.consoles.shout.visible)

-- The panel got narrower while Shout was hidden.
width = 250
comms.consoles.shout.wrapAt = 39
comms:switch_tab("shout")
assert(resizes == 3 and ChannelConsole.columns == 38)
print("Comms layout tests passed")
