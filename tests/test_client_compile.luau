--!strict
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local task = require("@lune/task")

local Runner = require("./luau_test_runner")
Runner.installShims()

local CLIENT_DIR = "src/StarterPlayer/StarterPlayerScripts/Client"
local CLIENT_FILES = {
	"ClientState.luau",
	"HUDController.luau",
	"TrainingController.luau",
	"RollController.luau",
	"PlotController.luau",
	"ShopController.luau",
	"ClientMain.client.luau",
}

-- 1. Verify all 7 client scripts exist, compile cleanly with @lune/luau, and use zero external rbxassetid://
for _, fileName in ipairs(CLIENT_FILES) do
	local path = CLIENT_DIR .. "/" .. fileName
	Runner.assertTrue(fs.isFile(path), "Missing client file: " .. path)
	local src = fs.readFile(path)
	local okCompile, errOrBytecode = pcall(luau.compile, src)
	Runner.assertTrue(okCompile, ("Luau compile failed for %s: %s"):format(path, tostring(errOrBytecode)))
	Runner.assertTrue(string.find(src, "rbxassetid://", 1, true) == nil, "Must not use external rbxassetid:// in " .. path)
end

-- 2. Unit-test ClientState.Update / OnChanged / SelectedEggId auto-selection logic
local ClientState = Runner.loadLuau(CLIENT_DIR .. "/ClientState.luau", {
	task = task,
})

Runner.assertEq(ClientState.SelectedEggId, "BasicEgg", "Default SelectedEggId should be BasicEgg")
Runner.assertEq(ClientState.Data.Money, 0, "Default Money should be 0")
Runner.assertEq(ClientState.Data.Level, 1, "Default Level should be 1")

local receivedData: { any } = {}
ClientState.OnChanged(function(data: any)
	table.insert(receivedData, data)
end)

-- Case A: SelectedEggId still has inventory -> keep SelectedEggId
ClientState.Update({
	Money = 250,
	Level = 2,
	Xp = 10,
	OwnedBar = 1,
	FenceLevel = 0,
	EggInventory = { BasicEgg = 2, SpottedEgg = 1 },
	PetInventory = {},
	PlacedPets = {},
	PendingPlotCash = 0,
})
task.wait()
Runner.assertEq(ClientState.Data.Money, 250, "ClientState.Data updated")
Runner.assertEq(ClientState.SelectedEggId, "BasicEgg", "Keeps SelectedEggId when count > 0")
Runner.assertEq(#receivedData, 1, "OnChanged listener fired on Update")
Runner.assertEq(receivedData[1].Money, 250, "Listener received updated data")

-- Case B: SelectedEggId depleted (0), another egg available -> auto-select available egg
ClientState.Update({
	Money = 500,
	Level = 3,
	Xp = 5,
	OwnedBar = 2,
	FenceLevel = 1,
	EggInventory = { BasicEgg = 0, GoldenEgg = 3 },
	PetInventory = {},
	PlacedPets = {},
	PendingPlotCash = 25,
})
task.wait()
Runner.assertEq(ClientState.SelectedEggId, "GoldenEgg", "Auto-selects an available egg when SelectedEggId hits 0")
Runner.assertEq(#receivedData, 2, "OnChanged listener fired on second Update")

-- Case C: All eggs depleted -> does not crash, retains previous SelectedEggId
ClientState.Update({
	Money = 500,
	Level = 3,
	Xp = 5,
	OwnedBar = 2,
	FenceLevel = 1,
	EggInventory = {},
	PetInventory = {},
	PlacedPets = {},
	PendingPlotCash = 0,
})
task.wait()
Runner.assertEq(ClientState.SelectedEggId, "GoldenEgg", "Retains SelectedEggId when inventory is empty")
Runner.assertEq(#receivedData, 3, "OnChanged listener fired on third Update")

-- Case D: Missing EggInventory field -> handled safely
ClientState.Update({
	Money = 600,
	Level = 3,
})
task.wait()
Runner.assertEq(ClientState.Data.Money, 600, "Handles update without EggInventory field")
Runner.assertEq(#receivedData, 4, "OnChanged listener fired on fourth Update")

-- 3. Test ClientState.SelectEgg
ClientState.SelectEgg("SpottedEgg")
task.wait()
Runner.assertEq(ClientState.SelectedEggId, "SpottedEgg", "SelectEgg updates SelectedEggId")
Runner.assertEq(#receivedData, 5, "SelectEgg fires OnChanged listeners")

-- 4. Test ClientState.OnNotify and ClientState.Notify
local notifications: { { msg: string, color: any } } = {}
ClientState.OnNotify(function(msg: string, color: any)
	table.insert(notifications, { msg = msg, color = color })
end)
local errColor = Color3.fromRGB(255, 95, 95)
ClientState.Notify("Not enough cash!", errColor)
task.wait()
Runner.assertEq(#notifications, 1, "OnNotify listener receives notification")
Runner.assertEq(notifications[1].msg, "Not enough cash!", "Notification message matches")
Runner.assertEq(notifications[1].color, errColor, "Notification color matches")

print("ALL CLIENT COMPILE & STATE TESTS PASSED")
