--!strict
local Runner = require("./luau_test_runner")
Runner.installShims()

local cache: { [string]: any } = {}
local function makeFolder(dir: string, names: { string })
	local folder: { [string]: any } = {}
	for _, n in ipairs(names) do
		folder[n] = { Name = n, _path = dir .. "/" .. n .. ".luau" }
	end
	function folder:WaitForChild(name: string)
		return folder[name]
	end
	return folder
end

local configFolder = makeFolder("src/ReplicatedStorage/Config", {
	"GameConfig", "RarityConfig", "AreasConfig", "PetsConfig", "MutationsConfig", "LevelConfig", "GuardiansConfig", "MonetizationConfig", "TrailsConfig", "AurasConfig"
})
local sharedFolder = makeFolder("src/ReplicatedStorage/Shared", {
	"SlopeMath", "RollMeterMath", "PetRoll", "Boosts", "GuardianClashMath"
})
local repStorage = {
	Config = configFolder,
	Shared = sharedFolder,
	WaitForChild = function(_, name: string)
		if name == "Config" then return configFolder end
		if name == "Shared" then return sharedFolder end
		return nil
	end,
}
configFolder.Parent = repStorage
sharedFolder.Parent = repStorage

local function customRequire(target: any)
	if typeof(target) == "table" and target._path then
		if cache[target._path] == nil then
			local parent = if string.find(target._path, "/Config/") then configFolder else sharedFolder
			cache[target._path] = Runner.loadLuau(target._path, {
				script = { Name = target.Name, Parent = parent },
				require = customRequire,
			})
		end
		return cache[target._path]
	end
	error("Unexpected require: " .. tostring(target))
end

local env = {
	game = {
		GetService = function(_, name: string)
			if name == "ReplicatedStorage" then return repStorage end
			if name == "HttpService" then
				local n = 0
				return { GenerateGUID = function() n += 1; return "guid-" .. n end }
			end
			return {}
		end,
	},
	require = customRequire,
}

local GuardianService = Runner.loadLuau("src/ServerScriptService/GuardianService.luau", env)
local RollService = Runner.loadLuau("src/ServerScriptService/RollService.luau", env)

local AreasConfig = customRequire(configFolder.AreasConfig)
local GuardiansConfig = customRequire(configFolder.GuardiansConfig)

local profile: any = {
	Level = 40,
	ThrowPower = 200, -- plenty to pass Forest gate
	Money = 0,
	PetInventory = {},
	DiscoveredPets = {},
	BeatenGuardians = {},
	SeenGuardians = {},
	EquippedSurfBuddies = {},
	RecentPets = {},
	Settings = { AutoSell = {} },
	ActiveBoosts = {},
}
local mockPlayerData = {
	GetData = function() return profile end,
	SyncPlayer = function() end,
}
local player: any = { UserId = 42, Name = "Surfer", GetAttribute = function() return nil end }

GuardianService.Init(mockPlayerData)
RollService.Init(mockPlayerData, GuardianService)

-- 1. First roll into Forest gate triggers clash with firstEncounter = true
local forestReq = GuardiansConfig.ByAreaKey.Forest.RequiredPower
local startRes = RollService.StartRoll(player, 1, forestReq * 0.95) -- slightly underpowered -> needs taps!
assert(startRes.ok == true, "StartRoll should succeed")
assert(startRes.clash ~= nil, "Expected clash at Forest gate")
assert(startRes.clash.areaKey == "Forest", "Expected Forest clash")
assert(startRes.clash.firstEncounter == true, "Expected firstEncounter = true")

-- 2. Losing the clash (0 taps) hatches a Forest pet and does not mark Forest beaten
local loseRes = RollService.ResolveClash(player, startRes.rollId, 0)
assert(loseRes.ok == true and loseRes.won == false, "0 taps at 90% power should lose")
assert(profile.BeatenGuardians.Forest ~= true, "Forest should still be unbeaten")
assert(loseRes.pet ~= nil and loseRes.pet.area == "Forest", "Should hatch a Forest pet on loss")

-- 3. Second roll has firstEncounter = false, and clutching with 25 taps wins!
local startRes2 = RollService.StartRoll(player, 1, forestReq * 0.95)
assert(startRes2.ok == true and startRes2.clash ~= nil, "Expected clash on rematch")
assert(startRes2.clash.firstEncounter == false, "Expected firstEncounter = false on rematch")

local winRes = RollService.ResolveClash(player, startRes2.rollId, 25)
assert(winRes.ok == true and winRes.won == true, "25 taps at 90% power should win")
assert(profile.BeatenGuardians.Forest == true, "Forest should now be marked beaten")
assert(winRes.newlyDefeated == true, "First Forest win should return newlyDefeated = true")
assert(winRes.autoEquipped == true, "First Forest win with empty slots should return autoEquipped = true")
assert(typeof(winRes.guardianBuff) == "table" and winRes.guardianBuff.LuckBonus >= 1, "Win should return guardianBuff")
assert(#profile.EquippedSurfBuddies == 1 and profile.EquippedSurfBuddies[1] == "Forest", "Forest buddy should be auto-equipped")

print("ALL GUARDIAN ROLL TESTS PASSED")
