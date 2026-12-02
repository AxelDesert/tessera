-- Shop logic only (no drawing). Balatro style: ONE screen with
--   * a row of things for sale (jokers, special dice, cards, mixed) that "reroll" restocks, and
--   * booster packs: pay, open it, pick some of the cards inside (packs are not touched by rerolls).
-- The screen is in ui/shop_screen.lua.

local Jokers      = require("core.jokers")
local DiceTypes   = require("core.dice_types")
local Consumables = require("core.consumables")

local Shop = {}
Shop.__index = Shop

Shop.CONFIG = {
    items       = 3,    -- things on sale; the first is always a joker
    packs       = 2,    -- booster packs on sale
    reroll_cost = 5,    -- restocks the things on sale (not the packs)
    price_extra = 0,    -- difficulty: $ added to every price in the row (not the packs)
    -- what the 2nd, 3rd... things on sale are (weights)
    mix         = { joker = 5, die = 2, combo = 2, charm = 2 },
}

-- Booster packs.  kind = what is inside, show = cards in the pack, pick = how many you may take
Shop.PACK_SIZES = {
    { id = "normal", name = "",       price = 4, show = 3, pick = 1, weight = 8 },
    { id = "jumbo",  name = "Jumbo ", price = 6, show = 5, pick = 1, weight = 4 },
    { id = "mega",   name = "Mega ",  price = 8, show = 5, pick = 2, weight = 1 },
}
Shop.PACK_KINDS = {
    joker = { label = "Joker Pack", weight = 4 },
    die   = { label = "Dice Pack",  weight = 3 },
    combo = { label = "Combo Pack", weight = 4 },
    charm = { label = "Charm Pack", weight = 4 },
}
local KIND_ORDER = { "joker", "die", "combo", "charm" }

function Shop.new(player, config)
    local self = setmetatable({}, Shop)
    self.player = player
    self.cfg = setmetatable(config or {}, { __index = Shop.CONFIG })
    self.stock = { items = {}, packs = {} }     -- stock.items[i] = definition, or false once sold
    self:restock()
    self:restock_packs()
    return self
end

---------------------------------------------------------------------------
-- picking things
---------------------------------------------------------------------------
local function weighted(list, weightOf)
    local total = 0
    for _, v in ipairs(list) do total = total + weightOf(v) end
    local r = math.random() * total
    for _, v in ipairs(list) do
        r = r - weightOf(v)
        if r <= 0 then return v end
    end
    return list[#list]
end

-- "joker" | "die" | "combo" | "charm"
function Shop.category(item)
    if item.kind == "die" or item.kind == "combo" or item.kind == "charm" then return item.kind end
    return "joker"
end

-- A joker the player does not own, picked by rarity; `taken` = ids to leave out
function Shop:random_joker(taken)
    local pool = {}
    for _, joker in ipairs(Jokers.LIST) do
        if not self.player:has_joker(joker.id) and not (taken and taken[joker.id]) then pool[#pool + 1] = joker end
    end
    if #pool == 0 then return nil end
    return weighted(pool, function(j) return Jokers.rarity(j).weight end)
end

function Shop:random_of(kind, taken)
    if kind == "joker" then return self:random_joker(taken) end
    if kind == "die" then
        local pool = {}
        for _, d in ipairs(DiceTypes.LIST) do if not (taken and taken[d.id]) then pool[#pool + 1] = d end end
        return pool[math.random(#pool)]
    end
    local list = kind == "combo" and Consumables.COMBO or Consumables.CHARM
    local pool = {}
    for _, c in ipairs(list) do if not (taken and taken[c.id]) then pool[#pool + 1] = c end end
    return pool[math.random(#pool)]
end

function Shop:item_count()
    return self.cfg.items + self.player:perk("extra_offers") + self.player:perk("extra_cards")
end

-- Restocks the row of things on sale
function Shop:restock()
    local list, taken = {}, {}
    local jokers = 1 + self.player:perk("extra_offers")      -- Window Shopper: one more joker
    local kinds = {}
    for k in pairs(self.cfg.mix) do kinds[#kinds + 1] = k end
    table.sort(kinds)
    for i = 1, self:item_count() do
        local kind
        if i <= jokers then kind = "joker"
        elseif i > self.cfg.items + self.player:perk("extra_offers") then kind = math.random(2) == 1 and "combo" or "charm"   -- Newsstand
        else kind = weighted(kinds, function(k) return self.cfg.mix[k] end) end
        local item = self:random_of(kind, taken) or self:random_of("charm", taken)
        taken[item.id] = true
        list[i] = item
    end
    self.stock.items = list
end

function Shop:restock_packs()
    local list = {}
    for i = 1, self.cfg.packs do
        local size = weighted(Shop.PACK_SIZES, function(s) return s.weight end)
        local kind = weighted(KIND_ORDER, function(k) return Shop.PACK_KINDS[k].weight end)
        list[i] = { pack = true, kind = kind, size = size.id, show = size.show, pick = size.pick, price = size.price,
                    name = size.name .. Shop.PACK_KINDS[kind].label }
    end
    self.stock.packs = list
end

-- How many things of the row are still for sale
function Shop:left()
    local n = 0
    for _, item in ipairs(self.stock.items) do if item then n = n + 1 end end
    return n
end

-- Prices after joker perks
function Shop:price(item)
    if item.pack then return item.price end
    local extra = self.cfg.price_extra
    if item.kind == "die" then return item.price + extra end
    if item.kind == "combo" or item.kind == "charm" then
        return math.max(1, item.price - self.player:perk("card_discount")) + extra
    end
    return math.max(1, item.price - self.player:perk("discount")) + extra
end

function Shop:reroll_cost()
    return math.max(0, self.cfg.reroll_cost - self.player:perk("reroll_discount"))
end

-- Is there a free slot for this thing?
function Shop:has_room(item)
    local cat = Shop.category(item)
    if cat == "joker" then return self.player:has_joker_room() end
    if cat == "combo" or cat == "charm" then return self.player:has_consumable_room() end
    return true
end

local NO_ROOM = { joker = "No free joker slot", combo = "No free card slot", charm = "No free card slot" }

-- Puts a thing in the player's hands for free. slot = which die to replace (special dice only)
local function give(player, item, slot)
    local cat = Shop.category(item)
    if cat == "joker" then player:add_joker(item).paid = 1        -- no profit from selling it with a full_sell joker
    elseif cat == "die" then player.dice[slot] = item.id
    else player:add_consumable(item) end
end

-- Checks that `item` can be taken (room, die slot). Returns true, or false + a reason
function Shop:can_take(item, slot)
    local cat = Shop.category(item)
    if not self:has_room(item) then return false, NO_ROOM[cat] end
    if cat == "die" then
        if not slot then return false, "Choose a die" end
        if self.player.dice[slot] == item.id then return false, "That die is already a " .. item.name end
    end
    return true
end

-- Buys the thing at stock.items[index]. Returns true, or false + a reason
function Shop:buy(index, slot)
    local item, player = self.stock.items[index], self.player
    if not item then return false, "Already sold" end
    local ok, err = self:can_take(item, slot)
    if not ok then return false, err end
    local cost = self:price(item)
    if not player:spend_money(cost) then return false, "Not enough money" end
    give(player, item, slot)
    if Shop.category(item) == "joker" then player.jokers[#player.jokers].paid = cost end
    self.stock.items[index] = false
    return true
end

function Shop:reroll()
    if not self.player:spend_money(self:reroll_cost()) then return false, "Not enough money" end
    self.player.stats.rerolls = self.player.stats.rerolls + 1
    self:restock()
    return true
end

---------------------------------------------------------------------------
-- booster packs
---------------------------------------------------------------------------

-- Pays for the pack and opens it. Returns the open pack { pack, choices, picks_left }, or false + a reason
function Shop:open_pack(index)
    local pack = self.stock.packs[index]
    if not pack then return false, "Already opened" end
    if not self.player:spend_money(pack.price) then return false, "Not enough money" end
    self.stock.packs[index] = false
    local choices, taken = {}, {}
    for i = 1, pack.show do
        local item = self:random_of(pack.kind, taken)
        if not item then break end
        taken[item.id] = true
        choices[i] = item
    end
    return { pack = pack, choices = choices, picks_left = pack.pick }
end

-- Takes choice i of an open pack. Returns true, or false + a reason
function Shop:take(open, i, slot)
    local item = open.choices[i]
    if not item then return false, "Already taken" end
    local ok, err = self:can_take(item, slot)
    if not ok then return false, err end
    give(self.player, item, slot)
    open.choices[i] = false
    open.picks_left = open.picks_left - 1
    return true
end

return Shop
