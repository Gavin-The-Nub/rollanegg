# Plot Animal Animations Design

**Date:** 2026-12-21
**Goal:** Ensure all 163 obtainable egg animals in `PetsConfig` play species-appropriate animations (walking, flying/hovering, swimming, slithering, drifting, and idle accents) when placed on Summit Plots, synced with `PlotWanderController`.

## Background & Root Cause

All 163 obtainable animal models in `ReplicatedStorage.Animals` fall into three rig categories:

1. **Bone-rigged MeshPart models (129 total):**
   - 90 untagged models (e.g. `Snail`, `Frog`, `Bunny`, `Owl`, `Dog`, `Shark`) never receive an animator because `AnimalVisuals.StartAnimating()` only watches `CollectionService:GetTagged("VoxelAnimal")`.
   - 39 tagged models (e.g. `Mesh_Tiger`, `SnowyBunny`, `Mesh_TRex`, `Mesh_Kraken`) receive an `AnimalAnimator`, but stay permanently stuck in `"Idle"` because `AnimalVisuals.SetMotion()` only calls `VoxelAnimalKit.setMotion`.
   - `PlotService.buildPetVisual` renames every spawned clone to `"PetVisual"`, stripping the species name so `AnimalAnimator.new` cannot resolve `AnimalAnimator.Kinds` and defaults flyers/swimmers/slitherers/drifters to `"Walk"`.
   - Several biome-prefixed variants (e.g. `DemonDragon`, `DemonWyvern`, `ReactorPterodactyl`, `CometDragonfly`, `VoidPlesiosaur`, `Mesh_ToxicHydra`) are not exact keys in `AnimalAnimator.Kinds`.
2. **JointPart/Weld articulated models (20 total):**
   - `Forest Dragon`, `Eagle`, `Fire Dragon`, `Ocean Dragon`, `Thunder Dragon`, `Yeti`, `Ice Dragon`, `Lava Dragon`, `Crystal Dragon`, `Celestial Dragon`, `Shadow Dragon`, `Pumpking`, `Halloween Dragon`, `GrimReaper`, `Reaper`, `Zombie Dragon`, `Demon`, `Vampire Dragon`, `Zorvex`, `Void Dragon`.
   - `AnimalVisuals.PrepareRigForWorld` currently anchors all parts on models without `Motor6D`, freezing `Weld.C0` limb animation, and no client loop animates these models on plots.
3. **Motor6D `VoxelAnimalKit` models (14 total):**
   - Already tagged `VoxelAnimal` and animated via `VoxelAnimalKit` + `AnimalVisuals.SetMotion`.

## Architecture

### 1. Server Species Metadata (`src/ServerScriptService/PlotService.luau`)
- In `buildPetVisual(pad, pet)`, when cloning a template from `ReplicatedStorage.Animals`, set `model:SetAttribute("SpeciesModel", modelName)` before renaming `model.Name = "PetVisual"`.
- No other server-side animation logic or `.rbxlx` rebuild is required.

### 2. Unified Rig Preparation & Animation Layer (`src/ReplicatedStorage/Shared/AnimalVisuals.luau`)

#### `PrepareRigForWorld(model)`
- Detect articulated rigs: `hasMotor6D` OR `hasJointWeld` (a `Weld` whose `Part0` and `Part1` are non-nil and `Part1.Name == "JointPart"`).
- Ensure `rootPart` (`model.PrimaryPart`, or `model:FindFirstChild("Root")`, or first `BasePart`) is `Anchored = true`.
- For articulated rigs (`hasMotor6D` or `hasJointWeld`), keep non-root `BasePart` descendants `Anchored = false`, `Massless = true`, `CanCollide = false`, `CanQuery = false`, `CanTouch = false`.
- For Bone-only rigs (single `MeshPart` or static multi-part), keep parts `Anchored = true`, `CanCollide = false`, `CanQuery = false`, `CanTouch = false`.

#### `ResolveMoveKind(modelName, explicitMoveAttr?)`
Pure function returning `"Walk" | "Fly" | "Swim" | "Slither" | "Drift"`:
1. If `explicitMoveAttr` is a valid kind (`"Walk"`, `"Fly"`, `"Swim"`, `"Slither"`, `"Drift"`), return it.
2. Strip leading `"Mesh_"` prefix to form `stripped`.
3. Exact lookup in `AnimalAnimator.Kinds[modelName]` or `AnimalAnimator.Kinds[stripped]`.
4. Suffix lookup against `AnimalAnimator.Kinds` keys (preferring longest matching suffix, case-sensitive) so prefixed biome variants resolve accurately:
   - e.g. `DemonWyvern` -> `"Fly"`, `DemonDragon` -> `"Fly"`, `GammaArchaeopteryx` -> `"Fly"`, `IsotopeYiQi` -> `"Fly"`, `FalloutArgentavis` -> `"Fly"`, `ReactorPterodactyl` -> `"Fly"`, `CometDragonfly` -> `"Fly"`, `SupernovaSimurgh` -> `"Fly"`, `AngelGaruda` -> `"Fly"`, `PhantomBarracuda` -> `"Swim"`, `WraithLionfish` -> `"Swim"`, `MutantWobbegong` -> `"Swim"`, `NuclearSailfish` -> `"Swim"`, `VoidPlesiosaur` -> `"Swim"`, `GalaxyMosasaurus` -> `"Swim"`, `Mesh_ToxicHydra` -> `"Slither"`.
5. Keyword suffix/substring fallbacks for JointPart & variant flyers not in `AnimalAnimator.Kinds`:
   - Ends with or contains `"Dragon"`, `"Eagle"`, `"Bird"`, `"Quetzal"`, `"Reaper"`, or equals `"Demon"` -> `"Fly"`.
6. Default: `"Walk"`.

#### Per-Model Animator Registry & `AttachModel(model)`
- Maintain module-level client registries:
  - `boneAnimators: { [Model]: any }` (stores `AnimalAnimator` handles)
  - `weldAnimators: { [Model]: WeldRigEntry }` (stores JointPart weld records, motion mode, speed, `isFlyer`, elapsed phase)
- `AnimalVisuals.AttachModel(model)` is idempotent and safe to call from both `StartAnimating()` (for `VoxelAnimal`-tagged models) and `PlotWanderController` (for all `PetVisual` models on plots):
  1. **Bone rigs** (`model:FindFirstChildWhichIsA("Bone", true) ~= nil`):
     - If already in `boneAnimators`, return.
     - Resolve species name via `model:GetAttribute("SpeciesModel") or model.Name`, then `kind = AnimalVisuals.ResolveMoveKind(speciesName, model:GetAttribute("Move"))`.
     - Create `handle = boneAnim.new(model, kind)` and call `handle:play("Idle", 0)`.
     - Store in `boneAnimators[model]`. On `model.AncestryChanged` (when `model.Parent == nil`), call `handle:destroy()` and clear `boneAnimators[model]`.
  2. **Motor6D rigs** (`model:FindFirstChildWhichIsA("Motor6D", true) ~= nil`):
     - Delegate to existing `VoxelAnimalKit.Animator.attach(model)` path (with `DescendantAdded` / `AncestryChanged` readiness waiters).
  3. **JointPart/Weld rigs** (`Weld` with `Part1.Name == "JointPart"`):
     - If already in `weldAnimators`, return.
     - Collect lateral limb/wing welds using `SurfMath.IsLateralLimbJoint(relPos, bboxSize)` relative to `rootPart.CFrame`:
       - Flyers (`kind == "Fly"`): wing welds (`relPos.Y > 0.05`) rotate around `Z` (`amp = math.rad(34)`, `freq = 8.5`); lower limbs rotate around `X` (`amp = math.rad(16)`, `freq = 4.5`).
       - Walkers (`kind ~= "Fly"`): limb welds rotate around `X` (`amp = math.rad(24)`, `freq = 5.5`), alternating left/right phase (`0` vs `pi`).
     - Ensure one shared `RunService.RenderStepped` loop steps all active `weldAnimators` with camera distance culling (`AnimalAnimator.MaxDistance = 250` studs):
       - For flyers: idle flaps gently (`ampScale = 0.65`, `freqScale = 0.8`), moving flaps vigorously (`ampScale = 1.0`, `freqScale = 1.15`).
       - For walkers: idle breathes/sways subtly (`ampScale = 0.14`, `freqScale = 0.45`), moving swings limbs scaled by speed (`ampScale = 1.0`, `freqScale = math.clamp(speed / 5, 0.8, 1.5)`).
     - On `model.AncestryChanged` (when `model.Parent == nil`), restore `baseC0` on any surviving welds and clear `weldAnimators[model]`.

#### `SetMotion(model, mode, speed?)`
- Always keep attribute sync fallback for headless/non-kit environments.
- Route by active rig type:
  1. If `boneAnimators[model]` exists:
     - Map `"walk"` / `"move"` -> `handle:play("Move")`, `"idle"` -> `handle:play("Idle")`.
     - Adjust `handle.speed` proportionally when moving (clamped to `[0.75, 1.6]`, reset to `1.0` when idle).
  2. Else if `weldAnimators[model]` exists:
     - Update `entry.mode` (`"walk"` vs `"idle"`) and `entry.speed`.
  3. Else if `VoxelAnimalKit.setMotion` exists:
     - Call `kit.setMotion(model, mode, speed)` (existing Motor6D path).

### 3. Plot Wandering Integration (`src/StarterPlayer/StarterPlayerScripts/Client/PlotWanderController.luau`)
- When initializing a `WanderAgent` for a `PetVisual`:
  - Call `AnimalVisuals.AttachModel(model)` before `AnimalVisuals.SetMotion(model, "idle", 0)`.
  - Determine `facesPlusZ` using `SurfMath.ModelFacesPlusZ(hasBones, rootLook, meshLook)` so JointPart dragons and 180°-rotated `Mesh_*` models face forward along their travel direction instead of walking backward.
  - Determine `isWeldFlyer`: `not hasBones and not hasMotor6D and AnimalVisuals.ResolveMoveKind(speciesName, model:GetAttribute("Move")) == "Fly"`.
    - For `isWeldFlyer`, apply a gentle hover lift (`+1.6` studs) and continuous sinusoidal vertical bobbing (`±0.35` studs) during `Heartbeat` (even while idling), so flying JointPart dragons/eagles/demons/reapers hover smoothly above the plot floor.
    - Bone flyers already hover via `AnimalAnimator`'s built-in `Hover`/`Fly` root elevation.
  - Note: for `isWeldFlyer` models with a `rootPart`, updating `model:PivotTo(...)` (or `rootPart.CFrame = ...`) moves the welded rig cleanly because non-root parts are unanchored and follow via `Weld`. Setting `rootPart.CFrame` directly when `isWeldRig` avoids re-computing model bounding pivots on every frame.

## Error Handling & Edge Cases
- **Delayed replication:** `PlotWanderController` already waits via `DescendantAdded` + deferred retries until the model has a `PrimaryPart`/`BasePart` and non-zero bounding box; calling `AnimalVisuals.AttachModel(model)` inside `tryInitialize()` ensures Bones/Welds have replicated before rig analysis.
- **Double-attachment prevention:** Both `AnimalVisuals.StartAnimating()` (`CollectionService` tag listener) and `PlotWanderController` go through `AnimalVisuals.AttachModel(model)`, which checks `boneAnimators[model]` and `weldAnimators[model]` first.
- **Pickup / Sell / Leave cleanup:** `AncestryChanged` disconnects and destroys `AnimalAnimator` / clears `weldAnimators` when `PetVisual` is destroyed or unparented.
- **Performance:** Bone rigs use `AnimalAnimator`'s built-in 250-stud camera culling; JointPart rigs use a single shared `RenderStepped` connection with the same 250-stud distance cull.

## Verification & Tests
- **`tests/test_roll_and_plots.luau`:** Verify `PlotService.PlacePet` sets `SpeciesModel` attribute on the spawned `PetVisual`.
- **`tests/test_client_compile.luau`:**
  - Verify `AnimalVisuals.PrepareRigForWorld` leaves non-root parts unanchored & massless on `Weld`+`JointPart` rigs while anchoring root.
  - Verify `AnimalVisuals.ResolveMoveKind` across standard animals, `Mesh_*` models, prefixed biome variants (`DemonDragon`, `ReactorPterodactyl`, `VoidPlesiosaur`, `Mesh_ToxicHydra`, `CometDragonfly`, `AngelGaruda`), and all 20 JointPart models (and assert every `ModelName` in `PetsConfig` resolves to a valid kind).
  - Verify `AnimalVisuals.AttachModel` + `AnimalVisuals.SetMotion` routes `"walk"`/`"idle"` to Bone `AnimalAnimator` (`"Move"`/`"Idle"`), JointPart weld state, and `VoxelAnimalKit`, and prevents double attachment.
  - Verify `PlotWanderController` computes facing rotation (`facesPlusZ`) and hover bob offset for flying JointPart models without breaking existing wander math tests.
