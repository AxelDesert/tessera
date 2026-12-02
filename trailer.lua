-- Trailer mode: the game plays itself, start to floor 7, with rigged dice and a fixed "flashy" build.
-- Turn it on with  lovec . --trailer  or by shipping a file named trailer.flag next to main.lua
-- (tools/build_trailer.py does that and builds builds/tessera_trailer/Tessera Trailer.exe).
--
-- While it runs, real keys and clicks are ignored except ESC (quit) and F11 (fullscreen).
-- A fake mouse cursor glides to everything it clicks, so the footage looks like a player.
-- The run ends on floor 7: three HOT DICE in one round, then a Farkle, then the title screen.
--
-- ENDLESS mode (`lovec . --endless`, or an endless.flag file): starts with the full build and
-- chains HOT DICE forever without banking. Every score gets a bigger x-mult and the game keeps
-- speeding up, so the score climbs faster and faster (all the way to INFINITY).
--
-- Everything below is plain data, so the trailer is easy to re-cut:
--   START      jokers / dice / money of the run
--   ROUNDS     the faces of every roll, floor by floor (the rest of a roll is filled in by FILL)
--   SHOPS      what is bought (and sold) after each floor
--   SPEED      >1 plays everything faster

local Farkle   = require("core.farkle")
local Combos   = require("core.combos")
local DiceTypes = require("core.dice_types")
local Jokers   = require("core.jokers")
local Consumables = require("core.consumables")
local Settings = require("core.settings")
local Screen   = require("ui.screen")
local JokerBar = require("ui.joker_bar")
local ConsumableBar = require("ui.consumable_bar")
local Menu     = require("ui.menu")

love.filesystem.setIdentity("tessera_trailer")   -- never touches the player's settings / records

local Trailer = {}

Trailer.SPEED = 1

local function flagged(name)
    if love.filesystem.getInfo(name .. ".flag") then return true end
    for _, a in ipairs(arg or {}) do if a == "--" .. name then return true end end
    return false
end
Trailer.ENDLESS = flagged("endless")

-- endless mode: the build, the rolls it cycles through, and how fast things escalate
local ENDLESS = {
    jokers = { "snowball", "red_carpet", "twin_peaks", "grand_slam", "high_five" },
    dice   = { "ruby", "ruby", "sapphire", "sapphire", "gold", "ruby" },
    levels = { six_kind = 2, large_straight = 2, three_pairs = 2, two_triples = 1 },
    rolls  = { { 6, 6, 6, 6, 6, 6 }, { 1, 2, 3, 4, 5, 6 }, { 2, 2, 4, 4, 6, 6 }, { 5, 5, 5, 5, 5, 5 },
               { 3, 3, 3, 6, 6, 6 }, { 1, 1, 1, 1, 1, 1 } },
    xmult  = function(n) return 10 ^ (0.045 * n * n) end,          -- x-mult on the n-th score (overflows near #82)
    speed  = function(n) return math.min(10, 1.6 * 1.08 ^ n) end,   -- game speed after n scores
}
local scores = 0                -- scores made in endless mode

local START = {
    money  = 4,
    jokers = { "snowball", "big_hand" },
}

-- ROUNDS[floor][round] = list of rolls; each roll gives the faces of the dice that are rolled
-- (6 dice, or the dice left after scoring). Every die that can score is picked.
local ROUNDS = {
    { { { 1, 1, 1, 3, 4, 6 }, { 5, 5, 5 }, { 1, 2, 3, 4, 5, 6 } } },
    { { { 2, 2, 2, 5, 5, 5 }, { 1, 2, 3, 4, 5, 6 } } },
    { { { 4, 4, 4, 2, 3, 6 }, { 1, 5, 5 }, { 3, 3, 4, 4, 6, 6 } } },
    { { { 6, 6, 6, 6, 6, 6 }, { 1, 2, 3, 4, 5, 6 } } },
    { { { 3, 3, 3, 3, 1, 1 }, { 1, 2, 3, 4, 5, 6 }, { 5, 5, 5, 5, 5, 5 } } },
    { { { 1, 2, 3, 4, 5, 6 }, { 2, 2, 4, 4, 6, 6 }, { 6, 6, 6, 6, 6, 6 } } },
    -- the finale: HOT DICE x3, then everything is lost
    { { { 4, 4, 4, 4, 4, 4 }, { 1, 2, 3, 4, 5, 6 }, { 3, 3, 3, 6, 6, 6 }, { 2, 2, 3, 4, 6, 6 } } },
}
local FINAL_FLOOR = 7
local HOT_HAND_BEFORE = 3      -- on the last floor, Hot Hand is used before this roll

-- when a floor needs more than its rounds: always a full hand
local FILL = { [6] = { 1, 2, 3, 4, 5, 6 }, [5] = { 5, 5, 5, 5, 5 }, [4] = { 1, 1, 1, 1 },
               [3] = { 2, 2, 2 }, [2] = { 1, 5 }, [1] = { 1 } }
local EXTRA_ROUND = { { 1, 2, 3, 4, 5, 6 }, { 6, 6, 6, 6, 6, 6 } }

-- SHOPS[floor just cleared]: jokers to buy, { die, which of the six } to buy, { card, "chips"/"mult"/nil = keep }
local SHOPS = {
    { joker = { "red_carpet" }, die = { { "ruby", 1 } } },
    { joker = { "twin_peaks" }, die = { { "sapphire", 3 } }, card = { { "combo_six_kind", "mult" } } },
    { joker = { "grand_slam" }, die = { { "gold", 5 } }, card = { { "combo_large_straight", "mult" } } },
    { sell = "big_hand", joker = { "high_five" }, die = { { "ruby", 2 } } },
    { die = { { "sapphire", 4 } }, card = { { "combo_six_kind", "mult" }, { "combo_three_pairs", "mult" } } },
    { die = { { "ruby", 6 } }, card = { { "hot_hand" } } },
}
-- what else is on the shelves (never bought)
local FILLER = {
    joker = { "lucky_seven", "jackpot", "fruit_machine", "quintet", "stacked", "trophy", "six_shooter" },
    die   = { "loaded", "heavy", "magnet", "wild", "crystal" },
    card  = { "spotlight", "combo_four_kind", "payday", "nudge" },
}

---------------------------------------------------------------------------
-- lookups
---------------------------------------------------------------------------
local JOKER, CARD, DIE = {}, {}, {}
for _, j in ipairs(Jokers.LIST) do JOKER[j.id] = j end
for _, l in ipairs({ Consumables.COMBO, Consumables.CHARM }) do for _, c in ipairs(l) do CARD[c.id] = c end end
for _, d in ipairs(DiceTypes.LIST) do DIE[d.id] = d end

local api                       -- getters into main.lua (see Trailer.attach)
local queue = {}                -- actions: { "wait", s } { "move", x, y } { "click" } { "key", k } { "call", fn }
local done = false
local floorSeen, round, roll = 0, 0, 0
local shopDone, introDone = {}, false
local orig = {}                 -- the game's own callbacks

local cursor = { x = Screen.W + 60, y = Screen.H * 0.7, press = 0 }
local move                      -- current glide { x0, y0, x1, y1, t, dur }

local function push(...) for _, a in ipairs({ ... }) do queue[#queue + 1] = a end end
-- from inside a "call": run these next, before the rest of the queue
local function now(...)
    for i, a in ipairs({ ... }) do table.insert(queue, i, a) end
end
local function wait(s) return { "wait", s } end
local function moveTo(x, y) return { "move", x, y } end
local function click() return { "click" } end
local function key(k) return { "key", k } end
local function call(fn) return { "call", fn } end
local function clickAt(x, y) return moveTo(x, y), wait(0.08), click() end
local function center(r) return r.x + r.w / 2, r.y + r.h / 2 end

---------------------------------------------------------------------------
-- rigged rolls
---------------------------------------------------------------------------
local function rollsOf(floor, n)
    local list = ROUNDS[floor] and ROUNDS[floor][n]
    if list then return list end
    return EXTRA_ROUND
end

local rollDice = Farkle.rollDice
Farkle.rollDice = function(types, values, free)
    if done or not api then return rollDice(types, values, free) end
    roll = roll + 1
    local faces = rollsOf(api.fm().floor, round)[roll]
    if Trailer.ENDLESS then faces = ENDLESS.rolls[(roll - 1) % #ENDLESS.rolls + 1] end
    if not faces or #faces ~= #free then faces = FILL[#free] end
    for n, i in ipairs(free) do values[i] = faces[n] end
    return values
end

---------------------------------------------------------------------------
-- planning: what to do in each game state
---------------------------------------------------------------------------
local function freeDice()
    local list = {}
    for i, d in ipairs(api.dice()) do
        if not d.kept and not d.dying then list[#list + 1] = i end
    end
    return list
end

local function pickScoring()
    local dice, player = api.dice(), api.player()
    local free, values, wild = freeDice(), {}, {}
    for n, i in ipairs(free) do
        values[n], wild[n] = dice[i].value, DiceTypes.get(player.dice[i]).wild
    end
    local mask = Combos.scoringMask(Combos.resolve(values, wild) or values)
    push(wait(0.35))
    for n, i in ipairs(free) do
        if mask[n] then
            local d = dice[i]
            push(moveTo(d.x + 103, 560), wait(0.06), click(), wait(0.1))
        end
    end
    if Trailer.ENDLESS then
        push(call(function()
            scores = scores + 1
            api.player().buffs.xmult = ENDLESS.xmult(scores)
        end))
    end
    push(wait(0.4), key("return"), wait(0.3))
end

local function cardSlot(id)
    for i, c in ipairs(api.player().consumables) do if c.id == id then return i end end
end

local function useCard(id, track)
    local slot = cardSlot(id)
    if not slot then return wait(0) end
    local x, y = ConsumableBar.center(slot)
    local a, b, c = clickAt(x, y)
    return a, b, c, wait(0.55), key(track == "mult" and "m" or "u"), wait(0.9)
end

local function decide()
    local fm, floor = api.fm(), api.fm().floor
    local hot = require("ui.hot_dice")
    if hot.active then push(wait(hot.left() + 0.1)) end   -- let the HOT DICE! animation play out
    if Trailer.ENDLESS then push(wait(0.3), key("r")) return end
    local list = rollsOf(floor, round)
    if floor == FINAL_FLOOR then
        if roll + 1 == HOT_HAND_BEFORE then push(useCard("hot_hand")) end
        push(wait(0.5), key("r"))
        return
    end
    local short = fm.score + api.roundScore() < fm.target
    local more = list[roll + 1] ~= nil
    if (more and (short or roll < 2)) or (short and fm.rounds_left == 1) then
        push(wait(0.5), key("r"))
    else
        push(wait(0.6), key("b"))
    end
end

-- fills the shop with what the script buys, plus filler
local function stockShop(floor)
    local shop = api.shop()
    local plan, player = SHOPS[floor] or {}, api.player()
    local function fill(tab, wanted, lookup)
        local list, used = {}, {}
        for _, w in ipairs(wanted) do
            local id = type(w) == "table" and w[1] or w
            list[#list + 1], used[id] = lookup[id], true
        end
        for _, id in ipairs(FILLER[tab]) do
            if #list >= shop.count[tab] then break end
            if not used[id] and not (tab == "joker" and player:has_joker(id)) then list[#list + 1], used[id] = lookup[id], true end
        end
        shop.stock[tab] = list
    end
    fill("joker", plan.joker or {}, JOKER)
    fill("die", plan.die or {}, DIE)
    fill("card", plan.card or {}, CARD)

    -- enough cash for the script (the counter in the sidebar counts it up)
    local cost = 0
    for _, tab in ipairs({ "joker", "die", "card" }) do
        for i = 1, #(plan[tab] or {}) do cost = cost + shop:price(shop.stock[tab][i]) end
    end
    if player.money < cost + 3 then player:add_money(cost + 3 - player.money) end
end

local function shopping(floor)
    local shop, screen = api.shop()
    local plan, player = SHOPS[floor] or {}, api.player()
    local function tabClick(tab)
        push(call(function() now(clickAt(center(screen.tabButtons[tab]))) end), wait(0.2))
    end
    local function buy(tab, i)
        push(wait(0.6), call(function() now(clickAt(center(screen.buyButtons[tab][i]))) end), wait(0.7))
    end
    push(wait(1.4))

    if plan.sell then
        push(call(function()
            for slot, j in ipairs(player.jokers) do
                if j.id == plan.sell then
                    local x, y = JokerBar.cardCenter(player, slot, 0, 0, 0)
                    now(moveTo(x, y), wait(0.1), click(), wait(0.7), moveTo(x, y + 121), wait(0.15), click(), wait(0.6))
                end
            end
        end))
    end
    for i = 1, #(plan.joker or {}) do
        tabClick("joker") buy("joker", i)
    end
    for i, d in ipairs(plan.die or {}) do
        tabClick("die") buy("die", i)
        push(wait(0.5), call(function()
            local r = screen.dieRects and screen.dieRects[d[2]]
            if r then now(clickAt(center(r))) end
        end), wait(0.8))
    end
    for i, c in ipairs(plan.card or {}) do
        tabClick("card") buy("card", i)
        if c[2] then push(call(function() now(useCard(c[1], c[2])) end), wait(0.1)) end
    end
    push(wait(0.9), call(function() now(clickAt(center(screen.nextButton))) end), wait(0.5))
end

local function plan()
    local state, fm = api.state(), api.fm()
    if Menu.visible then
        if not introDone then
            introDone = true
            push(wait(Trailer.ENDLESS and 2 or 3.2), key("return"), wait(1.2))
        else
            push(key("return"), wait(0.5))       -- the menu ignores keys during its intro: try again
        end
        return
    end
    if fm.floor ~= floorSeen then floorSeen, round = fm.floor, 0 end

    if state == "ready" then
        push(wait(0.7), call(function() round, roll = round + 1, 0 end), key("space"), wait(0.4))
    elseif state == "selecting" then
        pickScoring()
    elseif state == "decide" then
        decide()
    elseif state == "farkled" then
        if fm.floor == FINAL_FLOOR then
            push(wait(3.4), call(function()
                done = true
                cursor.x = Screen.W + 60
                Menu.open("main")
            end))
        else
            push(wait(1.5), key("space"))
        end
    elseif state == "cashout" then
        local screen = api.cashout()
        if screen:done() then
            push(wait(0.7), call(function() now(clickAt(center(screen.button))) end), wait(0.6))
        else
            push(wait(0.2))
        end
    elseif state == "shop" then
        if not shopDone[fm.floor] then
            shopDone[fm.floor] = true
            stockShop(fm.floor)
            shopping(fm.floor)
        else
            push(wait(0.3))
        end
    end
end

---------------------------------------------------------------------------
-- running the queue
---------------------------------------------------------------------------
local function ease(t) return t < 0.5 and 4 * t * t * t or 1 - (-2 * t + 2) ^ 3 / 2 end

local function toWindow(x, y) return Screen.ox + x * Screen.scale, Screen.oy + y * Screen.scale end

local function step(dt)
    cursor.press = math.max(0, cursor.press - dt)
    if move then
        move.t = math.min(1, move.t + dt / move.dur)
        local k = ease(move.t)
        cursor.x, cursor.y = move.x0 + (move.x1 - move.x0) * k, move.y0 + (move.y1 - move.y0) * k
        if move.t >= 1 then move = nil end
        return
    end
    local a = queue[1]
    if not a then
        if not done then plan() end
        return
    end
    if a[1] == "wait" then
        a[2] = a[2] - dt
        if a[2] > 0 then return end
        table.remove(queue, 1)
        if Trailer.SPEED < 3 and not Trailer.ENDLESS then 
            Trailer.SPEED = Trailer.SPEED + 0.005
        end
    else
        table.remove(queue, 1)
        if a[1] == "move" then
            local dist = math.sqrt((a[2] - cursor.x) ^ 2 + (a[3] - cursor.y) ^ 2)
            move = { x0 = cursor.x, y0 = cursor.y, x1 = a[2], y1 = a[3], t = 0, dur = 0.16 + math.min(0.45, dist / 2600) }
        elseif a[1] == "click" then
            cursor.press = 0.14
            local wx, wy = toWindow(cursor.x, cursor.y)
            orig.mousepressed(wx, wy, 1)
        elseif a[1] == "key" then
            orig.keypressed(a[2])
        elseif a[1] == "call" then
            a[2]()
        end
    end
end

-- chunky pixel arrow, white with a dark outline
local ARROW = {
    "X...........", "XX..........", "XWX.........", "XWWX........", "XWWWX.......", "XWWWWX......",
    "XWWWWWX.....", "XWWWWWWX....", "XWWWWWWWX...", "XWWWWWWWWX..", "XWWWWWXXXXX.", "XWWXWWX.....",
    "XWX.XWWX....", "XX..XWWX....", "X....XWWX...", ".....XWWX...", "......XX....",
}
local function drawCursor()
    if cursor.x > Screen.W + 20 then return end
    local g, p = love.graphics, 3
    local s = cursor.press > 0 and 0.85 or 1
    g.push()
    g.translate(Screen.ox, Screen.oy)
    g.scale(Screen.scale)
    g.translate(math.floor(cursor.x), math.floor(cursor.y))
    g.scale(s)
    for pass = 1, 2 do
        for y, row in ipairs(ARROW) do
            for x = 1, #row do
                local c = row:sub(x, x)
                if c ~= "." then
                    if pass == 1 then g.setColor(0, 0, 0, 0.35) g.rectangle("fill", (x - 1) * p + 4, (y - 1) * p + 6, p, p)
                    elseif c == "X" then g.setColor(0.07, 0.08, 0.16) g.rectangle("fill", (x - 1) * p, (y - 1) * p, p, p)
                    else g.setColor(1, 1, 1) g.rectangle("fill", (x - 1) * p, (y - 1) * p, p, p) end
                end
            end
        end
    end
    g.pop()
end

---------------------------------------------------------------------------
-- endless mode: giant round-score ticker above the dice
---------------------------------------------------------------------------
local Scoring = require("core.scoring")
local Theme = require("ui.theme")
local tickerFonts, shown, kick, lastTarget = {}, 0, 0, 0

local function tickerFont(size)
    size = math.floor(size / 10) * 10
    if not tickerFonts[size] then
        local ok, f = pcall(love.graphics.newFont, "assets/fonts/Jersey10-Regular.ttf", size)
        tickerFonts[size] = ok and f or love.graphics.newFont(size)
    end
    return tickerFonts[size]
end

-- the shown number glides toward the real one in log space, so it never stops rolling up
function Trailer.tick(dt)
    if not api or Menu.visible then return end
    local target = api.roundScore()
    if target ~= lastTarget then
        if target > lastTarget then kick = 1 end
        lastTarget = target
    end
    kick = math.max(0, kick - dt * 3)
    if target == math.huge then shown = math.huge return end
    if target < shown then shown = target return end
    local a, b = math.log10(shown + 1), math.log10(target + 1)
    local k = math.min(1, dt * (2.5 + Trailer.SPEED))
    shown = 10 ^ (a + (b - a) * k) - 1
    if b - a < 1e-4 then shown = target end
end

function Trailer.drawTicker()
    if not api or Menu.visible or shown <= 0 then return end
    local g = love.graphics
    local text = Scoring.formatNumber(shown == math.huge and shown or math.floor(shown + 0.5))
    local cx, cy = Screen.SIDEBAR_W + (Screen.W - Screen.SIDEBAR_W) / 2, 300
    local size = math.min(150, 70 + 6 * #text)
    local font = tickerFont(size)
    local w = font:getWidth(text)
    local maxW = Screen.W - Screen.SIDEBAR_W - 120
    local s = math.min(1, maxW / w) * (1 + 0.12 * kick * kick)
    local t = love.timer.getTime()
    g.push()
    g.translate(Screen.ox, Screen.oy)
    g.scale(Screen.scale)
    g.translate(cx, cy)
    g.rotate(math.sin(t * 3) * 0.015 * math.min(1, Trailer.SPEED / 3))
    g.scale(s)
    local ox, oy = w / 2, font:getHeight() / 2
    -- label
    local lf = Theme.fonts.normal
    local label = "ROUND SCORE   x" .. Scoring.formatNumber(math.floor(ENDLESS.xmult(scores) * 100 + 0.5) / 100) .. " MULT"
    local lw = lf:getWidth(label)
    g.setColor(0.086, 0.125, 0.235, 0.85)
    g.print(label, lf, 3, -oy - 10 + 3, 0, 1, 1, lw / 2, 0)
    g.setColor(1, 1, 1, 0.95)
    g.print(label, lf, 0, -oy - 10, 0, 1, 1, lw / 2, 0)
    -- number: drop shadow, navy outline, gold fill (flashes white on every new score)
    g.setColor(0, 0, 0, 0.4)
    g.print(text, font, 0, 10, 0, 1, 1, ox, oy)
    g.setColor(0.086, 0.125, 0.235, 1)
    for dx = -1, 1 do
        for dy = -1, 1 do
            if dx ~= 0 or dy ~= 0 then g.print(text, font, dx * 6, dy * 6, 0, 1, 1, ox, oy) end
        end
    end
    local c, flash = Theme.colors.gold, kick * kick
    g.setColor(c[1] + (1 - c[1]) * flash, c[2] + (1 - c[2]) * flash, c[3] + (1 - c[3]) * flash, 1)
    g.print(text, font, 0, 0, 0, 1, 1, ox, oy)
    g.pop()
end

-- Called at the end of main.lua with getters into its state
function Trailer.attach(getters)
    api = getters
    orig.update, orig.draw = love.update, love.draw
    orig.keypressed, orig.mousepressed = love.keypressed, love.mousepressed

    local load = love.load
    function love.load(...)
        load(...)
        Settings.data.hints, Settings.data.float, Settings.data.shake = true, true, true
        Settings.data.background = 2                 -- High Roller
        love.mouse.setVisible(false)
        -- the starting build, right after Play
        local onPlay = Menu.onPlay
        Menu.onPlay = function()
            onPlay()
            local p = api.player()
            local fm = api.fm()
            fm.bosses, fm.boss = {}, nil             -- no boss rules: the scripted run must play out the same every time
            p.money = START.money
            local jokers = Trailer.ENDLESS and ENDLESS.jokers or START.jokers
            for _, id in ipairs(jokers) do p:add_joker(JOKER[id]).paid = JOKER[id].price end
            if Trailer.ENDLESS then
                for i, id in ipairs(ENDLESS.dice) do p.dice[i] = id end
                for id, n in pairs(ENDLESS.levels) do
                    for _ = 1, n do p:upgrade_combo(id, "mult") end
                end
            end
        end
    end
    function love.update(dt)
        if Trailer.ENDLESS then
            Trailer.SPEED = ENDLESS.speed(scores)
            Trailer.tick(math.min(dt, 1 / 30))
        end
        dt = math.min(dt, 1 / 30) * Trailer.SPEED     -- no big jumps if a frame hitches
        for _ = 1, 3 do step(dt / 3) end              -- a few instant actions per frame
        orig.update(dt)
    end
    function love.draw()
        orig.draw()
        if Trailer.ENDLESS then Trailer.drawTicker() end
        drawCursor()
    end
    -- the player only gets ESC (quit) and F11
    function love.keypressed(k)
        if k == "escape" then love.event.quit()
        elseif k == "f11" then orig.keypressed(k) end
    end
    function love.mousepressed() end
    love.mouse.getPosition = function() return toWindow(cursor.x, cursor.y) end
    love.mouse.isDown = function() return cursor.press > 0 end
    love.focus = function() end                       -- alt-tab must not open the pause menu
end

return Trailer
