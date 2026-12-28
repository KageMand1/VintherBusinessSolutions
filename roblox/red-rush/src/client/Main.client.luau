--!strict
-- Runs the game on the player's device: home screen -> run -> result -> home screen.

local MarketplaceService = game:GetService("MarketplaceService")
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Economy = require(Shared.Economy)
local Format = require(Shared.Format)
local Sim = require(Shared.Sim)

local Input = require(script.Parent.Input)
local Sfx = require(script.Parent.Sfx)
local Stage = require(script.Parent.Stage)
local UI = require(script.Parent.UI)

local Action = ReplicatedStorage:WaitForChild("Action") :: RemoteFunction

local ProfileChanged = ReplicatedStorage:WaitForChild("ProfileChanged") :: RemoteEvent

local MAX_STEPS_PER_FRAME = 6 -- on a very slow device the game slows down instead of freezing
local LOAD_RETRY_SECONDS = 2
local END_PAUSE = 0.9 -- seconds between the end of a run and the result screen

local profile: Economy.Profile = Economy.newProfile()
local clockOffset = 0
local sim: Sim.Sim? = nil
local unusedTime = 0
local busy = false
local inBase = false
local celebrated = false -- the end of this run has been shown

local soundChange = 0 -- counts presses on the volume buttons

local stage = Stage.new()
local ui: UI.UI

-- Sends one request to the server. Returns nil if it failed or another one is still running.
local function request(action: string, argument: any?): any
	if busy then
		return nil
	end
	busy = true
	ui:setBusy(true)
	local success, reply = pcall(function()
		return Action:InvokeServer(action, argument)
	end)
	busy = false
	ui:setBusy(false)

	if not success or type(reply) ~= "table" then
		ui:toast("Connection problem, try again")
		return nil
	end
	if reply.profile then
		profile = reply.profile
		clockOffset = reply.now - os.time()
		ui:setProfile(profile, clockOffset)
	end
	return reply
end

-- Bought items arrive here, because Roblox confirms them to the server and not to the game window.
local function thank(name: string)
	local item = Economy.shopItem(name)
	if item then
		Sfx.play("won")
		ui:toast("Thank you! You got: " .. item.title)
	end
end

ProfileChanged.OnClientEvent:Connect(function(newProfile, now, name)
	profile = newProfile
	clockOffset = now - os.time()
	ui:setProfile(profile, clockOffset)
	thank(name)
end)

local function goHome()
	sim = nil
	inBase = false
	stage:clear()
	stage:setLevel(profile.level)
	ui:showHome()
end

local function play()
	if sim then
		return
	end
	local reply = request("start")
	if not reply or not reply.ok then
		return
	end
	local newSim = Sim.new(reply.level, reply.loadout)
	Input.reset(newSim.x)
	unusedTime = 0
	celebrated = false
	stage:clear()
	stage:setLevel(reply.level)
	ui:showRun(reply.level, reply.loadout.towerUnlocked)
	sim = newSim
end

local function endRun(finished: Sim.Sim)
	task.wait(END_PAUSE)
	local reply = request("finish", {
		coins = finished.coins,
		progress = Sim.progress(finished),
		won = finished.state == "won",
	})
	if reply and reply.ok then
		ui:showResult(reply.result)
	else
		goHome()
	end
end

local function pick(choice: string)
	if not sim then
		return
	end
	if choice == "tower" and not sim.loadout.towerUnlocked then
		ui:toast(if Economy.baseOpen(profile) then "Buy crossbows in your base" else "Win this level to open your base")
	else
		Sim.pick(sim, choice)
	end
end

local function buyItem(name: string)
	local item = Economy.shopItem(name)
	local player = Players.LocalPlayer
	if not item or Economy.ownsItem(profile, item) then
		return
	elseif item.id == 0 then
		local reply = request("try", name)
		if reply and reply.ok then
			thank(name)
		end
	elseif item.kind == "pass" then
		MarketplaceService:PromptGamePassPurchase(player, item.id)
	else
		MarketplaceService:PromptProductPurchase(player, item.id)
	end
end

ui = UI.new({
	shop = buyItem,
	play = play,
	continue = goHome,
	buy = function(track)
		local reply = request("buy", track)
		if reply and reply.ok then
			Sfx.play("buy")
		end
	end,
	pick = function(choice)
		pick(choice)
	end,
	daily = function()
		local reply = request("daily")
		if reply and reply.ok then
			Sfx.play("reward")
			ui:toast(`Daily reward: +{Format.short(reply.coins)} coins, +{reply.gems} {if reply.gems == 1 then "gem" else "gems"}`)
		end
	end,
	base = function(open)
		if sim then
			return
		elseif open then
			inBase = true
			ui:showBase()
		else
			goHome()
		end
	end,
	build = function(building)
		local reply = request("build", building)
		if reply and reply.ok then
			Sfx.play("tower")
			Sfx.play("buy")
		end
	end,
	collect = function()
		if Economy.mineCoins(profile, os.time() + clockOffset) < 1 then
			return
		end
		local reply = request("collect")
		if reply and reply.ok then
			Sfx.play("reward")
			ui:toast(`Mine: +{Format.short(reply.coins)} coins`)
		end
	end,
	sound = function(level)
		Sfx.setLevel(level)
		Sfx.play("reward") -- lets the player hear the new volume
		soundChange += 1
		local change = soundChange
		task.delay(1, function()
			-- Saved once the player stops pressing. Not through request, so it never blocks a button.
			if change == soundChange then
				pcall(function()
					Action:InvokeServer("sound", level)
				end)
			end
		end)
	end,
	chest = function()
		local reply = request("chest")
		if reply and reply.ok then
			Sfx.play("reward")
			ui:toast(`Chest: +{Format.short(reply.coins)} coins, +{reply.gems} {if reply.gems == 1 then "gem" else "gems"}`)
		end
	end,
})

local function stepRun(current: Sim.Sim, dt: number)
	if current.state == "running" then
		local target = Input.update(dt)
		unusedTime = math.min(unusedTime + dt, Sim.STEP * MAX_STEPS_PER_FRAME)
		while unusedTime >= Sim.STEP do
			unusedTime -= Sim.STEP
			Sim.step(current, Sim.STEP, target)
		end
		if current.state ~= "running" then
			task.spawn(endRun, current)
		end
	end

	if current.state ~= "running" and not celebrated then
		celebrated = true
		Sfx.play(current.state)
		if current.state == "won" then
			stage:celebrate()
		end
	end

	for _, event in current.events do
		stage:event(event)
		Sfx.play(event.kind)
	end
	table.clear(current.events)

	stage:render(current, dt)
	ui:updateRun(
		current.coins * current.loadout.income,
		current.soldiers,
		Sim.progress(current),
		profile.best,
		current.rapidLeft,
		current.boss ~= nil
	)
	ui:updatePicks(Sim.pickCharge(current), Sim.canPick(current, "tower"), Sim.canPick(current, "soldiers"))
end

stage.onCoins = function(position, count)
	ui:coinsFrom(position, count)
end

-- Hints and the selected button follow whatever the player is using right now.
local function updateInputKind()
	local preferred = UserInputService.PreferredInput
	ui:setInput(
		if preferred == Enum.PreferredInput.Gamepad
			then "gamepad"
			elseif preferred == Enum.PreferredInput.Touch then "touch"
			else "keyboard"
	)
end
UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(updateInputKind)
updateInputKind()

-- Keyboard and gamepad shortcuts.
UserInputService.InputBegan:Connect(function(input, processed)
	if input.KeyCode == Enum.KeyCode.ButtonB and not sim then
		ui:back()
		return
	end
	if processed then
		return
	end
	local current = sim
	if input.KeyCode == Enum.KeyCode.Space or input.KeyCode == Enum.KeyCode.Return then
		ui:press()
	end
	if not current then
		return
	end
	if input.KeyCode == Enum.KeyCode.Q or input.KeyCode == Enum.KeyCode.ButtonX then
		pick("tower")
	elseif input.KeyCode == Enum.KeyCode.E or input.KeyCode == Enum.KeyCode.ButtonB then
		pick("soldiers")
	end
end)

GuiService.TouchControlsEnabled = false
StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.PlayerList, false) -- it would cover the progress bar
Input.start()

local sinceTick = 0
RunService.RenderStepped:Connect(function(dt)
	local current = sim
	if current then
		stepRun(current, dt)
	else
		if inBase then
			stage:showBase(profile, dt)
		else
			stage:idle(profile.soldiers, profile.weapon, dt)
		end
		sinceTick += dt
		if sinceTick >= 1 then
			sinceTick = 0
			ui:tick()
		end
	end
	stage:updateCamera(dt)
	ui:animate(dt)
end)

-- The server can be slow to load a save, so keep asking.
while true do
	local reply = request("load")
	if reply and reply.ok then
		break
	end
	task.wait(LOAD_RETRY_SECONDS)
end
Sfx.setLevel(profile.sound)
ui:setSound(profile.sound)
goHome()
-- New players go straight into the action instead of a menu.
if profile.runs == 0 then
	play()
end
