-- Regression test for REQUESTS 1884: 0.1.2 passed the labels where the
-- engine's ChoiceBox wants its callback, and crashed on talk. This drives the
-- REAL engine ChoiceBox through Core.choose. Folded into kanto_contests
-- (0.37.81): run from everywhere/, with LUA_PATH on the engine:
--   cd everywhere && LUA_PATH="<engine>/?.lua;<engine>/?/init.lua;;" luajit ../tests/everywhere/choice_box.lua

love = love or { graphics = setmetatable({}, { __index = function() return function() end end }) }
package.loaded["src.core.GameVersion"] = { generation = function() return 2 end }
package.loaded["src.mods.Runtime"] = { reportError = function() end }
package.loaded["src.core.Sound"] = { playPress = function() end }

local function readFile(p)
  local f = assert(io.open(p, "rb")); local s = f:read("*a"); f:close(); return s
end

local stack = {}
local pressed
local game = {
  data = { items = {} }, save = { player = { money = 0 } },
  input = { wasPressed = function(_, k) return k == pressed end },
  stack = {
    push = function(_, s) stack[#stack + 1] = s end,
    pop = function() stack[#stack] = nil end,
  },
}
local noop
noop = setmetatable({}, { __index = function() return noop end,
  __call = function() return true end })
local mod = {
  id = "contest_everywhere", path = "contest_everywhere", exports = {},
  save = { get = function(_, _, d) return d end, set = function() end },
  game = game, log = noop, events = noop, hooks = noop, content = noop, world = noop,
  find = function() return nil end,
  read = function(_, p) return readFile(p) end,
}
assert(loadfile("init.lua"))()(mod)

local fails = 0
local function check(cond, what)
  print((cond and "PASS " or "FAIL ") .. what)
  if not cond then fails = fails + 1 end
end

-- Core is not exported: find the table holding Core.choose among the
-- upvalues of the exported functions.
local function findCore()
  for _, fn in pairs(mod.exports.contest_everywhere) do
    if type(fn) == "function" then
      for i = 1, 60 do
        local n, v = debug.getupvalue(fn, i)
        if not n then break end
        if type(v) == "table" and type(v.choose) == "function" then return v end
      end
    end
  end
end
local Core = findCore()
check(Core ~= nil, "found Core.choose")
if not Core then os.exit(1) end

local function run(labels, key)
  local got
  stack = {}
  local ok, err = pcall(Core.choose, labels,
    function() got = "first" end, function() got = "second" end)
  check(ok, "choose(" .. table.concat(labels, "/") .. ") pushes without error "
    .. (ok and "" or tostring(err)))
  local box = stack[#stack]
  check(box and box.labels and box.labels[1] == labels[1], "labels reach the engine box")
  check(box and box.tx + 2 + #labels[2] <= box.tx + box.tw - 1 and box.tx + box.tw <= 20,
    "longest label fits inside the box on screen")
  pressed = key
  for _ = 1, 40 do if box and stack[#stack] == box then box:update(1 / 60) end; pressed = nil end
  return got
end

check(run({ "YES", "NO" }, "a") == "first", "A on the first row runs the first branch")
check(run({ "SHRINE", "DOOR COVER" }, "b") == "second", "B runs the second branch")
check(run({ "GO LIVE", "LATER" }, "a") == "first", "GO LIVE starts the match")
check(#stack == 0, "the box pops itself")

-- Every two-option box goes through Core.choose: no other file builds one.
for _, f in ipairs({ "ecrut_quest.lua", "viewer_overlay.lua", "mini_appeal.lua" }) do
  check(not readFile(f):find("ChoiceBox%.new%("), f .. " has no raw ChoiceBox.new")
end

print(fails == 0 and "ALL PASS" or (fails .. " FAILED"))
os.exit(fails == 0 and 0 or 1)
