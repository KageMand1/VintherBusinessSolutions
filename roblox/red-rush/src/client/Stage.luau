--!strict
-- Draws the game. Sim is plain data; this module shows it with pooled local parts.
-- render/idle and event only queue part movement. updateCamera must be called every frame:
-- it animates the effects and moves everything with a single BulkMoveTo.

local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Sim = require(Shared.Sim)
local Format = require(Shared.Format)
local Economy = require(Shared.Economy)
local BaseView = require(script.Parent.BaseView)
local Crossbow = require(script.Parent.Crossbow)
local Figures = require(script.Parent.Figures)

type Figure = Figures.Figure

type EnemyView = {
	figure: Figure,
	kind: string,
	seen: number,
	hp: number,
	lost: number, -- damage not yet shown as a number
	lostFor: number,
	jolt: number,
}
type BarrelView = {
	parts: { BasePart },
	offsets: { CFrame },
	hpGui: BillboardGui,
	hpLabel: TextLabel,
	rewardGui: BillboardGui,
	rewardLabel: TextLabel,
	seen: number,
	hp: number,
	jolt: number,
}
type GateView = {
	parts: { BasePart },
	offsets: { CFrame },
	guis: { BillboardGui },
	labels: { TextLabel },
	seen: number,
}
type FloatText = {
	part: BasePart,
	gui: BillboardGui,
	label: TextLabel,
	stroke: UIStroke,
	position: Vector3,
	age: number,
	life: number,
	fade: number,
	active: boolean,
}
type Puff = {
	part: Part,
	position: Vector3,
	velocity: Vector3,
	size: number,
	age: number,
	life: number,
	active: boolean,
}
-- Red circle on the road and the bomb on its way down to it.
type BombView = { ring: Part, core: Part, ball: Part }
-- A crossbow tower. The role of a part says how it moves.
type TowerView = {
	parts: { BasePart },
	offsets: { CFrame },
	roles: { Crossbow.Role },
	age: number,
	kick: number,
	reload: number,
}
type Flash = { part: Part, left: number }
type Scroller = { part: BasePart, offset: CFrame, depth: number, length: number, rise: number }
type Ghosts = { enemies: { Sim.Enemy }, barrels: { Sim.Barrel }, gates: { Sim.Gate }, arch: Sim.Arch? }

local ROAD = Config.Road
local ROAD_NEAR, ROAD_FAR = -40, 700 -- the road runs on until the haze hides it
local MARKS_LENGTH = 340 -- lane dashes and posts repeat over this length
local PROPS_LENGTH = 455 -- towers and banners
local TOWER_SCALE = 0.86 -- small enough to fit beside the road on a phone
local RELOAD_SECONDS = 0.28 -- how long a crossbow is empty after a shot
local GROUND = -30 -- the water or sand far below the bridge
local CITY_LENGTH = 440 -- houses and office towers
local CITY_RISE = 80
local PROPS_RISE = 80 -- they come up from below over this distance, so nothing pops in

-- The timetable of a level is known, so things that are on their way are drawn long before
-- they enter the simulation at ROAD.spawnDepth. They come up from under the road at VIEW_DEPTH.
local VIEW_DEPTH = 260
local VIEW_RISE = 25
local LABEL_DEPTH = 125 -- signs are only shown closer than this
local FAR_DEPTH = 140 -- further away than this, parts update only every third frame
local BULLET_HEIGHT = 1.7 * Config.Squad.scale
local COIN_TEXTS = 12 -- the two text slots after these are kept for rewards
local KILL_STEPS = { 25, 50, 100, 150, 200, 300, 400, 500, 750, 1000 }
local FOV = 70
local IDLE_DEPTH = 17 -- on the home screen the squad stands further up the road, clear of the buttons
local IDLE_DEPTH_WIDE = 40 -- PLAY covers more of the road on a wide screen
local PITCH = math.rad(26) -- camera tilt, keeps the far spawn near the top of the screen
local SQUAD_ANGLE = math.rad(17.5) -- how far below the view centre the squad sits
-- How steeply the camera looks down on the base. A tall screen has room for more of the ground.
local BASE_ANGLE, BASE_ANGLE_TALL = math.rad(38), math.rad(49)
local BASE_LIFT, BASE_LIFT_TALL = math.rad(9), math.rad(4) -- keeps the base above the cards at the bottom of the screen
local ENEMY_PREWARM: { [string]: number } = { grunt = 190, runner = 40, brute = 14, boss = 2 }
local STRIDE: { [string]: number } = { grunt = 11, runner = 16, brute = 7.5, boss = 5 }

local Stage = {}
Stage.__index = Stage

local function rgb(color: { number }): Color3
	return Color3.fromRGB(color[1], color[2], color[3])
end

local function setText(label: TextLabel, text: string)
	if label.Text ~= text then
		label.Text = text
	end
end

local function setEnabled(gui: BillboardGui, enabled: boolean)
	if gui.Enabled ~= enabled then
		gui.Enabled = enabled
	end
end

local function hidden(parent: Instance): Part
	local part = Figures.part(parent, Vector3.one * 0.2, Color3.new())
	part.Transparency = 1
	return part
end

local function newBarrel(parent: Instance): BarrelView
	local parts: { BasePart } = {}
	local offsets: { CFrame } = {}
	local upright = CFrame.Angles(0, 0, math.rad(90))
	local function drum(height: number, width: number, y: number, color: Color3)
		local part = Figures.part(parent, Vector3.new(height, width, width), color)
		part.Shape = Enum.PartType.Cylinder
		table.insert(parts, part)
		table.insert(offsets, CFrame.new(0, y, 0) * upright)
	end
	local crate, offset = Figures.mesh(parent, "crate", 1)
	if crate then
		table.insert(parts, crate)
		table.insert(offsets, offset)
	else
		local band = Color3.fromRGB(70, 74, 92)
		drum(4.4, 6.6, 2.2, Color3.fromRGB(196, 118, 52))
		drum(0.5, 7, 0.9, band)
		drum(0.5, 7, 3.5, band)
		drum(0.3, 5.6, 4.5, Color3.fromRGB(255, 196, 70))
	end
	local anchor = hidden(parent)
	table.insert(parts, anchor)
	table.insert(offsets, CFrame.new(0, 3, 0))
	local hpGui, hpLabel = Figures.label(anchor, 7, 3.4, 0)
	local rewardGui, rewardLabel = Figures.label(anchor, 9, 2, 3.8)
	rewardLabel.TextColor3 = Color3.fromRGB(255, 232, 90)
	return {
		parts = parts,
		offsets = offsets,
		hpGui = hpGui,
		hpLabel = hpLabel,
		rewardGui = rewardGui,
		rewardLabel = rewardLabel,
		seen = 0,
		hp = 0,
		jolt = 0,
	}
end

-- Parts 1 and 2 are the translucent halves (left, right).
local function newGate(parent: Instance): GateView
	local parts: { BasePart } = {}
	local offsets: { CFrame } = {}
	local function add(size: Vector3, position: Vector3, color: Color3): Part
		local part = Figures.part(parent, size, color)
		table.insert(parts, part)
		table.insert(offsets, CFrame.new(position))
		return part
	end
	local half = ROAD.halfWidth
	for _, side in { -1, 1 } do
		add(Vector3.new(half - 0.6, 6, 0.3), Vector3.new(side * half / 2, 3.2, 0), Color3.new()).Transparency = 0.5
	end
	local frame = Color3.fromRGB(245, 245, 255)
	for _, x in { -half, 0, half } do
		add(Vector3.new(0.7, 7.4, 0.7), Vector3.new(x, 3.7, 0), frame)
	end
	add(Vector3.new(half * 2 + 0.7, 0.6, 0.8), Vector3.new(0, 7.1, 0), frame)
	local guis: { BillboardGui } = {}
	local labels: { TextLabel } = {}
	for _, side in { -1, 1 } do
		local anchor = hidden(parent)
		table.insert(parts, anchor)
		table.insert(offsets, CFrame.new(side * half / 2, 3.6, 0))
		local gui, label = Figures.label(anchor, half - 1.5, 3, 0)
		table.insert(guis, gui)
		table.insert(labels, label)
	end
	return { parts = parts, offsets = offsets, guis = guis, labels = labels, seen = 0 }
end

-- The x3 arch. Part 1 is the glowing middle.
local function newArch(parent: Instance): any
	local parts: { BasePart } = {}
	local offsets: { CFrame } = {}
	local function add(size: Vector3, position: Vector3, color: Color3, material: Enum.Material?): Part
		local part = Figures.part(parent, size, color, material)
		table.insert(parts, part)
		table.insert(offsets, CFrame.new(position))
		return part
	end
	local half = Config.Arch.halfWidth
	local blue, gold = Color3.fromRGB(60, 160, 255), Color3.fromRGB(255, 200, 50)
	add(Vector3.new(half * 2, 6.5, 0.3), Vector3.new(0, 3.25, 0), blue, Enum.Material.Neon).Transparency = 0.5
	for _, side in { -1, 1 } do
		add(Vector3.new(1, 8, 1), Vector3.new(side * (half + 0.5), 4, 0), gold)
		add(Vector3.new(1.5, 0.8, 1.5), Vector3.new(side * (half + 0.5), 8.2, 0), blue)
	end
	add(Vector3.new(half * 2 + 2, 1.2, 1.1), Vector3.new(0, 7.1, 0), gold)
	local anchor = hidden(parent)
	table.insert(parts, anchor)
	table.insert(offsets, CFrame.new(0, 3.6, 0))
	local gui, label = Figures.label(anchor, 8, 5, 0)
	return { parts = parts, offsets = offsets, gui = gui, label = label }
end

local function newText(parent: Instance): FloatText
	local part = hidden(parent)
	local gui, label = Figures.label(part, 4, 1.6, 0)
	return {
		part = part,
		gui = gui,
		label = label,
		stroke = label:FindFirstChildOfClass("UIStroke") :: UIStroke,
		position = Vector3.zero,
		age = 0,
		life = 1,
		fade = 0,
		active = false,
	}
end

-- Road, railings, causeway piers, the town and the props that scroll past.
local function buildWorld(self: any)
	local folder = self.folder
	local function block(size: Vector3, x: number, y: number, depth: number, color: Color3, theme: string?): Part
		local part = Figures.part(folder, size, color)
		part.CFrame = CFrame.new(x, y, -depth)
		if theme then
			table.insert(self.themed[theme], part)
		end
		return part
	end
	local function scroll(part: Part, x: number, y: number, depth: number, length: number, rise: number)
		table.insert(self.scrollers, {
			part = part,
			offset = CFrame.new(x, y, 0),
			depth = depth,
			length = length,
			rise = rise,
		})
		part.CFrame = CFrame.new(x, y, -depth)
	end

	local grey = Color3.new(0.5, 0.5, 0.5)
	local white = Color3.fromRGB(245, 245, 250)
	local stone = Color3.fromRGB(214, 208, 198)
	local middle = (ROAD_NEAR + ROAD_FAR) / 2
	local length = ROAD_FAR - ROAD_NEAR
	local half = ROAD.halfWidth

	block(Vector3.new(2048, 2, 2048), 0, -31, 200, grey, "ground")
	-- The sky: a huge box beyond the fog in the colour of the level. An Atmosphere cannot do this without
	-- a Sky object, and its blue would then tint the desert and the volcano.
	block(Vector3.new(2048, 1000, 4), 0, 460, 1020, grey, "sky")
	block(Vector3.new(4, 1000, 2048), -1022, 460, 0, grey, "sky")
	block(Vector3.new(4, 1000, 2048), 1022, 460, 0, grey, "sky")
	block(Vector3.new(2048, 4, 2048), 0, 960, 0, grey, "sky")
	local road = block(Vector3.new(half * 2 + 2, 3, length), 0, -1.5, middle, grey, "road")
	road.Material = Enum.Material.SmoothPlastic
	for _, side in { -1, 1 } do
		block(Vector3.new(0.8, 0.7, length), side * (half + 1), 0.25, middle, grey, "trim")
		block(Vector3.new(0.35, 0.35, length), side * (half + 1), 1.7, middle, white)
		block(Vector3.new(0.9, 0.5, length), side * (half + 1), -3, middle, stone)
	end
	for depth = ROAD_NEAR + 15, 400, 34 do
		block(Vector3.new(half * 1.6, 27, 5), 0, -16.5, depth, stone)
	end

	-- Low wall between the power-up lane and the horde lane.
	block(Vector3.new(0.7, 0.8, ROAD_FAR - 26), ROAD.laneSplit, 0.4, (ROAD_FAR + 26) / 2, grey, "trim")
	block(Vector3.new(1, 1.4, 1), ROAD.laneSplit, 0.7, 26, white)

	-- Lane dashes and railing posts.
	for i = 0, 33 do
		local depth = i * MARKS_LENGTH / 34
		for _, x in { -half + 0.6, 4.25 } do
			scroll(Figures.part(folder, Vector3.new(0.35, 0.2, 4), white), x, 0.08, depth, MARKS_LENGTH, 0)
		end
		for _, side in { -1, 1 } do
			scroll(Figures.part(folder, Vector3.new(0.6, 1.9, 0.6), white), side * (half + 1), 0.95, depth, MARKS_LENGTH, 0)
		end
	end

	-- Towers and banners take turns along both sides.
	for i = 0, 12 do
		local depth = i * PROPS_LENGTH / 13
		for _, side in { -1, 1 } do
			local x = side * (half + 3.2)
			local function prop(size: Vector3, dx: number, y: number, color: Color3, theme: string?)
				local part = Figures.part(folder, size, color)
				if theme then
					table.insert(self.themed[theme], part)
				end
				scroll(part, x + side * dx, y, depth, PROPS_LENGTH, 50)
			end
			if (i + (if side > 0 then 1 else 0)) % 2 == 0 then
				prop(Vector3.new(3.4, 36, 3.4), 0, -12, stone) -- stands on the ground far below
				prop(Vector3.new(4.4, 0.8, 4.4), 0, 6.4, grey, "trim")
				prop(Vector3.new(3, 1.8, 3), 0, 7.7, white)
				prop(Vector3.new(4.6, 1, 4.6), 0, 9.1, Color3.fromRGB(50, 110, 235))
			else
				prop(Vector3.new(0.5, 10, 0.5), -1, 3, white)
				prop(Vector3.new(2.6, 3.6, 0.2), 0.4, 6, grey, "trim")
				prop(Vector3.new(1.2, 1.2, 0.8), 0.4, 6.2, white)
				prop(Vector3.new(1.1, 1.1, 1.1), -1, 8.4, Color3.fromRGB(255, 240, 150))
				prop(Vector3.new(2.4, 29, 2.4), -1, -15.5, stone)
			end
		end
	end

	-- The town around the bridge: houses and trees on small islands, office towers and a skyline behind.
	local cityLength = CITY_LENGTH
	local function building(x: number, depth: number, turn: number)
		local spin = CFrame.Angles(0, turn, 0)
		return function(size: Vector3, offset: CFrame, theme: string | Color3, shape: Enum.PartType?)
			local part = Figures.part(folder, size, if typeof(theme) == "Color3" then theme else grey)
			if shape then
				part.Shape = shape
			end
			if typeof(theme) == "string" then
				table.insert(self.themed[theme], part)
			end
			local root = CFrame.new(x, 0, 0) * spin * offset
			table.insert(self.scrollers, {
				part = part,
				offset = root,
				depth = depth,
				length = cityLength,
				rise = CITY_RISE,
			})
			part.CFrame = root + Vector3.new(0, 0, -depth)
		end
	end
	local function officeTower(x: number, depth: number, i: number, top: number, width: number)
		local add = building(x, depth, 0)
		local wall = "wall" .. (i % 3 + 1)
		local height = top - GROUND
		local middleY = GROUND + height / 2
		add(Vector3.new(width, height, width), CFrame.new(0, middleY, 0), wall)
		if i % 2 == 0 then
			-- Bands of windows around the top floors.
			for floor = 1, 4 do
				add(Vector3.new(width + 0.9, 1.9, width + 0.9), CFrame.new(0, top + 0.8 - floor * 4.4, 0), "glass")
			end
		else
			-- Tall windows from top to bottom.
			add(Vector3.new(width + 0.9, height - 3, width * 0.4), CFrame.new(0, middleY - 1, 0), "glass")
			add(Vector3.new(width * 0.4, height - 3.4, width + 0.9), CFrame.new(0, middleY - 1.2, 0), "glass")
		end
		add(Vector3.new(width + 1.8, 1.2, width + 1.8), CFrame.new(0, top + 0.5, 0), "trim")
		if i % 3 == 0 then
			add(Vector3.new(0.5, 7, 0.5), CFrame.new(0, top + 4.5, 0), white)
			add(Vector3.one * 1.3, CFrame.new(0, top + 8.4, 0), Color3.fromRGB(255, 90, 80), Enum.PartType.Ball)
		elseif i % 3 == 1 then
			add(Vector3.new(width * 0.55, 2.6, width * 0.55), CFrame.new(0, top + 2.3, 0), wall)
		end
	end
	local trunk = Color3.fromRGB(120, 82, 58)
	local function island(x: number, depth: number, i: number, top: number)
		local add = building(x, depth, i * 0.7)
		add(Vector3.new(13, top - GROUND, 13), CFrame.new(0, (top + GROUND) / 2 - 0.6, 0), "rock")
		add(Vector3.new(14, 1.4, 14), CFrame.new(0, top - 0.7, 0), "grass")
		local function tree(tx: number, tz: number, size: number)
			add(Vector3.new(0.9, 3, 0.9), CFrame.new(tx, top + 1.5, tz), trunk)
			add(Vector3.one * size, CFrame.new(tx, top + 2.4 + size / 2, tz), "leaf", Enum.PartType.Ball)
		end
		tree(4.4, 3.6, 4)
		if i % 3 == 2 then
			tree(-3.6, 2.4, 5)
			tree(-0.6, -3.8, 4.4)
			return
		end
		add(Vector3.new(7, 5, 6), CFrame.new(-1.6, top + 2.5, -1.4), "wall" .. (i % 3 + 1))
		add(Vector3.new(5.6, 5.6, 7.6), CFrame.new(-1.6, top + 5, -1.4) * CFrame.Angles(0, 0, math.rad(45)), "roof")
		add(Vector3.new(4.6, 1.6, 6.8), CFrame.new(-1.6, top + 3, -1.4), "glass")
	end
	for i = 0, 15 do
		local side = if i % 2 == 0 then 1 else -1
		local depth = i * cityLength / 16
		local x = side * (26 + (i * 5) % 9)
		-- Every third is a tower, so the row does not get crowded.
		if i % 3 == 0 then
			officeTower(x + side * 2, depth, i // 3, 2 + (i * 7) % 11, 10 + i % 3)
		else
			island(x, depth, i, -9 + (i * 5) % 7)
		end
	end
	for i = 0, 9 do
		local side = if i % 2 == 0 then 1 else -1
		officeTower(side * (54 + (i * 17) % 34), (i + 0.5) * cityLength / 10, i, 8 + (i * 13) % 27, 13 + i % 4)
	end

	-- A pale skyline that stands still far away in the haze.
	for i = 1, 16 do
		local side = if i % 2 == 0 then 1 else -1
		local height = 50 + (i * 23) % 47
		local width = 18 + (i * 7) % 13
		block(Vector3.new(width, height, width), side * (34 + (i * 41) % 190), GROUND + height / 2, 430 + (i * 29) % 90, grey, "far")
	end
end

local function push(self: any, part: BasePart, cframe: CFrame)
	table.insert(self.moveParts, part)
	table.insert(self.moveCFrames, cframe)
end

local function place(self: any, figure: Figure, root: CFrame, swing: number)
	local parts, offsets, pivots, swings = figure.parts, figure.offsets, figure.pivots, figure.swings
	local moveParts, moveCFrames = self.moveParts, self.moveCFrames
	local n = #moveParts
	for i = 1, #parts do
		local amount = swings[i]
		n += 1
		moveParts[n] = parts[i]
		moveCFrames[n] = if amount == 0
			then root * offsets[i]
			else root * pivots[i] * CFrame.Angles(swing * amount, 0, 0) * offsets[i]
	end
end

local function park(self: any, parts: { BasePart })
	for _, part in parts do
		push(self, part, Figures.PARKED)
	end
end

local function flush(self: any)
	if #self.moveParts > 0 then
		workspace:BulkMoveTo(self.moveParts, self.moveCFrames, Enum.BulkMoveMode.FireCFrameChanged)
		table.clear(self.moveParts)
		table.clear(self.moveCFrames)
	end
end

local function newBullet(self: any): Part
	local part = Figures.part(self.folder, self.bulletSize, self.bulletColor, Enum.Material.Neon)
	table.insert(self.bulletPool, part)
	return part
end

local function setWeapon(self: any, tier: number)
	if self.weapon == tier then
		return
	end
	self.weapon = tier
	local color = rgb(Config.Weapons[tier].color)
	self.bulletColor = color
	self.bulletSize = Vector3.new(0.22 + tier * 0.03, 0.22 + tier * 0.03, 1.6 + tier * 0.35)
	for _, bullet in self.bulletPool do
		bullet.Color = color
		bullet.Size = self.bulletSize
	end
	for _, soldier in self.soldiers do
		Figures.setGun(soldier, tier, color)
	end
	for _, flash in self.flashes do
		flash.part.Color = color
	end
end

-- Squad around (x, depth). New soldiers slide in from behind their slot.
local function drawSquad(self: any, x: number, depth: number, count: number, dt: number, running: boolean)
	local blend = 1 - math.exp(-12 * dt)
	local clock = self.clock
	count = math.min(count, #self.soldiers)
	for i = 1, count do
		local sideways, forwards = Sim.formation(i)
		local slot = self.slots[i]
		if i > self.shownSoldiers then
			slot = Vector2.new(sideways * 1.3, forwards - 4)
		end
		slot = slot:Lerp(Vector2.new(sideways, forwards), blend)
		self.slots[i] = slot
		local bob, swing, lean
		if running then
			local step = clock * 11 + i * 1.3
			bob, swing, lean = math.abs(math.sin(step)) * 0.18, math.sin(step) * 0.55, -0.06
		else
			bob, swing, lean = math.sin(clock * 2.2 + i * 0.7) * 0.07 + 0.07, 0, 0
		end
		local root = CFrame.new(Sim.soldierX(x, slot.X), bob, -slot.Y - depth)
		place(self, self.soldiers[i], if lean == 0 then root else root * CFrame.Angles(lean, 0, 0), swing)
	end
	for i = count + 1, self.shownSoldiers do
		park(self, self.soldiers[i].parts)
	end
	self.shownSoldiers = count
	self.focusX = x
end

-- How far below the road something is while it comes into view.
local function sunk(depth: number, height: number): number
	return -height * math.clamp((depth - VIEW_DEPTH + VIEW_RISE) / VIEW_RISE, 0, 1)
end

local function drawRunners(self: any, runners: { Sim.Runner })
	local pool = self.runnerPool
	for i, runner in runners do
		local figure = pool[i]
		if not figure then
			figure = Figures.runner(self.folder)
			pool[i] = figure
		end
		local step = self.clock * 16 + i * 1.3
		local root = CFrame.new(runner.x, math.abs(math.sin(step)) * 0.25, -runner.depth) * CFrame.Angles(-0.2, 0, 0)
		place(self, figure, root, math.sin(step) * 0.8)
	end
	for i = #runners + 1, self.shownRunners do
		park(self, pool[i].parts)
	end
	self.shownRunners = #runners
end

local function newBomb(parent: Instance): BombView
	local radius = Config.BossTricks.bombRadius
	local red = Color3.fromRGB(255, 50, 50)
	local ring = Figures.part(parent, Vector3.new(0.12, radius * 2, radius * 2), red, Enum.Material.Neon)
	ring.Shape = Enum.PartType.Cylinder
	ring.Transparency = 0.35
	local core = Figures.part(parent, Vector3.new(0.14, 1, 1), red, Enum.Material.Neon)
	core.Shape = Enum.PartType.Cylinder
	core.Transparency = 0.2
	local ball = Figures.part(parent, Vector3.one * 2.4, Color3.fromRGB(35, 35, 45))
	ball.Shape = Enum.PartType.Ball
	return { ring = ring, core = core, ball = ball }
end

local function drawBombs(self: any, bombs: { Sim.Bomb })
	local flat = CFrame.Angles(0, 0, math.rad(90))
	for i, bomb in bombs do
		local view = self.bombs[i]
		if not view then
			view = newBomb(self.folder)
			self.bombs[i] = view
		end
		-- The inner circle grows and fills the ring at the moment the bomb lands.
		local t = 1 - math.max(0, bomb.left) / Config.BossTricks.bombFuse
		local width = math.max(0.5, t * Config.BossTricks.bombRadius * 2)
		view.core.Size = Vector3.new(0.14, width, width)
		push(self, view.ring, CFrame.new(bomb.x, 0.14, 0) * flat)
		push(self, view.core, CFrame.new(bomb.x, 0.2, 0) * flat)
		local from, to = Vector3.new(bomb.fromX, 9, -bomb.fromDepth), Vector3.new(bomb.x, 1, 0)
		push(self, view.ball, CFrame.new(from:Lerp(to, t) + Vector3.new(0, math.sin(t * math.pi) * 14, 0)))
	end
	for i = #bombs + 1, self.shownBombs do
		local view = self.bombs[i]
		park(self, { view.ring, view.core, view.ball })
	end
	self.shownBombs = #bombs
end

local function newTower(parent: Instance): TowerView
	local view: TowerView = { parts = {}, offsets = {}, roles = {}, age = 0, kick = 0, reload = 0 }
	Crossbow.build(function(role, size, offset, color, material, round)
		local part = Figures.part(parent, size * TOWER_SCALE, color, material)
		if round then
			part.Shape = Enum.PartType.Cylinder
		end
		part.CastShadow = role == "stand" or role == "bow"
		table.insert(view.parts, part)
		table.insert(view.offsets, CFrame.new(offset.Position * TOWER_SCALE) * offset.Rotation)
		table.insert(view.roles, role)
	end)
	return view
end

local function drawTowers(self: any, towers: { Sim.Tower }, dt: number)
	for i, tower in towers do
		local view = self.towers[i]
		if i > self.shownTowers then
			view.age, view.kick, view.reload = 0, 0, 0
		end
		view.age += dt
		view.kick = math.max(0, view.kick - dt * 5)
		view.reload = math.max(0, view.reload - dt)
		-- Rises out of the road with a small bounce.
		local t = math.min(1, view.age / 0.35)
		local y = -5 * (1 - t) + math.sin(t * math.pi) * 1.2
		local root = CFrame.new(tower.x, y, -tower.depth)
		local bow = root * CFrame.new(0, Crossbow.HEIGHT * TOWER_SCALE, 0) * CFrame.Angles(0, -tower.aim, 0) * CFrame.new(0, 0, view.kick)
		for index, part in view.parts do
			local role = view.roles[index]
			if role == "stand" then
				push(self, part, root * view.offsets[index])
			elseif (role == "loose" and view.reload <= 0) or ((role == "drawn" or role == "bolt") and view.reload > 0) then
				push(self, part, Figures.PARKED)
			else
				push(self, part, bow * view.offsets[index])
			end
		end
	end
	for i = #towers + 1, self.shownTowers do
		park(self, self.towers[i].parts)
	end
	self.shownTowers = #towers
end

local function drawBolts(self: any, bolts: { Sim.Bullet })
	for i, bolt in bolts do
		local part = self.bolts[i]
		if not part then
			part = Figures.part(self.folder, Vector3.new(0.4, 0.4, 3.4), Color3.fromRGB(255, 225, 90), Enum.Material.Neon)
			self.bolts[i] = part
		end
		local turn = CFrame.Angles(0, -math.atan2(bolt.vx, Config.Towers.boltSpeed), 0)
		push(self, part, CFrame.new(bolt.x, 3, -bolt.depth) * turn)
	end
	for i = #bolts + 1, self.shownBolts do
		push(self, self.bolts[i], Figures.PARKED)
	end
	self.shownBolts = #bolts
end

-- The guardian's shield covers one half of the boss and slides over when it changes side.
local function drawShield(self: any, sim: Sim.Sim, dt: number)
	local boss = sim.boss
	if boss and not boss.dead and sim.shieldSide ~= 0 then
		self.shieldX += (sim.shieldSide - self.shieldX) * (1 - math.exp(-14 * dt))
		local spot = Vector3.new(boss.x + self.shieldX * 3.9, 7, 7 - boss.depth)
		push(self, self.shield, CFrame.new(spot))
		self.shieldShown = true
	elseif self.shieldShown then
		self.shieldShown = false
		push(self, self.shield, Figures.PARKED)
	end
end

local function drawArch(self: any, arch: Sim.Arch?)
	local view = self.arch
	if arch then
		if not self.archShown then
			setText(view.label, "x" .. arch.multiply)
		end
		setEnabled(view.gui, arch.depth < LABEL_DEPTH)
		local pulse = math.sin(self.clock * 8) * 0.12
		local root = CFrame.new(arch.x, sunk(arch.depth, 10), -arch.depth)
		for i, part in view.parts do
			push(self, part, root * view.offsets[i])
		end
		view.parts[1].Transparency = 0.5 + pulse
	elseif self.archShown then
		park(self, view.parts)
		setEnabled(view.gui, false)
	end
	self.archShown = arch ~= nil
end

local function acquireEnemy(self: any, kind: string): EnemyView
	local view = table.remove(self.enemyPools[kind])
	if not view then
		local figure = Figures.enemy(self.folder, kind, Config.Enemies[kind].scale)
		view = { figure = figure, kind = kind, seen = 0, hp = -1, lost = 0, lostFor = 0, jolt = 0 }
	end
	view.hp, view.lost, view.lostFor, view.jolt = -1, 0, 0, 0
	return view
end

local function releaseEnemy(self: any, view: EnemyView)
	park(self, view.figure.parts)
	if view.figure.gui then
		setEnabled(view.figure.gui, false)
	end
	table.insert(self.enemyPools[view.kind], view)
end

-- Works out what is on its way but not in the simulation yet, and where it is right now.
local function updateGhosts(self: any, sim: Sim.Sim): Ghosts
	local ghosts: Ghosts = self.ghosts
	local known = self.ghostOf
	table.clear(ghosts.enemies)
	table.clear(ghosts.barrels)
	table.clear(ghosts.gates)
	ghosts.arch = nil
	if sim.state ~= "running" then
		return ghosts
	end
	local level = sim.level
	local extra = VIEW_DEPTH - ROAD.spawnDepth

	for index = sim.nextSpawn, #level.spawns do
		local entry = level.spawns[index]
		local early = math.max(0, entry.t - sim.time)
		if early * Config.Enemies.boss.speed > extra then
			break -- even the slowest enemy is still out of sight
		end
		local depth = entry.depth + early * Config.Enemies[entry.kind].speed
		if depth > VIEW_DEPTH then
			continue
		end
		local ghost = known[entry]
		if not ghost then
			ghost = {
				kind = entry.kind,
				x = entry.x,
				hp = entry.hp,
				maxHp = entry.hp,
				coins = 0,
				offset = 0,
				phase = Sim.phase(index),
				dead = false,
			}
			known[entry] = ghost
		end
		ghost.depth = depth
		table.insert(ghosts.enemies, ghost)
	end

	local function props(list: { any }, first: number, out: { any }, build: (any) -> any)
		for index = first, #list do
			local depth = ROAD.spawnDepth + (list[index].t - sim.time) * ROAD.scrollSpeed
			if depth > VIEW_DEPTH then
				break
			end
			local ghost = known[list[index]]
			if not ghost then
				ghost = build(list[index])
				known[list[index]] = ghost
			end
			ghost.depth = depth
			table.insert(out, ghost)
		end
	end
	props(level.barrels, sim.nextBarrel, ghosts.barrels, function(entry)
		return { hp = entry.hp, maxHp = entry.hp, reward = entry.reward }
	end)
	props(level.gates, sim.nextGate, ghosts.gates, function(entry)
		return { left = entry.left, right = entry.right }
	end)
	local arches: { Sim.Arch } = {}
	props(level.arches, sim.nextArch, arches, function(entry)
		return { x = Config.Arch.centre, multiply = entry.multiply, time = 0 }
	end)
	ghosts.arch = arches[1]
	return ghosts
end

local function drawEnemies(self: any, sim: Sim.Sim, enemies: { Sim.Enemy }, dt: number)
	local frame = self.frame
	local views = self.enemyViews
	for index, enemy in enemies do
		if enemy.dead then
			continue
		end
		local view = views[enemy]
		if not view then
			view = acquireEnemy(self, enemy.kind)
			views[enemy] = view
			if enemy.kind == "boss" then
				Figures.tint(view.figure, sim.level.boss.tint)
			end
		end
		local fresh = view.seen ~= frame - 1
		view.seen = frame
		if enemy.depth > FAR_DEPTH and not fresh and (frame + index) % 3 ~= 0 then
			continue
		end
		local scale = Config.Enemies[enemy.kind].scale
		local step = sim.time * STRIDE[enemy.kind] + enemy.phase
		local wave = math.sin(step)
		local lean = if enemy.kind == "runner" then 0.32 else 0.1
		local root = CFrame.new(enemy.x, math.abs(wave) * 0.25 * scale + sunk(enemy.depth, 5 * scale), -enemy.depth)
			* CFrame.Angles(lean - view.jolt * 1.5, 0, wave * 0.07)
		place(self, view.figure, root, wave * 0.75)
		view.jolt = math.max(0, view.jolt - dt)

		local gui, label = view.figure.gui, view.figure.label
		if gui and label and view.hp ~= enemy.hp then
			if view.hp > enemy.hp then
				view.lost += view.hp - enemy.hp
				view.jolt = 0.08
			end
			view.hp = enemy.hp
			setEnabled(gui, enemy.kind == "boss" or enemy.hp < enemy.maxHp)
			setText(label, Format.short(math.max(1, math.ceil(enemy.hp))))
		end
		-- The boss shows how much it is losing, a few times per second.
		view.lostFor += dt
		if enemy.kind == "boss" and view.lost > 0 and view.lostFor > 0.25 then
			local spot = Vector3.new(enemy.x + (math.random() - 0.5) * 8, 7 + math.random() * 3, 5 - enemy.depth)
			self.damageText(spot, "-" .. Format.short(math.ceil(view.lost)))
			view.lost, view.lostFor = 0, 0
		end
	end
end

local function releaseUnseenEnemies(self: any)
	local views = self.enemyViews
	for enemy, view in views do
		if view.seen ~= self.frame then
			views[enemy] = nil
			releaseEnemy(self, view)
		end
	end
end

local function drawBullets(self: any, bullets: { Sim.Bullet })
	local pool = self.bulletPool
	for i, bullet in bullets do
		local part = pool[i] or newBullet(self)
		local cframe = CFrame.new(bullet.x, BULLET_HEIGHT, -bullet.depth)
		if bullet.vx ~= 0 then
			cframe *= CFrame.Angles(0, -math.atan2(bullet.vx, Config.Squad.bulletSpeed), 0)
		end
		push(self, part, cframe)
	end
	for i = #bullets + 1, self.shownBullets do
		push(self, pool[i], Figures.PARKED)
	end
	self.shownBullets = #bullets
end

local function releaseBarrel(self: any, view: BarrelView)
	park(self, view.parts)
	setEnabled(view.hpGui, false)
	setEnabled(view.rewardGui, false)
	table.insert(self.barrelPool, view)
end

local function drawBarrels(self: any, barrels: { Sim.Barrel }, dt: number, last: boolean)
	local frame = self.frame
	local views = self.barrelViews
	for _, barrel in barrels do
		if barrel.hp <= 0 then
			continue
		end
		local view = views[barrel]
		if not view then
			view = table.remove(self.barrelPool) or newBarrel(self.folder)
			views[barrel] = view
			view.hp = barrel.hp
			view.jolt = 0
			setText(view.hpLabel, Format.short(math.ceil(barrel.hp)))
			setText(view.rewardLabel, Sim.rewardText(barrel.reward))
		end
		setEnabled(view.hpGui, barrel.depth < LABEL_DEPTH)
		setEnabled(view.rewardGui, barrel.depth < LABEL_DEPTH)
		view.seen = frame
		view.jolt = math.max(0, view.jolt - dt)
		if view.hp ~= barrel.hp then
			view.hp = barrel.hp
			view.jolt = 0.08
			setText(view.hpLabel, Format.short(math.max(1, math.ceil(barrel.hp))))
		end
		local root = CFrame.new(ROAD.powerLaneX, view.jolt * 4 + sunk(barrel.depth, 9), -barrel.depth)
		for i, part in view.parts do
			push(self, part, root * view.offsets[i])
		end
	end
	if not last then
		return
	end
	for barrel, view in views do
		if view.seen ~= frame then
			views[barrel] = nil
			releaseBarrel(self, view)
		end
	end
end

local function releaseGate(self: any, view: GateView)
	park(self, view.parts)
	for _, gui in view.guis do
		setEnabled(gui, false)
	end
	table.insert(self.gatePool, view)
end

local function drawGates(self: any, gates: { Sim.Gate }, last: boolean)
	local frame = self.frame
	local views = self.gateViews
	for _, gate in gates do
		local view = views[gate]
		if not view then
			view = table.remove(self.gatePool) or newGate(self.folder)
			views[gate] = view
			for side, reward in { gate.left, gate.right } do
				local color = Color3.fromRGB(30, 205, 190)
				if side == 2 then
					local soldiers = reward.kind == "add" or reward.kind == "multiply"
					color = if soldiers then Color3.fromRGB(255, 190, 40) else Color3.fromRGB(165, 85, 245)
				end
				view.parts[side].Color = color
				setText(view.labels[side], Sim.rewardText(reward))
			end
		end
		for _, gui in view.guis do
			setEnabled(gui, gate.depth < LABEL_DEPTH)
		end
		view.seen = frame
		local root = CFrame.new(0, sunk(gate.depth, 9), -gate.depth)
		for i, part in view.parts do
			push(self, part, root * view.offsets[i])
		end
	end
	if not last then
		return
	end
	for gate, view in views do
		if view.seen ~= frame then
			views[gate] = nil
			releaseGate(self, view)
		end
	end
end

local function showText(
	self: any,
	slot: number,
	text: string,
	position: Vector3,
	width: number,
	height: number,
	life: number,
	color: Color3
)
	local item: FloatText = self.texts[slot]
	if item.gui.Size.X.Scale ~= width then
		item.gui.Size = UDim2.fromScale(width, height)
	end
	if item.label.TextColor3 ~= color then
		item.label.TextColor3 = color
	end
	setText(item.label, text)
	item.position = position
	item.age = 0
	item.life = life
	item.active = true
	setEnabled(item.gui, true)
end

-- Large text over the squad. A second one shortly after goes above the first.
local function bigText(self: any, text: string, x: number, color: Color3)
	local first = self.texts[COIN_TEXTS + 1]
	local slot = if first.active and first.age < 0.6 then COIN_TEXTS + 2 else COIN_TEXTS + 1
	local height = if slot == COIN_TEXTS + 1 then 5.5 else 8.5
	showText(self, slot, text, Vector3.new(x, height, -2), 15, 3, 1.3, color)
end

local function puff(self: any, position: Vector3, velocity: Vector3, size: number, color: Color3)
	self.nextPuff = self.nextPuff % #self.puffs + 1
	local item: Puff = self.puffs[self.nextPuff]
	if item.part.Color ~= color then
		item.part.Color = color
	end
	item.position = position
	item.velocity = velocity
	item.size = size
	item.age = 0
	item.life = 0.35
	item.active = true
end

local function burst(self: any, position: Vector3, count: number, size: number, color: Color3)
	for i = 1, count do
		local angle = i / count * 2 * math.pi
		local velocity = Vector3.new(math.cos(angle) * 14, 6 + (i % 3) * 5, math.sin(angle) * 14)
		puff(self, position, velocity, size, color)
	end
end

local function updateEffects(self: any, dt: number)
	for _, item: FloatText in self.texts do
		if not item.active then
			continue
		end
		item.age += dt
		if item.age >= item.life then
			item.active = false
			setEnabled(item.gui, false)
			push(self, item.part, Figures.PARKED)
			continue
		end
		local t = item.age / item.life
		-- Fade in coarse steps so the properties change only a few times.
		local fade = math.floor(math.max(0, t - 0.6) * 12.5) / 5
		if fade ~= item.fade then
			item.fade = fade
			item.label.TextTransparency = fade
			item.stroke.Transparency = fade
		end
		push(self, item.part, CFrame.new(item.position + Vector3.new(0, 3 * (1 - (1 - t) ^ 2), 0)))
	end
	for _, item: Puff in self.puffs do
		if not item.active then
			continue
		end
		item.age += dt
		if item.age >= item.life then
			item.active = false
			push(self, item.part, Figures.PARKED)
			continue
		end
		local t = item.age / item.life
		item.position += item.velocity * dt
		item.velocity *= math.exp(-5 * dt)
		item.part.Size = Vector3.one * (item.size * (0.6 + t))
		item.part.Transparency = t * 0.85
		push(self, item.part, CFrame.new(item.position))
	end
	for _, flash: Flash in self.flashes do
		if flash.left > 0 then
			flash.left -= dt
			if flash.left <= 0 then
				push(self, flash.part, Figures.PARKED)
			end
		end
	end
end

local function new()
	local folder = Instance.new("Folder")
	folder.Name = "Stage"

	-- Fog fades everything into the colour of the sky walls, see buildWorld.
	Lighting.FogStart = 150
	Lighting.FogEnd = 900

	local grade = Instance.new("ColorCorrectionEffect")
	grade.Saturation = 0.18
	grade.Contrast = 0.06
	grade.Parent = Lighting

	Lighting.ClockTime = 14
	Lighting.GeographicLatitude = 20
	Lighting.Brightness = 2.2
	Lighting.Ambient = Color3.fromRGB(120, 120, 135)
	Lighting.OutdoorAmbient = Color3.fromRGB(150, 150, 165)
	Lighting.GlobalShadows = true

	local self = {
		folder = folder,
		biome = 0,
		themed = { ground = {}, road = {}, trim = {}, rock = {}, wall1 = {}, wall2 = {}, wall3 = {}, glass = {},
			roof = {}, grass = {}, leaf = {}, far = {}, sky = {} } :: { [string]: { BasePart } },
		scrollers = {} :: { Scroller },
		scrolled = 0,
		ghosts = { enemies = {}, barrels = {}, gates = {}, arch = nil } :: Ghosts,
		ghostOf = {} :: { [any]: any },

		moveParts = {} :: { BasePart },
		moveCFrames = {} :: { CFrame },
		frame = 0,
		clock = 0,
		live = false, -- true while run objects may be on screen
		inBase = false, -- the camera shows the base instead of the road
		base = BaseView.new(folder),
		focusX = 0,
		shake = 0,

		soldiers = {} :: { Figure },
		slots = {} :: { Vector2 },
		shownSoldiers = 0,
		weapon = 0,

		enemyPools = {} :: { [string]: { EnemyView } },
		enemyViews = {} :: { [Sim.Enemy]: EnemyView },
		bulletPool = {} :: { Part },
		bulletColor = Color3.new(1, 1, 1),
		bulletSize = Vector3.one,
		shownBullets = 0,
		barrelPool = {} :: { BarrelView },
		barrelViews = {} :: { [Sim.Barrel]: BarrelView },
		gatePool = {} :: { GateView },
		gateViews = {} :: { [Sim.Gate]: GateView },

		runnerPool = {} :: { Figure },
		shownRunners = 0,
		arch = nil :: any,
		bombs = {} :: { BombView },
		shownBombs = 0,
		towers = {} :: { TowerView },
		shownTowers = 0,
		bolts = {} :: { Part },
		shownBolts = 0,
		shield = nil :: Part?,
		shieldShown = false,
		shieldX = 0,
		archShown = false,
		onCoins = nil :: ((position: Vector3, count: number) -> ())?, -- the UI lets star coins fly to the counter
		kills = 0,
		damageText = nil :: any,

		texts = {} :: { FloatText },
		nextText = 0,
		puffs = {} :: { Puff },
		nextPuff = 0,
		flashes = {} :: { Flash },
		ring = nil :: Part?,
		ringShown = false,
		ringRadius = 0,
	}

	buildWorld(self)

	for kind in Config.Enemies do
		self.enemyPools[kind] = {}
		for _ = 1, ENEMY_PREWARM[kind] or 1 do
			local figure = Figures.enemy(folder, kind, Config.Enemies[kind].scale)
			table.insert(self.enemyPools[kind], {
				figure = figure,
				kind = kind,
				seen = 0,
				hp = -1,
				lost = 0,
				lostFor = 0,
				jolt = 0,
			})
		end
	end
	for i = 1, Config.Squad.max do
		self.soldiers[i] = Figures.soldier(folder, i == 1)
		self.slots[i] = Vector2.zero
	end
	for _ = 1, 10 do
		local part = Figures.part(folder, Vector3.new(0.7, 0.7, 0.7), Color3.new(1, 1, 1), Enum.Material.Neon)
		part.Shape = Enum.PartType.Ball
		table.insert(self.flashes, { part = part, left = 0 })
	end
	setWeapon(self, 1)
	for _ = 1, 260 do
		newBullet(self)
	end
	for _ = 1, 4 do
		table.insert(self.barrelPool, newBarrel(folder))
	end
	for _ = 1, 2 do
		table.insert(self.gatePool, newGate(folder))
	end
	for i = 1, 50 do
		self.runnerPool[i] = Figures.runner(folder)
	end
	self.arch = newArch(folder)
	self.bombs[1] = newBomb(folder)
	for i = 1, #Config.Towers.spots do
		self.towers[i] = newTower(folder)
	end
	local shield = Figures.part(folder, Vector3.new(7.4, 13, 0.7), Color3.fromRGB(90, 200, 255), Enum.Material.Neon)
	shield.Transparency = 0.2
	self.shield = shield
	self.damageText = function(position: Vector3, text: string)
		self.nextText = self.nextText % COIN_TEXTS + 1
		showText(self, self.nextText, text, position, 10, 3.6, 0.6, Color3.new(1, 1, 1))
	end
	for _ = 1, COIN_TEXTS + 2 do
		table.insert(self.texts, newText(folder))
	end
	for _ = 1, 24 do
		local part = Figures.part(folder, Vector3.one, Color3.new(1, 1, 1))
		part.Shape = Enum.PartType.Ball
		table.insert(self.puffs, {
			part = part,
			position = Vector3.zero,
			velocity = Vector3.zero,
			size = 1,
			age = 0,
			life = 1,
			active = false,
		})
	end
	local ring = Figures.part(folder, Vector3.new(0.12, 4, 4), Color3.fromRGB(255, 220, 60), Enum.Material.Neon)
	ring.Shape = Enum.PartType.Cylinder
	ring.Transparency = 0.35
	self.ring = ring

	folder.Parent = workspace
	return setmetatable(self, Stage)
end

export type Stage = typeof(new())

function Stage.new(): Stage
	local self = new()
	self:setLevel(1)
	return self
end

function Stage.setLevel(self: Stage, levelNumber: number)
	local index = (levelNumber - 1) // Config.LevelsPerBiome % #Config.Biomes + 1
	if index == self.biome then
		return
	end
	self.biome = index
	local biome = Config.Biomes[index]
	local ground, sky, trim = rgb(biome.ground), rgb(biome.sky), rgb(biome.trim)
	local colors: { [string]: Color3 } = {
		ground = ground,
		road = rgb(biome.road),
		trim = trim,
		rock = ground:Lerp(Color3.fromRGB(80, 70, 100), 0.45),
		wall1 = rgb(biome.walls[1]),
		wall2 = rgb(biome.walls[2]),
		wall3 = rgb(biome.walls[3]),
		glass = rgb(biome.glass),
		roof = rgb(biome.roof),
		grass = rgb(biome.grass),
		leaf = rgb(biome.leaf),
		sky = sky,
		far = sky:Lerp(rgb(biome.walls[1]), 0.35),
	}
	for theme, parts in self.themed do
		for _, part in parts do
			part.Color = colors[theme]
		end
	end
	Lighting.FogColor = sky
	Lighting.ColorShift_Top = sky:Lerp(Color3.new(1, 1, 1), 0.7)
end

function Stage.render(self: Stage, sim: Sim.Sim, dt: number)
	self.live = true
	self.frame += 1
	self.clock += dt
	setWeapon(self, sim.loadout.weapon)

	if sim.state == "running" then
		self.scrolled += ROAD.scrollSpeed * dt
		for _, scroller in self.scrollers do
			local length = scroller.length
			local depth = ROAD_NEAR + (scroller.depth - self.scrolled - ROAD_NEAR) % length
			-- All parts move every frame: a building whose walls and windows move in turns flickers.
			local hidden = 0
			if scroller.rise > 0 then
				hidden = scroller.rise * math.clamp((depth - ROAD_NEAR - length + PROPS_RISE) / PROPS_RISE, 0, 1)
			end
			push(self, scroller.part, scroller.offset + Vector3.new(0, -hidden, -depth))
		end
	end

	drawSquad(self, sim.x, 0, sim.soldiers, dt, sim.state == "running")
	local ghosts = updateGhosts(self, sim)
	drawEnemies(self, sim, sim.enemies, dt)
	drawEnemies(self, sim, ghosts.enemies, dt)
	releaseUnseenEnemies(self)
	drawRunners(self, sim.runners)
	drawArch(self, sim.arch or ghosts.arch)
	drawBombs(self, sim.bombs)
	drawTowers(self, sim.towers, dt)
	drawBolts(self, sim.bolts)
	drawShield(self, sim, dt)
	drawBullets(self, sim.bullets)
	drawBarrels(self, sim.barrels, dt, false)
	drawBarrels(self, ghosts.barrels, dt, true)
	drawGates(self, sim.gates, false)
	drawGates(self, ghosts.gates, true)

	local ring = self.ring :: Part
	if sim.rapidLeft > 0 and sim.soldiers > 0 then
		local radius = Sim.squadRadius(sim.soldiers) + 0.6
		if radius ~= self.ringRadius then
			self.ringRadius = radius
			ring.Size = Vector3.new(0.12, radius * 2, radius * 2)
		end
		local pulse = math.sin(self.clock * 10) * 0.04
		push(self, ring, CFrame.new(sim.x, 0.12 + pulse, 0) * CFrame.Angles(0, 0, math.rad(90)))
		self.ringShown = true
	elseif self.ringShown then
		self.ringShown = false
		push(self, ring, Figures.PARKED)
	end
end

function Stage.idle(self: Stage, soldiers: number, weapon: number, dt: number)
	if self.live then
		self:clear()
	end
	if self.inBase then
		self.inBase = false
		self.base:setLabels(false)
		drawRunners(self, {})
	end
	self.clock += dt
	setWeapon(self, weapon)
	local camera = workspace.CurrentCamera
	local wide = camera ~= nil and camera.ViewportSize.X > camera.ViewportSize.Y
	drawSquad(self, 0, if wide then IDLE_DEPTH_WIDE else IDLE_DEPTH, soldiers, dt, false)
end

-- The base between runs, with some of the player's soldiers walking around.
function Stage.showBase(self: Stage, profile: Economy.Profile, dt: number)
	if not self.inBase then
		self:clear()
		self.inBase = true
		self.base:setLabels(true)
	end
	self.clock += dt
	local built = self.base:update(profile, dt)
	if built then
		self.shake = math.max(self.shake, 0.5)
		burst(self, built + Vector3.new(0, 2, 2), 12, 3, Color3.fromRGB(240, 220, 180))
	end
	local walkers = math.min(BaseView.WALKERS, 2 + profile.soldiers)
	for i = 1, walkers do
		local step = self.clock * 7 + i * 1.3
		local bob = CFrame.new(0, math.abs(math.sin(step)) * 0.15, 0)
		place(self, self.runnerPool[i], BaseView.walker(i, self.clock) * bob, math.sin(step) * 0.5)
	end
	self.shownRunners = walkers
end

function Stage.event(self: Stage, event: Sim.Event)
	self.live = true
	local kind = event.kind
	local position = Vector3.new(event.x, 1.8, -event.depth)
	if kind == "shot" then
		local shooters = math.min(event.amount, self.shownSoldiers)
		if shooters < 1 then
			return
		end
		local reach = Figures.muzzle(self.weapon)
		for i = 1, math.min(5, shooters) do
			local flash = self.flashes[i]
			local slot = self.slots[math.random(self.shownSoldiers)]
			flash.left = 0.05
			push(self, flash.part, CFrame.new(Sim.soldierX(event.x, slot.X) + 0.38 * Config.Squad.scale, BULLET_HEIGHT, -slot.Y - reach))
		end
	elseif kind == "kill" then
		local enemy = Config.Enemies[event.text or "grunt"]
		local scale = if enemy then enemy.scale else 1
		local center = Vector3.new(event.x, 1.6 * scale, -event.depth)
		local color = Color3.fromRGB(255, 120, 110)
		if scale > 1.5 then
			burst(self, center, if scale > 3 then 14 else 6, scale, color)
		else
			puff(self, center, Vector3.new(0, 5, 0), 1.7 * scale, color)
		end
		if event.amount <= 0 then
			return -- helpers called by a boss pay nothing
		end
		self.nextText = self.nextText % COIN_TEXTS + 1
		local size = math.min(2.2, scale)
		showText(
			self,
			self.nextText,
			"+" .. Format.short(event.amount),
			center + Vector3.new(0, 1.5 * scale, 0),
			3.6 * size,
			1.4 * size,
			0.6,
			Color3.fromRGB(255, 220, 60)
		)
		if self.onCoins then
			self.onCoins(center, if event.text == "boss" then 14 elseif event.text == "brute" then 5 else 1)
		end
		self.kills += 1
		if table.find(KILL_STEPS, self.kills) then
			bigText(self, self.kills .. " KILLS!", 0, Color3.fromRGB(255, 200, 50))
		end
	elseif kind == "break" then
		burst(self, position, 10, 2.4, Color3.fromRGB(255, 180, 70))
		self.shake = math.max(self.shake, 0.35)
	elseif kind == "reward" then
		bigText(self, event.text or "", event.x * 0.5, Color3.fromRGB(120, 255, 140))
	elseif kind == "stream" then
		bigText(self, "AIM AT x" .. event.amount .. "!", 0, Color3.fromRGB(120, 210, 255))
		self.shake = math.max(self.shake, 0.6)
	elseif kind == "copy" then
		puff(self, position, Vector3.new(0, 7, 0), 1.6, Color3.fromRGB(140, 215, 255))
	elseif kind == "hurt" then
		self.shake = math.max(self.shake, 0.55)
		puff(self, position, Vector3.new(0, 6, 0), 2.6, Color3.fromRGB(255, 40, 40))
	elseif kind == "boss" then
		self.shake = math.max(self.shake, 1.6)
	elseif kind == "tower" then
		self.shake = math.max(self.shake, 0.5)
		burst(self, position, 8, 1.6, Color3.fromRGB(230, 220, 205))
	elseif kind == "bolt" then
		for i = 1, self.shownTowers do
			local spot = Config.Towers.spots[i]
			if spot[1] == event.x and spot[2] == event.depth then
				self.towers[i].kick = 0.6
				self.towers[i].reload = RELOAD_SECONDS
			end
		end
	elseif kind == "boom" then
		self.shake = math.max(self.shake, 0.9)
		burst(self, position, 10, 3, Color3.fromRGB(255, 140, 40))
	elseif kind == "call" then
		self.shake = math.max(self.shake, 0.4)
		burst(self, position + Vector3.new(0, 5, 0), 6, 2, Color3.fromRGB(110, 235, 110))
	elseif kind == "block" and math.random() < 0.25 then
		puff(self, position + Vector3.new(0, 2, 6), Vector3.new(0, 6, 4), 1, Color3.fromRGB(150, 225, 255))
	end
end

-- Confetti over the squad after a win.
function Stage.celebrate(self: Stage)
	self.shake = math.max(self.shake, 1.4)
	for i, color in { Color3.fromRGB(255, 210, 60), Color3.fromRGB(90, 230, 120), Color3.fromRGB(90, 180, 255) } do
		burst(self, Vector3.new(self.focusX + (i - 2) * 6, 6, -6), 5, 1.2, color)
	end
end

function Stage.updateCamera(self: Stage, dt: number)
	updateEffects(self, dt)
	flush(self)

	local camera = workspace.CurrentCamera
	if not camera then
		return
	end
	if camera.CameraType ~= Enum.CameraType.Scriptable then
		camera.CameraType = Enum.CameraType.Scriptable
	end
	if camera.FieldOfView ~= FOV then
		camera.FieldOfView = FOV
	end

	-- Far enough back that the whole road fits across the screen at the squad's depth.
	local viewport = camera.ViewportSize
	local aspect = viewport.X / math.max(1, viewport.Y)
	local tanHorizontal = math.tan(math.rad(FOV) / 2) * math.max(0.05, aspect)
	if self.inBase then
		local angle = if aspect < 1 then BASE_ANGLE_TALL else BASE_ANGLE
		local away = math.clamp(BaseView.HALF_WIDTH / tanHorizontal, 44, 75)
		local eye = BaseView.ORIGIN + Vector3.new(0, away * math.sin(angle), away * math.cos(angle))
		if self.shake > 0.02 then
			self.shake *= math.exp(-9 * dt)
			eye += Vector3.new(math.random() - 0.5, math.random() - 0.5, 0) * self.shake
		end
		camera.CFrame = CFrame.new(eye) * CFrame.Angles(-angle - (if aspect < 1 then BASE_LIFT_TALL else BASE_LIFT), 0, 0)
		return
	end
	local needed = (ROAD.halfWidth + 1.5) / tanHorizontal / math.cos(SQUAD_ANGLE)
	local distance = math.clamp(needed, 27, 60)

	local down = PITCH + SQUAD_ANGLE
	local x = self.focusX * 0.15
	local position = Vector3.new(x, 1.5 + distance * math.sin(down), distance * math.cos(down))
	self.shake *= math.exp(-9 * dt)
	if self.shake > 0.02 then
		position += Vector3.new(math.random() - 0.5, math.random() - 0.5, 0) * self.shake
	end
	camera.CFrame = CFrame.new(position) * CFrame.Angles(-PITCH, 0, 0)
end

function Stage.clear(self: Stage)
	for _, view in self.enemyViews do
		releaseEnemy(self, view)
	end
	table.clear(self.enemyViews)
	drawBullets(self, {})
	drawRunners(self, {})
	drawArch(self, nil)
	drawBombs(self, {})
	drawTowers(self, {}, 0)
	drawBolts(self, {})
	if self.shieldShown then
		self.shieldShown = false
		push(self, self.shield :: Part, Figures.PARKED)
	end
	self.kills = 0
	table.clear(self.ghostOf)
	for _, view in self.barrelViews do
		releaseBarrel(self, view)
	end
	table.clear(self.barrelViews)
	for _, view in self.gateViews do
		releaseGate(self, view)
	end
	table.clear(self.gateViews)
	for _, item in self.texts do
		if item.active then
			item.active = false
			setEnabled(item.gui, false)
			push(self, item.part, Figures.PARKED)
		end
	end
	for _, item in self.puffs do
		if item.active then
			item.active = false
			push(self, item.part, Figures.PARKED)
		end
	end
	for _, flash in self.flashes do
		if flash.left > 0 then
			flash.left = 0
			push(self, flash.part, Figures.PARKED)
		end
	end
	if self.ringShown then
		self.ringShown = false
		push(self, self.ring :: Part, Figures.PARKED)
	end
	self.shake = 0
	self.live = false
	flush(self)
end

return Stage
