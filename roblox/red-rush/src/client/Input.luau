--!strict
-- Turns touch, mouse, keyboard and gamepad into one number: where on the road the squad should go.

local UserInputService = game:GetService("UserInputService")

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)

local Input = {}

local LIMIT = Config.Road.halfWidth - 1
local KEY_SPEED = 30 -- studs per second
local DRAG_GAIN = 1.35 -- dragging across the screen moves a bit more than the width of the road
local STICK_DEADZONE = 0.2

local target = 0
local dragInput: InputObject? = nil
local lastX = 0
local stick = 0

local function isDown(...: Enum.KeyCode): boolean
	for _, key in { ... } do
		if UserInputService:IsKeyDown(key) then
			return true
		end
	end
	return false
end

local function padDown(key: Enum.KeyCode): boolean
	return UserInputService:IsGamepadButtonDown(Enum.UserInputType.Gamepad1, key)
end

function Input.start()
	UserInputService.InputBegan:Connect(function(input, processed)
		if processed or dragInput then
			return
		end
		if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
			dragInput = input
			lastX = input.Position.X
		end
	end)

	UserInputService.InputChanged:Connect(function(input)
		if input.KeyCode == Enum.KeyCode.Thumbstick1 then
			stick = if math.abs(input.Position.X) > STICK_DEADZONE then input.Position.X else 0
			return
		end
		local drag = dragInput
		if not drag then
			return
		end
		local isMouseDrag = drag.UserInputType == Enum.UserInputType.MouseButton1
			and input.UserInputType == Enum.UserInputType.MouseMovement
		if input == drag or isMouseDrag then
			local camera = workspace.CurrentCamera
			-- In landscape the road only fills the middle, so measure against the shorter side.
			local size = math.min(camera.ViewportSize.X, camera.ViewportSize.Y)
			local moved = (input.Position.X - lastX) / size * Config.Road.halfWidth * 2 * DRAG_GAIN
			lastX = input.Position.X
			target = math.clamp(target + moved, -LIMIT, LIMIT)
		end
	end)

	UserInputService.InputEnded:Connect(function(input)
		if input == dragInput then
			dragInput = nil
		elseif input.KeyCode == Enum.KeyCode.Thumbstick1 then
			stick = 0
		end
	end)
end

function Input.reset(x: number)
	target = x
end

-- Call once per frame. Returns the wanted sideways position.
function Input.update(dt: number): number
	local direction = stick
	if isDown(Enum.KeyCode.A, Enum.KeyCode.Left) or padDown(Enum.KeyCode.DPadLeft) then
		direction -= 1
	end
	if isDown(Enum.KeyCode.D, Enum.KeyCode.Right) or padDown(Enum.KeyCode.DPadRight) then
		direction += 1
	end
	target = math.clamp(target + math.clamp(direction, -1, 1) * KEY_SPEED * dt, -LIMIT, LIMIT)
	return target
end

return Input
