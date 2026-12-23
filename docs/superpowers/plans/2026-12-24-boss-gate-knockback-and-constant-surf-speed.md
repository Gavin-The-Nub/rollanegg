# Boss Gate Blocking, Cartoon Knockback & Constant-Speed Surfing Implementation Plan

> **For agentic workers:** Follow TDD for every pure math and controller module, verify every file compiles with Lune, and run the full test suite before committing.

**Goal:** Make biome bosses guard the rear end of their biome tracking the player's lane on every roll, let already-defeated bosses be plowed through with a cartoon tumble knockback + dizzy flop + orbiting stars VFX/SFX, and equalize downhill surfing speed to a constant ~160 visual studs/sec (~1.5s/biome, ~22s full 14-biome run) regardless of player Strength.

**Architecture:** Pure headless math in `GuardianGateMath.luau` and visual-arc-length kinematics in `SlopeMath.luau`, self-cleaning cartoon VFX/SFX in `BossKnockbackVFX.luau`, 3-state boss controller in `GuardianPatrolController.luau`, and clean lifecycle hooks in `RollService.luau` and `RollController.luau`.

**Tech Stack:** Luau (`--!strict`), Roblox Studio/Rojo, Lune headless test suite (`lune run tests/test_*.luau`).

---

### Task 1: Constant Visual-Speed Surfing in `GameConfig` & `SlopeMath`

**Files:**
- Modify: `src/ReplicatedStorage/Config/GameConfig.luau`
- Modify: `src/ReplicatedStorage/Shared/SlopeMath.luau`
- Modify: `tests/test_shared.luau`

1. Add `SurfCruiseSpeed = 160`, `SurfAccelTime = 0.30`, `SurfBrakeTime = 0.65`, `MinRollDuration = 1.0`, `MaxRollDuration = 28.0` to `GameConfig.Throw`.
2. Implement `SlopeMath.LogicalToVisualDistance`, `SlopeMath.VisualToLogicalDistance`, `SlopeMath.RecommendedSteps`, `SlopeMath.ComputeRollDuration(targetDistance, startDistance?)`, and `SlopeMath.SampleTrajectorySegment(startDist, endDist, numSteps?, lateralOffset?)` with analytical trapezoidal constant-cruise velocity profile.
3. Update `tests/test_shared.luau` assertions for the new constant-speed `ComputeRollDuration` and add tests proving identical cruise visual velocity across weak, mid, and max-strength rolls as well as segment continuity.
4. Run `lune run tests/test_shared.luau` and `lune run tests/test_configs.luau`.

### Task 2: Wire Segment Duration & Trajectory in `RollService`

**Files:**
- Modify: `src/ServerScriptService/RollService.luau`
- Verify: `tests/test_roll_and_plots.luau`, `tests/test_guardian_roll.luau`, `tests/test_server_core.luau`

1. Update `RollService.StartRoll` to use `SlopeMath.ComputeRollDuration(targetDistance, 0)` with gentle Surf Buddy speed scaling (`1 + clamp(speedMult * 0.35, 0, 0.25)`) and `SlopeMath.SampleTrajectorySegment(0, targetDistance, SlopeMath.RecommendedSteps(0, targetDistance), lateralOffset)`.
2. Update `RollService.ResolveClash` to build continuation segments from `prevGateDist` to `nextGateDist` or `rawTargetDistance` using `ComputeRollDuration(endDist, prevGateDist)` and `SampleTrajectorySegment(prevGateDist, endDist, ...)`.
3. Run `tests/test_roll_and_plots.luau`, `tests/test_guardian_roll.luau`, and `tests/test_server_core.luau`.

### Task 3: Pure Headless `GuardianGateMath` Module + Unit Tests

**Files:**
- Create: `src/ReplicatedStorage/Shared/GuardianGateMath.luau`
- Create: `tests/test_guardian_gate.luau`

1. Write failing unit tests in `tests/test_guardian_gate.luau` covering `RearGateLocalZ`, `StepGateTrack`, `ChooseKnockbackSide`, `ShouldTriggerGatePass`, `SampleKnockback`, and `DizzyStarLocalOffset`.
2. Implement `src/ReplicatedStorage/Shared/GuardianGateMath.luau`.
3. Run `lune run tests/test_guardian_gate.luau` until green.

### Task 4: Self-Cleaning Cartoon VFX & SFX Helper (`BossKnockbackVFX`)

**Files:**
- Create: `src/StarterPlayer/StarterPlayerScripts/Client/BossKnockbackVFX.luau`

1. Implement procedural comic starburst flash, shockwave ring, cartoon dust puff, star sparks, floating comic text callout (`"BONK!"`, `"POW!"`, `"SMASH!"`, `"WHAM!"`), layered `ClientAudio.PlaySound` cartoon SFX, and persistent 3D orbiting golden dizzy star crown + swirl halo inside a single self-cleaning `Workspace.BossKnockbackVFXTemp` folder.
2. Respect `isLowGraphics` and strictly avoid any `rbxassetid://` strings.

### Task 5: 3-State Gate-Block & Knockback Machine in `GuardianPatrolController`

**Files:**
- Modify: `src/StarterPlayer/StarterPlayerScripts/Client/GuardianPatrolController.luau`
- Modify: `tests/test_guardian_gate.luau`

1. Extend `PatrolEntry` with biome key, gate distance, zone color, rear gate Z, height/grounding metrics, state (`"Patrol" | "GateBlock" | "KnockedOut"`), and knockback timers.
2. Add `EnterGateBlockMode`, `UpdateRollProgress`, `TriggerBossKnockback`, and `ExitGateBlockMode`.
3. Update Heartbeat loop to run rapid rear-end positioning + lock-on lateral mirroring in `"GateBlock"`, tumble knockback + dizzy flop + orbiting star crown in `"KnockedOut"`, and smooth recovery back to `"Patrol"` on exit while leaving `SafezoneBossPreview` stationary statues completely untouched.
4. Add behavioral tests to `tests/test_guardian_gate.luau` exercising the full state machine against mocked `MountainZones` + `SafezoneBossPreview` statues.

### Task 6: Wire `RollController` + Static & Full Suite Verification

**Files:**
- Modify: `src/StarterPlayer/StarterPlayerScripts/Client/RollController.luau`
- Modify: `tests/test_client_compile.luau`

1. Wire `GuardianPatrolController.EnterGateBlockMode(clampedX)` on orange `RollStrip` aim start (`beginAimSession`).
2. Wire `GuardianPatrolController.UpdateRollProgress(...)` per frame inside `runTrajectorySegment` with camera shake + brief FOV punch on defeated boss impacts.
3. Wire `GuardianPatrolController.TriggerBossKnockback(wonAreaKey, isLowGraphics)` on boss fight victory and start post-boss continuation segments cleanly at index `1` with `resolveRes.duration`.
4. Wire `GuardianPatrolController.ExitGateBlockMode()` on aim cancel, skip, normal finish, and error cleanup.
5. Update `tests/test_client_compile.luau` with `BossKnockbackVFX.luau` and static wiring checks.
6. Run the entire Lune test suite and verify `git diff` / `git status` cleanly.
