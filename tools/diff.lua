local S = dofile("sim.lua")
local D = require("core.difficulty")
for n = 1, D.count() do
  local c = D.configs(n)
  S.batch(("difficulty %d %s"):format(n, D.get(n).name), { cfg = c.fm, shopcfg = c.shop, money = c.money })
end
