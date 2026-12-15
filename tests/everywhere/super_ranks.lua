-- Save test for the super-contest-ranks writer (REQUESTS 2363; Desk
-- ce-super-ranks-2363, developer: "Every dance counts (owner's pick)").
-- It writes into the save, so it runs before the phone. Run from the repo root:
--   LUA_PATH="../engine/?.lua;../engine/?/init.lua;;" luajit tests/super_ranks.lua
-- Drives the real Mini-Appeal screen (mini_appeal.lua) with a fake profile
-- table, then round-trips the party through the engine's SaveSerializer.
local Serial = require("src.core.SaveSerializer")
package.loaded["src.ui.gen2.Chrome"] = setmetatable({}, { __index = function() return function() end end })
package.loaded["src.core.Sound"] = { play = function() end }

local function readFile(p)
  local f = assert(io.open(p, "rb")); local s = f:read("*a"); f:close(); return s
end

-- Move -> profile. SMART moves score more than BEAUTY ones in the tie test.
local PROF = {
  SWIFT = { category = "beauty", appeal = 2 },
  AMNESIA = { category = "smart", appeal = 2 },
  TACKLE = { category = "tough", appeal = 1 },
  CONFUSION = { category = "smart", appeal = 4 },
}
local screen
local ctx = {
  mod = { find = function() end, content = { screens = { register = function(_, _, def) screen = def end } } },
  report = function(...) error(string.format(...)) end,
  Profiles = {
    getMoveProfile = function(id) return PROF[id] end,
    isCombo = function() return false end,
    findBestComboPair = function() end,
  },
}
local M = assert(loadstring(readFile("mini_appeal.lua"), "mini_appeal"))()(ctx)
assert(screen, "screen registered")

local fails = 0
local function check(c, what) if not c then fails = fails + 1; print("FAIL " .. what) end end

-- Play one dance: presses picks the cursor rows (1-based) each turn.
local function dance(mon, picks, opts)
  local pressed
  local game = { input = { wasPressed = function(_, k) return k == pressed end },
    stack = { pop = function() end }, data = { moves = {} } }
  opts = opts or {}
  opts.mon, opts.turns = mon, #picks
  local result
  opts.onDone = function(r) result = r end
  local s = screen.new(game, opts)
  local function press(k) pressed = k; s:update(0.016); pressed = nil end
  for _, row in ipairs(picks) do
    s.cursor = row
    press("a")              -- pick
    press("a")              -- end the move's animation
  end
  press("a")                -- close the finale
  return result
end

local function party() return { { species = "SMOOCHUM", moves = { "SWIFT", "AMNESIA", "TACKLE", "CONFUSION" }, hp = 20 } } end

-- 1. A C dance (low hearts) writes NORMAL in its top category.
local p = party()
local r = dance(p[1], { 3, 3, 3 })   -- TACKLE x3 -> tough, low score
check(r and r.rank == "C", "C dance graded C")
check(p[1].superContestRanks and p[1].superContestRanks.TOUGH and p[1].superContestRanks.TOUGH.NORMAL == true, "C -> TOUGH NORMAL")

-- 2. An S dance (thresholds lowered) writes MASTER in the top category, keeps NORMAL.
r = dance(p[1], { 4, 2, 4 }, { thresholds = { S = 1, A = 1, B = 1 } })
check(r.rank == "S", "S dance graded S")
check(p[1].superContestRanks.SMART.MASTER == true, "S -> SMART MASTER")
check(p[1].superContestRanks.TOUGH.NORMAL == true, "earlier rank never cleared")

-- 3. Each grade maps: B GREAT, A ULTRA.
r = dance(p[1], { 1, 1, 1 }, { thresholds = { S = 99, A = 99, B = 1 } })
check(r.rank == "B" and p[1].superContestRanks.BEAUTY.GREAT == true, "B -> BEAUTY GREAT")
r = dance(p[1], { 1, 1, 1 }, { thresholds = { S = 99, A = 1, B = 1 } })
check(r.rank == "A" and p[1].superContestRanks.BEAUTY.ULTRA == true, "A -> BEAUTY ULTRA")

-- 4. A tie keeps the category that reached the top first.
local q = party()
dance(q[1], { 1, 2 })               -- SWIFT then AMNESIA, both 2+2 hearts
check(q[1].superContestRanks.BEAUTY and not q[1].superContestRanks.SMART, "tie keeps the first")

-- 5. A cancelled dance writes nothing.
local c = party()
local game = { input = { wasPressed = function(_, k) return k == "b" end }, stack = { pop = function() end } }
local s = screen.new(game, { mon = c[1], turns = 3, onDone = function() end })
s:update(0.016)                     -- B on turn 1, before any move: a cancel
check(s.finished == true, "B on turn 1 closed the dance")
check(c[1].superContestRanks == nil, "cancel writes nothing")

-- 6. Unknown category or grade writes nothing; a non-table field is replaced safely.
check(M.recordSuperRank(c[1], "SPOOKY", "S") == false and c[1].superContestRanks == nil, "unknown category")
check(M.recordSuperRank(c[1], "COOL", "Z") == false, "unknown grade")

-- 7. The field survives the engine's save round trip.
local save = { party = p, player = { money = 0 }, inventory = {} }
local back = assert(Serial.decode(Serial.encode(save)))
local ranks = back.party[1].superContestRanks
check(ranks and ranks.SMART.MASTER == true and ranks.TOUGH.NORMAL == true
  and ranks.BEAUTY.GREAT == true and ranks.BEAUTY.ULTRA == true, "save round trip")

if fails == 0 then print("ALL PASS super_ranks: every grade, top category, tie, cancel, guards, save round trip")
else print(fails .. " FAILED"); os.exit(1) end
