-- viewer_overlay.lua -- Part B: Opt-In Live Viewer & Sponsor-Jam Overlay
--
-- Activated ONLY when a battle starts with viewerMode (either via
-- trainer.viewerMode == true or armViewerMode(ctx)). Completely inert in
-- ordinary wild, route, or Gym battles.
--
-- Also spawns the optional "Channel 9 Field Streamer" NPC in GOLDENROD_CITY
-- for immediate phone testing of the Livestream Exhibition Bout + 2-pip
-- Sponsor Shield, and exposes an ungated battle_kayfabe Face/Heel bridge.

return function(ctx)
  local mod = ctx.mod
  local Profiles = ctx.Profiles
  local Core = ctx.Core
  local report = ctx.report

  local Chrome = require("src.ui.gen2.Chrome")
  local Mon = require("src.battle.gen2.Mon")

  local M = {}

  local CATEGORIES = { "COOL", "BEAUTY", "CUTE", "SMART", "TOUGH" }
  local CAT_SHORT = { COOL = "COOL", BEAUTY = "BEAU", CUTE = "CUTE", SMART = "SMRT", TOUGH = "TUGH" }

  -- Weak-keyed per-battle state so battles never leak memory.
  local activeByBattle = setmetatable({}, { __mode = "k" })
  local armedCtx = nil

  -- Ungated battle_kayfabe bridge (auto-reports Face/Heel Hype if mounted).
  local function pushKayfabeHype(kind, amount, reason)
    local bk = mod.find("battle_kayfabe")
    local exp = bk and bk.exports
    if type(exp) ~= "table" then return false end
    local fn = exp.addStudioHype or exp.addHype or (exp.kayfabe and exp.kayfabe.addHype)
    if type(fn) == "function" then
      local ok = pcall(fn, amount, kind, reason)
      return ok
    end
    return false
  end

  M.kayfabeBridge = {
    faceHype = function(moveId, isCombo)
      local prof = Profiles.getMoveProfile(moveId)
      local pts = (isCombo and 2 or 0) + ((prof.appeal or 0) >= 4 and 1 or 0)
      if pts > 0 then pushKayfabeHype("face", pts, moveId) end
      return pts
    end,
    heelHype = function(moveId)
      local prof = Profiles.getMoveProfile(moveId)
      local pts = (prof.jam or 0) >= 3 and 2 or ((prof.jam or 0) >= 1 and 1 or 0)
      if pts > 0 then pushKayfabeHype("heel", pts, moveId) end
      return pts
    end,
  }

  function M.armViewerMode(vctx)
    if type(vctx) ~= "table" then
      armedCtx = nil
      return false
    end
    armedCtx = {
      viewerMode = vctx.viewerMode ~= false,
      trending = tostring(vctx.trending or "COOL"):upper(),
      sponsorShield = math.max(0, math.floor(tonumber(vctx.sponsorShield) or 0)),
      onBattleEnd = vctx.onBattleEnd,
    }
    return true
  end

  function M.stateFor(battle)
    return battle and activeByBattle[battle] or nil
  end

  -- ------------------------------------------------------------------ hooks
  mod.events:on("battle.started", function(ev)
    local battle = ev and ev.battle
    if not battle then return end
    local trainer = battle.trainer or (ev and ev.trainer)
    local cfg = nil
    if armedCtx and armedCtx.viewerMode then
      cfg = armedCtx
      armedCtx = nil
    elseif type(trainer) == "table" and trainer.viewerMode then
      cfg = {
        viewerMode = true,
        trending = tostring(trainer.viewerTrending or "COOL"):upper(),
        sponsorShield = math.max(0, math.floor(tonumber(trainer.sponsorShield) or 0)),
      }
    end
    if not cfg then return end

    local st = {
      trending = CAT_SHORT[cfg.trending] and cfg.trending or "COOL",
      pips = 0,
      maxPips = 5,
      surged = false,
      prevPlayerMove = nil,
      sponsorShield = cfg.sponsorShield or 0,
      sponsorShieldMax = cfg.sponsorShield or 0,
      onBattleEnd = cfg.onBattleEnd,
    }
    activeByBattle[battle] = st
    battle:emit({
      kind = "message",
      -- dialogue-ok: %s is a category, at most BEAUTY (6) -> 17
      text = ("TRENDING: %s!\nCombo for a surge!"):format(st.trending),
    })
  end)

  mod.events:on("battle.move_used", function(ev)
    local battle = ev and ev.battle
    local st = battle and activeByBattle[battle]
    if not st then return end
    local user = ev.user
    local moveId = ev.moveId or (type(ev.move) == "table" and ev.move.id)
    if not (user and moveId) then return end

    -- Track only player's moves for Viewer Bar & Sponsor Shield jamming.
    -- Intake fix (0.1.1): ev.user is an API 2 battler VIEW, never == the raw
    -- battle.player, and Battle:sideOf(view) answers "enemy" for it
    -- (engine battle/gen2/Battle.lua:488), so 0.1.0 never counted a player
    -- move. Gen 2's payload carries side, computed on the raw battler
    -- (Battle.lua:1558-1564).
    local isPlayer = ev.side == "player"
    if not isPlayer then return end

    local prof = Profiles.getMoveProfile(moveId)
    local gained = 0
    if tostring(prof.category or ""):upper() == st.trending then
      gained = gained + 1
    end
    local isCmb, cmbBonus = Profiles.isCombo(st.prevPlayerMove, moveId)
    if isCmb then
      gained = gained + (cmbBonus or 2)
      battle:emit({ kind = "message", text = "COMBO APPEAL!" })
    end
    st.prevPlayerMove = moveId

    -- Ungated battle_kayfabe Face / Heel Hype bridge
    M.kayfabeBridge.faceHype(moveId, isCmb)
    if (prof.jam or 0) >= 1 then M.kayfabeBridge.heelHype(moveId) end

    if gained > 0 and not st.surged then
      st.pips = math.min(st.maxPips, st.pips + gained)
      if st.pips >= st.maxPips then
        st.surged = true
        -- Clear active stat drops on player's lead
        local stages = battle.stages and battle.stages.player
        if type(stages) == "table" then
          for k, v in pairs(stages) do
            if type(v) == "number" and v < 0 then stages[k] = 0 end
          end
        end
        -- Grant +1 Speed or Sp.Atk stage (picks higher base stat, Speed on tie)
        local stat = "speed"
        if battle.player and battle.player.stats then
          if (battle.player.stats.specialAttack or 0) > (battle.player.stats.speed or 0) then
            stat = "specialAttack"
          end
        end
        battle:emit({ kind = "message", text = "VIEWER SURGE!\nStats rallied!" })
        if type(battle.changeStage) == "function" then
          pcall(battle.changeStage, battle, battle.player, stat, 1)
        end
        -- In battle_kayfabe, also add +2 Studio Hype
        pushKayfabeHype("face", 2, "viewer_bandwidth_surge")
      end
    end

    -- Jamming Sponsored Bosses: jam >= 3 strips a Sponsor Shield pip.
    if st.sponsorShield > 0 and (prof.jam or 0) >= 3 then
      st.sponsorShield = st.sponsorShield - 1
      if st.sponsorShield <= 0 then
        st.sponsorShield = 0
        -- Break corporate stat aura (clear enemy positive stat boosts)
        local enemyStages = battle.stages and battle.stages.enemy
        if type(enemyStages) == "table" then
          for k, v in pairs(enemyStages) do
            if type(v) == "number" and v > 0 then enemyStages[k] = 0 end
          end
        end
        battle:emit({ kind = "message", text = "SPONSOR SHIELD\nBROKEN BY JAM!" })
      else
        battle:emit({
          kind = "message",
          -- dialogue-ok: %d is the pips left, one digit -> 17
          text = ("SPONSOR SHIELD\nCRACKED! (%d left)"):format(st.sponsorShield),
        })
      end
    end
  end)

  -- No damage cut: the shield is the pips alone, and breaking it clears the
  -- boss's raised stats (Desk 2026-12-07, "Drop the 20% cut").
  if mod.hooks and type(mod.hooks.wrap) == "function" then
    -- Compact 1-row top banner in viewerMode battles only (BattleState.lua:5212-5214).
    mod.hooks:wrap("battle.overlay", function(next_, battleState)
      next_(battleState)
      local battle = battleState and battleState.battle
      local st = battle and activeByBattle[battle]
      if not st then return end
      local tag = CAT_SHORT[st.trending] or "COOL"
      local filled = string.rep("*", st.pips)
      local empty = string.rep(".", st.maxPips - st.pips)
      local banner
      if st.sponsorShield > 0 then
        banner = ("LIVE[%s]%s%s S%d"):format(tag, filled, empty, st.sponsorShield)
      elseif st.surged then
        banner = ("LIVE[%s] SURGE!"):format(tag)
      else
        banner = ("LIVE[%s] %s%s"):format(tag, filled, empty)
      end
      Chrome.paletteFill(0, 0, 160, 8, Chrome.DEFAULT_BOX_PALETTE)
      Chrome.print(banner:sub(1, 20), 0, 0)
    end)
  end

  mod.events:on("battle.ended", function(ev)
    local battle = ev and ev.battle
    local st = battle and activeByBattle[battle]
    if st then
      activeByBattle[battle] = nil
      if type(st.onBattleEnd) == "function" then
        pcall(st.onBattleEnd, ev.result, st)
      end
    end
    armedCtx = nil
  end)

  -- Public helper to launch any viewerMode battle cleanly.
  function M.startViewerBattle(game, opts, onDone)
    game = game or mod.game
    local world = game and game.world
    if not (world and type(world.startBattle) == "function") then
      return false, "no overworld"
    end
    opts = opts or {}
    M.armViewerMode({
      viewerMode = true,
      trending = opts.trending or "COOL",
      sponsorShield = opts.sponsorShield or 0,
    })
    local ok, res = pcall(function()
      return world:startBattle({
        trainer = opts.trainer,
        battleType = opts.battleType or 1, -- BATTLETYPE.CANLOSE = 1 (safe exhibition)
      }, onDone)
    end)
    if not ok or res == false then
      armedCtx = nil
      return false, ok and "battle refused" or tostring(res)
    end
    return true
  end

  -- ------------------------------------------------------------------
  -- Channel 9 Field Streamer NPC (GOLDENROD_CITY outside Radio Tower / Dept Store)
  -- ------------------------------------------------------------------
  local STREAMER_MAP = "GOLDENROD_CITY"
  local STREAMER_NAME = "CE_CH9_STREAMER"
  local STREAMER_X, STREAMER_Y = 10, 19
  -- SPRITE_ROCKER: PAL_NPC_GREEN = 10 (sprites/VANILLA_OBJ_PALETTES.json:918)
  local STREAMER_SPRITE = "SPRITE_ROCKER"
  local STREAMER_PALETTE = 10

  local function nextTrending()
    local wins = tonumber(mod.save:get("stream_wins", 0)) or 0
    return CATEGORIES[(wins % #CATEGORIES) + 1]
  end

  local function buildStreamerTrainer(game, trending)
    local data = game and game.data
    local level = 18
    local party = {}
    local p1 = data and Mon.new(data, "JIGGLYPUFF", level)
    local p2 = data and Mon.new(data, "MAGNETON", level + 2)
    if p1 then party[#party + 1] = p1 end
    if p2 then party[#party + 1] = p2 end
    return {
      id = "CE_CH9_STREAMER_TR",
      class = "SUPER_NERD",
      classId = "SUPER_NERD",
      className = "STREAMER",
      name = "CH.9 KAI",
      baseMoney = 0,
      items = {},
      attributes = {},
      viewerMode = true,
      viewerTrending = trending,
      sponsorShield = 2,
      party = party,
    }
  end

  local function talkStreamer()
    Core.facePlayer(STREAMER_MAP, STREAMER_NAME)
    local trending = nextTrending()
    local wins = tonumber(mod.save:get("stream_wins", 0)) or 0
    -- dialogue-ok: %s is a category, at most BEAUTY (6) -> 17
    local intro = ("CH.9 KAI: Live on\nChannel 9!\fTRENDING: %s!\nCombo for a surge!\fJam moves crack my\n2-pip Sponsor!"):format(trending)
    Core.queueText(intro, function()
      local tj = Core.journeyApi()
      local function startMatch()
        local game = mod.game
        local trainer = buildStreamerTrainer(game, trending)
        if #(trainer.party or {}) == 0 then
          return Core.queueText("CH.9 KAI: Signal\ndropped! Later!")
        end
        M.startViewerBattle(game, {
          trainer = trainer,
          trending = trending,
          sponsorShield = 2,
          battleType = 1, -- CANLOSE exhibition
        }, function(outcome)
          local world = mod.world:overworld()
          if world and type(world.healParty) == "function" then
            pcall(world.healParty, world)
          end
          if outcome == "win" then
            mod.save:set("stream_wins", wins + 1)
            if tj and type(tj.leanInnovation) == "function" then
              pcall(tj.leanInnovation, 1, "contest_everywhere:ch9_stream")
            end
            Core.queueText("CH.9 KAI: Chat is\ngoing wild!\fGreat broadcast!\nCome back anytime!")
          else
            Core.queueText("CH.9 KAI: Good\nclip anyway!\fTry Jam moves on\nmy Sponsor next!")
          end
        end)
      end

      if tj and type(tj.openCheckMenu) == "function" then
        tj.openCheckMenu({
          game = mod.game,
          speaker = "CH.9 KAI",
          owner = mod.id,
          rows = {
            { kind = "battle", action = "GO LIVE", flavor = "Stream exhibition.",
              reply = "Let's go live!" },
            { kind = "leave", action = "LATER", flavor = "Step off camera.",
              reply = "Maybe later." },
          },
          onChoose = function(row)
            if row and row.action == "GO LIVE" then
              startMatch()
            else
              Core.queueText("CH.9 KAI: Catch\nthe next stream!")
            end
          end,
        })
      else
        -- Clean fallback when trainer_journey is unmounted: engine ChoiceBox.
        if not Core.choose({ "GO LIVE", "LATER" }, startMatch, function()
              Core.queueText("CH.9 KAI: Catch\nthe next stream!")
            end) then
          startMatch()
        end
      end
    end)
  end

  local function ensureStreamer(mapId)
    if mapId ~= STREAMER_MAP then return end
    Core.ensureActor(STREAMER_MAP, {
      name = STREAMER_NAME,
      sprite = STREAMER_SPRITE,
      palette = STREAMER_PALETTE,
      x = STREAMER_X,
      y = STREAMER_Y,
      movement = 6, -- SPRITEMOVEDATA_STANDING_DOWN
    })
  end

  mod.events:on("map.entered", function(ev) ensureStreamer(ev and ev.mapId) end)
  mod.events:on("game.ready", function()
    local world = mod.world:overworld()
    ensureStreamer(world and world.map and world.map.id)
  end)

  mod.events:on("world.interacted", function(ev)
    if not (ev and ev.kind == "npc") then return end
    local d = ev.target and ev.target.def
    if not (d and d.runtime == true and d.owner == mod.id) then return end
    if d.name == STREAMER_NAME then return talkStreamer() end
  end)

  return M
end
