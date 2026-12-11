--!strict
export type CodeEntry = {
	Code: string,
	Active: boolean,
	Cash: number?,
	Boost: { Kind: "Luck" | "Money" | "Xp", Mult: number, DurationSeconds: number }?,
	Label: string,
}

local CodesConfig = {}

CodesConfig.List = {
	{
		Code = "RELEASE",
		Active = true,
		Cash = 500,
		Label = "$500 Cash",
	},
	{
		Code = "LUCK",
		Active = true,
		Boost = { Kind = "Luck", Mult = 2, DurationSeconds = 300 },
		Label = "2x Luck (5m)",
	},
	{
		Code = "SPEEDY",
		Active = true,
		Boost = { Kind = "Xp", Mult = 2, DurationSeconds = 300 },
		Label = "2x XP (5m)",
	},
} :: { CodeEntry }

CodesConfig.ByCode = {} :: { [string]: CodeEntry }
for _, entry in ipairs(CodesConfig.List) do
	CodesConfig.ByCode[string.upper(entry.Code)] = entry
end

function CodesConfig.Get(rawCode: any): CodeEntry?
	if typeof(rawCode) ~= "string" then
		return nil
	end
	local trimmed = string.upper((string.gsub(rawCode, "^%s*(.-)%s*$", "%1")))
	if trimmed == "" then
		return nil
	end
	return CodesConfig.ByCode[trimmed]
end

return CodesConfig
