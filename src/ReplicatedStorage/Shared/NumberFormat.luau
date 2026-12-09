--!strict
local NumberFormat = {}

local SUFFIXES = { "", "K", "M", "B", "T", "Qa", "Qi", "Sx", "Sp", "Oc", "No", "Dc" }

function NumberFormat.Format(n: number): string
	if n ~= n then
		return "0"
	end
	local absVal = math.abs(n)
	if absVal == math.huge then
		return if n < 0 then "-INF" else "INF"
	end
	if absVal < 1000 then
		local small = math.floor(n + 0.5)
		if math.abs(small) < 1000 then
			return ("%.0f"):format(small)
		end
		absVal = math.abs(small)
	end
	local tier = math.min(#SUFFIXES, math.floor(math.log10(absVal) / 3) + 1)
	local scale = 10 ^ ((tier - 1) * 3)
	local scaled = n / scale
	local rounded = math.floor(scaled * 10 + 0.5) / 10
	if math.abs(rounded) >= 1000 and tier < #SUFFIXES then
		tier += 1
		rounded /= 1000
	end
	if rounded == math.floor(rounded) then
		return ("%.0f%s"):format(rounded, SUFFIXES[tier])
	end
	return ("%.1f%s"):format(rounded, SUFFIXES[tier])
end

return NumberFormat
