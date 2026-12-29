--!strict
-- Icons for the UI. All of them sit in one picture (art/icons/atlas.png). Until that picture is
-- uploaded and its id is set below, the icons are shown as emoji.

local Icons = {}

Icons.ATLAS = "rbxassetid://80659875588571"

local COLUMNS = 5
local PITCH = 204
local SIZE = Vector2.new(200, 200)

-- In the order they have in the picture.
local ORDER = {
	{ "coin", "💰" },
	{ "gem", "💎" },
	{ "soldiers", "👥" },
	{ "damage", "💥" },
	{ "rate", "⚡" },
	{ "income", "💰" },
	{ "chest", "🎁" },
	{ "calendar", "📅" },
	{ "tower", "🏹" },
	{ "skull", "👹" },
	{ "check", "✅" },
	{ "cross", "X" },
	{ "star", "⭐" },
	{ "trophy", "🏆" },
	{ "lock", "🔒" },
	{ "gun1", "🔫" },
	{ "gun2", "🔫" },
	{ "gun3", "🔫" },
	{ "gun4", "🔫" },
	{ "gun5", "🔫" },
	{ "gun6", "🔫" },
	{ "arrow", "⬆" },
}

type Entry = { offset: Vector2, emoji: string }
local entries: { [string]: Entry } = {}
for index, row in ORDER do
	local column, line = (index - 1) % COLUMNS, (index - 1) // COLUMNS
	entries[row[1]] = { offset = Vector2.new(column * PITCH + 2, line * PITCH + 2), emoji = row[2] }
end

function Icons.set(icon: GuiObject, name: string)
	local entry = entries[name]
	if icon:IsA("ImageLabel") then
		icon.ImageRectOffset = entry.offset
	elseif icon:IsA("TextLabel") then
		icon.Text = entry.emoji
	end
end

function Icons.fade(icon: GuiObject, transparency: number)
	if icon:IsA("ImageLabel") then
		icon.ImageTransparency = transparency
	elseif icon:IsA("TextLabel") then
		icon.TextTransparency = transparency
	end
end

function Icons.new(name: string, position: UDim2, size: UDim2): GuiObject
	local icon: GuiObject
	if Icons.ATLAS ~= "" then
		local image = Instance.new("ImageLabel")
		image.Image = Icons.ATLAS
		image.ImageRectSize = SIZE
		image.ScaleType = Enum.ScaleType.Fit
		icon = image
	else
		local text = Instance.new("TextLabel")
		text.Font = Enum.Font.FredokaOne
		text.TextColor3 = Color3.new(1, 1, 1)
		text.TextScaled = true
		icon = text
	end
	icon.BackgroundTransparency = 1
	icon.Position = position
	icon.Size = size
	Icons.set(icon, name)
	return icon
end

return Icons
