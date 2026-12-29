--!strict
-- One run of the game as plain data: no Instances, so it is fast on phones and can be tested
-- outside Roblox. x is sideways on the road, depth is the distance in front of the squad.

local Config = require("./Config")
local Economy = require("./Economy")
local LevelGen = require("./LevelGen")

export type Enemy = {
	kind: string,
	x: number,
	depth: number,
	hp: number,
	maxHp: number,
	coins: number,
	offset: number, -- where in the squad it aims, so enemies do not stack up
	phase: number,
	dead: boolean,
}
export type Bullet = { x: number, depth: number, vx: number, damage: number, pierce: number, last: Enemy? }
export type Barrel = { depth: number, hp: number, maxHp: number, reward: LevelGen.Reward }
export type Gate = { depth: number, left: LevelGen.Reward, right: LevelGen.Reward }
export type Arch = { x: number, depth: number, multiply: number, time: number } -- time = seconds since it stopped
export type Runner = {
	x: number,
	depth: number,
	vx: number,
	damage: number,
	pierce: number,
	last: Enemy?,
	copied: boolean, -- has been through the arch
}
export type Bomb = { x: number, left: number, fromX: number, fromDepth: number }
export type Tower = { x: number, depth: number, cooldown: number, aim: number } -- aim = angle, 0 is straight ahead
export type Event = { kind: string, x: number, depth: number, amount: number, text: string? }

export type Sim = {
	level: LevelGen.Level,
	loadout: Economy.Loadout,
	time: number,
	x: number,
	soldiers: number,
	power: number,
	rapidLeft: number,
	coins: number, -- before the income upgrade
	state: "running" | "won" | "lost",
	boss: Enemy?,
	enemies: { Enemy },
	bullets: { Bullet },
	barrels: { Barrel },
	gates: { Gate },
	arch: Arch?,
	runners: { Runner },
	towers: { Tower },
	bolts: { Bullet },
	picks: number, -- times the meter has been used
	pickSpent: number,
	bombs: { Bomb },
	shieldSide: number, -- -1 or 1 while the boss holds a shield, otherwise 0
	trickTime: number, -- seconds since the boss arrived
	nextTrick: number,
	events: { Event }, -- things that happened; the client reads and clears these
	cooldown: number,
	bossCooldown: number,
	nextSpawn: number,
	nextBarrel: number,
	nextGate: number,
	nextArch: number,
	runnerCooldown: number,
}

local Sim = {}

Sim.STEP = 1 / 60
local COLUMN = 2 -- width of the buckets used to find what a bullet hits
local GOLDEN_ANGLE = math.pi * (3 - math.sqrt(5))

local function newTower(index: number): Tower
	local spot = Config.Towers.spots[index]
	return { x = spot[1], depth = spot[2], cooldown = 0.4, aim = 0 }
end

function Sim.new(levelNumber: number, loadout: Economy.Loadout): Sim
	local towers: { Tower } = {}
	for i = 1, loadout.towers do
		towers[i] = newTower(i)
	end
	return {
		level = LevelGen.get(levelNumber),
		loadout = loadout,
		time = 0,
		x = 4,
		soldiers = loadout.soldiers,
		power = 1,
		rapidLeft = 0,
		coins = 0,
		state = "running" :: "running",
		boss = nil,
		enemies = {},
		bullets = {},
		barrels = {},
		gates = {},
		arch = nil,
		runners = {},
		towers = towers,
		bolts = {},
		picks = 0,
		pickSpent = 0,
		bombs = {},
		shieldSide = 0,
		trickTime = 0,
		nextTrick = 1.5,
		events = {},
		cooldown = 0,
		bossCooldown = 0,
		nextSpawn = 1,
		nextBarrel = 1,
		nextGate = 1,
		nextArch = 1,
		runnerCooldown = 0,
	}
end

-- Where in its walk enemy number index of the timetable is.
function Sim.phase(index: number): number
	return (index * 1.7) % (2 * math.pi)
end

-- Position of soldier number i relative to the squad's centre (sideways, forwards).
function Sim.formation(i: number): (number, number)
	local radius = Config.Squad.spacing * math.sqrt(i - 1)
	local angle = (i - 1) * GOLDEN_ANGLE
	return math.cos(angle) * radius, math.sin(angle) * radius
end

-- Where a soldier stands across the road. Large squads are squeezed in at the railing.
function Sim.soldierX(centre: number, sideways: number): number
	local limit = Config.Road.halfWidth - 0.5
	return math.clamp(centre + sideways, -limit, limit)
end

function Sim.squadRadius(soldiers: number): number
	return Config.Squad.spacing * math.sqrt(math.max(0, soldiers - 1)) + 0.8
end

function Sim.progress(sim: Sim): number
	if sim.state == "won" then
		return 1
	end
	local bossShare = Config.Level.bossShare
	local progress = math.min(1, sim.time / sim.level.seconds) * (1 - bossShare)
	if sim.boss then
		progress += bossShare * 0.99 * (1 - math.max(0, sim.boss.hp) / sim.boss.maxHp)
	end
	return progress
end

function Sim.rewardText(reward: LevelGen.Reward): string
	if reward.kind == "add" then
		return "+" .. reward.amount
	elseif reward.kind == "multiply" then
		return "x" .. reward.amount
	elseif reward.kind == "power" then
		return "+" .. math.floor(reward.amount * 100 + 0.5) .. "% DMG"
	end
	return "RAPID FIRE"
end

local function emit(sim: Sim, kind: string, x: number, depth: number, amount: number, text: string?)
	table.insert(sim.events, { kind = kind, x = x, depth = depth, amount = amount, text = text })
end

local function giveReward(sim: Sim, reward: LevelGen.Reward)
	if sim.state ~= "running" then
		return
	end
	if reward.kind == "add" then
		sim.soldiers = math.min(Config.Squad.max, sim.soldiers + reward.amount)
	elseif reward.kind == "multiply" then
		sim.soldiers = math.min(Config.Squad.max, sim.soldiers * reward.amount)
	elseif reward.kind == "power" then
		sim.power += reward.amount
	elseif reward.kind == "rapid" then
		sim.rapidLeft = math.max(sim.rapidLeft, reward.amount)
	end
	emit(sim, "reward", sim.x, 0, reward.amount, Sim.rewardText(reward))
end

local function loseSoldiers(sim: Sim, amount: number)
	sim.soldiers = math.max(0, sim.soldiers - amount)
	emit(sim, "hurt", sim.x, 0, amount)
	if sim.soldiers == 0 then
		sim.state = "lost"
	end
end

local function spawnDue(sim: Sim)
	local level = sim.level
	while true do
		local entry = level.spawns[sim.nextSpawn]
		if not entry or entry.t > sim.time then
			break
		end
		-- When the road is full, wait. Nothing is skipped, so the coin limit still holds.
		if entry.kind ~= "boss" and #sim.enemies >= Config.Horde.maxAlive then
			break
		end
		sim.nextSpawn += 1
		local enemy: Enemy = {
			kind = entry.kind,
			x = entry.x,
			depth = entry.depth,
			hp = entry.hp,
			maxHp = entry.hp,
			coins = entry.coins,
			offset = ((sim.nextSpawn * 0.618) % 1) * 2 - 1,
			phase = Sim.phase(sim.nextSpawn - 1),
			dead = false,
		}
		table.insert(sim.enemies, enemy)
		if entry.kind == "boss" then
			sim.boss = enemy
			emit(sim, "boss", enemy.x, enemy.depth, 0)
		end
	end

	local barrel = level.barrels[sim.nextBarrel]
	if barrel and barrel.t <= sim.time then
		sim.nextBarrel += 1
		table.insert(sim.barrels, {
			depth = Config.Road.spawnDepth,
			hp = barrel.hp,
			maxHp = barrel.hp,
			reward = barrel.reward,
		})
	end

	local gate = level.gates[sim.nextGate]
	if gate and gate.t <= sim.time then
		sim.nextGate += 1
		table.insert(sim.gates, { depth = Config.Road.spawnDepth, left = gate.left, right = gate.right })
	end

	local arch = level.arches[sim.nextArch]
	if arch and arch.t <= sim.time then
		sim.nextArch += 1
		sim.arch = { x = Config.Arch.centre, depth = Config.Road.spawnDepth, multiply = arch.multiply, time = 0 }
	end
end

local function shoot(sim: Sim, dt: number)
	local weapon = Config.Weapons[sim.loadout.weapon]
	sim.cooldown -= dt
	if sim.cooldown > 0 then
		return
	end
	local rate = weapon.rate * sim.loadout.rate * (if sim.rapidLeft > 0 then 1.7 else 1)
	sim.cooldown = math.max(0, sim.cooldown + 1 / rate)

	local shooters = math.min(sim.soldiers, Config.Squad.bulletsPerVolley)
	local damage = weapon.damage * sim.loadout.damage * sim.power * sim.soldiers / shooters
	for i = 1, shooters do
		-- Spread the shooters evenly over the squad, not only its middle.
		local x, forward = Sim.formation(1 + math.floor((i - 1) * sim.soldiers / shooters))
		for pellet = 1, weapon.pellets do
			local fan = if weapon.pellets == 1 then 0 else (pellet - 1) / (weapon.pellets - 1) * 2 - 1
			table.insert(sim.bullets, {
				x = Sim.soldierX(sim.x, x),
				depth = forward + 1.5,
				vx = fan * weapon.spread,
				damage = damage,
				pierce = weapon.pierce,
				last = nil,
			})
		end
	end
	emit(sim, "shot", sim.x, 0, shooters)
end

local function killEnemy(sim: Sim, enemy: Enemy)
	enemy.dead = true
	sim.coins += enemy.coins
	emit(sim, "kill", enemy.x, enemy.depth, enemy.coins, enemy.kind)
	if enemy == sim.boss and sim.state == "running" then
		sim.state = "won"
	end
end

local function hitBarrel(sim: Sim, barrel: Barrel, damage: number)
	barrel.hp -= damage
	if barrel.hp <= 0 then
		emit(sim, "break", Config.Road.powerLaneX, barrel.depth, 0)
		giveReward(sim, barrel.reward)
	end
end

-- Moves bullets or runners forwards and lets them hit whatever is in the way.
local function moveShots(sim: Sim, shots: { any }, speed: number, dt: number)
	if #shots == 0 then
		return
	end
	local columns: { [number]: { Enemy } } = {}
	for _, enemy in sim.enemies do
		local radius = Config.Enemies[enemy.kind].hit
		for column = math.floor((enemy.x - radius) / COLUMN), math.floor((enemy.x + radius) / COLUMN) do
			local list = columns[column]
			if list then
				table.insert(list, enemy)
			else
				columns[column] = { enemy }
			end
		end
	end

	for i = #shots, 1, -1 do
		local bullet = shots[i]
		local from = bullet.depth
		bullet.depth += speed * dt
		bullet.x += bullet.vx * dt
		local alive = bullet.depth < Config.Road.spawnDepth + 5 and math.abs(bullet.x) < Config.Road.halfWidth + 1

		if alive then
			for _, barrel in sim.barrels do
				if
					barrel.hp > 0
					and bullet.x < Config.Road.laneSplit
					and from <= barrel.depth + 1.5
					and bullet.depth >= barrel.depth - 1.5
				then
					hitBarrel(sim, barrel, bullet.damage)
					alive = false
					break
				end
			end
		end

		local list = columns[math.floor(bullet.x / COLUMN)]
		while alive and list do
			local nearest: Enemy? = nil
			for _, enemy in list do
				if not enemy.dead and enemy ~= bullet.last and (not nearest or enemy.depth < nearest.depth) then
					local radius = Config.Enemies[enemy.kind].hit
					if
						math.abs(enemy.x - bullet.x) <= radius
						and enemy.depth + radius >= from
						and enemy.depth - radius <= bullet.depth
					then
						nearest = enemy
					end
				end
			end
			if not nearest then
				break
			end
			if nearest == sim.boss and sim.shieldSide ~= 0 and (bullet.x - nearest.x) * sim.shieldSide > 0 then
				emit(sim, "block", bullet.x, nearest.depth, 0)
				alive = false
				break
			end
			nearest.hp -= bullet.damage
			bullet.last = nearest
			if nearest.hp <= 0 then
				killEnemy(sim, nearest)
			end
			bullet.pierce -= 1
			alive = bullet.pierce >= 0
		end

		if not alive then
			shots[i] = shots[#shots]
			shots[#shots] = nil
		end
	end
end

-- Damage per second of the whole squad.
local function squadFire(sim: Sim): number
	local weapon = Config.Weapons[sim.loadout.weapon]
	local one = weapon.damage * weapon.pellets * weapon.rate * sim.loadout.damage * sim.loadout.rate
	return one * sim.power * sim.soldiers
end

-- The arch slides in, swings from side to side for a while and then disappears.
local function moveArch(sim: Sim, dt: number)
	local arch = sim.arch
	if not arch then
		return
	end
	local rules = Config.Arch
	if arch.depth > rules.holdDepth then
		arch.depth = math.max(rules.holdDepth, arch.depth - Config.Road.scrollSpeed * dt)
		if arch.depth == rules.holdDepth then
			emit(sim, "stream", sim.x, 0, arch.multiply)
		end
		return
	end
	arch.time += dt
	arch.x = rules.centre + math.sin(arch.time * rules.swingSpeed) * rules.swing
	if arch.time >= rules.seconds then
		sim.arch = nil
		return
	end

	sim.runnerCooldown -= dt
	if sim.runnerCooldown <= 0 and #sim.runners < Config.Runners.max then
		sim.runnerCooldown = Config.Runners.interval
		table.insert(sim.runners, {
			x = Sim.soldierX(sim.x, ((sim.time * 7.3) % 1 - 0.5) * 2),
			depth = 1,
			vx = 0,
			damage = squadFire(sim) * Config.Runners.power,
			pierce = 0,
			last = nil,
			copied = false,
		})
	end
end

-- How full the meter for the next pick is, 0 to 1.
function Sim.pickCharge(sim: Sim): number
	local costs = Config.Picks.costs
	local cost = costs[math.min(sim.picks + 1, #costs)]
	local earned = sim.coins / Economy.levelCoinValue(sim.level.number) * sim.loadout.meter
	return math.clamp((earned - sim.pickSpent) / cost, 0, 1)
end

function Sim.canPick(sim: Sim, choice: string): boolean
	if sim.state ~= "running" or Sim.pickCharge(sim) < 1 then
		return false
	elseif choice == "tower" then
		return sim.loadout.towerUnlocked and #sim.towers < #Config.Towers.spots
	end
	return choice == "soldiers" and sim.soldiers < Config.Squad.max
end

-- Spends a full meter on a tower or soldiers.
function Sim.pick(sim: Sim, choice: string): boolean
	if not Sim.canPick(sim, choice) then
		return false
	end
	local costs = Config.Picks.costs
	sim.pickSpent += costs[math.min(sim.picks + 1, #costs)]
	sim.picks += 1
	if choice == "soldiers" then
		giveReward(sim, { kind = "add", amount = Config.Picks.soldiers })
		return true
	end
	local tower = newTower(#sim.towers + 1)
	table.insert(sim.towers, tower)
	emit(sim, "tower", tower.x, tower.depth, #sim.towers)
	return true
end

-- Every tower shoots at the enemy that is closest to the squad.
local function fireTowers(sim: Sim, dt: number)
	if #sim.towers == 0 then
		return
	end
	local rules = Config.Towers
	local nearest: Enemy? = nil
	for _, enemy in sim.enemies do
		if not enemy.dead and enemy.depth > 6 and (not nearest or enemy.depth < nearest.depth) then
			nearest = enemy
		end
	end
	if not nearest then
		return
	end
	for _, tower in sim.towers do
		tower.cooldown = math.max(0, tower.cooldown - dt)
		if tower.cooldown > 0 or nearest.depth <= tower.depth + 2 then
			continue
		end
		tower.cooldown = rules.interval / sim.loadout.towerRate
		-- Aim where the enemy will be when the bolt arrives.
		local speed = rules.boltSpeed
		local time = (nearest.depth - tower.depth) / (speed + Config.Enemies[nearest.kind].speed)
		local vx = (nearest.x - tower.x) / time
		tower.aim = math.atan2(vx, speed)
		table.insert(sim.bolts, {
			x = tower.x,
			depth = tower.depth,
			vx = vx,
			damage = squadFire(sim) * rules.power * rules.interval,
			pierce = rules.pierce,
			last = nil,
		})
		emit(sim, "bolt", tower.x, tower.depth, 0)
	end
end

local function copyRunners(sim: Sim)
	local arch = sim.arch
	if not arch then
		return
	end
	for i = 1, #sim.runners do
		local runner = sim.runners[i]
		if runner.copied or runner.depth < arch.depth then
			continue
		end
		runner.copied = true
		if math.abs(runner.x - arch.x) > Config.Arch.halfWidth then
			continue
		end
		emit(sim, "copy", runner.x, arch.depth, arch.multiply)
		for copy = 1, arch.multiply - 1 do
			if #sim.runners >= Config.Runners.max then
				break
			end
			local side = if copy % 2 == 0 then 1 else -1
			local clone = table.clone(runner)
			clone.vx = side * Config.Runners.fan
			table.insert(sim.runners, clone)
		end
	end
end

-- What makes each boss different. Runs while the boss is alive.
local function moveBoss(sim: Sim, dt: number)
	local boss = sim.boss
	if not boss or boss.dead then
		return
	end
	local rules = Config.BossTricks
	local trick = sim.level.boss.trick
	sim.trickTime += dt
	if trick == "dash" and boss.depth >= Config.Horde.homeDepth then
		boss.x = rules.dashCentre + math.sin(sim.trickTime * rules.dashSpeed) * rules.dashSwing
	elseif trick == "shield" then
		sim.shieldSide = if sim.trickTime // rules.shieldSeconds % 2 == 0 then -1 else 1
	end

	if sim.trickTime < sim.nextTrick then
		return
	end
	if trick == "call" then
		sim.nextTrick += rules.callSeconds
		if #sim.enemies + rules.callCount > Config.Horde.maxAlive then
			return
		end
		emit(sim, "call", boss.x, boss.depth, 0)
		local left, right = Config.Road.laneSplit + 1.5, Config.Road.halfWidth - 1.5
		for i = 1, rules.callCount do
			local hp = sim.level.health * rules.callHealth
			table.insert(sim.enemies, {
				kind = "grunt",
				x = math.clamp(boss.x + (i - (rules.callCount + 1) / 2) * 2.5, left, right),
				depth = math.max(Config.Horde.contactDepth, boss.depth - 5),
				hp = hp,
				maxHp = hp,
				coins = 0, -- helpers pay nothing, so the coin limit still holds
				offset = (i - 1) / (rules.callCount - 1) * 2 - 1,
				phase = i,
				dead = false,
			})
		end
	elseif trick == "bomb" then
		sim.nextTrick += rules.bombSeconds
		emit(sim, "throw", boss.x, boss.depth, 0)
		table.insert(sim.bombs, { x = sim.x, left = rules.bombFuse, fromX = boss.x, fromDepth = boss.depth })
	end
end

local function moveBombs(sim: Sim, dt: number)
	local rules = Config.BossTricks
	for i = #sim.bombs, 1, -1 do
		local bomb = sim.bombs[i]
		bomb.left -= dt
		if bomb.left <= 0 then
			table.remove(sim.bombs, i)
			emit(sim, "boom", bomb.x, 0, 0)
			local hit = 0
			for soldier = 1, sim.soldiers do
				local sideways, forwards = Sim.formation(soldier)
				local dx = Sim.soldierX(sim.x, sideways) - bomb.x
				if dx * dx + forwards * forwards <= rules.bombRadius ^ 2 then
					hit += 1
				end
			end
			if hit > 0 and sim.state == "running" then
				loseSoldiers(sim, math.ceil(hit * rules.bombShare))
			end
		end
	end
end

local function moveEnemies(sim: Sim, dt: number)
	local horde = Config.Horde
	local radius = Sim.squadRadius(sim.soldiers)
	local enemies = sim.enemies
	sim.bossCooldown -= dt
	for i = #enemies, 1, -1 do
		local enemy = enemies[i]
		if not enemy.dead and sim.state == "running" then
			local kind = Config.Enemies[enemy.kind]
			enemy.depth = math.max(horde.contactDepth, enemy.depth - kind.speed * dt)
			if enemy.depth < horde.homeDepth then
				local target = sim.x + enemy.offset * radius
				local reach = horde.homeSpeed * dt * (if enemy.depth <= horde.contactDepth then 3 else 1)
				enemy.x += math.clamp(target - enemy.x, -reach, reach)
			end
			if enemy.depth <= horde.contactDepth and math.abs(enemy.x - sim.x) <= radius + kind.radius then
				if enemy == sim.boss then
					if sim.bossCooldown <= 0 then
						sim.bossCooldown = 0.12
						loseSoldiers(sim, kind.bite)
					end
				else
					enemy.dead = true
					loseSoldiers(sim, kind.bite)
				end
			end
		end
		if enemy.dead then
			enemies[i] = enemies[#enemies]
			enemies[#enemies] = nil
		end
	end
end

local function moveProps(sim: Sim, dt: number)
	local distance = Config.Road.scrollSpeed * dt
	for i = #sim.barrels, 1, -1 do
		local barrel = sim.barrels[i]
		barrel.depth -= distance
		if barrel.hp <= 0 or barrel.depth < -8 then
			table.remove(sim.barrels, i)
		end
	end
	for i = #sim.gates, 1, -1 do
		local gate = sim.gates[i]
		gate.depth -= distance
		if gate.depth <= 0 then
			table.remove(sim.gates, i)
			giveReward(sim, if sim.x < 0 then gate.left else gate.right)
		end
	end
end

-- Advances the run by dt seconds. Call with Sim.STEP. targetX is where the player wants the squad.
function Sim.step(sim: Sim, dt: number, targetX: number)
	if sim.state ~= "running" then
		return
	end
	sim.time += dt
	sim.rapidLeft = math.max(0, sim.rapidLeft - dt)

	local limit = Config.Road.halfWidth - 1
	local reach = Config.Squad.moveSpeed * dt
	sim.x += math.clamp(math.clamp(targetX, -limit, limit) - sim.x, -reach, reach)

	spawnDue(sim)
	shoot(sim, dt)
	moveArch(sim, dt)
	moveShots(sim, sim.bullets, Config.Squad.bulletSpeed, dt)
	fireTowers(sim, dt)
	moveShots(sim, sim.bolts, Config.Towers.boltSpeed, dt)
	moveShots(sim, sim.runners, Config.Runners.speed, dt)
	copyRunners(sim)
	moveBoss(sim, dt)
	moveEnemies(sim, dt)
	moveBombs(sim, dt)
	moveProps(sim, dt)
end

return Sim
