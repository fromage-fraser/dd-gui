-- Run only in a disposable Mudlet profile. The tests save and reload a layout.
local source = ...
if not getMudletHomeDir then return end
local home = getMudletHomeDir():gsub("\\", "/")
assert(home == os.getenv("DD4_MAP_TEST_HOME") and home:match("/profiles/DD4%-G01%-"))
DD_GUI = {current_way = function() end}
ms_path = home .. "/DD_GUI_Content"
lfs.mkdir(ms_path)
lfs.mkdir(ms_path .. "/layout")
for _, name in ipairs({"GoldBoxTheme", "FrameGrid", "BoxesDefinitions", "ResetLayout", "compass.resize"}) do
  dofile(source .. "src/scripts/DD/" .. name .. ".lua")
end

local width, height = 1660, 868
main = Geyser.Container:new({name = "test.compass.window", x = 0, y = 0, width = width, height = height})
getMainWindowSize = function() return width, height end

local function check(default)
  local x, y, w, h = compass.back:pixel_geometry()
  local gx, gy, grid, gh = compass.box:pixel_geometry()
  assert(w == h and grid == gh and grid > 0 and grid < w, "frame or grid stretched")
  assert(gx >= x and gy >= y and gx + grid <= x + w and gy + grid <= y + h)
  if default then
    assert(math.abs(x - 0.54 * width) <= 1 and math.abs(y + h - 0.91 * height) <= 1)
    assert(w <= math.ceil(0.24 * height) and x + w < 0.72 * width)
  end
  for index, key in ipairs(compass.buttons) do
    local a, b, side, other = compass[key]:pixel_geometry()
    assert(side == other and side * 3 == grid, key .. " isn't square")
    assert(a == gx + ((index - 1) % 3) * side and b == gy + math.floor((index - 1) / 3) * side, key)
  end
  DD_GUI.FrameGrid:render()
  local bounds = DD_GUI.FrameGrid.region_by_id.CompassBox.bounds
  assert(bounds.width == bounds.height and bounds.width == w)
  return w
end

local function window(w, h, default)
  width, height = w, h
  main:resize(w, h)
  raiseEvent("sysWindowResizeEvent", w, h)
  return check(default)
end

-- A saved default in older profiles can have a pixel height from a different monitor.
local old = DD_GUI.new_adjustable_container({
  name = "compass.back", x = "54%", y = "70%", width = "11%", height = 184,
}, main)
old:save()
old:delete()
build_compass()
local original = check(true)
assert(original == 183)
for _, size in ipairs({{1024, 768}, {1920, 1080}, {2560, 1000}, {3440, 1080},
                       {1049, 1064}, {900, 1200}, {837, 555}}) do
  window(size[1], size[2], true)
end
compass.back:save()
build_compass()
check(true)
assert(window(1660, 868, true) == original)

-- The move handle sets a personal anchor. Keep it on resize and after reload.
local mx, my = 0, 0
getMousePosition = function() return mx, my end
DD_GUI.Layout.enabled = true
dd_gui_compass_handle_click({button = "LeftButton"})
mx, my = -200, -100
dd_gui_compass_handle_move({})
dd_gui_compass_handle_release({button = "LeftButton"})
local x, y = compass.back.x, compass.back.y
assert(x ~= "54%" and y ~= "70%")
assert(window(1137, 729, false) < original)
build_compass()
check(false)
assert(compass.back.x == x and compass.back.y == y)
compass.back:move("42%", "38%")
compass.back:resize("13%", "21%")
check(false)
window(1903, 902, false)
assert(compass.back.x == "42%" and compass.back.y == "38%" and compass.back.width == "13%")
DD_GUI.reset_layout()
check(true)
assert(window(1660, 868, true) == original)
return "PASS square frame, nine keys, resizing, saved layouts, moving and reset"
