--!strict
-- The island with the player's buildings. It stands far behind the road, where a run never shows it.
-- Buildings are made of simple parts and get more details as they grow.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Economy = require(Shared.Economy)
local Crossbow = require(script.Parent.Crossbow)
local Figures = require(script.Parent.Figures)

type Piece = { part: BasePart, size: Vector3, offset: CFrame }
type Building = { level: number, age: number, pieces: { Piece }, label: TextLabel }

local BaseView = {}
BaseView.__index = BaseView

BaseView.ORIGIN = Vector3.new(-400, 0, 300)
BaseView.HALF_WIDTH = 17 -- what the camera has to fit across the screen
BaseView.WALKERS = 6

local GROW_SECONDS = 0.4
local SPOTS: { [string]: Vector3 } = {
	mine = Vector3.new(-8.5, 0, -9),
	barracks = Vector3.new(8.5, 0, -9),
	lab = Vector3.new(-8.5, 0, 9),
	workshop = Vector3.new(8.5, 0, 9),
}
local NAMES: { [string]: string } = { mine = "MINE", barracks = "BARRACKS", lab = "LAB", workshop = "WORKSHOP" }

local STONE = Color3.fromRGB(196, 192, 190)
local ROCK = Color3.fromRGB(122, 116, 130)
local DARK = Color3.fromRGB(44, 40, 58)
local WOOD = Color3.fromRGB(150, 92, 50)
local PLANK = Color3.fromRGB(196, 140, 84)
local WALL = Color3.fromRGB(246, 232, 206)
local BLUE = Color3.fromRGB(50, 110, 235)
local GOLD = Color3.fromRGB(255, 200, 50)
local PURPLE = Color3.fromRGB(150, 84, 235)
local GLASS = Color3.fromRGB(120, 240, 255)
local WHITE = Color3.fromRGB(245, 245, 250)

local UPRIGHT = CFrame.Angles(0, 0, math.rad(90)) -- cylinders lie on their side by default

local TOWER_SCALE = 0.52

type Add = (size: Vector3, offset: CFrame, color: Color3, shape: string?, material: Enum.Material?) -> ()

local function at(x: number, y: number, z: number): CFrame
	return CFrame.new(x, y, z)
end

-- A roof of two wedges with its ridge along the z axis.
local function roof(add: Add, width: number, height: number, depth: number, position: CFrame, color: Color3)
	local half = Vector3.new(depth, height, width / 2)
	add(half, position * at(-width / 4, height / 2, 0) * CFrame.Angles(0, math.rad(90), 0), color, "wedge")
	add(half, position * at(width / 4, height / 2, 0) * CFrame.Angles(0, math.rad(-90), 0), color, "wedge")
end

-- step is 1, 2 or 3: how grand the building looks.
local BUILD: { [string]: (add: Add, step: number) -> () } = {}

function BUILD.mine(add, step)
	add(Vector3.new(7, 5, 5), at(0, 2, -1.2) * CFrame.Angles(0, 0.2, 0.08), ROCK)
	add(Vector3.new(4.5, 4, 5), at(-2.6, 1.6, -0.6) * CFrame.Angles(0.1, -0.4, 0), ROCK:Lerp(DARK, 0.2))
	add(Vector3.new(4, 3.4, 4), at(2.8, 1.4, -0.4) * CFrame.Angles(0, 0.5, -0.1), ROCK:Lerp(WHITE, 0.15))
	add(Vector3.new(2.6, 3, 0.4), at(0, 1.5, 1.8), DARK)
	for _, side in { -1, 1 } do
		add(Vector3.new(0.5, 3.2, 0.7), at(side * 1.5, 1.6, 2), WOOD)
	end
	add(Vector3.new(3.8, 0.6, 0.8), at(0, 3.4, 2), WOOD)
	-- The cart and its gold.
	add(Vector3.new(1.8, 1, 1.4), at(0, 0.9, 3.8), PLANK)
	add(Vector3.new(1.4, 1.4, 1.4), at(-0.2, 1.6, 3.8), GOLD, "ball")
	add(Vector3.new(1, 1, 1), at(0.5, 1.6, 3.9), GOLD, "ball")
	if step >= 2 then
		for i, x in { -3.2, -4, -2.6 } do
			add(Vector3.one * (1.5 - i * 0.2), at(x, 0.5, 2.6 + i * 0.5), GOLD, "ball")
		end
		add(Vector3.new(0.8, 2.4, 0.8), at(3, 3.4, 0.6) * CFrame.Angles(0.2, 0.3, -0.3), GLASS, nil, Enum.Material.Neon)
	end
	if step >= 3 then
		add(Vector3.new(1.1, 3.2, 1.1), at(-2.4, 4.4, 0) * CFrame.Angles(0.1, 0.5, 0.25), PURPLE, nil, Enum.Material.Neon)
		add(Vector3.new(2.4, 2, 2.4), at(1, 5.2, -1.4) * CFrame.Angles(0, 0.4, 0), GOLD)
		add(Vector3.new(1.8, 1, 1.4), at(3.4, 0.9, 3.2), PLANK)
		add(Vector3.new(1.5, 1.5, 1.5), at(3.4, 1.7, 3.2), GOLD, "ball")
	end
end

function BUILD.barracks(add, step)
	add(Vector3.new(6.4, 0.6, 5.4), at(0, 0.3, 0), STONE)
	add(Vector3.new(5.6, 3.2, 4.6), at(0, 2, 0), WALL)
	roof(add, 6.8, 2.6, 5.6, at(0, 3.6, 0), BLUE)
	add(Vector3.new(1.5, 2.3, 0.3), at(0, 1.6, 2.4), WOOD)
	for _, side in { -1, 1 } do
		add(Vector3.new(0.9, 0.9, 0.2), at(side * 1.8, 2.2, 2.4), GLASS)
		add(Vector3.new(0.4, 3.4, 0.4), at(side * 2.8, 1.9, 2.3), WOOD)
	end
	if step >= 2 then
		add(Vector3.new(2.4, 6.4, 2.4), at(-3, 3.2, -1), STONE)
		add(Vector3.new(3, 0.7, 3), at(-3, 6.6, -1), BLUE)
		for _, side in { -1, 1 } do
			add(Vector3.new(0.7, 0.7, 3), at(-3 + side * 1.15, 7.2, -1), STONE)
		end
	end
	if step >= 3 then
		add(Vector3.new(2.4, 6.4, 2.4), at(3, 3.2, -1), STONE)
		add(Vector3.new(3, 0.7, 3), at(3, 6.6, -1), BLUE)
		add(Vector3.new(0.3, 2.4, 0.3), at(3, 8, -1), WHITE)
		add(Vector3.new(1.6, 1, 0.2), at(2.2, 8.7, -1), GOLD)
	end
end

function BUILD.lab(add, step)
	local height = 2.2 + step * 0.7
	add(Vector3.new(0.8, 6.4, 6.4), at(0, 0.4, 0) * UPRIGHT, STONE, "cylinder")
	add(Vector3.new(height, 5, 5), at(0, height / 2 + 0.4, 0) * UPRIGHT, WALL, "cylinder")
	add(Vector3.new(0.7, 5.6, 5.6), at(0, height + 0.5, 0) * UPRIGHT, PURPLE, "cylinder")
	add(Vector3.one * 4.6, at(0, height + 0.9, 0), GLASS, "ball")
	add(Vector3.new(1.4, 2.2, 0.4), at(0, 1.5, 2.4), PURPLE)
	add(Vector3.new(0.25, 1, 0.25), at(0, height + 3.5, 0), STONE)
	add(Vector3.one * 0.9, at(0, height + 4.2, 0), GOLD, "ball", Enum.Material.Neon)
	if step >= 2 then
		add(Vector3.new(3, 1.7, 1.7), at(3.2, 1.8, 1) * UPRIGHT, Color3.fromRGB(110, 240, 130), "cylinder", Enum.Material.Neon)
		add(Vector3.new(0.5, 2.1, 2.1), at(3.2, 0.3, 1) * UPRIGHT, DARK, "cylinder")
		add(Vector3.new(0.5, 2.1, 2.1), at(3.2, 3.4, 1) * UPRIGHT, DARK, "cylinder")
	end
	if step >= 3 then
		add(Vector3.new(4, 1.7, 1.7), at(-3.2, 2.3, 1) * UPRIGHT, Color3.fromRGB(255, 120, 200), "cylinder", Enum.Material.Neon)
		add(Vector3.new(0.5, 2.1, 2.1), at(-3.2, 0.3, 1) * UPRIGHT, DARK, "cylinder")
		add(Vector3.new(0.5, 2.1, 2.1), at(-3.2, 4.4, 1) * UPRIGHT, DARK, "cylinder")
	end
end

function BUILD.workshop(add, step)
	add(Vector3.new(6.4, 0.5, 5.2), at(0, 0.25, 0), STONE)
	add(Vector3.new(5.8, 3, 3.4), at(0, 2, -0.8), PLANK)
	roof(add, 6.6, 2, 4.4, at(0, 3.4, -0.8), Color3.fromRGB(235, 96, 60))
	add(Vector3.new(2.2, 2, 0.3), at(-1.2, 1.5, 0.9), DARK)
	add(Vector3.new(0.5, 1.8, 1.8), at(1.7, 2.3, 1) * CFrame.Angles(0, math.rad(90), 0), GOLD, "cylinder")
	-- One crossbow tower for each level.
	for i = 1, math.min(2, (step + 1) // 2) do
		local x = if i == 1 then 1.8 else -1.8
		Crossbow.build(function(role, size, offset, color, material, round)
			if role == "loose" then
				return
			end
			if role ~= "stand" then
				offset = at(0, Crossbow.HEIGHT, 0) * CFrame.Angles(0, math.pi, 0) * offset
			end
			local small = CFrame.new(offset.Position * TOWER_SCALE) * offset.Rotation
			add(size * TOWER_SCALE, at(x, 0.5, 3.4) * small, color, if round then "cylinder" else nil, material)
		end)
	end
end

local function emptyPlot(add: Add)
	add(Vector3.new(0.3, 7, 7), at(0, 0.1, 0) * UPRIGHT, Color3.fromRGB(176, 128, 82), "cylinder")
	add(Vector3.new(0.4, 2.6, 0.4), at(0, 1.3, 0), WOOD)
	add(Vector3.new(3, 1.6, 0.4), at(0, 2.6, 0.2), PLANK)
	add(Vector3.new(0.35, 1.1, 0.2), at(0, 2.6, 0.45), GOLD)
	add(Vector3.new(1.1, 0.35, 0.2), at(0, 2.6, 0.45), GOLD)
end

local function piece(parent: Instance, size: Vector3, color: Color3, shape: string?, material: Enum.Material?): BasePart
	local surface = material or Enum.Material.SmoothPlastic
	if shape == "wedge" then
		local wedge = Instance.new("WedgePart")
		wedge.Anchored = true
		wedge.CanCollide = false
		wedge.CanQuery = false
		wedge.CanTouch = false
		wedge.Material = surface
		wedge.Size = size
		wedge.Color = color
		wedge.Parent = parent
		return wedge
	end
	local part = Figures.part(parent, size, color, surface)
	if shape == "ball" then
		part.Shape = Enum.PartType.Ball
	elseif shape == "cylinder" then
		part.Shape = Enum.PartType.Cylinder
	end
	part.CastShadow = true
	return part
end

local function buildIsland(parent: Instance)
	local function fixed(size: Vector3, offset: CFrame, color: Color3, shape: string?)
		piece(parent, size, color, shape).CFrame = CFrame.new(BaseView.ORIGIN) * offset
	end
	local grass = Color3.fromRGB(112, 204, 84)
	local path = Color3.fromRGB(232, 206, 150)
	fixed(Vector3.new(34, 2, 36), at(0, -1, 0), grass)
	fixed(Vector3.new(32, 26, 34), at(0, -15, 0), ROCK)
	fixed(Vector3.new(37, 1.4, 39), at(0, -1.6, 0), path)
	fixed(Vector3.new(3.4, 0.1, 34), at(0, 0.05, 0), path)
	fixed(Vector3.new(32, 0.1, 3.4), at(0, 0.06, 0), path)
	-- The square in the middle, with the flag.
	fixed(Vector3.new(0.5, 6, 6), at(0, 0.2, 0) * UPRIGHT, STONE, "cylinder")
	fixed(Vector3.new(0.3, 9, 0.3), at(0, 4.5, 0), WHITE)
	fixed(Vector3.new(3.4, 2, 0.2), at(1.8, 7.8, 0), BLUE)
	fixed(Vector3.new(1, 1, 0.3), at(1.8, 7.8, 0), GOLD)
	for _, spot in { { -15, -16 }, { 15, -16 }, { -15.5, 0 }, { 15.5, 1 }, { 3.5, -16 }, { -15, 16 }, { 15, 16 } } do
		local x, z = spot[1], spot[2]
		if math.abs(z) > 3 then
			fixed(Vector3.new(0.8, 2.4, 0.8), at(x, 1.2, z), WOOD)
			fixed(Vector3.one * 3.4, at(x, 3.4, z), Color3.fromRGB(60, 160, 70), "ball")
			fixed(Vector3.one * 2.4, at(x + 0.3, 5, z), Color3.fromRGB(80, 184, 84), "ball")
		end
	end
end

local function lookOf(building: string, level: number): number
	if building == "workshop" then
		return if level >= 2 then 3 else 1
	end
	return if level >= 7 then 3 elseif level >= 4 then 2 else 1
end

local function rebuild(self: any, name: string, level: number)
	local building: Building = self.buildings[name]
	for _, old in building.pieces do
		old.part:Destroy()
	end
	table.clear(building.pieces)
	building.level = level
	local scale = 0.92 + 0.02 * level
	local function add(size: Vector3, offset: CFrame, color: Color3, shape: string?, material: Enum.Material?)
		local scaled = CFrame.new(offset.Position * scale) * offset.Rotation
		table.insert(building.pieces, {
			part = piece(self.folder, size * scale, color, shape, material),
			size = size * scale,
			offset = scaled,
		})
	end
	if level > 0 then
		BUILD[name](add, lookOf(name, level))
	else
		emptyPlot(add)
	end
	building.label.Text = if level > 0 then `{NAMES[name]} {level}` else NAMES[name]
end

local function grow(building: Building, spot: CFrame, t: number)
	-- Overshoots a little, so a new building pops into place.
	local scale = math.max(0.05, 1 + 2.7 * (t - 1) ^ 3 + 1.7 * (t - 1) ^ 2)
	for _, item in building.pieces do
		item.part.Size = item.size * scale
		item.part.CFrame = spot * CFrame.new(item.offset.Position * scale) * item.offset.Rotation
	end
end

local function new(parent: Instance)
	local folder = Instance.new("Folder")
	folder.Name = "Base"
	local self = { folder = folder, buildings = {} :: { [string]: Building }, labels = {} :: { BillboardGui } }
	buildIsland(folder)
	for _, name in Config.Base.order do
		local anchor = Figures.part(folder, Vector3.one * 0.2, WHITE)
		anchor.Transparency = 1
		anchor.CFrame = CFrame.new(BaseView.ORIGIN + SPOTS[name] * Vector3.new(0.92, 1, 1) + Vector3.new(0, 0.6, 5.2))
		local gui, label = Figures.label(anchor, 7.6, 1.5, 0)
		table.insert(self.labels, gui)
		self.buildings[name] = { level = -1, age = GROW_SECONDS, pieces = {}, label = label }
	end
	folder.Parent = parent
	return setmetatable(self, BaseView)
end

export type BaseView = typeof(new(Instance.new("Folder")))

function BaseView.new(parent: Instance): BaseView
	return new(parent)
end

-- Shows the buildings of this profile. Returns where something was just built, for the effects.
function BaseView.update(self: BaseView, profile: Economy.Profile, dt: number): Vector3?
	local built: Vector3? = nil
	for name, building in self.buildings do
		local level = (profile :: any)[name] :: number
		local spot = BaseView.ORIGIN + SPOTS[name]
		if level ~= building.level then
			local first = building.level < 0
			rebuild(self, name, level)
			building.age = if first then GROW_SECONDS else 0
			grow(building, CFrame.new(spot), if first then 1 else 0)
			if not first then
				built = spot
			end
		elseif building.age < GROW_SECONDS then
			building.age += dt
			grow(building, CFrame.new(spot), math.min(1, building.age / GROW_SECONDS))
		end
	end
	return built
end

function BaseView.setLabels(self: BaseView, visible: boolean)
	for _, gui in self.labels do
		gui.Enabled = visible
	end
end

-- Where soldier number i walks: up and down one of the two paths.
function BaseView.walker(i: number, clock: number): CFrame
	local phase = (clock * 0.07 + i * 0.29) % 2
	local forth = phase < 1
	local along = -14 + 28 * (if forth then phase else 2 - phase)
	local side = if forth then 1 else -1
	local position, heading
	if i % 2 == 0 then
		position, heading = Vector3.new(side, 0, along), if forth then math.pi else 0
	else
		position, heading = Vector3.new(along, 0, side), if forth then -math.pi / 2 else math.pi / 2
	end
	-- Around the flag, not through it.
	if math.abs(along) < 3.4 then
		local push = side * (3.4 - math.abs(along))
		position += if i % 2 == 0 then Vector3.new(push, 0, 0) else Vector3.new(0, 0, push)
	end
	return CFrame.new(BaseView.ORIGIN + position) * CFrame.Angles(0, heading, 0)
end

return BaseView
