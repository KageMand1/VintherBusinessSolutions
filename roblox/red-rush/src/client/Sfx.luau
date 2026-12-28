--!strict
-- Sound effects. These files ship with Roblox itself, so nothing has to be uploaded.

local SoundService = game:GetService("SoundService")

local Sfx = {}

-- small marks sounds that come in streams. They share one short pause, so a big fight is lively but never a wall of noise.
type Effect = { id: string, volume: number, speed: number, gap: number, small: boolean? }

-- The files differ a lot in loudness, so volume is set from their measured peak: a file twice as loud gets half
-- the volume. gap is the shortest time between two plays.
local EFFECTS: { [string]: Effect } = {
	shot = { id = "rbxasset://sounds/paintball.wav", volume = 0.025, speed = 1.35, gap = 0.16, small = true },
	kill = { id = "rbxasset://sounds/electronicpingshort.wav", volume = 0.05, speed = 1.8, gap = 0.22, small = true },
	copy = { id = "rbxasset://sounds/switch.wav", volume = 0.14, speed = 1.4, gap = 0.4, small = true },
	block = { id = "rbxasset://sounds/unsheath.wav", volume = 0.06, speed = 1.6, gap = 0.4, small = true },
	bolt = { id = "rbxasset://sounds/snap.mp3", volume = 0.05, speed = 0.8, gap = 0.3, small = true },
	["break"] = { id = "rbxasset://sounds/collide.wav", volume = 0.09, speed = 1.2, gap = 0.1 },
	reward = { id = "rbxasset://sounds/electronicpingshort.wav", volume = 0.25, speed = 1.2, gap = 0.1 },
	stream = { id = "rbxasset://sounds/victory.wav", volume = 0.2, speed = 1.5, gap = 0.5 },
	call = { id = "rbxasset://sounds/bass.wav", volume = 0.12, speed = 0.8, gap = 0.3 },
	throw = { id = "rbxasset://sounds/Launching rocket.wav", volume = 0.08, speed = 1.2, gap = 0.3 },
	boom = { id = "rbxasset://sounds/impact_explosion_03.mp3", volume = 0.17, speed = 1, gap = 0.2 },
	tower = { id = "rbxasset://sounds/hit.wav", volume = 0.15, speed = 0.8, gap = 0.1 },
	won = { id = "rbxasset://sounds/victory.wav", volume = 0.35, speed = 1, gap = 0 },
	lost = { id = "rbxasset://sounds/bass.wav", volume = 0.15, speed = 0.6, gap = 0 },
	hurt = { id = "rbxasset://sounds/action_jump_land.mp3", volume = 0.8, speed = 0.8, gap = 0.25 },
	boss = { id = "rbxasset://sounds/bass.wav", volume = 0.17, speed = 0.7, gap = 0 },
	buy = { id = "rbxasset://sounds/electronicpingshort.wav", volume = 0.22, speed = 1.5, gap = 0.05 },
}
local SMALL_GAP = 0.07

-- Kills in quick succession climb in pitch.
local STREAK_SECONDS = 0.6
local STREAK_STEPS = 12
local streak = 0

local sounds: { [string]: Sound } = {}
local lastPlayed: { [string]: number } = {}
local lastSmall = 0

-- Every sound goes through this group, so one number turns them all up or down.
local group = Instance.new("SoundGroup")
group.Name = "Game"
group.Volume = 0.5
group.Parent = SoundService

for name, effect in EFFECTS do
	local sound = Instance.new("Sound")
	sound.Name = name
	sound.SoundId = effect.id
	sound.Volume = effect.volume
	sound.PlaybackSpeed = effect.speed
	sound.SoundGroup = group
	sound.Parent = SoundService
	sounds[name] = sound
end

-- 0 is silent and 10 is full volume.
function Sfx.setLevel(level: number)
	group.Volume = level / 10
end

function Sfx.play(name: string)
	local effect = EFFECTS[name]
	local now = os.clock()
	if not effect or now - (lastPlayed[name] or 0) < effect.gap then
		return
	end
	if effect.small then
		if now - lastSmall < SMALL_GAP then
			return
		end
		lastSmall = now
	end
	if name == "kill" then
		streak = if now - (lastPlayed.kill or 0) < STREAK_SECONDS then math.min(streak + 1, STREAK_STEPS) else 0
		sounds.kill.PlaybackSpeed = effect.speed * (1 + streak * 0.04)
	end
	lastPlayed[name] = now
	sounds[name]:Play()
end

return Sfx
