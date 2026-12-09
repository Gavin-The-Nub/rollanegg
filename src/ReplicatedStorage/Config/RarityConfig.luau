--!strict
local RarityConfig = {}

local function seq(a: Color3, b: Color3, c: Color3?): ColorSequence
	if c then
		return ColorSequence.new({
			ColorSequenceKeypoint.new(0, a),
			ColorSequenceKeypoint.new(0.5, b),
			ColorSequenceKeypoint.new(1, c),
		})
	end
	return ColorSequence.new(a, b)
end

RarityConfig.List = {
	{ Name = "Common", Color = Color3.fromRGB(190, 190, 200), Gradient = seq(Color3.fromRGB(215, 215, 222), Color3.fromRGB(150, 150, 160)), Glow = false },
	{ Name = "Uncommon", Color = Color3.fromRGB(110, 230, 90), Gradient = seq(Color3.fromRGB(150, 255, 120), Color3.fromRGB(50, 180, 50)), Glow = false },
	{ Name = "Rare", Color = Color3.fromRGB(80, 160, 255), Gradient = seq(Color3.fromRGB(120, 190, 255), Color3.fromRGB(30, 90, 230)), Glow = false },
	{ Name = "Epic", Color = Color3.fromRGB(190, 90, 255), Gradient = seq(Color3.fromRGB(215, 130, 255), Color3.fromRGB(120, 40, 220)), Glow = false },
	{ Name = "Legendary", Color = Color3.fromRGB(255, 170, 40), Gradient = seq(Color3.fromRGB(255, 210, 90), Color3.fromRGB(255, 120, 0)), Glow = true },
	{ Name = "Mythic", Color = Color3.fromRGB(255, 70, 110), Gradient = seq(Color3.fromRGB(255, 110, 150), Color3.fromRGB(200, 0, 60)), Glow = true },
	{ Name = "Secret", Color = Color3.fromRGB(110, 110, 140), Gradient = seq(Color3.fromRGB(130, 130, 165), Color3.fromRGB(30, 30, 44)), Glow = true },
	{ Name = "Divine", Color = Color3.fromRGB(255, 235, 120), Gradient = seq(Color3.fromRGB(255, 250, 200), Color3.fromRGB(255, 215, 0)), Glow = true },
	{ Name = "Celestial", Color = Color3.fromRGB(140, 230, 255), Gradient = seq(Color3.fromRGB(120, 245, 255), Color3.fromRGB(190, 130, 255), Color3.fromRGB(255, 150, 220)), Glow = true },
	{ Name = "Eternal", Color = Color3.fromRGB(175, 80, 255), Gradient = seq(Color3.fromRGB(255, 235, 255), Color3.fromRGB(190, 70, 255), Color3.fromRGB(60, 0, 150)), Glow = true },
	{ Name = "Cosmic", Color = Color3.fromRGB(70, 110, 255), Gradient = seq(Color3.fromRGB(120, 255, 250), Color3.fromRGB(60, 90, 255), Color3.fromRGB(20, 0, 90)), Glow = true },
	{ Name = "Supreme", Color = Color3.fromRGB(120, 255, 50), Gradient = seq(Color3.fromRGB(235, 255, 130), Color3.fromRGB(90, 255, 40), Color3.fromRGB(14, 96, 0)), Glow = true },
	{ Name = "Sovereign", Color = Color3.fromRGB(246, 190, 58), Gradient = seq(Color3.fromRGB(255, 246, 200), Color3.fromRGB(242, 180, 40), Color3.fromRGB(52, 26, 128)), Glow = true },
}

RarityConfig.ByName = {}
for i, v in ipairs(RarityConfig.List) do
	v.Index = i
	RarityConfig.ByName[v.Name] = v
end

function RarityConfig.Get(name: string)
	return RarityConfig.ByName[name] or RarityConfig.List[1]
end

function RarityConfig.IndexOf(name: string): number
	local entry = RarityConfig.ByName[name]
	return if entry then entry.Index else 1
end

return RarityConfig
