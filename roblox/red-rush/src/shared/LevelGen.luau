--!strict
-- Builds the timetable for a level. The same level number always gives the same timetable,
-- so the server can work out the most coins a run could have earned.

local Config = require("./Config")
local Economy = require("./Economy")

export type Reward = { kind: string, amount: number }
export type Spawn = { t: number, kind: string, x: number, depth: number, hp: number, coins: number }
export type Barrel = { t: number, hp: number, reward: Reward }
export type Gate = { t: number, left: Reward, right: Reward }
export type ArchEntry = { t: number, multiply: number }
export type Level = {
	number: number,
	seconds: number,
	spawns: { Spawn }, -- sorted by time, the boss is last
	barrels: { Barrel },
	gates: { Gate },
	arches: { ArchEntry },
	health: number,
	boss: any, -- one row of Config.Bosses
}

local LevelGen = {}

-- Small seeded generator (Park-Miller) so results match on every device.
local function newRandom(seed: number): () -> number
	local state = (seed * 7919 + 12345) % 2147483647
	return function()
		state = (state * 16807) % 2147483647
		return state / 2147483647
	end
end

local GATE_PAIRS: { { Reward } } = {
	{ { kind = "add", amount = 3 }, { kind = "multiply", amount = 2 } },
	{ { kind = "power", amount = 0.4 }, { kind = "add", amount = 4 } },
	{ { kind = "multiply", amount = 2 }, { kind = "power", amount = 0.6 } },
	{ { kind = "add", amount = 5 }, { kind = "rapid", amount = 12 } },
}

local cache: { [number]: Level } = {}

function LevelGen.get(number: number): Level
	local cached = cache[number]
	if cached then
		return cached
	end

	local random = newRandom(number)
	local rules = Config.Level
	local road = Config.Road
	local seconds = math.min(rules.maxSeconds, rules.baseSeconds + rules.secondsPerLevel * (number - 1))
	local health = rules.baseHealth * rules.healthGrowth ^ (number - 1) * (rules.shapeHealth[number] or 1)
	local crowd = rules.easeCrowd[number] or 1
	local coinValue = Economy.levelCoinValue(number) / crowd -- fewer enemies pay as much as a full crowd
	local spawns: { Spawn } = {}

	local function spawn(t: number, kind: string, x: number, depthOffset: number, progress: number)
		local enemy = Config.Enemies[kind]
		table.insert(spawns, {
			t = t,
			kind = kind,
			x = x,
			depth = road.spawnDepth + depthOffset,
			hp = health * enemy.hp * (1 + rules.healthRamp * progress),
			coins = coinValue * enemy.coins,
		})
	end

	local left, right = road.laneSplit + 1.5, road.halfWidth - 1.5
	local t = 0.5
	while t < seconds - 3 do
		local progress = t / seconds
		local count = math.min(24, math.floor((4 + progress * 12 + number * 0.5 + random() * 3) * crowd))
		for _ = 1, count do
			local kind = "grunt"
			if progress > 0.25 and random() < 0.14 then
				kind = "runner"
			end
			spawn(t, kind, left + random() * (right - left), random() * 11, progress)
		end
		if progress > 0.3 and random() < 0.1 + progress * 0.12 then
			spawn(t, "brute", left + 1 + random() * (right - left - 2), 12, progress)
		end
		t += 1.05
	end
	spawn(seconds, "boss", (left + right) / 2, 0, 1)
	local boss = Config.Bosses[(number - 1) % #Config.Bosses + 1]
	spawns[#spawns].hp *= boss.hp

	local barrels: { Barrel } = {}
	local index = 0
	t = 0.2
	while t < seconds - 8 do
		index += 1
		local reward: Reward = { kind = "add", amount = 1 + math.floor(index / 4) }
		if index % 4 == 3 then
			reward = { kind = "rapid", amount = 7 }
		end
		table.insert(barrels, { t = t, hp = health * (7 + index * 4), reward = reward })
		t += 6.5
	end

	local gates: { Gate } = {}
	for i, share in { 0.28, 0.62 } do
		local pair = GATE_PAIRS[(number + i * 2 - 3) % #GATE_PAIRS + 1]
		table.insert(gates, { t = seconds * share, left = pair[1], right = pair[2] })
	end

	local arches: { ArchEntry } = {}
	for _, share in Config.Arch.shares do
		table.insert(arches, { t = seconds * share, multiply = Config.Arch.multiply })
	end

	local level = {
		number = number,
		seconds = seconds,
		spawns = spawns,
		barrels = barrels,
		gates = gates,
		arches = arches,
		health = health,
		boss = boss,
	}
	cache[number] = level
	return level
end

-- The most coins (before the income upgrade) that can have been earned this many seconds in.
function LevelGen.maxCoins(number: number, elapsed: number): number
	local total = 0
	for _, entry in LevelGen.get(number).spawns do
		if entry.t > elapsed then
			break
		end
		total += entry.coins
	end
	return total
end

return LevelGen
