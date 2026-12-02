-- HOT DICE! celebration: gold light rays spin up behind the title, the title slams in
-- letter by letter (gold with a shine sweep), six fresh dice pop in and confetti bursts out.
-- It does not block input: rolling again during it is fine.
--
--   HotDice.load()           once, in love.load (after Theme.load)
--   HotDice.trigger(x, y)    start it, centered on (x, y) in game coords
--   HotDice.update(dt) / HotDice.draw()   every frame (draw above the game layer)
--   HotDice.active, HotDice.left()        running?  seconds until it ends

local Screen   = require("ui.screen")
local Settings = require("core.settings")
local Theme    = require("ui.theme")

local HotDice = { active = false }

local DURATION = 2.2
local TITLE = "HOT DICE!"
local RAYS = 14
local INK = { 0.086, 0.125, 0.235 }       -- Theme.colors.sidebar_edge: dark navy outline

-- confetti colors: the game's own palette
local PALETTE = {
    Theme.colors.gold, Theme.colors.chips, Theme.colors.mult, Theme.colors.good, { 1, 1, 1 }, { 0.75, 0.45, 0.95 },
}

local t, cx, cy = 0, 960, 430
local font, subFont, shader, sound
local bits, letters = {}, {}

local GRADIENT = [[
extern number top;
extern number bottom;
extern number shine;
vec4 effect(vec4 color, Image tex, vec2 uv, vec2 sc) {
    float a = Texel(tex, uv).a;
    float k = clamp((sc.y - top) / (bottom - top), 0.0, 1.0);
    vec3 hi  = vec3(1.0, 0.97, 0.78);
    vec3 mid = vec3(0.99, 0.72, 0.18);
    vec3 lo  = vec3(0.93, 0.45, 0.08);
    vec3 c = k < 0.5 ? mix(hi, mid, k * 2.0) : mix(mid, lo, (k - 0.5) * 2.0);
    c = floor(c * 6.0 + 0.5) / 6.0;            // pixel bands, hand-shaded look
    // diagonal shine sweeping left to right
    float d = abs((sc.x + sc.y * 0.5) - shine);
    c = mix(c, vec3(1.0), step(d, 26.0) * 0.85);
    return vec4(c, a * color.a);
}
]]

local function synth(notes, vol)
    local rate, total = 22050, 0
    for _, n in ipairs(notes) do total = total + math.floor(n[2] * rate) end
    local sd = love.sound.newSoundData(total, rate, 16, 1)
    local pos, phase = 0, 0
    for _, n in ipairs(notes) do
        local len = math.floor(n[2] * rate)
        local f0, f1 = n[1], n[3] or n[1]
        for i = 0, len - 1 do
            local p = i / len
            phase = phase + (f0 + (f1 - f0) * p) / rate
            local wave = ((phase % 1) < 0.3) and 1 or -1
            local env = math.min(1, i / (rate * 0.004)) * (1 - p) ^ 1.2
            sd:setSample(pos + i, wave * env * vol)
        end
        pos = pos + len
    end
    return love.audio.newSource(sd, "static")
end

function HotDice.load()
    local ok, f = pcall(love.graphics.newFont, "assets/fonts/Jersey10-Regular.ttf", 230)
    font = ok and f or love.graphics.newFont(160)
    subFont = Theme.fonts.big
    shader = love.graphics.newShader(GRADIENT)
    -- quick rising sweep into a bright arpeggio
    sound = synth({ { 220, 0.16, 660 }, { 523, 0.05 }, { 659, 0.05 }, { 784, 0.05 }, { 1047, 0.05 },
                    { 1319, 0.40, 1400 } }, 0.30)
end

---------------------------------------------------------------------------
-- confetti
---------------------------------------------------------------------------
local function bit(x, y, vx, vy, big)
    local life = 1.0 + math.random() * 0.9
    bits[#bits + 1] = { x = x, y = y, vx = vx, vy = vy, life = life, max = life,
                        w = big and 16 or 9 + math.random() * 6, h = big and 16 or 5 + math.random() * 4,
                        rot = math.random() * 6, spin = (math.random() - 0.5) * 16,
                        chip = big, color = PALETTE[math.random(#PALETTE)] }
end

local function burst(x, y, n, speed, chips)
    for _ = 1, n do
        local a = math.random() * math.pi * 2
        local v = speed * (0.35 + math.random() * 0.65)
        bit(x, y, math.cos(a) * v, math.sin(a) * v - speed * 0.35, chips and math.random() < 0.3)
    end
end

---------------------------------------------------------------------------
function HotDice.trigger(x, y)
    if not font then return end
    HotDice.active, t = true, 0
    cx, cy = x or Screen.W / 2, y or 430

    letters = {}
    local total = font:getWidth(TITLE)
    local lx = -total / 2
    for i = 1, #TITLE do
        local ch = TITLE:sub(i, i)
        local w = font:getWidth(ch)
        letters[i] = { ch = ch, x = lx + w / 2, w = w, at = 0.04 + (i - 1) * 0.05,
                       rot = (math.random() - 0.5) * 0.5, landed = false }
        lx = lx + w
    end

    bits = {}
    burst(cx, cy, 90, 1100, true)
    if Settings.data.sfx > 0 then
        local s = sound:clone()
        s:setVolume(Settings.data.sfx)
        s:play()
    end
end

function HotDice.left() return HotDice.active and math.max(0, DURATION - t) or 0 end

function HotDice.update(dt)
    if not HotDice.active then return end
    t = t + dt

    for _, l in ipairs(letters) do       -- each letter kicks confetti as it lands
        if not l.landed and t >= l.at + 0.16 then
            l.landed = true
            burst(cx + l.x, cy, 6, 520)
        end
    end

    for i = #bits, 1, -1 do
        local b = bits[i]
        b.life = b.life - dt
        if b.life <= 0 then
            table.remove(bits, i)
        else
            b.vx = b.vx * (1 - 2.2 * dt)
            b.vy = b.vy * (1 - 2.2 * dt) + 900 * dt
            b.x, b.y = b.x + b.vx * dt, b.y + b.vy * dt
            b.rot = b.rot + b.spin * dt
        end
    end

    if t >= DURATION then HotDice.active = false end
end

---------------------------------------------------------------------------
-- drawing
---------------------------------------------------------------------------
local PIPS = {
    { { 0, 0 } },
    { { -1, -1 }, { 1, 1 } },
    { { -1, -1 }, { 0, 0 }, { 1, 1 } },
    { { -1, -1 }, { 1, -1 }, { -1, 1 }, { 1, 1 } },
    { { -1, -1 }, { 1, -1 }, { 0, 0 }, { -1, 1 }, { 1, 1 } },
    { { -1, -1 }, { 1, -1 }, { -1, 0 }, { 1, 0 }, { -1, 1 }, { 1, 1 } },
}

local function drawDie(x, y, s, face, rot)
    local g = love.graphics
    g.push()
    g.translate(x, y)
    g.rotate(rot)
    g.scale(s)
    g.setColor(0, 0, 0, 0.35)
    g.rectangle("fill", -35, -29, 70, 70, 12)
    g.setColor(INK)
    g.rectangle("fill", -35, -35, 70, 70, 12)
    g.setColor(1, 1, 1)
    g.rectangle("fill", -30, -30, 60, 60, 9)
    g.setColor(0.82, 0.86, 0.94)
    g.rectangle("fill", -30, 20, 60, 10, 5)
    g.setColor(Theme.colors.ink)
    for _, p in ipairs(PIPS[face]) do
        g.rectangle("fill", p[1] * 15 - 5, p[2] * 15 - 5, 10, 10)
    end
    g.pop()
end

local function outlineText(fnt, str, x, y, ox, oy, thick, a)
    local g = love.graphics
    g.setColor(0, 0, 0, 0.45 * a)
    g.print(str, fnt, x, y + thick * 1.8, 0, 1, 1, ox, oy)
    g.setColor(INK[1], INK[2], INK[3], a)
    for dx = -1, 1 do
        for dy = -1, 1 do
            if dx ~= 0 or dy ~= 0 then g.print(str, fnt, x + dx * thick, y + dy * thick, 0, 1, 1, ox, oy) end
        end
    end
end

-- staggered pop-out at the end (fading would show the outline through the fill)
local function outScale(i)
    local p = (t - (DURATION - 0.42) - (i - 1) * 0.025) / 0.16
    if p <= 0 then return 1 end
    return math.max(0, 1 + 0.35 * p - 1.35 * p * p)
end

local function drawRays(g, a)
    local grow = math.min(1, t / 0.3)
    grow = 1 - (1 - grow) ^ 3
    local r = 1500 * grow
    local spin = t * 0.6
    g.push()
    g.translate(cx, cy)
    for i = 0, RAYS - 1 do
        local a0 = spin + i / RAYS * math.pi * 2
        local a1 = a0 + math.pi / RAYS * 0.9
        local c = (i % 2 == 0) and Theme.colors.gold or { 1, 1, 1 }
        g.setColor(c[1], c[2], c[3], ((i % 2 == 0) and 0.20 or 0.08) * a)
        g.polygon("fill", 0, 0, math.cos(a0) * r, math.sin(a0) * r, math.cos(a1) * r, math.sin(a1) * r)
    end
    -- soft gold glow behind the title
    for k = 4, 1, -1 do
        g.setColor(Theme.colors.gold[1], Theme.colors.gold[2], Theme.colors.gold[3], 0.07 * a)
        g.ellipse("fill", 0, 0, 260 * k * grow, 90 * k * grow)
    end
    g.pop()
end

function HotDice.draw()
    if not HotDice.active then return end
    local g = love.graphics
    local fadeOut = math.max(0, (t - (DURATION - 0.4)) / 0.4)
    local fadeIn = math.min(1, t / 0.1)
    local alpha = 1 - fadeOut

    g.push()
    g.setColor(0.02, 0.03, 0.08, 0.45 * fadeIn * alpha)   -- dim the table
    Screen.fill()
    drawRays(g, fadeIn * alpha)

    -- title
    local shake = (Settings.data.shake and 1 or 0) * math.max(0, 16 * (1 - t / 0.45))
    g.push()
    g.translate(cx + (math.random() * 2 - 1) * shake, cy + (math.random() * 2 - 1) * shake)
    local fh = font:getHeight()
    -- shine runs across the whole word once, after the letters land
    local sx0 = g.transformPoint(-font:getWidth(TITLE) / 2 - 200, 0)
    local sx1 = g.transformPoint(font:getWidth(TITLE) / 2 + 600, 0)
    local sp = math.min(1, math.max(0, (t - 0.6) / 0.5))
    local _, midY = g.transformPoint(0, 0)
    local shine = sx0 + (sx1 - sx0) * sp + midY * 0.5
    if sp <= 0 or sp >= 1 then shine = -1e5 end
    for i, l in ipairs(letters) do
        local p = (t - l.at) / 0.18
        if p > 0 then
            local q = math.min(1, p)
            local s = 1 + 2.2 * (1 - q) ^ 3
            if p > 1 and p < 1.6 then s = s - 0.12 * math.sin((p - 1) / 0.6 * math.pi) end
            s = s * outScale(i)
            local rot = l.rot * (1 - q) ^ 2 + math.sin(t * 5 + i) * 0.04
            local bob = math.sin(t * 9 + i * 0.8) * 7
            local a = math.min(1, p * 3)
            g.push()
            g.translate(l.x, bob)
            g.rotate(rot)
            g.scale(s)
            local ox, oy = l.w / 2, fh * 0.52
            outlineText(font, l.ch, 0, 0, ox, oy, 7, a)
            local _, top = g.transformPoint(0, -fh * 0.28)
            local _, bottom = g.transformPoint(0, fh * 0.30)
            shader:send("top", top)
            shader:send("bottom", bottom)
            shader:send("shine", shine)
            g.setShader(shader)
            g.setColor(1, 1, 1, a)
            g.print(l.ch, font, 0, 0, 0, 1, 1, ox, oy)
            g.setShader()
            g.pop()
        end
    end
    g.pop()

    -- six fresh dice
    local rowY = cy + 200
    for i = 1, 6 do
        local at = 0.5 + (i - 1) * 0.07
        local p = (t - at) / 0.22
        if p > 0 then
            local q = math.min(1, p)
            local s = ((0.2 + 0.8 * q) + 0.35 * math.sin(q * math.pi)) * 1.35 * outScale(i + 2)
            local x = cx + (i - 3.5) * 135
            local y = rowY - math.sin(q * math.pi) * 40 + math.sin(t * 8 + i) * 4
            if s > 0 then drawDie(x, y, s, i, (1 - q) * (i % 2 == 0 and 1 or -1) * 1.4 + math.sin(t * 4 + i) * 0.06) end
        end
    end
    local subA = math.min(1, math.max(0, (t - 0.95) / 0.2))
    local subS = outScale(3)
    if subA > 0 and subS > 0 then
        local str = "6 FRESH DICE"
        local w, hh = subFont:getWidth(str), subFont:getHeight()
        g.push()
        g.translate(cx, rowY + 100 + hh / 2)
        g.scale(subS)
        outlineText(subFont, str, 0, 0, w / 2, hh / 2, 4, subA)
        g.setColor(1, 1, 1, subA)
        g.print(str, subFont, 0, 0, 0, 1, 1, w / 2, hh / 2)
        g.pop()
    end

    -- confetti and chips
    for _, b in ipairs(bits) do
        local a = math.min(1, b.life / b.max * 3)
        g.push()
        g.translate(b.x, b.y)
        g.rotate(b.rot)
        if b.chip then
            g.setColor(INK[1], INK[2], INK[3], a)
            g.circle("fill", 0, 0, 11)
            g.setColor(b.color[1], b.color[2], b.color[3], a)
            g.circle("fill", 0, 0, 9)
            g.setColor(1, 1, 1, a)
            g.rectangle("fill", -2, -9, 4, 5)
            g.rectangle("fill", -2, 4, 4, 5)
        else
            g.setColor(b.color[1], b.color[2], b.color[3], a)
            g.scale(1, math.abs(math.cos(b.rot * 1.7)) * 0.8 + 0.2)   -- tumbling paper
            g.rectangle("fill", -b.w / 2, -b.h / 2, b.w, b.h)
        end
        g.pop()
    end

    -- opening flash
    if t < 0.12 then
        g.setBlendMode("add")
        g.setColor(1, 0.95, 0.8, 0.45 * (1 - t / 0.12))
        Screen.fill()
        g.setBlendMode("alpha")
    end
    g.pop()
    g.setColor(1, 1, 1, 1)
end

return HotDice
