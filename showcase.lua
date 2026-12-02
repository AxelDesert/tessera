-- Showcase scenes for trailer footage: no menu, no gameplay, just one number on the real game
-- screen climbing faster and faster until it reaches 2e14 (then it holds there).
--
--   scored          the score being scored (score panel "= total" and the round score) climbs
--   bank            the banked floor score climbs
--   scored_colors   like scored, and every second the sidebar swaps green -> red -> blue
--   bank_colors     like bank, same color swaps                     (each swap = next floor)
--
-- Turn it on with  lovec . --showcase=<mode>  or a showcase.flag file holding the mode name
-- (tools/build_showcase.py builds one exe per mode). ESC quits, F11 toggles fullscreen,
-- SPACE / R restarts the scene.

local Settings     = require("core.settings")
local Player       = require("core.player")
local FloorManager = require("core.floor_manager")
local Jokers       = require("core.jokers")
local Theme      = require("ui.theme")
local Screen     = require("ui.screen")
local Background = require("ui.background")
local HUD        = require("ui.hud")
local ScorePanel = require("ui.score_panel")
local JokerBar   = require("ui.joker_bar")
local JokerIcons = require("ui.joker_icons")
local DiceBoard  = require("ui.dice_board")
local Fx         = require("ui.fx")

local Showcase = {}

Showcase.GOAL     = 2e14
Showcase.DURATION = 14       -- seconds from 1 to GOAL
Showcase.CURVE    = 1.7      -- > 1: slow start, faster and faster
Showcase.DELAY    = 1.0      -- still frame before the climb starts
Showcase.SWAP     = 1.0      -- seconds between color swaps (colors modes)

local MODES = { scored = true, bank = true, scored_colors = true, bank_colors = true }

local JOKER_IDS = { "snowball", "red_carpet", "twin_peaks", "grand_slam", "high_five" }
local DICE_TYPES = { "ruby", "ruby", "sapphire", "sapphire", "gold", "ruby" }
local DICE_FACES = { 6, 6, 6, 6, 6, 6 }

-- sidebar hue for each palette (the stock UI is blue, about 225 degrees)
local PALETTES = {
    { name = "green", hue = 135, value = 0.85 },
    { name = "red",   hue = 356, value = 1.0 },
    { name = "blue",  hue = 225, value = 1.0 },
}

local mode, wantsColors, wantsBank
local player, fm, panel, dice
local t, value, swaps, palette, tickT, finished
local counters

-- recolors the blue UI (sidebar, its boxes and navy panels); leaves chips blue, red, gold, white alone
local RECOLOR = [[
extern number shift;
extern number gain;
vec3 rgb2hsv(vec3 c) {
    vec4 K = vec4(0.0, -1.0 / 3.0, 2.0 / 3.0, -1.0);
    vec4 p = mix(vec4(c.bg, K.wz), vec4(c.gb, K.xy), step(c.b, c.g));
    vec4 q = mix(vec4(p.xyw, c.r), vec4(c.r, p.yzx), step(p.x, c.r));
    float d = q.x - min(q.w, q.y);
    float e = 1.0e-10;
    return vec3(abs(q.z + (q.w - q.y) / (6.0 * d + e)), d / (q.x + e), q.x);
}
vec3 hsv2rgb(vec3 c) {
    vec4 K = vec4(1.0, 2.0 / 3.0, 1.0 / 3.0, 3.0);
    vec3 p = abs(fract(c.xxx + K.xyz) * 6.0 - K.www);
    return c.z * mix(K.xxx, clamp(p - K.xxx, 0.0, 1.0), c.y);
}
vec4 effect(vec4 color, Image tex, vec2 uv, vec2 sc) {
    vec4 px = Texel(tex, uv) * color;
    vec3 hsv = rgb2hsv(px.rgb);
    float deg = hsv.x * 360.0;
    if (hsv.y > 0.22 && deg > 212.0 && deg < 252.0) {
        hsv.x = fract(hsv.x + shift / 360.0);
        hsv.z = hsv.z * gain;
        px.rgb = hsv2rgb(hsv);
    }
    return px;
}
]]
local recolor

local function readMode()
    for _, a in ipairs(arg or {}) do
        local m = a:match("^%-%-showcase=(.+)$")
        if m then return m end
    end
    local text = love.filesystem.getInfo("showcase.flag") and love.filesystem.read("showcase.flag")
    if text then return (text:gsub("%s", "")) end
end

function Showcase.wanted()
    local m = readMode()
    return m ~= nil and MODES[m] ~= nil
end

local function counter() return { value = 0, pop = 0 } end

local function reset()
    player = Player.new({ money = 4 })
    for _, id in ipairs(JOKER_IDS) do
        for _, j in ipairs(Jokers.LIST) do if j.id == id then player:add_joker(j) end end
    end
    for i, d in ipairs(DICE_TYPES) do player.dice[i] = d end
    fm = FloorManager.new(player, { total_floors = 99 })
    fm:start_next_floor()
    fm.is_boss = function() return false end              -- climbing floors stay plain floors
    panel = ScorePanel.new()
    dice = {}
    for i = 1, 6 do
        dice[i] = { value = DICE_FACES[i], rolling = 0, selected = false, kept = false, dying = false,
                    type = DICE_TYPES[i] }
    end
    counters = { score = counter(), round = counter(), money = counter() }
    counters.money.value = player.money
    HUD.counters = counters
    JokerBar.clear()
    t, value, swaps, palette, tickT, finished = 0, 0, 0, 3, 0, false
    if not wantsBank then
        panel.label, panel.kind = "Six of a kind", "combo"
    end
end

---------------------------------------------------------------------------
local function climb(dt)
    local p = math.max(0, math.min(1, (t - Showcase.DELAY) / Showcase.DURATION))
    if p <= 0 then return end
    local before = value
    local logGoal = math.log10(Showcase.GOAL)
    value = math.floor(10 ^ (logGoal * p ^ Showcase.CURVE) + 0.5)
    if p >= 1 then value = Showcase.GOAL end

    local c = wantsBank and counters.score or counters.round
    c.value = value
    -- kick on every new power of ten, tick sounds faster as it speeds up
    if math.floor(math.log10(math.max(1, value))) > math.floor(math.log10(math.max(1, before))) then c.pop = 1 end
    tickT = tickT - dt
    if value ~= before and tickT <= 0 then
        tickT = math.max(0.03, 0.12 * (1 - p))
        Fx.play("tick", 1 + p * 1.2)
    end

    if not wantsBank then
        -- chips x mult that multiply out to the total
        local chips = math.max(1, math.floor(value ^ 0.42))
        panel.chips, panel.mult = chips, math.floor(value / chips)
        panel.showTotal, panel.total = true, value
        if c.pop == 1 then panel.pop = 1 end
    end

    if p >= 1 and not finished then
        finished = true
        local x, y = HUD.scoreCenter(0, 0, Screen.SIDEBAR_W)
        if not wantsBank then
            local r = panel.rects and panel.rects.total
            if r then x, y = r.x, r.y end
        end
        Fx.burst(x, y, Theme.colors.gold, 40, 520)
        Fx.ring(x, y, Theme.colors.gold, 260)
        Fx.confetti(120)
        Fx.shake(0.4)
        Fx.play("fanfare")
    end
end

local function swapColors()
    local n = math.floor(t / Showcase.SWAP)
    while swaps < n do
        swaps = swaps + 1
        palette = (swaps - 1) % #PALETTES + 1
        fm.floor = fm.floor + 1
        fm.target = fm:get_target(fm.floor)               -- targets grow floor by floor, like a real run
        local hx, hy = Screen.SIDEBAR_W / 2, 60
        Fx.burst(hx, hy, { 1, 1, 1 }, 18, 380)
    end
end

function Showcase.update(dt)
    dt = math.min(dt, 1 / 30)
    t = t + dt
    climb(dt)
    if wantsColors then swapColors() end
    for _, c in pairs(counters) do c.pop = math.max(0, c.pop - dt * 4) end
    panel.pop = math.max(0, panel.pop - dt * 4)
    Fx.update(dt)
    JokerBar.update(dt)
    DiceBoard.update(dt, dice, false)
end

function Showcase.draw()
    Screen.begin()
    Background.draw()
    love.graphics.push()
    love.graphics.translate(Fx.offset())

    local w = Screen.SIDEBAR_W
    if wantsColors and palette ~= 3 then
        local pal = PALETTES[palette]
        recolor:send("shift", pal.hue - 225)
        recolor:send("gain", pal.value)
        love.graphics.setShader(recolor)
    end
    HUD.draw(fm, player, wantsBank and 0 or value, 0, 0, w)
    panel:draw(HUD.scoreRect(0, 0, w))
    love.graphics.setShader()

    local areaX, areaW = w + 20, Screen.W - w - 40
    JokerBar.draw(player, areaX, 20, areaW)
    DiceBoard.draw(dice, false)

    Fx.draw()
    love.graphics.pop()
    Screen.finish()
end

function Showcase.attach()
    mode = readMode()
    wantsColors = mode:find("colors") ~= nil
    wantsBank = mode:find("bank") ~= nil
    love.filesystem.setIdentity("tessera_showcase")      -- never touches the player's settings

    function love.load()
        local dw, dh = love.window.getDesktopDimensions()
        local k = math.min(1, dw * 0.95 / Screen.W, dh * 0.90 / Screen.H)
        love.window.setMode(math.floor(Screen.W * k), math.floor(Screen.H * k),
            { resizable = true, vsync = 1, minwidth = 960, minheight = 540 })
        love.window.setTitle("Tessera")
        Settings.load()
        Settings.data.background, Settings.data.shake, Settings.data.float = 2, true, true   -- High Roller
        Theme.load()
        JokerIcons.load()
        Background.load()
        DiceBoard.load()
        Fx.load()
        recolor = love.graphics.newShader(RECOLOR)
        love.mouse.setVisible(false)
        reset()
    end
    love.update = Showcase.update
    love.draw = Showcase.draw
    function love.keypressed(k)
        if k == "escape" then love.event.quit()
        elseif k == "f11" then love.window.setFullscreen(not love.window.getFullscreen())
        elseif k == "space" or k == "r" then reset() end
    end
    love.mousepressed, love.mousereleased, love.mousemoved = function() end, function() end, function() end
    love.focus, love.quit = function() end, function() end
    love.resize = nil
end

return Showcase
