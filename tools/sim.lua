-- Monte Carlo bot: plays whole runs with the real core modules.
-- usage: luajit sim.lua <projdir> [runs] [mode]
local dir = arg[1] or "../proj"
local runs = tonumber(arg[2]) or 300
package.path = dir .. "/?.lua;" .. package.path
local Combos, Scoring = require("core.combos"), require("core.scoring")
local DiceTypes, Player = require("core.dice_types"), require("core.player")
local FM, Shop, Jokers = require("core.floor_manager"), require("core.shop"), require("core.jokers")
local okB, Bosses = pcall(require, "core.bosses")
if not okB then Bosses = nil end
math.randomseed(tonumber(arg[3]) or 12345)

local bit=require('bit')
local function subsets(free, f)
  local n = #free
  for mask = 1, bit.lshift(1, n) - 1 do
    local idx = {}
    for b = 0, n - 1 do if bit.band(mask, bit.lshift(1, b)) ~= 0 then idx[#idx + 1] = free[b + 1] end end
    f(idx)
  end
end

local function ctxFor(p, fm, picked, dice, tbl, scoreIdx, roundScore, left)
  return { levels = p.levels, buffs = p.buffs, dice = picked, table = tbl,
    upgrades = p:total_upgrades(), cards = #p.consumables, combo_level = function(id) return p:combo_level(id) end,
    money = p.money, rounds_left = fm.rounds_left, round_index = fm.rounds_total - fm.rounds_left + 1,
    floor = fm.floor, boss = fm:is_boss(fm.floor), joker_count = #p.jokers, max_jokers = p.max_jokers,
    stats = p.stats, score_index = scoreIdx, round_score = roundScore, floor_score = fm.score,
    target = fm.target, dice_left = left, owned_special = 0, owned_kinds = 0 }
end

-- one Farkle round; returns banked points, farkled
local function playRound(p, fm)
  local kept, vals, roundScore, scoreIdx = {}, {}, 0, 0
  local jk = Bosses and fm.boss and Bosses.scoring_jokers(fm) or p.jokers
  local function rollFree()
    local free = {}
    for i = 1, 6 do if not kept[i] then free[#free + 1] = i end end
    if #free == 0 then for i = 1, 6 do kept[i] = false; free[i] = i end end
    for _, i in ipairs(free) do vals[i] = DiceTypes.roll(p.dice[i], vals[i - 1]) end
    return free
  end
  local boss = Bosses and fm.boss
  local usedCombos = {}
  while true do
    local free = rollFree()
    local fv = {}
    for k, i in ipairs(free) do fv[k] = vals[i] end
    local wildless = true
    for _, i in ipairs(free) do if p.dice[i] == "wild" then wildless = false end end
    local best, bestScore, bestIdx
    local nFree = #free
    -- evaluate subsets
    subsets(free, function(idx)
      local sv, wild = {}, {}
      for k, i in ipairs(idx) do sv[k] = vals[i]; wild[k] = DiceTypes.get(p.dice[i]).wild end
      local rv = Combos.resolve(sv, wild, p.levels, true)
      if rv and Combos.isValidSelection(rv) then
        if boss then
          local ents = Combos.evaluate(rv, p.levels)
          if not Bosses.check_selection(boss, ents, #idx, usedCombos) then return end
        end
        local pk = {}
        for k, i in ipairs(idx) do pk[k] = { index = i, value = vals[i], type = p.dice[i] } end
        local sel = {}
        for _, i in ipairs(idx) do sel[i] = true end
        local tbl = {}
        for _, i in ipairs(free) do if not sel[i] then tbl[#tbl + 1] = { index = i, value = vals[i], type = p.dice[i] } end end
        local ex = ctxFor(p, fm, pk, nil, tbl, scoreIdx + 1, roundScore, nFree - #idx)
        ex.dice, ex.table = pk, tbl
        local r = Scoring.compute(rv, jk, ex)
        -- prefer keeping dice: value = score, small bonus for dice left
        local val = r.total * (1 + 0.04 * (nFree - #idx))
        if not bestScore or val > bestScore then best, bestScore, bestIdx = r, val, idx end
      end
    end)
    if not best then return 0, true, roundScore end   -- farkle (keep points = 0 handled by caller)
    scoreIdx = scoreIdx + 1
    roundScore = roundScore + best.total
    p.buffs.chips, p.buffs.xmult = nil, nil
    for _, e in ipairs(best.entries) do p.plays[e.id] = (p.plays[e.id] or 0) + 1; usedCombos[e.id] = true end
    p:notify("after", best.ctx)
    for _, i in ipairs(bestIdx) do kept[i] = true end
    local allKept = true
    for i = 1, 6 do if not kept[i] then allKept = false end end
    local left = 0
    for i = 1, 6 do if not kept[i] then left = left + 1 end end
    if Bosses then
      local force = Bosses.forces_bank(boss, scoreIdx, allKept)
      if force then return roundScore, false, roundScore end
    end
    -- bank policy
    local need = (fm.target - fm.score) / math.max(1, fm.rounds_left)
    if allKept then
      -- hot dice: always continue
    else
      local thr = need * (fm.rounds_left <= 1 and 3 or 1.0)
      if fm.rounds_left <= 1 then thr = fm.target - fm.score end
      local risk = ({ [1] = 0.68, [2] = 0.44, [3] = 0.28, [4] = 0.16, [5] = 0.08, [6] = 0.03 })[left] or 0.5
      if roundScore >= thr and (risk > 0.12 or roundScore >= thr * 1.3) then return roundScore, false, roundScore end
      if roundScore >= thr * 0.6 and risk > 0.4 then return roundScore, false, roundScore end
    end
  end
end

local function buyBot(p, fm, shop, log)
  local function try(tab)
    for i, item in ipairs(shop.stock[tab]) do
      if item and shop:has_room(tab) and p:can_afford(shop:price(item)) then return i, item end
    end
  end
  -- jokers: buy any joker with room, cheap first; keep money for interest threshold lightly
  local tries = 0
  local function budget() return p.money - (p.money >= 25 and 0 or 0) end
  for pass = 1, 3 do
    -- jokers
    if #p.jokers < p.max_jokers then
      local bestI, bestP
      for i, item in ipairs(shop.stock.joker) do
        if item and p:can_afford(shop:price(item)) and (not bestP or shop:price(item) < bestP) then bestI, bestP = i, shop:price(item) end
      end
      if bestI then shop:buy("joker", bestI) end
    end
    -- combo cards then use immediately (upgrade chips/mult alternately)
    for i, item in ipairs(shop.stock.card) do
      if item and item.kind == "combo" and p:can_afford(shop:price(item)) and p:has_consumable_room() then
        shop:buy("card", i)
      end
    end
    for s = #p.consumables, 1, -1 do
      local c = p.consumables[s]
      if c.kind == "combo" then
        local lv = p.levels[c.combo.id]
        local track = (math.random(2) == 1) and "chips" or "mult"
        p:use_consumable(s, { player = p, fm = fm }, track)
      end
    end
    -- dice: buy sapphire/ruby/gold/crystal if affordable and plain die available
    for i, item in ipairs(shop.stock.die) do
      if item and p:can_afford(shop:price(item)) and (item.id == "sapphire" or item.id == "ruby" or item.id == "crystal" or item.id == "iron") then
        for slot = 1, 6 do if p.dice[slot] == "plain" then shop:buy("die", i, slot) break end end
      end
    end
    -- reroll jokers when rich
    if p.money >= 14 and #p.jokers < p.max_jokers and pass < 3 then shop:reroll("joker") end
  end
end

local function run(opts)
  local p = Player.new({ money = 4 })
  local fm = FM.new(p, opts.cfg)
  if opts.setup then opts.setup(fm, p) end
  local floors, perFloor = 0, {}
  while fm.state ~= "game_won" and fm.state ~= "game_lost" do
    fm:start_next_floor()
    if opts.onFloor then opts.onFloor(fm, p) end
    local res = "playing"
    while res == "playing" do
      local pts, farkled, rs = playRound(p, fm)
      if farkled then
        p.stats.farkles = p.stats.farkles + 1
        local keep = math.min(1, p:perk("farkle_keep"))
        pts = math.floor((rs or 0) * keep)
        local cost = Bosses and Bosses.farkle_cost(fm.boss) or 0
        for _, j in ipairs(p.jokers) do
          if j.free_farkle and not j.used then j.used = true; fm.rounds_left = fm.rounds_left + 1 end
        end
        p:notify("on_farkle", p)
        fm.rounds_left = fm.rounds_left - cost
      elseif pts > 0 then
        if Bosses then pts = Bosses.bank_value(fm.boss, pts, fm.target) end
        p:notify("on_bank", p)
      end
      p:notify("on_round", p)
      res = fm:submit_round(pts)
      if Bosses and fm.boss and Bosses.round_tax(fm.boss) > 0 and p.money > 0 then
        p.money = math.max(0, p.money - Bosses.round_tax(fm.boss))
      end
      if Bosses and res == "playing" and fm.boss then Bosses.roll_glitch(fm) end
    end
    perFloor[fm.floor] = { score = fm.score, target = fm.target, left = fm.rounds_left, total = fm.rounds_total, won = res ~= "game_lost", boss = fm.boss and fm.boss.id }
    if res == "game_lost" then break end
    fm:collect_payout()
    if res == "game_won" then break end
    local shop = Shop.new(p, opts.shopcfg)
    buyBot(p, fm, shop)
    perFloor[fm.floor].money, perFloor[fm.floor].jk = p.money, #p.jokers
  end
  return fm.floor, fm.state == "game_won", perFloor, p
end

local BS
local function batch(label, opts)
  local reached, wins, n = {}, 0, runs
  BS = {}
  local clearRate, margin, mon, jk = {}, {}, {}, {}
  for r = 1, n do
    local f, won, pf = run(opts)
    reached[f] = (reached[f] or 0) + 1
    if won then wins = wins + 1 end
    for fl, d in pairs(pf) do
      if d.boss then
        local b = BS[d.boss] or { 0, 0, 0 }; BS[d.boss] = b
        b[2] = b[2] + 1
        if d.won then b[1] = b[1] + 1; b[3] = b[3] + d.left / d.total end
      end
      if d.money then mon[fl] = (mon[fl] or 0) + d.money; jk[fl] = (jk[fl] or 0) + d.jk end
      clearRate[fl] = clearRate[fl] or { 0, 0 }
      clearRate[fl][2] = clearRate[fl][2] + 1
      if d.won then clearRate[fl][1] = clearRate[fl][1] + 1; margin[fl] = (margin[fl] or 0) + d.left / d.total end
    end
  end
  local bs = {}
  for _, r in pairs(opts._bossStats or {}) do end
  print(("== %s: win %.1f%%"):format(label, wins / n * 100))
  local out = {}
  for fl = 1, 20 do
    local c = clearRate[fl]
    if c then out[#out + 1] = ("F%d %.0f%% (spare %.2f)"):format(fl, c[1] / c[2] * 100, c[1] > 0 and margin[fl] / c[1] or 0) end
  end
  print("  clear rate given reached: " .. table.concat(out, " | "))
  local mo = {}
  for fl = 1, 12 do if clearRate[fl] then mo[#mo+1] = ("F%d $%.0f/%.1fj"):format(fl, (mon[fl] or 0) / clearRate[fl][1], (jk[fl] or 0) / clearRate[fl][1]) end end
  print("  after shopping (money / jokers): " .. table.concat(mo, " | "))
  if opts.bossReport then
    local ids = {}
    for id in pairs(BS) do ids[#ids + 1] = id end
    table.sort(ids)
    for _, id in ipairs(ids) do local b = BS[id]
      print(("    %-9s reached %3d  clear %3.0f%%  spare %.2f"):format(id, b[2], b[1] / b[2] * 100, b[1] > 0 and b[3] / b[1] or 0)) end
  end
end

return { run = run, batch = batch, FM = FM, Shop = Shop, Player = Player, playRound = playRound, Bosses = Bosses }
