-- Save test for the shared-catalog move (0.37.84). Contests no longer
-- registers KC_HONCHKROW or KC_MISMAGIUS; the catalog's HONCHKROW and
-- MISMAGIUS (Expanded Species) are the one identity. A save holding the old
-- private ids must load with every one of those Pokemon intact under the
-- catalog ids, wherever it was kept, and the Dusk Stone must evolve into the
-- catalog species when it is registered and do nothing when it is not.
-- It touches saved Pokemon, so it runs before the phone.
-- Run from engine/ with the real loader:
--   luajit <kc>/tests/catalog_species_save_test.lua <root> <kc folder> <es folder|-> <Crystal generated-data>
-- <root> holds both folders; pass "-" for the es folder to load Contests alone.
package.path='./?.lua;./?/init.lua;'..package.path
local T=require('tests.modkit')
require('src.core.GameVersion').current='crystal'
local root,kc,es,cache=assert(arg[1]),assert(arg[2]),assert(arg[3]),assert(arg[4])
local withES=es~='-'
local data=T.fixtures.fresh()
for key,file in pairs({pokemon='pokemon',moves='moves',gen2Trainers='trainers',
  gen2Tilesets='tilesets',gen2Maps='maps',gen2Scripts='scripts',audio='audio',
  type_chart='type_chart',gen2Pokedex='pokedex',gen2Icons='icons',gen2Palettes='palettes',
  items='items',gen2Marts='marts',gen2Encounters='encounters'}) do
  data[key]=assert(loadfile(cache..'/'..file..'.lua'))()
end
require('src.core.gen2.EngineFlags').bind(assert(loadfile(cache..'/constants.lua'))().engineFlagOrder)
local mods={kc}
if withES then mods[#mods+1]=es end
local r=T.sdk.loadMods(mods,{generation=2,root=root,data=data})
for id,m in pairs(r.mods) do T.eq(m.state,'loaded',id..' loads') end
T.eq(r.mods.kanto_contests and r.mods.kanto_contests.state,'loaded','kanto_contests loads')
if withES then T.eq(r.mods.expanded_species and r.mods.expanded_species.state,'loaded','expanded_species loads') end
for _,err in ipairs(r.errors or {}) do print('LOAD_ERROR',type(err)=='table' and (err.message or err.code) or err) end
local pokemon=r.data.pokemon

-- (1) the private ids are not registered by anyone.
T.check(pokemon.KC_HONCHKROW==nil,'KC_HONCHKROW is not registered')
T.check(pokemon.KC_MISMAGIUS==nil,'KC_MISMAGIUS is not registered')
T.eq(withES and type(pokemon.HONCHKROW) or 'nil',withES and 'table' or 'nil','catalog HONCHKROW present only with Expanded Species')
T.eq(withES and type(pokemon.MISMAGIUS) or 'nil',withES and 'table' or 'nil','catalog MISMAGIUS present only with Expanded Species')
local owns=r.loader.exports.kanto_contests.owns
T.check(not (owns.pokemon and #owns.pokemon>0),'Contests declares no species of its own')

-- A game the save loads into (the release test's shape).
love=require('tests.love_stub')
local game={data=r.data,save={party={},boxes={},inventory={},player={badges={},money=5000},flags={}},
  stack={items={}},options={}}
function game.stack:push(x) self.items[#self.items+1]=x end
function game.stack:pop() return table.remove(self.items) end
function game.stack:top() return self.items[#self.items] end
function game.stack:clear() self.items={} end
setmetatable(game,{__index=require('src.core.Game2')})
game.mods=r.loader
game._syncOff=true
r.loader.game=game
game:adoptSave(game.save)

local Mon=require('src.battle.gen2.Mon')
local Serializer=require('src.core.SaveSerializer')
local Runtime=require('src.mods.Runtime')
-- Build a mon as 0.37.83 saved it: a Murkrow/Misdreavus body under the
-- private id, with the things a player would notice if they were lost.
local function oldMon(id,base,nick)
  local m=Mon.new(r.data,base,40,{nickname=nick,moves={'PECK'}})
  m.species=id
  m.contestWins={COOL=2}; m.kcSheen=60; m.item='BERRY'
  m.otName='KRIS'; m.otId=4321
  m.expandedSpecies={api=1,species=id,provider='kanto_contests'}
  return m
end
local raw={
  party={oldMon('KC_HONCHKROW','MURKROW','CROW'),Mon.new(r.data,'MARILL',20,{nickname='MARI'}),
    oldMon('KC_MISMAGIUS','MISDREAVUS','WITCH')},
  boxes={[1]={oldMon('KC_MISMAGIUS','MISDREAVUS','BOXWITCH')},[3]={oldMon('KC_HONCHKROW','MURKROW','BOXCROW')}},
  dayCare={lady={mon=oldMon('KC_HONCHKROW','MURKROW','DAYCROW')}},
  mail={party={[3]={type='FLOWER_MAIL',message='KEEP ME',author='KRIS',authorId=4321,species='KC_MISMAGIUS'}}},
  pokedex={seen={KC_HONCHKROW=true,KC_MISMAGIUS=true},caught={KC_HONCHKROW=true,KC_MISMAGIUS=true}},
  inventory={},player={badges={},money=5000},flags={},modData={},
}
-- The real round trip: what is on disk, decoded.
raw=Serializer.decode(Serializer.encode(raw))
Runtime.emit('save.loading',{raw=raw})
game.save=raw; game:adoptSave(raw)
Runtime.emit('game.ready',{game=game})
Runtime.emit('save.loaded',{save=raw,game=game})

local function all(save)
  local out={}
  for _,m in ipairs(save.party or {}) do out[#out+1]=m end
  for b=1,20 do for _,m in ipairs((save.boxes or {})[b] or {}) do out[#out+1]=m end end
  local dc=save.dayCare or {}
  if dc.lady and dc.lady.mon then out[#out+1]=dc.lady.mon end
  if dc.man and dc.man.mon then out[#out+1]=dc.man.mon end
  return out
end
local function find(save,nick)
  for _,m in ipairs(all(save)) do if m.nickname==nick then return m end end
end
local function guarded(save)
  local g=save.modData and save.modData.kanto_contests and save.modData.kanto_contests.saveGuardian
  return g and g.missing or {}
end
local want={CROW='HONCHKROW',WITCH='MISMAGIUS',BOXWITCH='MISMAGIUS',BOXCROW='HONCHKROW',DAYCROW='HONCHKROW'}
if withES then
  -- (3) every old one is back, under the catalog id, everything else kept.
  for nick,id in pairs(want) do
    local m=find(raw,nick)
    T.check(m~=nil,nick..' is in the save after loading')
    if m then
      T.eq(m.species,id,nick..' is now '..id)
      T.eq(m.contestWins and m.contestWins.COOL,2,nick..' keeps its contest wins')
      T.eq(m.kcSheen,60,nick..' keeps its sheen')
      T.eq(m.item,'BERRY',nick..' keeps its held item')
      T.eq(m.level,40,nick..' keeps its level')
      T.eq(m.otId,4321,nick..' keeps its trainer')
    end
  end
  T.eq(#raw.party,3,'party keeps all three')
  T.eq(raw.party[1].nickname,'CROW','party order kept (1)')
  T.eq(raw.party[3].nickname,'WITCH','party order kept (3)')
  T.eq(raw.mail.party[3] and raw.mail.party[3].message,'KEEP ME','held mail stays with its Pokemon')
  T.eq(raw.boxes[1][1].nickname,'BOXWITCH','box 1 keeps its Pokemon')
  T.eq(raw.boxes[3][1].nickname,'BOXCROW','box 3 keeps its Pokemon')
  T.eq(#guarded(raw),0,'nothing left held aside')
  T.check(raw.pokedex.caught.HONCHKROW and raw.pokedex.caught.MISMAGIUS,'Pokedex caught flags carried to the catalog ids')
  for _,m in ipairs(all(raw)) do
    T.check(m.species~='KC_HONCHKROW' and m.species~='KC_MISMAGIUS','no private id left: '..tostring(m.nickname))
  end
  -- And it survives the next save and load.
  local again=Serializer.decode(Serializer.encode(raw))
  Runtime.emit('save.loading',{raw=again})
  T.eq(find(again,'WITCH') and find(again,'WITCH').species,'MISMAGIUS','a second load leaves it as MISMAGIUS')
  T.eq(#again.party,3,'a second load keeps the party')
else
  -- Without the catalog species the old ones are kept safely aside, whole.
  T.eq(#raw.party,1,'only the MARILL stays in the party')
  T.eq(#guarded(raw),5,'all five old ones are held aside')
  for _,e in ipairs(guarded(raw)) do
    T.check(e.mon and want[e.mon.nickname]~=nil,'held aside whole: '..tostring(e.mon and e.mon.nickname))
  end
end

-- (2) the Dusk Stone.
local Items=require('src.core.gen2.ItemEffects')
local Evolution=require('src.core.gen2.Evolution')
local dusk=r.loader.exports.kanto_contests.duskChallenge
for base,target in pairs({MURKROW='HONCHKROW',MISDREAVUS='MISMAGIUS'}) do
  local mon=Mon.new(r.data,base,30,{moves={'TACKLE'},nickname='PARTNER'})
  mon.contestWins={COOL=3}
  local result=Items.useOnMon(dusk.item,mon,r.data)
  if withES then
    T.check(result.used,'Dusk Stone works on '..base)
    T.eq(result.evolution and result.evolution.into,target,base..' evolves into the catalog '..target)
    local evolved=Evolution.apply(r.data,mon,result.evolution)
    T.eq(evolved.species,target,'evolution produces '..target)
    T.eq(evolved.contestWins.COOL,3,'contest wins survive the evolution')
  else
    T.check(not result.used,'without the catalog species the stone does nothing on '..base)
  end
end
T.finish('catalog species save move ('..(withES and 'with Expanded Species' or 'Contests alone')..')')
