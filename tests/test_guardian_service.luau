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
	"GameConfig", "AreasConfig", "GuardiansConfig"
})
local repStorage = {
	Config = configFolder,
	WaitForChild = function(_, name: string)
		if name == "Config" then return configFolder end
		return nil
	end,
}
configFolder.Parent = repStorage

local function customRequire(target: any)
	if typeof(target) == "table" and target._path then
		if cache[target._path] == nil then
			cache[target._path] = Runner.loadLuau(target._path, {
				script = { Name = target.Name, Parent = configFolder },
				require = customRequire,
			})
		end
		return cache[target._path]
	end
	error("Unexpected require: " .. tostring(target))
end

local GuardianService = Runner.loadLuau("src/ServerScriptService/GuardianService.luau", {
	game = {
		GetService = function(_, name: string)
			if name == "ReplicatedStorage" then return repStorage end
			return {}
		end,
	},
	require = customRequire,
})

local profile = {
	BeatenGuardians = {} :: { [string]: boolean },
	SeenGuardians = {} :: { [string]: boolean },
	EquippedSurfBuddies = {} :: { string },
}
local syncCount = 0
local mockPlayerData = {
	GetData = function() return profile end,
	SyncPlayer = function() syncCount += 1 end,
}
local fakePlayer = { UserId = 123, Name = "Tester" }

GuardianService.Init(mockPlayerData)

-- Cannot equip unbeaten guardian
local badEquip = GuardianService.EquipSurfBuddy(fakePlayer :: any, "Forest")
assert(badEquip.ok == false, "Should reject equipping unbeaten guardian")

-- First defeat marks beaten AND auto-equips into open slot 1
local res1 = GuardianService.MarkBeaten(fakePlayer :: any, "Forest")
assert(res1.newlyDefeated == true, "First Forest defeat should set newlyDefeated = true")
assert(res1.autoEquipped == true, "First Forest defeat should auto-equip into open slot")

-- Repeat defeat of same guardian is not newlyDefeated and does not duplicate
local res1Again = GuardianService.MarkBeaten(fakePlayer :: any, "Forest")
assert(res1Again.newlyDefeated == false, "Repeat Forest defeat should set newlyDefeated = false")
assert(res1Again.autoEquipped == false, "Repeat Forest defeat should not auto-equip again")
assert(#profile.EquippedSurfBuddies == 1, "Should not duplicate equipped buddy")

-- Second guardian auto-equips into slot 2
local res2 = GuardianService.MarkBeaten(fakePlayer :: any, "Savana")
assert(res2.newlyDefeated == true and res2.autoEquipped == true, "Second guardian should auto-equip into slot 2")

-- Third guardian is newlyDefeated but cannot auto-equip because 2/2 slots are full
local res3 = GuardianService.MarkBeaten(fakePlayer :: any, "Desert")
assert(res3.newlyDefeated == true, "Third guardian should be newlyDefeated")
assert(res3.autoEquipped == false, "Third guardian should not auto-equip when slots are full")
assert(#profile.EquippedSurfBuddies == 2, "Equipped count stays capped at 2")

-- Max 2 slots enforced manually too
local eq3 = GuardianService.EquipSurfBuddy(fakePlayer :: any, "Desert")
assert(eq3.ok == false, "Should reject 3rd surf buddy when 2 are equipped")

-- Buffs aggregate
local buffs = GuardianService.GetSurfBuffs(profile)
assert(buffs.SpeedMult > 0 and buffs.ClashMult > 0 and buffs.LuckBonus >= 3, "Expected summed surf buffs")

-- Unequip frees a slot
local un = GuardianService.UnequipSurfBuddy(fakePlayer :: any, "Forest")
assert(un.ok == true, "Unequip should succeed")
local eqDesert = GuardianService.EquipSurfBuddy(fakePlayer :: any, "Desert")
assert(eqDesert.ok == true, "Should equip Desert after unequipping Forest")

print("ALL GUARDIAN SERVICE TESTS PASSED")
