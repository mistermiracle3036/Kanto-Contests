-- 0.37.81: the Contest Everywhere fold under the engine's real mod
-- loader (tests.modkit T.sdk.loadMods, as tests/release_behavior_test.lua).
-- 1. kanto_contests alone on Gen 2: the layer loads, its screen is registered
--    under the new id and its owns are merged into kanto_contests'.
-- 2. kanto_contests next to the old contest_everywhere: both load, no
--    duplicate-screen error (src/mods/Registry.lua:99-108).
-- Run from engine/ with both mods as sibling folders under one root:
--   luajit <kc>/tests/everywhere/fold_loader_test.lua <root>/<kc folder> <crystal cache> <ce folder name>
package.path='./?.lua;./?/init.lua;'..package.path
local T=require('tests.modkit')
require('src.core.GameVersion').current='crystal'
local modDir=assert(arg[1]):gsub('\\','/')
local root,folder=modDir:match('^(.*)/([^/]+)$')
local cache=assert(arg[2])
local ceFolder=assert(arg[3])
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
local function has(list,v) for _,x in ipairs(list or {}) do if x==v then return true end end return false end

do
  local r=T.sdk.loadMods({folder},{generation=2,root=root,data=data()})
  T.eq(r.mods.kanto_contests and r.mods.kanto_contests.state,'loaded','kanto_contests loads alone')
  T.check(#(r.errors or {})==0,'no load errors alone')
  local x=r.loader.exports.kanto_contests
  T.check(type(x.contest_everywhere)=='table' and type(x.contest_everywhere.runMiniAppeal)=='function',
    'Contest Everywhere layer loaded inside kanto_contests')
  T.check(has(x.owns.runtimeObjects,'CE_KIMONO_ELDER') and has(x.owns.runtimeObjects,'CE_CH9_STREAMER'),'runtime NPCs owned')
  T.check(has(x.owns.monFields,'contestWins') and has(x.owns.monFields,'harmonyDancer'),'monFields merged, contestWins kept')
  T.check(has(x.owns.maps,'KC_CONTEST_HALL'),'kanto_contests owns kept')
  T.check(r.loader.content.screens:get('KantoContestsMiniAppeal')~=nil,'screen KantoContestsMiniAppeal registered')
  T.check(r.loader.content.screens:get('ContestEverywhereMiniAppeal')==nil,'old screen id not taken')
  T.eq(x.version,'0.37.81','kanto_contests version export not overwritten')
end

do
  local r=T.sdk.loadMods({folder,ceFolder},{generation=2,root=root,data=data()})
  for _,err in ipairs(r.errors or {}) do print('ERROR',type(err)=='table' and (err.message or err.code or tostring(err)) or err) end
  T.eq(r.mods.kanto_contests and r.mods.kanto_contests.state,'loaded','kanto_contests loads beside the old mod')
  T.eq(r.mods.contest_everywhere and r.mods.contest_everywhere.state,'loaded','old contest_everywhere still loads beside it')
  T.check(#(r.errors or {})==0,'no load errors with both installed')
  T.check(r.loader.content.screens:get('ContestEverywhereMiniAppeal')~=nil
    and r.loader.content.screens:get('KantoContestsMiniAppeal')~=nil,'both screens registered, no collision')
end

T.finish('Contest Everywhere fold under the real loader')
