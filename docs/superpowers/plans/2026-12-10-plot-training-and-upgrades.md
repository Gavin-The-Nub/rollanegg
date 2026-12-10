# On-Plot Training Stands, Plot Upgrades & Stand Upgrades Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Move training and both progression upgrades (Plot Slots and Training Stands) onto each player's summit plot (`Plot_1..5`) using the extracted `PlotUpgradeSign`, `TrainingArea`, and `PullUpStands` assets, while keeping upgrade signs/buttons/prompts visible only to the plot owner and replicating training stands and pull-up animations to all players.

**Architecture:** `build_place.py` removes `Workspace.TrainingStations`, embeds `PlotUpgradeSign` (with `PlotUpgradeGui` + `FencePrompt`) and `TrainingArea` (with `TrainingSpot` + `TrainPrompt`, `StandModel`, and `UpgradeButton` + `PriceBillboard` + `UpgradeStandPrompt`) onto every `Plot_1..5`, and adds `Plot_UpgradeStand` (`RemoteFunction`) and `Train_SetState` (`RemoteEvent`). `ShopService` and `TrainingService` handle stand upgrades and `IsTraining` state replication; `PlotService` owns updating each plot's `StandModel`, attributes, and signs; `PlotController`, `TrainingController`, and `ShopController` handle owner-only sign/button visibility, local+remote pull-up animation, and Trails-only Shop UI.

**Tech Stack:** Python 3 (`xml.etree.ElementTree`), Luau (Roblox Studio + Lune test runner).

## Global Constraints
- Remove `Workspace.TrainingStations` completely.
- Shop modal must show **Trails only** (`Training Bars` and `Plot Slots` tabs removed).
- Every player sees each occupied plot's `StandModel` (`ReplicatedStorage.PullUpStands[OwnedBar]`) and sees the plot owner animating pull-ups while training (`IsTraining == true`).
- Only the plot owner sees `PlotUpgradeSign`, `UpgradeButton`, `PriceBillboard`, and interaction prompts (`FencePrompt`, `UpgradeStandPrompt`, `TrainPrompt`); other players and unoccupied plots hide them locally.
- All Luau tests under `tests/` and `python3 tests/verify_place.py` must pass after every code change.

---

### Task 1: Server Upgrade & Training State Logic (`ShopService`, `TrainingService`, `ServerMain`)

**Files:**
- Modify: `src/ServerScriptService/ShopService.luau:134-177`
- Modify: `src/ServerScriptService/TrainingService.luau:1-71`
- Modify: `src/ServerScriptService/ServerMain.server.luau:104-168,218-224`
- Test: `tests/test_server_core.luau`

**Interfaces:**
- Produces in `ShopService`:
  - `ShopService.UpgradeStand(player: Player): { ok: boolean, error: string?, newBar: number?, xpPerRep: number? }`
- Produces in `TrainingService`:
  - `TrainingService.SetTrainingState(player: Player, active: any): { ok: boolean, error: string?, isTraining: boolean? }`
- Consumes: `StandsConfig.Get(index)`, `StandsConfig.Count()`, `PlayerDataService.GetData(player)`, `PlayerDataService.SyncPlayer(player)`, `PlotService.RefreshPlayer(player)`

- [ ] **Step 1: Add failing unit tests for `ShopService.UpgradeStand` and `TrainingService.SetTrainingState` in `tests/test_server_core.luau`**

Append before the final `print` line in `tests/test_server_core.luau`:

```lua
-- UpgradeStand tests (fakePlayer currently owns bar 2 with Money = 0 after earlier tests; restore Money first)
local prevMoney = data.Money
data.Money = 1999
local failUpgrade = ShopService.UpgradeStand(fakePlayer)
Runner.assertEq(failUpgrade.ok, false, "UpgradeStand rejects insufficient money for Gold Bar (2000)")
Runner.assertEq(data.OwnedBar, 2, "OwnedBar stays 2 on failed UpgradeStand")

data.Money = 2000
local okUpgrade = ShopService.UpgradeStand(fakePlayer)
Runner.assertEq(okUpgrade.ok, true, "UpgradeStand advances OwnedBar 2 -> 3")
Runner.assertEq(okUpgrade.newBar, 3, "UpgradeStand returns newBar = 3")
Runner.assertEq(okUpgrade.xpPerRep, 4, "UpgradeStand returns Gold Bar xpPerRep = 4")
Runner.assertEq(data.OwnedBar, 3, "OwnedBar incremented to 3")
Runner.assertEq(data.Money, 0, "Money deducted for Gold Bar")

-- Max stand rejection
local StandsCfg = req(configFolder.StandsConfig)
data.OwnedBar = StandsCfg.Count()
data.Money = 1e60
local maxUpgrade = ShopService.UpgradeStand(fakePlayer)
Runner.assertEq(maxUpgrade.ok, false, "UpgradeStand rejects when already at max stand")
data.Money = prevMoney

-- TrainingService.SetTrainingState tests
local attrState: { [string]: any } = {}
local trainPlr: any = {
	UserId = 101,
	Name = "Tester",
	SetAttribute = function(_, k: string, v: any)
		attrState[k] = v
	end,
}
Runner.assertEq(TrainingService.SetTrainingState(trainPlr, "bad").ok, false, "SetTrainingState rejects non-boolean")
local onRes = TrainingService.SetTrainingState(trainPlr, true)
Runner.assertEq(onRes.ok, true, "SetTrainingState(true) succeeds")
Runner.assertEq(attrState.IsTraining, true, "Sets IsTraining attribute true")
TrainingService.ClearPlayer(trainPlr)
Runner.assertEq(attrState.IsTraining, false, "ClearPlayer resets IsTraining attribute false")
```

- [ ] **Step 2: Run Lune test to verify it fails**

Run: `lune run tests/test_server_core.luau`
Expected: FAIL because `ShopService.UpgradeStand` and `TrainingService.SetTrainingState` are nil.

- [ ] **Step 3: Implement `ShopService.UpgradeStand` and `TrainingService.SetTrainingState`**

In `src/ServerScriptService/ShopService.luau`, add `ShopService.UpgradeStand` right after `ShopService.BuyStand`:

```lua
function ShopService.UpgradeStand(player: Player)
	local data, err = getLoadedProfile(player)
	if not data then
		return { ok = false, error = err }
	end
	local nextIndex = (data.OwnedBar or 1) + 1
	local stand = StandsConfig.Get(nextIndex)
	if not stand then
		return { ok = false, error = "Training stand already max level" }
	end
	if data.Money < stand.Price then
		return { ok = false, error = "Not enough money" }
	end
	data.Money -= stand.Price
	data.OwnedBar = nextIndex
	playerData.SyncPlayer(player)
	return { ok = true, newBar = nextIndex, xpPerRep = stand.XpPerRep }
end
```

In `src/ServerScriptService/TrainingService.luau`, add `SetTrainingState` and update `ClearPlayer`:

```lua
function TrainingService.ClearPlayer(player: Player)
	if player then
		lastTrainTime[player.UserId] = nil
		if typeof((player :: any).SetAttribute) == "function" then
			player:SetAttribute("IsTraining", false)
		end
	end
end

function TrainingService.SetTrainingState(player: Player, active: any)
	if not player then
		return { ok = false, error = "Invalid player" }
	end
	if typeof(active) ~= "boolean" then
		return { ok = false, error = "Invalid training state" }
	end
	if not playerData or not playerData.GetData(player) then
		return { ok = false, error = "Profile not loaded" }
	end
	if typeof((player :: any).SetAttribute) == "function" then
		player:SetAttribute("IsTraining", active)
	end
	return { ok = true, isTraining = active }
end
```

In `src/ServerScriptService/ServerMain.server.luau`:
- Update `Shop_BuyStand` to refresh plot visuals on success.
- Bind `Plot_UpgradeStand` to `ShopService.UpgradeStand` + `PlotService.RefreshPlayer`.
- Connect `Train_SetState` (`RemoteEvent`) to `TrainingService.SetTrainingState`:

```lua
bindRF("Shop_BuyStand", function(player, standIdx)
	local res = ShopService.BuyStand(player, standIdx)
	if res.ok then
		PlotService.RefreshPlayer(player)
	end
	return res
end)

bindRF("Plot_UpgradeStand", function(player)
	local res = ShopService.UpgradeStand(player)
	if res.ok then
		PlotService.RefreshPlayer(player)
	end
	return res
end)

local trainSetStateEvent = Remotes:WaitForChild("Train_SetState") :: RemoteEvent
trainSetStateEvent.OnServerEvent:Connect(function(player: Player, active: any)
	if not player or not player:IsDescendantOf(game) then
		return
	end
	if typeof(active) ~= "boolean" then
		return
	end
	if active and not PlotService.GetPlotIndex(player) then
		return
	end
	TrainingService.SetTrainingState(player, active)
end)
```

- [ ] **Step 4: Run Lune tests to verify Task 1 passes**

Run: `lune run tests/test_server_core.luau`
Expected: PASS (`ALL SERVER CORE TESTS PASSED`).

- [ ] **Step 5: Commit Task 1**

```bash
git add src/ServerScriptService/ShopService.luau src/ServerScriptService/TrainingService.luau src/ServerScriptService/ServerMain.server.luau tests/test_server_core.luau
git commit -m "feat: add ShopService.UpgradeStand and TrainingService.SetTrainingState"
```

---

### Task 2: Server Plot Stand Rendering & Sign/Billboard Updates (`PlotService`)

**Files:**
- Modify: `src/ServerScriptService/PlotService.luau:1-245`
- Test: `tests/test_roll_and_plots.luau`

**Interfaces:**
- Consumes: `StandsConfig.Get(index)`, `FenceConfig.Get(level)`, `FenceConfig.SlotsFor(level)`, `NumberFormat.Format(n)`, `IconImages.Animals`, `ReplicatedStorage.PullUpStands`
- Produces:
  - `PlotService.RefreshPlayer(player)` updates:
    - `Plot_N` attributes: `OwnerUserId`, `OwnedBar`, `FenceLevel`
    - `Plot_N.TrainingArea.StandModel` children (cloned from `PullUpStands[tostring(OwnedBar)]`, scaled ~1.2x, anchored, positioned on `TrainingSpot`)
    - `Plot_N.PlotUpgradeSign.Face.PlotUpgradeGui` (`SlotsLabel` / `PriceLabel` / `UpgradeBtn`)
    - `Plot_N.TrainingArea.UpgradeButton.PriceAnchor.PriceBillboard` (`Price`, `Xp`)
  - `PlotService.ReleasePlot(player)` clears `StandModel` children and resets `OwnerUserId = 0`, `OwnedBar = 1`, `FenceLevel = 0`.

- [ ] **Step 1: Add failing unit tests for plot stand/sign sync & cleanup in `tests/test_roll_and_plots.luau`**

First update `tests/test_roll_and_plots.luau` config/shared mocks to include `"StandsConfig"` and `"IconImages"` (already has `"StandsConfig"` and `"NumberFormat"` — add `"IconImages"` to `configFolder`), add a mock `Workspace.Plots.Plot_1` with `Pads`, `PlotUpgradeSign.Face.PlotUpgradeGui`, and `TrainingArea` (`TrainingSpot`, `StandModel`, `UpgradeButton.PriceAnchor.PriceBillboard`), plus a mock `ReplicatedStorage.PullUpStands["1"]` and `["2"]`. Assert:
- `PlotService.AssignPlot(plr)` sets `Plot_1` attributes (`OwnerUserId = plr.UserId`, `OwnedBar = 1`, `FenceLevel = 0`), clones stand `"1"` into `StandModel`, updates `PlotUpgradeGui` (`8 > 10`, `$5K`), and updates `PriceBillboard` (`$50`, `+2 XP / rep`).
- Updating `data.OwnedBar = 2` and `data.FenceLevel = 1` + `PlotService.RefreshPlayer(plr)` swaps `StandModel` to stand `"2"`, updates `PlotUpgradeGui` (`10 > 12`, `$250K`), and updates `PriceBillboard` (`$2K`, `+4 XP / rep`).
- `PlotService.ReleasePlot(plr)` clears `StandModel` children and resets `OwnerUserId = 0`.

```lua
-- Add inside tests/test_roll_and_plots.luau (extending mock Workspace + PullUpStands)
local function makeMockLabel(name: string)
	return { Name = name, Text = "", TextColor3 = nil, BackgroundColor3 = nil, FindFirstChild = function() return nil end, FindFirstChildOfClass = function() return nil end }
end
local function makeMockPlot(idx: number)
	local attrs: { [string]: any } = {}
	local standModelChildren: { any } = {}
	local standModel: any = {
		Name = "StandModel",
		GetChildren = function() return standModelChildren end,
		FindFirstChild = function(_, n: string)
			for _, c in ipairs(standModelChildren) do if c.Name == n then return c end end
			return nil
		end,
	}
	local curSlotsLbl = makeMockLabel("CurSlots")
	local nextSlotsLbl = makeMockLabel("NextSlots")
	local signPriceLbl = makeMockLabel("PriceText")
	local signBtn = { Name = "ActionBox", BackgroundColor3 = nil, FindFirstChild = function(_, n) if n == "PriceText" then return signPriceLbl end return nil end }
	local plotGui: any = {
		Name = "PlotUpgradeGui",
		Enabled = true,
		FindFirstChild = function(_, n)
			if n == "CurSlots" then return curSlotsLbl end
			if n == "NextSlots" then return nextSlotsLbl end
			if n == "ActionBox" then return signBtn end
			return nil
		end,
	}
	local face: any = { Name = "Face", FindFirstChild = function(_, n) if n == "PlotUpgradeGui" then return plotGui end return nil end }
	local signModel: any = { Name = "PlotUpgradeSign", FindFirstChild = function(_, n) if n == "Face" then return face end return nil end }

	local bbPrice = makeMockLabel("Price")
	local bbXp = makeMockLabel("Xp")
	local priceHolder = { Name = "PriceHolder", FindFirstChild = function(_, n) if n == "Price" then return bbPrice end return nil end }
	local holder = { Name = "Holder", FindFirstChild = function(_, n) if n == "PriceHolder" then return priceHolder elseif n == "Xp" then return bbXp end return nil end }
	local priceBb: any = { Name = "PriceBillboard", FindFirstChild = function(_, n) if n == "Holder" then return holder end return nil end }
	local priceAnchor: any = { Name = "PriceAnchor", FindFirstChild = function(_, n) if n == "PriceBillboard" then return priceBb end return nil end }
	local upgBtn: any = { Name = "UpgradeButton", FindFirstChild = function(_, n) if n == "PriceAnchor" then return priceAnchor end return nil end }
	local tSpot: any = { Name = "TrainingSpot", Position = Vector3.new(0, 1450.15, 0), Size = Vector3.new(0.25, 10, 10) }
	local trainArea: any = {
		Name = "TrainingArea",
		FindFirstChild = function(_, n)
			if n == "TrainingSpot" then return tSpot end
			if n == "StandModel" then return standModel end
			if n == "UpgradeButton" then return upgBtn end
			return nil
		end,
	}
	local padsFolder: any = { Name = "Pads", GetChildren = function() return {} end }
	local plot: any = {
		Name = "Plot_" .. tostring(idx),
		_attrs = attrs,
		_curSlotsLbl = curSlotsLbl,
		_nextSlotsLbl = nextSlotsLbl,
		_signPriceLbl = signPriceLbl,
		_bbPrice = bbPrice,
		_bbXp = bbXp,
		_standModelChildren = standModelChildren,
		SetAttribute = function(_, k: string, v: any) attrs[k] = v end,
		GetAttribute = function(_, k: string) return attrs[k] end,
		FindFirstChild = function(_, n: string)
			if n == "Pads" then return padsFolder end
			if n == "PlotUpgradeSign" then return signModel end
			if n == "TrainingArea" then return trainArea end
			return nil
		end,
	}
	return plot
end
```

And wire `PullUpStands` clones in `tests/test_roll_and_plots.luau` so `Clone()` returns a mock model with `Name`, `Parent`, `GetDescendants()`, `GetBoundingBox()`, `GetScale()`, `ScaleTo()`, `GetPivot()`, `PivotTo()`, `Destroy()`.

- [ ] **Step 2: Run Lune test to verify it fails**

Run: `lune run tests/test_roll_and_plots.luau`
Expected: FAIL because `PlotService` does not yet set `OwnerUserId` / clone `PullUpStands` / update `PlotUpgradeGui` or `PriceBillboard`.

- [ ] **Step 3: Implement stand rendering and sign/billboard updates in `src/ServerScriptService/PlotService.luau`**

Update `src/ServerScriptService/PlotService.luau`:
- Require `StandsConfig` and `NumberFormat`.
- Add helper `setPlotAttributes(plotModel: Instance, ownerUserId: number, ownedBar: number, fenceLevel: number)` that calls `(plotModel :: any):SetAttribute(...)` safely when available.
- Add `refreshStandModel(plotModel: Instance, ownedBar: number?)`:
  - Finds `TrainingArea` -> `StandModel` and `TrainingSpot`.
  - Destroys existing children of `StandModel`.
  - If `ownedBar` is nil or `<= 0`, returns immediately (leaves unoccupied plot clean).
  - Looks up `ReplicatedStorage:FindFirstChild("PullUpStands")` -> `FindFirstChild(tostring(ownedBar))`.
  - Clones template, strips any `ProximityPrompt`/`Script`, anchors all `BasePart`s with `CanCollide = true` (or `CanCollide = false` on `Bar` parts so avatar snaps cleanly without fighting), scales by `1.2` if `GetScale`/`ScaleTo` exist, and aligns bottom-center onto `TrainingSpot.Position + Vector3.new(0, 0.15, 0)` facing `-Z` (keeping template's orientation). Parents the clone under `StandModel`.
- Add `refreshUpgradeDisplays(plotModel: Instance, data: any)`:
  - Updates `PlotUpgradeSign.Face.PlotUpgradeGui`:
    - `curSlots = FenceConfig.SlotsFor(data.FenceLevel or 0)`
    - `nextUpgrade = FenceConfig.Get((data.FenceLevel or 0) + 1)`
    - Sets `CurSlots.Text = tostring(curSlots)`, `NextSlots.Text = if nextUpgrade then tostring(nextUpgrade.Slots) else "MAX"`, `PriceText.Text = if nextUpgrade then ("▲ $" .. NumberFormat.Format(nextUpgrade.Price)) else "MAXED"`, and toggles `NextSlots`/`Arrow` visibility (`Visible = nextUpgrade ~= nil`).
  - Updates `TrainingArea.UpgradeButton.PriceAnchor.PriceBillboard.Holder`:
    - `nextStand = StandsConfig.Get((data.OwnedBar or 1) + 1)`
    - Sets `PriceHolder.Price.Text = if nextStand then ("$" .. NumberFormat.Format(nextStand.Price)) else "MAX"`
    - Sets `Xp.Text = if nextStand then ("+" .. NumberFormat.Format(nextStand.XpPerRep) .. " XP / rep") else "MAX STAND"`
- Call `setPlotAttributes`, `refreshStandModel`, and `refreshUpgradeDisplays` inside `refreshPlotVisuals(player)`.
- Update `PlotService.ReleasePlot(player)` to call `setPlotAttributes(plotModel, 0, 1, 0)` and `refreshStandModel(plotModel, nil)` so released plots revert to clean empty stands.

- [ ] **Step 4: Run Lune tests to verify Task 2 passes**

Run: `lune run tests/test_roll_and_plots.luau`
Expected: PASS (`ALL ROLL & PLOT TESTS PASSED`).

- [ ] **Step 5: Commit Task 2**

```bash
git add src/ServerScriptService/PlotService.luau tests/test_roll_and_plots.luau
git commit -m "feat: render per-plot training stands and upgrade signs in PlotService"
```

---

### Task 3: World Layout & Remotes (`build_place.py` and `tests/verify_place.py`)

**Files:**
- Modify: `build_place.py:866-945,1035-1047`
- Modify: `tests/verify_place.py:120-169,235-250`

**Interfaces:**
- Produces in `RollAnEggDownAMountain.rbxlx`:
  - `ReplicatedStorage.Remotes.Plot_UpgradeStand` (`RemoteFunction`)
  - `ReplicatedStorage.Remotes.Train_SetState` (`RemoteEvent`)
  - `Workspace.TrainingStations` removed
  - Each `Workspace.Plots.Plot_1..5` contains:
    - `PlotUpgradeSign` (extracted from `LocalPlotProps.PlotUpgradeSign`) at `(px + 10.5, 1450.0, pz - 14.0)` with `Face` containing `FencePrompt` (`ActionText = "Upgrade Slots"`, `ObjectText = "Plot Upgrade"`, `MaxActivationDistance = 12`) and `PlotUpgradeGui` (`SurfaceGui` on `Enum.NormalId.Front` with `CurSlots`, `ArrowLabel`, `NextSlots`, `PawIcon` using `rbxassetid://115461476503374`, and `ActionBox` -> `PriceText`).
    - `TrainingArea` (constructed cleanly from `LocalPlotProps.TrainingArea` parts) centered around `TrainingSpot` at `(px - 8.5, 1450.15, pz - 12.5)`:
      - `TrainingSpot` (retains `Visual` 12 white dashed `Line` parts, `TrainPrompt`)
      - `StandModel` (`Model` holding cloned Stand `"1"` preview centered on `TrainingSpot`)
      - `UpgradeButton` (direct child of `TrainingArea` at `(px - 8.5, 1450.2, pz - 20.0)` with `Top`, `UpgradeStandPrompt`, and `PriceAnchor.PriceBillboard`)

- [ ] **Step 1: Update `tests/verify_place.py` with the new place structure assertions**

Edit `tests/verify_place.py`:
- Under `Plots` loop (`for i in range(1, 6)`):
  - Assert `find_child(plot, "PlotUpgradeSign") is not None`
  - Assert `find_descendant(plot, "FencePrompt") is not None`
  - Assert `find_descendant(plot, "PlotUpgradeGui") is not None`
  - Assert `find_child(plot, "TrainingArea") is not None`
  - Assert `find_descendant(plot, "TrainingSpot") is not None`
  - Assert `find_descendant(plot, "TrainPrompt") is not None`
  - Assert `find_descendant(plot, "StandModel") is not None`
  - Assert `find_descendant(plot, "UpgradeButton") is not None`
  - Assert `find_descendant(plot, "UpgradeStandPrompt") is not None`
  - Assert `find_descendant(plot, "PriceBillboard") is not None`
- Replace the `no_bb_name in ("LaunchRamp", "TrainingStations", "Plots", "MountainZones")` and `TrainingStations` block:
  - Assert `find_child(ws, "TrainingStations") is None` (`"TrainingStations should be removed"`).
  - Check `no_bb_name in ("LaunchRamp", "MountainZones")` has no `BillboardGui`.
  - Check any `BillboardGui` under `Plots` has `Name == "PriceBillboard"`.
- Under Remotes verification:
  - Add `"Train_SetState"` to the `RemoteEvent` loop.
  - Add `"Plot_UpgradeStand"` to the `RemoteFunction` loop.

- [ ] **Step 2: Run `python3 tests/verify_place.py` to confirm it fails on the old `.rbxlx`**

Run: `python3 tests/verify_place.py`
Expected: FAIL (`Plot_1.PlotUpgradeSign missing` / `TrainingStations should be removed`).

- [ ] **Step 3: Implement `build_place.py` plot training area, upgrade sign, and remotes**

In `build_place.py`:
1. Add helper `make_plot_upgrade_gui() -> ET.Element` building the `SurfaceGui` named `PlotUpgradeGui` (`Face = token 5` i.e. `Front`, `SizingMode = token 1` PixelsPerStud or fixed `CanvasSize = Vector2(360, 165)` with `LightInfluence = 0`, `AlwaysOnTop = false`):
   - Background transparent `Frame` containing:
     - Top row (`Y = 0..0.52`):
       - `ImageLabel` `PawIcon` (`Image = "rbxassetid://115461476503374"`, `Size = (0.22, 0, 0.9, 0)`, `Position = (0.04, 0, 0.05, 0)`, `ScaleType = Fit`, `BackgroundTransparency = 1`)
       - `TextLabel` `CurSlots` (`Text = "8"`, bold white with dark `UIStroke`, `Position = (0.28, 0, 0.05, 0)`, `Size = (0.22, 0, 0.9, 0)`)
       - `TextLabel` `ArrowLabel` (`Text = ">"`, bright orange/gold with dark `UIStroke`, `Position = (0.50, 0, 0.05, 0)`, `Size = (0.14, 0, 0.9, 0)`)
       - `TextLabel` `NextSlots` (`Text = "10"`, bright yellow-orange with dark `UIStroke`, `Position = (0.64, 0, 0.05, 0)`, `Size = (0.30, 0, 0.9, 0)`)
     - Bottom button (`ActionBox`, green rounded `Frame` at `Y = 0.56..0.94`, `X = 0.08..0.92`, `BackgroundColor3 = (65, 215, 75)`, `UICorner`, `UIStroke`):
       - `TextLabel` `PriceText` (`Text = "▲ $5K"`, white bold with dark `UIStroke`, `Size = (1, 0, 1, 0)`).
2. Remove lines 866–894 (`TrainingStations` model creation).
3. In the `Plots` loop (lines 896–943):
   - Remove the plain yellow `FencePad` part.
   - Clone `PlotUpgradeSign` from `LocalPlotProps` (`find_child(ref.ws, "LocalPlotProps")` -> `PlotUpgradeSign`), translate its bounding bottom-center from `(sign_cx, sign_min_y, sign_cz)` to `(px + 10.5, py, pz - 14.0)` with `force_anchored=True`, replace any existing `ProximityPrompt` on `Face` with `make_prompt("FencePrompt", "Upgrade Slots", "Plot Upgrade", 12.0)` inside `Face`, and append `make_plot_upgrade_gui()` to `Face`.
   - Clone `TrainingArea` from `LocalPlotProps` -> `TrainingArea`:
     - Extract `TrainingSpot` (including its `Visual` folder of 12 white dashed `Line` parts) and `UpgradeButton` (with `Top` + `PriceAnchor` + `PriceBillboard`).
     - Detach `UpgradeButton` from inside `TrainingSpot` and place it as a direct child of `TrainingArea` so `TrainingSpot` and `UpgradeButton` are clean siblings!
     - Translate `TrainingSpot` (and its `Visual` lines) to `(px - 8.5, py + 0.15, pz - 12.5)` with `force_anchored=True, force_can_collide=False`, and append `make_prompt("TrainPrompt", "Train", "Training Stand", 12.0)` to `TrainingSpot`.
     - Translate `UpgradeButton` (and `Top`, `PriceAnchor`) to `(px - 8.5, py + 0.2, pz - 20.0)` with `force_anchored=True`, replace its `ProximityPrompt` with `make_prompt("UpgradeStandPrompt", "Upgrade Stand", "Training Stand", 10.0)`, and initialize `PriceBillboard` texts (`Price` = `"$50"`, `Xp` = `"+2 XP / rep"`).
     - Add `StandModel` (`Model` named `StandModel`) inside `TrainingArea` containing a cloned Stand `"1"` from `PullUpStands` aligned onto `(px - 8.5, py + 0.3, pz - 12.5)` (`scale_xyz=(1.2, 1.2, 1.2)`, `force_anchored=True`).
4. In `Remotes` section (lines 1035–1047):
   - Add `"Train_SetState"` to the `RemoteEvent` tuple.
   - Add `"Plot_UpgradeStand"` to the `RemoteFunction` tuple.

- [ ] **Step 4: Run `python3 build_place.py` and `python3 tests/verify_place.py`**

Run: `python3 build_place.py && python3 tests/verify_place.py`
Expected: `PLACE VERIFICATION PASSED`.

- [ ] **Step 5: Commit Task 3**

```bash
git add build_place.py tests/verify_place.py RollAnEggDownAMountain.rbxlx
git commit -m "feat: add per-plot TrainingArea and PlotUpgradeSign, remove TrainingStations"
```

---

### Task 4: Client Controllers (`PlotController`, `TrainingController`, `ShopController`) & Compile Tests

**Files:**
- Modify: `src/StarterPlayer/StarterPlayerScripts/Client/PlotController.luau:1-279`
- Modify: `src/StarterPlayer/StarterPlayerScripts/Client/TrainingController.luau:1-331`
- Modify: `src/StarterPlayer/StarterPlayerScripts/Client/ShopController.luau:1-320`
- Test: `tests/test_client_compile.luau`

**Interfaces:**
- `PlotController.Init(rootGui)`:
  - Binds `FencePrompt` -> `Plot_UpgradeFence` and `UpgradeStandPrompt` -> `Plot_UpgradeStand` (owner-only).
  - Applies local visibility on every `Plot_1..5`: hides `PlotUpgradeSign` and `TrainingArea.UpgradeButton` (`LocalTransparencyModifier = 1` on `BasePart`s, `Enabled = false` on `PlotUpgradeGui`, `PriceBillboard`, `FencePrompt`, `UpgradeStandPrompt`, `TrainPrompt`) whenever `OwnerUserId ~= LocalPlayer.UserId`; shows & enables them on `LocalPlayer`'s own plot and tints affordability colors from `ClientState.Data.Money`.
- `TrainingController.Init(rootGui)`:
  - Binds `TrainPrompt` inside `Workspace.Plots.Plot_*.TrainingArea.TrainingSpot` (owner-only).
  - Fires `Train_SetState:FireServer(true)` on training start and `false` on stop.
  - Animates `LocalPlayer` (camera + STOP button + `Train_Rep` + `PullUpAnimMath`) AND animates any other player in `Players:GetPlayers()` whose `GetAttribute("IsTraining") == true` on their plot's `StandModel`.
- `ShopController.Init(rootGui)`:
  - Trails-only Shop modal (no `Training Bars` or `Plot Slots` tabs).

- [ ] **Step 1: Update `PlotController.luau`**

In `src/StarterPlayer/StarterPlayerScripts/Client/PlotController.luau`:
- Require `StandsConfig` alongside `FenceConfig`.
- Grab `PlotUpgradeStand = Remotes:WaitForChild("Plot_UpgradeStand") :: RemoteFunction`.
- Add `syncPlotVisibilityAndColors()`:
  - Iterates `Workspace.Plots:GetChildren()`:
    - Determines `isOwner = localPlayer ~= nil and plotModel:GetAttribute("OwnerUserId") == localPlayer.UserId` (falling back to `isOwnPlot(plotModel)` if `OwnerUserId` hasn't replicated yet).
    - For `PlotUpgradeSign` inside `plotModel`: sets `LocalTransparencyModifier = if isOwner then 0 else 1` on all `BasePart` descendants, sets `PlotUpgradeGui.Enabled = isOwner`, and sets `FencePrompt.Enabled = isOwner`.
    - For `TrainingArea` inside `plotModel`:
      - Sets `TrainPrompt.Enabled = isOwner`.
      - On `UpgradeButton`: sets `LocalTransparencyModifier = if isOwner then 0 else 1` on `UpgradeButton` and its `BasePart` descendants (`Top`, `PriceAnchor` stays `Transparency = 1`), sets `PriceBillboard.Enabled = isOwner`, and sets `UpgradeStandPrompt.Enabled = isOwner`.
      - When `isOwner`, tints `PlotUpgradeGui.ActionBox` green (`Color3.fromRGB(65, 215, 75)`) if affordable vs. red (`Color3.fromRGB(220, 75, 75)`) if unaffordable vs. gray if maxed; tints `PriceBillboard.Holder.PriceHolder.Price` white/green if affordable vs. red (`Color3.fromRGB(255, 95, 95)`) if unaffordable vs. gold if maxed.
- Listen to `ClientState.OnChanged`, `localPlayer:GetAttributeChangedSignal("PlotIndex")`, and each `plotModel:GetAttributeChangedSignal("OwnerUserId" / "FenceLevel" / "OwnedBar")` to re-run `syncPlotVisibilityAndColors()`.
- Connect `UpgradeStandPrompt.Triggered` (when `isOwnPlot(plotModel)`) to `PlotUpgradeStand:InvokeServer()` and notify on error/success (`"Upgraded Stand to <Name>!"`).

- [ ] **Step 2: Update `TrainingController.luau`**

In `src/StarterPlayer/StarterPlayerScripts/Client/TrainingController.luau`:
- Grab `TrainSetState = Remotes:WaitForChild("Train_SetState") :: RemoteEvent`.
- Update `getStationBarPosition(trainingArea: Instance?, promptParent: Instance)`:
  - Checks `trainingArea:FindFirstChild("StandModel")` (searching recursively for `Bar` -> `Main` or average of `Bar` `BasePart`s, falling back to `promptParent.Position + Vector3.new(0, 9.9, 0)`).
- Extract reusable `applyCharacterPullUpPose(char: Model, barPos: Vector3, elapsed: number, repInterval: number, snapHands: boolean)`:
  - Handles both R15 and R6 `Motor6D` transforms using `PullUpAnimMath` and optionally snaps `HumanoidRootPart` (only for `LocalPlayer`, or visually shifts `LowerTorso`/checks hand lock cleanly without fighting server replication on remote characters).
- On `startTrainingSession`:
  - Fire `TrainSetState:FireServer(true)` at start and `TrainSetState:FireServer(false)` in cleanup.
- Replace the `TrainingStations` scan at bottom of `TrainingController.Init` with:
  - Scan `Workspace:WaitForChild("Plots", 10)` -> `Plot_*` -> `TrainingArea` -> `TrainingSpot` -> `TrainPrompt`.
  - On `Triggered`, verify `plotModel:GetAttribute("OwnerUserId") == localPlayer.UserId` (or `localPlayer:GetAttribute("PlotIndex")`) before calling `startTrainingSession(prompt, trainingArea)`.
- Add a lightweight `RunService.RenderStepped` observer for other players:
  - For each `otherPlayer` in `Players:GetPlayers()` (`otherPlayer ~= localPlayer`):
    - Track whether `otherPlayer:GetAttribute("IsTraining") == true`.
    - When `true`, look up their `plotIdx = otherPlayer:GetAttribute("PlotIndex")` (or matching `Plot_*` with `OwnerUserId == otherPlayer.UserId`), get `barPos`, position/pose their character's `Motor6D`s with `PullUpAnimMath` (`os.clock() - startClock`), and clear `Motor6D.Transform = CFrame.new()` when `IsTraining` becomes `false`.

- [ ] **Step 3: Streamline `ShopController.luau` to Trails only**

In `src/StarterPlayer/StarterPlayerScripts/Client/ShopController.luau`:
- Remove `StandsConfig`, `FenceConfig`, `Shop_BuyStand`, `Plot_UpgradeFence` references.
- Remove `tabTrails`, `tabBars`, `tabPlot`, `activeTab`, and the `"Bars"` / `"Plot"` branches.
- Set `UIStyle.ModalPanel(rootGui, "ShopModal", 520, 420, "TRAIL SHOP")`, expand `scroll.Size = UDim2.new(1, -28, 1, -76)` and `scroll.Position = UDim2.fromOffset(14, 64)`, and render only `TrailsConfig.List`.
- Keep the returned toggle function accepting optional `(_forceTab: string?)` so `HUDController`'s signature `(string?) -> ()` stays 100% compatible without changes.

- [ ] **Step 4: Add static source checks in `tests/test_client_compile.luau` & run all Lune tests**

In `tests/test_client_compile.luau`, add assertions verifying:
- `TrainingController.luau` references `Plots` and `Train_SetState` and does NOT reference `TrainingStations`.
- `ShopController.luau` does NOT reference `Training Bars` or `Plot Slots`.
- `PlotController.luau` references `Plot_UpgradeStand` and `LocalTransparencyModifier`.

Run all tests and rebuild `.rbxlx`:
```bash
python3 build_place.py
python3 tests/verify_place.py
lune run tests/test_configs.luau
lune run tests/test_shared.luau
lune run tests/test_server_core.luau
lune run tests/test_roll_and_plots.luau
lune run tests/test_client_compile.luau
```
Expected: All scripts compile cleanly, `verify_place.py` outputs `PLACE VERIFICATION PASSED`, and all 5 Lune suites pass!

- [ ] **Step 5: Commit Task 4**

```bash
git add src/StarterPlayer/StarterPlayerScripts/Client/PlotController.luau src/StarterPlayer/StarterPlayerScripts/Client/TrainingController.luau src/StarterPlayer/StarterPlayerScripts/Client/ShopController.luau tests/test_client_compile.luau build_place.py RollAnEggDownAMountain.rbxlx
git commit -m "feat: wire on-plot training, owner-only upgrade visibility, and multiplayer pull-ups"
```

---

### Task 5: End-to-End Verification in Roblox Studio

- [ ] **Step 1: Rebuild and verify final `.rbxlx`**

Run:
```bash
python3 build_place.py && python3 tests/verify_place.py
lune run tests/test_configs.luau && lune run tests/test_shared.luau && lune run tests/test_server_core.luau && lune run tests/test_roll_and_plots.luau && lune run tests/test_client_compile.luau
```

- [ ] **Step 2: Visual & Play Mode verification in Roblox Studio**

Open `RollAnEggDownAMountain.rbxlx` in Roblox Studio via MCP (`open_place` / `start_stop_play` / `screen_capture` / `get_console_output`):
1. Confirm Summit Plaza shows the 5 plots with `PlotUpgradeSign` (`🐾 8 > 10` + `▲ $5K`) and `TrainingArea` (white dashed circle + `StandModel` + yellow `UpgradeButton` + `PriceBillboard`), and no `TrainingStations` on the east flank.
2. Start Play mode and confirm:
   - Zero script/console errors.
   - Only `LocalPlayer`'s assigned plot shows `PlotUpgradeSign`, `UpgradeButton`, `PriceBillboard`, and prompts (the other 4 plots show no upgrade signs or buttons).
   - Triggering `TrainPrompt` runs the pull-up animation on the plot's stand and earns XP (`+1 XP/rep`, `+2 XP/rep`, etc.).
   - Triggering `FencePrompt` upgrades plot slots (`8 -> 10`) and updates `PlotUpgradeSign` live.
   - Triggering `UpgradeStandPrompt` upgrades `OwnedBar` (`1 -> 2`), swaps `StandModel` visually, and updates `PriceBillboard`.
   - Opening Shop shows **Trails** only.
