-- Save test for the Contest Everywhere fold (0.37.81). A save made with
-- the old contest_everywhere mod must keep working inside kanto_contests, and
-- the folded code must do nothing while the old mod is still loaded.
-- It writes into the save, so it runs before the phone. Run from the repo root:
--   LUA_PATH="<engine>/?.lua;<engine>/?/init.lua;;" luajit tests/everywhere/fold_save_test.lua
-- Loads the real everywhere/fold.lua (which loads init.lua and the four
-- modules) with a fake kanto_contests `mod` whose mod.save is backed by
-- save.modData.kanto_contests the way the engine backs it
-- (engine/src/mods/Loader.lua:1640-1654, src/core/Game2.lua:223-234), and
-- round-trips every save through the engine's real SaveSerializer.

local Serial = require("src.core.SaveSerializer")

local noop
noop = setmetatable({}, { __index = function() return noop end,
  __call = function() return noop end })
package.loaded["src.core.GameVersion"] = { generation = function() return 2 end }
package.loaded["src.mods.Runtime"] = { reportError = function() end }
package.loaded["src.ui.gen2.Chrome"] = noop
package.loaded["src.core.Sound"] = noop
package.loaded["src.battle.gen2.Mon"] = noop
package.loaded["src.inventory.Bag"] = noop
package.loaded["src.render.TextBox"] = noop

local function readFile(p)
  local f = assert(io.open(p, "rb")); local s = f:read("*a"); f:close(); return s
end

local fails = 0
local function check(cond, what)
  print((cond and "PASS " or "FAIL ") .. what)
  if not cond then fails = fails + 1 end
end

local function roundTrip(save) return assert(Serial.decode(Serial.encode(save))) end

-- What contest_everywhere 0.1.8 had saved on a player who finished the shrine
-- path, claimed Rank C, and won three CH.9 stream bouts.
local OLD = {
  schema = 1,
  kimono_state = "shrine_done",
  reward_claimed = true,
  rank_c_claimed = true,
  best_ritual_rank = "A",
  stream_wins = 3,
  promoter_cash_paid = false,
}
local function copy(t) local o = {} for k, v in pairs(t) do o[k] = v end return o end
local function same(a, b)
  for k, v in pairs(a) do if b[k] ~= v then return false end end
  for k, v in pairs(b) do if a[k] ~= v then return false end end
  return true
end

-- A fresh process: a fake engine + kanto_contests mod, then fold.lua.
-- `loaded` lists other mod ids mod.find should see.
local function boot(loaded)
  local E = { listeners = {}, wraps = {}, screens = {}, pushed = {}, loaded = loaded or {} }
  E.game = { save = nil, data = { items = { METRONOME = {}, TM_FEATHER_DANCE = {}, MIRACLEBERRY = {} } } }
  E.pre = {} -- loader.modSave before a save is adopted
  E.modSave = E.pre
  function E.adopt(save)
    save.modData = save.modData or {}
    -- seedBuckets (CONTINUE adopts with false; New Game seeds)
    E.game.save = save
    E.modSave = save.modData
  end
  function E.emit(name, ev)
    for _, fn in ipairs(E.listeners[name] or {}) do fn(ev) end
  end
  local mod
  mod = {
    id = "kanto_contests", path = "kanto_contests",
    exports = { owns = { monFields = { "contest", "kcSheen", "kcScarf", "contestWins" } } },
    game = E.game,
    log = noop,
    save = {
      get = function(_, k, d)
        local b = E.modSave.kanto_contests
        local v = b and b[k]
        if v == nil then return d end
        return v
      end,
      set = function(_, k, v)
        local b = E.modSave.kanto_contests
        if not b then b = {}; E.modSave.kanto_contests = b end
        b[k] = v
      end,
    },
    events = { on = function(_, name, fn)
      E.listeners[name] = E.listeners[name] or {}
      table.insert(E.listeners[name], fn)
    end },
    hooks = { wrap = function(_, name, fn) E.wraps[name] = fn end },
    content = { screens = { register = function(self, id, def)
      assert(self == mod.content.screens, "screens:register called with the real registry")
      if E.screens[id] then error("screens already registered: " .. id) end
      E.screens[id] = def
    end } },
    ui = { push = function(_, id) E.pushed[#E.pushed + 1] = id end },
    world = setmetatable({ queueScript = function(_, _, o)
      if o and o.onDone then o.onDone() end return true end,
      overworld = function() return nil end, current = function() return nil end },
      { __index = noop }),
    find = function(id)
      if id == "kanto_contests" then return { id = id, exports = mod.exports } end
      if E.loaded[id] then return { id = id, exports = {} } end
      return nil
    end,
    read = function(_, p) return readFile(p) end,
  }
  E.mod = mod
  local src = assert(mod:read("everywhere/fold.lua"))
  E.fold = assert(loadstring(src, "@kanto_contests/everywhere/fold.lua"))()(mod)
  return E
end

local function kc(E) return E.game.save.modData.kanto_contests or {} end

-- 1. CONTINUE on a save made with contest_everywhere: everything comes over.
do
  local save = roundTrip({ player = { money = 500 },
    modData = { contest_everywhere = copy(OLD), kanto_contests = { schema = 7, kcThing = "x" } } })
  local E = boot()
  E.adopt(save)
  E.emit("save.loaded", { save = save })
  local b = kc(E)
  check(b.ce_kimono_state == "shrine_done" and b.ce_reward_claimed == true
    and b.ce_rank_c_claimed == true and b.ce_best_ritual_rank == "A"
    and b.ce_stream_wins == 3 and b.ce_promoter_cash_paid == false and b.ce_schema == 1,
    "old contest_everywhere progress is in kanto_contests' save")
  check(b.ce_migrated == true, "carried over once (ce_migrated)")
  check(b.schema == 7 and b.kcThing == "x", "kanto_contests' own keys untouched (schema stays 7)")
  check(same(save.modData.contest_everywhere, OLD), "old contest_everywhere bucket left as it was")
  local give = E.mod.exports.contest_everywhere.giveItemOnce
  check(give("reward_claimed", "METRONOME", 1, {}) == "already"
    and give("rank_c_claimed", "MIRACLEBERRY", 2, {}) == "already",
    "rewards already claimed under the old mod are not paid again")
  check(save.player.money == 500, "no money paid")

  -- 1b. Saved and continued again: it stays, and later changes to the old
  -- bucket are not copied over the folded state.
  local again = roundTrip(save)
  again.modData.contest_everywhere.stream_wins = 99
  local E2 = boot()
  E2.adopt(again)
  E2.emit("save.loaded", { save = again })
  check(kc(E2).ce_stream_wins == 3 and kc(E2).ce_kimono_state == "shrine_done",
    "after a save and reload the folded state stays, copied only once")
end

-- 2. Title-screen game.ready wrote defaults before the save was adopted, and
-- the save has no kanto_contests bucket yet (seeded): old values still win.
do
  local save = roundTrip({ player = { money = 0 }, modData = { contest_everywhere = copy(OLD) } })
  local E = boot()
  E.emit("game.ready", {})
  check(E.pre.kanto_contests and E.pre.kanto_contests.ce_kimono_state == "unstarted"
    and E.pre.kanto_contests.ce_migrated == nil, "title-screen defaults written, not marked migrated")
  -- Game2:adoptSave(save, true): seed buckets the save does not have.
  save.modData.kanto_contests = E.pre.kanto_contests
  E.adopt(save)
  E.emit("save.loaded", { save = save })
  check(kc(E).ce_kimono_state == "shrine_done" and kc(E).ce_stream_wins == 3
    and kc(E).ce_reward_claimed == true, "old values win over title-screen defaults")
end

-- 3. New game, never had contest_everywhere: defaults, marked migrated.
do
  local save = roundTrip({ player = { money = 0 } })
  local E = boot()
  E.adopt(save)
  E.emit("save.created", { save = save })
  check(kc(E).ce_kimono_state == "unstarted" and kc(E).ce_reward_claimed == false
    and kc(E).ce_stream_wins == 0 and kc(E).ce_schema == 1 and kc(E).ce_migrated == true,
    "new game: the layer's defaults, under ce_ keys")
  check(save.modData.contest_everywhere == nil, "nothing written under the old id")
end

-- 4. The old mod still loaded: the folded layer does nothing.
do
  local save = roundTrip({ player = { money = 0 },
    modData = { contest_everywhere = copy(OLD), kanto_contests = { schema = 7, ce_migrated = true } } })
  local E = boot({ contest_everywhere = true })
  E.adopt(save)
  E.emit("save.loaded", { save = save })
  E.emit("game.ready", {})
  E.emit("map.entered", { mapId = "ECRUTEAK_CITY" })
  E.emit("world.interacted", { kind = "npc", target = { def = { runtime = true,
    owner = "kanto_contests", name = "CE_THEATER_PROMOTER" } } })
  local wrote = false
  for k in pairs(kc(E)) do
    if k:sub(1, 3) == "ce_" and k ~= "ce_migrated" then wrote = true end
  end
  check(not wrote, "no ce_ save keys written while contest_everywhere is loaded")
  check(kc(E).ce_migrated == false, "marked to copy again once the old mod is gone")
  local wrap = E.wraps["battle.overlay"]
  local passed = false
  check(wrap ~= nil, "battle.overlay hook installed")
  if wrap then
    wrap(function() passed = true; return "next" end, {})
    check(passed, "battle.overlay passes straight to the next hook")
  end
  check(same(save.modData.contest_everywhere, OLD), "old bucket untouched while both installed")

  -- The old mod is removed after it moved on: the newer state comes over.
  save.modData.contest_everywhere.stream_wins = 5
  local later = roundTrip(save)
  local E2 = boot()
  E2.adopt(later)
  E2.emit("save.loaded", { save = later })
  check(kc(E2).ce_stream_wins == 5 and kc(E2).ce_migrated == true,
    "after the old mod is removed, its newer state is copied in")
end

-- 5. Screen and owns: no collision with the old mod's screen id, owns merged.
do
  local E = boot({ contest_everywhere = true })
  check(E.screens.KantoContestsMiniAppeal ~= nil and E.screens.ContestEverywhereMiniAppeal == nil,
    "Mini-Appeal screen registered as KantoContestsMiniAppeal")
  local ok = E.mod.exports.contest_everywhere.runMiniAppeal({ game = { stack = {} } })
  check(ok == true and E.pushed[1] == "KantoContestsMiniAppeal", "runMiniAppeal pushes the renamed screen")
  local owns = E.mod.exports.owns
  local mf = table.concat(owns.monFields, ",")
  check(mf == "contest,kcSheen,kcScarf,contestWins,harmonyDancer", "monFields merged, kanto_contests' first")
  check(#owns.runtimeObjects == 3 and owns.screens[1] == "KantoContestsMiniAppeal", "runtime objects and screen owned")
  check(E.mod.exports.version == nil, "the layer does not write kanto_contests' version")
end

print(fails == 0 and "ALL PASS" or (fails .. " FAILED"))
os.exit(fails == 0 and 0 or 1)
