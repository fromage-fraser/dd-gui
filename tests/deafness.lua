-- Lua 5.1. Exercise the actual icon builder, event handler and affect list.
DD_GUI = {}
gmcp = {Char = {Affect = {{}}, Vitals = {}}}
local text = ""
local function echo(_, s) text = text .. s end
AffectsConsole = {
  clear = function() text = "" end,
  resetAutoWrap = function() end,
  getColumnCount = function() return 68 end,
  cecho = echo, decho = echo, echo = echo,
}
Geyser = {Label = {}}
function Geyser.Label:new(spec)
  function spec:show() self.shown = true end
  function spec:hide() self.shown = false end
  function spec:setStyleSheet(css) self.css = css end
  function spec:move(x, y) self.x, self.y = x, y end
  return spec
end
dofile("src/scripts/DD/HelperFunctions/order_table_functions.lua")
dofile("src/scripts/DD/UpdateFunctions/update_affects.lua")
local f = assert(io.open("src/scripts/DD/CharsheetConsole.lua"))
local source = f:read("*a")
f:close()
assert(loadstring(source .. "\nbuild_portrait_condition_icons()"))()
local icons = DD_GUI.PortraitConditionIcons
local function render(records)
  gmcp.Char.Affect = {records}
  update_affects()
  return text
end
assert(not icons.deaf.active)
assert(render({{name="deafness", duration="2", unit="rounds"}}):find("2 rounds"))
assert(icons.deaf.active and icons.deaf.icon.shown)
local alpha = icons.deaf.alpha
assert(render({{name="deafness", duration="1", unit="rounds"}}):find("1 round"))
assert(icons.deaf.alpha < alpha and icons.deaf.alpha > 128)
local blind = {name="blindness", duration="2"}
assert(render({blind, {name="test", gives="Deafness", duration="3"}}):find("3 hrs"))
assert(icons.deaf.active and icons.blind.active)
assert(icons.deaf.icon.x ~= icons.blind.icon.x)
render({blind})
assert(icons.blind.active and not icons.deaf.active and not icons.deaf.icon.shown)
render({{name="deafness", duration="0"}})
assert(icons.deaf.active)
render({{gives="deaf", duration="-1"}})
assert(icons.deaf.alpha == 255)
render({{name="cure deafness", duration="1"}})
assert(not icons.deaf.active)
render({})
assert(not icons.deaf.active and not icons.blind.active)
print("PASS portrait hearing and duration")
