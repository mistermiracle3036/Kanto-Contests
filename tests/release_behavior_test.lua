package.path='./?.lua;./?/init.lua;'..package.path
local T=require('tests.modkit')
require('src.core.Version').engine='0.4.9'
require('src.core.GameVersion').current=arg[3] or 'crystal'
local modDir=assert(arg[1]):gsub('\\','/')
local root,folder=modDir:match('^(.*)/([^/]+)$')
assert(root and folder,'pass absolute mod directory')
local cache=assert(arg[2])
local data=T.fixtures.fresh()
data.pokemon=assert(loadfile(cache..'/pokemon.lua'))()
data.moves=assert(loadfile(cache..'/moves.lua'))()
data.gen2Trainers=assert(loadfile(cache..'/trainers.lua'))()
data.gen2Tilesets=assert(loadfile(cache..'/tilesets.lua'))()
data.gen2Maps=assert(loadfile(cache..'/maps.lua'))()
-- engine v0.4.8 ItemEffects.useOnMon reads ROM text for an egg (_ItemCantUseOnEggText);
-- the fixture's text table lacks it, so fill in the cache's own lines as the game has them
data.text=require('tests.fixture_data.gen2_rom_text_s7_c').text(data.text,arg[3] or 'crystal')
for k,v in pairs(assert(loadfile(cache..'/rom_text.lua'))()) do if data.text[k]==nil then data.text[k]=v end end
data.gen2Scripts=assert(loadfile(cache..'/scripts.lua'))()
data.audio=assert(loadfile(cache..'/audio.lua'))()
data.type_chart=assert(loadfile(cache..'/type_chart.lua'))()
data.gen2Pokedex=assert(loadfile(cache..'/pokedex.lua'))()
data.gen2Icons=assert(loadfile(cache..'/icons.lua'))()
data.gen2Palettes=assert(loadfile(cache..'/palettes.lua'))()
require('src.core.gen2.EngineFlags').bind(assert(loadfile(cache..'/constants.lua'))().engineFlagOrder)
local SaveData=require('src.core.SaveData')
local originalOptions=SaveData.loadOptions
if arg[4]=='off' then
  SaveData.loadOptions=function(...)
    local o=originalOptions(...)
    o.modOptions=o.modOptions or {};o.modOptions.kanto_contests={expanded_species=false}
    return o
  end
end
-- Fourth argument 'providers' exercises Gold Dev Kit WARP and Pokeball Seals from sibling folders.
local companions=arg[4]=='providers'
local mods={folder}
if companions then
  mods[#mods+1]='Gold-Dev-Kit'
  mods[#mods+1]='Pokeball-Seals'
end
local r=T.sdk.loadMods(mods,{generation=2,root=root,data=data})
SaveData.loadOptions=originalOptions
for id,m in pairs(r.mods) do print(id,m.state); T.eq(m.state,'loaded',id..' loads') end
for _,err in ipairs(r.errors or {}) do print('ERROR',type(err)=='table' and (err.message or err.code or tostring(err)) or err) end
T.check(#(r.errors or {})==0,'all dependencies load without errors')
local x=r.loader.exports.kanto_contests
T.eq(x and x.questHooks,2,'updated quest hook version')
T.check(type(x and x.bestRank)=='function','best-rank export')
-- REQUESTS 1731: Contest Everywhere's read-only move profile exports
do
  local p=x.getMoveProfile('bonemerang')
  T.eq(p.category,'tough','move profile category');T.eq(p.appeal,4,'move profile appeal');T.eq(p.jam,0,'move profile jam')
  T.eq(p.source,'kanto_contests','move profile source')
  local from=false;for _,m in ipairs(p.combosFrom) do if m=='BONE_CLUB' then from=true end end
  T.check(from,'BONE_CLUB combos into BONEMERANG')
  T.eq(x.getMoveProfile('EXPLOSION').appeal,6,'8-heart appeal clamps to 6')
  T.eq(x.getMoveProfile('NOT_A_MOVE').source,'kanto_contests_fallback','unknown move falls back')
  local ok,bonus=x.isCombo('bone_club','BONEMERANG');T.eq(ok,true,'isCombo starter->after');T.eq(bonus,2,'combo bonus')
  T.eq((x.isCombo('TACKLE','BONEMERANG')),false,'no combo without a starter');T.eq((x.isCombo(nil,'BONEMERANG')),false,'nil is no combo')
end

local game={data=r.data,save={party={},boxes={},inventory={},player={badges={},money=5000},flags={}},
  stack={items={}},options={}}
function game.stack:push(x) self.items[#self.items+1]=x end
function game.stack:pop() return table.remove(self.items) end
function game.stack:top() return self.items[#self.items] end
-- Save.save and Save.load share the engine test stub's in-memory slot.
love=require('tests.love_stub')
local Save=require('src.core.gen2.Save')
setmetatable(game,{__index=require('src.core.Game2')})
game.mods=r.loader
game._syncOff=true
game:adoptSave(game.save)
function game.stack:clear() self.items={} end
function game:applyOptions() end
local w={game=game,npcs={},player={cellX=4,cellY=7},maps=data.gen2Maps,sprites={}}
local dialoguePages=0
function w:busy() return false end
function w:showText(text,done)
  self.lastText=text
  for page in (text..'\f'):gmatch('(.-)\f') do
    dialoguePages=dialoguePages+1
    local n=0
    for line in (page..'\n'):gmatch('(.-)\n') do
      n=n+1; assert(#line<=18,'overlong dialogue: '..line)
    end
    assert(n<=2,'too many dialogue rows')
  end
  if done then self.pendingText=done end
end
function w:npcAt(x,y)
  for _,n in ipairs(self.npcs) do if n.cellX==x and n.cellY==y then return n end end
end
function w:rebuildPeople()
  self.npcs={}
  for _,obj in ipairs(self.map.def.objects or {}) do
    self.npcs[#self.npcs+1]={def=obj,cellX=obj.x,cellY=obj.y}
  end
end
w.addRuntimeObject=require('src.world.gen2.World').addRuntimeObject
w.removeRuntimeObject=require('src.world.gen2.World').removeRuntimeObject
function w:cancelMapNameSign() end
function w.player:stopForEvent() end
function w:restoreBlocks() end
function w:restoreObjectSpawns() end
function game:startWorld()
  self.world=w
  local pos=self.save.position
  w.pendingText=nil
  w:warpToMapId(pos.map,pos.x,pos.y,pos.facing)
end
game.world=w
r.loader.game=game
require('src.mods.Runtime').emit('game.ready',{game=game})
local Runtime=require('src.mods.Runtime')
local OW=require('src.world.OverworldController')
local Map=require('src.world.gen2.Map')

local textLog={}
function w:showText(text,done)
  textLog[#textLog+1]=text
  self.pendingText=done
  if text:find('A little gift',1,true) then
    local partner
    for _,npc in ipairs(self.npcs) do if npc.def.kcFantinaReward then partner=npc;break end end
    T.check(partner~=nil,'Fantina present when gift conversation opens')
    if partner then
      local dx,dy=partner.cellX-self.player.cellX,partner.cellY-self.player.cellY
      local expected=dx>0 and 'right' or dx<0 and 'left' or dy>0 and 'down' or 'up'
      T.eq(self.player.facing,expected,'player faces Fantina before gift dialogue')
    end
  end
end
function w:warpToMapId(id,x,y,facing)
  local def=assert(data.gen2Maps[id])
  self.map=Map.new(def,data.gen2Tilesets[def.tileset])
  self.player.cellX,self.player.cellY,self.player.facing=x,y,facing
  self:rebuildPeople()
  Runtime.emit('map.entered',{mapId=id})
  return true
end
local pressed
game.input={
  wasPressed=function(_,key) return key==pressed end,
  isDown=function(_,key) return key==pressed end,
}
w.acceptsMenuInput=require('src.world.gen2.World').acceptsMenuInput
local function chooseStart(id,waitFrame)
  game:openStartMenu()
  local menu=game.stack:top()
  if waitFrame then Runtime.call('core.update',function() end,game,1/60) end
  for i,item in ipairs(menu.items) do
    if item.value==id or item.label==id then
      menu:choose(item.value,i)
      return
    end
  end
  error('missing START row '..id)
end
local selectedCategory=1
function w:openScriptMenu(header,style,done) self.categoryMenu=header; done(selectedCategory) end
local selectedSlot=1
function w:selectPartyMon(prompt,done) done(selectedSlot,game.save.party[selectedSlot]) end
function w:beginMovement(id,path,done) if done then done() end end
function w:turnObject(id,facing)
  if id==0 then self.player.facing=facing end
end
function w:showPokePic() end
function w:playCry() end
function w:playMapMusic() end
function w:pushBattleTransition(a,b,done) done(); return true end
local onIdleFrame
local function tick()
  if w.pendingText then local done=w.pendingText; w.pendingText=nil; done() end
  Runtime.call('core.update',function()
    if onIdleFrame and w:acceptsMenuInput() and not game.stack:top() then
      local action=onIdleFrame
      onIdleFrame=nil
      action()
    end
  end,game,1/60)
end
local function until_(pred,label)
  for i=1,2500 do if pred() then return true end; tick() end
  T.check(false,label..' timed out'); return false
end
local Mon=require('src.battle.gen2.Mon')
local Evolution=require('src.core.gen2.Evolution')
local Items=require('src.core.gen2.ItemEffects')
local Serializer=require('src.core.SaveSerializer')
local dusk=x.duskChallenge
T.check(dusk~=nil,'standalone Dusk challenge loads')
T.eq(dusk.sprite,'SPRITE_KC_FANTINA','Fantina uses her commissioned sprite')
local fantinaSprite=data.gen2Sprites[dusk.sprite]
T.check(fantinaSprite and fantinaSprite.trueColor,'Fantina retains Indigo source colors')
T.eq(fantinaSprite.paletteId,4,'Fantina uses Indigo fallback palette')
-- 0.37.84: no species of our own; the stone evolves into the shared
-- catalog's HONCHKROW and MISMAGIUS when they are registered (Expanded
-- Species; tests/catalog_species_save_test.lua loads the real one). Here a
-- stand-in record is put in place for the evolution path, then removed.
T.check(data.pokemon.KC_HONCHKROW==nil and data.pokemon.KC_MISMAGIUS==nil,'no private species registered')
for base in pairs({MURKROW=true,MISDREAVUS=true}) do
  local mon=Mon.new(data,base,30,{moves={'TACKLE'}})
  T.check(not Items.useOnMon(dusk.item,mon,data).used,'without the catalog species the stone does nothing on '..base)
end
local function standIn(id,base)
  local row={}
  for k,v in pairs(data.pokemon[base]) do row[k]=v end
  row.id,row.name,row.evolutions=id,id,{}
  data.pokemon[id]=row
end
standIn('HONCHKROW','MURKROW'); standIn('MISMAGIUS','MISDREAVUS')
for base,target in pairs({MURKROW='HONCHKROW',MISDREAVUS='MISMAGIUS'}) do
  local mon=Mon.new(data,base,30,{moves={'TACKLE'},nickname='PARTNER'})
  mon.contestWins={COOL=3}; mon.contestRanks={COOL={HYPER=true}}
  mon.contest={cool=100};mon.kcSheen=80;mon.item='BERRY'
  local result=Items.useOnMon(dusk.item,mon,data)
  T.check(result.used,'Dusk Stone accepts '..base)
  T.eq(result.evolution.into,target,'correct evolution target for '..base)
  local evolved=Evolution.apply(data,mon,result.evolution)
  T.eq(evolved.species,target,'native evolution produces '..target)
  T.eq(evolved.nickname,'PARTNER','nickname retained')
  T.eq(evolved.contestWins.COOL,3,'contest wins survive evolution')
  T.eq(evolved.kcSheen,80,'sheen survives evolution')
  T.eq(evolved.item,'BERRY','held item survives stone evolution')
  local saved=Serializer.decode(Serializer.encode({party={evolved}}))
  T.eq(saved.party[1].species,target,'evolution serializes')
  mon.item='EVERSTONE'
  T.check(not Items.useOnMon(dusk.item,mon,data).used,'Everstone prevents consumption')
end
T.check(not Items.useOnMon(dusk.item,{species='PIKACHU'},data).used,'wrong species does not consume stone')
T.check(not Items.useOnMon(dusk.item,{species='MURKROW',isEgg=true},data).used,'egg does not consume stone')

local function freshParty()
  local party={}
  for i=1,6 do party[i]=Mon.new(data,'MARILL',30,{moves={'TACKLE','WATER_GUN'},nickname='MON'..i}) end
  party[3].contest={cool=100};party[3].kcSheen=100
  game.save.party=party;game.save.kcPartyStash=nil;game.save.kcPartySlot=nil
  party[3].item='FLOWER_MAIL'
  game.save.mail={party={[3]={type='FLOWER_MAIL',message='MY LETTER',author='KRIS',
    authorId=4321,species='MARILL'}}}
  return party
end
local function enter(hall,category,slot)
  selectedSlot,selectedCategory=slot or 3,category or 1
  game.stack.items={};w.pendingText=nil;textLog={}
  w:warpToMapId(hall,4,7,'up')
  if hall=='KC_BLACKTHORN_CONTEST_HALL' and dusk.needed('MASTER') and not game.save.kcCastPlan then
    local found=false
    for _,npc in ipairs(w.npcs) do
      if npc.def.kcFantina then found=npc.def.sprite=='SPRITE_KC_FANTINA' end
    end
    T.check(found,'MASTER lobby shows commissioned Fantina')
  end
  for _,npc in ipairs(w.npcs) do if npc.def.kcHallJudge then OW.talkTo(w,npc);break end end
end
local halls={
  {'KC_JOHTO_CONTEST_HALL','KC_JOHTO_CONTEST_STAGE','NORMAL'},
  {'KC_ECRUTEAK_CONTEST_HALL','KC_ECRUTEAK_CONTEST_STAGE','SUPER'},
  {'KC_CIANWOOD_CONTEST_HALL','KC_CIANWOOD_CONTEST_STAGE','HYPER'},
  {'KC_BLACKTHORN_CONTEST_HALL','KC_BLACKTHORN_CONTEST_STAGE','MASTER'},
}
local party=freshParty()
local castLines=assert(loadfile(modDir..'/cast_lines.lua'))()
local function checkCastContext(context,label)
  local pendingText=w.pendingText
  local checked=0
  for _,npc in ipairs(w.npcs) do
    local def=npc.def
    if def.kcCoordinator and not def.kcFantina then
      local allowed={}
      local base=tostring(def.sprite):match('^SPRITE_(.+)$')
      for _,source in ipairs({castLines.characters[def.sprite] or {},
          castLines.classes[base] or {},castLines.pools}) do
        for _,line in ipairs(source[context] or {}) do allowed[line]=true end
        if context=='won' or context=='lost' then
          -- Cast classes without result-specific writing use their existing fallback.
          for _,line in ipairs(source.stage or {}) do allowed[line]=true end
          for _,line in ipairs(source.queue or {}) do allowed[line]=true end
        end
      end
      OW.talkTo(w,npc)
      T.check(allowed[textLog[#textLog]],label..': '..def.name..' uses '..context..' dialogue')
      checked=checked+1
    end
  end
  T.check(checked>0,label..' checked actual coordinators')
  w.pendingText=pendingText
end
for _,h in ipairs(halls) do
  enter(h[1])
  until_(function() local top=game.stack:top();return top and top.E end,'judging '..h[3])
  local screen=game.stack:top()
  T.eq(screen.rank,h[3],'hall selects '..h[3])
  T.eq(screen.s.c[1].mon.nickname,'MON3','selected third party member performs')
  if h[3]=='MASTER' then
    T.eq(screen.s.c[4].name,'FANTINA','Fantina guaranteed in first MASTER')
    local found=false
    for _,npc in ipairs(w.npcs) do
      if npc.def.name=='KC_COORD_3' then found=npc.def.sprite=='SPRITE_KC_FANTINA' end
    end
    T.check(found,'MASTER stage shows commissioned Fantina')
    -- A loss is followed by a different category's MASTER attempt.
    screen.onDone(4,{{who=1,total=10}})
    checkCastContext('lost','finished MASTER stage')
    until_(function() return w.map.id==h[1] end,'loss returns to lobby')
    checkCastContext('queue','next MASTER queue after loss')
    T.check(not game.save.kcFantinaChallenge.won,'loss keeps Fantina challenge active')
    party[3].contestWins.BEAUTY=3
    enter(h[1],2)
    until_(function() local top=game.stack:top();return top and top.E end,'retry judging')
    screen=game.stack:top()
    T.eq(screen.s.c[4].name,'FANTINA','Fantina returns after loss across categories')
    T.eq(screen.kind,'BEAUTY','retry uses different category')
  end
  screen.onDone(1,{{who=1,total=200},{who=2,total=100},{who=3,total=80},{who=4,total=60}})
  checkCastContext('won','finished '..h[3]..' stage')
  until_(function() return w.map.id==h[1] end,'result returns to lobby')
  checkCastContext('queue','next '..h[3]..' queue after win')
  -- 0.37.70: the first MASTER win grants Pokeball Seals' STAR SEAL, announced once
  local sealPages=0
  for _,t in ipairs(textLog) do if tostring(t):find('STAR SEAL!',1,true) then sealPages=sealPages+1 end end
  local grant=game.save.sealGrants and game.save.sealGrants['kanto_contests:master_win']
  if h[3]=='MASTER' then
    T.eq(grant,'STAR','first MASTER win writes the STAR SEAL grant, Seals or not')
    T.eq(sealPages,companions and 1 or 0,'first MASTER closing respects Seals availability')
  else
    T.eq(grant,nil,h[3]..' win grants no seal')
    T.eq(sealPages,0,h[3]..' win does not announce a seal')
  end
  T.eq(#game.save.party,6,'full party restored after '..h[3])
  T.eq(game.save.party[3].nickname,'MON3','party order restored')
  T.eq(game.save.mail.party[3].message,'MY LETTER','party mail restored')
end
T.check(game.save.kcFantinaChallenge.won,'first MASTER win recorded once across categories')
until_(function() return game.save.kcFantinaChallenge.given end,'Fantina approach and gift')
T.eq(game.save.inventory[dusk.item],1,'approach grants one stone')
for _=1,12 do tick() end
T.check(not dusk.needed('MASTER'),'later MASTER contests do not force Fantina')
do -- 0.37.73: the stage intro waits while another screen is on game.stack
  -- (another mod's card, or a START menu opened on the frame the world went idle)
  local realWarp=w.warpToMapId
  w.warpToMapId=function(self,id,x,y,f)
    local ok=realWarp(self,id,x,y,f)
    if id=='KC_JOHTO_CONTEST_STAGE' then
      onIdleFrame=function() chooseStart('save') end
    end
    return ok
  end
  enter('KC_JOHTO_CONTEST_HALL')
  until_(function() return w.map.id=='KC_JOHTO_CONTEST_STAGE' end,'1339: stage reached')
  w.warpToMapId=realWarp
  for _=1,30 do tick() end
  local early=false
  for _,t in ipairs(textLog) do if tostring(t):find('Welcome, everyone!',1,true) then early=true end end
  T.check(not early,'stage intro does not start under another screen')
  local menu=game.stack:top()
  assert(menu.screenId=='Gen2SaveMenu','START must open the engine save menu')
  pressed='a'
  for _=1,1800 do
    if game.stack:top()~=menu then break end
    Runtime.call('core.update',function()
      require('src.core.StateStack').update(game.stack,1/60)
    end,game,1/60)
  end
  pressed=nil
  assert(menu.saved and game.stack:top()~=menu,'START save completed')
  local disk=assert(Save.load(nil,data))
  T.check(disk.kcContestInterrupted and #disk.party==6,'START slot can recover all six')
  T.check(not game.save.kcContestInterrupted and game.save.kcPartyStash,
    'live party reparked after START save')
  for _,line in ipairs(textLog) do
    assert(not line:find('Contest cancelled',1,true),'START save cancelled the live contest')
  end
  until_(function() local top=game.stack:top();return top and top.E end,'1339: judging once the screen closes')
  local s=game.stack:top()
  if s and s.onDone then s.onDone(4,{{who=1,total=10}}) end
  until_(function() return w.map.id=='KC_JOHTO_CONTEST_HALL' end,'1339: back to the lobby')
end
do -- 0.37.75: a save written under the judging screen (the phone's hotbar SAVE = F1,
  -- Game2:hotkey -> writeSave, allowed while World:busy is false) never holds the parked party
  enter('KC_JOHTO_CONTEST_HALL')
  until_(function() local top=game.stack:top();return top and top.E end,'1354: judging')
  T.check(game.save.kcPartyStash~=nil and #game.save.party==1,'1354: party is parked under judging')
  local entrant=game.save.party[1]
  assert(game:hotkey('f1'))
  local written,_,err,report=Save.load(nil,data)
  assert(written,err)
  T.eq(#report.lostMail,0,'F1 slot passed engine mail validation')
  T.eq(#written.party,6,'1354: the written save holds the whole team')
  T.check(not written.kcPartyStash,'1354: the written save holds no parked party')
  T.eq(written.party[3].nickname,'MON3','1354: the entrant is back in its own slot')
  T.eq(written.mail.party[3] and written.mail.party[3].message,'MY LETTER','1354: the written save keeps the mail in its slot')
  T.check(written.kcContestInterrupted,'1354: the written save cancels the contest on load')
  tick()
  T.check(game.save.kcPartyStash~=nil and #game.save.party==1 and game.save.party[1]==entrant,
    '1354: the live contest parks the team again on the next update')
  T.check(not game.save.kcContestInterrupted,'1354: the live contest is not cancelled')
  local s=game.stack:top()
  T.check(s and s.E,'1354: the judging screen is still up')
  -- CONTINUE discards the live judging screen before it can finish the contest.
  game:continueGame(written)
  assert(game.save==written and w.map.id==halls[1][2],'CONTINUE adopts the judging slot on stage')
  until_(function() return w.map.id==halls[1][1] end,'F1 CONTINUE cancels to the original lobby')
  for i=1,6 do T.eq(game.save.party[i].nickname,'MON'..i,'CONTINUE party order '..i) end
  T.eq(game.save.party[3].item,'FLOWER_MAIL','CONTINUE retains held stationery')
  T.same(game.save.mail.party[3],{type='FLOWER_MAIL',message='MY LETTER',author='KRIS',
    authorId=4321,species='MARILL'},'letter after CONTINUE')
  local cancellations=0
  for _,line in ipairs(textLog) do
    if line:find('Contest cancelled',1,true) then cancellations=cancellations+1 end
  end
  T.eq(cancellations,1,'F1 CONTINUE shows one cancellation')
  -- Repeat from the same bytes and leave while recovery waits behind START.
  game:continueGame(assert(Save.load(nil,data)))
  textLog={}
  local destination='AZALEA_MART'
  if companions then
    chooseStart('WARP',true)
    local function pick(label)
      for _=1,80 do
        local page=game.stack:top()
        assert(page and page.screenId=='GoldDevKitPick','WARP picker missing')
        for i,name in ipairs(page.items) do
          if name==label then page.onChoose(i); return end
        end
        assert(page.items[#page.items]:match('^NEXT'),'missing WARP option '..label)
        page.onChoose(#page.items)
      end
      error('WARP picker did not reach '..label)
    end
    pick('AZALEA')
    pick('MART')
  else
    w:warpToMapId(destination,3,7,'down')
  end
  assert(w.map.id==destination,'warp did not land')
  for _=1,5 do tick() end
  T.eq(w.map.id,destination,'deferred cancellation respects an intervening warp')
  for _,line in ipairs(textLog) do
    T.check(not line:find('Contest cancelled',1,true),'no cancellation at warp destination')
  end
  T.eq(#game.save.party,6,'whole party after leaving the interrupted stage')
  -- A listener may also warp after the box opened but before its callback.
  game:continueGame(assert(Save.load(nil,data)))
  tick()
  local dismiss=assert(w.pendingText,'stage cancellation must be open')
  w.pendingText=nil
  w:warpToMapId(destination,3,7,'down')
  dismiss()
  T.eq(w.map.id,destination,'stale dismissal cannot leave the new map')
end
T.check(not dusk.give(game.save,data),'reward cannot be claimed twice')
T.eq(game.save.inventory[dusk.item],1,'one-time reward stays one')

-- Full stack uses the same Bag.add refusal as a full item pocket.
local rewardSave={inventory={[dusk.item]=99}}
dusk.recordWin(rewardSave,'MASTER',true,true,true)
T.check(not dusk.give(rewardSave,data),'full bag retains unclaimed reward')
T.check(rewardSave.kcFantinaChallenge.pending,'full bag reward stays pending')
rewardSave.inventory[dusk.item]=98
T.check(dusk.give(rewardSave,data),'reward can be collected after making space')
r.loader.modOptions.kanto_contests={dusk_stone_reward=false}
local offSave={inventory={}}
dusk.recordWin(offSave,'MASTER',true,true,true)
T.check(offSave.kcFantinaChallenge.won and not dusk.pending(offSave),'reward-off still completes challenge without gift')
r.loader.modOptions.kanto_contests={}

for _,bad in ipairs({'egg','fainted','no_moves'}) do
  party=freshParty()
  if bad=='egg' then party[3].isEgg=true elseif bad=='fainted' then party[3].hp=0 else party[3].moves={} end
  enter(halls[1][1])
  for _=1,8 do tick() end
  T.eq(w.map.id,halls[1][1],bad..' rejected before stage')
  T.eq(#game.save.party,6,bad..' leaves party intact')
  T.check(not game.save.kcPartyStash,bad..' does not stash party')
end

-- Load a real serialized in-contest party, then run save.loading recovery.
party=freshParty();enter(halls[1][1])
until_(function()return game.save.kcPartyStash~=nil end,'party is stashed')
local loaded=Serializer.decode(Serializer.encode(game.save))
loaded.party[1].contestWins={COOL=9}
T.check(loaded.party[1]~=loaded.kcPartyStash[3],'serializer duplicates shared tables')
Runtime.emit('save.loading',{raw=loaded})
T.eq(#loaded.party,6,'reload recovers six Pokemon')
T.eq(loaded.party[3].contestWins.COOL,9,'reload retains live entrant updates')
T.eq(loaded.mail.party[3].message,'MY LETTER','reload restores mail to third slot')
T.check(not loaded.kcPartyStash,'reload clears stash')
w.pendingText=nil;game.save=loaded
w:warpToMapId(halls[1][2],3,3,'down')
until_(function()return w.map.id==halls[1][1]end,'interrupted stage returns to lobby')
T.eq(#game.save.party,6,'cancelled contest stays playable with whole team')

-- A saved 0.37.83 KC_ Pokemon with no catalog species loaded is kept safely
-- aside, exact Pokemon and mail; once the catalog species is there it comes
-- back as that species, in its slot.
local a=Mon.new(data,'MURKROW',30,{nickname='CROW'}); a.species='KC_HONCHKROW'
local b=Mon.new(data,'MISDREAVUS',30,{nickname='WITCH'}); b.species='KC_MISMAGIUS'
local guardSave={party={a,b},boxes={},mail={party={[2]={message='SAFE'}}}}
local defA,defB=data.pokemon.HONCHKROW,data.pokemon.MISMAGIUS
data.pokemon.HONCHKROW,data.pokemon.MISMAGIUS=nil,nil
local hidden=dusk.support.protect(guardSave,game)
T.eq(hidden,2,'old species are safely stored while the catalog one is absent')
T.eq(#guardSave.party,0,'unavailable species leave active party')
local stored=Serializer.decode(Serializer.encode(guardSave))
data.pokemon.HONCHKROW,data.pokemon.MISMAGIUS=defA,defB
local _,restored=dusk.support.protect(stored,game)
T.eq(restored,2,'held-aside Pokemon come back once the catalog species is registered')
T.eq(stored.party[1].nickname,'CROW','original order restored')
T.eq(stored.party[1].species,'HONCHKROW','comes back as the catalog HONCHKROW')
T.eq(stored.party[2].nickname,'WITCH','second Pokemon preserved')
T.eq(stored.party[2].species,'MISMAGIUS','comes back as the catalog MISMAGIUS')
T.eq(stored.mail.party[2].message,'SAFE','held mail restored with its Pokemon')
data.pokemon.HONCHKROW,data.pokemon.MISMAGIUS=nil,nil
local unexpected=0
for _,err in ipairs(r.errors or {}) do
  if not tostring(err):find('now come from Expanded Species',1,true)
      and not (companions and tostring(err):match('^gold_dev_kit: GDK v')) then
    unexpected=unexpected+1; print('LOAD_ERROR',err)
  end
end
T.eq(unexpected,0,'no unexpected loader/runtime errors')
-- 0.37.69: the shared Day-Care helper installed its one wrap at load.
-- 0.37.72 (helper rev 3): and a withdrawal through the wrap the LOADED mod installed
-- works -- rev 2 passed a plain-Lua test and crashed here, inside the mod's sandbox.
local Breeding=require('src.core.gen2.Breeding')
local st=Breeding._keepFieldsState
T.eq(type(st),'table','day-care keep-fields helper installed')
T.eq(Breeding.withdraw,st and st.wrap,'Breeding.withdraw is the helper wrap')
do
  local a=Mon.new(data,'MARILL',20,{nickname='DC'})
  a.statExp={hp=9000,attack=9000,defense=9000,speed=9000,special=9000}
  a.contestWins={TOUGH=1}
  local dsave={party={a,Mon.new(data,'PIDGEY',20)},boxes={},inventory={},player={money=5000},flags={}}
  T.check(Breeding.deposit(data,dsave,'lady',1),'loaded-mod Day-Care deposit')
  local okW,r1,r2=pcall(Breeding.withdraw,data,dsave,'lady')
  T.check(okW and r1==true,'loaded-mod Day-Care withdraw does not crash: '..tostring(okW and '' or r1))
  local mon=okW and r1==true and r2 or nil
  T.eq(type(mon)=='table' and mon.contestWins and mon.contestWins.TOUGH,1,'loaded-mod withdraw keeps contest wins')
  T.eq(type(mon)=='table' and mon.statExp and mon.statExp.attack,9000,'loaded-mod withdraw keeps stat exp')
end
if companions then
  -- A fresh slot with an eligible entrant, before its first MASTER result.
  game.save=Save.newGame({playerName='KRIS',trainerId=4321,data=data})
  game:adoptSave(game.save)
  local team=freshParty()
  local lead=team[3]
  lead.contestWins={BEAUTY=3}
  lead.contest.beauty=100
  lead.moves={{id='RAIN_DANCE',pp=5},{id='SURF',pp=15}}
  assert(not game.save.sealGrants and not r.loader.exports.pokeball_seals.ownsSeal('STAR'))

  -- Optional first-win observation for the quest owner's closing decision.
  local closing=arg[5]
  local resume
  if closing=='hold' then
    Runtime.events:on('mod.kanto_contests.result',function(ev)
      ev.hold=true
      resume=ev.resume
    end)
  elseif closing then
    assert(closing=='stage' or closing=='lobby' or closing=='exhibit')
    game.save.kcCastPlan={slots={},closing=closing=='exhibit' and 'lobby' or closing,
      record=closing~='exhibit'}
  end
  local function master(label)
    enter(halls[4][1],2)
    until_(function() local top=game.stack:top();return top and top.E end,label..' judging')
    local screen=game.stack:top()
    assert(screen.rank=='MASTER' and screen.s.c[1].mon==lead)
    for _=1,1200 do
      if screen.finished then break end
      pressed='a'
      if screen.phase=='menu' and #screen.msgs==0 then
        local choice=screen.s.turn%2==1 and 1 or 2
        if screen.menuCursor~=choice then pressed='down' end
      end
      screen:update(1/60)
    end
    pressed=nil
    assert(screen.finished and screen.s.turn==5 and #screen.final==4,label..' incomplete tally')
    if closing=='hold' then assert(resume)('stage') end
    if closing=='stage' or closing=='hold' then
      T.eq(w.map.id,halls[4][2],label..' stays on stage')
    else
      until_(function() return w.map.id==halls[4][1] end,label..' closing')
    end
    -- 0.37.78 (2241 finding 5): a quest-owned closing shows the STAR page
    -- once control returns; run the frames that hand control back
    if closing then for _=1,120 do tick() end end
    local announcements=0
    for _,line in ipairs(textLog) do
      if line:find('STAR SEAL!',1,true) then announcements=announcements+1 end
    end
    return announcements,screen.place
  end
  local first,place=master('first MASTER')
  T.eq(place,1,'first MASTER won through the tally')
  if closing then
    local earned=(game.save.sealGrants or {})['kanto_contests:master_win']
    local recorded=closing~='exhibit'
    T.eq(game.save.kcLastContest.recorded,recorded,'quest record flag')
    T.eq(earned,recorded and 'STAR' or nil,'quest first win grant')
    T.eq(first,recorded and 1 or 0,'quest closing STAR page once control returns')
    assert(game:writeSave())
    local saved=assert(Save.load(nil,data))
    T.eq((saved.sealGrants or {})['kanto_contests:master_win'],earned,'quest grant after reload')
    print('quest closing',closing,'place',place,'grant',earned,'announcement pages',first)
    r.release()
    T.finish('quest closing observation')
    return
  end
  T.eq(first,1,'first earned MASTER announces STAR')
  T.eq(lead.contestWins.BEAUTY,4,'MASTER tally records one win')
  assert((game.save.sealGrants or {})['kanto_contests:master_win']=='STAR','earned STAR grant missing')
  assert(game:writeSave())
  game:continueGame(assert(Save.load(nil,data)))
  lead=game.save.party[3]
  chooseStart('SEALS')
  local case=game.stack:top()
  assert(case.screenId=='PokeballSealsWardrobe','START must open the Seal Case')
  for _,key in ipairs({'a','down','right'}) do pressed=key; case:update(0) end
  pressed=nil
  T.eq(game.save.party[1].seals and game.save.party[1].seals[1],'STAR','STAR selectable in the case')
  T.check(game.save.modData.pokeball_seals.sealCase.STAR,'case adopted the grant')
  game.stack:pop()
  for attempt=1,6 do
    local pages
    pages,place=master('repeat MASTER '..attempt)
    T.eq(pages,0,'later results do not repeat the announcement')
    if place==1 then break end
  end
  T.eq(place,1,'won a second MASTER on the continued slot')
end
r.release()
T.finish('release behavior and Dusk challenge')
