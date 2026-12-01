-- daycare_keep_fields.lua -- a Pokemon keeps every mod's fields through a Day-Care stay.
--
-- MASTER: gen1recomp-work/exchange/shared/daycare_keep_fields.lua (owner: the Checker, REQUESTS 1223).
-- Copy this file into your mod BYTE FOR BYTE (e.g. lib/daycare_keep_fields.lua) and call install() once at
-- load. Never edit your copy; ask the Checker to change the master. Any mod that writes its own fields on a
-- Pokemon (Shadow Pokemon, JQP, Kanto Contests, Ribbons, Snag ...) should carry it; several copies loaded
-- at once install ONE wrap between them, so carrying it costs nothing when another mod already does.
--
-- ENGINE FACT (engine v0.4.0, read 2026-11-30): src/core/gen2/Breeding.lua Breeding.withdraw (:864-908)
-- rebuilds the POKEMON with Mon.new from dvs, moves, item, happiness and nickname, then copies the caught
-- data and OT back. Every other field on the deposited Pokemon -- every field a mod wrote -- is dropped.
-- Vanilla RetrieveBreedmon copies the stored struct back whole (engine/pokemon/move_mon.asm:805).
--
-- WHAT IT DOES: wraps Breeding.withdraw. After the engine's own withdraw succeeds, every field the deposited
-- Pokemon had that the rebuilt one does NOT have is copied across (tables are shared, not deep-copied: the
-- old Pokemon is gone). A field the engine set on the rebuilt Pokemon is never overwritten, so the engine's
-- level, experience, stats, moves, HP and PP stand. `status` is never copied: the Day-Care heals.
-- Gen 2 only (Gold, Silver, Crystal); on any other generation install() does nothing.
--
-- USE
--   local KeepFields = <load this file the way your mod loads its other files>
--   KeepFields.install()

local KeepFields = {}

local NEVER = { status = true }      -- HealPartyMon clears it on purpose

function KeepFields.carry(old, rebuilt)
  if type(old) ~= "table" or type(rebuilt) ~= "table" then return 0 end
  local n = 0
  for k, v in pairs(old) do
    if rebuilt[k] == nil and not NEVER[k] then
      rebuilt[k] = v
      n = n + 1
    end
  end
  return n
end

function KeepFields.install()
  local ok, Breeding = pcall(require, "src.core.gen2.Breeding")
  if not ok or type(Breeding) ~= "table" or type(Breeding.withdraw) ~= "function"
      or type(Breeding.side) ~= "function" then
    return false
  end
  -- stash-originals: every copy, from every mod, wraps the ENGINE's withdraw, never another copy's wrap
  Breeding._keepFieldsOriginals = Breeding._keepFieldsOriginals or { withdraw = Breeding.withdraw }
  local original = Breeding._keepFieldsOriginals.withdraw
  Breeding.withdraw = function(data, save, which, ...)
    local okS, slot = pcall(Breeding.side, save, which)
    local old = okS and type(slot) == "table" and slot.mon or nil
    local r1, r2, r3 = original(data, save, which, ...)
    if r1 == true and type(r2) == "table" and old ~= nil and old ~= r2 then
      pcall(KeepFields.carry, old, r2)
    end
    return r1, r2, r3
  end
  return true
end

return KeepFields
