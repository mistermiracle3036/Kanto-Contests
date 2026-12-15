-- mini_appeal.lua -- Standalone 3-Turn Overworld Mini-Appeal Engine (runMiniAppeal)
--
-- Compact 160x144 Gen 2 screen using Chrome (engine/src/ui/gen2/Chrome.lua)
-- and optional Trainer Journey pokemonOverworldArt sprite stepping/spinning.
-- Runs cleanly with 1..4 moves (including 1-move Magikarp) and with or without
-- kanto_contests / trainer_journey mounted.

return function(ctx)
  local mod = ctx.mod
  local Profiles = ctx.Profiles
  local report = ctx.report

  local Chrome = require("src.ui.gen2.Chrome")
  local Sound = require("src.core.Sound")

  local M = {}

  local CAT_TAG = {
    cool = "COO",
    beauty = "BEA",
    cute = "CUT",
    smart = "SMT",
    tough = "TGH",
  }

  local SPIN_FACINGS = { "down", "left", "up", "right" }

  local function playSfx(game, name)
    if not (game and game.data) then return end
    pcall(Sound.play, game.data, name)
  end

  local function moveDisplayName(game, moveId)
    local def = game and game.data and game.data.moves and game.data.moves[moveId]
    local raw = (def and def.name) or tostring(moveId or "STRUGGLE"):gsub("_", " ")
    raw = tostring(raw):upper()
    if #raw > 10 then raw = raw:sub(1, 10) end
    return raw
  end

  local function monMoves(mon)
    local out = {}
    for _, m in ipairs((mon and mon.moves) or {}) do
      local id = type(m) == "table" and m.id or m
      if type(id) == "string" and id ~= "" then
        out[#out + 1] = id
      end
    end
    if #out == 0 then out[1] = "STRUGGLE" end
    return out
  end

  local function resolvePartnerSprite(game, mon)
    if not (game and mon) then return nil end
    local tj = mod.find("trainer_journey")
    local art = tj and tj.exports and tj.exports.pokemonOverworldArt
    if not (type(art) == "table" and type(art.resolve) == "function"
        and type(art.createSprite) == "function") then
      return nil
    end
    local okR, rec = pcall(art.resolve, mon, game)
    if not (okR and rec) then return nil end
    local okS, sprite = pcall(art.createSprite, rec, { size = "original", locomotionVersion = 1 })
    if okS and sprite then return sprite end
    return nil
  end

  local function categoryMatches(cat, themeCats)
    if type(themeCats) ~= "table" then return false end
    local lc = tostring(cat or ""):lower()
    for _, want in ipairs(themeCats) do
      if tostring(want):lower() == lc then return true end
    end
    return false
  end

  -- super-contest-ranks (exchange/CONTRACTS.md; REQUESTS 2363). Developer,
  -- Desk ce-super-ranks-2363: "Every dance counts (owner's pick)": every
  -- finished dance, on the Pokemon that danced, grade C/B/A/S = NORMAL/GREAT/
  -- ULTRA/MASTER, in the category that scored most that dance. A SET: a rank
  -- is never cleared. Kanto Ribbons reads it ungated, so nothing checks for it.
  local SUPER_CATEGORIES = { COOL = true, BEAUTY = true, CUTE = true, SMART = true, TOUGH = true }
  local SUPER_RANK = { C = "NORMAL", B = "GREAT", A = "ULTRA", S = "MASTER" }
  function M.recordSuperRank(mon, category, grade)
    local rank = SUPER_RANK[grade]
    if type(mon) ~= "table" or not SUPER_CATEGORIES[category] or not rank then return false end
    if type(mon.superContestRanks) ~= "table" then mon.superContestRanks = {} end
    if type(mon.superContestRanks[category]) ~= "table" then mon.superContestRanks[category] = {} end
    mon.superContestRanks[category][rank] = true
    return true
  end

  local function computeRank(score, thresholds)
    thresholds = thresholds or { S = 18, A = 14, B = 10 }
    if score >= (thresholds.S or 18) then return "S" end
    if score >= (thresholds.A or 14) then return "A" end
    if score >= (thresholds.B or 10) then return "B" end
    return "C"
  end

  mod.content.screens:register("ContestEverywhereMiniAppeal", {
    new = function(game, opts)
      opts = opts or {}
      local mon = opts.mon
      if not mon and game and game.save and game.save.party then
        for _, m in ipairs(game.save.party) do
          if m and not m.isEgg and (m.hp or 0) > 0 then mon = m; break end
        end
        mon = mon or game.save.party[1]
      end

      local moves = monMoves(mon)
      local theme = opts.theme or { name = "GRACE", categories = { "beauty", "smart" } }
      local maxTurns = math.max(1, math.floor(tonumber(opts.turns) or 3))
      local comboStart, comboEnd
      if opts.highlightCombo then
        comboStart, comboEnd = Profiles.findBestComboPair(moves)
      end

      local state = {
        isOpaque = false,
        game = game,
        opts = opts,
        mon = mon,
        moves = moves,
        theme = theme,
        maxTurns = maxTurns,
        turn = 1,
        cursor = 1,
        score = (tonumber(opts.bonusHearts) or 0) + (tonumber(opts.sympathyBonus) or 0),
        combosHit = 0,
        prevMove = nil,
        comboStart = comboStart,
        comboEnd = comboEnd,
        phase = "pick", -- "pick" | "anim" | "done"
        animTimer = 0,
        animStep = 0,
        lastLine1 = "Pick a move!",
        lastLine2 = "Theme: " .. tostring(theme.name or "GRACE"),
        emoteKind = nil,
        sprite = resolvePartnerSprite(game, mon),
        facingIdx = 1,
        bounceOffset = 0,
        finished = false,
        catScore = {},
        topCat = nil,
      }

      local function finishScreen(cancelled)
        if state.finished then return end
        state.finished = true
        if game and game.stack then game.stack:pop() end
        local rank = computeRank(state.score, opts.thresholds)
        if cancelled ~= true then M.recordSuperRank(state.mon, state.topCat, rank) end
        if type(opts.onDone) == "function" then
          local ok, err = pcall(opts.onDone, {
            rank = rank,
            score = state.score,
            combos = state.combosHit,
            theme = theme.name,
            cancelled = cancelled == true,
          })
          if not ok then report("MINI APPEAL DONE\n%s", tostring(err)) end
        end
      end

      function state:update(dt)
        local input = game and game.input
        if not input then return end

        if self.phase == "anim" then
          self.animTimer = self.animTimer + (dt or 0.016)
          local step = math.floor(self.animTimer / 0.14)
          if step ~= self.animStep then
            self.animStep = step
            self.facingIdx = (step % #SPIN_FACINGS) + 1
            self.bounceOffset = (step % 2 == 0) and -3 or 0
          end
          if self.animTimer >= 0.85 or input:wasPressed("a") then
            self.bounceOffset = 0
            self.facingIdx = 1
            self.emoteKind = nil
            if self.turn >= self.maxTurns then
              self.phase = "done"
              local rank = computeRank(self.score, opts.thresholds)
              self.lastLine1 = ("FINALE! RANK %s"):format(rank)
              self.lastLine2 = ("Total: %d hearts"):format(self.score)
              playSfx(game, "Sfx_Item")
            else
              self.turn = self.turn + 1
              self.phase = "pick"
            end
          end
          return
        end

        if self.phase == "done" then
          if input:wasPressed("a") or input:wasPressed("b") then
            finishScreen(false)
          end
          return
        end

        -- phase == "pick"
        if input:wasPressed("up") then
          self.cursor = self.cursor - 1
          if self.cursor < 1 then self.cursor = #self.moves end
          playSfx(game, "Sfx_ReadText2")
        elseif input:wasPressed("down") then
          self.cursor = self.cursor + 1
          if self.cursor > #self.moves then self.cursor = 1 end
          playSfx(game, "Sfx_ReadText2")
        elseif input:wasPressed("a") then
          local moveId = self.moves[self.cursor]
          local prof = Profiles.getMoveProfile(moveId)
          local gained = prof.appeal or 2
          local matched = categoryMatches(prof.category, self.theme.categories)
          if matched then gained = gained + 2 end
          if self.turn == 1 and (tonumber(opts.firstMoveBonus) or 0) > 0 then
            gained = gained + math.floor(tonumber(opts.firstMoveBonus))
          end
          local isCmb, cmbBonus = Profiles.isCombo(self.prevMove, moveId)
          if isCmb then
            gained = gained + (cmbBonus or 2)
            self.combosHit = self.combosHit + 1
          end
          -- Repeat penalty only if the Pokemon has more than 1 move (Magikarp-safe).
          if #self.moves > 1 and self.prevMove == moveId then
            gained = math.max(1, gained - 1)
          end
          self.score = self.score + gained
          self.prevMove = moveId
          -- super-contest-ranks: hearts per contest category, and the
          -- category that first reached the top total (ties keep the earlier).
          local cat = tostring(prof.category or ""):upper()
          if SUPER_CATEGORIES[cat] then
            self.catScore[cat] = (self.catScore[cat] or 0) + gained
            if not self.topCat or self.catScore[cat] > (self.catScore[self.topCat] or 0) then
              self.topCat = cat
            end
          end

          if isCmb then
            self.lastLine1 = "COMBO APPEAL!"
            self.lastLine2 = ("+%d hearts!"):format(gained)
            self.emoteKind = "heart"
            playSfx(game, "Sfx_GetEgg")
          elseif matched then
            self.lastLine1 = "HARMONY MATCH!"
            self.lastLine2 = ("+%d hearts!"):format(gained)
            self.emoteKind = "happy"
            playSfx(game, "Sfx_SwitchPokemon")
          else
            self.lastLine1 = moveDisplayName(game, moveId) .. "!"
            self.lastLine2 = ("+%d hearts"):format(gained)
            self.emoteKind = "happy"
            playSfx(game, "Sfx_SwitchPokemon")
          end
          self.phase = "anim"
          self.animTimer = 0
          self.animStep = 0
        elseif input:wasPressed("b") then
          -- Allow clean exit on turn 1 if cancelled; otherwise finish with current score.
          finishScreen(self.turn == 1 and self.prevMove == nil)
        end
      end

      local function drawPanel()
        -- Top header box (rows 0..2): Theme, Turn, Hearts
        Chrome.box(0, 0, 20, 3)
        local hdr = ("%s T%d/%d H:%d"):format(
          tostring(state.theme.name or "GRACE"):sub(1, 7),
          state.turn, state.maxTurns, state.score)
        Chrome.print(hdr:sub(1, 18), 1, 1)

        -- Middle stage box (rows 3..9): Partner sprite + emote + feedback
        Chrome.box(0, 3, 20, 7)
        local sx, sy = 16, 40 + (state.bounceOffset or 0)
        if state.sprite and type(state.sprite.draw) == "function" then
          local facing = SPIN_FACINGS[state.facingIdx] or "down"
          local stepFrame = (state.phase == "anim") and ((state.animStep % 2) == 1) or false
          love.graphics.setColor(1, 1, 1, 1)
          pcall(state.sprite.draw, state.sprite, sx, sy, facing, stepFrame)
        else
          -- Clean fallback marker if trainer_journey pokemonOverworldArt is absent.
          Chrome.print("*", 2, 5)
        end

        -- Emote bubble above sprite during appeal animation (uses World emoteImages if loaded)
        if state.emoteKind then
          local world = mod.world and mod.world.overworld and mod.world:overworld()
          local emImg = world and world.emoteImages and world.emoteImages[state.emoteKind]
          if emImg then
            love.graphics.setColor(1, 1, 1, 1)
            love.graphics.draw(emImg, sx, sy - 16)
          else
            Chrome.print(state.emoteKind == "heart" and "!!" or "!", 2, 4)
          end
        end

        -- Stage status lines (right of sprite, cols 5..18 = 14 chars max)
        Chrome.print(tostring(state.lastLine1 or ""):sub(1, 14), 5, 5)
        Chrome.print(tostring(state.lastLine2 or ""):sub(1, 14), 5, 7)

        -- Bottom move picker box (rows 10..17): 4 move rows + legend
        Chrome.box(0, 10, 20, 8)
        if state.phase == "done" then
          Chrome.print("Press A to finish", 1, 13)
          return
        end

        for i = 1, math.min(4, #state.moves) do
          local moveId = state.moves[i]
          local prof = Profiles.getMoveProfile(moveId)
          local ty = 11 + (i - 1)
          if i == state.cursor and state.phase == "pick" then
            Chrome.cursor(1, ty, false)
          end
          local tag = CAT_TAG[prof.category] or "TGH"
          local isCmb = Profiles.isCombo(state.prevMove, moveId)
          local prepMark = (state.comboStart == moveId or state.comboEnd == moveId)
          local badge = isCmb and "!" or (prepMark and "+" or " ")
          local rowText = ("%-10s %s%d%s"):format(
            moveDisplayName(game, moveId), tag, prof.appeal or 2, badge)
          Chrome.print(rowText:sub(1, 17), 2, ty)
        end

        -- Highlighted move detail on row 16
        local selId = state.moves[state.cursor]
        local selProf = Profiles.getMoveProfile(selId)
        local detail
        if Profiles.isCombo(state.prevMove, selId) then
          detail = "COMBO! +2 BONUS"
        elseif categoryMatches(selProf.category, state.theme.categories) then
          detail = "MATCH! +2 HARMONY"
        elseif state.comboStart == selId and state.prevMove == nil then
          detail = "PREP: COMBO START"
        else
          detail = ("CAT:%s  APL:%d"):format(
            tostring(selProf.category or "tough"):upper(), selProf.appeal or 2)
        end
        Chrome.print(detail:sub(1, 18), 1, 16)
      end

      function state:draw()
        Chrome.withClip(drawPanel)
      end

      function state:drawWidescreen(winW, winH)
        Chrome.withPanel(winW, winH, 0.1, 0.1, 0.12, drawPanel)
      end

      return state
    end,
  })

  function M.runMiniAppeal(opts)
    opts = opts or {}
    local game = opts.game or mod.game
    if not (game and game.stack) then
      if type(opts.onDone) == "function" then
        opts.onDone({ rank = "C", score = 0, combos = 0, cancelled = true })
      end
      return false, "no game stack"
    end
    mod.ui.push(game, "ContestEverywhereMiniAppeal", opts)
    return true
  end

  return M
end
