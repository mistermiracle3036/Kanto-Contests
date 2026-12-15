-- ecrut_quest.lua -- Part C: Ecruteak Sacred Dance Pilot ("Steps for the Bell")
--
-- Short quest (100 Trainer XP via Trainer Journey API 2) in DANCE_THEATER
-- and ECRUTEAK_CITY. Uses mod.world:spawnNpc with vanilla sprites and
-- palettes from sprites/VANILLA_OBJ_PALETTES.json.
--
-- Rewards:
--   - Shrine Dedication (Rank S/A/B): TM_FEATHER_DANCE (TM124, developer pick
--     2026-12-06; money safety net 3000P if Modern Battles unmounted) +
--     HARMONY_DANCER ribbon hook + Shadow Pokemon heart-gauge soothe +
--     leanTradition / leanSelfless.
--   - Shrine Dedication (Rank C stumble): 2x MIRACLEBERRY (Crystal's own item;
--     LUM BERRY retired for it, REQUESTS 1838), clears quest cleanly, allows retry
--     for the Rank A Crown prize (TM_FEATHER_DANCE).
--   - Promoter Pitch (Barter 35 pass): 2,200P + METRONOME (held; 2000P safety
--     net if Modern Battles unmounted) + leanSelfInterested.
--   - Promoter Pitch (Barter 35 fail): 1,100P + leanSelfInterested.

return function(ctx)
  local mod = ctx.mod
  local Core = ctx.Core
  local MiniAppeal = ctx.MiniAppeal
  local report = ctx.report

  local M = {}

  -- NPC placements (proposed free cells; freeCellNear guards against collisions)
  local THEATER_MAP = "DANCE_THEATER"
  local ELDER_NAME = "CE_KIMONO_ELDER"
  -- SPRITE_GRANNY: PAL_NPC_BROWN = 11 (sprites/VANILLA_OBJ_PALETTES.json:450)
  local ELDER_SPRITE = "SPRITE_GRANNY"
  local ELDER_PALETTE = 11
  local ELDER_X, ELDER_Y = 2, 7

  local CITY_MAP = "ECRUTEAK_CITY"
  local PROMOTER_NAME = "CE_THEATER_PROMOTER"
  -- SPRITE_GENTLEMAN: PAL_NPC_BLUE = 9 (sprites/VANILLA_OBJ_PALETTES.json:415)
  local PROMOTER_SPRITE = "SPRITE_GENTLEMAN"
  local PROMOTER_PALETTE = 9
  local PROMOTER_X, PROMOTER_Y = 25, 22

  local QUEST_OWNER = "contest_everywhere"
  local QUEST_ID = "steps_for_the_bell"
  local THEME_BELL = { name = "GRACE", categories = { "beauty", "smart" } }

  local RANK_ORDER = { C = 1, B = 2, A = 3, S = 4 }

  -- Register Trainer Journey 100 XP short accomplishment (ungated)
  local function registerAccomplishment()
    local tj = Core.journeyApi()
    if tj and type(tj.registerAccomplishment) == "function" then
      pcall(tj.registerAccomplishment, QUEST_OWNER, QUEST_ID, {
        size = "short",
        stages = { prep = 25, complete = 75 },
      })
    end
  end

  local function awardStage(stage)
    local tj = Core.journeyApi()
    if tj and type(tj.awardAccomplishment) == "function" then
      pcall(tj.awardAccomplishment, QUEST_OWNER, QUEST_ID, stage)
    end
  end

  local function recordBestRank(rank)
    local cur = mod.save:get("best_ritual_rank", nil)
    if not cur or (RANK_ORDER[rank] or 0) > (RANK_ORDER[cur] or 0) then
      mod.save:set("best_ritual_rank", rank)
    end
  end

  local function leadMon()
    local party = mod.game and mod.game.save and mod.game.save.party or {}
    for _, m in ipairs(party) do
      if m and not m.isEgg and (m.hp or 0) > 0 then return m end
    end
    return party[1]
  end

  -- Ungated kanto_ribbons hook: marks mon.harmonyDancer = true for the Ribbons
  -- sync resolver, and only writes mon.ribbons.HARMONY_DANCER if the loaded
  -- kanto_ribbons catalog actually contains "HARMONY_DANCER" (order line 59-60).
  local function tryHarmonyRibbon(mon)
    if not mon then return false end
    -- Intake (0.1.1): this mod writes only its own field. 0.1.0 also wrote
    -- mon.ribbons.HARMONY_DANCER itself, which is Ribbons' field; per the
    -- cross-mod protocol the reader (kanto_ribbons) awards from
    -- mon.harmonyDancer once its catalog has the entry. Field name: Desk.
    if mon.harmonyDancer == true then return false end
    mon.harmonyDancer = true
    local kr = mod.find("kanto_ribbons")
    local cat = kr and kr.exports and kr.exports.catalog
    if type(cat) ~= "table" then return false end
    for _, entry in ipairs(cat) do
      if type(entry) == "table" and entry.id == "HARMONY_DANCER" then return true end
    end
    return false
  end

  -- Ungated shadow_pokemon Heart Gauge soothe helper (Shadow-Pokemon/shadow_core.lua:559)
  local function tryShadowSoothe(mon)
    if not mon then return false end
    local sp = mod.find("shadow_pokemon")
    local exp = sp and sp.exports
    if not (type(exp) == "table" and type(exp.isShadow) == "function"
        and type(exp.openHeart) == "function") then
      return false
    end
    local okS, isSh = pcall(exp.isShadow, mon)
    if not (okS and isSh) then return false end
    local okO, opened = pcall(exp.openHeart, mon, 0.20, "contest_everywhere:bell_dance")
    return okO and opened == true
  end

  -- Dedicate the dance to the shrine (Selfless Tradition)
  local function resolveShrine(result)
    local rank = (result and result.rank) or "C"
    recordBestRank(rank)
    mod.save:set("kimono_state", "shrine_done")
    awardStage("complete")

    local tj = Core.journeyApi()
    if tj then
      if type(tj.leanTradition) == "function" then
        pcall(tj.leanTradition, 1, "contest_everywhere:bell_shrine")
      end
      if type(tj.leanSelfless) == "function" then
        pcall(tj.leanSelfless, 1, "contest_everywhere:bell_shrine")
      end
    end

    local mon = leadMon()
    local soothed = tryShadowSoothe(mon)
    local ribboned = tryHarmonyRibbon(mon)

    -- Rank C stumble: fail-forward clean clear with 2x MIRACLEBERRY,
    -- leaving reward_claimed false so player can retry for the Rank A/B Crown prize!
    if rank == "C" then
      local cClaimed = mod.save:get("rank_c_claimed", false) == true
      local intro = "ELDER: Your steps\nstumbled, yet...\fThe shrine spirit\nsmiles kindly!"
      Core.queueText(intro, function()
        local function afterC()
          local tail = "Practice and try\nagain for a crown!"
          if soothed then
            tail = "Your partner's\nheart eased!\f" .. tail
          end
          Core.queueText(tail)
        end
        if not cClaimed then
          -- REQUESTS 1838: LUM BERRY is retired for MIRACLEBERRY (developer,
          -- 'agree retire lum berry for miracleberry'), Crystal's own item, so
          -- it always exists. A full Bag and PC leaves the flag unset: due later.
          local where = Core.giveItemOnce("rank_c_claimed", "MIRACLEBERRY", 2, {
            line = "You received\n2 MIRACLEBERRY!",
            onDone = afterC,
          })
          if not where then afterC() end
        else
          afterC()
        end
      end)
      return
    end

    -- Rank S / A / B: award TM_FEATHER_DANCE (TM124) once!
    -- dialogue-ok: %s is one rank letter -> 14
    local intro = ("ELDER: Rank %s!\nThe bell rings!\fThe restless wind\nhas grown calm."):format(rank)
    Core.queueText(intro, function()
      local function afterGift()
        local extra = {}
        if soothed then
          extra[#extra + 1] = "Your partner's\nheart opened!"
        end
        if ribboned then
          extra[#extra + 1] = "Earned HARMONY\nDANCER RIBBON!"
        end
        extra[#extra + 1] = "ELDER: Carry this\ngrace forward."
        Core.queueText(table.concat(extra, "\f"))
      end

      if mod.save:get("reward_claimed", false) ~= true then
        local where = Core.giveItemOnce("reward_claimed", "TM_FEATHER_DANCE", 1, {
          moneyFallback = 3000,
          line = "You got TM124\nFEATHERDANCE!",
          onDone = afterGift,
        })
        if not where then
          Core.queueText("ELDER: Make room\nin BAG or PC!", afterGift)
        end
      else
        afterGift()
      end
    end)
  end

  -- Promoter Pitch (Self-Interested, Barter practiced 35 / bargain)
  local function resolvePromoter()
    local tj = Core.journeyApi()
    local passed = false
    if tj and type(tj.evaluateCheck) == "function" then
      local ok, res = pcall(tj.evaluateCheck, "barter", 35, nil, { context = "bargain" })
      passed = ok and type(res) == "table" and res.passed == true
    end

    mod.save:set("kimono_state", "promoter_done")
    awardStage("complete")
    if tj and type(tj.leanSelfInterested) == "function" then
      pcall(tj.leanSelfInterested, 1, "contest_everywhere:bell_promoter")
    end

    if passed then
      Core.queueText("SCOUT: Packed\nhouse! Great deal!\fHere is your cut\nof the door!", function()
        local function afterItem()
          Core.queueText("SCOUT: Pleasure\ndoing business!")
        end
        if mod.save:get("reward_claimed", false) ~= true then
          -- Intake fix (0.1.1): the cash and the item are paid once each on
          -- their own flags. 0.1.0 marked the reward claimed when the Bag and
          -- PC were both full, so the METRONOME was lost for good; now it
          -- stays due and the SCOUT hands it over on a later talk.
          if mod.save:get("promoter_cash_paid", false) ~= true then
            Core.payMoney(2200)
            mod.save:set("promoter_cash_paid", true)
          end
          local where = Core.giveItemOnce("reward_claimed", "METRONOME", 1, {
            moneyFallback = 2000,
            line = "Got ¥2200 and\nMETRONOME!",
            onDone = afterItem,
          })
          if not where then
            mod.save:set("promoter_item_due", true)
            Core.queueText("Got ¥2200!\fSCOUT: Make room,\nthen see me again!")
          end
        else
          afterItem()
        end
      end)
    else
      Core.queueText("SCOUT: Rough head\ncount at the door.\fELDER: *sigh*...\nSuch racket.", function()
        if mod.save:get("reward_claimed", false) ~= true then
          Core.payMoney(1100)
          mod.save:set("reward_claimed", true)
          Core.queueText("Got ¥1100 from\nthe door cover.")
        end
      end)
    end
  end

  -- Launch the 3-turn dance, then offer the dedication / promoter resolution
  local function startBellDance(prepOpts)
    prepOpts = prepOpts or {}
    local mon = leadMon()
    if not mon then
      return Core.queueText("ELDER: Bring an\nable POKéMON.")
    end
    MiniAppeal.runMiniAppeal({
      game = mod.game,
      mon = mon,
      theme = THEME_BELL,
      turns = 3,
      bonusHearts = prepOpts.bonusHearts or 0,
      firstMoveBonus = prepOpts.firstMoveBonus or 0,
      sympathyBonus = prepOpts.sympathyBonus or 0,
      highlightCombo = prepOpts.highlightCombo == true,
      onDone = function(result)
        if result and result.cancelled then
          return Core.queueText("ELDER: Step up\nwhen ready.")
        end
        local state = mod.save:get("kimono_state", "unstarted")
        if state == "shrine_done" or state == "promoter_done" then
          -- Retry flow (e.g. Rank C retrying for Rank A/B Crown prize)
          return resolveShrine(result)
        end

        -- Dedication choice (Selfless Tradition vs Self-Interested Promoter)
        local tj = Core.journeyApi()
        if tj and type(tj.openCheckMenu) == "function" then
          tj.openCheckMenu({
            game = mod.game,
            speaker = "ELDER",
            owner = mod.id,
            rows = {
              {
                kind = "dedicate",
                action = "SHRINE",
                flavor = "Dance for spirits.",
                reply = "DANCE FOR THE\nSHRINE.",
              },
              {
                stat = "barter",
                gate = 35,
                context = "bargain",
                action = "COVER",
                flavor = "Charge door cover.",
                reply = "CHARGE DOOR COVER.",
              },
            },
            onChoose = function(row)
              if row and row.action == "COVER" then
                resolvePromoter()
              else
                resolveShrine(result)
              end
            end,
          })
        else
          if not Core.choose({ "SHRINE", "DOOR COVER" },
              function() resolveShrine(result) end, resolvePromoter) then
            resolveShrine(result)
          end
        end
      end,
    })
  end

  -- Pre-dance preparation check menu (Performance 35 / Pokemon Care 25)
  local function openPrepMenu()
    mod.save:set("kimono_state", "prep")
    awardStage("prep")
    local tj = Core.journeyApi()
    if not (tj and type(tj.openCheckMenu) == "function") then
      return startBellDance({})
    end
    tj.openCheckMenu({
      game = mod.game,
      speaker = "ELDER",
      owner = mod.id,
      rows = {
        {
          stat = "performance",
          gate = 35,
          context = "perform",
          action = "COUNT",
          flavor = "Count the chimes.",
          reply = "COUNT THE CHIMES.",
        },
        {
          stat = "pokemon_care",
          gate = 25,
          context = "reassure",
          action = "BREATHE",
          flavor = "Match breathing.",
          reply = "MATCH BREATHING.",
        },
        {
          kind = "dance",
          action = "DANCE",
          flavor = "Begin the 3 steps.",
          reply = "Let's begin now.",
        },
      },
      onChoose = function(row)
        if row and row.action == "COUNT" then
          local ok, res = pcall(tj.evaluateCheck, "performance", 35, nil, { context = "perform" })
          local passed = ok and type(res) == "table" and res.passed == true
          if passed then
            Core.queueText("You catch a beat!\nCombos stand out!", function()
              startBellDance({ highlightCombo = true, bonusHearts = 2 })
            end)
          else
            Core.queueText("Half a beat early!\nELDER hums along.", function()
              startBellDance({})
            end)
          end
        elseif row and row.action == "BREATHE" then
          local ok, res = pcall(tj.evaluateCheck, "pokemon_care", 25, nil, { context = "reassure" })
          local passed = ok and type(res) == "table" and res.passed == true
          if passed then
            Core.queueText("Your breathing\nsyncs as one!", function()
              startBellDance({ firstMoveBonus = 2 })
            end)
          else
            -- Cute ! bubble + 1 sympathy point from Elder
            local world = mod.world:overworld()
            local img = world and world.emoteImages and world.emoteImages.shock
            if img and world.player then
              world.emote = { image = img, entity = world.player, left = 24 }
            end
            Core.queueText("Your partner\nsneezes at smoke!\fELDER smiles:\nSuch spirit!", function()
              startBellDance({ sympathyBonus = 1 })
            end)
          end
        else
          startBellDance({})
        end
      end,
    })
  end

  -- Talk to Elder Kimono Instructor in DANCE_THEATER
  local function talkElder()
    Core.facePlayer(THEATER_MAP, ELDER_NAME)
    local state = mod.save:get("kimono_state", "unstarted")
    local best = mod.save:get("best_ritual_rank", nil)
    local claimed = mod.save:get("reward_claimed", false) == true

    if state == "shrine_done" and claimed then
      -- dialogue-ok: %s is one rank letter -> 15
      return Core.queueText(("ELDER: Best rank:\n%s. Dance again?"):format(tostring(best or "A")), function()
        Core.choose({ "YES", "NO" }, openPrepMenu)
      end)
    elseif state == "shrine_done" and not claimed then
      return Core.queueText("ELDER: Ready to\ntry for Rank A?", function()
        Core.choose({ "YES", "NO" }, openPrepMenu)
      end)
    elseif state == "promoter_done" then
      return Core.queueText("ELDER: The hall\nis quiet again.\fDance for grace\nwhenever you wish.", function()
        Core.choose({ "DANCE", "LEAVE" }, openPrepMenu)
      end)
    end

    -- Unstarted or prep: design's exact verified lines + explicit ask!
    local opening = "Not every move is\nmeant to wound.\fMatch the drum's\nrhythm in 3 steps.\fWill you dance for\nthe old bell?"
    Core.queueText(opening, function()
      if not Core.choose({ "YES", "NO" }, openPrepMenu, function()
            Core.queueText("ELDER: Return when\nyou are ready.")
          end) then
        openPrepMenu()
      end
    end)
  end

  -- Talk to Theatrical Promoter outside DANCE_THEATER in ECRUTEAK_CITY
  local function talkPromoter()
    Core.facePlayer(CITY_MAP, PROMOTER_NAME)
    local state = mod.save:get("kimono_state", "unstarted")
    if state == "promoter_done" and mod.save:get("promoter_item_due", false) == true then
      local where = Core.giveItemOnce("reward_claimed", "METRONOME", 1, {
        moneyFallback = 2000,
        line = "You received\nMETRONOME!",
      })
      if where then
        mod.save:set("promoter_item_due", false)
      else
        Core.queueText("SCOUT: Make room,\nthen see me again!")
      end
      return
    elseif state == "promoter_done" then
      return Core.queueText("SCOUT: GOLDENROD\nloved that show!")
    elseif state == "shrine_done" then
      return Core.queueText("SCOUT: Free show?\nWhat a waste!")
    end
    Core.queueText("SCOUT: Hey kid!\nGoldenrod scout!\fDance inside, then\nlet me sell seats!")
  end

  local function ensureActors(mapId)
    if mapId == THEATER_MAP then
      Core.ensureActor(THEATER_MAP, {
        name = ELDER_NAME,
        sprite = ELDER_SPRITE,
        palette = ELDER_PALETTE,
        x = ELDER_X,
        y = ELDER_Y,
        movement = 6, -- SPRITEMOVEDATA_STANDING_DOWN
      })
    elseif mapId == CITY_MAP then
      Core.ensureActor(CITY_MAP, {
        name = PROMOTER_NAME,
        sprite = PROMOTER_SPRITE,
        palette = PROMOTER_PALETTE,
        x = PROMOTER_X,
        y = PROMOTER_Y,
        movement = 6,
      })
    end
  end

  mod.events:on("mods.loaded", registerAccomplishment)
  mod.events:on("game.ready", function()
    registerAccomplishment()
    local world = mod.world:overworld()
    ensureActors(world and world.map and world.map.id)
  end)
  mod.events:on("map.entered", function(ev) ensureActors(ev and ev.mapId) end)

  mod.events:on("world.interacted", function(ev)
    if not (ev and ev.kind == "npc") then return end
    local d = ev.target and ev.target.def
    if not (d and d.runtime == true and d.owner == mod.id) then return end
    if d.name == ELDER_NAME then return talkElder() end
    if d.name == PROMOTER_NAME then return talkPromoter() end
  end)

  return M
end
