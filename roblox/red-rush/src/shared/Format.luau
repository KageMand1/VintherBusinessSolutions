--!strict
local Format = {}

local SUFFIXES = { "", "K", "M", "B", "T", "Qa", "Qi" }

-- 1234 -> "1.2K"
function Format.short(value: number): string
	local index = 1
	while value >= 1000 and index < #SUFFIXES do
		value /= 1000
		index += 1
	end
	if index == 1 then
		return tostring(math.floor(value))
	elseif value < 100 then
		return string.format("%.1f%s", math.floor(value * 10) / 10, SUFFIXES[index])
	end
	return string.format("%d%s", math.floor(value), SUFFIXES[index])
end

-- 125 -> "2:05"
function Format.clock(seconds: number): string
	local whole = math.max(0, math.ceil(seconds))
	return string.format("%d:%02d", whole // 60, whole % 60)
end

return Format
