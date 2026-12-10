# On-Plot Training Stands, Plot Upgrades & Stand Upgrades Design Specification

**Date:** 2026-12-10  
**Project Root:** `/Users/macbookairm2/codebase/roll-an-egg-down-a-mountain`  
**Reference Asset Place:** `place 120219252362013 Throw Food For Animals.rbxlx`  
**Build Output:** `RollAnEggDownAMountain.rbxlx`

---

## 1. Overview
Move training and both progression upgrades (Plot Slots and Training Stands) directly onto each player's summit plot (`Plot_1..5`), matching the reference layout and visuals:
- Each plot contains a **Training Area** (white dashed circle, active `PullUpStands` model, yellow stand-upgrade pad, and floating `PriceBillboard`) and a wooden **Plot Upgrade Sign** (`🐾 cur > next` + `▲ $Price`).
- Remove the 3 shared east-flank `Workspace.TrainingStations` models and remove the `Training Bars` and `Plot Slots` tabs from the Shop modal so Shop is dedicated exclusively to Trails.
- **Visibility rule:** Every player in the server sees each occupied plot's active **Training Stand** (`StandModel`) and sees the plot owner **animating pull-ups** while training, while **all upgrade signs, upgrade pads, price billboards, and interaction prompts** are visible and usable **only to that plot's owner**.

---

## 2. World Layout & Asset Extraction (`build_place.py`)

### 2.1 Remove Shared Training Stations
- Remove `Workspace.TrainingStations` generation from `build_place.py`.
- Keep `ReplicatedStorage.PullUpStands` (all 58 models `"1"`..`"58"`) extracted and available to server and client.

### 2.2 Per-Plot Hierarchy (`Workspace.Plots.Plot_1..5`)
For each `Plot_N` centered at `(px, 1450, pz)` (Floor `38 x 1 x 44`, `SpawnPoint` at `(px, 1451, pz - 16)` facing `-Z`):
1. **Remove flat `FencePad` placeholder:** Replace the plain yellow `FencePad` block with the extracted **`PlotUpgradeSign`** model from `Workspace.LocalPlotProps.PlotUpgradeSign` in the reference place.
   - Positioned in the open front-right grass zone of the plot (e.g., `(px + 10.5, 1450, pz - 13.5)`), oriented so `Face` faces `-Z` toward the player/vista.
   - `Face` carries `FencePrompt` (`ActionText = "Upgrade Slots"`, `ObjectText = "Plot Upgrade"`, `MaxActivationDistance = 12`).
   - `Face` carries a `SurfaceGui` named `PlotUpgradeGui` (sized to cover the front face, `AlwaysOnTop = false`, `LightInfluence = 0`) with:
     - Top row: Paw icon (`IconImages.Animals`) + `<curSlots> > <nextSlots>` (or `<curSlots> MAX` at max level).
     - Bottom pill: Green rounded bar (`▲ $<Price>`, or muted gray `MAXED` at max level).
2. **Add `TrainingArea`:** Clone `Workspace.LocalPlotProps.TrainingArea` from the reference place and position it on the open front-left/center grass zone beside `SpawnPoint` (e.g., `TrainingSpot` at `(px - 8.5, 1450.15, pz - 12.5)`):
   - **`TrainingSpot`** (`Transparency = 1`, `CanCollide = false`): Retains its `Visual` folder of 12 white dashed `Line` parts forming a 10-stud ring around the stand, plus `TrainPrompt` (`ActionText = "Train"`, `ObjectText = "Training Stand"`, `MaxActivationDistance = 12`).
   - **`StandModel`** (Model container inside `TrainingArea` centered on `TrainingSpot`): Populated at build time with Stand `"1"` for Studio edit preview, and dynamically replaced at runtime by `PlotService` with `ReplicatedStorage.PullUpStands[tostring(OwnedBar)]` (facing `-Z`).
   - **`UpgradeButton`** (direct child of `TrainingArea`, positioned ~7.5 studs in front of `TrainingSpot` toward `-Z` at `(px - 8.5, 1450.2, pz - 20.0)`):
     - Retains the gray disc base, yellow `Top` cylinder, `PriceAnchor.PriceBillboard` (`Holder` -> `PriceHolder.Price`, `Xp`, `Arrow`), and `UpgradeStandPrompt` (`ActionText = "Upgrade Stand"`, `ObjectText = "Training Stand"`, `MaxActivationDistance = 10`).

---

## 3. Visibility & Multiplayer Training Animation

### 3.1 Owner-Only Upgrade Visibility vs. Public Training Stands
- Every `Plot_N` carries attributes maintained by `PlotService`:
  - `OwnerUserId` (`number`, `0` when unoccupied)
  - `OwnedBar` (`number`, `1` when unoccupied)
  - `FenceLevel` (`number`, `0` when unoccupied)
- **Server-side (`PlotService`):**
  - Renders `StandModel` inside `Plot_N.TrainingArea` using `ReplicatedStorage.PullUpStands[tostring(OwnedBar)]` whenever a plot is assigned or upgraded (so every client replicates and sees the real stand model). When a plot is released (`OwnerUserId == 0`), `StandModel` children are cleared so unoccupied plots appear unclaimed.
  - Updates `PlotUpgradeGui` text/colors on `PlotUpgradeSign.Face` and `PriceBillboard` text/colors on `UpgradeButton.PriceAnchor` from `FenceConfig` and `StandsConfig` using `NumberFormat.Format`.
- **Client-side (`PlotController`):**
  - Watches `Plot_1..5` attribute changes (`OwnerUserId`, `FenceLevel`, `OwnedBar`) and `LocalPlayer:GetAttribute("PlotIndex")`.
  - For every plot where `OwnerUserId ~= LocalPlayer.UserId` (including unoccupied plots):
    - **Hide upgrade elements locally:** Set `LocalTransparencyModifier = 1` on all `BasePart`s inside `PlotUpgradeSign` and `TrainingArea.UpgradeButton`, disable `PlotUpgradeGui` (`Enabled = false`), disable `PriceBillboard` (`Enabled = false`), and disable `FencePrompt`, `UpgradeStandPrompt`, and `TrainPrompt` (`Enabled = false`).
  - For `LocalPlayer`'s own plot (`OwnerUserId == LocalPlayer.UserId`):
    - **Show upgrade elements:** Set `LocalTransparencyModifier = 0` on `PlotUpgradeSign` and `UpgradeButton`, enable `PlotUpgradeGui` and `PriceBillboard`, and enable `FencePrompt`, `UpgradeStandPrompt`, and `TrainPrompt`.
    - Also tint `PriceBillboard.Holder.PriceHolder.Price` green/white when `Money >= nextStand.Price` (or red when unaffordable, gold `"MAX"` when at max stand) and `PlotUpgradeGui` button green vs. red/dim based on affordability.
  - Result: Other players see **only** your fence, pets, `TrainingSpot` circle, and upgraded `StandModel` — never your `PlotUpgradeSign` or `UpgradeButton`/`PriceBillboard` — and you only see your own upgrade signs/buttons.

### 3.2 Multiplayer Pull-Up Replication (`TrainingService` + `TrainingController`)
- Because `Motor6D.Transform` set in a `LocalScript` does not replicate across clients in Roblox, add a lightweight training state attribute on `Player`:
  - Add RemoteEvent `Train_SetState` (in `ReplicatedStorage.Remotes`).
  - Client fires `Train_SetState:FireServer(true)` when entering training on their plot's stand, and `Train_SetState:FireServer(false)` when stopping.
  - `TrainingService.SetTrainingState(player, active)` validates that `active` is a boolean and `player` has an assigned plot, and sets `player:SetAttribute("IsTraining", active)` (cleared to `false` on `ClearPlayer`).
- In `TrainingController`:
  - Drives the local player's full training loop (anchored `HumanoidRootPart`, camera orbit, `STOP` button, `Train_Rep` server calls, `PullUpAnimMath` pose + hand-to-bar lock on their own `Plot_N.TrainingArea.StandModel`).
  - In the `RenderStepped` / `Stepped` loop, checks all other `Players:GetPlayers()` whose `player:GetAttribute("IsTraining") == true` and whose `PlotIndex` resolves to `Plot_M.TrainingArea.StandModel`: applies `PullUpAnimMath.SampleBoneCFrame` to that character's `Motor6D`s (using `os.clock()` synced to `repInterval`) so every other player watches them smoothly doing pull-ups on their stand. Resets `Motor6D.Transform` cleanly when `IsTraining` turns `false`.

---

## 4. Server Services, Remotes & Configs

### 4.1 Remotes (`build_place.py` & `ServerMain.server.luau`)
- Add `RemoteFunction` **`Plot_UpgradeStand`** in `ReplicatedStorage.Remotes`.
- Add `RemoteEvent` **`Train_SetState`** in `ReplicatedStorage.Remotes`.
- Keep `Shop_BuyStand` and `Plot_UpgradeFence` intact for backwards compatibility with existing server tests, and wire `Plot_UpgradeStand`:
  - `ShopService.UpgradeStand(player)` atomically advances `data.OwnedBar` by `+1` (checking `nextIdx = (data.OwnedBar or 1) + 1 <= StandsConfig.Count()` and `data.Money >= nextStand.Price`), returning `{ ok = true, newBar = nextIdx, xpPerRep = nextStand.XpPerRep }`.
  - In `ServerMain.server.luau`, both `Plot_UpgradeStand` and `Shop_BuyStand` call `PlotService.RefreshPlayer(player)` on success so the plot's `StandModel` and `PriceBillboard` update immediately.

### 4.2 `PlotService.luau`
- Add `refreshPlotStandAndSigns(plotModel, data)` called inside `refreshPlotVisuals(player)`:
  - Updates `OwnerUserId`, `OwnedBar`, `FenceLevel` attributes on `plotModel`.
  - Replaces `TrainingArea.StandModel`'s contents with a scaled/anchored clone of `ReplicatedStorage.PullUpStands[tostring(data.OwnedBar or 1)]` aligned onto `TrainingArea.TrainingSpot` facing `-Z`.
  - Updates `PlotUpgradeSign.Face.PlotUpgradeGui` with current/next `FenceConfig` slots & price (or `"MAX"`).
  - Updates `TrainingArea.UpgradeButton.PriceAnchor.PriceBillboard` with next `StandsConfig` price & `+XpPerRep XP / rep` (or `"MAX"`).
- In `PlotService.ReleasePlot(player)`:
  - Resets plot attributes (`OwnerUserId = 0`, `OwnedBar = 1`, `FenceLevel = 0`) and clears `StandModel` children on the released plot.
- Add `PlotService.GetStandBarWorldPosition(plotIndex)` / helper or consistent `StandModel.Bar` structure so `TrainingController` locates the bar cleanly.

### 4.3 `ShopController.luau`
- Remove the `Trails` / `Training Bars` / `Plot Slots` tab buttons and the `Bars` and `Plot` rendering branches.
- Title the modal `"TRAIL SHOP"` (or `"SHOP"` with Trails list filling the panel height cleanly), removing unused `Shop_BuyStand` and `Plot_UpgradeFence` invokes from `ShopController.luau`.

---

## 5. Verification Plan
1. **Place build & static verification:**
   - Run `python3 build_place.py` and `python3 tests/verify_place.py`.
   - Update `tests/verify_place.py` to:
     - Assert `Workspace.TrainingStations` is absent.
     - Assert each `Plot_1..5` contains `PlotUpgradeSign` (with `Face`, `FencePrompt`, `PlotUpgradeGui`), `TrainingArea` (with `TrainingSpot`, `TrainPrompt`, `StandModel`, `UpgradeButton`, `UpgradeStandPrompt`, `PriceAnchor.PriceBillboard`), and update the `BillboardGui` check to permit `PriceBillboard` under `Plots` while still forbidding unexpected billboards elsewhere.
     - Assert `Plot_UpgradeStand` and `Train_SetState` exist in `ReplicatedStorage.Remotes`.
2. **Unit & compile tests (`lune run`):**
   - Update `tests/test_server_core.luau` to cover `ShopService.UpgradeStand` (success, insufficient funds, max stand rejection) and `TrainingService.SetTrainingState`.
   - Update `tests/test_roll_and_plots.luau` to cover `PlotService` stand/sign refresh and `ReleasePlot` cleanup.
   - Run all Lune suites (`test_configs`, `test_shared`, `test_server_core`, `test_roll_and_plots`, `test_client_compile`).
3. **Roblox Studio live verification:**
   - Open `RollAnEggDownAMountain.rbxlx` in Roblox Studio, visually verify summit plaza (no east-flank `TrainingStations`; each plot has `PlotUpgradeSign` + `TrainingArea` + `StandModel`), run Play test to confirm:
     - Only your assigned plot shows `PlotUpgradeSign` and `UpgradeButton`/`PriceBillboard` (other plots hide them).
     - `TrainPrompt` runs pull-ups on your plot's `StandModel`.
     - `FencePrompt` upgrades plot slots and updates the wooden sign.
     - `UpgradeStandPrompt` upgrades your `StandModel` to the next bar model and updates `PriceBillboard`.
     - Shop UI shows Trails only, with zero console errors.
