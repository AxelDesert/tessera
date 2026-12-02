-- Boss floors. Every boss changes ONE rule of the floor (some also the target or the rounds).
-- This file is pure data + tiny helpers (no drawing):
--   * floor_manager.lua picks the bosses of a run and reads target_mult / rounds
--   * scoring.lua reads chip_scale
--   * main.lua calls the helpers below at the right moments
--
-- A boss = id, name, desc (shown in the HUD: keep it under ~34 characters), tier, and any of:
--   target_mult   multiplies the floor target
--   rounds        extra rounds (negative = fewer)
--   chip_scale    multiplies the chips that combos give
--   max_scores    the round is banked automatically after this many scores
--   min_dice      every score must use at least this many dice
--   no_repeat     a combo can be scored only once per round
--   no_hot_dice   scoring all six dice ends the round
--   farkle_cost   extra rounds lost on a Farkle
--   round_tax     $ lost at the end of every round
--   bank_cut      fraction of the banked points that is lost
--   bank_cap      a round banks at most this fraction of the floor target
--   no_cards      one-use cards are locked
--   joker_lock    jokers are off until you sell one
--   joker_glitch  one random joker is off for every score (the next one is shown in advance)
--
-- Tiers: bosses of tier 1 / 2 / 3 can appear on the 1st / 2nd / 3rd boss floor, the last boss
-- floor of the run is always tier 4 (the final boss). Each run draws its own bosses.

local Bosses = {}

Bosses.LIST = {
    -- ===== tier 1 (first boss) =====
    { tier = 1, id = "drought",  name = "The Drought",  desc = "One-use cards are locked",      no_cards = true },
    { tier = 1, id = "taxman",   name = "The Tax Man",  desc = "Every round costs you $2",      round_tax = 2 },
    { tier = 1, id = "flint",    name = "The Flint",    desc = "Combos give half their Chips",  chip_scale = 0.5 },

    -- ===== tier 2 =====
    { tier = 2, id = "needle",   name = "The Needle",   desc = "Max 3 scores per round",        max_scores = 3 },
    { tier = 2, id = "eye",      name = "The Eye",      desc = "Each combo scores once a round", no_repeat = true },
    { tier = 2, id = "gambler",  name = "The Gambler",  desc = "A Farkle costs 2 rounds",       farkle_cost = 1 },
    { tier = 2, id = "stickler", name = "The Stickler", desc = "Every score needs 3+ dice",     min_dice = 3 },
    { tier = 2, id = "ceiling",  name = "The Ceiling",  desc = "A round banks 40% of target max", bank_cap = 0.4 },

    -- ===== tier 3 =====
    { tier = 3, id = "greed",    name = "The Greed",    desc = "Jokers off until you sell one", joker_lock = true },
    { tier = 3, id = "glitch",   name = "The Glitch",   desc = "A random joker is off per score", joker_glitch = true },
    { tier = 3, id = "vault",    name = "The Vault",    desc = "Banked points cut by 25%",      bank_cut = 0.25 },
    { tier = 3, id = "cooler",   name = "The Cooler",   desc = "Using all 6 dice ends the round", no_hot_dice = true },

    -- ===== tier 4: final boss =====
    { tier = 4, id = "house",    name = "The House",    desc = "Farkles cost 2 rounds, 4 scores max",
      farkle_cost = 1, max_scores = 4 },
}

local BY_ID = {}
for _, b in ipairs(Bosses.LIST) do BY_ID[b.id] = b end

function Bosses.get(id) return BY_ID[id] end

-- A random boss of one of these tiers (Endless mode)
function Bosses.random(tiers)
    local pool = {}
    for _, b in ipairs(Bosses.LIST) do
        for _, t in ipairs(tiers) do if b.tier == t then pool[#pool + 1] = b end end
    end
    return pool[math.random(#pool)]
end

-- One boss per boss floor of the run. count = number of boss floors; ids = optional fixed list (tests)
function Bosses.plan(count, ids)
    local plan = {}
    for i = 1, count do
        if ids and ids[i] then
            plan[i] = BY_ID[ids[i]]
        else
            local tier = (i == count) and 4 or math.min(i, 3)
            local pool = {}
            for _, b in ipairs(Bosses.LIST) do if b.tier == tier then pool[#pool + 1] = b end end
            plan[i] = pool[math.random(#pool)]
        end
    end
    return plan
end

---------------------------------------------------------------------------
-- rule helpers (boss may be nil: then nothing is restricted)
---------------------------------------------------------------------------

-- Is this selection allowed?  entries = Combos.evaluate(...), used = { [combo id] = true } this round
-- Returns true, or false + the reason
function Bosses.check_selection(boss, entries, size, used)
    if not boss then return true end
    if boss.min_dice and size < boss.min_dice then
        return false, ("%s: every score needs %d+ dice"):format(boss.name, boss.min_dice)
    end
    if boss.no_repeat then
        for _, e in ipairs(entries) do
            if used[e.id] then return false, ("%s: %s was already scored this round"):format(boss.name, e.label) end
        end
    end
    return true
end

-- Does this boss restrict which selections are allowed? (then a Farkle needs a real search)
function Bosses.restricts_selection(boss)
    return boss ~= nil and (boss.min_dice ~= nil or boss.no_repeat ~= nil)
end

-- What a bank is worth after the boss took its share. Returns points, and a short note when it changed
function Bosses.bank_value(boss, points, target)
    if not boss or points <= 0 then return points end
    local out = points
    if boss.bank_cap then out = math.min(out, math.floor(target * boss.bank_cap)) end
    if boss.bank_cut then out = math.floor(out * (1 - boss.bank_cut)) end
    if out < points then return out, ("%s: -%d"):format(boss.name, points - out) end
    return out
end

-- Must the round end now? (scores = scores made this round, allKept = all six dice are used)
function Bosses.forces_bank(boss, scores, allKept)
    if not boss then return false end
    if boss.max_scores and scores >= boss.max_scores then return true, boss.name .. ": last score of the round" end
    if boss.no_hot_dice and allKept then return true, boss.name .. ": no hot dice" end
    return false
end

-- Extra rounds a Farkle costs, and money lost when a round ends
function Bosses.farkle_cost(boss) return boss and boss.farkle_cost or 0 end
function Bosses.round_tax(boss) return boss and boss.round_tax or 0 end

function Bosses.cards_locked(boss) return boss ~= nil and boss.no_cards == true end

-- Jokers: is the joker in this slot switched off right now?  (fm = FloorManager)
function Bosses.joker_off(fm, slot)
    local b = fm and fm.boss
    if not b then return false end
    if b.joker_lock and fm.player.stats.sold <= (fm.boss_sold0 or 0) then return true end
    if b.joker_glitch and fm.glitch == slot then return true end
    return false
end

-- glitch boss: pick which joker is off for the next score
function Bosses.roll_glitch(fm)
    local b = fm and fm.boss
    if b and b.joker_glitch and #fm.player.jokers > 0 then
        fm.glitch = math.random(#fm.player.jokers)
    else
        fm.glitch = nil
    end
end

local OFF = { id = "_off", name = "(off)", kind = "utility", desc = "Switched off" }

-- The jokers as scoring should see them: switched-off ones are inert stand-ins in the same slot
function Bosses.scoring_jokers(fm)
    local list = fm.player.jokers
    if not fm.boss or not (fm.boss.joker_lock or fm.boss.joker_glitch) then return list end
    local out = {}
    for i, j in ipairs(list) do out[i] = Bosses.joker_off(fm, i) and OFF or j end
    return out
end

return Bosses
