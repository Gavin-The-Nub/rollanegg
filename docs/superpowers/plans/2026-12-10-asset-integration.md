# Asset Integration & Map Upgrade Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Integrate the 3D models, biome props, training stands, shop template, mutation textures, lighting, and audio from `place 120219252362013 Throw Food For Animals.rbxlx` into `RollAnEggDownAMountain.rbxlx` and wire them into server/client gameplay.

**Architecture:** `build_place.py` acts as a self-contained asset extractor + mountain builder that reads the reference `.rbxlx`, remaps referents and `<SharedStrings>`, transforms biome props onto the 19-zone `SlopeMath` mountain flanks, and builds stylized landmarks for zones 15–19. `PetsConfig`, `EggsConfig`, `PlotService`, `RollController`, and `ClientMain` resolve those bundled models by name with clean primitive fallbacks for unit tests.

**Tech Stack:** Python 3 (`xml.etree.ElementTree`), Luau (Roblox Studio + Lune test runner).

## Global Constraints
- `Workspace.StreamingEnabled = false`, `Lighting.FogEnd = 100000.0`, `Atmosphere.Density <= 0.12`.
- Keep exact `Plot_1..5` child contract (`Floor`, `SpawnPoint`, `ClaimPad`/`ClaimPrompt`/`CashSign`, `FencePad`/`FencePrompt`/`OwnerSign`, `Pads/Pad_1..16`).
- All Luau tests under `tests/` must pass under `lune run`.
- Preserve `Id` format (`<AreaKey>_<PetName>`) and `Forest_Snail` compatibility in `PetsConfig.luau`.

---

### Task 1: Align `PetsConfig.luau`, `EggsConfig.luau`, and `PetRoll.luau` with Real Models

**Files:**
- Modify: `src/ReplicatedStorage/Config/PetsConfig.luau`
- Modify: `src/ReplicatedStorage/Config/EggsConfig.luau`
- Modify: `src/ReplicatedStorage/Shared/PetRoll.luau`
- Test: `tests/test_configs.luau`, `tests/test_shared.luau`

- [ ] **Step 1: Add config assertions in `tests/test_configs.luau`** verifying every pet in `PetsConfig.List` has a non-empty `ModelName` and every egg in `EggsConfig.List` has a non-empty `ModelName`, plus `PetRoll.RollForDistance` returns `modelName`.
- [ ] **Step 2: Run Lune tests** (`lune run tests/test_configs.luau`) and confirm the new assertions fail before implementation.
- [ ] **Step 3: Update `PetsConfig.luau`** with the complete 19-zone `AnimalsData` mapping (`{ Name, ModelName }`), preserving `Id = area.Key .. "_" .. modelOrKey`, `Income` curve, and `GetForZoneAndRarity`.
- [ ] **Step 4: Update `EggsConfig.luau`** to add `ModelName` (`BasicEgg`, `SpottedEgg`, `GoldenEgg`, `CrystalEgg`, `ObsidianEgg`, `DivineEgg`) and update `PetRoll.luau` to return `modelName = pet.ModelName`.
- [ ] **Step 5: Run `test_configs.luau` and `test_shared.luau`** and confirm all assertions pass.

### Task 2: Build Asset Extractor & Upgraded Mountain World in `build_place.py`

**Files:**
- Modify: `build_place.py`
- Modify: `tests/verify_place.py`

- [ ] **Step 1: Update `tests/verify_place.py`** to assert:
  - No duplicate `referent`s across the entire `.rbxlx`.
  - Every `<SharedString>` hash referenced in any `<SharedString>` property exists in `<SharedStrings>`.
  - `ReplicatedStorage` contains `Animals` (178 models), `Eggs` (at least the 6 `EggsConfig` models), `PullUpStands`, `PlotTemplates`, `MutationTextures`, and `Music`.
  - Every `ModelName` in `PetsConfig.luau` exists inside `ReplicatedStorage.Animals`, and every `ModelName` in `EggsConfig.luau` exists inside `ReplicatedStorage.Eggs`.
  - `Workspace.MountainZones` zones 1–19 each have `ZoneProps` populated.
- [ ] **Step 2: Implement reference `.rbxlx` extractor in `build_place.py`**:
  - Clone XML subtrees with referent remapping (`remap_clone`) and `<SharedStrings>` harvesting.
  - Extract `Animals`, `Eggs` (4 reference eggs + 6 normalized `EggsConfig` models), `PullUpStands`, `PlotTemplates`, `MutationTextures`, `Music`, and `Lighting` effects.
- [ ] **Step 3: Upgrade Summit Plaza & 19-Zone Mountain Slope in `build_place.py`**:
  - Upgrade `Shop` with `FoodShop` model + `ShopCounter`/`ShopPrompt`.
  - Upgrade `TrainingStations` with `PullUpStands` models (`1`, `10`, `25`) facing `-Z`.
  - Upgrade `Plot_1..5` with reference `Fence` posts/rails along the sides/back (open `-Z` vista) and grass trim.
  - Transform `Workspace.Biomes.<Biome>Props` for zones 1–14 onto the sloped mountain flanks (`|X| >= 54`) using each biome's `FloorSegments` Z/Y bounds mapped to `AreasConfig` visual spans.
  - Generate themed multi-part flank landmarks & props for zones 15–19 (`HarvestFields`..`EclipseKingdom`).
- [ ] **Step 4: Run `python3 build_place.py` and `python3 tests/verify_place.py`** and confirm `PLACE VERIFICATION PASSED`.

### Task 3: Wire 3D Pet Models, Egg Models, Hatch Reveal, and Audio in Runtime Code

**Files:**
- Modify: `src/ServerScriptService/PlotService.luau`
- Modify: `src/StarterPlayer/StarterPlayerScripts/Client/RollController.luau`
- Modify: `src/StarterPlayer/StarterPlayerScripts/Client/ClientMain.client.luau`
- Modify: `src/StarterPlayer/StarterPlayerScripts/Client/HUDController.luau` (optional mute toggle)
- Test: `tests/test_roll_and_plots.luau`, `tests/test_client_compile.luau`

- [ ] **Step 1: Update `PlotService.luau`** so `refreshPlotVisuals` clones `ReplicatedStorage.Animals[modelName]` when available, scales it cleanly (~3.8 studs), anchors & disables collisions, positions it on the pad, applies `MutationTextures` / `Highlight` / color accents for `Gold`, `Diamond`, `Rainbow`, `Void`, and attaches the `BillboardGui` above its bounding box (preserving the `Ball` fallback for tests/missing models).
- [ ] **Step 2: Update `RollController.luau`** so `spawnEggVisual` clones `ReplicatedStorage.Eggs[modelName]` (scaled to ~4.8 studs with `Trail` and `Ball` fallback), plays `ReplicatedStorage.Music.ThrowSequence` on launch, and spawns the 3D hatched animal model spinning at the landing zone during the reveal card.
- [ ] **Step 3: Update `ClientMain.client.luau` & `HUDController.luau`** to loop `ReplicatedStorage.Music.Music` at low volume (`0.25`) with a clean `MUTE`/`SOUND` toggle button.
- [ ] **Step 4: Run all Lune tests & `build_place.py` + `verify_place.py`**, ensuring 100% pass rate.

### Task 4: Studio Verification

- [ ] **Step 1: Reload/reopen `RollAnEggDownAMountain.rbxlx` in Roblox Studio** (or inspect via Studio MCP) and capture screenshots of the Summit Plaza and mountain slope.
- [ ] **Step 2: Run Play mode verification** in Studio, confirm zero console errors, test training, rolling, hatching, and placing a 3D pet on a plot.
