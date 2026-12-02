-- Shop screen (drawing + clicks), Balatro style: one page.
--   left   the things on sale (jokers, special dice, cards) + Reroll
--   right  booster packs: buy one, it opens, pick the cards you want
--   bottom your jokers and cards (click a joker to sell it, drag it to reorder)
-- The rules are in core/shop.lua. Buttons get their rectangle while drawing, so draw() and
-- mousepressed() always agree on where things are.

local Theme     = require("ui.theme")
local Button    = require("ui.button")
local JokerBar  = require("ui.joker_bar")
local Fx        = require("ui.fx")
local Screen    = require("ui.screen")
local DiceBoard = require("ui.dice_board")
local DiceTypes = require("core.dice_types")
local Shop      = require("core.shop")
local CardFrames = require("ui.card_frames")
local ConsumableBar = require("ui.consumable_bar")

local ShopScreen = {}
ShopScreen.__index = ShopScreen

local CARD_W, CARD_H, GAP, BTN_H = 270, 350, 20, 58
local PACK_W, PACK_H = 220, 350

-- pack colors: body, shade, and what the card on the front looks like
local PACK = {
    joker = { body = { 0.86, 0.26, 0.28 }, shade = { 0.62, 0.16, 0.20 }, style = "joker" },
    die   = { body = { 0.18, 0.58, 0.40 }, shade = { 0.10, 0.38, 0.28 }, style = "die" },
    combo = { body = { 0.20, 0.45, 0.88 }, shade = { 0.12, 0.28, 0.62 }, style = "combo" },
    charm = { body = { 0.62, 0.30, 0.78 }, shade = { 0.40, 0.18, 0.54 }, style = "charm" },
}
local INK = { 0.12, 0.15, 0.24 }

function ShopScreen.new(shop, player, reward)
    local self = setmetatable({}, ShopScreen)
    self.shop, self.player, self.reward = shop, player, reward
    self.notice = ""
    self.nextButton = Button.new("Next floor  [SPACE]", "button")
    self.rerollButton = Button.new("Reroll", "button_red")
    self.buyButtons, self.packButtons = {}, {}
    for i = 1, 5 do self.buyButtons[i] = Button.new("Buy", "button_orange") end
    for i = 1, 4 do self.packButtons[i] = Button.new("Open", "button_orange") end
    self.cancelButton = Button.new("Cancel  [ESC]", "button_red")
    self.skipButton = Button.new("Skip  [ESC]", "button_red")
    self.hideButton = Button.new("My jokers  [J]", "chips")        -- hides the pack so you can sell / reorder
    self.resumeButton = Button.new("Back to the pack  [J]", "button_orange")
    self.hidden = false
    self.placing = nil          -- { index = item index } or { choice = pack choice }: picking the die to replace
    self.open = nil             -- the pack being opened: { pack, choices, picks_left }
    self.t = 0
    return self
end

function ShopScreen:update(dt) self.t = self.t + dt end

---------------------------------------------------------------------------
-- drawing
---------------------------------------------------------------------------

-- A sealed booster pack: crimped foil ends, a fan of cards on the front
local function drawPack(pack, x, y, w, h, lift, t)
    local c = PACK[pack.kind]
    y = y - lift
    love.graphics.setColor(0, 0, 0, 0.3)
    love.graphics.rectangle("fill", x + 5, y + 8, w, h, 10, 10)
    -- foil body
    love.graphics.setColor(INK)
    love.graphics.rectangle("fill", x - 4, y - 4, w + 8, h + 8, 12, 12)
    love.graphics.setColor(c.body)
    love.graphics.rectangle("fill", x, y, w, h, 8, 8)
    love.graphics.setColor(c.shade)
    love.graphics.rectangle("fill", x, y + h * 0.55, w, h * 0.45, 8, 8)
    love.graphics.rectangle("fill", x, y + h * 0.55, w, 20)
    -- diagonal shine
    love.graphics.setColor(1, 1, 1, 0.12)
    love.graphics.polygon("fill", x + w * 0.1, y, x + w * 0.35, y, x + w * 0.05, y + h * 0.45, x, y + h * 0.45)
    -- crimped ends
    love.graphics.setColor(INK)
    for k = 0, math.floor(w / 14) do
        love.graphics.rectangle("fill", x + k * 14, y, 7, 8)
        love.graphics.rectangle("fill", x + k * 14 + 7, y + h - 8, 7, 8)
    end
    -- fan of three cards
    local cx, cy = x + w / 2, y + h * 0.40
    for i = -1, 1 do
        love.graphics.push()
        love.graphics.translate(cx + i * 38, cy + math.abs(i) * 10)
        love.graphics.rotate(i * 0.22 + math.sin(t * 2 + i) * 0.02)
        if c.style == "die" then
            DiceBoard.drawDie(i == 0 and "ruby" or "sapphire", 4 + i, 0, 0, 0, 0.34)
        else
            CardFrames.draw(c.style, -42, -58, 84, 116, c.style == "joker" and 76 or 76, { 0.9, 0.9, 0.9 })
        end
        love.graphics.pop()
    end
    -- name and contents
    local f = Theme.fonts
    love.graphics.setFont(f.small)
    love.graphics.setColor(0, 0, 0, 0.5)
    Theme.printf(pack.name, x + 1, y + h * 0.66 + 2, w, "center")
    love.graphics.setColor(1, 1, 1, 1)
    Theme.printf(pack.name, x, y + h * 0.66, w, "center")
    love.graphics.setColor(1, 1, 1, 0.8)
    Theme.printf(("Pick %d of %d"):format(pack.pick, pack.show), x, y + h * 0.66 + 36, w, "center")
    -- stars for the bigger packs
    local stars = pack.size == "mega" and 2 or pack.size == "jumbo" and 1 or 0
    love.graphics.setColor(Theme.colors.gold)
    for s = 1, stars do
        local sx, sy = x + w / 2 + (s - (stars + 1) / 2) * 34, y + h - 36
        love.graphics.polygon("fill", sx, sy - 12, sx + 4, sy - 4, sx + 12, sy - 4, sx + 6, sy + 2, sx + 8, sy + 11, sx, sy + 5, sx - 8, sy + 11, sx - 6, sy + 2, sx - 12, sy - 4, sx - 4, sy - 4)
    end
end

function ShopScreen:drawStock(x, y, w)
    local shop = self.shop
    local items = shop.stock.items
    local n = #items
    local rowW = w - (self.shop.cfg.packs * PACK_W + (self.shop.cfg.packs - 1) * GAP) - 60
    local cw = math.min(CARD_W, (rowW - (n - 1) * GAP) / n)
    self.itemsX, self.itemsW = x, n * cw + (n - 1) * GAP
    local mx, my = Screen.mouse()
    for i = 1, n do
        local cx = x + (i - 1) * (cw + GAP)
        local item, btn = items[i], self.buyButtons[i]
        if item then
            local over = mx >= cx and mx <= cx + cw and my >= y and my <= y + CARD_H
            JokerBar.drawCard(item, cx, y - (over and 8 or 0), cw, CARD_H, true)
            btn.label = "Buy  $" .. shop:price(item)
            btn.enabled = shop:has_room(item) and self.player:can_afford(shop:price(item))
            btn:setRect(cx, y + CARD_H + 12, cw, BTN_H)
            btn:draw()
        else
            Theme.box(cx, y, cw, CARD_H, "inset")
            love.graphics.setFont(Theme.fonts.normal)
            Theme.color("dim", 0.6)
            Theme.printf("SOLD", cx, y + CARD_H / 2 - 20, cw, "center")
            btn:setRect(-1, -1, 0, 0)   -- not clickable
        end
    end
    return cw
end

function ShopScreen:drawPacks(x, y, w)
    local shop = self.shop
    local packs = shop.stock.packs
    local mx, my = Screen.mouse()
    local px = x + w - (#packs * PACK_W + (#packs - 1) * GAP)
    love.graphics.setFont(Theme.fonts.small)
    Theme.color("dim")
    Theme.printf("Booster packs", px, y - 40, #packs * PACK_W + (#packs - 1) * GAP, "center")
    for i = 1, #packs do
        local cx = px + (i - 1) * (PACK_W + GAP)
        local pack, btn = packs[i], self.packButtons[i]
        if pack then
            local over = mx >= cx and mx <= cx + PACK_W and my >= y and my <= y + PACK_H
            drawPack(pack, cx, y, PACK_W, PACK_H, over and 8 or 0, self.t + i)
            btn.label = "Open  $" .. pack.price
            btn.enabled = self.player:can_afford(pack.price)
            btn:setRect(cx, y + PACK_H + 12, PACK_W, BTN_H)
            btn:draw()
        else
            Theme.box(cx, y, PACK_W, PACK_H, "inset")
            love.graphics.setFont(Theme.fonts.normal)
            Theme.color("dim", 0.6)
            Theme.printf("OPENED", cx, y + PACK_H / 2 - 20, PACK_W, "center")
            btn:setRect(-1, -1, 0, 0)
        end
    end
    self.packsX = px
end

function ShopScreen:draw(x, y, w)
    local f = Theme.fonts
    local shop, player = self.shop, self.player

    love.graphics.setFont(f.big)
    Theme.color("gold")
    Theme.printf("SHOP", x, y - 14, w, "center")
    love.graphics.setFont(f.small)
    Theme.color("good")
    Theme.printf(("Floor cleared!  +$%d"):format(self.reward), x + w - 420, y + 6, 410, "right")
    for i = 1, 6 do DiceBoard.drawDie(player.dice[i], i, x + 40 + (i - 1) * 60, y + 24, 0, 0.25) end

    local y1 = y + 104
    self:drawStock(x, y1, w)
    self:drawPacks(x, y1, w)

    -- reroll under the things on sale, next floor under the packs
    local ry = y1 + CARD_H + BTN_H + 36
    self.rerollButton.label = ("Reroll  $%d"):format(shop:reroll_cost())
    self.rerollButton.enabled = player:can_afford(shop:reroll_cost())
    self.rerollButton:setRect(x, ry, math.min(420, self.itemsW), 66)
    self.rerollButton:draw()
    local pw = (#shop.stock.packs) * PACK_W + (#shop.stock.packs - 1) * GAP
    self.nextButton:setRect(self.packsX, ry, pw, 66)
    self.nextButton:draw()

    -- what the player owns
    local by = 826
    love.graphics.setFont(f.small)
    if self.notice ~= "" then
        Theme.color("gold")
        Theme.printf(self.notice, x, by - 44, w, "center")
    else
        Theme.color("dim")
        Theme.printf("Your jokers  (click to sell, drag to reorder)", x, by - 44, w - 510, "center")
        Theme.printf("Your cards  (click to use)", x + w - 490, by - 44, 490, "center")
    end
    JokerBar.draw(player, x, by, w - 510)
    ConsumableBar.draw(player, x + w - 490, by, 490)
end

-- Open pack and "Which die do you replace?" on top of everything
function ShopScreen:drawOverlay()
    local f, player = Theme.fonts, self.player
    local mx, my = Screen.mouse()

    if self.open and self.hidden then
        -- the pack is put aside: sell or reorder jokers, then come back
        self.resumeButton:setRect(Screen.SIDEBAR_W + (Screen.W - Screen.SIDEBAR_W) / 2 - 220, 690, 440, 64)
        self.resumeButton:draw()
    elseif self.open then
        local open = self.open
        love.graphics.setColor(0, 0, 0, 0.78)
        Screen.fill()
        local n = #open.choices
        local cw = math.min(280, (1300 - (n - 1) * GAP) / n)
        local ch = 380
        local w, h = n * cw + (n - 1) * GAP + 120, 640
        local x, y = Screen.SIDEBAR_W + (Screen.W - Screen.SIDEBAR_W - w) / 2, (Screen.H - h) / 2 - 20
        Theme.panel(x, y, w, h)
        love.graphics.setFont(f.normal)
        Theme.color("gold")
        Theme.printf(open.pack.name, x, y + 20, w, "center")
        love.graphics.setFont(f.small)
        Theme.color("dim")
        Theme.printf(open.picks_left == 1 and "Choose 1" or ("Choose " .. open.picks_left), x, y + 70, w, "center")
        self.choiceRects = {}
        for i = 1, n do
            local item = open.choices[i]
            local cx, cy = x + 60 + (i - 1) * (cw + GAP), y + 130
            local r = { x = cx, y = cy, w = cw, h = ch }
            self.choiceRects[i] = r
            if item then
                local over = not self.placing and mx >= r.x and mx <= r.x + r.w and my >= r.y and my <= r.y + r.h
                JokerBar.drawCard(item, cx, cy - (over and 12 or 0), cw, ch, true)
                love.graphics.setFont(f.small)
                Theme.color(over and "gold" or "dim")
                Theme.printf("[" .. i .. "]  Take", cx, cy + ch + 14, cw, "center")
            else
                Theme.box(cx, cy, cw, ch, "inset")
                love.graphics.setFont(f.small)
                Theme.color("dim", 0.6)
                Theme.printf("TAKEN", cx, cy + ch / 2 - 17, cw, "center")
            end
        end
        if self.notice ~= "" then
            love.graphics.setFont(f.small)
            Theme.color("gold")
            Theme.printf(self.notice, x, y + h - 126, w, "center")
        end
        self.skipButton:setRect(x + w / 2 - 320, y + h - 86, 300, 62)
        self.skipButton:draw()
        self.hideButton:setRect(x + w / 2 + 20, y + h - 86, 300, 62)
        self.hideButton:draw()
    end

    if self.placing then
        local item = self.placing.item
        love.graphics.setColor(0, 0, 0, 0.75)
        Screen.fill()
        local w, h = 1240, 480
        local x, y = Screen.SIDEBAR_W + (Screen.W - Screen.SIDEBAR_W - w) / 2, (Screen.H - h) / 2
        Theme.panel(x, y, w, h)
        love.graphics.setFont(f.normal)
        Theme.color("gold")
        Theme.printf("Replace which die with the " .. item.name .. "?", x, y + 22, w, "center")
        love.graphics.setFont(f.small)
        Theme.color("dim")
        Theme.printf(item.desc, x, y + 70, w, "center")
        self.dieRects = {}
        for i = 1, 6 do
            local cx, cy = x + w / 2 + (i - 3.5) * 196, y + 220
            local r = { x = cx - 90, y = cy - 90, w = 180, h = 220 }
            self.dieRects[i] = r
            local over = mx >= r.x and mx <= r.x + r.w and my >= r.y and my <= r.y + r.h
            DiceBoard.drawDie(over and item.id or player.dice[i], i, cx, cy - (over and 10 or 0), 0, 0.8)
            love.graphics.setFont(f.small)
            Theme.color(over and "gold" or "text")
            Theme.printf((DiceTypes.get(player.dice[i]).name:gsub(" Die", "")) .. "  [" .. i .. "]", cx - 98, cy + 92, 196, "center")
        end
        self.cancelButton:setRect(x + w / 2 - 150, y + h - 96, 300, 66)
        self.cancelButton:draw()
    end
end

---------------------------------------------------------------------------
-- actions
---------------------------------------------------------------------------
function ShopScreen:burst(x, y)
    Fx.burst(x, y, Theme.colors.gold, 30, 480)
    Fx.play("joker")
end

-- slot = the die being replaced (special dice only)
function ShopScreen:place(slot)
    local p = self.placing
    local ok, err
    if p.index then ok, err = self.shop:buy(p.index, slot)
    else ok, err = self.shop:take(self.open, p.choice, slot) end
    self.notice = ok and "" or err
    if ok then self:burst(Screen.W / 2 + Screen.SIDEBAR_W / 2, Screen.H / 2) end
    self.placing = nil
    self:afterTake(ok)
end

-- A pack closes by itself when every pick was made
function ShopScreen:afterTake(ok)
    if ok and self.open and self.open.picks_left <= 0 then self.open = nil end
end

function ShopScreen:choose(i)
    local open = self.open
    local item = open.choices[i]
    if not item then return end
    if Shop.category(item) == "die" then
        self.notice = ""
        self.placing = { choice = i, item = item }
        return
    end
    local ok, err = self.shop:take(open, i)
    self.notice = ok and "" or (err .. (err:find("slot") and "  -  press J to sell something first" or ""))
    if ok then
        local r = self.choiceRects[i]
        self:burst(r.x + r.w / 2, r.y + r.h / 2)
        if Shop.category(item) == "joker" then JokerBar.trigger(#self.player.jokers) end
    else
        Fx.play("unpick")
    end
    self:afterTake(ok)
end

-- Returns true when the key was used (the pack and the die picker take the keyboard)
function ShopScreen:keypressed(key)
    local n = tonumber(key)
    if self.placing then
        if key == "escape" then self.placing = nil
        elseif n and n >= 1 and n <= 6 then self:place(n) end
        return true
    end
    if self.open then
        if key == "j" then self.hidden = not self.hidden
        elseif self.hidden then return true
        elseif key == "escape" then self.open, self.notice = nil, ""
        elseif n and n >= 1 and n <= #self.open.choices then self:choose(n) end
        return true
    end
    return false
end

-- Click while the pack or the die picker is open; true when one was open
function ShopScreen:overlayPressed(mx, my)
    if self.placing then
        if self.cancelButton:hit(mx, my) then self.placing = nil return true end
        for i, r in ipairs(self.dieRects or {}) do
            if mx >= r.x and mx <= r.x + r.w and my >= r.y and my <= r.y + r.h then self:place(i) break end
        end
        return true
    end
    if self.open and self.hidden then
        if self.resumeButton:hit(mx, my) then self.hidden = false return true end
        return false                                    -- your jokers and cards
    end
    if self.open then
        if self.hideButton:hit(mx, my) then self.hidden = true self.notice = "" return true end
        if self.skipButton:hit(mx, my) then self.open, self.notice = nil, "" return true end
        for i, r in ipairs(self.choiceRects or {}) do
            if mx >= r.x and mx <= r.x + r.w and my >= r.y and my <= r.y + r.h then self:choose(i) break end
        end
        return true
    end
    return false
end

-- Returns "next" when the player wants to leave the shop
function ShopScreen:mousepressed(mx, my)
    if self.open then return end                        -- a pack is waiting: finish or skip it first
    if self.nextButton:hit(mx, my) then return "next" end
    local shop = self.shop

    if self.rerollButton:hit(mx, my) then
        local ok, err = shop:reroll()
        self.notice = ok and "" or err
        if ok then Fx.play("coin") end
        return
    end

    for i, btn in ipairs(self.packButtons) do
        local pack = shop.stock.packs[i]
        if pack and btn:hit(mx, my) then
            local open, err = shop:open_pack(i)
            self.notice = open and "" or err
            if open then
                self.open, self.hidden = open, false
                Fx.burst(btn.x + btn.w / 2, btn.y, Theme.colors.gold, 30, 460)
                Fx.play("coin")
            end
            return
        end
    end

    for i, btn in ipairs(self.buyButtons) do
        local item = shop.stock.items[i]
        if item and btn:hit(mx, my) then
            if Shop.category(item) == "die" then             -- choose which die to replace first
                local rich = self.player:can_afford(shop:price(item))
                self.notice = rich and "" or "Not enough money"
                if rich then self.placing = { index = i, item = item } end
                return
            end
            local ok, err = shop:buy(i)
            self.notice = ok and "" or err
            if ok then
                if Shop.category(item) == "joker" then JokerBar.trigger(#self.player.jokers) end   -- pops into its slot
                Fx.burst(btn.x + btn.w / 2, btn.y, Theme.colors.gold, 24, 420)
                Fx.play("coin")
            end
            return
        end
    end
end

return ShopScreen
