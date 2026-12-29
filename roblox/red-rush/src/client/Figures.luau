--!strict
-- Builds the blocky toy figures and the small helpers Stage uses to make parts and labels.
-- A figure is a list of anchored parts plus where each one sits relative to the feet.
-- When the Blender models are in ReplicatedStorage.Models they are used, otherwise simple blocks.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local ModelData = require(script.Parent.ModelData)

export type Figure = {
	parts: { BasePart },
	offsets: { CFrame },
	pivots: { CFrame }, -- hip or shoulder, only used when the part swings
	swings: { number }, -- how much the part swings while running, 0 = rigid
	head: BasePart?, -- carries the health number
	gun: BasePart?, -- set when the figure uses the Blender models
	gui: BillboardGui?,
	label: TextLabel?,
}

local Figures = {}

local SCALE = Config.Squad.scale

Figures.PARKED = CFrame.new(0, -400, 0)

local SKIN = Color3.fromRGB(255, 204, 160)
local BLUE = Color3.fromRGB(45, 125, 255)
local BLUE_DARK = Color3.fromRGB(28, 62, 150)
local GUN_DARK = Color3.fromRGB(45, 48, 58)

function Figures.part(parent: Instance, size: Vector3, color: Color3, material: Enum.Material?): Part
	local part = Instance.new("Part")
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Material = material or Enum.Material.SmoothPlastic
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Size = size
	part.Color = color
	part.CFrame = Figures.PARKED
	part.Parent = parent
	return part
end

local models = ReplicatedStorage:FindFirstChild("Models")

-- Studio's importer turns every model half a turn, so the game turns them back.
local IMPORT_TURN = CFrame.Angles(0, math.pi, 0)

-- Copies one Blender model, or returns nil when it has not been imported.
-- The CFrame places the part compared with the model's origin.
function Figures.mesh(parent: Instance, name: string, scale: number): (MeshPart?, CFrame)
	local source = if models then models:FindFirstChild(name, true) else nil
	local data = ModelData[name]
	if not data or not source or not source:IsA("MeshPart") then
		return nil, CFrame.identity
	end
	local part = source:Clone()
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Size = data.size * scale
	part.CFrame = Figures.PARKED
	part.Parent = parent
	return part, CFrame.new(data.centre * scale) * IMPORT_TURN
end

-- A billboard with one big outlined text, sized in studs so it shrinks with distance.
function Figures.label(adornee: BasePart, width: number, height: number, lift: number): (BillboardGui, TextLabel)
	local gui = Instance.new("BillboardGui")
	gui.Size = UDim2.fromScale(width, height)
	gui.StudsOffsetWorldSpace = Vector3.new(0, lift, 0)
	gui.AlwaysOnTop = true
	gui.LightInfluence = 0
	gui.Enabled = false

	local text = Instance.new("TextLabel")
	text.Size = UDim2.fromScale(1, 1)
	text.BackgroundTransparency = 1
	text.Font = Enum.Font.FredokaOne
	text.TextScaled = true
	text.TextColor3 = Color3.new(1, 1, 1)
	text.Text = ""

	local stroke = Instance.new("UIStroke")
	stroke.Thickness = 2
	stroke.Color = Color3.fromRGB(30, 24, 40)
	stroke.Parent = text

	text.Parent = gui
	gui.Parent = adornee
	return gui, text
end

local function newFigure(): Figure
	return { parts = {}, offsets = {}, pivots = {}, swings = {}, head = nil, gun = nil, gui = nil, label = nil }
end

local function add(
	figure: Figure,
	parent: Instance,
	size: Vector3,
	color: Color3,
	offset: CFrame,
	pivot: CFrame?,
	swing: number?
): Part
	local part = Figures.part(parent, size, color)
	table.insert(figure.parts, part)
	table.insert(figure.offsets, offset)
	table.insert(figure.pivots, pivot or CFrame.identity)
	table.insert(figure.swings, swing or 0)
	return part
end

-- Body and two legs from Blender. Returns nil when the models are missing.
local function meshFigure(parent: Instance, name: string, scale: number): Figure?
	local figure = newFigure()
	local function insert(meshName: string, pivot: Vector3, swing: number): boolean
		local part, offset = Figures.mesh(parent, meshName, scale)
		if not part then
			return false
		end
		table.insert(figure.parts, part)
		table.insert(figure.offsets, CFrame.new(-pivot) * offset)
		table.insert(figure.pivots, CFrame.new(pivot))
		table.insert(figure.swings, swing)
		return true
	end
	if not insert(name .. "_body", Vector3.zero, 0) then
		return nil
	end
	figure.head = figure.parts[1]
	for legName, swing in { [name .. "_legL"] = -1, [name .. "_legR"] = 1 } do
		insert(legName, ModelData[legName].pivot * scale, swing)
	end
	return figure
end

-- Soldier: faces -Z, about 3.3 studs tall. The last two parts are the gun (see setGun).
function Figures.soldier(parent: Instance, isLeader: boolean): Figure
	local model = meshFigure(parent, if isLeader then "leader" else "soldier", SCALE)
	if model then
		model.parts[1].CastShadow = true
		return model
	end
	local figure = newFigure()
	for _, side in { -1, 1 } do
		add(figure, parent, Vector3.new(0.36, 1.1, 0.42), BLUE_DARK, CFrame.new(0, -0.55, 0), CFrame.new(side * 0.23, 1.1, 0), side)
	end
	local torso = add(figure, parent, Vector3.new(0.95, 1.2, 0.65), BLUE, CFrame.new(0, 1.7, 0))
	add(figure, parent, Vector3.new(0.72, 0.7, 0.7), SKIN, CFrame.new(0, 2.63, 0))
	local helmet = add(figure, parent, Vector3.new(0.92, 0.42, 0.92), BLUE_DARK, CFrame.new(0, 3.06, 0))
	add(figure, parent, Vector3.one, GUN_DARK, CFrame.identity)
	add(figure, parent, Vector3.one, GUN_DARK, CFrame.identity)
	torso.CastShadow = true
	helmet.CastShadow = true
	for i, part in figure.parts do
		part.Size *= SCALE
		figure.offsets[i] = CFrame.new(figure.offsets[i].Position * SCALE)
		figure.pivots[i] = CFrame.new(figure.pivots[i].Position * SCALE)
	end
	return figure
end

-- Runner in the stream: a small soldier without a gun.
function Figures.runner(parent: Instance): Figure
	local figure = meshFigure(parent, "soldier", 1)
	if figure then
		return figure
	end
	figure = newFigure()
	for _, side in { -1, 1 } do
		add(figure, parent, Vector3.new(0.36, 1.1, 0.42), BLUE_DARK, CFrame.new(0, -0.55, 0), CFrame.new(side * 0.23, 1.1, 0), side)
	end
	add(figure, parent, Vector3.new(0.95, 1.2, 0.65), BLUE, CFrame.new(0, 1.7, 0))
	add(figure, parent, Vector3.new(0.8, 0.9, 0.8), BLUE_DARK, CFrame.new(0, 2.75, 0))
	return figure
end

local GRIP = Vector3.new(0.05, 1.75, -0.75) -- where the Blender soldier holds the gun

-- One row per weapon tier: body size, muzzle size, body colour.
local GUNS: { { any } } = {
	{ Vector3.new(0.22, 0.28, 0.65), Vector3.new(0.14, 0.14, 0.2), GUN_DARK },
	{ Vector3.new(0.28, 0.36, 0.95), Vector3.new(0.18, 0.18, 0.4), Color3.fromRGB(92, 98, 112) },
	{ Vector3.new(0.42, 0.38, 1.2), Vector3.new(0.5, 0.26, 0.35), Color3.fromRGB(150, 88, 46) },
	{ Vector3.new(0.3, 0.42, 1.6), Vector3.new(0.2, 0.2, 0.6), Color3.fromRGB(52, 120, 76) },
	{ Vector3.new(0.6, 0.6, 1.3), Vector3.new(0.45, 0.45, 0.85), Color3.fromRGB(62, 72, 96) },
	{ Vector3.new(0.45, 0.55, 1.7), Vector3.new(0.3, 0.3, 1), Color3.fromRGB(232, 232, 245) },
}

-- How far in front of the soldier the muzzle is, for the flash.
function Figures.muzzle(tier: number): number
	if models then
		return (0.3 - ModelData["gun" .. tier].muzzle.Z) * SCALE
	end
	local row = GUNS[math.clamp(tier, 1, #GUNS)]
	return (0.3 + (row[1] :: Vector3).Z + (row[2] :: Vector3).Z) * SCALE
end

function Figures.setGun(figure: Figure, tier: number, glow: Color3)
	if #figure.parts <= 4 then -- a Blender figure: body, two legs and one gun
		local gun, offset = Figures.mesh(figure.parts[1].Parent :: Instance, "gun" .. tier, SCALE)
		if gun then
			if figure.gun then
				figure.gun:Destroy()
			end
			figure.gun = gun
			figure.parts[4] = gun
			figure.offsets[4] = CFrame.new(GRIP * SCALE) * offset
			figure.pivots[4] = CFrame.identity
			figure.swings[4] = 0
		end
		return
	end
	local row = GUNS[math.clamp(tier, 1, #GUNS)]
	local bodySize, tipSize = row[1] :: Vector3, row[2] :: Vector3
	local last = #figure.parts
	local body, tip = figure.parts[last - 1], figure.parts[last]
	body.Size = bodySize * SCALE
	body.Color = row[3] :: Color3
	tip.Size = tipSize * SCALE
	tip.Color = glow
	tip.Material = if tier >= 4 then Enum.Material.Neon else Enum.Material.SmoothPlastic
	figure.offsets[last - 1] = CFrame.new(Vector3.new(0.38, 1.7, -0.3 - bodySize.Z / 2) * SCALE)
	figure.offsets[last] = CFrame.new(Vector3.new(0.38, 1.7, -0.3 - bodySize.Z - tipSize.Z / 2) * SCALE)
end

-- Red horde figures face +Z. Measurements are for scale 1.
local function horde(parent: Instance, kind: string, scale: number): Figure
	local figure = newFigure()
	local function box(w: number, h: number, d: number, color: Color3, x: number, y: number, z: number): Part
		return add(figure, parent, Vector3.new(w, h, d) * scale, color, CFrame.new(x * scale, y * scale, z * scale))
	end
	local function limb(w: number, h: number, d: number, color: Color3, pivot: Vector3, offset: Vector3, swing: number)
		add(figure, parent, Vector3.new(w, h, d) * scale, color, CFrame.new(offset * scale), CFrame.new(pivot * scale), swing)
	end
	local function legs(width: number, spread: number, color: Color3)
		for _, side in { -1, 1 } do
			limb(width, 1.1, width + 0.05, color, Vector3.new(side * spread, 1.1, 0), Vector3.new(0, -0.55, 0), side)
		end
	end
	local function arms(width: number, length: number, spread: number, color: Color3)
		for _, side in { -1, 1 } do
			local pivot = Vector3.new(side * spread, 2, 0)
			limb(width, width, length, color, pivot, Vector3.new(0, 0, length / 2), -side * 0.25)
		end
	end

	if kind == "runner" then
		local body = Color3.fromRGB(255, 108, 40)
		local dark = Color3.fromRGB(176, 52, 30)
		legs(0.3, 0.2, dark)
		box(0.72, 1.15, 0.55, body, 0, 1.68, 0)
		box(0.82, 0.8, 0.8, body, 0, 2.66, 0.05)
		arms(0.24, 1, 0.5, dark)
		box(0.88, 0.22, 0.86, Color3.fromRGB(255, 232, 90), 0, 2.82, 0.05) -- headband
	elseif kind == "brute" then
		local body = Color3.fromRGB(164, 24, 34)
		local dark = Color3.fromRGB(96, 14, 30)
		local pad = Color3.fromRGB(58, 50, 68)
		legs(0.55, 0.42, dark)
		box(1.7, 1.4, 1.05, body, 0, 1.8, 0)
		box(0.85, 0.75, 0.8, body, 0, 2.85, 0.15)
		arms(0.5, 1.15, 1.08, dark)
		box(0.8, 0.55, 1.1, pad, -1.05, 2.5, 0)
		box(0.8, 0.55, 1.1, pad, 1.05, 2.5, 0)
		box(0.6, 0.16, 0.08, Color3.fromRGB(255, 225, 90), 0, 2.95, 0.57) -- eyes
	elseif kind == "boss" then
		local body = Color3.fromRGB(190, 26, 44)
		local dark = Color3.fromRGB(92, 12, 40)
		local armor = Color3.fromRGB(70, 40, 96)
		local gold = Color3.fromRGB(255, 200, 50)
		local bone = Color3.fromRGB(250, 236, 210)
		legs(0.6, 0.45, dark)
		box(1.9, 1.5, 1.15, body, 0, 1.85, 0)
		box(1.1, 0.8, 0.2, armor, 0, 1.75, 0.62) -- breastplate
		box(0.4, 0.4, 0.12, gold, 0, 1.9, 0.74) -- medal
		box(1.05, 0.9, 0.95, body, 0, 3.05, 0.1)
		arms(0.45, 0.9, 1.18, body)
		for _, side in { -1, 1 } do
			box(0.9, 0.55, 1.25, armor, side * 1.2, 2.6, 0)
			limb(0.72, 0.72, 0.62, dark, Vector3.new(side * 1.18, 2, 0), Vector3.new(0, 0, 1.15), -side * 0.25) -- fists
			local horn = CFrame.new(side * 0.72 * scale, 3.55 * scale, 0.1 * scale) * CFrame.Angles(0, 0, -side * math.rad(35))
			add(figure, parent, Vector3.new(0.26, 0.95, 0.26) * scale, bone, horn)
			box(0.24, 0.16, 0.08, Color3.fromRGB(255, 240, 80), side * 0.25, 3.14, 0.6).Material = Enum.Material.Neon
			box(0.2, 0.34, 0.2, gold, side * 0.35, 3.82, 0.1) -- crown points
		end
		box(0.95, 0.24, 0.85, gold, 0, 3.55, 0.1)
		box(0.2, 0.46, 0.2, gold, 0, 3.88, 0.1)
		box(1.7, 2, 0.14, armor, 0, 1.6, -0.66) -- cape
	else
		local body = Color3.fromRGB(230, 40, 46)
		local dark = Color3.fromRGB(140, 20, 36)
		legs(0.4, 0.25, dark)
		box(1, 1.15, 0.7, body, 0, 1.68, 0)
		box(0.95, 0.9, 0.9, body, 0, 2.7, 0.05)
		arms(0.3, 1.05, 0.66, dark)
	end
	return figure
end

-- Colours a whole figure without touching its texture. nil removes the colour again.
function Figures.tint(figure: Figure, tint: { number }?)
	for _, part in figure.parts do
		local glow = part:FindFirstChildOfClass("Highlight")
		if tint then
			local color = Color3.fromRGB(tint[1], tint[2], tint[3])
			local highlight = glow or Instance.new("Highlight")
			highlight.FillColor = color
			highlight.FillTransparency = 0.55
			highlight.OutlineColor = color
			highlight.OutlineTransparency = 1
			highlight.DepthMode = Enum.HighlightDepthMode.Occluded
			highlight.Parent = part
		elseif glow then
			glow:Destroy()
		end
	end
end

-- Brutes and the boss also get a health number above the head.
function Figures.enemy(parent: Instance, kind: string, scale: number): Figure
	local figure = meshFigure(parent, kind, scale) or horde(parent, kind, scale)
	if kind == "brute" or kind == "boss" then
		local torso = figure.head or figure.parts[3] -- in the block figures the torso comes after the legs
		local width = if kind == "boss" then 6.5 else 5
		local lift = scale * (if kind == "boss" then 2.3 else 2)
		figure.gui, figure.label = Figures.label(torso, width, width * 0.36, lift)
	end
	return figure
end

return Figures
