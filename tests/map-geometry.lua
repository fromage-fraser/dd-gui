-- Run with the repository root (trailing slash) in an empty Mudlet test profile.
local source = ...
if not getMudletHomeDir then return end
local home = getMudletHomeDir():gsub("\\","/")
assert(home == os.getenv("DD4_MAP_TEST_HOME") and home:match("/profiles/DD4%-G01%-"))
local scripts = source.."src/scripts/DD/"
DD_GUI = {MapStorage={
  matches=function() return true end, stage=function() end, replay=function() end
}}
dofile(scripts.."MapLandmarks.lua")
dofile(scripts.."MapDrawing.lua")
local slot = {areas={},personal={}}
local session = {environment=function() return 8 end}
local view = DD_GUI.MapDrawing.new(slot,session)
local function example(west,north)
  local c = {rooms={},edges={},pending={},revision="1",layout="1"}
  for _,p in ipairs({{27128,0,5,0},{27129,0,-2,0},{27130,1,5,0},
                      {27102,0,4,0},{27112,-4,6,-1}}) do
    local n = p[1]
    c.rooms[n] = {"r",n,1,p[2],p[3],p[4],8,"The Eerie Deep",0,
                  n==27128 and "Overlapping ruins" or ""}
  end
  if west then c.edges["27128w"]={"e",27128,"w",27130,1,"",1,0,0} end
  if north then c.edges["27128n"]={"e",27128,"n",27129,1,"",1,0,0} end
  c.edges["27128e"]={"e",27128,"e",27130,1,""}
  c.edges["27128s"]={"e",27128,"s",27102,1,""}
  c.edges["27102w"]={"e",27102,"w",27112,1,"",1,0,0}
  c.edges["27112u"]={"e",27112,"u",27102,1,""}
  return c
end
local function show(west,north)
  view:commit("shadowsea",example(west,north))
  return slot.personal.shadowsea["27128"].label
end
local pin = show(false,false)
assert(pin.title=="Overlapping ruins")
assert(slot.personal.shadowsea["27102"].label.title=="W to floor -1")
assert(not slot.personal.shadowsea["27112"].label)
assert(show(true,false).title=="Overlapping ruins / W → 27130")
local both = show(true,true)
assert(both.title=="Overlapping ruins / N → 27129 · W → 27130")
assert(both.id==pin.id and both.text==pin.text)
local lines = getCustomLines(27128)
assert(lines.w and lines.n and not lines.e and not lines.s)
assert(view:canWalk(27128,"w",27130) and view:canWalk(27128,"n",27129))
assert(getPath(27128,27129) and #speedWalkDir==1)
assert(show(false,true).title=="Overlapping ruins / N → 27129")
assert(not getCustomLines(27128).w and not view:canWalk(27128,"w",27130))
assert(view:canWalk(27128,"e",27130))
assert(show(false,false).title=="Overlapping ruins")
assert(not getCustomLines(27128).n and not getPath(27128,27129))

-- Test two independent offsets, including odd half-steps and a negative origin.
local c = example(false,false)
c.edges["27129w"]={"e",27129,"w",27102,1,"",0,1,1,-3,1,-4,6}
local function bent()
  view:commit("shadowsea",c)
  return slot.personal.shadowsea["27129"]["line.w"]
end
local line = bent()
assert(line.style=="dash line" and line.colour[1]==255)
assert(line.points[2][1]==-1.5 and line.points[2][2]==-1.5)
assert(line.points[3][1]==-2 and line.points[3][2]==1)
assert(line.points[4][1]==0 and line.points[4][2]==4)
local actual = assert(getCustomLines(27129).w).points
assert(#actual==3 and actual[1].x==-1.5 and actual[1].y==-1.5)
assert(actual[2].x==-2 and actual[2].y==1)
c.rooms[27129][4]=-3
line = bent()
assert(line.points[2][1]==-4.5 and line.points[3][1]==-5)
assert(getCustomLines(27129).w.points[1].x==-4.5)
assert(removeCustomLine(27129,"w"))
assert(addCustomLine(27129,{{-3,-2,0},{-8,3,0},{0,4,0}},"w","solid line",{120,100,90},true))
c.edges["27129w"][10]=2
assert(not bent() and slot.personal.shadowsea["27129"].private["line.w"])
assert(getCustomLines(27129).w.points[1].x==-8)
view:close()
return true
