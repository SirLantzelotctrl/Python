--!strict
local Util = {}

local SUFFIXES = { "", "K", "M", "B", "T", "Qd", "Qn" }

function Util.FormatNumber(n: number): string
	n = math.floor(n + 0.5)
	if math.abs(n) < 1000 then
		return tostring(n)
	end
	local i = 1
	local v = n
	while math.abs(v) >= 1000 and i < #SUFFIXES do
		v /= 1000
		i += 1
	end
	local text = if math.abs(v) >= 100 then string.format("%.0f", v) elseif math.abs(v) >= 10 then string.format("%.1f", v) else string.format("%.2f", v)
	text = text:gsub("%.?0+$", "")
	return text .. SUFFIXES[i]
end

function Util.FormatTime(seconds: number): string
	seconds = math.max(0, math.floor(seconds))
	return string.format("%d:%02d", seconds // 60, seconds % 60)
end

function Util.WeightedPick(weights: { number }, rng: Random): number
	local total = 0
	for _, w in weights do
		total += w
	end
	local roll = rng:NextNumber() * total
	for i, w in weights do
		roll -= w
		if roll < 0 and w > 0 then
			return i
		end
	end
	for i = #weights, 1, -1 do
		if weights[i] > 0 then
			return i
		end
	end
	return 1
end

return Util
