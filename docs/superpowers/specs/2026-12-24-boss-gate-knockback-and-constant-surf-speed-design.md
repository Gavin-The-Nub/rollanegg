# Boss Gate Blocking, Cartoon Knockback & Constant-Speed Surfing Design

**Date:** 2026-12-24
**Status:** Approved

## Overview

This feature upgrades downhill egg surfing and biome boss interactions across the 14 mountain biomes (`Workspace.MountainZones`):

1. **Rear-End Gate Stance & Lock-On Tracking**: Whenever the player steps onto the orange `RollStrip` (`LaunchRamp.RollStrip`) to aim and roll an egg, every biome boss (`MountainZones.<BiomeKey>.ZoneProps.GuardianStatue`) moves to the rear (downhill) edge of its biome, faces uphill toward the player, and mirrors the player's left/right steering (`lateralX`) as a lock-on blocker.
2. **Defeated Boss Pass-Through + Cartoon Knockback**:
   - Undefeated bosses (`BeatenGuardians[areaKey] ~= true`) continue triggering the existing server-authoritative turn-based battle (`GuardianFightDirector.Run`) when the player reaches the biome gate. If the player wins, the freshly beaten boss is immediately launched into the knockback reaction as the player blasts past into the next biome.
   - Already-defeated bosses (`BeatenGuardians[areaKey] == true`) never stop the player. As the player surfs through them, they launch into a scripted **tumble knockback + dizzy flop** animation with **cartoon impact VFX** (comic starburst flash, expanding shockwave, dust cloud, floating comic callout `"BONK!"`/`"POW!"`/`"SMASH!"`/`"WHAM!"`), **orbiting 3D golden dizzy stars** above their head, cartoon layered SFX, and camera screen shake + brief FOV punch.
3. **Constant Cruise-Speed Surfing**: Surfing speed is now driven by **visual slope arc-length** at a uniform ~160 visual studs/sec cruise speed (~1.5s per biome, ~22s for a full 14-biome mountain run) regardless of weak vs. strong Strength, with smooth launch acceleration, gentle braking at landing, and identical cruise pacing on post-boss continuation segments.

Stationary showcase preview statues in `Workspace.SafezoneBossPreview` remain completely unaffected.

---

## Architecture

### New Modules

1. **`src/ReplicatedStorage/Shared/GuardianGateMath.luau`** (Pure headless math — zero Instance dependencies, unit-tested in Lune)
   - `RearGateLocalZ(limitZ: number)`: returns `-math.max(0, limitZ)` so each boss stands cleanly at the rear (downhill) end of its `SlopeFloor` within safe patrol bounds.
   - `StepGateTrack(curX, targetX, limitX, dt)`: exponential lateral mirror tracking (`TRACK_RESPONSE_RATE = 14.0`) clamped to `[-limitX, +limitX]`, returning `(newX, velX, aimYaw)` where `aimYaw` faces uphill (`math.pi`) with subtle bank turn into strafe velocity (`±28°`).
   - `ChooseKnockbackSide(bossX, limitX)`: returns `-1` when `bossX >= 0` else `+1` so bosses always tumble inward toward the open track rather than clipping into canyon walls.
   - `ShouldTriggerGatePass(prevDist, curDist, gateDistance, alreadyTriggered)`: swept check with `IMPACT_LEAD_STUDS = 8.0` so high-speed frames never miss a beaten boss and post-boss continuations never re-trigger already-passed biomes.
   - `SampleKnockback(elapsed, sideSign, restHeightOffset, flopHeightOffset)`: deterministic 3-phase cartoon curve:
     - **Launch (`0..0.78s`)**: parabolic flight (`+20` studs peak Y), `-220` studs downhill (`-Z` — outrunning the 160 studs/sec surfer so the entire tumble happens visibly in front of the player!), `sideSign * 20` studs sideways, rapid backward tumble flip (`0 -> -2.5*pi` pitch) + playful yaw/roll spin.
     - **Bounce (`0.78..1.10s`)**: cartoon squash bounce (`+6.0` studs hop) with a floor bounce dust ring + thud right in front of the player before settling onto back/side (`-0.5*pi` pitch) at `flopHeightOffset`.
     - **Dizzy (`> 1.10s`)**: grounded flop with gentle sinusoidal dizzy rock (`±5°`) and continuous star orbit angle (`elapsed * 4.6`) with `starsAlpha` ramping smoothly `0 -> 1` starting early in flight (`0.18s`).
   - `DizzyStarLocalOffset(starIndex, starCount, orbitAngle, radius, bobPhase)`: 3D star orbit + gentle vertical bobbing offset around the boss's head.

2. **`src/StarterPlayer/StarterPlayerScripts/Client/BossKnockbackVFX.luau`** (Self-cleaning procedural 3D cartoon VFX & SFX)
   - Owns a single `Workspace` folder (`BossKnockbackVFXTemp`) so `ClearAll()` guarantees zero orphan parts/billboards/emitters on roll finish, skip, cancel, or error.
   - Zero external `rbxassetid://` strings (uses only built-in `rbxasset://textures/particles/sparkles_main.dds`, `smoke_main.dds`, procedural Neon parts, and `ClientAudio.PlaySound` with existing `SoundsConfig` sounds).
   - `SpawnImpactBurst(hitPos, zoneColor, isLowGraphics)`:
     - Neon comic starburst flash + expanding radial shockwave ring + puffy cartoon dust burst + golden star spark shower.
     - Short-lived floating comic pop BillboardGui (`"BONK!"`, `"POW!"`, `"SMASH!"`, `"WHAM!"`) with `UIStyle.Font` + dark outline scaling with `Back.Out` and fading cleanly.
     - Layered SFX: `LandingHard` (punchy bonk), `BassHit` (comic thump), `TapBonusClaim` (boing/twinkle), and two delayed ascending `XpTick` dizzy chimes.
   - `UpdateDizzyCrown(key, headPos, radius, orbitAngle, alpha, isLowGraphics)`:
     - Lazily constructs a 3D cartoon star crown (5 crossed-diamond glowing golden stars on normal graphics, 3 on low graphics, plus a tilted dizzy swirl halo ring) and updates its orbit/bob/scale/transparency each frame.
   - `ClearBoss(key)` & `ClearAll()`.

### Modified Modules

3. **`src/StarterPlayer/StarterPlayerScripts/Client/GuardianPatrolController.luau`**
   - Extends `PatrolEntry` with `areaKey`, `gateDistance`, `zoneColor`, `rearLocalZ`, `localHeight`, `pivotToBottom`, `state` (`"Patrol" | "GateBlock" | "KnockedOut"`), and knockback fields.
   - Keeps `SafezoneBossPreview` (`stationary == true`) strictly unchanged.
   - Expands culling range during active gate/knockback mode (`1200` studs) so upcoming bosses are visibly staged and mirroring your lane as soon as they appear down the mountain.
   - Public API for `RollController`:
     - `EnterGateBlockMode(initialLateralX: number?)`: transitions all biome statues to `"GateBlock"`, rapidly gliding `localPosZ -> rearLocalZ` while tracking `lateralX` and facing uphill (`math.pi`).
     - `UpdateRollProgress(prevDist, curDist, lateralX, beatenGuardians, isLowGraphics)`: updates target `lateralX`, detects swept pass-through on beaten bosses, triggers knockback + `BossKnockbackVFX.SpawnImpactBurst`, and returns newly knocked impacts for camera shake/FOV punch.
     - `TriggerBossKnockback(areaKey, isLowGraphics)`: lets `RollController` immediately knock back a boss right after winning its fight in `GuardianFightDirector`.
     - `ExitGateBlockMode()`: clears all knockback VFX and smoothly returns all biome statues to `"Patrol"` with restored animation speed and upright grounding.

4. **`src/ReplicatedStorage/Config/GameConfig.luau` & `src/ReplicatedStorage/Shared/SlopeMath.luau`**
   - Adds cruise tuning under `GameConfig.Throw`:
     - `SurfCruiseSpeed = 160` (visual studs/sec)
     - `SurfAccelTime = 0.30` (seconds ramp-in)
     - `SurfBrakeTime = 0.65` (seconds braking stop)
     - `MinRollDuration = 1.0`
     - `MaxRollDuration = 28.0`
   - Adds piecewise-linear visual arc-length converters in `SlopeMath`:
     - `LogicalToVisualDistance(logicalDistance: number): number`
     - `VisualToLogicalDistance(visualDistance: number): number`
     - `RecommendedSteps(startDist: number, endDist: number): number`
   - Upgrades `ComputeRollDuration(targetDistance: number, startDistance: number?)`:
     - Computes exact trapezoidal cruise duration over visual arc-length `[vStart, vEnd]` so cruise speed is identically `SurfCruiseSpeed` (~160 studs/sec) for both weak and max-strength rolls (~1.5s per biome, ~22s full 14-biome run).
   - Adds `SampleTrajectorySegment(startDist, endDist, numSteps?, lateralOffset?)` and routes `SampleTrajectory(targetDistance, numSteps?, lateralOffset?)` through it using the matching trapezoidal visual-distance profile so world velocity stays constant through the cruise phase and smoothly decelerates at the end.

5. **`src/ServerScriptService/RollService.luau`**
   - Uses `SlopeMath.ComputeRollDuration(targetDistance, 0)` and `SlopeMath.SampleTrajectorySegment(0, targetDistance, SlopeMath.RecommendedSteps(0, targetDistance), lateralOffset)` for initial rolls.
   - Caps Surf Buddy speed multiplier gently (`1 + math.clamp((surfBuffs.SpeedMult or 0) * 0.35, 0, 0.25)`) so Speed buddies remain rewarding without breaking controllability.
   - In `ResolveClash`, computes post-boss continuation segments from `prevGateDist` to `nextGateDist` / `rawTargetDistance` using `ComputeRollDuration(endDist, prevGateDist)` and `SampleTrajectorySegment(prevGateDist, endDist, ...)` so post-boss surfing runs at the exact same constant cruise speed.

6. **`src/StarterPlayer/StarterPlayerScripts/Client/RollController.luau`**
   - Calls `GuardianPatrolController.EnterGateBlockMode(clampedX)` inside `beginAimSession` (when stepping onto the orange `RollStrip`).
   - Calls `GuardianPatrolController.ExitGateBlockMode()` inside `cancelAimSession` and in the `executeRoll` cleanup block (covers normal finish, skip, and errors).
   - Inside `runTrajectorySegment`: calls `GuardianPatrolController.UpdateRollProgress(prevSegDist, dist, steerLateralX, beatenGuardians, isLowGraphics)` every frame, adding screen shake (`0.95`) and a brief FOV punch (`+5.5°`) on each boss smash.
   - After winning a boss fight in `GuardianFightDirector.Run`: calls `GuardianPatrolController.TriggerBossKnockback(wonAreaKey, isLowGraphics)` and resumes directly at index `1` of the continuation segment with `resolveRes.duration` (replacing the old `0.45` slice hack).

---

## Error Handling & Edge Cases

- **Cancel on orange line / player death while aiming**: `cancelAimSession` calls `ExitGateBlockMode()` so bosses immediately resume normal patrol.
- **Skip button or runtime error during roll**: `executeRoll` always runs `ExitGateBlockMode()` in its post-`pcall` cleanup block, clearing all `BossKnockbackVFXTemp` instances and restoring every boss upright.
- **Multiple defeated bosses in one run**: Each biome tracks its own `knockbackTriggered` boolean reset on `EnterGateBlockMode`, so a max-strength roll through all 14 beaten biomes triggers 14 crisp sequential cartoon knockbacks without double-triggering.
- **ShadowRealm (14th biome)**: Has no server-side blocking clash (it's the final biome), yet still enters `GateBlock` mode at its rear end, tracks `lateralX`, and if beaten gets knocked back cleanly when the roll reaches the end of Shadow Realm.
- **Flyer bosses vs. Ground bosses**: On mountain `SlopeFloor`s, winged bosses (`Phoenix`, `Mesh_Dragon`, `Mesh_FireDragon`, `Mesh_RockCandyDragon`, etc.) stand grounded right on the floor (`isUprightHover = false`, `bobAmp = 0`, `anim.hoverScale = 0`) just like non-winged bosses while still playing their wing-flap animations, so surfing eggs collide cleanly into them instead of sliding underneath.
- **Low graphics setting**: Reduces comic particle counts, omits extra star trail particles, and uses 3 orbiting 3D stars instead of 5.

---

## Testing Strategy

1. **New `tests/test_guardian_gate.luau`**:
   - Unit-tests every function in `GuardianGateMath`: rear gate Z bounds, lock-on tracking convergence & clamping, uphill aim yaw & strafe lean, safe knockback side choice away from canyon walls, swept pass-through trigger (no tunneling, no double-trigger, no re-trigger past biome), 3-phase knockback curve (`Launch` → `Bounce` → `Dizzy`), and orbiting dizzy star offsets.
   - Behavioral test driving real `GuardianPatrolController.Init()` + `EnterGateBlockMode()` + `UpdateRollProgress()` + `TriggerBossKnockback()` + `ExitGateBlockMode()` on mocked `MountainZones` + `SafezoneBossPreview` statues to verify rear-end positioning, lateral tracking, beaten vs. unbeaten branching, stationary preview immunity, and clean reset.
2. **Updated `tests/test_shared.luau`**:
   - Verifies `SlopeMath.LogicalToVisualDistance` / `VisualToLogicalDistance` exact round-trip across all 14 biomes.
   - Verifies constant cruise visual speed (~160 studs/sec) across weak throws (Forest), mid-mountain throws (Ocean), and max-strength throws (ShadowRealm, ~22s total).
   - Verifies `SampleTrajectorySegment` starts at `startDist`, ends at `endDist`, and maintains consistent visual speed during the cruise middle band.
3. **Updated `tests/test_client_compile.luau`**:
   - Adds `BossKnockbackVFX.luau` to `CLIENT_FILES` (compile + zero `rbxassetid://` check) and adds static wiring assertions on `RollController` and `GuardianPatrolController`.
4. **Full existing Lune test suite regression run** across all `tests/test_*.luau`.
