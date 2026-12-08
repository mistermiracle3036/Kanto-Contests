-- daycare_keep_fields.lua -- a Pokemon keeps every mod's fields through a Day-Care stay.
--
-- MASTER: gen1recomp-work/exchange/shared/daycare_keep_fields.lua (owner: the Checker, REQUESTS 1223).
-- Copy this file into your mod BYTE FOR BYTE (e.g. lib/daycare_keep_fields.lua) and call install() once at
-- load. Never edit your copy; ask the Checker to change the master. Any mod that writes its own fields on a
-- Pokemon (Shadow Pokemon, JQP, Kanto Contests, Ribbons, Snag ...) should carry it; several copies loaded
-- at once install ONE wrap between them, so carrying it costs nothing when another mod already does.
--
-- REVISION 5 (2026-12-08, REQUESTS 2343; findings 1 and 4 of REQUESTS 2241, reproduced and the rule tested by
--   ChatGPT order 99 with the real Shadow code): Shadow's five move fields are one GROUP, decided once. When the
--   rebuilt Pokemon has table-valued shadowRealMoves AND shadowMoveIds (Shadow's own withdraw wrap ran under
--   this one), the rebuilt five stand together; otherwise (Shadow not loaded during the withdrawal) the
--   deposited five are carried, so a Shadow Pokemon no longer loses its hidden moves when it is purified later.
--   Rev 4 always kept the rebuilt values, which were nil when Shadow was off, and left shadowMoves out, so the
--   public list lagged the move the Day-Care taught until a reload.
-- REVISION 4 (2026-12-02, REQUESTS 1433): Shadow Pokemon's three move-list fields join WITHDRAW_SETS, so the
--   move the Day-Care taught survives when Shadow's own withdraw wrap sits under this one.
-- REVISION 3 (2026-12-02, REQUESTS 1433): rev 2 read Breeding from package.loaded, which is empty inside a mod's
--   sandbox, and crashed on the first withdraw in the real engine. The module install() required is passed in.
-- REVISION 2 (2026-12-02, REQUESTS 1410 and 1424, outside reviews checked against engine v0.4.8):
--   * the old Pokemon's fields now WIN, except the few a withdrawal really changes (WITHDRAW_SETS). Rev 1
--     copied only fields the rebuilt Pokemon lacked, so trained stat exp (statExp, which Mon.new sets to
--     zeros), PKRS, and any field a mod's own Mon.new wrap stamps fresh (an ability, a lock) were lost.
--   * stats are recomputed with the KEPT stat exp at the new level, as vanilla's CalcMonStats does.
--   * a second copy, or a reload, no longer replaces a wrap another mod put on top of this one.
--
-- ENGINE FACT (engine v0.4.8, read 2026-12-02): src/core/gen2/Breeding.lua Breeding.withdraw (:857-901)
-- rebuilds the POKEMON with Mon.new (src/battle/gen2/Mon.lua:517) from dvs, moves, item, happiness and
-- nickname, then copies the caught data and OT back. Every other field is dropped, and statExp and pokerus
-- come back zero. Vanilla RetrieveBreedmon copies the stored struct back whole
-- (engine/pokemon/move_mon.asm:805) and then recomputes level, experience and stats.
--
-- WHAT IT DOES: wraps Breeding.withdraw. After the engine's own withdraw succeeds, every field of the
-- deposited Pokemon is put back on the rebuilt one (tables are shared, not deep-copied: the old Pokemon is
-- gone), except WITHDRAW_SETS, which the engine's values keep: level, experience, stats, HP, moves (with
-- any move learned in the Day-Care and full PP) and status (the Day-Care heals). Gen 2 only (Gold, Silver,
-- Crystal); on any other generation install() does nothing.
--
-- USE
--   local KeepFields = <load this file the way your mod loads its other files>
--   KeepFields.install()

local KeepFields = {}

-- what the withdrawal itself changes; everything else the deposited Pokemon had stands
local WITHDRAW_SETS = {
  level = true, experience = true, stats = true, hp = true, maxHp = true, moves = true, status = true,
}

-- Shadow Pokemon's move lists follow `moves` as ONE group (rev 5): kept from the rebuilt Pokemon only when
-- Shadow's own withdraw wrap rebuilt them (with the move the Day-Care taught), else carried from the deposit
local SHADOW_GROUP = {
  shadowRealMoves = true, shadowMovesShown = true, shadowMoveIds = true, shadowMoves = true,
  shadowPurifiedMoves = true,
}

function KeepFields.carry(old, rebuilt)
  if type(old) ~= "table" or type(rebuilt) ~= "table" then return 0 end
  -- decided before the loop, so the result does not depend on pairs() order
  local shadowRebuilt = type(rebuilt.shadowRealMoves) == "table" and type(rebuilt.shadowMoveIds) == "table"
  local n = 0
  for k, v in pairs(old) do
    local keep = WITHDRAW_SETS[k] or (shadowRebuilt and SHADOW_GROUP[k])
    if not keep and rebuilt[k] ~= v then
      rebuilt[k] = v
      n = n + 1
    end
  end
  return n
end

-- the kept stat exp counts again, as CalcMonStats (b=TRUE) does after RetrieveBreedmon; HP stays full
function KeepFields.restat(data, mon)
  local okM, Mon = pcall(require, "src.battle.gen2.Mon")
  if not okM or type(Mon) ~= "table" or type(Mon.stats) ~= "function" then return false end
  local def = type(data) == "table" and type(data.pokemon) == "table" and data.pokemon[mon.species] or nil
  if type(def) ~= "table" or type(mon.statExp) ~= "table" then return false end
  local stats = Mon.stats(def.baseStats, mon.dvs, mon.level, mon.statExp)
  if type(stats) ~= "table" or type(stats.hp) ~= "number" then return false end
  mon.stats, mon.maxHp, mon.hp = stats, stats.hp, stats.hp
  return true
end

-- Breeding is passed in, never read from package.loaded: a mod's sandboxed require returns the module while
-- package.loaded does not hold it (rev 2 crashed on the first withdraw in the real engine, REQUESTS 1433)
local function makeWrap(Breeding, inner)
  return function(data, save, which, ...)
    local okS, slot = pcall(function() return Breeding.side(save, which) end)
    local old = okS and type(slot) == "table" and slot.mon or nil
    local r1, r2, r3 = inner(data, save, which, ...)
    if r1 == true and type(r2) == "table" and old ~= nil and old ~= r2 then
      pcall(KeepFields.carry, old, r2)
      pcall(KeepFields.restat, data, r2)
    end
    return r1, r2, r3
  end
end

function KeepFields.install()
  local ok, Breeding = pcall(require, "src.core.gen2.Breeding")
  if not ok or type(Breeding) ~= "table" or type(Breeding.withdraw) ~= "function"
      or type(Breeding.side) ~= "function" then
    return false
  end
  local st = Breeding._keepFieldsState
  if st and Breeding.withdraw == st.wrap then
    -- ours is on top: refresh it over the same inner function (a reload picks up this code)
    st.wrap = makeWrap(Breeding, st.inner)
  elseif st and st.wrap then
    -- another mod has wrapped on top of ours: replacing Breeding.withdraw would drop their wrap
    return true
  else
    -- first install: wrap whatever is there now, so a wrap installed before us is kept
    st = { inner = Breeding.withdraw }
    st.wrap = makeWrap(Breeding, st.inner)
    Breeding._keepFieldsState = st
  end
  Breeding.withdraw = st.wrap
  return true
end

return KeepFields
