-- Fantina's first MASTER victory, independent of the Grand Hall quest.
return function(mod)
  local ID = "KC_DUSK_STONE"
  -- 0.37.84: Contests no longer registers HONCHKROW or MISMAGIUS of its own.
  -- The shared catalog's MISMAGIUS and HONCHKROW (Expanded Species) are the
  -- one identity, and the Dusk Stone evolves into them. The old private ids
  -- stay guarded so a saved one is never lost: species_support renames it to
  -- the catalog id once that species is registered, and keeps it safely
  -- aside until then.
  local speciesIds = { KC_HONCHKROW=true, KC_MISMAGIUS=true }
  local CATALOG = { MURKROW="HONCHKROW", MISDREAVUS="MISMAGIUS" }
  local function module(name)
    return assert(load(assert(mod:read(name)), "@kanto_contests/"..name))()
  end
  local support = module("species_support.lua")(mod, speciesIds)
  -- Resolve the provider's identity, never a display name or a virtual dex.
  -- Loader.find excludes disabled/failed mods. The optional dependency makes
  -- these exports available before we decide which fallback species to load.
  local function woobleTarget(pokemon, name)
    local dex = mod.find("national_dex_gen3")
    local ex = dex and dex.exports
    if not (ex and type(ex.slotOf)=="function" and type(ex.idOfSlot)=="function") then return nil end
    local slot = ex.slotOf(name)
    local id = slot and ex.idOfSlot(slot)
    if id and pokemon[id] and not speciesIds[id] then return id end
  end
  local api = { item=ID, sprite="SPRITE_KC_FANTINA", support=support }
  -- Blaklyte's commissioned walker, identical to Indigo Conference 1.1.55:
  -- source purple and the updated Crystal skin tone, with transparent background.
  mod.content.sprites:register(api.sprite,{id=api.sprite,
    image=mod.assets:path("assets/fantina.png"),frames=6,walker=true,
    spriteType="WALKING_SPRITE",palette="PAL_OW_PINK",paletteId=4,trueColor=true})
  -- The target is read from the loaded game at the moment the stone is used:
  -- the catalog id when it is registered, else WoobleDex's own species, else
  -- nothing ("It won't have any effect."). It never asks whether another mod
  -- is installed, and there is no static evolution row, because the species
  -- may be registered by a mod that loads after this one.
  function api.target(data, base)
    local name=CATALOG[base]
    if not name then return nil end
    local pokemon=data and data.pokemon or {}
    if type(pokemon[name])=="table" then return name end
    return woobleTarget(pokemon,name)
  end
  mod.content.items:register(ID,{id=ID,name="DUSK STONE",price=0,
    description="Evolves certain<NEXT>kinds of POKéMON.",
    tossable=true,needsTarget=true})
  mod.content.item_effects:register(ID,{field=true,needsTarget=true,action="stone",
    use=function(ctx)
      local target=api.target(ctx.data,ctx.mon and ctx.mon.species)
      if not target or ctx.mon.item=="EVERSTONE" then
        return {used=false,text="It won't have any\neffect."}
      end
      return {used=true,evolution={method="EVOLVE_ITEM",item=ID,into=target}}
    end})
  local function state(save)
    if not save then return {} end
    save.kcFantinaChallenge=save.kcFantinaChallenge or {}
    return save.kcFantinaChallenge
  end
  function api.needed(rank,plan)
    return rank=="MASTER" and not state(mod.game and mod.game.save).won
      and not (plan and plan.record==false)
  end
  function api.entry()
    return {sprite=api.sprite,name="FANTINA",species="MISDREAVUS",level=55}
  end
  function api.recordWin(save,rank,won,recorded,participated)
    local s=state(save)
    if rank=="MASTER" and won and recorded and participated and not s.won then
      s.won=true
      s.pending=mod.options:get("dusk_stone_reward")~=false
      s.given=false
    end
  end
  function api.pending(save)
    local s=state(save)
    return s.won and s.pending and not s.given and mod.options:get("dusk_stone_reward")~=false
  end
  -- 0.37.58: with WoobleDex supplying BOTH species, she gives its own
  -- DUSK_STONE, so a player only ever sees one kind. An old KC_DUSK_STONE
  -- still works.
  function api.giftItem(data)
    local pokemon = data and data.pokemon or {}
    if data and data.items and data.items.DUSK_STONE
        and woobleTarget(pokemon,"HONCHKROW") and woobleTarget(pokemon,"MISMAGIUS") then
      return "DUSK_STONE"
    end
    return ID
  end
  function api.give(save,data)
    if not api.pending(save) then return false,"not_pending" end
    if not require("src.inventory.Bag").add(save,api.giftItem(data),1,data) then return false,"bag_full" end
    local s=state(save)
    s.given,s.pending=true,false
    return true
  end
  api.owns={items={ID},
    saveFields={"kcFantinaChallenge"}}
  return api
end
