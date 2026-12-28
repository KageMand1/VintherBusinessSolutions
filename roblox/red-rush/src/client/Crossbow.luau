--!strict
-- The crossbow tower: a stone stand with a big wooden crossbow on top. Used on the road and in the base.

-- stand stays still, bow follows the aim. drawn and bolt show while it is loaded, loose just after a shot.
export type Role = "stand" | "bow" | "drawn" | "bolt" | "loose"
export type Add = (role: Role, size: Vector3, offset: CFrame, color: Color3, material: Enum.Material, round: boolean?) -> ()

local Crossbow = {}

Crossbow.HEIGHT = 4.7 -- the turning point of the bow above the ground

local STONE, DARK_STONE = Color3.fromRGB(176, 170, 162), Color3.fromRGB(128, 122, 120)
local WOOD, DARK_WOOD, LIGHT_WOOD = Color3.fromRGB(134, 84, 48), Color3.fromRGB(88, 54, 34), Color3.fromRGB(186, 134, 84)
local IRON, STEEL = Color3.fromRGB(74, 78, 90), Color3.fromRGB(196, 204, 216)
local BLUE, GOLD = Color3.fromRGB(50, 110, 235), Color3.fromRGB(240, 186, 60)
local ROPE, RED = Color3.fromRGB(240, 230, 206), Color3.fromRGB(214, 60, 54)

local UPRIGHT = CFrame.Angles(0, 0, math.rad(90)) -- cylinders lie along x by default
local FORWARD = CFrame.Angles(0, math.rad(90), 0)
local FRONT = -2.3 -- where the arms sit on the stock
-- The three pieces of one arm: length, angle backwards in degrees, thickness.
local ARM = { { 1.25, 8, 0.46 }, { 1.05, 24, 0.38 }, { 0.85, 44, 0.3 } }

function Crossbow.build(add: Add)
	local wood, planks, metal = Enum.Material.Wood, Enum.Material.WoodPlanks, Enum.Material.Metal
	local rock, smooth = Enum.Material.Cobblestone, Enum.Material.SmoothPlastic
	local function at(x: number, y: number, z: number): CFrame
		return CFrame.new(x, y, z)
	end

	-- Stand: round stone foot, wooden platform with iron rings, and the team's shield towards the player.
	add("stand", Vector3.new(0.7, 3.5, 3.5), at(0, 0.35, 0) * UPRIGHT, DARK_STONE, rock, true)
	add("stand", Vector3.new(2.8, 2.9, 2.9), at(0, 2, 0) * UPRIGHT, STONE, rock, true)
	add("stand", Vector3.new(0.5, 3.7, 3.7), at(0, 3.6, 0) * UPRIGHT, WOOD, planks, true)
	add("stand", Vector3.new(0.18, 3.85, 3.85), at(0, 3.5, 0) * UPRIGHT, IRON, metal, true)
	add("stand", Vector3.new(0.9, 0.9, 0.9), at(0, 4.2, 0) * UPRIGHT, IRON, metal, true)
	add("stand", Vector3.new(1.5, 1.7, 0.2), at(0, 2, 1.45), GOLD, smooth)
	add("stand", Vector3.new(1.2, 1.4, 0.2), at(0, 2, 1.52), BLUE, smooth)

	-- Stock with a groove for the bolt, iron bands and a shoulder piece.
	add("bow", Vector3.new(0.6, 0.55, 5), at(0, 0, -0.1), WOOD, wood)
	add("bow", Vector3.new(0.3, 0.12, 4.4), at(0, 0.32, -0.3), LIGHT_WOOD, wood)
	add("bow", Vector3.new(0.5, 0.95, 1.1), at(0, -0.22, 2.5), DARK_WOOD, wood)
	add("bow", Vector3.new(0.72, 0.66, 0.22), at(0, 0, -1.2), IRON, metal)
	add("bow", Vector3.new(0.72, 0.66, 0.22), at(0, 0, 1), IRON, metal)
	add("bow", Vector3.new(1.05, 0.75, 0.6), at(0, 0.02, FRONT), IRON, metal)

	-- Winch that pulls the string back.
	add("bow", Vector3.new(1.7, 0.3, 0.3), at(0, 0.2, 1.7), IRON, metal, true)
	for _, side in { -1, 1 } do
		add("bow", Vector3.new(0.12, 1.3, 0.2), at(side * 0.88, 0.2, 1.7) * CFrame.Angles(0.5, 0, 0), DARK_WOOD, wood)
		add("bow", Vector3.new(0.12, 0.2, 1.3), at(side * 0.88, 0.2, 1.7) * CFrame.Angles(0.5, 0, 0), DARK_WOOD, wood)
	end

	-- Arms bent backwards, and the string from tip to tip.
	for _, side in { -1, 1 } do
		local x, z = 0.4, FRONT
		for i, piece in ARM do
			local length, angle, thick = piece[1], math.rad(piece[2]), piece[3]
			local dx, dz = math.cos(angle) * length, math.sin(angle) * length
			add(
				"bow",
				Vector3.new(length + 0.12, thick, thick * 0.8),
				at(side * (x + dx / 2), 0.1, z + dz / 2) * CFrame.Angles(0, -side * angle, 0),
				if i == 2 then WOOD else DARK_WOOD,
				wood
			)
			x += dx
			z += dz
		end
		add("bow", Vector3.new(0.3, 0.42, 0.3), at(side * x, 0.1, z), STEEL, metal)
		local function rope(role: Role, back: number)
			local tip, middle = Vector3.new(side * x, 0.3, z), Vector3.new(0, 0.42, back)
			local length = (tip - middle).Magnitude
			add(role, Vector3.new(0.1, 0.1, length), CFrame.lookAt((tip + middle) / 2, tip), ROPE, smooth)
		end
		rope("drawn", 1)
		rope("loose", z)
	end

	-- The bolt: wooden shaft, steel head and red feathers.
	add("bolt", Vector3.new(3.8, 0.2, 0.2), at(0, 0.48, -0.95) * FORWARD, LIGHT_WOOD, wood, true)
	add("bolt", Vector3.new(0.36, 0.14, 0.36), at(0, 0.48, -2.95) * CFrame.Angles(0, math.rad(45), 0), STEEL, metal)
	add("bolt", Vector3.new(0.5, 0.06, 0.8), at(0, 0.48, 0.5), RED, smooth)
	add("bolt", Vector3.new(0.06, 0.5, 0.8), at(0, 0.52, 0.5), RED, smooth)
end

return Crossbow
