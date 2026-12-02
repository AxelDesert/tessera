-- animation.lua
local Screen = require("ui.screen")
local Settings = require("core.settings")

local FarkleAnim = {
    active = false,
    timer = 0,
    duration = 2.8, -- 72 frames @ 30fps = 2.4s, plus a short hold on the final frame
    shake = 0,
    lines = {},

    -- Spritesheet variables
    spritesheet = nil,
    quads = {},
    frameWidth = 0,
    frameHeight = 0,

    -- Animation state
    currentFrame = 1,
    frameTimer = 0,
    fps = 30,
    columns = 8,
    rows = 9,
}

-- The Farkle sting: a crunchy impact, then a descending "wah wah wah waaah" with a wobbly
-- last note. Synthesized like the other sounds (ui/fx.lua), so there is no audio file to ship.
local function makeSound()
    local rate = 22050
    -- { start, length, frequency, end frequency, vibrato }
    local notes = {
        { 0.16, 0.26, 311, 300, 0 },
        { 0.44, 0.26, 294, 283, 0 },
        { 0.72, 0.26, 277, 266, 0 },
        { 1.00, 0.85, 262, 220, 1 },
    }
    local total = 1.9
    local sd = love.sound.newSoundData(math.floor(total * rate), rate, 16, 1)
    local lp, phase = 0, 0
    for i = 0, sd:getSampleCount() - 1 do
        local t = i / rate
        local v = 0
        -- impact: low thump + a burst of noise
        if t < 0.2 then
            local k = (1 - t / 0.2) ^ 2
            v = v + (math.random() * 2 - 1) * 0.55 * k
            v = v + math.sin(2 * math.pi * (90 - 200 * t) * t) * 0.7 * k
        end
        -- the sad brass notes (pulse wave, softened below)
        for _, n in ipairs(notes) do
            local nt = t - n[1]
            if nt >= 0 and nt < n[2] then
                local p = nt / n[2]
                local f = n[3] + (n[4] - n[3]) * p * p
                if n[5] > 0 then f = f * (1 + 0.025 * math.sin(2 * math.pi * 6 * nt) * math.min(1, nt / 0.2)) end
                phase = phase + f / rate
                local duty = 0.25 + 0.2 * math.min(1, nt / 0.08)          -- "wah": the tone opens up
                local wave = (phase % 1) < duty and 1 or -1
                local env = math.min(1, nt / 0.015) * (1 - p) ^ (n[5] > 0 and 0.8 or 0.5)
                v = v + wave * env * 0.32
            end
        end
        lp = lp + (v - lp) * 0.35                                          -- one-pole low-pass
        sd:setSample(i, math.max(-1, math.min(1, lp)))
    end
    return love.audio.newSource(sd, "static")
end

-- CALL THIS ONCE IN love.load() IN YOUR main.lua
function FarkleAnim.load()
    FarkleAnim.sound = makeSound()
    FarkleAnim.spritesheet = love.graphics.newImage("assets/farkle_anim_spritesheet.png")
    FarkleAnim.spritesheet:setFilter("linear", "linear")
    FarkleAnim.quads = {}

    local imgW = FarkleAnim.spritesheet:getWidth()
    local imgH = FarkleAnim.spritesheet:getHeight()

    FarkleAnim.frameWidth  = imgW / FarkleAnim.columns   -- 720
    FarkleAnim.frameHeight = imgH / FarkleAnim.rows      -- 480

    -- Generate Quads from left to right, top to bottom (72 frames)
    for y = 0, FarkleAnim.rows - 1 do
        for x = 0, FarkleAnim.columns - 1 do
            table.insert(FarkleAnim.quads, love.graphics.newQuad(
                x * FarkleAnim.frameWidth,
                y * FarkleAnim.frameHeight,
                FarkleAnim.frameWidth,
                FarkleAnim.frameHeight,
                imgW,
                imgH
            ))
        end
    end
end

function FarkleAnim.trigger()
    if FarkleAnim.sound and Settings.data.sfx > 0 then      -- Options > Sound effects
        local s = FarkleAnim.sound:clone()
        s:setVolume(Settings.data.sfx)
        s:play()
    end
    FarkleAnim.active = true
    FarkleAnim.timer = 0
    FarkleAnim.shake = 40
    FarkleAnim.currentFrame = 1

    FarkleAnim.lines = {}
    for i = 1, 80 do
        table.insert(FarkleAnim.lines, {
            angle = math.random() * math.pi * 2,
            speed = math.random(1000, 2500),
            distance = math.random(50, 400),
            length = math.random(200, 800),
            thickness = math.random(1, 5)
        })
    end
end

function FarkleAnim.update(dt)
    if not FarkleAnim.active then return end

    FarkleAnim.timer = FarkleAnim.timer + dt

    -- 1. Frame is derived from elapsed time, so it never drifts or skips on lag spikes.
    --    It clamps on the last frame so the final "Farkle!" stays on screen.
    FarkleAnim.currentFrame = math.min(#FarkleAnim.quads,
        math.floor(FarkleAnim.timer * FarkleAnim.fps) + 1)

    -- 2. Calm the screen shake
    if FarkleAnim.shake > 0 then
        FarkleAnim.shake = math.max(0, FarkleAnim.shake - (60 * dt))
    end

    -- 3. Move the action lines
    for _, line in ipairs(FarkleAnim.lines) do
        line.distance = line.distance + (line.speed * dt)
        if line.distance > 1500 then
            line.distance = math.random(0, 100)
        end
    end

    -- 4. End the animation
    if FarkleAnim.timer >= FarkleAnim.duration then
        FarkleAnim.active = false
    end
end

function FarkleAnim.draw()
    if not FarkleAnim.active then return end

    local w, h = Screen.W, Screen.H
    local centerX, centerY = w / 2, h / 2

    local amount = Settings.data.shake and FarkleAnim.shake or 0   -- Options > Screen shake
    local dx = (math.random() * 2 - 1) * amount
    local dy = (math.random() * 2 - 1) * amount

    love.graphics.push()
    love.graphics.translate(dx, dy)

    -- Dark background for emphasis
    love.graphics.setColor(0, 0, 0, 0.75)
    love.graphics.rectangle("fill", Screen.left - dx, Screen.top - dy,
        Screen.right - Screen.left, Screen.bottom - Screen.top)

    -- Draw Action Lines
    love.graphics.push()
    love.graphics.translate(centerX, centerY)
    love.graphics.setColor(1, 1, 1, 0.4)
    for _, line in ipairs(FarkleAnim.lines) do
        love.graphics.push()
        love.graphics.rotate(line.angle)
        love.graphics.setLineWidth(line.thickness)
        love.graphics.line(line.distance, 0, line.distance + line.length, 0)
        love.graphics.pop()
    end
    love.graphics.pop()

    -- Draw the current Spritesheet Frame
    love.graphics.setColor(1, 1, 1, 1)
    if FarkleAnim.spritesheet and #FarkleAnim.quads > 0 then
        -- Fit the 720x480 frame to ~80% of the screen (1.8 on a 1920x1080 screen).
        -- Frames include room for the rings/sparks, so don't go much bigger than this.
        local scale = math.min((w * 0.8) / FarkleAnim.frameWidth, (h * 0.8) / FarkleAnim.frameHeight)

        love.graphics.draw(
            FarkleAnim.spritesheet,
            FarkleAnim.quads[FarkleAnim.currentFrame],
            centerX, centerY,
            0,
            scale, scale,
            FarkleAnim.frameWidth / 2, FarkleAnim.frameHeight / 2
        )
    end

    love.graphics.pop()
end

return FarkleAnim