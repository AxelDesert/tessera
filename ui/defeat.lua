-- "GAME OVER" moment when the last round is lost: the table goes dark and red,
-- the banner crashes down, grey ash falls, then the run summary stays until a new run starts.
--
--   Defeat.start(info, delay)   info = { title, subtitle, lines = { "Floors cleared  4", ... }, hint }
--   Defeat.update(dt) / Defeat.draw()   every frame (draw inside the game layer, above the table)
--   Defeat.stop()               new run
--   Defeat.active

local Theme    = require("ui.theme")
local Screen   = require("ui.screen")
local Fx       = require("ui.fx")
local Settings = require("core.settings")

local Defeat = { active = false }

local t, wait, info = 0, 0, nil
local ash, cracks = {}, {}
local landed, sound = false, nil

local function easeOutBounce(x)
    local n1, d1 = 7.5625, 2.75
    if x < 1 / d1 then return n1 * x * x end
    if x < 2 / d1 then x = x - 1.5 / d1 return n1 * x * x + 0.75 end
    if x < 2.5 / d1 then x = x - 2.25 / d1 return n1 * x * x + 0.9375 end
    x = x - 2.625 / d1
    return n1 * x * x + 0.984375
end

-- a jagged line from (x, y) going in direction ang
local function crack(x, y, ang, len)
    local pts, px, py = { x, y }, x, y
    local steps = math.floor(len / 40)
    for _ = 1, steps do
        ang = ang + (math.random() - 0.5) * 0.9
        px, py = px + math.cos(ang) * 40, py + math.sin(ang) * 40
        pts[#pts + 1], pts[#pts + 1] = px, py
    end
    return pts
end

function Defeat.start(data, delay)
    info = data or {}
    Defeat.active = true
    t, wait, landed = 0, delay or 0, false
    ash, cracks = {}, {}
    local cx, cy = Screen.SIDEBAR_W + (Screen.W - Screen.SIDEBAR_W) / 2, Screen.H / 2 - 40
    for i = 1, 9 do cracks[i] = crack(cx, cy, i / 9 * math.pi * 2 + math.random() * 0.4, 220 + math.random() * 320) end
    if not sound then
        sound = Fx.synth({ { 392, 0.18, 330 }, { 330, 0.18, 262 }, { 262, 0.22, 196 }, { 147, 0.9, 70 } }, 0.34)
    end
end

function Defeat.stop() Defeat.active = false end

function Defeat.update(dt)
    if not Defeat.active then return end
    if wait > 0 then wait = wait - dt return end
    local before = t
    t = t + dt
    if before == 0 then
        if Settings.data.sfx > 0 then local s = sound:clone() s:setVolume(Settings.data.sfx) s:play() end
    end
    if not landed and t >= 0.55 then
        landed = true
        Fx.shake(1)
        Fx.ring(Screen.SIDEBAR_W + (Screen.W - Screen.SIDEBAR_W) / 2, Screen.H / 2 - 40, Theme.colors.mult, 900)
    end
    -- grey and red ash drifting down
    if t < 30 and math.random() < dt * 60 then
        local red = math.random() < 0.3
        ash[#ash + 1] = {
            x = Screen.SIDEBAR_W + math.random() * (Screen.W - Screen.SIDEBAR_W), y = -10,
            vx = (math.random() - 0.5) * 40, vy = 60 + math.random() * 120, s = 4 + math.floor(math.random() * 3) * 4,
            c = red and Theme.colors.mult or { 0.7, 0.72, 0.78 }, a = 0.4 + math.random() * 0.5,
        }
    end
    for i = #ash, 1, -1 do
        local p = ash[i]
        p.x, p.y = p.x + p.vx * dt, p.y + p.vy * dt
        if p.y > Screen.H + 20 then table.remove(ash, i) end
    end
end

function Defeat.draw()
    if not Defeat.active or wait > 0 then return end
    local cx, cy = Screen.SIDEBAR_W + (Screen.W - Screen.SIDEBAR_W) / 2, Screen.H / 2 - 40
    local fade = math.min(1, t / 0.5)
    local f = Theme.fonts

    love.graphics.setScissor(Screen.ox + Screen.SIDEBAR_W * Screen.scale, 0, love.graphics.getWidth(), love.graphics.getHeight())

    -- dark red wash + vignette
    love.graphics.setColor(0.10, 0.0, 0.02, 0.78 * fade)
    love.graphics.rectangle("fill", Screen.SIDEBAR_W, Screen.top, Screen.right - Screen.SIDEBAR_W, Screen.bottom - Screen.top)
    local flash = math.max(0, 1 - t / 0.35)
    if flash > 0 then
        love.graphics.setColor(1, 0.2, 0.15, 0.5 * flash)
        love.graphics.rectangle("fill", Screen.SIDEBAR_W, Screen.top, Screen.right - Screen.SIDEBAR_W, Screen.bottom - Screen.top)
    end

    -- dark band behind the text (the dice stay dimly visible around it)
    local band = math.min(1, t / 0.4)
    love.graphics.setColor(0, 0, 0, 0.72 * band)
    love.graphics.rectangle("fill", Screen.SIDEBAR_W, cy - 130, Screen.right - Screen.SIDEBAR_W, 400 * band)
    love.graphics.setColor(Theme.colors.mult[1], Theme.colors.mult[2], Theme.colors.mult[3], 0.8 * band)
    love.graphics.rectangle("fill", Screen.SIDEBAR_W, cy - 130, Screen.right - Screen.SIDEBAR_W, 4)
    love.graphics.rectangle("fill", Screen.SIDEBAR_W, cy + 266 * band, Screen.right - Screen.SIDEBAR_W, 4)

    -- ash
    for _, p in ipairs(ash) do
        love.graphics.setColor(p.c[1], p.c[2], p.c[3], p.a * fade)
        love.graphics.rectangle("fill", math.floor(p.x / 4) * 4, math.floor(p.y / 4) * 4, p.s, p.s)
    end

    -- banner: falls from above and bounces
    local p = math.min(1, t / 0.55)
    local by = cy - 40 - (1 - easeOutBounce(p)) * 700
    local title = info.title or "YOU LOST"
    love.graphics.setFont(f.big)
    love.graphics.push()
    love.graphics.translate(cx, by)
    love.graphics.rotate(math.sin(t * 1.6) * 0.012)
    love.graphics.scale(2.3)
    local w = f.big:getWidth(title)
    love.graphics.setColor(0, 0, 0, 0.75)
    love.graphics.print(title, -w / 2 + 4, -f.big:getHeight() / 2 + 5)
    love.graphics.setColor(Theme.colors.mult[1], Theme.colors.mult[2], Theme.colors.mult[3], 1)
    love.graphics.print(title, -w / 2, -f.big:getHeight() / 2)
    love.graphics.pop()

    -- subtitle, then the summary lines one after the other
    local y = cy + 90
    if t > 0.9 then
        love.graphics.setFont(f.normal)
        Theme.color("text", math.min(1, (t - 0.9) / 0.4))
        Theme.printf(info.subtitle or "", cx - 700, y, 1400, "center")
    end
    love.graphics.setFont(f.small)
    for i, line in ipairs(info.lines or {}) do
        local a = math.min(1, math.max(0, (t - 1.2 - i * 0.18) / 0.3))
        if a > 0 then
            Theme.color("dim", a)
            Theme.printf(line, cx - 600, y + 56 + (i - 1) * 34 + (1 - a) * 16, 1200, "center")
        end
    end
    if t > 2.4 then
        love.graphics.setFont(f.normal)
        Theme.color("gold", 0.55 + 0.45 * math.sin(t * 4))
        Theme.printf(info.hint or "Press R for a new run", cx - 600, cy + 226, 1200, "center")
    end

    love.graphics.setScissor()
    love.graphics.setColor(1, 1, 1, 1)
end

return Defeat
