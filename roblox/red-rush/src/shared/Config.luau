--!strict
-- All balance numbers live here. Change these to make the game easier or harder.

export type Weapon = {
	name: string,
	damage: number,
	rate: number, -- shots per second per soldier
	pellets: number, -- bullets per shot
	spread: number, -- sideways speed of the outermost pellet, studs per second
	pierce: number, -- how many extra enemies one bullet goes through
	cost: number,
	color: { number }, -- bullet colour, RGB 0-255
}

export type EnemyKind = {
	hp: number, -- multiplied by the level's health
	speed: number, -- studs per second towards the squad
	radius: number, -- how close it has to be to bite
	hit: number, -- bullets this close to its centre hit; a bit generous on purpose
	scale: number, -- visual size
	coins: number, -- multiplied by the level's coin value
	bite: number, -- soldiers lost when it reaches the squad
}

export type ShopItem = {
	name: string,
	title: string,
	kind: "product" | "pass",
	id: number,
	price: number, -- in Robux
	chests: number,
	gems: number,
	once: boolean,
}

local Config = {}

-- The name shown in the game. Change it here only.
Config.Title = "BRIDGE BLASTERS"

Config.Road = {
	halfWidth = 12,
	laneSplit = -3.5, -- power-ups come left of this, the horde comes right of it
	powerLaneX = -7.75,
	spawnDepth = 125,
	scrollSpeed = 13,
}

Config.Squad = {
	max = 40,
	moveSpeed = 48,
	spacing = 1.3,
	scale = 1.35, -- visual size of a soldier
	bulletSpeed = 130,
	bulletsPerVolley = 10, -- larger squads fire stronger bullets instead of more
}

Config.Horde = {
	homeDepth = 26, -- enemies start turning towards the squad at this distance
	homeSpeed = 9,
	contactDepth = 1.8,
	maxAlive = 130,
}

-- The big moment: an arch slides across the road while the squad sends a stream of runners ahead.
-- Runners that pass through the arch are multiplied.
Config.Arch = {
	holdDepth = 45, -- where the arch stops
	seconds = 8, -- how long it stays there
	halfWidth = 3.6,
	centre = 4,
	swing = 4.5, -- how far it slides to each side of the centre
	swingSpeed = 1.1,
	multiply = 3,
	shares = { 0.05, 0.45 }, -- when it appears, as a share of the level
}

Config.Runners = {
	max = 90,
	interval = 0.1, -- seconds between runners
	speed = 32, -- studs per second
	fan = 5, -- sideways speed of the copies made by the arch
	power = 0.05, -- damage of one runner, as seconds of fire from the whole squad
}

-- Kills fill a meter. When it is full the player picks a crossbow tower or more soldiers.
-- It costs none of the coins, so helping yourself in a run never slows down the upgrades.
Config.Picks = {
	costs = { 15, 40, 60, 80, 100 }, -- coins earned per pick, times the level's coin value; the last one repeats
	soldiers = 1,
}

Config.Towers = {
	spots = { { 11.4, 4 }, { -11.4, 4 }, { 11.4, 12 }, { -11.4, 12 } }, -- x and depth
	interval = 0.6, -- seconds between bolts
	power = 0.2, -- firepower of one tower compared with the whole squad
	boltSpeed = 95,
	pierce = 2,
}

Config.Weapons = {
	{ name = "Pistol", damage = 10, rate = 4, pellets = 1, spread = 0, pierce = 0, cost = 0, color = { 255, 244, 170 } },
	{ name = "SMG", damage = 9, rate = 7, pellets = 1, spread = 0, pierce = 0, cost = 55, color = { 255, 205, 90 } },
	{ name = "Shotgun", damage = 12, rate = 3.5, pellets = 3, spread = 7, pierce = 0, cost = 900, color = { 255, 150, 60 } },
	{ name = "Rifle", damage = 22, rate = 6, pellets = 1, spread = 0, pierce = 1, cost = 13000, color = { 140, 255, 150 } },
	{ name = "Minigun", damage = 20, rate = 13, pellets = 1, spread = 0, pierce = 1, cost = 78000, color = { 110, 220, 255 } },
	{ name = "Railgun", damage = 75, rate = 6, pellets = 1, spread = 0, pierce = 5, cost = 290000, color = { 215, 130, 255 } },
} :: { Weapon }

Config.Enemies = {
	grunt = { hp = 0.6, speed = 15, radius = 1.2, hit = 2.3, scale = 1.5, coins = 0.65, bite = 1 },
	runner = { hp = 0.36, speed = 25, radius = 0.9, hit = 2, scale = 1.4, coins = 0.65, bite = 1 },
	brute = { hp = 13, speed = 12, radius = 2.4, hit = 3.8, scale = 2.4, coins = 8, bite = 4 },
	boss = { hp = 150, speed = 8, radius = 4, hit = 5.5, scale = 4, coins = 60, bite = 1 },
} :: { [string]: EnemyKind }

-- Bosses take turns, one per level. trick decides what a boss does (see moveBoss in Sim).
Config.Bosses = {
	{ name = "RED KING", tip = "Shoot him before he reaches you!", trick = "none", hp = 1, tint = nil },
	{ name = "DASHER", tip = "Follow him from side to side!", trick = "dash", hp = 0.85, tint = { 255, 170, 30 } },
	{ name = "CALLER", tip = "He calls for help!", trick = "call", hp = 0.85, tint = { 90, 220, 90 } },
	{ name = "BOMBER", tip = "Get out of the red circles!", trick = "bomb", hp = 0.95, tint = { 40, 40, 55 } },
	{ name = "GUARDIAN", tip = "Shoot past the shield!", trick = "shield", hp = 0.75, tint = { 70, 150, 255 } },
}

Config.BossTricks = {
	dashCentre = 4,
	dashSwing = 6,
	dashSpeed = 1.3,
	callSeconds = 4,
	callCount = 5,
	callHealth = 2.5, -- times the level's health
	bombSeconds = 2.8, -- time between bombs
	bombFuse = 1.5, -- warning time before one lands
	bombRadius = 5.5,
	bombShare = 0.5, -- part of the soldiers inside the circle that are lost
	shieldSeconds = 3.5, -- time before the shield moves to the other side
}

Config.Level = {
	baseSeconds = 45,
	secondsPerLevel = 2,
	maxSeconds = 75,
	baseHealth = 16,
	healthGrowth = 1.93, -- per level
	-- Shapes the curve level by level: a gentle start, then a push in the middle. Later levels use 1.
	shapeHealth = { 0.45, 0.42, 0.65, 1, 1.4, 1.6, 1.8, 1.4, 1.2, 1.1, 1.3, 1.3 },
	easeCrowd = { 0.65, 0.65, 0.8 },
	healthRamp = 13, -- extra health at the end of a level compared with its start
	baseCoins = 1.7,
	coinGrowth = 1.5, -- per level
	bossShare = 0.1, -- the last part of the progress bar is the boss
}

-- Gems are paid once per level the first time the player gets this far.
Config.GemMilestones = { 0.25, 0.5, 0.75, 1 }

Config.Upgrades = {
	damage = { base = 26, growth = 1.58, max = 60, currency = "coins" },
	rate = { base = 58, growth = 1.39, max = 25, currency = "coins" },
	income = { base = 61, growth = 1.9, max = 30, currency = "coins" },
	soldiers = { base = 5, growth = 1.8, max = 10, currency = "gems" },
}

Config.Chest = {
	seconds = 10 * 60,
	gems = 1,
}

-- One claim per day (UTC). A missed day never resets the row. coins is counted in free chests.
Config.Daily = {
	{ coins = 1, gems = 1 },
	{ coins = 1.5, gems = 1 },
	{ coins = 2, gems = 2 },
	{ coins = 2.5, gems = 2 },
	{ coins = 3, gems = 3 },
	{ coins = 4, gems = 3 },
	{ coins = 6, gems = 6 },
}

-- The base between runs. Buildings start at 0, which means not built yet.
Config.Base = {
	openLevel = 2, -- the base opens when the player reaches this level
	order = { "mine", "barracks", "lab", "workshop" },
	buildings = {
		mine = { base = 90, growth = 2.7, max = 10 },
		barracks = { base = 140, growth = 2.8, max = 10 },
		lab = { base = 200, growth = 3.4, max = 8 },
		workshop = { base = 120, growth = 3.2, max = 10 }, -- the crossbows,
	} :: { [string]: { base: number, growth: number, max: number } },
	mineFirst = 1, -- free chests worth of coins per hour at level 1
	mineStep = 0.5, -- extra per level
	mineHours = 8, -- the mine is full after this long
	mineHeadStart = 3600, -- seconds of digging already in a new mine
	barracksDamage = 0.05, -- extra damage per level
	crossbowRate = 0.1, -- extra shooting speed per level after the first
	crossbowLevels = { 1, 5, 9 }, -- each of these levels adds a crossbow that stands ready from the start
	labMeter = 0.06, -- how much faster the tower meter fills per level
}

-- What can be bought with Robux. An id of 0 means that the item does not exist on Roblox yet: it is then
-- hidden for players, and free to try in Studio. Everything here can also be earned by playing.
-- chests = coins, counted in free chests, so a pack is worth the same on every level.
Config.Shop = {
	{ name = "starter", title = "STARTER PACK", kind = "product", id = 0, price = 99, chests = 10, gems = 30, once = true },
	{ name = "doubleCoins", title = "2X COINS", kind = "pass", id = 0, price = 199, chests = 0, gems = 0, once = true },
	{ name = "coins", title = "BAG OF COINS", kind = "product", id = 0, price = 79, chests = 12, gems = 0, once = false },
	{ name = "gems", title = "20 GEMS", kind = "product", id = 0, price = 49, chests = 0, gems = 20, once = false },
	{ name = "manyGems", title = "120 GEMS", kind = "product", id = 0, price = 199, chests = 0, gems = 120, once = false },
} :: { ShopItem }

Config.SoundLevel = 5 -- volume for new players, from 0 to 10

-- The look changes every third level.
Config.Biomes = {
	{
		name = "Harbor", ground = { 38, 125, 190 }, sky = { 150, 215, 255 }, road = { 116, 122, 134 }, trim = { 245, 178, 60 },
		walls = { { 244, 236, 222 }, { 240, 158, 128 }, { 128, 178, 220 } },
		glass = { 70, 120, 170 }, roof = { 214, 84, 72 }, grass = { 116, 196, 92 }, leaf = { 72, 164, 84 },
	},
	{
		name = "Desert", ground = { 222, 178, 112 }, sky = { 255, 222, 170 }, road = { 150, 120, 96 }, trim = { 70, 150, 160 },
		walls = { { 240, 212, 168 }, { 214, 140, 96 }, { 250, 236, 208 } },
		glass = { 90, 120, 130 }, roof = { 184, 92, 64 }, grass = { 206, 170, 100 }, leaf = { 116, 158, 82 },
	},
	{
		name = "Glacier", ground = { 222, 238, 250 }, sky = { 205, 228, 246 }, road = { 118, 138, 164 }, trim = { 90, 110, 220 },
		walls = { { 196, 214, 236 }, { 140, 164, 208 }, { 230, 226, 240 } },
		glass = { 74, 104, 168 }, roof = { 246, 250, 255 }, grass = { 240, 248, 255 }, leaf = { 96, 156, 158 },
	},
	{
		name = "Volcano", ground = { 214, 74, 30 }, sky = { 130, 40, 36 }, road = { 74, 66, 74 }, trim = { 255, 140, 40 },
		walls = { { 98, 84, 98 }, { 126, 92, 92 }, { 78, 74, 94 } },
		glass = { 255, 176, 80 }, roof = { 150, 52, 46 }, grass = { 88, 76, 84 }, leaf = { 156, 74, 54 },
	},
}
Config.LevelsPerBiome = 3

return Config
