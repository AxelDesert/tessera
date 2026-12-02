local S = dofile("sim.lua")
local Jokers = require("core.jokers")
local N = 1500
local function meanRound(joker, upg)
  local tot = 0
  for r = 1, N do
    local p = S.Player.new({ money = 12 })
    if upg then for _, id in ipairs({"single_one","single_five","three_kind"}) do for k = 1, upg do p:upgrade_combo(id, k % 2 == 0 and "chips" or "mult") end end end
    local fm = S.FM.new(p, { targets = { 4000 } })
    if joker then p:add_joker(joker) end
    fm:start_next_floor(); fm.floor = 5; fm.target = 4000; fm.rounds_left = 4; fm.rounds_total = 6
    local pts, f = S.playRound(p, fm)
    tot = tot + (f and 0 or pts)
  end
  return tot / N
end
local b0, b1 = meanRound(nil), meanRound(nil, 3)
local out, pw = {}, {}
for _, j in ipairs(Jokers.LIST) do
  local u = (meanRound(j) / b0 + meanRound(j, 3) / b1) / 2
  local price = j.price
  if j.kind ~= "money" and j.kind ~= "utility" and u >= 1.12 then
    price = u >= 2.6 and 9 or u >= 2.0 and 8 or u >= 1.6 and 7 or u >= 1.4 and 6 or u >= 1.25 and 5 or u >= 1.15 and 4 or 3
    if u < 1.2 then price = 3 end
  end
  pw[j.id] = u
  if price ~= j.price then out[#out + 1] = { j.id, price, j.price, u } end
end
table.sort(out, function(a, b) return a[1] < b[1] end)
local f = io.open("prices_out.txt", "w")
for _, o in ipairs(out) do f:write(("%s %d %d %.2f\n"):format(o[1], o[2], o[3], o[4])) end
f:close()
local f2 = io.open("power_out.txt", "w")
for id, u in pairs(pw) do f2:write(("%s %.3f\n"):format(id, u)) end
f2:close()
print(#out .. " price changes")
