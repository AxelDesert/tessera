local S = dofile("sim.lua")
S.batch("boss report", { bossReport = true, cfg = { targets = {1000,1500,2100,3000,4400,6400,9300,13500,19500,29000,44000,66000} } })
