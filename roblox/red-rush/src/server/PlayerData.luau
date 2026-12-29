--!strict
-- Loads and saves player profiles. A profile that did not load is never written back.

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local Economy = require(ReplicatedStorage.Shared.Economy)

local STORE_NAME = "Profiles_v1"
local LOAD_TRIES = 4
local SAVE_TRIES = 3
local AUTOSAVE_SECONDS = 90
local CLOSE_SECONDS = 25
local KICK_MESSAGE = "We couldn't load your progress, so we stopped here to keep it safe. Please rejoin in a moment."

type Session = {
	userId: number,
	profile: Economy.Profile?, -- nil while loading
	persist: boolean, -- false for the temporary Studio profile
	nextSave: number,
}

local PlayerData = {}

local sessions: { [Player]: Session } = {}
-- Saves in progress per user, so a quick rejoin does not read old data.
local saving: { [number]: boolean } = {}
local store: DataStore? = nil
local warnedTemporary = false

local function keyFor(userId: number): string
	return "player_" .. userId
end

local function getStore(): DataStore
	local current = store or DataStoreService:GetDataStore(STORE_NAME)
	store = current
	return current
end

-- Starts from a new profile and takes over only the stored fields that make sense.
local function repair(stored: any): Economy.Profile
	local profile = Economy.newProfile()
	if type(stored) ~= "table" then
		return profile
	end
	local data = profile :: any
	for key, default in data do
		local value = stored[key]
		-- value == value rejects NaN
		if type(default) == "number" and type(value) == "number" and value == value and value >= 0 and value < math.huge then
			data[key] = value
		end
	end
	if type(stored.receipts) == "table" then
		for _, id in stored.receipts do
			if type(id) == "string" then
				table.insert(profile.receipts, id)
			end
		end
	end
	-- Counters that are used as indexes or exponents must be whole and at least 1.
	for _, key in { "level", "weapon", "damage", "rate", "income", "soldiers" } do
		data[key] = math.max(1, math.floor(data[key]))
	end
	for building, rules in Config.Base.buildings do
		data[building] = math.min(rules.max, math.floor(data[building]))
	end
	profile.sound = math.min(10, math.floor(profile.sound))
	profile.weapon = math.min(profile.weapon, #Config.Weapons)
	return profile
end

-- Returns true and the stored value, or false when every try failed or the player left.
local function read(player: Player, session: Session): (boolean, any)
	local problem: any = nil
	for attempt = 1, LOAD_TRIES do
		local ok, result = pcall(function()
			return (getStore():GetAsync(keyFor(session.userId)))
		end)
		if ok then
			return true, result
		end
		problem = result
		if attempt < LOAD_TRIES then
			task.wait(2 ^ (attempt - 1))
		end
		if sessions[player] ~= session then
			return false, nil
		end
	end
	warn(`[PlayerData] Could not load {session.userId}: {problem}`)
	return false, nil
end

-- Yields. Calling it again for the same player waits for the first call.
function PlayerData.load(player: Player): Economy.Profile?
	local existing = sessions[player]
	if existing then
		while sessions[player] == existing and not existing.profile do
			task.wait(0.1)
		end
		return PlayerData.get(player)
	end

	local session: Session = { userId = player.UserId, profile = nil, persist = true, nextSave = 0 }
	sessions[player] = session

	local waitUntil = os.clock() + CLOSE_SECONDS
	while saving[session.userId] and os.clock() < waitUntil do
		task.wait(0.1)
	end

	local ok, stored = read(player, session)
	-- The player may have left while we were waiting.
	if sessions[player] ~= session or player.Parent ~= Players then
		if sessions[player] == session then
			sessions[player] = nil
		end
		return nil
	end

	if ok then
		session.profile = repair(stored)
	elseif RunService:IsStudio() then
		if not warnedTemporary then
			warnedTemporary = true
			warn("[PlayerData] DataStore unavailable in Studio: using a temporary profile that is NOT saved.")
		end
		session.persist = false
		session.profile = Economy.newProfile()
	else
		sessions[player] = nil
		player:Kick(KICK_MESSAGE)
		return nil
	end

	-- The random part spreads out autosaves of players who joined together.
	session.nextSave = os.clock() + AUTOSAVE_SECONDS + math.random() * 15
	return session.profile
end

function PlayerData.get(player: Player): Economy.Profile?
	local session = sessions[player]
	return if session then session.profile else nil
end

-- Returns true when the profile is safely stored.
local function save(session: Session): boolean
	local profile = session.profile
	if not profile or not session.persist then
		return false
	end
	local stored = false
	local userId = session.userId
	-- One write at a time per user, so an older save can not land after a newer one.
	while saving[userId] do
		task.wait(0.1)
	end
	saving[userId] = true
	for attempt = 1, SAVE_TRIES do
		local ok, problem = pcall(function()
			getStore():UpdateAsync(keyFor(userId), function()
				return table.clone(profile), { userId }
			end)
		end)
		if ok then
			stored = true
			break
		end
		if attempt == SAVE_TRIES then
			warn(`[PlayerData] Could not save {userId}: {problem}`)
		else
			task.wait(2 ^ (attempt - 1))
		end
	end
	saving[userId] = nil
	return stored
end

-- Saves right away, for purchases. The temporary Studio profile counts as saved.
function PlayerData.saveNow(player: Player): boolean
	local session = sessions[player]
	if not session then
		return false
	end
	return save(session) or (not session.persist and RunService:IsStudio())
end

-- Saves and forgets the player. Safe to call while the load is still running.
function PlayerData.release(player: Player)
	local session = sessions[player]
	if not session then
		return
	end
	sessions[player] = nil
	save(session)
end

local started = false

function PlayerData.start()
	if started then
		return
	end
	started = true

	Players.PlayerRemoving:Connect(PlayerData.release)

	task.spawn(function()
		while true do
			task.wait(1)
			local now = os.clock()
			for _, session in sessions do
				if session.profile and now >= session.nextSave then
					session.nextSave = now + AUTOSAVE_SECONDS
					task.spawn(save, session)
				end
			end
		end
	end)

	game:BindToClose(function()
		local pending = 0
		for _, session in sessions do
			pending += 1
			task.spawn(function()
				save(session)
				pending -= 1
			end)
		end
		-- Also wait for saves that PlayerRemoving already started.
		local deadline = os.clock() + CLOSE_SECONDS
		while (pending > 0 or next(saving) ~= nil) and os.clock() < deadline do
			task.wait(0.1)
		end
	end)
end

return PlayerData
