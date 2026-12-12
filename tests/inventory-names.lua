-- Run with Lua 5.1. Exercise the renderer without modifying the GMCP table.
dofile("src/scripts/DD/UpdateFunctions/update_inventory.lua")
local rows = {}
InventoryConsole = {
  clear = function() rows = {} end, resetAutoWrap = function() end,
  cecho = function(_, s) assert(s == "<white>(  2)<reset> ") end,
  echo = function(_, s) rows[#rows+1] = s end,
}
local cases = {
  {" [38;5;39m(Invis) [0m  [38;5;34m[_?_] [0m a Winged Helmet", "a Winged Helmet"},
  {" [38;5;121m(Glowing) [0m  [38;5;39m[Rare] [0m a snake headed whip", "a snake headed whip"},
  {"[38;5;34m(Uncommon)[0m a red dragon claw", "a red dragon claw"},
  {"a two- [38;5;39mtoned [0m blade", "a two-toned blade"},
  {"\27[31ma ruby\27[m on a \27[38:2::12:255:3mchain\27[0m", "a ruby on a chain"},
  {"a \27[1;34mWinged\27[0m Helmet", "a Winged Helmet"},
  {"[#127] a plain <1,2,3> token", "a plain <1,2,3> token"},
  {"some poison", "some poison"},
}
for _, case in ipairs(cases) do
  local item = {quan=2, short_desc=case[1]}
  gmcp = {Char={Items={{item}}}}
  update_inventory()
  assert(#rows == 1 and rows[1] == case[2] .. "\n", tostring(rows[1]))
  assert(item.short_desc == case[1])
end
print("Plain inventory checks passed")
