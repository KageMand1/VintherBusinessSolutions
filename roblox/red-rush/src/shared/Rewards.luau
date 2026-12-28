--!strict
-- Turns a finished run into rewards. The client's report is never trusted as it is: coins and
-- progress are cut down to what was possible in the time the server measured.

local Config = require("./Config")
local Economy = require("./Economy")
local LevelGen = require("./LevelGen")

export type Report = { coins: number, progress: number, won: boolean }
export type Result = {
	coins: number,
	bonus: number,
	gems: number,
	progress: number,
	won: boolean,
	newBest: boolean,
	level: number,
}

local Rewards = {}

local GRACE_SECONDS = 1

local function cleanNumber(value: any): number
	-- value ~= value is only true for NaN
	if type(value) ~= "number" or value ~= value or value < 0 then
		return 0
	end
	return value
end

function Rewards.finish(profile: Economy.Profile, report: any, elapsed: number, income: number): Result
	local data = if type(report) == "table" then report else {}
	local level = LevelGen.get(profile.level)
	local bossShare = Config.Level.bossShare
	local time = elapsed + GRACE_SECONDS

	local bossReached = time >= level.seconds
	local won = data.won == true and bossReached
	local limit = if bossReached then 0.999 else time / level.seconds * (1 - bossShare)
	local progress = if won then 1 else math.min(cleanNumber(data.progress), limit)

	local raw = math.min(cleanNumber(data.coins), LevelGen.maxCoins(profile.level, time))
	local coins = math.floor(raw * income)
	local bonus = if won then math.floor(coins * 0.5) else 0
	local gems = Economy.gemsBetween(profile.best, progress)

	local result: Result = {
		coins = coins,
		bonus = bonus,
		gems = gems,
		progress = progress,
		won = won,
		newBest = progress > profile.best,
		level = profile.level,
	}

	profile.coins += coins + bonus
	profile.gems += gems
	profile.runs += 1
	if won then
		profile.level += 1
		profile.best = 0
	else
		profile.best = math.max(profile.best, progress)
	end
	return result
end

return Rewards
