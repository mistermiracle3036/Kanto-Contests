-- Contest Everywhere, folded into kanto_contests (0.37.81, 2026-12-15): the
-- two mods ship as one from this version on.
--
-- The Contest Everywhere layer (everywhere/init.lua and the four modules
-- beside it) is contest_everywhere 0.1.8 as it shipped. This file hands it a
-- `mod` proxy so it can run inside kanto_contests with nothing the player sees
-- changing:
--
--  * SAVE. contest_everywhere kept its state in mod.save, i.e.
--    save.modData.contest_everywhere (engine/src/mods/Loader.lua:1640-1654;
--    Game2:adoptSave makes save.modData the backing, src/core/Game2.lua:223-234,
--    and the Gen 2 save keeps buckets of mods that are not loaded). Here every
--    key is stored as "ce_<key>" in kanto_contests' own bucket, so it can never
--    meet a kanto_contests key ("schema" exists in both). The first time the
--    layer touches its save with a save loaded, everything in the old bucket
--    is copied in once (old values win over the defaults a title-screen
--    game.ready may already have written) and "ce_migrated" is set. The old
--    bucket itself is left exactly as it was.
--  * NEVER BOTH. While the old contest_everywhere mod is still loaded,
--    mod.find("contest_everywhere") is non-nil (Loader.lua:1737-1746: nil when
--    absent, disabled or failed) and every event listener and hook of the layer
--    stands down (a hook passes straight to next_). The screen registry errors
--    on a duplicate id (src/mods/Registry.lua:99-108), so the layer's screen is
--    registered as "KantoContestsMiniAppeal" instead of the old
--    "ContestEverywhereMiniAppeal"; the screen is never saved and no other mod
--    names it.
--  * mod:read is rooted at everywhere/, so the layer's own paths
--    ("mini_appeal.lua", "lib/item_overflow.lua") are unchanged.
--
-- Keys other mods read under the old id are kept: Trainer Journey's
-- accomplishment owner "contest_everywhere" and the lean/heart reason strings
-- stay as written in ecrut_quest.lua / viewer_overlay.lua / mini_appeal.lua, so
-- a quest stage already claimed stays claimed.
return function(mod)
  local OLD_ID = "contest_everywhere"
  local PREFIX = "ce_"
  local DIR = "everywhere/"
  local SCREENS = { ContestEverywhereMiniAppeal = "KantoContestsMiniAppeal" }

  local function inert()
    return mod.find(OLD_ID) ~= nil
  end

  local function migrate()
    if mod.save:get(PREFIX .. "migrated", false) == true then return end
    local game = mod.game
    local save = game and game.save
    local data = save and save.modData
    if type(data) ~= "table" then return end
    local old = data[OLD_ID]
    if type(old) == "table" then
      for k, v in pairs(old) do
        if type(k) == "string" then mod.save:set(PREFIX .. k, v) end
      end
    end
    mod.save:set(PREFIX .. "migrated", true)
  end

  local save = {
    get = function(_, key, default)
      migrate()
      return mod.save:get(PREFIX .. key, default)
    end,
    set = function(_, key, value)
      migrate()
      mod.save:set(PREFIX .. key, value)
    end,
  }

  local events = setmetatable({
    on = function(_, name, callback, priority)
      return mod.events:on(name, function(...)
        if inert() then return end
        return callback(...)
      end, priority)
    end,
  }, { __index = mod.events })

  local hooks = setmetatable({
    wrap = function(_, name, callback, priority)
      return mod.hooks:wrap(name, function(next_, ...)
        if inert() then return next_(...) end
        return callback(next_, ...)
      end, priority)
    end,
  }, { __index = mod.hooks })

  local screens = setmetatable({
    register = function(_, id, def, ...)
      return mod.content.screens:register(SCREENS[id] or id, def, ...)
    end,
  }, { __index = mod.content.screens })
  local content = setmetatable({ screens = screens }, { __index = mod.content })

  local ui = setmetatable({
    push = function(game, id, ...)
      return mod.ui.push(game, SCREENS[id] or id, ...)
    end,
  }, { __index = mod.ui })

  local proxy = setmetatable({
    save = save,
    events = events,
    hooks = hooks,
    content = content,
    ui = ui,
    read = function(_, path) return mod:read(DIR .. path) end,
  }, { __index = mod })

  -- If the old mod is back for a session, its own bucket moves on again; let
  -- the next session without it copy that newer state in once more.
  mod.events:on("save.loaded", function()
    if inert() then mod.save:set(PREFIX .. "migrated", false) end
  end)

  local src = assert(mod:read(DIR .. "init.lua"), "missing everywhere/init.lua")
  local owns = assert((loadstring or load)(src, "@" .. mod.id .. "/everywhere/init.lua"))()(proxy)

  -- Merge the layer's owns into kanto_contests' table (main.lua sets it first).
  if type(owns) == "table" then
    local mine = mod.exports.owns
    if type(mine) ~= "table" then
      mine = {}
      mod.exports.owns = mine
    end
    for kind, list in pairs(owns) do
      local into = mine[kind]
      if type(into) ~= "table" then
        into = {}
        mine[kind] = into
      end
      for _, v in ipairs(list) do into[#into + 1] = v end
    end
  end

  return { inert = inert, migrate = migrate, prefix = PREFIX, oldId = OLD_ID }
end
