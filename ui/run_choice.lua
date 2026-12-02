-- "Floor 12 cleared": escape with the loot (end the run) or keep climbing in Endless mode.
--   RunChoice.start(info)          info = { floors, reward, unlocked = "Hard" | nil, difficulty = "Normal" }
--   RunChoice.draw()               on top of the table (state "choice")
--   RunChoice.mousepressed(mx, my) -> "escape" | "endless" | nil
--   RunChoice.keypressed(key)      -> "escape" (ENTER) | "endless" (C) | nil

local Theme  = require("ui.theme")
local Screen = require("ui.screen")
local Button = require("ui.button")

local RunChoice = {}

local info = {}
local escapeButton = Button.new("Escape the casino  [ENTER]", "button")
local endlessButton = Button.new("Keep climbing: Endless  [C]", "button_red")
local t = 0

function RunChoice.start(data) info, t = data or {}, 0 end

function RunChoice.draw()
    t = t + love.timer.getDelta()
    local f = Theme.fonts
    love.graphics.setColor(0, 0, 0, 0.72)
    Screen.fill()
    local w, h = 1100, 640
    local x, y = Screen.SIDEBAR_W + (Screen.W - Screen.SIDEBAR_W - w) / 2, (Screen.H - h) / 2 - 20
    Theme.panel(x, y, w, h)

    love.graphics.setFont(f.big)
    Theme.color("gold")
    Theme.printf("YOU CAN ESCAPE!", x, y + 24, w, "center")
    love.graphics.setFont(f.normal)
    Theme.color("text")
    Theme.printf(("All %d floors cleared on %s"):format(info.floors or 12, info.difficulty or "Normal"), x, y + 120, w, "center")
    if info.unlocked then
        Theme.color("good", 0.7 + 0.3 * math.sin(t * 5))
        Theme.printf("New difficulty unlocked: " .. info.unlocked .. "!", x, y + 170, w, "center")
    end

    love.graphics.setFont(f.small)
    Theme.color("dim")
    Theme.printf(("Escape now and keep the $%d, or go on: the targets keep growing, bosses return every 3 floors, and each floor pays $1 more."):format(info.reward or 0),
        x + 80, y + 240, w - 160, "center")
    Theme.printf("Endless ends when you lose. The run already counts as an escape.", x + 80, y + 330, w - 160, "center")

    escapeButton:setRect(x + 60, y + h - 190, w - 120, 78)
    escapeButton:draw()
    endlessButton:setRect(x + 60, y + h - 96, w - 120, 78)
    endlessButton:draw()
end

function RunChoice.mousepressed(mx, my)
    if escapeButton:hit(mx, my) then return "escape" end
    if endlessButton:hit(mx, my) then return "endless" end
end

function RunChoice.keypressed(key)
    if key == "c" then return "endless" end
    if key == "return" or key == "kpenter" then return "escape" end
end

return RunChoice
