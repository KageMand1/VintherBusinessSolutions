--!strict
-- All screens of the game, built in code. Layout is in "design pixels" (a 390 wide phone) and one
-- UIScale per layer makes it fit the real screen.

local MarketplaceService = game:GetService("MarketplaceService")
local RunService = game:GetService("RunService")
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Economy = require(Shared.Economy)
local Rewards = require(Shared.Rewards)
local Format = require(Shared.Format)
local Icons = require(script.Parent.Icons)
local LevelGen = require(Shared.LevelGen)

export type Callbacks = {
	play: () -> (),
	buy: (track: string) -> (),
	chest: () -> (),
	sound: (level: number) -> (),
	shop: (name: string) -> (),
	daily: () -> (),
	pick: (choice: string) -> (),
	base: (open: boolean) -> (),
	build: (building: string) -> (),
	collect: () -> (),
	continue: () -> (),
}

export type InputKind = "touch" | "keyboard" | "gamepad"

export type UI = {
	setProfile: (self: UI, profile: Economy.Profile, clockOffset: number) -> (),
	showHome: (self: UI) -> (),
	setSound: (self: UI, level: number) -> (),
	showBase: (self: UI) -> (),
	showRun: (self: UI, levelNumber: number, crossbows: boolean) -> (),
	showResult: (self: UI, result: Rewards.Result) -> (),
	updateRun: (
		self: UI,
		coins: number,
		soldiers: number,
		progress: number,
		best: number,
		rapidLeft: number,
		bossActive: boolean
	) -> (),
	updatePicks: (self: UI, charge: number, tower: boolean, soldiers: boolean) -> (),
	tick: (self: UI) -> (),
	toast: (self: UI, text: string) -> (),
	setBusy: (self: UI, busy: boolean) -> (),
	-- Star coins fly from a place in the world to the counter of the run.
	coinsFrom: (self: UI, position: Vector3, count: number) -> (),
	animate: (self: UI, dt: number) -> (), -- call once per frame
	setInput: (self: UI, kind: InputKind) -> (),
	press: (self: UI) -> (), -- the big green button of the open screen
	back: (self: UI) -> (), -- closes the daily reward if it is open
}

type Card = {
	level: TextLabel,
	info: TextLabel,
	icon: GuiObject,
	price: TextLabel,
	priceIcon: GuiObject,
	chip: Frame,
	badge: Frame,
}

local DESIGN_WIDTH = 390
local DESIGN_HEIGHT = 500 -- the least height every screen fits in
local COLUMN_WIDTH = 480 -- menus never get wider than this
local WIDE_WIDTH = 880 -- on a computer the menus spread out this far
local WIDE_ASPECT = 1.15 -- screens wider than this count as wide
local TOPBAR_HEIGHT = 58
local FLYING_COINS = 40
local COIN_SECONDS = 0.8

-- Icon, name and effect of each building in the base.
type BuildingStyle = { icon: string, title: string, pitch: string, effect: (profile: Economy.Profile) -> string }
local BUILDINGS: { [string]: BuildingStyle } = {
	mine = {
		icon = "coin",
		title = "MINE",
		pitch = "Digs coins for you",
		effect = function(profile)
			return Format.short(Economy.minePerHour(profile)) .. " per hour"
		end,
	},
	barracks = {
		icon = "damage",
		title = "BARRACKS",
		pitch = "More damage",
		effect = function(profile)
			return `+{math.floor(Config.Base.barracksDamage * profile.barracks * 100 + 0.5)}% damage`
		end,
	},
	lab = {
		icon = "rate",
		title = "LAB",
		pitch = "Faster help in runs",
		effect = function(profile)
			return `+{math.floor(Config.Base.labMeter * profile.lab * 100 + 0.5)}% faster help`
		end,
	},
	workshop = {
		icon = "tower",
		title = "CROSSBOWS",
		pitch = "Shoot for you",
		effect = function(profile)
			local speed = math.floor((Economy.loadout(profile).towerRate - 1) * 100 + 0.5)
			return if speed > 0 then `{Economy.crossbows(profile)} ready, +{speed}% speed` else "1 ready in each run"
		end,
	},
}

-- What the hints say for each way of playing.
local STEER_HINTS = {
	touch = "Drag left and right",
	keyboard = "Drag, or use A and D",
	gamepad = "Steer with the left stick",
}
local PICK_KEYS = {
	touch = { "", "" },
	keyboard = { "Q", "E" },
	gamepad = { "X", "B" },
}

local ROBUX = utf8.char(0xE002) .. " " -- the Robux sign in Roblox's own fonts
local SHOP_ICONS: { [string]: string } = {
	starter = "chest",
	doubleCoins = "income",
	coins = "coin",
	gems = "gem",
	manyGems = "gem",
}

local WHITE = Color3.new(1, 1, 1)
local INK = Color3.fromRGB(30, 34, 66)
local GREEN = Color3.fromRGB(64, 214, 76)
local GREY = Color3.fromRGB(148, 154, 172)
local GOLD = Color3.fromRGB(255, 196, 44)
local BLUE = Color3.fromRGB(52, 142, 255)
local PURPLE = Color3.fromRGB(168, 96, 255)
local RED = Color3.fromRGB(245, 62, 70)

local CURRENCY_ICONS: { [string]: string } = { coins = "coin", gems = "gem" }
local TRACKS: { [string]: { icon: string, title: string } } = {
	weapon = { icon = "gun1", title = "GUN" },
	damage = { icon = "damage", title = "DAMAGE" },
	rate = { icon = "rate", title = "FIRE RATE" },
	income = { icon = "income", title = "INCOME" },
	soldiers = { icon = "soldiers", title = "SOLDIERS" },
}

local function make(className: string, props: { [string]: any }, children: { Instance }?): any
	local instance = Instance.new(className :: any) :: any
	for key, value in props do
		instance[key] = value
	end
	if children then
		for _, child in children do
			child.Parent = instance
		end
	end
	return instance
end

local function corner(radius: number): UICorner
	return make("UICorner", { CornerRadius = UDim.new(0, radius) })
end

local function outline(thickness: number): UIStroke
	return make("UIStroke", { Color = INK, Thickness = thickness, ApplyStrokeMode = Enum.ApplyStrokeMode.Border })
end

local function box(props: { [string]: any }, children: { Instance }?): Frame
	local frame: Frame = make("Frame", { BorderSizePixel = 0, BackgroundTransparency = 1 }, children)
	for key, value in props do
		(frame :: any)[key] = value
	end
	return frame
end

-- White outlined text that shrinks to fit its box.
local function label(props: { [string]: any }): TextLabel
	local text: TextLabel = make("TextLabel", {
		BackgroundTransparency = 1,
		Font = Enum.Font.FredokaOne,
		TextColor3 = WHITE,
		TextScaled = true,
		Text = "",
		Size = UDim2.fromScale(1, 1),
	}, { make("UIStroke", { Color = INK, Thickness = 2 }) })
	for key, value in props do
		(text :: any)[key] = value
	end
	return text
end

-- Light at the top and a dark edge at the bottom, so flat boxes look like thick toy buttons.
local function thick(lip: number): UIGradient
	local shade = Color3.fromRGB(150, 150, 165)
	return make("UIGradient", {
		Rotation = 90,
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, WHITE),
			ColorSequenceKeypoint.new(1 - lip - 0.01, Color3.fromRGB(222, 222, 232)),
			ColorSequenceKeypoint.new(1 - lip, shade),
			ColorSequenceKeypoint.new(1, shade),
		}),
	})
end

-- A rounded button that shrinks while pressed. Content goes inside as children.
local function button(props: { [string]: any }, radius: number, children: { Instance }): TextButton
	local press: UIScale = make("UIScale", {})
	local result: TextButton = make("TextButton", {
		Text = "",
		AutoButtonColor = false,
		BorderSizePixel = 0,
		Size = UDim2.fromScale(1, 1),
	}, { corner(radius), outline(4), thick(0.09), press })
	for key, value in props do
		(result :: any)[key] = value
	end
	for _, child in children do
		child.Parent = result
	end
	local info = TweenInfo.new(0.08)
	local function squash(input: InputObject, scale: number)
		if
			input.UserInputType == Enum.UserInputType.MouseButton1
			or input.UserInputType == Enum.UserInputType.Touch
		then
			TweenService:Create(press, info, { Scale = scale }):Play()
		end
	end
	result.InputBegan:Connect(function(input)
		squash(input, 0.93)
	end)
	result.InputEnded:Connect(function(input)
		squash(input, 1)
	end)
	return result
end

-- A dark pill with an icon and a number. Returns the pill and the number label.
local function pill(props: { [string]: any }, icon: string): (Frame, TextLabel)
	local value = label({ Position = UDim2.fromOffset(40, 4), Size = UDim2.new(1, -48, 1, -8) })
	local picture = Icons.new(icon, UDim2.fromOffset(-5, -5), UDim2.fromOffset(44, 44))
	picture.Name = "Icon"
	local frame = box({ BackgroundColor3 = INK, BackgroundTransparency = 0.15, Size = UDim2.fromOffset(116, 34) }, {
		corner(17),
		picture,
		value,
	})
	for key, property in props do
		(frame :: any)[key] = property
	end
	return frame, value
end

local UI = {}

function UI.new(callbacks: Callbacks): UI
	local busy = false
	local profile: Economy.Profile? = nil
	local clockOffset = 0
	local inputKind: InputKind = "touch"
	local focus: GuiObject? = nil -- the main button of the open screen

	-- With a gamepad there is no pointer, so the main button is selected as soon as a screen opens.
	local function setFocus(target: GuiObject?)
		focus = target
		GuiService.SelectedObject = if inputKind == "gamepad" then target else nil
	end

	local gui: ScreenGui = make("ScreenGui", {
		Name = "RedRushUI",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		ClipToDeviceSafeArea = false, -- lets the result dimming reach the screen edges
	})
	gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets

	-- Layers sit below the Roblox topbar.
	local layers: { { frame: Frame, scale: UIScale, maxWidth: number, wideWidth: number } } = {}
	local wide = false
	local uiScale = 1
	local arrangers: { () -> () } = {} -- place things again after a switch between tall and wide
	local function arrange(place: () -> ())
		table.insert(arrangers, place)
		place()
	end
	local function layer(maxWidth: number, zIndex: number, wideWidth: number?): Frame
		local scale: UIScale = make("UIScale", {})
		local frame = box({ AnchorPoint = Vector2.new(0.5, 0), ZIndex = zIndex }, { scale })
		frame.Parent = gui
		table.insert(layers, { frame = frame, scale = scale, maxWidth = maxWidth, wideWidth = wideWidth or maxWidth })
		return frame
	end

	local dim = box({
		BackgroundColor3 = INK,
		BackgroundTransparency = 0.4,
		Position = UDim2.fromScale(-0.5, -0.5),
		Size = UDim2.fromScale(2, 2),
		Visible = false,
	})
	dim.Parent = gui
	local home = layer(COLUMN_WIDTH, 2, WIDE_WIDTH)
	local hud = layer(math.huge, 2) -- the run HUD hugs the screen edges to leave the road free
	local resultLayer = layer(COLUMN_WIDTH, 3)
	local toastLayer = layer(COLUMN_WIDTH, 6)

	local function resize()
		local size = gui.AbsoluteSize
		local top = math.max(GuiService.TopbarInset.Height, TOPBAR_HEIGHT)
		local height = size.Y - top - 8
		if size.X <= 0 or height <= 0 then
			return
		end
		local factor = math.clamp(math.min(size.X / DESIGN_WIDTH, height / DESIGN_HEIGHT), 0.35, 1.8)
		uiScale = factor
		local nowWide = size.X / size.Y > WIDE_ASPECT
		for _, entry in layers do
			entry.scale.Scale = factor
			entry.frame.Position = UDim2.new(0.5, 0, 0, top)
			entry.frame.Size = UDim2.fromOffset(math.min(size.X / factor - 16, if nowWide then entry.wideWidth else entry.maxWidth), height / factor)
		end
		if nowWide ~= wide then
			wide = nowWide
			for _, place in arrangers do
				place()
			end
		end
	end

	---------------------------------------------------------------------------
	-- Star coins that fly to a counter

	type Flyer = { icon: GuiObject, from: Vector2, side: Vector2, to: GuiObject?, age: number }
	local flyLayer = box({ Size = UDim2.fromScale(1, 1), ZIndex = 10 })
	flyLayer.Parent = gui
	local flyers: { Flyer } = {}
	for i = 1, FLYING_COINS do
		local icon = Icons.new("coin", UDim2.new(), UDim2.new())
		icon.AnchorPoint = Vector2.new(0.5, 0.5)
		icon.Visible = false
		icon.Parent = flyLayer
		flyers[i] = { icon = icon, from = Vector2.zero, side = Vector2.zero, to = nil, age = 0 }
	end

	-- from is in pixels inside gui. Coins that find no free slot are skipped; the counter is right anyway.
	local function fly(from: Vector2, to: GuiObject, count: number)
		for _, flyer in flyers do
			if count <= 0 then
				return
			end
			if not flyer.to then
				local reach = if count == 1 then 26 else 85
				local angle = math.random() * math.pi * 2
				flyer.from = from
				flyer.side = Vector2.new(math.cos(angle), math.sin(angle) * 0.7 - 0.4) * reach * uiScale * (0.5 + math.random() * 0.5)
				flyer.to = to
				flyer.age = -math.random() * 0.12 * math.min(count, 4)
				count -= 1
			end
		end
	end

	local function middle(object: GuiObject): Vector2
		return object.AbsolutePosition - gui.AbsolutePosition + object.AbsoluteSize / 2
	end

	-- The coins pop out to the side first and then speed up towards the counter while they spin.
	local function animateCoins(dt: number)
		for _, flyer in flyers do
			local target = flyer.to
			if not target then
				continue
			end
			flyer.age += dt
			local t = flyer.age / COIN_SECONDS
			if t >= 1 then
				flyer.to = nil
				flyer.icon.Visible = false
			elseif t >= 0 then
				local out = 1 - (1 - math.min(1, t * 2.5)) ^ 3
				local place = (flyer.from + flyer.side * out):Lerp(middle(target), t ^ 3)
				local size = 34 * uiScale * math.min(1, t * 6) * (1 - 0.25 * t ^ 3)
				flyer.icon.Position = UDim2.fromOffset(place.X, place.Y)
				flyer.icon.Size = UDim2.fromOffset(size, size)
				flyer.icon.Rotation = math.sin(flyer.age * 9) * 25
				flyer.icon.Visible = true
			end
		end
	end

	local function guard(action: () -> ())
		return function()
			if not busy then
				action()
			end
		end
	end

	---------------------------------------------------------------------------
	-- Toast

	local toastText = label({ Position = UDim2.fromOffset(12, 7), Size = UDim2.new(1, -24, 1, -14) })
	local toastBox: CanvasGroup = make("CanvasGroup", {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 104),
		Size = UDim2.fromOffset(300, 46),
		BackgroundColor3 = INK,
		BorderSizePixel = 0,
		GroupTransparency = 1,
		Visible = false,
	}, { corner(16), toastText })
	toastBox.Parent = toastLayer
	arrange(function()
		toastBox.Position = UDim2.new(0.5, 0, 0, if wide then 148 else 256)
	end)
	local toastFade: Tween = TweenService:Create(
		toastBox,
		TweenInfo.new(0.4, Enum.EasingStyle.Quad, Enum.EasingDirection.In, 0, false, 1.4),
		{ GroupTransparency = 1 }
	)
	toastFade.Completed:Connect(function(state)
		if state == Enum.PlaybackState.Completed then
			toastBox.Visible = false
		end
	end)

	local shopOpen = false
	local function toast(text: string)
		toastFade:Cancel()
		toastText.Text = text
		-- Above the shop panel while it is open, so it does not cover the offers.
		toastBox.Position = UDim2.new(0.5, 0, 0, if shopOpen then 0 elseif wide then 148 else 256)
		toastBox.GroupTransparency = 0
		toastBox.Visible = true
		toastFade:Play()
	end

	---------------------------------------------------------------------------
	-- Home

	local coinsPill, coinsText = pill({ AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -128, 0, 0) }, "coin")
	local gemsPill, gemsText = pill({ AnchorPoint = Vector2.new(1, 0), Position = UDim2.fromScale(1, 0) }, "gem")
	coinsPill.Parent = home
	gemsPill.Parent = home

	local logo = label({
		Text = Config.Title,
		Position = UDim2.fromOffset(4, 40),
		Size = UDim2.new(1, -8, 0, 58),
		Rotation = -2,
		Parent = home,
	})
	local titleStroke = logo:FindFirstChildOfClass("UIStroke") :: UIStroke
	titleStroke.Thickness = 5
	make("UIGradient", {
		Rotation = 90,
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 250, 190)),
			ColorSequenceKeypoint.new(0.45, Color3.fromRGB(255, 214, 40)),
			ColorSequenceKeypoint.new(1, Color3.fromRGB(255, 110, 30)),
		}),
	}).Parent = logo
	local levelText = label({ Position = UDim2.fromOffset(0, 100), Size = UDim2.new(1, 0, 0, 28), Parent = home })
	local bestFill = box({ BackgroundColor3 = GOLD, BackgroundTransparency = 0 }, { corner(9) })
	local bestText = label({ Size = UDim2.fromScale(1, 1), ZIndex = 2 })
	local bestBar = box({
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 132),
		Size = UDim2.fromOffset(220, 18),
		BackgroundColor3 = INK,
		BackgroundTransparency = 0.2,
		Parent = home,
	}, { corner(9), outline(2), bestFill, bestText })

	local chestText = label({ Position = UDim2.new(0, 4, 1, -28), Size = UDim2.new(1, -8, 0, 24) })
	local chestButton = button({ BackgroundColor3 = PURPLE, Size = UDim2.fromOffset(84, 80) }, 18, {
		Icons.new("chest", UDim2.fromOffset(12, -8), UDim2.fromOffset(60, 60)),
		chestText,
	})
	chestButton.Parent = home

	local function chestWait(): number
		return if profile then profile.chestAt - (os.time() + clockOffset) else math.huge
	end

	local function updateChest()
		if not profile then
			return
		end
		local wait = chestWait()
		chestText.Text = if wait <= 0 then "READY!" else Format.clock(wait)
		chestButton.BackgroundColor3 = if wait <= 0 then PURPLE else GREY
	end

	chestButton.Activated:Connect(guard(function()
		if not profile then
			return
		end
		local wait = chestWait()
		if wait <= 0 then
			callbacks.chest()
		else
			toast("Chest opens in " .. Format.clock(wait))
		end
	end))

	-- Daily reward: a button under the chest and a panel with the whole row.
	local dailyText = label({ Position = UDim2.new(0, 4, 1, -28), Size = UDim2.new(1, -8, 0, 24) })
	local dailyButton = button({ BackgroundColor3 = PURPLE, Size = UDim2.fromOffset(84, 80) }, 18, {
		Icons.new("calendar", UDim2.fromOffset(14, -6), UDim2.fromOffset(56, 56)),
		dailyText,
	})
	dailyButton.AnchorPoint = Vector2.new(1, 0)
	dailyButton.Parent = home

	local dailyLayer = layer(COLUMN_WIDTH, 5)
	dailyLayer.Visible = false
	local dailyBoxes: { { frame: Frame, coins: TextLabel, gems: TextLabel, items: Frame, done: GuiObject } } = {}
	local claimText = label({ Position = UDim2.fromScale(0.08, 0.16), Size = UDim2.fromScale(0.84, 0.68) })
	local claimButton = button({ BackgroundColor3 = GREEN }, 18, { claimText })
	claimButton.Position = UDim2.new(0, 60, 1, -72)
	claimButton.Size = UDim2.new(1, -120, 0, 58)
	local closeButton = button({ BackgroundColor3 = RED }, 14, {
		Icons.new("cross", UDim2.fromScale(0.16, 0.12), UDim2.fromScale(0.68, 0.68)),
	})
	closeButton.AnchorPoint = Vector2.new(1, 0)
	closeButton.Position = UDim2.new(1, -8, 0, 8)
	closeButton.Size = UDim2.fromOffset(44, 44)
	local dailyPanel = box({
		BackgroundColor3 = BLUE,
		BackgroundTransparency = 0,
		Active = true,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(350, 370),
		Parent = dailyLayer,
	}, {
		corner(24),
		outline(5),
		label({ Text = "DAILY REWARD", Position = UDim2.fromOffset(20, 12), Size = UDim2.new(1, -80, 0, 38) }),
		claimButton,
		closeButton,
	})
	for index in Config.Daily do
		local last = index == #Config.Daily
		local column, line = (index - 1) % 4, (index - 1) // 4
		local title = label({
			Text = "DAY " .. index,
			Position = UDim2.fromOffset(4, 5),
			Size = UDim2.new(1, -8, 0, 20),
		})
		local left = if last then 32 else 0
		local coins = label({ Position = UDim2.fromOffset(left + 30, 6), Size = UDim2.fromOffset(42, 24) })
		local gems = label({ Position = UDim2.fromOffset(left + 30, 40), Size = UDim2.fromOffset(42, 24) })
		local items = box({ Position = UDim2.fromOffset(0, 28), Size = UDim2.new(1, 0, 1, -28) }, {
			Icons.new("coin", UDim2.fromOffset(left + 2, 4), UDim2.fromOffset(28, 28)),
			Icons.new("gem", UDim2.fromOffset(left + 2, 38), UDim2.fromOffset(28, 28)),
			coins,
			gems,
		})
		local done = Icons.new("check", UDim2.new(0.5, -28, 0, 36), UDim2.fromOffset(56, 56))
		local frame = box({
			BackgroundColor3 = INK,
			BackgroundTransparency = 0,
			Position = UDim2.fromOffset(14 + column * 82, 62 + line * 112),
			Size = UDim2.fromOffset(if last then 158 else 76, 104),
			Parent = dailyPanel,
		}, { corner(12), outline(3), title, items, done })
		dailyBoxes[index] = { frame = frame, coins = coins, gems = gems, items = items, done = done }
	end

	local function dailyReady(): boolean
		return profile ~= nil and Economy.dailyReady(profile, os.time() + clockOffset)
	end

	local function updateDaily()
		if not profile then
			return
		end
		local ready = dailyReady()
		local index = Economy.dailyIndex(profile)
		dailyText.Text = if ready then "READY!" else "DAILY"
		dailyButton.BackgroundColor3 = if ready then PURPLE else GREY
		claimText.Text = if ready then "CLAIM" else "SEE YOU TOMORROW"
		claimButton.BackgroundColor3 = if ready then GREEN else GREY
		for i, entry in dailyBoxes do
			local coins, gems = Economy.dailyReward(profile, i)
			-- After the last day is claimed the whole row counts as done until tomorrow.
			local done = i < index or (index == 1 and not ready and profile.dailyCount > 0)
			entry.coins.Text = Format.short(coins)
			entry.gems.Text = tostring(gems)
			entry.items.Visible = not done
			entry.done.Visible = done
			entry.frame.BackgroundColor3 = if done then GREY elseif i == index and ready then PURPLE else INK
		end
	end

	dailyButton.Activated:Connect(guard(function()
		if profile then
			updateDaily()
			dailyLayer.Visible = true
			dim.Visible = true
			home.Visible = false
			setFocus(claimButton)
		end
	end))
	local playButton: TextButton
	local function closeDaily()
		dailyLayer.Visible = false
		dim.Visible = false
		home.Visible = true
		setFocus(playButton)
	end
	closeButton.Activated:Connect(closeDaily)
	claimButton.Activated:Connect(guard(function()
		if dailyReady() then
			callbacks.daily()
		end
		closeDaily()
	end))

	---------------------------------------------------------------------------
	-- Shop

	local testing = RunService:IsStudio()
	local shopButton = button({ BackgroundColor3 = GREEN, Size = UDim2.fromOffset(84, 80) }, 18, {
		Icons.new("gem", UDim2.fromOffset(30, -8), UDim2.fromOffset(50, 50)),
		Icons.new("coin", UDim2.fromOffset(4, 2), UDim2.fromOffset(44, 44)),
		label({ Text = "SHOP", Position = UDim2.new(0, 4, 1, -30), Size = UDim2.new(1, -8, 0, 24) }),
	})
	shopButton.Parent = home
	local shopLayer = layer(COLUMN_WIDTH, 5)
	shopLayer.Visible = false
	local shopClose = button({ BackgroundColor3 = RED }, 14, {
		Icons.new("cross", UDim2.fromScale(0.16, 0.12), UDim2.fromScale(0.68, 0.68)),
	})
	shopClose.AnchorPoint = Vector2.new(1, 0)
	shopClose.Position = UDim2.new(1, -8, 0, 8)
	shopClose.Size = UDim2.fromOffset(44, 44)
	type Offer = { item: Config.ShopItem, text: TextLabel, price: TextLabel, buy: TextButton, cost: number }
	local offers: { Offer } = {}
	local updateShop: () -> ()
	for _, item in Config.Shop do
		if item.id > 0 or testing then
			local price = label({ Text = ROBUX .. item.price, Position = UDim2.fromScale(0.08, 0.14), Size = UDim2.fromScale(0.84, 0.68) })
			table.insert(offers, {
				item = item,
				text = label({ TextXAlignment = Enum.TextXAlignment.Left, Position = UDim2.fromOffset(60, 32), Size = UDim2.new(1, -166, 0, 20) }),
				price = price,
				cost = item.price,
				buy = button({ BackgroundColor3 = GREEN }, 12, { price }),
			})
		end
	end
	shopButton.Visible = #offers > 0
	local shopPanel = box({
		BackgroundColor3 = BLUE,
		BackgroundTransparency = 0,
		Active = true,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(360, 92 + #offers * 66),
		Parent = shopLayer,
	}, {
		corner(24),
		outline(5),
		label({ Text = "SHOP", Position = UDim2.fromOffset(60, 10), Size = UDim2.new(1, -120, 0, 40) }),
		label({
			Text = if testing then "Test: free, no Robux is used" else "You can earn all of this by playing too",
			Position = UDim2.new(0, 20, 1, -28),
			Size = UDim2.new(1, -40, 0, 18),
		}),
		shopClose,
	})
	for index, offer in offers do
		local item = offer.item
		offer.buy.AnchorPoint = Vector2.new(1, 0.5)
		offer.buy.Position = UDim2.new(1, -8, 0.5, 0)
		offer.buy.Size = UDim2.fromOffset(90, 44)
		box({
			BackgroundColor3 = INK,
			BackgroundTransparency = 0,
			Position = UDim2.fromOffset(14, 58 + (index - 1) * 66),
			Size = UDim2.new(1, -28, 0, 60),
			Parent = shopPanel,
		}, {
			corner(14),
			Icons.new(SHOP_ICONS[item.name], UDim2.fromOffset(6, 7), UDim2.fromOffset(46, 46)),
			label({
				Text = item.title,
				TextColor3 = GOLD,
				TextXAlignment = Enum.TextXAlignment.Left,
				Position = UDim2.fromOffset(60, 7),
				Size = UDim2.new(1, -166, 0, 24),
			}),
			offer.text,
			offer.buy,
		})
		offer.buy.Activated:Connect(guard(function()
			callbacks.shop(item.name)
		end))
		-- Roblox can sell at other prices in other countries, so the real one is looked up.
		if item.id > 0 then
			task.spawn(function()
				local ok, info = pcall(function()
					return MarketplaceService:GetProductInfoAsync(item.id, if item.kind == "pass" then Enum.InfoType.GamePass else Enum.InfoType.Product)
				end)
				local cost = if ok and info then tonumber(info.PriceInRobux) else nil
				if cost then
					offer.cost = cost
					updateShop()
				end
			end)
		end
	end

	function updateShop()
		if not profile then
			return
		end
		for _, offer in offers do
			local item = offer.item
			local owned = Economy.ownsItem(profile, item)
			local coins = Economy.itemCoins(profile, item)
			offer.text.Text = if item.name == "doubleCoins"
				then "All coins you earn, forever"
				elseif coins > 0 and item.gems > 0 then `{Format.short(coins)} coins, {item.gems} gems`
				elseif coins > 0 then `{Format.short(coins)} coins`
				else "For more soldiers"
			offer.price.Text = if owned then "OWNED" else ROBUX .. offer.cost
			offer.buy.BackgroundColor3 = if owned then GREY else GREEN
		end
	end

	local function openShop(open: boolean)
		updateShop()
		shopOpen = open
		shopLayer.Visible = open
		dim.Visible = open
		home.Visible = not open
		setFocus(if open then shopClose else playButton)
	end
	shopButton.Activated:Connect(guard(function()
		if profile then
			openShop(true)
		end
	end))
	shopClose.Activated:Connect(function()
		openShop(false)
	end)

	-- Grey until the saved progress has arrived.
	local playText = label({ Text = "LOADING", Position = UDim2.fromScale(0.1, 0.12), Size = UDim2.fromScale(0.8, 0.76) })
	playButton = button({ BackgroundColor3 = GREY }, 24, { playText })
	local pulse: UIScale = make("UIScale", {})
	local playHolder = box({
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -166),
		Size = UDim2.fromOffset(240, 84),
		Parent = home,
	}, { pulse })
	playButton.Parent = playHolder

	-- The way into the base sits next to PLAY once it is open.
	local baseBadge = box({
		BackgroundColor3 = RED,
		BackgroundTransparency = 0,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(1, -5, 0, 4),
		Size = UDim2.fromOffset(22, 22),
		ZIndex = 2,
		Visible = false,
	}, { corner(11), outline(2), label({ Text = "!" }) })
	local baseButton = button({ BackgroundColor3 = GOLD, Size = UDim2.fromOffset(92, 80) }, 20, {
		Icons.new("tower", UDim2.new(0.5, -31, 0, -10), UDim2.fromOffset(62, 62)),
		label({ Text = "BASE", Position = UDim2.new(0, 6, 1, -31), Size = UDim2.new(1, -12, 0, 24) }),
		baseBadge,
	})
	baseButton.AnchorPoint = Vector2.new(0, 1)
	baseButton.Visible = false
	baseButton.Parent = home
	baseButton.Activated:Connect(guard(function()
		callbacks.base(true)
	end))
	playButton.Activated:Connect(guard(callbacks.play))
	TweenService:Create(
		pulse,
		TweenInfo.new(0.7, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true),
		{ Scale = 1.06 }
	):Play()

	local function placePlay()
		local bottom = if wide then -206 else -166
		playHolder.Position = UDim2.new(0.5, if baseButton.Visible then -52 else 0, 1, bottom)
		baseButton.Position = UDim2.new(0.5, 80, 1, bottom - 2)
	end
	-- Wide screens: money, chest and calendar go out to the sides, so the middle is not crowded.
	arrange(function()
		logo.Position = if wide then UDim2.new(0.5, -235, 0, 0) else UDim2.fromOffset(4, 40)
		logo.Size = if wide then UDim2.fromOffset(470, 74) else UDim2.new(1, -8, 0, 58)
		levelText.Position = UDim2.fromOffset(0, if wide then 84 else 100)
		bestBar.Position = UDim2.new(0.5, 0, 0, if wide then 120 else 132)
		coinsPill.Position = UDim2.new(1, if wide then 0 else -128, 0, if wide then 4 else 0)
		gemsPill.Position = UDim2.new(1, 0, 0, if wide then 50 else 0)
		chestButton.Position = UDim2.fromOffset(2, if wide then 138 else 168)
		dailyButton.Position = UDim2.new(1, -2, 0, if wide then 138 else 168)
		shopButton.Position = if wide then UDim2.fromOffset(2, 226) else UDim2.new(0.5, -42, 0, 168)
		placePlay()
	end)

	local cardList: UIListLayout = make("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
	})
	local cardRow = box({
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -2),
		Size = UDim2.new(1, 0, 0, 142),
		Parent = home,
	}, { cardList })
	arrange(function()
		cardRow.Size = UDim2.new(1, 0, 0, if wide then 176 else 142)
		cardList.Padding = UDim.new(0, if wide then 14 else 5)
	end)

	local cards: { [string]: Card } = {}
	for order, track in Economy.Tracks do
		local style = TRACKS[track]
		local function line(y: number, height: number, text: string): TextLabel
			return label({
				Text = text,
				Position = UDim2.fromOffset(3, y),
				Size = UDim2.new(1, -6, 0, height),
			})
		end
		local title = line(0, 16, style.title)
		local level = line(0, 15, "")
		local info = line(0, 22, "")
		local price = label({})
		local priceIcon = Icons.new("coin", UDim2.new(), UDim2.new())
		local icon = Icons.new(style.icon, UDim2.new(), UDim2.new())
		local chip = box({ BackgroundColor3 = GREY, BackgroundTransparency = 0 }, { corner(9), outline(2), priceIcon, price })
		arrange(function()
			local function row(text: TextLabel, y: number, height: number)
				text.Position = UDim2.fromOffset(3, y)
				text.Size = UDim2.new(1, -6, 0, height)
			end
			if wide then
				icon.Position, icon.Size = UDim2.new(0.5, -34, 0, -20), UDim2.fromOffset(68, 68)
				row(title, 49, 24)
				row(level, 73, 20)
				row(info, 94, 18)
				chip.Position, chip.Size = UDim2.new(0, 10, 1, -59), UDim2.new(1, -20, 0, 42)
				priceIcon.Position, priceIcon.Size = UDim2.fromOffset(8, 3), UDim2.fromOffset(36, 36)
				price.Position, price.Size = UDim2.fromOffset(46, 4), UDim2.new(1, -54, 1, -8)
			else
				icon.Position, icon.Size = UDim2.new(0.5, -25, 0, -16), UDim2.fromOffset(50, 50)
				row(title, 35, 16)
				row(level, 51, 15)
				row(info, 66, 22)
				chip.Position, chip.Size = UDim2.new(0, 3, 1, -50), UDim2.new(1, -6, 0, 34)
				priceIcon.Position, priceIcon.Size = UDim2.fromOffset(0, 7), UDim2.fromOffset(20, 20)
				price.Position, price.Size = UDim2.fromOffset(20, 3), UDim2.new(1, -23, 1, -6)
			end
		end)
		local badge = box({
			BackgroundColor3 = RED,
			BackgroundTransparency = 0,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.new(1, -5, 0, 4),
			Size = UDim2.fromOffset(20, 20),
			ZIndex = 2,
			Visible = false,
		}, { corner(10), outline(2), label({ Text = "!" }) })
		local card = button({
			BackgroundColor3 = BLUE,
			LayoutOrder = order,
		}, 14, { icon, title, level, info, chip, badge })
		arrange(function()
			card.Size = UDim2.new(1 / #Economy.Tracks, if wide then -12 else -4, 1, 0)
		end)
		card.Parent = cardRow
		card.Activated:Connect(guard(function()
			if not profile then
				return
			end
			local cost, currency = Economy.price(profile, track)
			if Economy.canBuy(profile, track) then
				callbacks.buy(track)
			elseif cost and currency then
				toast("Not enough " .. currency)
			end
		end))
		cards[track] = {
			level = level,
			info = info,
			icon = icon,
			price = price,
			priceIcon = priceIcon, chip = chip, badge = badge }
	end

	---------------------------------------------------------------------------
	-- Base

	local baseLayer = layer(COLUMN_WIDTH, 2, WIDE_WIDTH)
	baseLayer.Visible = false
	local baseCoinsPill, baseCoins = pill({ AnchorPoint = Vector2.new(1, 0), Position = UDim2.fromScale(1, 0) }, "coin")
	baseCoinsPill.Parent = baseLayer
	local baseTitle = label({
		Text = "YOUR BASE",
		TextColor3 = GOLD,
		Parent = baseLayer,
	})
	arrange(function()
		-- Centred when there is room; on a phone it sits between the cross and the coins.
		baseTitle.Position = if wide then UDim2.new(0, 130, 0, 0) else UDim2.new(0, 60, 0, 0)
		baseTitle.Size = UDim2.new(1, if wide then -260 else -190, 0, 34)
	end)
	local leaveButton = button({ BackgroundColor3 = RED, Size = UDim2.fromOffset(48, 44) }, 14, {
		Icons.new("cross", UDim2.fromScale(0.18, 0.12), UDim2.fromScale(0.64, 0.68)),
	})
	leaveButton.Position = UDim2.fromOffset(2, 0)
	leaveButton.Parent = baseLayer
	leaveButton.Activated:Connect(guard(function()
		callbacks.base(false)
	end))

	local collectText = label({ Position = UDim2.fromOffset(60, 10), Size = UDim2.new(1, -72, 1, -22) })
	local collectButton = button({ BackgroundColor3 = GREEN }, 18, {
		Icons.new("coin", UDim2.fromOffset(8, 3), UDim2.fromOffset(48, 48)),
		collectText,
	})
	collectButton.AnchorPoint = Vector2.new(0.5, 1)
	arrange(function()
		collectButton.Position = UDim2.new(0.5, 0, 1, if wide then -130 else -180)
	end)
	collectButton.Size = UDim2.fromOffset(250, 56)
	collectButton.Visible = false
	collectButton.Parent = baseLayer
	collectButton.Activated:Connect(guard(callbacks.collect))

	type Plot = { button: TextButton, title: TextLabel, effect: TextLabel, price: TextLabel, coin: GuiObject, chip: Frame, max: TextLabel }
	local plots: { [string]: Plot } = {}
	for index, name in Config.Base.order do
		local style = BUILDINGS[name]
		local title = label({ TextXAlignment = Enum.TextXAlignment.Left })
		local max = label({ Text = "MAX", Position = UDim2.fromOffset(4, 3), Size = UDim2.new(1, -8, 1, -6), Visible = false })
		local effect = label({ TextXAlignment = Enum.TextXAlignment.Left })
		local price = label({})
		local coin = Icons.new("coin", UDim2.new(), UDim2.new())
		local icon = Icons.new(style.icon, UDim2.new(), UDim2.new())
		local chip = box({ BackgroundColor3 = GREY, BackgroundTransparency = 0 }, { corner(8), outline(2), coin, price, max })
		local plotButton = button({ BackgroundColor3 = BLUE }, 14, { icon, title, effect, chip })
		arrange(function()
			if wide then -- one row, so more of the base can be seen
				plotButton.Position = UDim2.new((index - 1) / 4, 6, 1, -118)
				plotButton.Size = UDim2.new(0.25, -12, 0, 114)
				icon.Position, icon.Size = UDim2.fromOffset(5, 6), UDim2.fromOffset(54, 54)
				title.Position, title.Size = UDim2.fromOffset(64, 8), UDim2.new(1, -72, 0, 24)
				effect.Position, effect.Size = UDim2.fromOffset(64, 34), UDim2.new(1, -72, 0, 20)
				chip.Position, chip.Size = UDim2.new(0, 10, 1, -52), UDim2.new(1, -20, 0, 36)
				coin.Position, coin.Size = UDim2.fromOffset(20, 2), UDim2.fromOffset(32, 32)
				price.Position, price.Size = UDim2.fromOffset(54, 3), UDim2.new(1, -74, 1, -6)
			else
				local column, row = (index - 1) % 2, (index - 1) // 2
				plotButton.Position = UDim2.new(column / 2, if column == 0 then 2 else 4, 1, -170 + row * 86)
				plotButton.Size = UDim2.new(0.5, -6, 0, 80)
				icon.Position, icon.Size = UDim2.fromOffset(4, 14), UDim2.fromOffset(48, 48)
				title.Position, title.Size = UDim2.fromOffset(56, 4), UDim2.new(1, -62, 0, 20)
				effect.Position, effect.Size = UDim2.fromOffset(56, 24), UDim2.new(1, -62, 0, 16)
				chip.Position, chip.Size = UDim2.fromOffset(56, 42), UDim2.new(1, -64, 0, 28)
				coin.Position, coin.Size = UDim2.fromOffset(4, 1), UDim2.fromOffset(26, 26)
				price.Position, price.Size = UDim2.fromOffset(32, 2), UDim2.new(1, -38, 1, -4)
			end
		end)
		plotButton.Parent = baseLayer
		plotButton.Activated:Connect(guard(function()
			if not profile then
				return
			end
			if Economy.canBuild(profile, name) then
				callbacks.build(name)
			elseif Economy.buildPrice(profile, name) then
				toast("Not enough coins")
			end
		end))
		plots[name] = { button = plotButton, title = title, effect = effect, price = price, coin = coin, chip = chip, max = max }
	end

	local function updateMine()
		if not profile then
			return
		end
		local now = os.time() + clockOffset
		local waiting = Economy.mineCoins(profile, now)
		collectButton.Visible = profile.mine > 0
		collectButton.BackgroundColor3 = if waiting > 0 then GREEN else GREY
		collectText.Text = if Economy.mineFull(profile, now)
			then `FULL! +{Format.short(waiting)}`
			elseif waiting > 0 then `COLLECT {Format.short(waiting)}`
			else "DIGGING..."
		local ready = Economy.mineFull(profile, now)
		for _, name in Config.Base.order do
			ready = ready or Economy.canBuild(profile, name)
		end
		baseBadge.Visible = ready
	end

	local function updateBase()
		if not profile then
			return
		end
		local open = Economy.baseOpen(profile)
		baseButton.Visible = open
		placePlay()
		baseCoins.Text = Format.short(profile.coins)
		for name, plot in plots do
			local style = BUILDINGS[name]
			local owned = (profile :: any)[name] :: number
			local cost = Economy.buildPrice(profile, name)
			plot.title.Text = if owned > 0 then `{style.title} {owned}` else style.title
			plot.effect.Text = if owned > 0 then style.effect(profile) else style.pitch
			plot.coin.Visible = cost ~= nil
			plot.price.Visible = cost ~= nil
			plot.max.Visible = cost == nil
			plot.price.Text = if cost then Format.short(cost) else ""
			plot.chip.BackgroundColor3 = if not cost
				then GOLD
				elseif Economy.canBuild(profile, name) then GREEN
				else GREY
		end
		updateMine()
	end

	---------------------------------------------------------------------------
	-- Run HUD

	hud.Visible = false
	local runCoinsPill, runCoins = pill({ Position = UDim2.fromOffset(6, 2) }, "coin")
	local runSoldiersPill, runSoldiers = pill({ Position = UDim2.fromOffset(6, 46) }, "soldiers")
	runCoinsPill.Parent = hud
	local runCoinIcon = runCoinsPill:FindFirstChild("Icon") :: GuiObject
	local coinJump: UIScale = make("UIScale", {})
	coinJump.Parent = runCoinsPill
	local lastJump = 0
	runSoldiersPill.Parent = hud
	local runLevel = label({
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 14, 0, 4),
		Size = UDim2.fromOffset(120, 28),
		Parent = hud,
	})

	local progressFill = box({
		BackgroundColor3 = GREEN,
		BackgroundTransparency = 0,
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		Size = UDim2.fromScale(1, 0),
	}, { corner(8) })
	local bestLine = box({
		BackgroundColor3 = GOLD,
		BackgroundTransparency = 0,
		AnchorPoint = Vector2.new(1, 0.5),
		Size = UDim2.fromOffset(28, 4),
		ZIndex = 2,
		Visible = false,
	}, {
		label({
			Text = "BEST",
			TextColor3 = GOLD,
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(0, -3, 0.5, 0),
			Size = UDim2.fromOffset(40, 15),
		}),
	})
	local progressBar = box({
		BackgroundColor3 = INK,
		BackgroundTransparency = 0.2,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -6, 0, 40),
		Size = UDim2.new(0, 16, 0.5, 0),
		Parent = hud,
	}, { corner(8), outline(2), progressFill, bestLine })
	bestLine.Position = UDim2.fromScale(1, 1)
	Icons.new("skull", UDim2.fromOffset(-10, -44), UDim2.fromOffset(36, 36)).Parent = progressBar
	local gemMarks: { GuiObject } = {}
	for i, milestone in Config.GemMilestones do
		local mark = Icons.new("gem", UDim2.fromScale(0.5, 1 - milestone), UDim2.fromOffset(26, 26))
		mark.AnchorPoint = Vector2.new(0.5, 0.5)
		mark.ZIndex = 3
		mark.Parent = progressBar
		gemMarks[i] = mark
	end

	local function banner(y: number, width: number, height: number, text: string, color: Color3): TextLabel
		return label({
			Text = text,
			TextColor3 = color,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.new(0.5, 0, 0, y),
			Size = UDim2.fromOffset(width, height),
			Visible = false,
			Parent = hud,
		})
	end
	local rapidText = banner(100, 220, 30, "", GOLD)
	local bossBanner = banner(150, 260, 64, "BOSS!", RED)
	local bossTip = banner(196, 330, 28, "", WHITE)
	local hintDrag = banner(200, 300, 34, "Drag left and right", WHITE)
	local hintCrates = banner(236, 300, 28, "Shoot the crates for help!", GOLD)

	-- Two choices at the bottom of the screen, filled by kills.
	local picks: { { choice: string, button: TextButton, icon: GuiObject, text: TextLabel, fill: Frame, key: TextLabel, ready: boolean } } = {}
	for index, choice in { "tower", "soldiers" } do
		local fill = box({
			BackgroundColor3 = GOLD,
			BackgroundTransparency = 0,
			AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.fromScale(0, 1),
			Size = UDim2.fromScale(1, 0),
		}, { corner(18), thick(0.09) })
		local pickIcon = Icons.new(choice, UDim2.new(0.5, -32, 0, -16), UDim2.fromOffset(64, 64))
		pickIcon.ZIndex = 2
		local pickText = label({
				Text = if choice == "tower" then "CROSSBOW" else `+{Config.Picks.soldiers} MAN`,
				Position = UDim2.new(0, 6, 1, -28),
				Size = UDim2.new(1, -12, 0, 22),
				ZIndex = 2,
			})
		local pickButton = button({ BackgroundColor3 = INK }, 18, { fill, pickIcon, pickText })
		pickButton.Selectable = false -- a gamepad uses X and B, the stick is for steering
		local key = label({ Position = UDim2.fromOffset(4, 3), Size = UDim2.new(1, -8, 1, -6) })
		local keyBox = box({
			BackgroundColor3 = INK,
			BackgroundTransparency = 0,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.new(if index == 1 then 1 else 0, 0, 0, 2),
			Size = UDim2.fromOffset(28, 28),
			ZIndex = 3,
			Visible = false,
			Parent = pickButton,
		}, { corner(8), outline(2), key })
		key:GetPropertyChangedSignal("Text"):Connect(function()
			keyBox.Visible = key.Text ~= ""
		end)
		pickButton.AnchorPoint = Vector2.new(index - 1, 1)
		pickButton.Position = UDim2.new(index - 1, if index == 1 then 4 else -4, 1, -16)
		pickButton.Size = UDim2.fromOffset(100, 76)
		pickButton.Parent = hud
		pickButton.Activated:Connect(function()
			callbacks.pick(choice)
		end)
		picks[index] = { choice = choice, button = pickButton, icon = pickIcon, text = pickText, fill = fill, key = key, ready = false }
	end
	local shownCharge = -1

	-- The values on screen, so updateRun only writes what changed.
	local shownCoins, shownSoldiers, shownProgress, shownBest, shownRapid = -1, -1, -1, -1, -1
	local shownBoss = false
	local runNumber = 0

	---------------------------------------------------------------------------
	-- Result

	resultLayer.Visible = false
	local function row(y: number, height: number, color: Color3): TextLabel
		return label({ TextColor3 = color, Position = UDim2.fromOffset(16, y), Size = UDim2.new(1, -32, 0, height) })
	end
	local resultTitle = row(16, 46, WHITE)
	local resultProgress = row(70, 30, WHITE)
	local resultBest = row(102, 26, GOLD)
	local resultCoins = row(138, 52, GOLD)
	resultCoins.Position = UDim2.fromOffset(130, 138)
	resultCoins.Size = UDim2.new(1, -176, 0, 52)
	local resultCoinIcon = Icons.new("coin", UDim2.fromOffset(66, 132), UDim2.fromOffset(64, 64))
	local resultBadge = Icons.new("trophy", UDim2.new(0.5, -48, 0, -78), UDim2.fromOffset(96, 96))
	local resultBonus = row(194, 28, GREEN)
	local resultGems = row(228, 32, WHITE)
	resultGems.Position = UDim2.fromOffset(164, 228)
	resultGems.Size = UDim2.new(1, -224, 0, 32)
	local resultGemIcon = Icons.new("gem", UDim2.fromOffset(122, 224), UDim2.fromOffset(40, 40))
	local continueText = label({ Position = UDim2.fromScale(0.08, 0.14), Size = UDim2.fromScale(0.84, 0.72) })
	local continueButton = button({ BackgroundColor3 = GREEN }, 20, { continueText })
	continueButton.Position = UDim2.new(0, 24, 1, -96)
	continueButton.Size = UDim2.new(1, -48, 0, 76)
	continueButton.Activated:Connect(guard(callbacks.continue))
	local resultPop: UIScale = make("UIScale", {})
	box({
		BackgroundColor3 = BLUE,
		BackgroundTransparency = 0,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(320, 370),
		Parent = resultLayer,
	}, {
		corner(24),
		outline(5),
		resultPop,
		resultTitle,
		resultProgress,
		resultBest,
		resultCoins,
		resultBonus,
		resultGems,
		resultGemIcon,
		resultCoinIcon,
		resultBadge,
		continueButton,
	})

	local counter: NumberValue = make("NumberValue", {})
	counter.Changed:Connect(function(value)
		resultCoins.Text = Format.short(value)
	end)
	local countTween: Tween? = nil

	---------------------------------------------------------------------------
	-- Volume: a speaker in the corner that opens a small panel

	local soundLayer = layer(math.huge, 5)
	local soundLevel = Config.SoundLevel
	local soundOpened = 0 -- counts uses, so the panel closes a while after the last one
	local soundIcon = label({ Position = UDim2.fromScale(0.14, 0.1), Size = UDim2.fromScale(0.72, 0.72) })
	local soundButton = button({ BackgroundColor3 = BLUE, Size = UDim2.fromOffset(40, 40) }, 12, { soundIcon })
	soundButton.Parent = soundLayer
	local soundPanel = box({
		BackgroundColor3 = INK,
		BackgroundTransparency = 0.05,
		Size = UDim2.fromOffset(236, 56),
		Active = true, -- a touch here must not steer the squad
		Visible = false,
		Parent = soundLayer,
	}, { corner(16) })
	local bars: { Frame } = {}
	for i = 1, 10 do
		bars[i] = box({
			BackgroundTransparency = 0,
			AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.new(0, 59 + (i - 1) * 12, 1, -12),
			Size = UDim2.fromOffset(9, 7 + i * 2.5),
			Parent = soundPanel,
		}, { corner(3) })
	end
	local function drawSound()
		soundIcon.Text = if soundLevel > 0 then "🔊" else "🔇"
		for i, bar in bars do
			bar.BackgroundColor3 = if i <= soundLevel then GREEN else GREY
		end
	end
	local function keepSoundOpen()
		soundOpened += 1
		local use = soundOpened
		task.delay(4, function()
			if use == soundOpened then
				soundPanel.Visible = false
			end
		end)
	end
	for _, step in { -1, 1 } do
		local change = button({ BackgroundColor3 = if step < 0 then RED else GREEN, Size = UDim2.fromOffset(40, 40) }, 12, {
			label({ Text = if step < 0 then "-" else "+", Position = UDim2.fromScale(0.1, 0.02), Size = UDim2.fromScale(0.8, 0.86) }),
		})
		change.Position = UDim2.fromOffset(if step < 0 then 8 else 188, 8)
		change.Parent = soundPanel
		change.Activated:Connect(function()
			keepSoundOpen()
			local level = math.clamp(soundLevel + step, 0, 10)
			if level ~= soundLevel then
				soundLevel = level
				drawSound()
				callbacks.sound(level)
			end
		end)
	end
	soundButton.Activated:Connect(function()
		soundPanel.Visible = not soundPanel.Visible
		keepSoundOpen()
	end)
	drawSound()

	local function show(screen: Frame)
		-- Below the counters in a run, below the cross in the base, and in the free corner at home.
		local y = if screen == hud then 92 elseif screen == baseLayer then 54 else 0
		soundButton.Position = UDim2.fromOffset(4, y)
		soundPanel.Position = UDim2.fromOffset(4, y + 48)
		soundPanel.Visible = false
		soundLayer.Visible = screen ~= resultLayer
		dailyLayer.Visible = false
		shopLayer.Visible = false
		home.Visible = screen == home
		baseLayer.Visible = screen == baseLayer
		hud.Visible = screen == hud
		resultLayer.Visible = screen == resultLayer
		dim.Visible = screen == resultLayer
		setFocus(if screen == home then playButton elseif screen == resultLayer then continueButton elseif screen == baseLayer then plots.mine.button else nil)
	end

	---------------------------------------------------------------------------
	-- Public methods

	local ui = {}

	function ui.setProfile(_self: UI, newProfile: Economy.Profile, offset: number)
		if profile and newProfile.coins > profile.coins then
			if home.Visible or dailyLayer.Visible then
				local source = if newProfile.chestAt ~= profile.chestAt then chestButton else claimButton
				fly(middle(source), coinsPill:FindFirstChild("Icon") :: GuiObject, 12)
			elseif baseLayer.Visible then
				fly(middle(collectButton), baseCoinsPill:FindFirstChild("Icon") :: GuiObject, 12)
			end
		end
		profile = newProfile
		clockOffset = offset
		playText.Text = "PLAY"
		playButton.BackgroundColor3 = GREEN
		coinsText.Text = Format.short(newProfile.coins)
		gemsText.Text = Format.short(newProfile.gems)
		levelText.Text = `LEVEL {newProfile.level}: {LevelGen.get(newProfile.level).boss.name}`
		bestFill.Size = UDim2.fromScale(newProfile.best, 1)
		bestFill.Visible = newProfile.best > 0
		bestText.Text = "BEST " .. math.floor(newProfile.best * 100) .. "%"

		for track, card in cards do
			local owned = (newProfile :: any)[track] :: number
			local cost, currency = Economy.price(newProfile, track)
			local affordable = Economy.canBuy(newProfile, track)
			if track == "weapon" then
				local nextWeapon = Config.Weapons[owned + 1]
				Icons.set(card.icon, "gun" .. owned)
				card.level.Text = Config.Weapons[owned].name
				card.info.Text = if nextWeapon then "Next: " .. nextWeapon.name else "Best gun!"
			else
				card.level.Text = "Lv " .. owned
				card.info.Text = ""
			end
			if cost and currency then
				card.price.Text = Format.short(cost)
				card.priceIcon.Visible = true
				Icons.set(card.priceIcon, CURRENCY_ICONS[currency])
				card.chip.BackgroundColor3 = if affordable then GREEN else GREY
			else
				card.price.Text = "MAX"
				card.priceIcon.Visible = false
				card.chip.BackgroundColor3 = GOLD
			end
			card.badge.Visible = affordable
		end
		updateChest()
		updateDaily()
		updateShop()
		updateBase()
	end

	function ui.setSound(_self: UI, level: number)
		soundLevel = level
		drawSound()
	end

	function ui.showBase(_self: UI)
		runNumber += 1
		show(baseLayer)
		updateMine()
	end

	function ui.showHome(_self: UI)
		runNumber += 1
		show(home)
		updateChest()
	end

	function ui.showRun(_self: UI, levelNumber: number, crossbows: boolean)
		-- Crossbows are bought in the base first.
		local towerPick = picks[1]
		towerPick.fill.Visible = crossbows
		Icons.set(towerPick.icon, if crossbows then "tower" else "lock")
		towerPick.text.Text = if crossbows then "CROSSBOW" else "IN BASE"
		runNumber += 1
		local thisRun = runNumber
		shownCoins, shownSoldiers, shownProgress, shownBest, shownRapid = -1, -1, -1, -1, -1
		shownBoss = false
		runLevel.Text = "LEVEL " .. levelNumber
		rapidText.Visible = false
		bossBanner.Visible = false
		bossTip.Visible = false
		local boss = LevelGen.get(levelNumber).boss
		bossBanner.Text = boss.name .. "!"
		bossTip.Text = boss.tip
		hintDrag.Visible = true
		hintCrates.Visible = true
		show(hud)
		task.delay(3, function()
			if thisRun == runNumber then
				hintDrag.Visible = false
				hintCrates.Visible = false
			end
		end)
	end

	function ui.updateRun(
		_self: UI,
		coins: number,
		soldiers: number,
		progress: number,
		best: number,
		rapidLeft: number,
		bossActive: boolean
	)
		local wholeCoins = math.floor(coins)
		if wholeCoins ~= shownCoins then
			shownCoins = wholeCoins
			runCoins.Text = Format.short(wholeCoins)
			-- The counter jumps a little when coins land, at most a few times per second.
			if wholeCoins > 0 and os.clock() - lastJump > 0.15 then
				lastJump = os.clock()
				coinJump.Scale = 1.15
				TweenService:Create(coinJump, TweenInfo.new(0.14), { Scale = 1 }):Play()
			end
		end
		if soldiers ~= shownSoldiers then
			shownSoldiers = soldiers
			runSoldiers.Text = tostring(soldiers)
		end
		local step = math.floor(math.clamp(progress, 0, 1) * 500)
		if step ~= shownProgress then
			shownProgress = step
			progressFill.Size = UDim2.fromScale(1, step / 500)
		end
		if best ~= shownBest then
			shownBest = best
			bestLine.Visible = best > 0
			bestLine.Position = UDim2.fromScale(1, 1 - best)
			-- Gems already collected on this level are faded.
			for i, mark in gemMarks do
				Icons.fade(mark, if best >= Config.GemMilestones[i] then 0.7 else 0)
			end
		end
		local seconds = math.ceil(rapidLeft)
		if seconds ~= shownRapid then
			shownRapid = seconds
			rapidText.Visible = seconds > 0
			rapidText.Text = "RAPID FIRE " .. seconds
		end
		if bossActive ~= shownBoss then
			shownBoss = bossActive
			bossBanner.Visible = bossActive
			bossTip.Visible = bossActive
			if bossActive then
				local thisRun = runNumber
				task.delay(3, function()
					if thisRun == runNumber then
						bossBanner.Visible = false
						bossTip.Visible = false
					end
				end)
			end
		end
	end

	function ui.updatePicks(_self: UI, charge: number, tower: boolean, soldiers: boolean)
		local step = math.floor(charge * 50)
		if step ~= shownCharge then
			shownCharge = step
			for _, entry in picks do
				entry.fill.Size = UDim2.fromScale(1, step / 50)
			end
		end
		for _, entry in picks do
			local ready = if entry.choice == "tower" then tower else soldiers
			if ready ~= entry.ready then
				entry.ready = ready
				entry.fill.BackgroundColor3 = if ready then GREEN else GOLD
			end
		end
	end

	function ui.showResult(_self: UI, result: Rewards.Result)
		runNumber += 1
		resultTitle.Text = if result.won then "LEVEL " .. result.level .. " CLEARED!" else "OVERRUN!"
		resultTitle.TextColor3 = if result.won then GREEN else RED
		resultProgress.Text = math.floor(result.progress * 100) .. "% of the way"
		resultBest.Text = if result.newBest and not result.won then "NEW BEST!" else ""
		resultBonus.Text = if result.bonus > 0 then "+" .. Format.short(result.bonus) .. " win bonus" else ""
		resultGems.Text = if result.gems > 0 then "+" .. result.gems else ""
		resultGemIcon.Visible = result.gems > 0
		Icons.set(resultBadge, if result.won then "trophy" else "skull")
		continueText.Text = if result.won then "NEXT LEVEL" else "UPGRADE"

		if countTween then
			countTween:Cancel()
		end
		counter.Value = 0
		resultCoins.Text = "0"
		local tween = TweenService:Create(counter, TweenInfo.new(0.9), { Value = result.coins })
		countTween = tween
		tween:Play()

		resultPop.Scale = 0.7
		TweenService:Create(resultPop, TweenInfo.new(0.25, Enum.EasingStyle.Back), { Scale = 1 }):Play()
		show(resultLayer)
	end

	function ui.tick(_self: UI)
		updateChest()
		updateDaily()
		updateMine()
	end

	function ui.toast(_self: UI, text: string)
		toast(text)
	end

	function ui.setBusy(_self: UI, value: boolean)
		busy = value
	end

	function ui.coinsFrom(_self: UI, position: Vector3, count: number)
		local camera = workspace.CurrentCamera
		if camera and hud.Visible then
			local point, visible = camera:WorldToScreenPoint(position)
			if visible then
				fly(Vector2.new(point.X, point.Y) - gui.AbsolutePosition, runCoinIcon, count)
			end
		end
	end

	function ui.animate(_self: UI, dt: number)
		animateCoins(dt)
	end

	function ui.setInput(_self: UI, kind: InputKind)
		inputKind = kind
		hintDrag.Text = STEER_HINTS[kind]
		for index, entry in picks do
			entry.key.Text = PICK_KEYS[kind][index]
		end
		setFocus(focus)
	end

	function ui.press(_self: UI)
		if busy or not profile then
			return
		end
		if dailyLayer.Visible then
			if dailyReady() then
				callbacks.daily()
			end
			closeDaily()
		elseif resultLayer.Visible then
			callbacks.continue()
		elseif baseLayer.Visible then
			callbacks.collect()
		elseif home.Visible then
			callbacks.play()
		end
	end

	function ui.back(_self: UI)
		if dailyLayer.Visible then
			closeDaily()
		elseif shopLayer.Visible then
			openShop(false)
		elseif baseLayer.Visible then
			callbacks.base(false)
		end
	end

	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(resize)
	GuiService:GetPropertyChangedSignal("TopbarInset"):Connect(resize)
	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
	resize()

	return ui :: any
end

return UI
