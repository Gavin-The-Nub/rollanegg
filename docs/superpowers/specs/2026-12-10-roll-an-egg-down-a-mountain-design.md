# Roll An Egg Down a Mountain — Design Specification

**Date:** 2026-12-10  
**Project Root:** `/Users/macbookairm2/.gemini/antigravity/scratch/roll-an-egg-down-a-mountain`  
**Build Output:** `RollAnEggDownAMountain.rbxlx` (standalone Roblox Studio XML place file)

---

## 1. Overview & Player Experience
**Roll An Egg Down a Mountain** is a progression-based Roblox game where players stand atop a towering mountain summit, train their Push Power, purchase eggs, and roll them straight down a steep multi-biome mountain slope. The deeper down the mountain an egg reaches before hatching, the rarer the pet it hatches—and players place those pets on their summit plots to generate passive income.

From the Summit Plaza, every player plot, the Shop, and all Training Stations face the open drop-off so players have an unobstructed vista straight down the mountain slope all the way to the glowing Mythic, Secret, Divine, and higher-tier zones far below.

---

## 2. Mountain World & Vista Layout

### 2.1 Summit Plaza (Top of the Mountain)
- **Elevation & Orientation:** Summit plateau centered around `(0, 1450, 0)` facing `-Z` down the mountain slope (`0` to `-Z`). The front rim along `-Z` has only low safety curbs or open vista framing—no tall walls or buildings blocking the drop-off view.
- **Launch Ramp (Center Rim):** Positioned at `(0, 1450, -65)` pointing straight down `-Z` onto the start of the slope. Includes a glowing Launch Pad, distance guide markers, and a `ProximityPrompt` / interactive trigger.
- **5 Player Plots (Summit Arc):** Arranged along the summit rim in two wings flanking the Launch Ramp (e.g., 3 on the west rim, 2 on the east rim, angled slightly inward toward `-Z`) so every plot faces the drop-off. Each plot contains:
  - 8 base pet display pads (expandable up to 14 via Fence/Plot Upgrades)
  - Income Collector / Claim Pad showing accumulated cash
  - Plot Owner Sign + Fence Upgrade Sign
- **Egg & Gear Shop (West Summit Flank):** Open-air pavilion angled toward the slope edge with interactive NPC/counter prompts for Eggs, Training Bars, and Plot Upgrades.
- **Training Stations (East Summit Flank & Rim):** 3–4 training bench/bar stations positioned along the overlook edge so players face the mountain vista while pumping reps for Push Power XP.

### 2.2 19-Zone Mountain Slope
All 19 zones from the reference `AreasConfig` run sequentially down the mountain from `-Z` downward:
1. `Forest` (`Common`–`Epic`)
2. `Savanna` (`Common`–`Epic`)
3. `Desert` (`Common`–`Epic`)
4. `Jungle` (`Uncommon`–`Legendary`)
5. `Ocean` (`Uncommon`–`Legendary`)
6. `Mountains` (`Uncommon`–`Mythic`)
7. `Taiga` (`Rare`–`Mythic`)
8. `Winter` (`Rare`–`Secret`)
9. `PrehistoricForest` (`Epic`–`Secret`)
10. `DeepWaters` (`Epic`–`Divine`)
11. `Hell` (`Legendary`–`Divine`)
12. `AncientRuins` (`Legendary`–`Celestial`)
13. `MythicalParadise` (`Mythic`–`Celestial`)
14. `ShadowRealm` (`Mythic`–`Eternal`)
15. `HarvestFields` (`Secret`–`Eternal`)
16. `PhantomHarbor` (`Secret`–`Cosmic`)
17. `NuclearWasteland` (`Divine`–`Supreme`)
18. `CursedCarnival` (`Celestial`–`Supreme`)
19. `EclipseKingdom` (`Eternal`–`Sovereign`)

### 2.3 Vista-Scaled Slope Geometry & Visibility
- **Logical vs. Visual Scale:** Logical progression preserves the `AreasConfig` distance scale (`SegmentLength = 24`, `TotalDistance ≈ 11,424` logical units) so `LevelConfig` Push Power and XP pacing match the proven economy curve. Visually, `SlopeMath` compresses the mountain run to `~3,200` studs horizontally (`-Z`) with a `~1,400`-stud vertical drop (`~23.6°` slope angle, steeper in late zones) so the bottom zones sit near `(0, 50, -3200)`.
- **Canyon Side Cliffs:** Sloped rock walls border both sides of the track (`±110` studs wide) to frame the chute and keep rolling visuals cleanly contained.
- **Glowing Deep Zones:** Zones from `Mountains`/`Hell` downward feature neon edge rails, biome-colored glowing arches with zone billboards (`Emoji + Name`), and tall vertical translucent `Neon` light beacons (`200–500` studs tall, scaling up with rarity) so players at the summit immediately see the glowing Mythic/Divine/Celestial/Eclipse zones far below.
- **Rendering Settings:** `Workspace.StreamingEnabled = false` and `Lighting` `Atmosphere.Density` kept light (`<= 0.12`) with high `FogEnd` (`100000`) so distant glowing beacons render crisply from the summit.

---

## 3. Core Systems & Module Architecture

### 3.1 Directory Layout (Source + Builder)
- `src/ReplicatedStorage/Config/` — pure Luau data modules
- `src/ReplicatedStorage/Shared/` — deterministic math, RNG, and formatting modules
- `src/ServerScriptService/` — authoritative server services + `ServerMain.server.luau`
- `src/StarterPlayer/StarterPlayerScripts/Client/` — client controllers + `ClientMain.client.luau`
- `build_place.py` — generates the 3D mountain world, summit plaza, plots, shop, training stations, remotes, and embeds all `.luau` modules into `RollAnEggDownAMountain.rbxlx`.
- `tests/` — Luau/Python verification checks for math, config consistency, and XML validity.

### 3.2 `ReplicatedStorage/Config` Modules
- `GameConfig.luau`: `MaxPlayers = 5`, `PlotCount = 5`, `AutoSaveInterval = 60`, `StartingMoney = 100`, `StartingEggs = { BasicEgg = 1 }`, `WalkSpeed = 24`, `BasePetSlots = 8`.
- `RarityConfig.luau`: 13 rarities (`Common` through `Sovereign`) with display colors and gradient palettes.
- `AreasConfig.luau`: All 19 zones with `Key`, `Name`, `Emoji`, `Segments`, `Color`, `RarityPattern`, `StartDistance`, `Length`, plus visual slope anchor spans (`VisualStartZ`, `VisualEndZ`, `VisualStartY`, `VisualEndY`).
- `EggsConfig.luau`: 6 purchasable Egg tiers (`Basic Egg`, `Spotted Egg`, `Golden Egg`, `Crystal Egg`, `Obsidian Egg`, `Divine Egg`) with `Price`, `PowerMultiplier`, `LuckBonus`, `Color`, and `AccentColor`.
- `PetsConfig.luau`: Per-zone pet roster mapped to each area & rarity with `Name`, `Area`, `Rarity`, `Income` (coins/sec), and `Weight`, plus helper `GetPetsForZoneAndRarity(areaKey, rarity)`.
- `MutationsConfig.luau`: Mutation modifiers (`None` `1x`, `Gold` `1.5x` at `13%`, `Diamond` `2.5x` at `5%`, `Rainbow` `5x` at `1.5%`, `Void` `10x` at `0.3%`) with colors and particle hints.
- `LevelConfig.luau`: `PowerPerLevel = 5`, `BaseThrowPower`, `BaseXp = 32.5`, `XpPerArea = 4`, `PaceXp` curve, `ThrowPowerForLevel(level)`, `XpRequiredForLevel(level)`.
- `StandsConfig.luau`: Training bar tiers (`Wooden Bar` `1 XP/rep`, `Steel Bar` `2`, `Gold Bar` `4`, `Emerald Bar` `8`, `Diamond Bar` `16`, `Mythic Bar` `32`, `Divine Bar` `64`) with prices.
- `FenceConfig.luau`: Plot slot upgrades (`10`, `12`, `14` slots) with prices.

### 3.3 `ReplicatedStorage/Shared` Modules
- `SlopeMath.luau`:
  - `LogicalToWorld(logicalDistance, lateralOffset)`: piecewise-linearly maps logical distance `[0, TotalDistance]` through each zone's visual slope span into 3D world `(X, Y, Z)` plus surface pitch angle.
  - `GetZoneAtDistance(logicalDistance)`: returns the exact `AreasConfig` zone for any logical distance.
  - `ComputeTargetDistance(pushPower, eggMultiplier, meterNormalized)`: deterministic distance calculation with slight controlled bounce variance (`±3%`) clamped to `[AreasConfig.StartGap, AreasConfig.TotalDistance]`.
  - `SampleTrajectory(targetDistance, numSteps)`: generates smooth tumbling/bouncing waypoints from the Summit Launch Ramp to the final landing spot.
- `RollMeterMath.luau`: oscillating power meter `[0, 1]` mapping timing accuracy to `[0.65, 1.25]` launch multiplier.
- `PetRoll.luau`: selects a pet and mutation given the landed `Area`, `RarityPattern`, and `Egg.LuckBonus` using weighted RNG.
- `NumberFormat.luau`: compact suffixes (`K`, `M`, `B`, `T`, `Qa`, `Qi`, `Sx`, `Sp`).

### 3.4 Network Contract (`ReplicatedStorage/Remotes`)
- `Data_Sync` (`RemoteEvent`): server → client full or delta state sync (`Money`, `Level`, `Xp`, `OwnedBar`, `EggInventory`, `PetInventory`, `PlacedPets`, `PlotIndex`, `MaxSlots`).
- `Notify` (`RemoteEvent`): server → client toast banner (`message`, `color`).
- `Train_Rep` (`RemoteFunction`): client → server request for one training rep; returns `{ ok, xpGained, leveledUp, newLevel, newXp }`.
- `Roll_Start` (`RemoteFunction`): client → server `(eggId, meterNormalized)`; validates egg & cooldown, computes target distance + hatched pet + trajectory, returns `{ ok, rollId, eggId, targetDistance, duration, zoneKey, pet, trajectory }`.
- `Roll_Finish` (`RemoteFunction`): client → server `(rollId)`; finalizes pending hatch into `PetInventory` (auto-finalized server-side after `duration + 3s` if client fails to call).
- `Shop_BuyEgg` (`RemoteFunction`): `(eggId, quantity)`
- `Shop_BuyStand` (`RemoteFunction`): `(standIndex)`
- `Plot_PlacePet` (`RemoteFunction`): `(petUid, padIndex)`
- `Plot_PickUpPet` (`RemoteFunction`): `(padIndex)`
- `Plot_SellPet` (`RemoteFunction`): `(petUid)`
- `Plot_EquipBest` (`RemoteFunction`): `()`
- `Plot_UpgradeFence` (`RemoteFunction`): `()`
- `Plot_ClaimIncome` (`RemoteFunction`): `()`

---

## 4. Server Services & Data Flow
- **`PlayerDataService`:** Loads/saves player profiles via `DataStoreService` (`RollAnEgg_v1`) with 3 retries and an automatic in-memory fallback when Studio API access is disabled. Auto-saves every 60s, on `PlayerRemoving`, and via `game:BindToClose`. Enforces schema defaults and deep-copies templates safely.
- **`TrainingService`:** Enforces a `0.45s` server cooldown per rep, grants `XpPerRep` based on the player's highest owned `StandsConfig` bar, levels up `Level` via `LevelConfig`, and syncs state.
- **`RollService`:** Prevents concurrent rolls per player (`ActiveRoll` lock). Validates `EggInventory[eggId] >= 1`, clamps `meterNormalized` to `[0, 1]`, deducts 1 egg atomically, computes `targetDistance` and `petResult`, spawns/tracks a server timeout (`duration + 3s`) to guarantee the player never loses a hatched pet even on lag/disconnect, and awards the pet on `Roll_Finish`.
- **`PlotService`:** Assigns each joining player an available summit plot (`1..5`), cleans up on leave, renders placed pet models on their plot pads with floating name/income labels, ticks `incomePerSec` every 1s into `PendingPlotCash`, and handles `Plot_ClaimIncome`, `Plot_EquipBest`, `Plot_PlacePet`, `Plot_PickUpPet`, `Plot_SellPet`, and `Plot_UpgradeFence`.
- **`ShopService`:** Validates integer quantities (`1..99`), checks `Money >= totalCost`, deducts money before granting eggs/bars/upgrades, and fires `Data_Sync`.

---

## 5. Client Controllers & UI
- **`HUDController`:** Displays Money, Pending Plot Cash, Push Power / Level + XP bar, currently equipped Egg selector, and a Summit Distance / Zone Preview badge.
- **`TrainingController`:** Connects `ProximityPrompt`s on summit training stations (and click/tap while at a station) to fire `Train_Rep` and spawn floating `+XP` popups.
- **`RollController`:** Handles Launch Ramp interaction, displays an oscillating timing meter bar on click/hold, invokes `Roll_Start`, spawns a client-side 3D tumbling egg model with speed trail and terrain-hugging bounce keyframes down `SlopeMath`, smoothly tracks the egg with `CurrentCamera` (plus a "Skip / Return to Summit" button), triggers a glowing hatch celebration at the landing zone, invokes `Roll_Finish`, and returns the player camera to the summit.
- **`PlotController`:** Manages Pet Inventory drawer (Equip Best, Place on Pad, Pick Up, Sell, Sell All Commons/Uncommons) and plot pad `ProximityPrompt`s + Claim Cash pad feedback.
- **`ShopController`:** Tabbed modal UI (Eggs, Training Bars, Plot Slots) with affordability checks and instant purchase feedback.

---

## 6. Error Handling & Testing Strategy
- **Input & Exploit Guards:** Every `RemoteFunction` validates argument types (`typeof`), rejects `NaN`/`inf`/negative numbers, enforces per-player debounce cooldowns, and checks ownership before modifying state.
- **Verification & Testing:**
  1. **Static & Math Tests (`tests/verify_project.py` + `tests/test_logic.lua`):** Verify `.rbxlx` XML well-formedness, verify every `AreasConfig` zone has valid `SlopeMath` continuity and non-empty `PetsConfig` entries, and verify `LevelConfig` / `PetRoll` edge cases (level 1, max distance, luck clamping).
  2. **Roblox Studio Play Verification:** Open `RollAnEggDownAMountain.rbxlx` in Roblox Studio, run Play mode via Studio MCP, confirm zero script errors in `get_console_output`, verify the summit vista shows the glowing Mythic/Divine zones down the slope, train reps, buy an egg, roll it down the mountain, hatch a pet, and place it on the summit plot to confirm passive income.
