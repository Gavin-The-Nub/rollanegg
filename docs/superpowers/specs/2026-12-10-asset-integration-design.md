# Asset Integration & Map Upgrade Design Specification

**Date:** 2026-12-10  
**Project Root:** `/Users/macbookairm2/codebase/roll-an-egg-down-a-mountain`  
**Source Asset Place:** `place 120219252362013 Throw Food For Animals.rbxlx`  
**Build Output:** `RollAnEggDownAMountain.rbxlx`

---

## 1. Overview
Integrate the 3D assets, models, textures, lighting, and audio from `place 120219252362013 Throw Food For Animals.rbxlx` into **Roll An Egg Down a Mountain** while preserving the vista-first sloped mountain layout, deterministic `SlopeMath` physics/progression, and full offline/Studio testability.

## 2. Asset Extraction Pipeline (`build_place.py`)
- Parse `place 120219252362013 Throw Food For Animals.rbxlx` during build time in `build_place.py`:
  - **Referent & Ref Remapping:** Every extracted `Item` receives a fresh unique `referent` (`RBX...`), and every internal `<Ref>` property (`PrimaryPart`, `Part0`, `Part1`, `Value`, `Adornee`, etc.) is remapped to the new referent IDs (or `"null"` if pointing outside the extracted subtree).
  - **`<SharedStrings>` Preservation:** Collect every `<SharedString>` MD5 hash referenced inside extracted subtrees and copy its `<SharedString name="...">base64...</SharedString>` definition into `<SharedStrings>` at the root of `RollAnEggDownAMountain.rbxlx` so all `UnionOperation`s and `MeshPart`s render intact.
  - **ReplicatedStorage Asset Folders:**
    - `ReplicatedStorage.Animals`: All **178** Part/Weld animal models.
    - `ReplicatedStorage.Eggs`: All 4 reference eggs (`EnchantedEgg`, `RainbowEgg`, `MagmaEgg`, `HalloweenEgg`) plus 6 normalized egg visual models matching `EggsConfig` (`BasicEgg`, `SpottedEgg`, `GoldenEgg`, `CrystalEgg`, `ObsidianEgg`, `DivineEgg`), each normalized around origin and ~4.8 studs tall.
    - `ReplicatedStorage.PullUpStands`: Training stand models (`1`..`58`) extracted for summit training stations and tier previews.
    - `ReplicatedStorage.PlotTemplates`: `FoodShop` and `TrainingSpot` templates.
    - `ReplicatedStorage.MutationTextures`: `Gold`, `Diamond`, `Rainbow`, `Emerald`, `Ruby` textures.
    - `ReplicatedStorage.Music`: `Music`, `ThrowSequence`, `POV`, `RingRushMusic` `Sound` instances.
  - **Lighting Upgrade:** Import `Sky`, `SunRaysEffect`, `BloomEffect`, and `ColorCorrectionEffect` from the reference place, while enforcing `Lighting.FogEnd = 100000.0` and `Atmosphere.Density = 0.08` (`<= 0.12`) so all 19 mountain zones and beacons remain visible from the summit.

## 3. Config Alignment (`PetsConfig.luau` & `EggsConfig.luau`)
- **`PetsConfig.luau`:**
  - Align all 19 zones (`Forest` through `EclipseKingdom`) with the reference `AnimalsData` roster, adding `ModelName` (exact child name in `ReplicatedStorage.Animals`) and clean display `Name` to every pet entry.
  - Preserve `PetsConfig.List`, `PetsConfig.ByArea`, `PetsConfig.Get(id)`, `PetsConfig.GetForZoneAndRarity(areaKey, rarity)`, existing zone `Id` prefixes (`Forest_Snail`, etc.), and the exponential income curve so existing progression and tests remain valid.
  - `PetRoll.RollForDistance` includes `modelName = pet.ModelName` in its returned hatch payload.
- **`EggsConfig.luau`:**
  - Add `ModelName` to each of the 6 egg entries (`BasicEgg`, `SpottedEgg`, `GoldenEgg`, `CrystalEgg`, `ObsidianEgg`, `DivineEgg`) pointing to `ReplicatedStorage.Eggs[ModelName]`.

## 4. Mountain Map & Vista Upgrade (`build_place.py`)
- **Summit Plaza (`Y = 1450`):**
  - **Egg & Gear Shop (West Flank):** Replace the placeholder block with the extracted `FoodShop` pavilion rotated to face the summit center/vista, keeping `ShopCounter` + `ShopPrompt` + `"EGG & GEAR SHOP"` billboard.
  - **Training Stations (East Flank):** Place 3 tiered `PullUpStands` models (`1`, `10`, `25`) facing the `-Z` drop-off, each fitted with `TrainPrompt` and clear station framing.
  - **5 Summit Plots:** Retain exact `Plot_1..5` hierarchy (`Floor`, `SpawnPoint`, `ClaimPad`/`ClaimPrompt`/`CashSign`, `FencePad`/`FencePrompt`/`OwnerSign`, `Pads/Pad_1..16`) while upgrading each plot with the reference `Fence` perimeter posts/rails (leaving the `-Z` front rim open for the mountain vista) and grass border trim.
  - **Launch Ramp (Center Rim):** Upgraded glowing runway + side guide pylons at `(0, 1450.5, -65)` with `RollPrompt` and `"ROLL EGG HERE!"` billboard.
- **19-Zone Mountain Slope (`Workspace.MountainZones`):**
  - Keep `SlopeFloor`, `CliffWest`, `CliffEast`, `RailWest`, `RailEast`, `ZoneBanner`, and `BeaconWest`/`BeaconEast` across all 19 zones along `SlopeMath`.
  - **Zones 1–14 (`Forest` – `ShadowRealm`):** Extract all prop models from `Workspace.Biomes.<Biome>Props` and `ShadowRealmDecor`. Transform every prop's `(X, Y, Z)` from the reference flat biome into the sloped mountain zone (`t = (floorMaxZ - pz) / (floorMaxZ - floorMinZ)` mapped to `[VisualStartZ..VisualEndZ, VisualStartY..VisualEndY]`, pushing any center-track props `|X| < 52` outward onto the canyon flanks `±55..±102`) so trees, rocks, cacti, corals, pines, lava pillars, and ruins frame the slope without obstructing rolling eggs.
  - **Zones 15–19 (`HarvestFields`, `PhantomHarbor`, `NuclearWasteland`, `CursedCarnival`, `EclipseKingdom`):** Build themed multi-part flank landmarks & props along both sides of the slope (harvest lanterns/pumpkins, glowing harbor pylons, neon cooling towers/barrels, carnival arches/pillars, golden eclipse obelisks/rings) matching each zone's biome palette.

## 5. Runtime Visuals & Audio
- **`PlotService.luau`:**
  - When rendering `PetVisual` on an unlocked pad, look up `ReplicatedStorage:FindFirstChild("Animals")` and clone `Animals:FindFirstChild(modelName)` (falling back to the colored `Ball` `Part` when unavailable or in unit-test mocks).
  - Auto-scale the cloned pet model to ~3.5–4.5 studs max dimension, anchor all `BasePart`s with `CanCollide = false`, position it cleanly atop the pad (`pad.CFrame + Vector3.new(0, halfHeight + 0.4, 0)`), apply mutation visuals (`Highlight`, `Color3`, `Material`, and `MutationTextures` decals/textures for `Gold`, `Diamond`, `Rainbow`, `Void`), and mount the floating `BillboardGui` above the model's top.
- **`RollController.luau`:**
  - Clone the 3D egg model from `ReplicatedStorage.Eggs[eggCfg.ModelName]` (with ball fallback), scale to ~4.8 studs, attach speed `Trail`, and tumble/tilt down `SlopeMath` trajectory.
  - On hatch reveal at the landing spot, spawn the hatched animal's 3D model (`ReplicatedStorage.Animals[res.pet.modelName]`) rotating above the landing spot with a rarity glow while displaying the hatch card.
  - Trigger `ThrowSequence` sound from `ReplicatedStorage.Music` on launch.
- **`ClientMain.client.luau`:**
  - Start looping background music (`ReplicatedStorage.Music.Music` at comfortable volume `0.25`) safely when present, with a mute toggle button on the HUD.

## 6. Verification
- Update `tests/verify_place.py` to validate extracted `ReplicatedStorage` asset folders (`Animals` >= 178, `Eggs` >= 6, `PullUpStands`, `MutationTextures`, `Music`), `<SharedStrings>` completeness (every `<SharedString>` hash referenced in XML exists in `<SharedStrings>`), zero duplicate `referent`s, and intact plot/zone/script hierarchy.
- Update/run `tests/test_configs.luau`, `tests/test_shared.luau`, `tests/test_server_core.luau`, `tests/test_roll_and_plots.luau`, and `tests/test_client_compile.luau` via Lune.
- Verify in Roblox Studio (open `RollAnEggDownAMountain.rbxlx`, inspect summit & slope visuals, run Play mode, check zero console errors, test training, rolling, hatching, and placing pets).
