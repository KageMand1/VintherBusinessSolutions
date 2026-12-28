--!strict
-- Sound effects. These files ship with Roblox itself, so nothing has to be uploaded.

local SoundService = game:GetService("SoundService")

local Sfx = {}

type Effect = { id: string, volume: number, speed: number, gap: number }

-- gap is the shortest time between two plays, so a big horde does not become noise
local EFFECTS: { [string]: Effect } = {
	shot = { id = "rbxasset://sounds/snap.mp3", volume = 0.12, speed = 1.6, gap = 0.09 },
	kill = { id = "rbxasset://sounds/electronicpingshort.wav", volume = 0.12, speed = 1.8, gap = 0.07 },
	["break"] = { id = "rbxasset://sounds/snap.mp3", volume = 0.6, speed = 0.6, gap = 0 },
	reward = { id = "rbxasset://sounds/electronicpingshort.wav", volume = 0.5, speed = 1.2, gap = 0 },
	stream = { id = "rbxasset://sounds/electronicpingshort.wav", volume = 0.5, speed = 0.7, gap = 0 },
	copy = { id = "rbxasset://sounds/electronicpingshort.wav", volume = 0.16, speed = 2.4, gap = 0.12 },
	call = { id = "rbxasset://sounds/electronicpingshort.wav", volume = 0.5, speed = 0.5, gap = 0 },
	throw = { id = "rbxasset://sounds/electronicpingshort.wav", volume = 0.35, speed = 1, gap = 0 },
	boom = { id = "rbxasset://sounds/snap.mp3", volume = 0.8, speed = 0.3, gap = 0 },
	block = { id = "rbxasset://sounds/snap.mp3", volume = 0.2, speed = 2.6, gap = 0.12 },
	tower = { id = "rbxasset://sounds/snap.mp3", volume = 0.7, speed = 0.45, gap = 0 },
	bolt = { id = "rbxasset://sounds/snap.mp3", volume = 0.18, speed = 0.9, gap = 0.15 },
	won = { id = "rbxasset://sounds/electronicpingshort.wav", volume = 0.7, speed = 0.9, gap = 0 },
	lost = { id = "rbxasset://sounds/snap.mp3", volume = 0.6, speed = 0.25, gap = 0 },
	hurt = { id = "rbxasset://sounds/snap.mp3", volume = 0.5, speed = 0.4, gap = 0.1 },
	boss = { id = "rbxasset://sounds/electronicpingshort.wav", volume = 0.6, speed = 0.35, gap = 0 },
	buy = { id = "rbxasset://sounds/electronicpingshort.wav", volume = 0.4, speed = 1.5, gap = 0 },
}

-- Kills in quick succession climb in pitch.
local STREAK_SECONDS = 0.6
local STREAK_STEPS = 12
local streak = 0

local sounds: { [string]: Sound } = {}
local lastPlayed: { [string]: number } = {}

for name, effect in EFFECTS do
	local sound = Instance.new("Sound")
	sound.Name = name
	sound.SoundId = effect.id
	sound.Volume = effect.volume
	sound.PlaybackSpeed = effect.speed
	sound.Parent = SoundService
	sounds[name] = sound
end

function Sfx.play(name: string)
	local effect = EFFECTS[name]
	local now = os.clock()
	if not effect or now - (lastPlayed[name] or 0) < effect.gap then
		return
	end
	if name == "kill" then
		streak = if now - (lastPlayed.kill or 0) < STREAK_SECONDS then math.min(streak + 1, STREAK_STEPS) else 0
		sounds.kill.PlaybackSpeed = effect.speed * (1 + streak * 0.04)
	end
	lastPlayed[name] = now
	sounds[name]:Play()
end

return Sfx
