-- Save test for the Blackthorn lobby's rear wall (map-design update). The
-- lobby's back row (y 0) becomes solid wall (Crystal in 0.37.82, Gold and
-- Silver too from 0.37.83), so a save made standing there must load one
-- step down, on floor, and never on the judge (4,1).
-- It changes where a save puts the player, so it runs before the phone.
-- Run from engine/ with the real loader (tests.modkit, as release_behavior_test):
--   luajit <kc>/tests/blackthorn_wall_save_test.lua <kc dir> <crystal cache> [game]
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
  local m=r.mods.kanto_contests
  T.eq(m and m.state,'loaded','kanto_contests loads on '..version)
  if not (m and m.state=='loaded') then print(version, m and m.state, m and tostring(m.error or m.err), r.errors and #r.errors) end
  return r
end
local function landing(map,x,y)
  local raw={position={map=map,x=x,y=y,facing='down'}}
  Runtime.emit('save.loading',{raw=raw})
  return raw.position.x,raw.position.y
end

-- Since 0.37.83 Gold and Silver have the same lobby, so all three games move.
-- Each game's own hall collision is read back too: the landing cell must be
-- floor in THAT game's variant, and row 0 must now be wall in every one.
local function hallCollision(version)
  local src=assert(io.open(modDir..'/main.lua','rb')):read('*a')
  local s=src:find('local KC_HALLS = {',1,true)
  local i=src:find('{',s,true)
  local depth,j=0,i
  while j<=#src do
    local c=src:sub(j,j)
    if c=='-' and src:sub(j,j+1)=='--' then j=src:find('\n',j,true) or #src
    elseif c=='"' or c=="'" then
      local k=j+1
      while src:sub(k,k)~=c do if src:sub(k,k)=='\\' then k=k+1 end k=k+1 end
      j=k
    elseif c=='{' then depth=depth+1
    elseif c=='}' then depth=depth-1 if depth==0 then break end end
    j=j+1
  end
  local halls=assert(loadstring('return '..src:sub(i,j)))()
  local lobby
  for _,h in pairs(halls) do if h.lobby.id=='KC_BLACKTHORN_CONTEST_HALL' then lobby=h.lobby end end
  local v=lobby.tiles.variants[version=='crystal' and 'crystal' or 'gs']
  return function(x,y)
    local b=lobby.blocks[math.floor(y/2)*lobby.width+math.floor(x/2)+1]
    return v.collision[b+1][(y%2)*2+(x%2)+1]
  end
end
-- One game per process (arg[3]: crystal, gold or silver; default all three):
-- a second loadMods in one process sometimes finds no mod (the loader's
-- isDir flake), which would read as a failed move.
for _,version in ipairs(arg[3] and {arg[3]} or {'crystal','gold','silver'}) do
  loadAs(version)
  local coll=hallCollision(version)
  -- Floor after the update on row 1 is x 1..8 (x 0 and 9 are the tree and
  -- the shelves); the judge stands on (4,1).
  for x=0,9 do
    local want=(x==4) and 5 or math.max(1,math.min(8,x))
    local nx,ny=landing('KC_BLACKTHORN_CONTEST_HALL',x,0)
    T.eq(coll(x,0),0x07,('%s: row 0 x %d is wall'):format(version,x))
    T.eq(ny,1,('%s: saved on the wall at x %d steps down to row 1'):format(version,x))
    T.eq(nx,want,('%s: x %d lands on floor x %d'):format(version,x,want))
    T.eq(coll(nx,ny),0x00,('%s: landing (%d,%d) is floor'):format(version,nx,ny))
    T.check(not (nx==4 and ny==1),('%s: x %d never lands on the judge'):format(version,x))
  end
  local nx,ny=landing('KC_BLACKTHORN_CONTEST_HALL',3,4)
  T.check(nx==3 and ny==4,version..': a save elsewhere in the lobby is untouched')
  nx,ny=landing('KC_CIANWOOD_CONTEST_HALL',3,0)
  T.check(nx==3 and ny==0,version..': another hall is untouched')
end

T.finish('Blackthorn rear-wall save move')
