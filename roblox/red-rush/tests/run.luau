-- Checks for the shared game rules. Run: lune run tests/run
local process = require("@lune/process")

local Config = require("../src/shared/Config")
local Economy = require("../src/shared/Economy")
local LevelGen = require("../src/shared/LevelGen")
local Rewards = require("../src/shared/Rewards")
local Sim = require("../src/shared/Sim")

local passed, failed = 0, 0

local function check(name: string, condition: boolean)
	if condition then
		passed += 1
	else
		failed += 1
		print("FAIL: " .. name)
	end
end

local function section(name: string, body: () -> ())
	local ok, problem = pcall(body)
	if not ok then
		check(name .. " raised: " .. tostring(problem), false)
	end
end

local function finite(value: number): boolean
	return value == value and math.abs(value) < math.huge
end

section("Economy", function()
	local profile = Economy.newProfile()
	local cost, currency = Economy.price(profile, "damage")
	check("first damage price", cost == Config.Upgrades.damage.base and currency == "coins")
	local gunCost = Economy.price(profile, "weapon")
	check("first gun price", gunCost == Config.Weapons[2].cost)
	check("soldiers cost gems", select(2, Economy.price(profile, "soldiers")) == "gems")

	check("refuses when poor", not Economy.buy(profile, "damage") and profile.damage == 1)
	check("refuses unknown track", not Economy.buy(profile, "level") and not Economy.buy(profile, "coins"))

	profile.coins = cost :: number
	check("buys when affordable", Economy.buy(profile, "damage"))
	check("buy pays and upgrades", profile.coins == 0 and profile.damage == 2)
	check("price rises", (Economy.price(profile, "damage")) :: number > cost :: number)

	profile.coins, profile.gems = 1e18, 1e18
	for _, track in Economy.Tracks do
		local count = 0
		while Economy.buy(profile, track) do
			count += 1
			assert(count < 1000, "no maximum for " .. track)
		end
		local max = if track == "weapon" then #Config.Weapons else Config.Upgrades[track].max
		check(track .. " stops at max", (profile :: any)[track] == max)
		check(track .. " has no price at max", Economy.price(profile, track) == nil)
	end

	local day = 86400
	local daily = Economy.newProfile()
	local gems = 0
	for index, reward in Config.Daily do
		check(`daily {index} is next`, Economy.dailyIndex(daily) == index)
		check(`daily {index} pays`, Economy.claimDaily(daily, (20000 + index * 2) * day) ~= nil)
		gems += reward.gems
		check(`daily {index} only once`, Economy.claimDaily(daily, (20000 + index * 2) * day + day - 1) == nil)
	end
	check("daily gems add up", daily.gems == gems and daily.coins > 0)
	check("daily row starts over", Economy.dailyIndex(daily) == 1)
	check("daily refuses an earlier day", Economy.claimDaily(daily, 20000 * day) == nil)

	local loadout = Economy.loadout(profile)
	check("loadout grows", loadout.damage > 1 and loadout.rate > 1 and loadout.income > 1)
	check("gems between", Economy.gemsBetween(0, 1) == #Config.GemMilestones and Economy.gemsBetween(0.3, 0.3) == 0)
end)

section("Base", function()
	local now = 1_800_000_000
	local profile = Economy.newProfile()
	profile.coins = 1e9
	check("base is closed at first", not Economy.build(profile, "mine", now) and profile.mine == 0)
	profile.level = Config.Base.openLevel
	check("refuses unknown building", not Economy.build(profile, "coins", now) and not Economy.build(profile, "level", now))
	check("empty mine pays nothing", Economy.mineCoins(profile, now) == 0 and Economy.collectMine(profile, now) == 0)

	local before = profile.coins
	local price = Economy.buildPrice(profile, "mine") :: number
	check("builds the mine", Economy.build(profile, "mine", now) and profile.coins == before - price)
	local waiting = Economy.mineCoins(profile, now)
	check("a new mine has something to collect", waiting > 0)
	check("collects once", Economy.collectMine(profile, now) == waiting and Economy.collectMine(profile, now) == 0)
	local full = Economy.mineCoins(profile, now + Config.Base.mineHours * 3600)
	check("mine stops when full", Economy.mineCoins(profile, now + 1e7) == full and Economy.mineFull(profile, now + 1e7))
	check("mine ignores a clock that runs backwards", Economy.mineCoins(profile, now - 500) == 0)

	before = profile.coins
	price = Economy.buildPrice(profile, "mine") :: number
	Economy.build(profile, "mine", now + 1e7)
	check("upgrading pays waiting coins first", profile.coins == before - price + full)

	local plain = Economy.loadout(Economy.newProfile())
	for _, building in Config.Base.order do
		while Economy.build(profile, building, now + 1e7) do
			profile.coins = 1e12
		end
		local size = (profile :: any)[building]
		check(building .. " stops at its largest", size == Config.Base.buildings[building].max)
		check(building .. " has no price then", Economy.buildPrice(profile, building) == nil)
	end
	local loadout = Economy.loadout(profile)
	check("base helps in a run", loadout.damage > plain.damage and loadout.meter > plain.meter)
	check("crossbows shoot faster", loadout.towerRate > plain.towerRate and not plain.towerUnlocked and loadout.towerUnlocked)
	check("towers fit on the road", loadout.towers <= #Config.Towers.spots)
	check("run starts with the towers", #Sim.new(1, loadout).towers == loadout.towers)
	profile.coins = 0
	check("refuses when poor", not Economy.canBuild(profile, "mine"))
end)

section("Shop", function()
	local profile = Economy.newProfile()
	for _, item in Config.Shop do
		local before = table.clone(profile)
		local coins = Economy.itemCoins(profile, item)
		check(item.name .. " is found", Economy.shopItem(item.name) == item and not Economy.ownsItem(profile, item))
		Economy.grantItem(profile, item)
		check(item.name .. " pays", profile.coins == before.coins + coins and profile.gems == before.gems + item.gems)
		check(item.name .. " is owned when sold once", Economy.ownsItem(profile, item) == item.once)
	end
	check("2x coins doubles income", Economy.loadout(profile).income == 2 * Economy.loadout(Economy.newProfile()).income)
	check("unknown item", Economy.shopItem("level") == nil and Economy.shopItem(nil) == nil)
end)

local function snapshot(level): string
	local parts = {}
	for _, s in level.spawns do
		table.insert(parts, `{s.t},{s.kind},{s.x},{s.depth},{s.hp},{s.coins}`)
	end
	for _, b in level.barrels do
		table.insert(parts, `{b.t},{b.hp},{b.reward.kind},{b.reward.amount}`)
	end
	for _, g in level.gates do
		table.insert(parts, `{g.t},{g.left.kind},{g.right.kind}`)
	end
	return table.concat(parts, ";")
end

section("LevelGen", function()
	-- A second copy of the module has an empty cache, so this really regenerates.
	local luau = require("@lune/luau")
	local fs = require("@lune/fs")
	local source = fs.readFile("src/shared/LevelGen.luau")
	local fresh = luau.load(source, {
		environment = {
			require = function(path: string)
				return if path == "./Config" then Config else Economy
			end,
		},
		injectGlobals = true,
	})()
	for number = 1, 12 do
		local level = LevelGen.get(number)
		check(`level {number} deterministic`, snapshot(level) == snapshot(fresh.get(number)))
		local sorted, bosses, inside = true, 0, true
		for i, entry in level.spawns do
			if i > 1 and entry.t < level.spawns[i - 1].t then
				sorted = false
			end
			if entry.kind == "boss" then
				bosses += 1
			end
			if math.abs(entry.x) > Config.Road.halfWidth then
				inside = false
			end
		end
		check(`level {number} sorted`, sorted)
		check(`level {number} one boss, last`, bosses == 1 and level.spawns[#level.spawns].kind == "boss")
		check(`level {number} spawns on the road`, inside)
		check(`level {number} max coins grows`, LevelGen.maxCoins(number, 0) == 0 and LevelGen.maxCoins(number, 20) < LevelGen.maxCoins(number, 1000))
	end
end)

section("Rewards", function()
	local function finish(report: any, elapsed: number, profile: Economy.Profile?)
		local used = profile or Economy.newProfile()
		return Rewards.finish(used, report, elapsed, 1), used
	end
	local seconds = LevelGen.get(1).seconds

	local early = finish({ coins = 1e9, progress = 1, won = false }, 5)
	check("coins limited by time", early.coins <= LevelGen.maxCoins(1, 6))
	check("progress limited by time", early.progress <= 6 / seconds * (1 - Config.Level.bossShare) + 1e-9)

	local nan = 0 / 0
	for index, report in {
		{ coins = nan, progress = nan, won = false },
		{ coins = -50, progress = -1, won = false },
		{ coins = "100", progress = {}, won = "yes" },
		{},
		"cheat",
		5,
		true,
	} :: { any } do
		local result, profile = finish(report, 100)
		check(`bad report {index} gives nothing`, result.coins == 0 and result.progress == 0 and result.gems == 0 and not result.won)
		check(`bad report {index} keeps profile clean`, profile.coins == 0 and profile.gems == 0 and profile.best == 0)
	end
	local result = finish(nil, 100)
	check("nil report", result.coins == 0 and result.progress == 0)

	local huge = finish({ coins = math.huge, progress = math.huge, won = false }, 20)
	check("huge coins capped", finite(huge.coins) and huge.coins <= LevelGen.maxCoins(1, 21))
	check("huge progress capped", huge.progress < 1)

	local tooEarly, tooEarlyProfile = finish({ coins = 0, progress = 1, won = true }, seconds - 5)
	check("win too early refused", not tooEarly.won and tooEarly.progress < 1 and tooEarlyProfile.level == 1)

	local profile = Economy.newProfile()
	local first = finish({ coins = 0, progress = 0.6, won = false }, 100, profile)
	check("milestones paid", first.gems == 2 and profile.gems == 2 and profile.best == 0.6)
	local again = finish({ coins = 0, progress = 0.6, won = false }, 100, profile)
	check("milestones paid only once", again.gems == 0 and profile.gems == 2 and not again.newBest)
	local worse = finish({ coins = 0, progress = 0.2, won = false }, 100, profile)
	check("best is kept", worse.gems == 0 and profile.best == 0.6)

	local win = finish({ coins = 100, progress = 1, won = true }, seconds + 5, profile)
	check("win accepted", win.won and win.gems == 2 and win.bonus == math.floor(win.coins * 0.5))
	check("level up resets best", profile.level == 2 and profile.best == 0 and profile.runs == 4)
	check("coins added", profile.coins == win.coins + win.bonus)
end)

-- A very simple player: it follows the nearest enemy.
local function play(levelNumber: number, loadout: Economy.Loadout)
	local sim = Sim.new(levelNumber, loadout)
	local ok, shots, target = true, 0, 4
	local trace = 0
	while sim.state == "running" and sim.time < 600 do
		local nearest = nil
		for _, enemy in sim.enemies do
			if not nearest or enemy.depth < nearest.depth then
				nearest = enemy
			end
		end
		target = if nearest then nearest.x else target
		Sim.step(sim, Sim.STEP, target)
		shots += #sim.events
		table.clear(sim.events)
		if
			sim.soldiers > Config.Squad.max
			or sim.soldiers < 0
			or not (finite(sim.x) and finite(sim.coins) and finite(sim.power) and finite(Sim.progress(sim)))
			or (sim.boss and not finite(sim.boss.hp))
		then
			ok = false
		end
		trace += sim.x + #sim.enemies + #sim.bullets
	end
	return sim, ok, `{sim.state},{sim.time},{sim.coins},{sim.soldiers},{shots},{trace}`
end

section("Arch", function()
	local function most(aim: boolean): (number, number)
		local loadout = { damage = 1e6, rate = 1, income = 1, soldiers = 5, weapon = 1, towers = 0, towerRate = 1, towerUnlocked = true, meter = 1 }
		local sim = Sim.new(1, loadout)
		local runners, copies = 0, 0
		while sim.state == "running" and sim.time < 20 do
			Sim.step(sim, Sim.STEP, if aim and sim.arch then sim.arch.x else -11)
			for _, event in sim.events do
				if event.kind == "copy" then
					copies += 1
				end
			end
			table.clear(sim.events)
			runners = math.max(runners, #sim.runners)
		end
		return runners, copies
	end
	local aimed, copies = most(true)
	local missed, none = most(false)
	check("aiming at the arch multiplies runners", copies > 5 and aimed > missed)
	check("missing the arch copies nothing", none == 0 and missed > 0)
	check("runner limit holds", aimed <= Config.Runners.max)
end)

section("Towers", function()
	local loadout = { damage = 1, rate = 1, income = 1, soldiers = 5, weapon = 1, towers = 0, towerRate = 1, towerUnlocked = true, meter = 1 }
	local value = Economy.levelCoinValue(1)
	local sim = Sim.new(1, loadout)
	check("pick refused on an empty meter", not Sim.pick(sim, "tower") and Sim.pickCharge(sim) == 0)
	sim.coins = Config.Picks.costs[1] * value + 1e-6
	check("full meter allows a pick", Sim.canPick(sim, "tower") and Sim.canPick(sim, "soldiers"))
	check("unknown pick refused", not Sim.pick(sim, "coins"))
	local coins = sim.coins
	check("tower picked", Sim.pick(sim, "tower") and #sim.towers == 1)
	check("a pick costs no coins", sim.coins == coins)
	check("meter is empty after a pick", Sim.pickCharge(sim) < 0.01 and not Sim.pick(sim, "soldiers"))
	sim.coins = 1e6
	check("soldiers picked", Sim.pick(sim, "soldiers") and sim.soldiers == 5 + Config.Picks.soldiers)
	for _ = 2, #Config.Towers.spots do
		Sim.pick(sim, "tower")
	end
	check("no tower after the last spot", #sim.towers == #Config.Towers.spots and not Sim.canPick(sim, "tower"))

	local function killed(towers: number): number
		local run = Sim.new(1, loadout)
		run.coins = 1e6
		for _ = 1, towers do
			Sim.pick(run, "tower")
		end
		local kills = 0
		while run.state == "running" and run.time < 14 do
			Sim.step(run, Sim.STEP, -11) -- the squad itself shoots at the crates
			for _, event in run.events do
				kills += if event.kind == "kill" then 1 else 0
			end
			table.clear(run.events)
		end
		return kills
	end
	check("towers kill enemies", killed(4) > killed(0) + 5)
end)

section("Bosses", function()
	-- Jumps to the boss and keeps the squad where aim says.
	local function fight(levelNumber: number, seconds: number, damage: number, aim: (any) -> number)
		local loadout = { damage = damage, rate = 1, income = 1, soldiers = 20, weapon = 1, towers = 0, towerRate = 1, towerUnlocked = true, meter = 1 }
		local sim = Sim.new(levelNumber, loadout)
		sim.time = sim.level.seconds
		sim.nextSpawn, sim.nextBarrel, sim.nextGate, sim.nextArch = #sim.level.spawns, 99, 99, 99
		local seen: { [string]: number } = {}
		local finish = sim.time + seconds
		while sim.state == "running" and sim.time < finish do
			Sim.step(sim, Sim.STEP, aim(sim))
			for _, event in sim.events do
				seen[event.kind] = (seen[event.kind] or 0) + 1
			end
			table.clear(sim.events)
		end
		return sim, seen
	end
	local function onBoss(offset: number)
		return function(sim)
			return if sim.boss then sim.boss.x + offset else 4
		end
	end
	for number, boss in Config.Bosses do
		check(`{boss.name} can be beaten`, (fight(number, 60, 1e5, onBoss(0))).state == "won")
	end

	local still = function()
		return 4
	end
	local dash = 0
	fight(2, 6, 0.01, function(sim)
		dash = math.max(dash, if sim.boss then math.abs(sim.boss.x - 4) else 0)
		return 4
	end)
	check("dasher moves sideways", dash > 5)

	local called, callEvents = fight(3, 6, 0.01, still)
	check("caller brings helpers", callEvents.call == 2 and #called.enemies > 5)
	local paid = 0
	for _, enemy in called.enemies do
		paid += if enemy.kind == "grunt" then enemy.coins else 0
	end
	check("helpers pay nothing", paid == 0)

	local hit = fight(4, 5, 0.01, still)
	local dodged, bombs = fight(4, 5, 0.01, function(sim)
		return if sim.bombs[1] then (if sim.bombs[1].x > 0 then -10.5 else 10.5) else sim.x
	end)
	check("bombs hurt a squad that stands still", hit.soldiers < 20)
	check("bombs can be dodged", (bombs.boom or 0) > 0 and dodged.soldiers > hit.soldiers)

	local function lost(side: number): number
		local sim = fight(5, 6, 1, function(sim)
			return if sim.boss then sim.boss.x + sim.shieldSide * side * 3.5 else 4
		end)
		return sim.boss.maxHp - sim.boss.hp
	end
	check("shooting past the shield works better", lost(-1) > lost(1) * 2)
end)

section("Sim", function()
	local strong = { damage = 50, rate = 3, income = 1, soldiers = 40, weapon = #Config.Weapons, towers = 0, towerRate = 1, towerUnlocked = true, meter = 1 }
	local weak = Economy.loadout(Economy.newProfile())
	for _, case in { { 1, weak }, { 5, weak }, { 1, strong }, { 12, strong } } do
		local number, loadout = case[1] :: number, case[2] :: Economy.Loadout
		local sim, ok = play(number, loadout)
		local name = `level {number} with weapon {loadout.weapon}`
		check(name .. " finishes", sim.state ~= "running")
		check(name .. " keeps numbers sane", ok)
		check(name .. " coins within limit", sim.coins <= LevelGen.maxCoins(number, sim.time) + 1e-6)
		check(name .. " progress in range", Sim.progress(sim) >= 0 and Sim.progress(sim) <= 1)
	end
	check("strong squad wins", play(1, strong).state == "won")
	local _, _, first = play(2, weak)
	local _, _, second = play(2, weak)
	check("bot run deterministic", first == second)
end)

print(`{passed} passed, {failed} failed`)
process.exit(if failed == 0 then 0 else 1)
