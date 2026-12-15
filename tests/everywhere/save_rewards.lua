-- Save test for the rewards (CLAUDE.md: anything that pays money or items is
-- tested before the phone). Folded into kanto_contests (0.37.81): run
-- from everywhere/ (main.lua is everywhere/init.lua there):
--   cd everywhere && LUA_PATH="<engine>/?.lua;<engine>/?/init.lua;;" luajit ../tests/everywhere/save_rewards.lua
-- Loads main.lua with a fake `mod`, then drives Core.giveItemOnce through
-- mod.exports.contest_everywhere.giveItemOnce.

package.loaded["src.core.GameVersion"] = { generation = function() return 2 end }
package.loaded["src.mods.Runtime"] = { reportError = function() end }

local function readFile(p)
  local f = assert(io.open(p, "rb")); local s = f:read("*a"); f:close(); return s
end

local store = {}
local saveApi = {
  get = function(_, k, d) if store[k] == nil then return d end return store[k] end,
  set = function(_, k, v) store[k] = v end,
}
-- Any field, at any depth, is callable and indexable.
local noop
noop = setmetatable({}, { __index = function() return noop end,
  __call = function() return true end })
local bag = {}
local game = {
  data = { items = { METRONOME = {}, TM_FEATHER_DANCE = {} } },
  save = { player = { money = 1000 }, inventory = bag },
}
local mod = {
  id = "contest_everywhere", path = "contest_everywhere",
  exports = {}, save = saveApi, game = game,
  log = noop, events = noop, hooks = noop, content = noop,
  world = setmetatable({ queueScript = function(_, _, o)
    if o and o.onDone then o.onDone() end return true end }, { __index = noop }),
  find = function() return nil end,
  -- The overflow give is stubbed: Bag has room unless `full` is set.
  read = function(_, p)
    if p == "lib/item_overflow.lua" then
      return "return { LINE = 'PC', give = function(_, id, n)"
        .. " if TEST_FULL then return nil, 'full' end"
        .. " TEST_BAG[id] = (TEST_BAG[id] or 0) + n return 'bag' end }"
    end
    return readFile(p)
  end,
}
TEST_BAG, TEST_FULL = bag, false
assert(loadfile("init.lua"))()(mod)
local give = mod.exports.contest_everywhere.giveItemOnce

local fails = 0
local function check(cond, what)
  print((cond and "PASS " or "FAIL ") .. what)
  if not cond then fails = fails + 1 end
end

-- 1. Missing item, no fallback (any not-yet-added item): nothing given, flag unset.
local r = give("rank_c_claimed", "NEW_ITEM", 2, {})
check(r == nil and store.rank_c_claimed == nil and game.save.player.money == 1000,
  "missing item gives nothing and leaves the flag unset")

-- 2. Later the item exists: it is given once, and a reload keeps it once.
game.data.items.NEW_ITEM = {}
local snapshot = {}
r = give("rank_c_claimed", "NEW_ITEM", 2, {})
check(r == "bag" and bag.NEW_ITEM == 2, "item given once it exists")
for k, v in pairs(store) do snapshot[k] = v end
store = snapshot -- reload: same saved values
r = give("rank_c_claimed", "NEW_ITEM", 2, {})
check(r == "already" and bag.NEW_ITEM == 2, "after reload, not given twice")

-- 2b. REQUESTS 1838: Rank C gives MIRACLEBERRY (LUM BERRY retired), and
-- no quest text names LUM BERRY any more.
do
  local f = assert(io.open("ecrut_quest.lua", "rb")); local src = f:read("*a"); f:close()
  check(src:find('giveItemOnce%("rank_c_claimed", "MIRACLEBERRY", 2') ~= nil,
    "Rank C gives 2 MIRACLEBERRY")
  check(not src:find("LUM_BERRY") and not src:find("LUM BERRIES"), "no LUM BERRY left in the quest")
end

-- 3. Full Bag and PC: nothing given, flag unset, so a retry can pay.
TEST_FULL = true
r = give("reward_claimed", "METRONOME", 1, { moneyFallback = 2000 })
check(r == nil and store.reward_claimed == nil and (bag.METRONOME or 0) == 0,
  "full Bag: METRONOME stays due")
TEST_FULL = false
r = give("reward_claimed", "METRONOME", 1, { moneyFallback = 2000 })
check(r == "bag" and bag.METRONOME == 1 and game.save.player.money == 1000,
  "retry gives METRONOME, no money")

-- 4. Money fallback pays once, capped at 999999.
game.save.player.money = 999000
r = give("x_claimed", "NOT_AN_ITEM", 1, { moneyFallback = 2000 })
check(r == "money" and game.save.player.money == 999999, "fallback pays, capped")
r = give("x_claimed", "NOT_AN_ITEM", 1, { moneyFallback = 2000 })
check(r == "already" and game.save.player.money == 999999, "fallback pays once")

print(fails == 0 and "ALL PASS" or (fails .. " FAILED"))
os.exit(fails == 0 and 0 or 1)
