--!strict
-- Prices, player stats and rewards. Used by the server (which decides) and the client (which displays).

local Config = require("./Config")

export type Profile = {
	coins: number,
	gems: number,
	level: number,
	best: number, -- best progress on the current level, 0 to 1
	runs: number,
	chestAt: number, -- unix time when the free chest is ready
	dailyDay: number, -- the last day (days since 1970, UTC) the daily reward was claimed
	dailyCount: number, -- how many daily rewards have been claimed
	damage: number,
	rate: number,
	income: number,
	soldiers: number,
	weapon: number,
	mine: number, -- buildings in the base, 0 = not built
	barracks: number,
	lab: number,
	workshop: number,
	mineAt: number, -- unix time when the mine was last emptied
	sound: number, -- volume the player chose, 0 to 10
}

export type Loadout = {
	damage: number,
	rate: number,
	income: number,
	soldiers: number,
	weapon: number,
	towers: number, -- towers standing from the start
	meter: number, -- how fast the tower meter fills
}

local Economy = {}

Economy.Tracks = { "weapon", "damage", "rate", "income", "soldiers" }

function Economy.newProfile(): Profile
	return {
		coins = 0,
		gems = 0,
		level = 1,
		best = 0,
		runs = 0,
		chestAt = 0,
		dailyDay = 0,
		dailyCount = 0,
		damage = 1,
		rate = 1,
		income = 1,
		soldiers = 1,
		weapon = 1,
		mine = 0,
		barracks = 0,
		lab = 0,
		workshop = 0,
		mineAt = 0,
		sound = Config.SoundLevel,
	}
end

-- Returns the price and currency of the next step, or nil when the track is maxed out.
function Economy.price(profile: Profile, track: string): (number?, string?)
	local owned = (profile :: any)[track] :: number
	if track == "weapon" then
		local nextWeapon = Config.Weapons[owned + 1]
		if nextWeapon then
			return nextWeapon.cost, "coins"
		end
		return nil, nil
	end
	local upgrade = (Config.Upgrades :: any)[track]
	if owned >= upgrade.max then
		return nil, nil
	end
	return math.floor(upgrade.base * upgrade.growth ^ (owned - 1)), upgrade.currency
end

function Economy.canBuy(profile: Profile, track: string): boolean
	local cost, currency = Economy.price(profile, track)
	return cost ~= nil and (profile :: any)[currency :: string] >= cost
end

function Economy.buy(profile: Profile, track: string): boolean
	if not table.find(Economy.Tracks, track) or not Economy.canBuy(profile, track) then
		return false
	end
	local cost, currency = Economy.price(profile, track)
	local data = profile :: any
	data[currency :: string] -= cost :: number
	data[track] += 1
	return true
end

function Economy.loadout(profile: Profile): Loadout
	return {
		damage = 1.17 ^ (profile.damage - 1) * (1 + Config.Base.barracksDamage * profile.barracks),
		rate = 1 + 0.09 * (profile.rate - 1),
		income = 1 + 0.25 * (profile.income - 1),
		soldiers = profile.soldiers,
		weapon = profile.weapon,
		towers = profile.workshop,
		meter = 1 + Config.Base.labMeter * profile.lab,
	}
end

function Economy.levelCoinValue(level: number): number
	return Config.Level.baseCoins * Config.Level.coinGrowth ^ (level - 1)
end

function Economy.chestCoins(profile: Profile): number
	return math.floor(60 * Economy.levelCoinValue(profile.level) * Economy.loadout(profile).income)
end

function Economy.dailyReady(profile: Profile, now: number): boolean
	return now // 86400 > profile.dailyDay
end

-- Which box in the row of daily rewards is next.
function Economy.dailyIndex(profile: Profile): number
	return math.floor(profile.dailyCount) % #Config.Daily + 1
end

function Economy.dailyReward(profile: Profile, index: number): (number, number)
	local reward = Config.Daily[index]
	return math.floor(reward.coins * Economy.chestCoins(profile)), reward.gems
end

-- Pays today's reward. Returns nil when it has already been claimed.
function Economy.claimDaily(profile: Profile, now: number): (number?, number?)
	if not Economy.dailyReady(profile, now) then
		return nil, nil
	end
	local coins, gems = Economy.dailyReward(profile, Economy.dailyIndex(profile))
	profile.coins += coins
	profile.gems += gems
	profile.dailyDay = now // 86400
	profile.dailyCount += 1
	return coins, gems
end

function Economy.baseOpen(profile: Profile): boolean
	return profile.level >= Config.Base.openLevel
end

-- The price in coins of the next level of a building, or nil when it is as large as it gets.
function Economy.buildPrice(profile: Profile, building: string): number?
	local rules = Config.Base.buildings[building]
	local owned = (profile :: any)[building] :: number
	return if owned < rules.max then math.floor(rules.base * rules.growth ^ owned) else nil
end

function Economy.canBuild(profile: Profile, building: string): boolean
	local cost = Economy.buildPrice(profile, building)
	return Economy.baseOpen(profile) and cost ~= nil and profile.coins >= cost
end

function Economy.minePerHour(profile: Profile): number
	if profile.mine < 1 then
		return 0
	end
	local rules = Config.Base
	return Economy.chestCoins(profile) * (rules.mineFirst + rules.mineStep * (profile.mine - 1))
end

-- Coins waiting in the mine.
function Economy.mineCoins(profile: Profile, now: number): number
	local hours = math.clamp((now - profile.mineAt) / 3600, 0, Config.Base.mineHours)
	return math.floor(Economy.minePerHour(profile) * hours)
end

function Economy.mineFull(profile: Profile, now: number): boolean
	return profile.mine > 0 and now - profile.mineAt >= Config.Base.mineHours * 3600
end

-- Empties the mine and returns the coins. Nothing happens while there is less than one coin.
function Economy.collectMine(profile: Profile, now: number): number
	local coins = Economy.mineCoins(profile, now)
	if coins > 0 then
		profile.coins += coins
		profile.mineAt = now
	end
	return coins
end

function Economy.build(profile: Profile, building: string, now: number): boolean
	if not table.find(Config.Base.order, building) or not Economy.canBuild(profile, building) then
		return false
	end
	local cost = Economy.buildPrice(profile, building) :: number
	if building == "mine" then
		-- Pay out at the old speed first, so waiting coins are never lost or multiplied.
		if profile.mine == 0 then
			profile.mineAt = now - Config.Base.mineHeadStart
		else
			Economy.collectMine(profile, now)
		end
	end
	profile.coins -= cost
	local data = profile :: any
	data[building] += 1
	return true
end

-- How many gem milestones lie between two progress values.
function Economy.gemsBetween(before: number, after: number): number
	local gems = 0
	for _, milestone in Config.GemMilestones do
		if before < milestone and after >= milestone then
			gems += 1
		end
	end
	return gems
end

return Economy
