-- The two TESTING.md cases the delivered tests did not cover (REQUESTS 2158):
--   1. a 1-move Magikarp (SPLASH only) runs the 3-turn Mini-Appeal: no crash, no repeat
--      penalty on a 1-move Pokemon, a clean Rank C finish (TESTING.md section 5 step 1);
--   2. a reload in the middle of the ritual: kimono_state stays "prep", nothing is paid,
--      the Elder restarts it cleanly, and a finished dance then pays TM124 exactly once
--      (TESTING.md section 6 step 1).
-- Run from the repo root:
--   LUA_PATH="../engine/?.lua;../engine/?/init.lua;;" luajit tests/ritual_reload.lua

package.loaded["src.ui.gen2.Chrome"] = setmetatable({}, { __index = function() return function() end end })
package.loaded["src.core.Sound"] = { play = function() end }

local fails = 0
local function check(cond, what)
  print((cond and "PASS " or "FAIL ") .. what)
  if not cond then fails = fails + 1 end
end
local function chunk(p)
  local f = assert(io.open(p, "rb")); local s = f:read("*a"); f:close()
  return assert(loadstring(s, "@" .. p))()
end

-- ---------------------------------------------------------------- 1. Magikarp
do
  local screen
  local mod = {
    id = "contest_everywhere",
    game = { data = { moves = { SPLASH = { type = "NORMAL", effect = "EFFECT_SPLASH" } } } },
    find = function() return nil end,
    content = { screens = { register = function(_, name, def) screen = def end } },
    ui = { push = function() end },
  }
  local ctx = { mod = mod, report = function(...) error(string.format(...)) end }
  ctx.Profiles = chunk("move_profiles.lua")(ctx)
  chunk("mini_appeal.lua")(ctx)
  check(screen ~= nil, "Mini-Appeal screen registers")

  local pressed
  local game = mod.game
  game.input = { wasPressed = function(_, k) return k == pressed end }
  game.stack = { pop = function() end }
  local result
  local karp = { species = "MAGIKARP", hp = 20, moves = { { id = "SPLASH" } } }
  local s = screen.new(game, { mon = karp, turns = 3, onDone = function(r) result = r end })
  check(#s.moves == 1 and s.moves[1] == "SPLASH", "Magikarp has the one move SPLASH")

  local gains = {}
  local ok, err = pcall(function()
    for turn = 1, 3 do
      local before = s.score
      pressed = "a"; s:update(0.016)        -- pick SPLASH
      gains[turn] = s.score - before
      check(s.phase == "anim", "turn " .. turn .. " plays its appeal")
      pressed = "a"; s:update(0.016)        -- skip the animation
    end
    check(s.phase == "done", "after 3 turns the appeal is done")
    pressed = "a"; s:update(0.016)          -- close the finale
  end)
  check(ok, "no error driving a 1-move Pokemon" .. (ok and "" or (": " .. tostring(err))))
  check(gains[1] and gains[1] >= 1 and gains[2] == gains[1] and gains[3] == gains[1],
    ("no repeat penalty on a 1-move Pokemon (gains %s/%s/%s)"):format(
      tostring(gains[1]), tostring(gains[2]), tostring(gains[3])))
  check(result and result.cancelled == false and result.rank == "C" and result.combos == 0,
    "finishes cleanly at Rank C with no combo")
end

-- ---------------------------------------------------------------- 2. Reload
local store = {}
local gives, appeals, texts = {}, {}, {}

local function boot()
  local handlers = {}
  local mod = {
    id = "contest_everywhere",
    save = {
      get = function(_, k, d) if store[k] == nil then return d end return store[k] end,
      set = function(_, k, v) store[k] = v end,
    },
    game = { save = { party = { { species = "MAGIKARP", hp = 20, moves = { { id = "SPLASH" } } } } } },
    events = { on = function(_, name, fn) handlers[name] = fn end },
    world = { overworld = function() return nil end },
    find = function() return nil end,
  }
  local Core = {
    journeyApi = function() return nil end,
    facePlayer = function() end,
    ensureActor = function() end,
    queueText = function(t, cb) texts[#texts + 1] = t; if cb then cb() end return true end,
    choose = function(_, yes) yes(); return true end,
    payMoney = function(n) return n end,
    giveItemOnce = function(flag, item, n)
      if store[flag] == true then return "already" end
      store[flag] = true
      gives[#gives + 1] = item .. "x" .. n
      return "bag"
    end,
  }
  local MiniAppeal = { runMiniAppeal = function(o) appeals[#appeals + 1] = o; return true end }
  chunk("ecrut_quest.lua")({ mod = mod, Core = Core, MiniAppeal = MiniAppeal, report = error })
  return function()
    handlers["world.interacted"]({ kind = "npc",
      target = { def = { runtime = true, owner = "contest_everywhere", name = "CE_KIMONO_ELDER" } } })
  end
end

local talk = boot()
talk()
check(store.kimono_state == "prep" and #appeals == 1, "talking to the Elder starts prep and the appeal")
-- The player quits mid-appeal: onDone never runs. Reload = same save, fresh module.
local snap = {}
for k, v in pairs(store) do snap[k] = v end
store = snap
check(store.kimono_state == "prep", "after the reload kimono_state is still prep")
check(store.reward_claimed ~= true and #gives == 0, "no reward paid for the unfinished ritual")

texts = {}
talk = boot()
local ok = pcall(talk)
check(ok and #appeals == 2, "the Elder restarts the ritual cleanly after the reload")
check(texts[1] and texts[1]:find("meant to wound", 1, true) ~= nil, "the restart opens with the Elder's ask")

-- Finish this time at Rank A: TM124 once, and never again after another reload.
appeals[2].onDone({ rank = "A", score = 15, combos = 1, cancelled = false })
check(store.kimono_state == "shrine_done", "a finished dance resolves the shrine")
local tmCount = 0
for _, g in ipairs(gives) do if g:find("TM_FEATHER_DANCE", 1, true) then tmCount = tmCount + 1 end end
check(tmCount == 1 and store.reward_claimed == true, "TM124 paid once")
snap = {}
for k, v in pairs(store) do snap[k] = v end
store = snap
texts = {}
talk = boot()
talk()
appeals[#appeals].onDone({ rank = "A", score = 15, combos = 1, cancelled = false })
tmCount = 0
for _, g in ipairs(gives) do if g:find("TM_FEATHER_DANCE", 1, true) then tmCount = tmCount + 1 end end
check(tmCount == 1, "a second dance after another reload pays no second TM124")

print(fails == 0 and "ALL PASS" or (fails .. " FAILED"))
os.exit(fails == 0 and 0 or 1)
