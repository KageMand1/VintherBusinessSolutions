-- Plays levels 1-12 with a human-like bot that buys upgrades between runs.
-- Run: lune run tests/balance [seed] [nobase | clumsy]
local process = require("@lune/process")

local Config = require("../src/shared/Config")
local Economy = require("../src/shared/Economy")
local Rewards = require("../src/shared/Rewards")
local Sim = require("../src/shared/Sim")

local LAST_LEVEL = 12
local MAX_RUNS_PER_LEVEL = 40
local clumsy = process.args[2] == "clumsy" -- a slow new player who aims badly
local REACTION = if clumsy then 0.6 else 0.25 -- seconds between decisions
local AIM_ERROR = if clumsy then 3 else 1.3 -- studs, standard deviation
local CRATE_SAFE_DEPTH = 40 -- goes for crates only when the horde is further away than this

local seed = tonumber(process.args[1]) or 1
local useBase = process.args[2] ~= "nobase"
local seconds = 0

-- Small seeded generator, so every run of this script gives the same result.
local state = seed * 48271 % 2147483647
local function roll(): number
	state = state * 16807 % 2147483647
	return state / 2147483647
end

local function noise(): number
	return math.sqrt(-2 * math.log(roll())) * math.cos(2 * math.pi * roll()) * AIM_ERROR
end

-- How good a gate reward looks, as a rough relative gain in firepower.
local function value(sim, reward): number
	local soldiers = math.max(1, sim.soldiers)
	if reward.kind == "add" then
		return math.min(Config.Squad.max - soldiers, reward.amount) / soldiers
	elseif reward.kind == "multiply" then
		return math.min(Config.Squad.max - soldiers, soldiers * (reward.amount - 1)) / soldiers
	elseif reward.kind == "power" then
		return reward.amount / sim.power
	end
	return 0.25
end

-- The x with the most pressing enemies around it: close ones count much more.
local function densest(sim): (number?, number)
	local nearest = math.huge
	for _, enemy in sim.enemies do
		nearest = math.min(nearest, enemy.depth)
	end
	local best, bestScore = nil, 0
	for _, centre in sim.enemies do
		local score = 0
		for _, other in sim.enemies do
			if math.abs(other.x - centre.x) <= 2.5 then
				score += 1 / (other.depth + 4) ^ 2
			end
		end
		if score > bestScore then
			best, bestScore = centre.x, score
		end
	end
	return best, nearest
end

local function decide(sim): number
	local aim, nearest = densest(sim)
	local target = aim or sim.x

	local bomb = sim.bombs[1]
	if bomb and math.abs(bomb.x - sim.x) < Config.BossTricks.bombRadius + 2 then
		return if bomb.x > 0 then bomb.x - 8 else bomb.x + 8
	end
	if sim.boss and sim.shieldSide ~= 0 and nearest == sim.boss.depth then
		target = sim.boss.x - sim.shieldSide * 3
	end

	local crate = false
	for _, barrel in sim.barrels do
		if barrel.hp > 0 and barrel.depth > 6 and nearest > CRATE_SAFE_DEPTH then
			crate = true
		end
	end
	if crate then
		target = Config.Road.powerLaneX
	end

	local gate = sim.gates[1]
	if gate and gate.depth < 30 then
		-- Pick the side, but keep aiming as close to the enemies as that side allows.
		if value(sim, gate.left) > value(sim, gate.right) then
			target = math.min(target, -2)
		else
			target = math.max(target, 2)
		end
	end
	return target + noise()
end

local steps, stepTime = 0, 0

local function play(profile)
	local loadout = Economy.loadout(profile)
	local sim = Sim.new(profile.level, loadout)
	local target, wait, peak = sim.x, 0, 0
	local started = os.clock()
	while sim.state == "running" and sim.time < 600 do
		wait -= Sim.STEP
		if wait <= 0 then
			wait = REACTION * (0.8 + 0.4 * roll())
			target = decide(sim)
		end
		if not Sim.pick(sim, if sim.picks % 2 == 0 then "tower" else "soldiers") then
			Sim.pick(sim, "soldiers")
		end
		Sim.step(sim, Sim.STEP, target)
		table.clear(sim.events)
		steps += 1
		peak = math.max(peak, #sim.enemies)
	end
	stepTime += os.clock() - started
	return sim, loadout, peak
end

-- Buys the cheapest affordable step until nothing is affordable.
local function shop(profile): number
	local guns = 0
	while true do
		local best, bestCost = nil, math.huge
		for _, track in Economy.Tracks do
			local cost = Economy.price(profile, track)
			if cost and cost < bestCost and Economy.canBuy(profile, track) then
				best, bestCost = track, cost
			end
		end
		for _, building in Config.Base.order do
			local cost = Economy.buildPrice(profile, building)
			if useBase and cost and cost < bestCost and Economy.canBuild(profile, building) then
				best, bestCost = building, cost
			end
		end
		if not best then
			return guns
		end
		if not Economy.buy(profile, best) then
			Economy.build(profile, best, seconds)
		end
		if best == "weapon" then
			guns += 1
		end
	end
end

local profile = Economy.newProfile()
local totalRuns = 0
local gunLog = {}
local firstRun = nil

print(`seed {seed}`)
print("level runs minutes first% gun      soldiers peak  dmg rate inc")
while profile.level <= LAST_LEVEL do
	local level = profile.level
	local runs, first, peak = 0, 0, 0
	local gun, soldiers = "", 0
	while profile.level == level and runs < MAX_RUNS_PER_LEVEL do
		local sim, loadout, runPeak = play(profile)
		local progress = Sim.progress(sim)
		Rewards.finish(profile, { coins = sim.coins, progress = progress, won = sim.state == "won" }, sim.time, loadout.income)
		runs += 1
		totalRuns += 1
		seconds += sim.time
		peak = math.max(peak, runPeak)
		gun, soldiers = Config.Weapons[loadout.weapon].name, loadout.soldiers
		if runs == 1 then
			first = progress
		end
		local affordable = false
		if totalRuns == 1 then
			for _, track in Economy.Tracks do
				affordable = affordable or Economy.canBuy(profile, track)
			end
			firstRun = `first run ever: {string.format("%.1f", sim.time)} s, {math.floor(progress * 100)}%, {profile.coins} coins, upgrade affordable: {affordable}`
		end
		if shop(profile) > 0 then
			table.insert(gunLog, `{Config.Weapons[profile.weapon].name} after run {totalRuns} (level {profile.level})`)
		end
	end
	print(
		string.format(
			"%5d %4d %7.1f %5d%% %-8s %8d %4d %4d %4d %3d",
			level,
			runs,
			seconds / 60,
			math.floor(first * 100),
			gun,
			soldiers,
			peak,
			profile.damage,
			profile.rate,
			profile.income
		)
	)
	if profile.level == level then
		print(`STUCK on level {level}`)
		break
	end
end

print(`base: mine {profile.mine}, barracks {profile.barracks}, lab {profile.lab}, workshop {profile.workshop}`)
print(firstRun)
print("guns: " .. table.concat(gunLog, ", "))
print(string.format("%.1f us per 1/60 step (%d steps, %.1f s of CPU)", stepTime / steps * 1e6, steps, stepTime))
