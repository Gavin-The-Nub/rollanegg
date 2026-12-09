--!strict
local NumberFormat = {}

local SUFFIXES = { "", "K", "M", "B", "T", "Qa", "Qi", "Sx", "Sp", "Oc", "No", "Dc" }

function NumberFormat.Format(n: number): string
	if n ~= n then
		return "0"
	end
	local absVal = math.abs(n)
	if absVal < 1000 then
		return tostring(math.floor(n + 0.5))
	end
	local tier = math.min(#SUFFIXES, math.floor(math.log10(absVal) / 3) + 1)
	local scale = 10 ^ ((tier - 1) * 3)
	local scaled = n / scale
	local rounded = math.floor(scaled * 10 + 0.5) / 10
	if rounded == math.floor(rounded) then
		return ("%d%s"):format(rounded, SUFFIXES[tier])
	end
	return ("%.1f%s"):format(rounded, SUFFIXES[tier])
end

return NumberFormat
