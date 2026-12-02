-- Difficulties (pure data). Each one ADDS to the previous ones, like Balatro's stakes.
-- Clearing floor 12 on a difficulty unlocks the next one (Settings.data.cleared_difficulty).
--
--   target_scale   multiplies every floor target
--   boss_rounds    rounds added to boss floors (negative = fewer)
--   start_money    money at the start of a run (default 4)
--   interest_cap   interest limit (default 5)
--   reroll_cost    shop reroll price (default 5)
--   price_extra    $ added to every price in the shop (not the packs)
--
-- A later difficulty replaces a value of an earlier one (target_scale 1.2 becomes 1.4).

local Difficulty = {}

Difficulty.LIST = {
    { id = "normal",    name = "Normal",    desc = "The casino as it is" },
    { id = "hard",      name = "Hard",      desc = "Targets +20%",
      target_scale = 1.2 },
    { id = "cruel",     name = "Cruel",     desc = "Boss floors give one round less",
      boss_rounds = -1 },
    { id = "brutal",    name = "Brutal",    desc = "Start with $0, max interest $3, reroll $7",
      start_money = 0, interest_cap = 3, reroll_cost = 7 },
    { id = "nightmare", name = "Nightmare", desc = "Targets +40%, shop prices +$1",
      target_scale = 1.4, price_extra = 1 },
}

function Difficulty.count() return #Difficulty.LIST end

-- Merged rules of difficulty n (1 = Normal): { target_scale, boss_rounds, ... }
function Difficulty.rules(n)
    local rules = { target_scale = 1, boss_rounds = 0, start_money = 4, interest_cap = 5, reroll_cost = 5, price_extra = 0 }
    for i = 1, math.max(1, math.min(n or 1, #Difficulty.LIST)) do
        for k, v in pairs(Difficulty.LIST[i]) do
            if rules[k] ~= nil then rules[k] = v end
        end
    end
    return rules
end

-- Config tables for FloorManager.new / Shop.new
function Difficulty.configs(n)
    local r = Difficulty.rules(n)
    return {
        fm = { target_scale = r.target_scale, boss_rounds = r.boss_rounds, interest_cap = r.interest_cap },
        shop = { reroll_cost = r.reroll_cost, price_extra = r.price_extra },
        money = r.start_money,
    }
end

function Difficulty.get(n) return Difficulty.LIST[math.max(1, math.min(n or 1, #Difficulty.LIST))] end

return Difficulty
