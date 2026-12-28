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
	damage: number,
	rate: number,
	income: number,
	soldiers: number,
	weapon: number,
}

export type Loadout = {
	damage: number,
	rate: number,
	income: number,
	soldiers: number,
	weapon: number,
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
		damage = 1,
		rate = 1,
		income = 1,
		soldiers = 1,
		weapon = 1,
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
		damage = 1.17 ^ (profile.damage - 1),
		rate = 1 + 0.09 * (profile.rate - 1),
		income = 1 + 0.25 * (profile.income - 1),
		soldiers = profile.soldiers,
		weapon = profile.weapon,
	}
end

function Economy.levelCoinValue(level: number): number
	return Config.Level.baseCoins * Config.Level.coinGrowth ^ (level - 1)
end

function Economy.chestCoins(profile: Profile): number
	return math.floor(60 * Economy.levelCoinValue(profile.level) * Economy.loadout(profile).income)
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
