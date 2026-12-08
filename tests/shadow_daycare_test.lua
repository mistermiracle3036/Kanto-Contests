-- From engine/: luajit <this> <mod dir> <Crystal generated data> <phase> <scratch dir>
-- Run deposit, withdraw, reopen in separate processes; mirror is independent.
-- Dependencies are sibling folders Pokemon-Snag, Trainer-Journey, Shadow-Pokemon.
package.path='./?.lua;./?/init.lua;'..package.path
local T=require('tests.modkit')
love=require('tests.love_stub')
require('src.core.Version').engine='0.4.9'
require('src.core.GameVersion').set('crystal')
local modDir=assert(arg[1]):gsub('\\','/')
local root,folder=modDir:match('^(.*)/([^/]+)$')
local cache,phase,scratch=assert(arg[2]),assert(arg[3]),assert(arg[4])
local data=T.fixtures.fresh()
for key,file in pairs({pokemon='pokemon',moves='moves',items='items',gen2Trainers='trainers',
    gen2Maps='maps',gen2Tilesets='tilesets',audio='audio',type_chart='type_chart'}) do
  data[key]=assert(loadfile(cache..'/'..file..'.lua'))()
end
data.cries=data.audio.cries or data.cries
local R=require('src.mods.Runtime')
local B=require('src.core.gen2.Breeding')
local Mon=require('src.battle.gen2.Mon')
local Save=require('src.core.gen2.Save')
local Game=require('src.core.Game2')
local mods={}
if phase~='mirror' then mods[#mods+1]=folder end
if phase~='withdraw' then
  for _,m in ipairs({'Pokemon-Snag','Trainer-Journey','Shadow-Pokemon'}) do mods[#mods+1]=m end
end
local r=T.sdk.loadMods(mods,{root=root,generation=2,data=data})
for _,folderName in ipairs(mods) do
  local loaded=false
  for _,m in pairs(r.mods) do
    if m.path=='mods/'..folderName and m.state=='loaded' then loaded=true end
  end
  assert(loaded,folderName..' did not load: '..table.concat(r.errors,' / '))
end
assert(#r.errors==0,table.concat(r.errors,' / '))
local shadow=r.loader.exports.shadow_pokemon
assert((phase=='withdraw')==(shadow==nil),'wrong Shadow installation state')
local game={data=data,mods=r.loader}
r.loader.game=game
local function adopt(save)
  R.emit('save.loading',{raw=save})
  game.save=save
  Game.adoptSave(game,save)
end
local function writeSlot(name)
  R.emit('save.writing',{save=game.save})
  assert(Save.save(game.save))
  local verified,_,err,report=Save.load('crystal',data)
  assert(verified and Save.emptyReport(report),err or 'quarantined data')
  local bytes=assert(love.filesystem.read(Save.filenames('crystal')))
  local f=assert(io.open(scratch..'/kc2241-'..name..'.lua','wb'))
  assert(f:write(bytes))
  assert(f:close())
end
local function readSlot(name)
  local f=assert(io.open(scratch..'/kc2241-'..name..'.lua','rb'))
  local bytes=f:read('*a')
  f:close()
  assert(love.filesystem.write(Save.filenames('crystal'),bytes))
  local loaded,_,err,report=Save.load('crystal',data)
  assert(loaded and Save.emptyReport(report),err or 'quarantined data on reload')
  adopt(loaded)
end
local function ids(moves)
  local list={}
  for _,m in ipairs(moves or {}) do list[#list+1]=m.id end
  return table.concat(list,',')
end
local function deposit()
  local mon=assert(Mon.new(data,'MARILL',4,{nickname='BUD',moves={{id='TACKLE',pp=35},{id='GROWL',pp=40}}}))
  local pal=assert(Mon.new(data,'PIDGEY',10,{nickname='PAL'}))
  adopt({player={name='KRIS',money=1000},party={mon,pal},boxes={},flags={}})
  assert(shadow.markShadow(mon,{moves={'SHADOW_BLITZ'}}))
  assert(mon.shadowMovesShown==0 and ids(mon.moves)=='SHADOW_BLITZ')
  assert(ids(mon.shadowRealMoves)=='TACKLE,GROWL')
  assert(B.deposit(data,game.save,'man',1))
  return B.side(game.save,'man').mon
end
local function purify(mon)
  mon.heartGauge=0
  assert(shadow.purify(mon))
  return ids(mon.moves)
end
if phase=='deposit' then
  deposit()
  writeSlot('deposit')
elseif phase=='withdraw' then
  readSlot('deposit')
  local s=game.save
  assert(B.side(s,'man').mon.shadowMovesShown==0 and #s.party==1)
  local ok,mon,price=B.withdraw(data,s,'man')
  assert(ok and price==100 and s.player.money==900 and mon.level==4)
  assert(s.party[2]==mon and B.side(s,'man').mon==nil)
  writeSlot('withdraw')
elseif phase=='reopen' then
  readSlot('withdraw')
  local s=game.save
  local mon=s.party[2]
  assert(#s.party==2 and s.player.money==900 and mon.nickname=='BUD' and mon.shadow)
  local got=purify(mon)
  assert(got=='TACKLE,GROWL','after re-enable and purify expected TACKLE,GROWL; got ['..got..']')
  writeSlot('purified')
  readSlot('purified')
  assert(game.save.party[2].purified and ids(game.save.party[2].moves)==got)
elseif phase=='mirror' then
  -- Put the unmodified Shadow withdrawal inside the Kanto helper.
  assert(assert(loadfile(modDir..'/lib/daycare_keep_fields.lua'))().install())
  local stored=deposit()
  local target
  for _,row in ipairs(data.pokemon.MARILL.levelMoves) do
    if row.level>4 then target=row; break end
  end
  assert(target)
  stored.experience=Mon.experienceForLevel(Mon.growthFor(data,data.pokemon.MARILL.growthRate),target.level)
  local ok,mon=B.withdraw(data,game.save,'man')
  assert(ok and mon.level==target.level)
  local real,public=ids(mon.shadowRealMoves),ids(mon.shadowPurifiedMoves)
  assert(real:find(target.move,1,true),'did not learn '..target.move)
  writeSlot('learned')
  readSlot('learned')
  local restored=purify(game.save.party[2])
  assert(public==real and real==restored,'public ['..public..'], internal ['..real..'], purified ['..restored..']')
else
  error('unknown test phase '..phase)
end
print('Shadow Day Care '..phase..' PASS')
