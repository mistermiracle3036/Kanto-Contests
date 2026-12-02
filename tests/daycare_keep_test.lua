-- From engine/: luajit <this> <mod dir> <Crystal generated-data>
-- A Day-Care withdrawal through the REAL engine Breeding.deposit/withdraw (v0.4.8) with this mod's copy of the
-- shared helper lib/daycare_keep_fields.lua (1433). Fails on rev 1 (64e264f2):
-- stat exp and a hidden ability came back fresh, and a second copy dropped a wrap installed between them.
package.path='./?.lua;./?/init.lua;'..package.path
local T=require('tests.modkit')
require('src.core.GameVersion').current='crystal'
local modDir,cache=assert(arg[1]):gsub('\\','/'),assert(arg[2])
local HELPER=modDir..'/lib/daycare_keep_fields.lua'
local data=T.fixtures.fresh()
data.pokemon=assert(loadfile(cache..'/pokemon.lua'))()
data.moves=assert(loadfile(cache..'/moves.lua'))()
data.items=assert(loadfile(cache..'/items.lua'))()
local Mon=require('src.battle.gen2.Mon')
local Breeding=require('src.core.gen2.Breeding')
local ENGINE=Breeding.withdraw

local function reset()
  Breeding.withdraw=ENGINE
  Breeding._keepFieldsState=nil
  Breeding._keepFieldsOriginals=nil
end
local function copy() return assert(loadfile(HELPER))() end   -- each mod's copy is its own module table

local function newSave()
  local a=Mon.new(data,'MARILL',20,{nickname='STAR'})
  local b=Mon.new(data,'PIDGEY',20,{nickname='PAL'})
  a.statExp={hp=20000,attack=20000,defense=20000,speed=20000,special=20000}
  a.ability='HIDDEN_SLOT'
  a.contestWins={COOL=2}
  a.contestRanks={COOL={NORMAL=true,SUPER=true}}
  a.status='PSN'
  return {party={a,b},boxes={},inventory={},player={money=5000},flags={}},a
end
local function cycle(label)
  local save,before=newSave()
  local plain=Mon.stats(data.pokemon.MARILL.baseStats,before.dvs,before.level,nil)
  T.check(Breeding.deposit(data,save,'man',1),label..': deposit accepted')
  local ok,mon=Breeding.withdraw(data,save,'man')
  T.check(ok==true and type(mon)=='table',label..': withdraw accepted')
  return mon or {},plain
end

-- (1) one copy; a Modern-Battles-like Mon.new stamps a fresh ordinary ability on the rebuild
reset()
local newMon=Mon.new
Mon.new=function(...) local m=newMon(...); if m then m.ability='ORDINARY_SLOT' end; return m end
assert(copy().install())
local mon,plain=cycle('one copy')
Mon.new=newMon
T.eq(mon.statExp and mon.statExp.attack,20000,'trained stat exp survives the withdrawal')
T.eq(mon.ability,'HIDDEN_SLOT','the deposited ability survives a fresh roll')
T.check(type(mon.stats)=='table' and mon.stats.attack>plain.attack,'stats are recomputed with the kept stat exp')
T.eq(mon.hp,mon.maxHp,'HP is full')
T.eq(mon.status,nil,'status is healed')
T.eq(mon.contestWins and mon.contestWins.COOL,2,'contest wins survive')
T.check(mon.contestRanks and mon.contestRanks.COOL and mon.contestRanks.COOL.SUPER,'contest ranks survive')

-- (2) the review's load order: our copy, then another mod's wrap, then a second copy (JQP's)
reset()
assert(copy().install())
local between=0
local inner=Breeding.withdraw
Breeding.withdraw=function(...) between=between+1; return inner(...) end
assert(copy().install())
cycle('three layers')
T.eq(between,1,'a second copy keeps the wrap installed between the two copies')

reset()
T.finish('Day-Care keeps fields (real engine)')
