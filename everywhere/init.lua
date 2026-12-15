-- Contest Everywhere layer, folded into kanto_contests (0.37.81,
-- 2026-12-15). This was contest_everywhere/main.lua 0.1.8 (Contest-Everywhere
-- next 5580f35). It is loaded by everywhere/fold.lua, which hands it a
-- `mod` proxy: mod.save keys are stored as "ce_<key>" in kanto_contests'
-- bucket (the old contest_everywhere bucket is copied in once), every event
-- and hook stands down while the old contest_everywhere mod is still loaded,
-- and mod:read is rooted at everywhere/. Changes from 0.1.8: CE_LAYER instead
-- of VERSION (kanto_contests has one version, in its own main.lua), and
-- mod.exports.version / mod.exports.owns are not written here (fold.lua
-- merges owns into kanto_contests' own table).
--
-- Contest Everywhere (contest_everywhere) -- v0.1.3
-- Cross-Mod Contest Appeal, Jam & Live Viewer Layer (Crystal-first, Gen 2).
--
-- Part C: Standalone 3-turn overworld Mini-Appeal engine (runMiniAppeal) +
--         Ecruteak Sacred Dance Pilot ("Steps for the Bell", 100 XP short quest).
-- Part B: Opt-in Live Viewer & Sponsor-Jam battle overlay (ctx.viewerMode) +
--         Goldenrod Channel 9 Field Streamer NPC + ungated battle_kayfabe bridge.
-- Part A: Queries mod.find("kanto_contests").exports.getMoveProfile / isCombo
--         when available, falling back cleanly if kanto_contests is unmounted.

return function(mod)
  local CE_LAYER = "0.1.8"

  local GameVersion = require("src.core.GameVersion")
  if GameVersion.generation() ~= 2 then
    return
  end

  local runtimeOk, Runtime = pcall(require, "src.mods.Runtime")
  local function report(fmt, ...)
    local ok, msg = pcall(string.format, fmt, ...)
    local text = ok and msg or tostring(fmt)
    mod.log:warn("%s", text)
    if runtimeOk and type(Runtime) == "table"
        and type(Runtime.reportError) == "function" then
      pcall(Runtime.reportError, mod.id, text)
    end
  end

  local function loadLocal(path)
    local source = assert(mod:read(path), "missing " .. path)
    return assert((loadstring or load)(source, "@" .. mod.id .. "/" .. path))()
  end

  local Overflow = loadLocal("lib/item_overflow.lua")
  local Gift = loadLocal("lib/gift_jingle.lua")

  -- ------------------------------------------------------------------
  -- Save Schema (mod.save only; design section 5)
  -- ------------------------------------------------------------------
  local function ensureSave()
    if mod.save:get("schema", nil) ~= 1 then
      mod.save:set("schema", 1)
    end
    if mod.save:get("kimono_state", nil) == nil then
      mod.save:set("kimono_state", "unstarted")
    end
    if mod.save:get("reward_claimed", nil) == nil then
      mod.save:set("reward_claimed", false)
    end
    if mod.save:get("stream_wins", nil) == nil then
      mod.save:set("stream_wins", 0)
    end
  end

  mod.events:on("save.loaded", ensureSave)
  mod.events:on("save.created", ensureSave)
  mod.events:on("game.ready", ensureSave)

  -- ------------------------------------------------------------------
  -- Core helpers shared by modules
  -- ------------------------------------------------------------------
  local Core = {}

  function Core.journeyApi()
    local tj = mod.find("trainer_journey")
    local api = tj and tj.exports and tj.exports.trainer_journey
    if type(api) == "table" and api.api_version == 2 then
      return api
    end
    return nil
  end

  function Core.itemExists(itemId)
    local data = mod.game and mod.game.data
    return data ~= nil and type(data.items) == "table" and data.items[itemId] ~= nil
  end

  function Core.payMoney(amount)
    local save = mod.game and mod.game.save
    local player = save and save.player
    amount = math.floor(tonumber(amount) or 0)
    if not (player and amount > 0) then return nil end
    local cur = tonumber(player.money) or 0
    local nextVal = math.min(999999, cur + amount)
    local added = nextVal - cur
    player.money = nextVal
    return added
  end

  function Core.queueText(text, onDone)
    local ok, err = mod.world:queueScript({ { "text", text } }, { onDone = onDone })
    if not ok then
      report("TEXT REFUSED\n%s", tostring(err))
      if type(onDone) == "function" then pcall(onDone) end
    end
    return ok
  end

  -- Overflow-safe, once-only reward helper with money safety net
  -- (exchange/decisions/2026-12-03-prize-items-exist-money-is-the-safety-net.md).
  function Core.giveItemOnce(flagKey, itemId, count, opts)
    opts = opts or {}
    if mod.save:get(flagKey, false) == true then
      return "already"
    end
    if not Core.itemExists(itemId) then
      local fallback = tonumber(opts.moneyFallback) or 0
      if fallback > 0 then
        local added = Core.payMoney(fallback)
        mod.save:set(flagKey, true)
        Core.queueText(("You received\n¥%d!"):format(added or fallback), opts.onDone)
        return "money"
      end
      return nil, "missing_item"
    end
    local where, why = Overflow.give(mod, itemId, count or 1)
    if not where then return nil, why end
    mod.save:set(flagKey, true)
    local line = opts.line or ("You received\n" .. tostring(itemId) .. "!")
    if where == "pc" then
      line = line .. "\f" .. Overflow.LINE
    end
    if not Gift.say(mod, itemId, line, { onDone = opts.onDone }) then
      Core.queueText(line, opts.onDone)
    end
    return where
  end

  -- Two-option box. Engine signature (src/ui/ChoiceBox.lua:12, same at
  -- v0.4.9 and v0.4.10): ChoiceBox.new(game, onChoose, opts); onChoose gets
  -- true for the first row, false for the second or B, after the box pops
  -- itself. Labels go in opts.labels; they draw at tx+2, so the box is sized
  -- to the longest label and kept against the right edge of the 20-column
  -- screen. 0.1.2 passed the labels where the callback goes and crashed on
  -- talk (REQUESTS 1884).
  function Core.choose(labels, onFirst, onSecond)
    local game = mod.game
    if not (game and game.stack) then return false end
    local ChoiceBox = require("src.ui.ChoiceBox")
    local width = 0
    for _, l in ipairs(labels) do width = math.max(width, #l) end
    local tw = math.max(6, width + 3)
    game.stack:push(ChoiceBox.new(game, function(first)
      if first then
        if onFirst then onFirst() end
      elseif onSecond then
        onSecond()
      end
    end, { labels = labels, tw = tw, tx = 20 - tw }))
    return true
  end

  function Core.objectDef(mapId, name)
    local world = mod.world:overworld()
    local map = world and world.maps and world.maps[mapId]
    for _, def in ipairs((map and map.objects) or {}) do
      if def.name == name then return def end
    end
    return nil
  end

  function Core.facePlayer(mapId, name)
    local here = mod.world:current()
    local opposite = { up = "down", down = "up", left = "right", right = "left" }
    local want = here and opposite[here.facing]
    local actor = mod.world:npc(mapId, name)
    if actor and want then pcall(actor.face, actor, want) end
  end

  local SHIFT_RING = {
    { 0, 0 }, { 0, -1 }, { 1, 0 }, { 0, 1 }, { -1, 0 },
    { 1, -1 }, { 1, 1 }, { -1, 1 }, { -1, -1 },
  }
  function Core.freeCellNear(world, x, y)
    local map = world and world.map
    if not map then return nil end
    for _, d in ipairs(SHIFT_RING) do
      local cx, cy = x + d[1], y + d[2]
      local okWalk, walk = pcall(map.isWalkableCell, map, cx, cy)
      local okWarp, warp = pcall(map.warpAtCell, map, cx, cy)
      local player = world.player
      local onPlayer = player and player.cellX == cx and player.cellY == cy
      if okWalk and walk == true and not (okWarp and warp)
          and not world:npcAt(cx, cy) and not onPlayer then
        return cx, cy
      end
    end
    return nil
  end

  function Core.ensureActor(mapId, def)
    if Core.objectDef(mapId, def.name) then return true end
    local world = mod.world:overworld()
    if not (world and world.map and world.map.id == mapId) then return false end
    local x, y = Core.freeCellNear(world, def.x, def.y)
    if not x then
      report("SPAWN\n%s no cell", def.name)
      return false
    end
    def.x, def.y = x, y
    -- The three callers' home cells (ecrut_quest.lua ELDER/PROMOTER, viewer_overlay.lua STREAMER);
    -- freeCellNear moves one a cell only when that cell is taken.
    -- passability: DANCE_THEATER 2,7; ECRUTEAK_CITY 25,22; GOLDENROD_CITY 10,19
    local id = mod.world:spawnNpc(mapId, def)
    if not id then report("SPAWN\n%s", def.name) end
    return id ~= nil
  end

  -- ------------------------------------------------------------------
  -- Load modules
  -- ------------------------------------------------------------------
  local ctx = {
    mod = mod,
    VERSION = CE_LAYER,
    Core = Core,
    report = report,
  }

  local Profiles = loadLocal("move_profiles.lua")(ctx)
  ctx.Profiles = Profiles

  local MiniAppeal = loadLocal("mini_appeal.lua")(ctx)
  ctx.MiniAppeal = MiniAppeal

  local ViewerOverlay = loadLocal("viewer_overlay.lua")(ctx)
  ctx.ViewerOverlay = ViewerOverlay

  local EcrutQuest = loadLocal("ecrut_quest.lua")(ctx)
  ctx.EcrutQuest = EcrutQuest

  -- ------------------------------------------------------------------
  -- Public Exports (mod.exports.contest_everywhere)
  -- ------------------------------------------------------------------
  mod.exports.contest_everywhere = {
    version = CE_LAYER,
    getMoveProfile = Profiles.getMoveProfile,
    isCombo = Profiles.isCombo,
    runMiniAppeal = MiniAppeal.runMiniAppeal,
    armViewerMode = ViewerOverlay.armViewerMode,
    startViewerBattle = ViewerOverlay.startViewerBattle,
    kayfabeBridge = ViewerOverlay.kayfabeBridge,
    giveItemOnce = Core.giveItemOnce,
  }

  -- Returned to fold.lua, which merges it into kanto_contests' own
  -- mod.exports.owns (writing it here would replace that table). The screen
  -- is registered as "KantoContestsMiniAppeal": fold.lua renames it so it
  -- cannot collide with the old mod's while both are installed.
  return {
    runtimeObjects = {
      "CE_KIMONO_ELDER",
      "CE_THEATER_PROMOTER",
      "CE_CH9_STREAMER",
    },
    screens = { "KantoContestsMiniAppeal" },
    monFields = { "harmonyDancer" },
  }
end
