--!strict
-- The server decides everything that is worth something: runs, rewards, purchases and the chest.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Economy = require(ReplicatedStorage.Shared.Economy)
local Rewards = require(ReplicatedStorage.Shared.Rewards)
local PlayerData = require(script.Parent.PlayerData)
local Shop = require(script.Parent.Shop)

local LOAD_WAIT_SECONDS = 20
local REQUESTS_PER_SECOND = 10

type Run = { startedAt: number, loadout: Economy.Loadout }
type Bucket = { tokens: number, at: number }
type Reply = { [string]: any }

local runs: { [Player]: Run } = {}
local buckets: { [Player]: Bucket } = {}

local function allow(player: Player): boolean
	local now = os.clock()
	local bucket = buckets[player] or { tokens = REQUESTS_PER_SECOND, at = now }
	buckets[player] = bucket
	bucket.tokens = math.min(REQUESTS_PER_SECOND, bucket.tokens + (now - bucket.at) * REQUESTS_PER_SECOND)
	bucket.at = now
	if bucket.tokens < 1 then
		return false
	end
	bucket.tokens -= 1
	return true
end

local function showLevel(player: Player, profile: Economy.Profile)
	local stats = player:FindFirstChild("leaderstats")
	if not stats then
		local folder = Instance.new("Folder")
		folder.Name = "leaderstats"
		local value = Instance.new("IntValue")
		value.Name = "Level"
		value.Parent = folder
		folder.Parent = player
		stats = folder
	end
	local level = (stats :: Instance):FindFirstChild("Level") :: IntValue
	level.Value = profile.level
end

local function waitForProfile(player: Player): Economy.Profile?
	local deadline = os.clock() + LOAD_WAIT_SECONDS
	while not PlayerData.get(player) and player.Parent == Players and os.clock() < deadline do
		task.wait(0.1)
	end
	return PlayerData.get(player)
end

-- Each action returns ok and any extra fields for the reply.
local actions: { [string]: (Player, Economy.Profile, any) -> (boolean, Reply?) } = {}

function actions.load()
	return true, nil
end

function actions.start(player, profile)
	local loadout = Economy.loadout(profile)
	runs[player] = { startedAt = os.clock(), loadout = loadout }
	return true, { loadout = loadout, level = profile.level }
end

function actions.finish(player, profile, report)
	local run = runs[player]
	if not run then
		return false, nil
	end
	runs[player] = nil
	local result = Rewards.finish(profile, report, os.clock() - run.startedAt, run.loadout.income)
	showLevel(player, profile)
	return true, { result = result }
end

function actions.buy(_, profile, track)
	-- Buying during a run is fine: the run keeps the loadout it started with.
	if type(track) ~= "string" then
		return false, nil
	end
	return Economy.buy(profile, track), nil
end

function actions.chest(_, profile)
	local now = os.time()
	if now < profile.chestAt then
		return false, nil
	end
	local coins = Economy.chestCoins(profile)
	local gems = Config.Chest.gems
	profile.coins += coins
	profile.gems += gems
	profile.chestAt = now + Config.Chest.seconds
	return true, { coins = coins, gems = gems }
end

function actions.daily(_, profile)
	local coins, gems = Economy.claimDaily(profile, os.time())
	return coins ~= nil, { coins = coins, gems = gems }
end

function actions.build(_, profile, building)
	if type(building) ~= "string" then
		return false, nil
	end
	return Economy.build(profile, building, os.time()), nil
end

function actions.collect(_, profile)
	local coins = Economy.collectMine(profile, os.time())
	return coins > 0, { coins = coins }
end

function actions.sound(_, profile, level)
	if type(level) ~= "number" or level ~= level then
		return false, nil
	end
	profile.sound = math.clamp(math.floor(level), 0, 10)
	return true, nil
end

-- Only answers yes in Studio, for shop items without an id.
function actions.try(_, profile, name)
	return Shop.try(profile, name), nil
end

local function invoke(player: Player, action: unknown, argument: unknown): Reply
	local allowed = allow(player)
	local profile = PlayerData.get(player)
	if not profile and allowed and action == "load" then
		profile = waitForProfile(player)
	end
	if not profile then
		return { ok = false }
	end

	local ok, extra = false, nil :: Reply?
	local handler = if type(action) == "string" then actions[action] else nil
	if allowed and handler then
		ok, extra = handler(player, profile, argument)
	end

	local reply: Reply = extra or {}
	reply.ok = ok
	reply.profile = profile
	reply.now = os.time()
	return reply
end

local function join(player: Player)
	local profile = PlayerData.load(player)
	if profile then
		showLevel(player, profile)
		Shop.checkPasses(player, profile)
	end
end

Players.CharacterAutoLoads = false
PlayerData.start()
Shop.start()

local remote = ReplicatedStorage:WaitForChild("Action") :: RemoteFunction
remote.OnServerInvoke = invoke

Players.PlayerAdded:Connect(join)
for _, player in Players:GetPlayers() do
	task.spawn(join, player)
end

Players.PlayerRemoving:Connect(function(player)
	runs[player] = nil
	buckets[player] = nil
end)
