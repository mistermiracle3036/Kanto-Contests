-- Save test for the Blackthorn lobby's rear wall (map-design update). On
-- Crystal the lobby's back row (y 0) becomes solid wall, so a save made
-- standing there must load one step down, on floor, and never on the
-- judge (4,1). Gold/Silver keep their hall, so their saves are untouched.
-- It changes where a save puts the player, so it runs before the phone.
-- Run from engine/ with the real loader (tests.modkit, as release_behavior_test):
--   luajit <kc>/tests/blackthorn_wall_save_test.lua <kc dir> <crystal cache>
package.path='./?.lua;./?/init.lua;'..package.path
local T=require('tests.modkit')
local GV=require('src.core.GameVersion')
local modDir=assert(arg[1]):gsub('\\','/')
local root,folder=modDir:match('^(.*)/([^/]+)$')
local cache=assert(arg[2])
local function data()
  local d=T.fixtures.fresh()
  d.pokemon=assert(loadfile(cache..'/pokemon.lua'))()
  d.moves=assert(loadfile(cache..'/moves.lua'))()
  d.gen2Trainers=assert(loadfile(cache..'/trainers.lua'))()
  d.gen2Tilesets=assert(loadfile(cache..'/tilesets.lua'))()
  d.gen2Maps=assert(loadfile(cache..'/maps.lua'))()
  d.gen2Scripts=assert(loadfile(cache..'/scripts.lua'))()
  d.audio=assert(loadfile(cache..'/audio.lua'))()
  d.type_chart=assert(loadfile(cache..'/type_chart.lua'))()
  return d
end
local Runtime=require('src.mods.Runtime')
local function loadAs(version)
  GV.current=version
  local r=T.sdk.loadMods({folder},{generation=2,root=root,data=data()})
  T.eq(r.mods.kanto_contests and r.mods.kanto_contests.state,'loaded','kanto_contests loads on '..version)
  return r
end
local function landing(map,x,y)
  local raw={position={map=map,x=x,y=y,facing='down'}}
  Runtime.emit('save.loading',{raw=raw})
  return raw.position.x,raw.position.y
end

loadAs('crystal')
-- Floor after the update on row 1 is x 1..8 (x 0 and 9 are the tree and the
-- shelves); the judge stands on (4,1).
for x=0,9 do
  local want=(x==4) and 5 or math.max(1,math.min(8,x))
  local nx,ny=landing('KC_BLACKTHORN_CONTEST_HALL',x,0)
  T.eq(ny,1,('crystal: saved on the wall at x %d steps down to row 1'):format(x))
  T.eq(nx,want,('crystal: x %d lands on floor x %d'):format(x,want))
  T.check(not (nx==4 and ny==1),('crystal: x %d never lands on the judge'):format(x))
end
do
  local nx,ny=landing('KC_BLACKTHORN_CONTEST_HALL',3,4)
  T.check(nx==3 and ny==4,'crystal: a save elsewhere in the lobby is untouched')
  nx,ny=landing('KC_CIANWOOD_CONTEST_HALL',3,0)
  T.check(nx==3 and ny==0,'crystal: another hall is untouched')
end

loadAs('gold')
do
  local nx,ny=landing('KC_BLACKTHORN_CONTEST_HALL',2,0)
  T.check(nx==2 and ny==0,'gold: the hall is unchanged there, so the save is untouched')
end

T.finish('Blackthorn rear-wall save move')
