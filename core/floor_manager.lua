local Bosses = require("core.bosses")

local FloorManager = {}
FloorManager.__index = FloorManager

-- Floor conf
FloorManager.CONFIG = {
    total_floors     = 12,      -- reach the top => escape the casino
    base_target      = 600,     -- target score on floor 1
    growth           = 1.5,     -- multiplier per floor (see get_target)
    -- Target score of every floor (balanced with a bot, see balance_report.md).
    -- Remove it to use  base_target * growth ^ (floor - 1)  instead.
    targets          = { 1000, 1500, 2100, 3000, 4300, 6200, 8800, 12500, 18000, 26000, 38000, 55000 },
    rounds_per_floor = 6,       -- rounds (Farkle turns) allowed per floor
    boss_every       = 3,       -- every 3rd floor is a boss (see bosses.lua for the rules)
    boss_target_mult = 1,       -- on top of the boss's own target_mult
    round_to         = 50,      -- scores are multiples of 50
    target_scale     = 1,       -- difficulty (core/difficulty.lua) multiplies the targets...
    boss_rounds      = 0,       -- ...and adds rounds to boss floors
    endless_growth   = 1.4,     -- Endless mode (after the last floor): target x1.4 per floor

    -- Money paid when a floor is cleared (Balatro style, see compute_payout)
    base_reward      = 5,       -- $ for a normal floor
    boss_reward      = 8,       -- $ for a boss floor
    reward_per_round = 1,       -- $ for every round you did not need
    interest_per     = 5,       -- every $5 you hold earns...
    interest_amount  = 1,       -- ...$1 of interest...
    interest_cap     = 5,       -- ...up to $5 (so money above $25 earns nothing more)
}

function FloorManager.new(player, config)
    local self = setmetatable({}, FloorManager)
    self.player = player
    self.cfg = setmetatable(config or {}, { __index = FloorManager.CONFIG })
    self.floor = 0
    self.state = "idle"  -- idle | playing | game_won | game_lost
    self.endless = false -- true once the player chose to go on after the last floor
    self.boss = nil      -- the boss of the current floor (bosses.lua), nil on a normal floor
    self.bosses = Bosses.plan(math.floor(self.cfg.total_floors / self.cfg.boss_every), self.cfg.boss_ids)
    return self
end

function FloorManager:is_boss(n)
    return n % self.cfg.boss_every == 0
end

-- The boss of floor n (nil on a normal floor)
function FloorManager:boss_of(n)
    if not self:is_boss(n) then return nil end
    local i = math.floor(n / self.cfg.boss_every)
    if not self.bosses[i] then self.bosses[i] = Bosses.random({ 3, 4 }) end      -- Endless: any strong boss
    return self.bosses[i]
end

function FloorManager:get_target(n)
    local c = self.cfg
    local t
    if c.targets and c.targets[n] then t = c.targets[n]
    elseif c.targets then t = c.targets[#c.targets] * c.endless_growth ^ (n - #c.targets)      -- Endless
    else t = c.base_target * (c.growth ^ (n - 1)) end
    t = t * c.target_scale
    local boss = self:boss_of(n)
    if boss then t = t * c.boss_target_mult * (boss.target_mult or 1) end
    return math.floor(t / c.round_to + 0.5) * c.round_to
end

function FloorManager:get_rounds(n)
    local boss = self:boss_of(n)
    return self.cfg.rounds_per_floor + (boss and (boss.rounds or 0) + self.cfg.boss_rounds or 0)
end

-- Base reward of floor n (what the HUD shows as "to earn")
function FloorManager:get_rewards(n)
    local base = self:is_boss(n) and self.cfg.boss_reward or self.cfg.base_reward
    return base + math.max(0, n - self.cfg.total_floors)       -- Endless: +$1 per floor past the last one
end

-- Everything the player earns for clearing the current floor, line by line:
--   { total = n, lines = { { label, amount, kind }, ... } }
-- kind = "base" | "rounds" | "interest" | "joker"
-- Jokers can add a line with `payout = function(ctx) return dollars end`
-- (ctx: player, fm, floor, boss, rounds_left, interest).
function FloorManager:compute_payout()
    local c, p = self.cfg, self.player
    local lines, total = {}, 0
    local function add(label, amount, kind)
        if amount and amount > 0 then
            lines[#lines + 1] = { label = label, amount = amount, kind = kind }
            total = total + amount
        end
    end

    local boss = self:is_boss(self.floor)
    add(boss and "Boss floor cleared" or "Floor cleared", self:get_rewards(self.floor), "base")
    add(("%d round%s left  ($%d each)"):format(self.rounds_left, self.rounds_left == 1 and "" or "s", c.reward_per_round),
        self.rounds_left * c.reward_per_round, "rounds")

    local cap = c.interest_cap + p:perk("interest_cap")
    local interest = math.min(cap, math.floor(p.money / c.interest_per) * c.interest_amount)
    add(("Interest  ($%d per $%d, max $%d)"):format(c.interest_amount, c.interest_per, cap), interest, "interest")

    local ctx = { player = p, fm = self, floor = self.floor, boss = boss,
                  rounds_left = self.rounds_left, interest = interest }
    for _, joker in ipairs(p.jokers) do
        if joker.payout then add(joker.name, joker.payout(ctx, joker), "joker") end
    end
    return { lines = lines, total = total }
end

-- Puts the money of the last payout in the player's wallet (once)
function FloorManager:collect_payout()
    if self.lastPayout and not self.payoutCollected then
        self.player:add_money(self.lastPayout.total)
        self.payoutCollected = true
    end
end

function FloorManager:start_next_floor()
    if self.state == "game_won" or self.state == "game_lost" then
        return false
    end
    self.floor       = self.floor + 1
    self.target      = self:get_target(self.floor)
    self.rounds_left  = self:get_rounds(self.floor) + self.player:perk("extra_rounds")
    self.rounds_total = self.rounds_left      -- fixed for the floor, even if jokers are sold
    self.score       = 0
    self.boss        = self:boss_of(self.floor)
    self.boss_sold0  = self.player.stats.sold        -- Greed boss: a joker sold after this unlocks them
    self.glitch      = nil
    Bosses.roll_glitch(self)
    self.state       = "playing"
    return true
end

-- Dice system calls this with the points banked at the end of a Farkle turn
-- (0 if farkled). Returns "playing" | "floor_cleared" | "game_won" | "game_lost".
function FloorManager:submit_round(points)
    if self.state ~= "playing" then return self.state end
    self.score      = self.score + (points or 0)
    self.rounds_left = self.rounds_left - 1

    if self.score >= self.target then
        return self:_clear_floor()
    elseif self.rounds_left <= 0 then
        self.state = "game_lost"
        self.player:lose()
        return "game_lost"
    end
    return "playing"
end

function FloorManager:_clear_floor()
    self.lastPayout = self:compute_payout()
    self.lastReward = self.lastPayout.total
    self.payoutCollected = false
    self.player:notify("on_floor", self.player)
    self.player.floors_cleared = self.player.floors_cleared + 1

    if self.floor >= self.cfg.total_floors and not self.endless then
        -- the player now chooses: end_run() (escape) or continue_endless() (see main.lua)
        self.state = "game_won"
        return "game_won"
    end
    self.state = "floor_cleared"
    -- main shows the cash-out screen, calls collect_payout(), then the shop
    return "floor_cleared"
end

-- After the last floor: leave the casino with the loot (no cash-out screen)
function FloorManager:end_run()
    self:collect_payout()
    self.player:escape()
end

-- After the last floor: keep climbing. Goes through the normal cash-out screen and shop.
function FloorManager:continue_endless()
    self.endless = true
    self.state = "floor_cleared"
end

return FloorManager
