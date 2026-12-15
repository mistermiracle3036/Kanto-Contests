-- move_profiles.lua -- Read-only bridge to kanto_contests move profiles
-- with a small deterministic fallback when kanto_contests is unmounted
-- or does not yet expose Part A's getMoveProfile / isCombo exports.

return function(ctx)
  local mod = ctx.mod
  local M = {}

  -- Tiny deterministic type-to-category fallback table (unmounted safety only).
  local TYPE_TO_CATEGORY = {
    FIRE = "beauty",
    ICE = "beauty",
    WATER = "beauty",
    FAIRY = "beauty",
    ELECTRIC = "cool",
    DRAGON = "cool",
    FLYING = "cool",
    STEEL = "cool",
    NORMAL = "cute",
    GRASS = "cute",
    PSYCHIC_TYPE = "smart",
    PSYCHIC = "smart",
    GHOST = "smart",
    DARK = "smart",
    POISON = "smart",
    BUG = "smart",
    FIGHTING = "tough",
    ROCK = "tough",
    GROUND = "tough",
  }

  -- Explicit high-jam disruption moves (covers Gen 3+ moves like TAUNT,
  -- KNOCK_OFF, SNARL not in Kanto Contests' Gen 1-2 KC_CONTEST_MOVES table).
  local HIGH_JAM_MOVES = {
    TAUNT = 4,
    KNOCK_OFF = 3,
    SCARY_FACE = 3,
    SNARL = 3,
    TORMENT = 3,
    BITE = 3,
    CRUNCH = 4,
    BODY_SLAM = 4,
    EARTHQUAKE = 3,
    HYPER_BEAM = 4,
    OUTRAGE = 4,
    PETAL_DANCE = 4,
    ROCK_SLIDE = 3,
    SCREECH = 3,
    ICY_WIND = 3,
    GLARE = 3,
    HYPNOSIS = 3,
    SLEEP_POWDER = 3,
    SPORE = 3,
  }

  -- Minimal fallback combo pairs for unmounted safety.
  local FALLBACK_COMBOS = {
    CHARM = { GROWL = true, TAIL_WHIP = true, SWEET_KISS = true, REST = true },
    DEFENSE_CURL = { TACKLE = true, ROLLOUT = true },
    HARDEN = { TACKLE = true, TAKE_DOWN = true, DOUBLE_EDGE = true, PROTECT = true },
    LEER = { TACKLE = true, BITE = true, SCRATCH = true, STOMP = true, HORN_ATTACK = true },
    SCARY_FACE = { BITE = true, CRUNCH = true, LEER = true },
    SUNNY_DAY = { EMBER = true, FLAMETHROWER = true, FIRE_BLAST = true, SOLARBEAM = true, FLAME_WHEEL = true },
    RAIN_DANCE = { WATER_GUN = true, BUBBLE = true, BUBBLEBEAM = true, SURF = true, HYDRO_PUMP = true, THUNDER = true },
    GROWTH = { ABSORB = true, MEGA_DRAIN = true, GIGA_DRAIN = true, VINE_WHIP = true, RAZOR_LEAF = true, SOLARBEAM = true },
    FOCUS_ENERGY = { KARATE_CHOP = true, CROSS_CHOP = true, HEADBUTT = true, TAKE_DOWN = true, DOUBLE_EDGE = true },
    SWORDS_DANCE = { CUT = true, SLASH = true, FURY_CUTTER = true, FALSE_SWIPE = true },
    CALM_MIND = { CONFUSION = true, PSYCHIC_M = true, PSYBEAM = true, DREAM_EATER = true, LIGHT_SCREEN = true, REFLECT = true },
    DOUBLE_TEAM = { QUICK_ATTACK = true, AGILITY = true, TELEPORT = true },
    CHARGE = { THUNDERSHOCK = true, THUNDERBOLT = true, THUNDER = true, SPARK = true, THUNDER_WAVE = true },
    POWDER_SNOW = { BLIZZARD = true },
    PECK = { DRILL_PECK = true, FURY_ATTACK = true },
    POUND = { SLAM = true, DOUBLESLAP = true },
    SCRATCH = { SLASH = true, FURY_SWIPES = true },
    SWEET_SCENT = { POISONPOWDER = true, SLEEP_POWDER = true, STUN_SPORE = true },
    REST = { SNORE = true, SLEEP_TALK = true },
  }

  local function kcExports()
    local kc = mod.find("kanto_contests")
    return kc and kc.exports or nil
  end

  local function moveDef(moveId)
    local game = mod.game
    local moves = game and game.data and game.data.moves
    return moves and moveId and moves[moveId] or nil
  end

  local function fallbackProfile(moveId)
    local id = tostring(moveId or ""):upper()
    local def = moveDef(id)
    local kc = kcExports()
    local cat = nil
    -- If kanto_contests is mounted without Part A yet, still honour its live category table.
    if kc and type(kc.categories) == "table" and type(kc.categories[id]) == "string" then
      cat = kc.categories[id]:lower()
    end
    if not cat then
      local mtype = def and def.type and tostring(def.type):upper() or "NORMAL"
      cat = TYPE_TO_CATEGORY[mtype] or "tough"
    end
    local power = def and tonumber(def.power) or 0
    local appeal = 2
    if power >= 90 then
      appeal = 4
    elseif power >= 60 then
      appeal = 3
    elseif power > 0 then
      appeal = 2
    else
      appeal = 2
    end
    local jam = HIGH_JAM_MOVES[id] or 0
    if jam == 0 and def and type(def.effect) == "string" then
      local eff = def.effect
      if eff:find("FLINCH", 1, true) or eff:find("CONFUSE", 1, true)
          or eff:find("TAUNT", 1, true) or eff:find("KNOCK_OFF", 1, true) then
        jam = 3
      elseif eff:find("_DOWN", 1, true) then
        jam = 2
      end
    end
    local combosInto = {}
    if FALLBACK_COMBOS[id] then
      for target in pairs(FALLBACK_COMBOS[id]) do
        combosInto[#combosInto + 1] = target
      end
      table.sort(combosInto)
    end
    local combosFrom = {}
    for starter, targets in pairs(FALLBACK_COMBOS) do
      if targets[id] then combosFrom[#combosFrom + 1] = starter end
    end
    table.sort(combosFrom)
    return {
      category = cat,
      appeal = appeal,
      jam = jam,
      combosInto = combosInto,
      combosFrom = combosFrom,
      source = "fallback",
    }
  end

  function M.getMoveProfile(moveId)
    if type(moveId) ~= "string" or moveId == "" then
      return fallbackProfile("STRUGGLE")
    end
    local id = moveId:upper()
    local kc = kcExports()
    if kc and type(kc.getMoveProfile) == "function" then
      local ok, prof = pcall(kc.getMoveProfile, id)
      if ok and type(prof) == "table" and type(prof.category) == "string" then
        -- Honour explicit Gen 3+ jam overrides when Kanto Contests had no jam entry.
        local jam = tonumber(prof.jam) or 0
        if jam < 3 and HIGH_JAM_MOVES[id] and HIGH_JAM_MOVES[id] >= 3 then
          jam = HIGH_JAM_MOVES[id]
        end
        return {
          category = prof.category:lower(),
          appeal = math.max(1, math.min(6, math.floor(tonumber(prof.appeal) or 2))),
          jam = math.max(0, math.min(6, math.floor(jam))),
          combosInto = type(prof.combosInto) == "table" and prof.combosInto or {},
          combosFrom = type(prof.combosFrom) == "table" and prof.combosFrom or {},
          source = prof.source or "kanto_contests",
        }
      end
    end
    return fallbackProfile(id)
  end

  function M.isCombo(prevMoveId, currMoveId)
    if type(prevMoveId) ~= "string" or type(currMoveId) ~= "string" then
      return false, 0
    end
    local prev, curr = prevMoveId:upper(), currMoveId:upper()
    local kc = kcExports()
    if kc and type(kc.isCombo) == "function" then
      local ok, matched, bonus = pcall(kc.isCombo, prev, curr)
      if ok and type(matched) == "boolean" then
        return matched, matched and (tonumber(bonus) or 2) or 0
      end
    end
    if FALLBACK_COMBOS[prev] and FALLBACK_COMBOS[prev][curr] then
      return true, 2
    end
    return false, 0
  end

  -- Finds the best 2-turn combo pair inside a Pokemon's current moveset (if any).
  function M.findBestComboPair(moves)
    local ids = {}
    for _, m in ipairs(moves or {}) do
      local id = type(m) == "table" and m.id or m
      if type(id) == "string" and id ~= "" then ids[#ids + 1] = id end
    end
    for i = 1, #ids do
      for j = 1, #ids do
        if i ~= j then
          local ok = M.isCombo(ids[i], ids[j])
          if ok then return ids[i], ids[j] end
        end
      end
    end
    return nil, nil
  end

  return M
end
