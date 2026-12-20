# Boss Fight Redesign Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Redesign the Guardian boss fight into a turn-based timing battle with a Blue/Red diagonal split curtain intro, top VS HP bars, vertical power bar, circular bonus damage ring, procedural placeholder animations, and dedicated defeat + reward cutscenes.

**Architecture:** Client and server share pure Luau combat math in `GuardianClashMath` and timing/animation curves in `GuardianFightMath`. The client runs the 60fps turn loop in `GuardianFightDirector` + `GuardianClashUI` and submits the recorded turn list `{ { bar, bonus }, ... }` to `RollService.ResolveClash`, which deterministically replays and verifies the battle before granting the Surf Buddy reward or advancing the roll.

**Tech Stack:** Luau (`--!strict`), Roblox Studio (`ScreenGui`, `ViewportFrame`, `TweenService`, `RunService`, `UserInputService`), Lune headless test runner (`lune run tests/<file>.luau`).

## Global Constraints

- Pure math modules (`GuardianClashMath`, `GuardianFightMath`) must not touch Roblox `Instance`s or services so they run headless under `lune run`.
- `GuardianFightDirector.Run(rollId, clash, gatePos, eggVisual, surfMount, surfBuddies, cam, zoneColor, isLowGraphics, onFightStart)` must keep its exact parameter signature and return contract so `RollController.luau` needs zero changes.
- Top VS HP bars must sit below the Roblox topbar inset (`Y = 64px`) and never clip under chat or topbar icons.
- Skill bridge: hitting top-green bar + Great/Perfect bonus rings lets players up to ~20–25% below `RequiredPower` win in 3 turns; players >35% below `RequiredPower` cannot win even with perfect inputs.
- All animations are procedural CFrame / `BossRigAnimator` / `RollVFX` placeholders with zero external animation asset dependencies.
- All existing and new `lune run tests/test_*.luau` tests must pass.

---

### Task 1: Turn-Based Combat Math (`GuardianClashMath`)

**Files:**
- Modify: `src/ReplicatedStorage/Shared/GuardianClashMath.luau`
- Test: `tests/test_guardian_clash.luau`

**Interfaces:**
- Consumes: none (pure Luau math module).
- Produces:
  - `GuardianClashMath.PLAYER_MAX_HP = 100`
  - `GuardianClashMath.BOSS_DAMAGE_PER_TURN = 34`
  - `GuardianClashMath.MAX_TURNS = 6`
  - `GuardianClashMath.ComputeBattleStats(playerPower: number, requiredPower: number, clashMult: number) -> { playerMaxHp: number, bossMaxHp: number, effectivePower: number, baseAttack: number, bossDamage: number }`
  - `GuardianClashMath.BarMultiplier(barPos: number) -> number`
  - `GuardianClashMath.BonusMultiplier(bonus: string) -> number`
  - `GuardianClashMath.ComputeTurnDamage(baseAttack: number, barPos: number, bonus: string) -> number`
  - `GuardianClashMath.SimulateTurnBattle(playerPower: number, requiredPower: number, clashMult: number, turns: any) -> { won: boolean, playerHp: number, bossHp: number, playerMaxHp: number, bossMaxHp: number, turnsPlayed: number }`

- [ ] **Step 1: Add failing tests for turn-based combat math in `tests/test_guardian_clash.luau`**

Append to `tests/test_guardian_clash.luau` before `print("ALL GUARDIAN CLASH TESTS PASSED")`:

```lua
-- 4. Turn-based combat math: BarMultiplier & BonusMultiplier
assert(math.abs(GuardianClashMath.BarMultiplier(0.0) - 0.45) < 1e-4, "BarMultiplier(0) == 0.45")
assert(math.abs(GuardianClashMath.BarMultiplier(0.85) - 1.0) < 1e-4, "BarMultiplier(0.85) == 1.0")
assert(math.abs(GuardianClashMath.BarMultiplier(1.0) - 1.0) < 1e-4, "BarMultiplier(1.0) == 1.0")
assert(math.abs(GuardianClashMath.BarMultiplier(-5) - 0.45) < 1e-4, "BarMultiplier clamps low")
assert(math.abs(GuardianClashMath.BarMultiplier(5) - 1.0) < 1e-4, "BarMultiplier clamps high")

assert(math.abs(GuardianClashMath.BonusMultiplier("none") - 1.0) < 1e-4, "none bonus == 1.0")
assert(math.abs(GuardianClashMath.BonusMultiplier("great") - 1.25) < 1e-4, "great bonus == 1.25")
assert(math.abs(GuardianClashMath.BonusMultiplier("perfect") - 1.50) < 1e-4, "perfect bonus == 1.50")
assert(math.abs(GuardianClashMath.BonusMultiplier("hacked") - 1.0) < 1e-4, "unknown bonus defaults to 1.0")

-- 5. SimulateTurnBattle: skill bridge (~22% underpower wins with Perfect, 35% underpower loses)
local perfectTurns = {
	{ bar = 0.95, bonus = "perfect" },
	{ bar = 0.92, bonus = "perfect" },
	{ bar = 0.96, bonus = "perfect" },
}
local sloppyTurns = {
	{ bar = 0.25, bonus = "none" },
	{ bar = 0.30, bonus = "none" },
	{ bar = 0.20, bonus = "none" },
}

local equalPerfect = GuardianClashMath.SimulateTurnBattle(100, 100, 0, perfectTurns)
assert(equalPerfect.won == true, "100% power + perfect timing should win")
assert(equalPerfect.turnsPlayed == 2, "100% power + perfect timing should win in 2 turns")
assert(equalPerfect.bossHp == 0 and equalPerfect.playerHp > 0, "Boss HP 0, player alive")

local equalSloppy = GuardianClashMath.SimulateTurnBattle(100, 100, 0, sloppyTurns)
assert(equalSloppy.won == false, "100% power + sloppy timing should lose")
assert(equalSloppy.playerHp == 0, "Player HP reaches 0 on boss 3rd attack")

local skillBridgeWin = GuardianClashMath.SimulateTurnBattle(78, 100, 0, perfectTurns)
assert(skillBridgeWin.won == true, "78% power + perfect timing should bridge the gap and win in 3 turns")
assert(skillBridgeWin.turnsPlayed == 3, "Skill bridge win takes 3 turns")

local tooWeakLose = GuardianClashMath.SimulateTurnBattle(65, 100, 0, perfectTurns)
assert(tooWeakLose.won == false, "65% power cannot win even with perfect timing")

local malformedLose = GuardianClashMath.SimulateTurnBattle(200, 100, 0, "not-a-table")
assert(malformedLose.won == false, "Malformed turn payload must be rejected")

local spoofedTurns = {
	{ bar = 999, bonus = "perfect" },
	{ bar = 999, bonus = "perfect" },
	{ bar = 999, bonus = "perfect" },
	{ bar = 999, bonus = "perfect" },
	{ bar = 999, bonus = "perfect" },
}
local spoofedLose = GuardianClashMath.SimulateTurnBattle(60, 100, 0, spoofedTurns)
assert(spoofedLose.won == false, "Spoofed out-of-range bar values must clamp and lose at 60% power")
```

- [ ] **Step 2: Run test to verify it fails**

Run: `lune run tests/test_guardian_clash.luau`
Expected: FAIL with `attempt to call a nil value` (`BarMultiplier`).

- [ ] **Step 3: Implement turn-based combat math in `src/ReplicatedStorage/Shared/GuardianClashMath.luau`**

Add the following exports and functions to `src/ReplicatedStorage/Shared/GuardianClashMath.luau` before `return GuardianClashMath`:

```lua
GuardianClashMath.PLAYER_MAX_HP = 100
GuardianClashMath.BOSS_DAMAGE_PER_TURN = 34
GuardianClashMath.MAX_TURNS = 6

export type BattleStats = {
	playerMaxHp: number,
	bossMaxHp: number,
	effectivePower: number,
	baseAttack: number,
	bossDamage: number,
}

export type TurnInput = {
	bar: number,
	bonus: string,
}

export type TurnBattleResult = {
	won: boolean,
	playerHp: number,
	bossHp: number,
	playerMaxHp: number,
	bossMaxHp: number,
	turnsPlayed: number,
}

function GuardianClashMath.ComputeBattleStats(
	playerPower: number,
	requiredPower: number,
	clashMult: number?
): BattleStats
	local safeReq = math.max(1, requiredPower or 1)
	local effectivePower = math.max(0, playerPower or 0) * (1 + math.max(0, clashMult or 0))
	local bossMaxHp = math.max(50, math.floor(safeReq * 2.2 + 0.5))
	local baseAttack = math.max(1, effectivePower * 0.72)
	return {
		playerMaxHp = GuardianClashMath.PLAYER_MAX_HP,
		bossMaxHp = bossMaxHp,
		effectivePower = effectivePower,
		baseAttack = baseAttack,
		bossDamage = GuardianClashMath.BOSS_DAMAGE_PER_TURN,
	}
end

function GuardianClashMath.BarMultiplier(barPos: number): number
	local p = math.clamp(barPos or 0, 0, 1)
	if p >= 0.85 then
		return 1.0
	end
	return 0.45 + 0.55 * (p / 0.85)
end

function GuardianClashMath.BonusMultiplier(bonus: string?): number
	if bonus == "perfect" then
		return 1.50
	elseif bonus == "great" then
		return 1.25
	end
	return 1.0
end

function GuardianClashMath.ComputeTurnDamage(baseAttack: number, barPos: number, bonus: string?): number
	local mult = GuardianClashMath.BarMultiplier(barPos) * GuardianClashMath.BonusMultiplier(bonus)
	return math.max(1, math.floor(math.max(1, baseAttack) * mult + 0.5))
end

function GuardianClashMath.SimulateTurnBattle(
	playerPower: number,
	requiredPower: number,
	clashMult: number?,
	turns: any
): TurnBattleResult
	local stats = GuardianClashMath.ComputeBattleStats(playerPower, requiredPower, clashMult)
	local playerHp = stats.playerMaxHp
	local bossHp = stats.bossMaxHp
	if typeof(turns) ~= "table" then
		return {
			won = false,
			playerHp = 0,
			bossHp = bossHp,
			playerMaxHp = stats.playerMaxHp,
			bossMaxHp = stats.bossMaxHp,
			turnsPlayed = 0,
		}
	end

	local count = math.min(#turns, GuardianClashMath.MAX_TURNS)
	local turnsPlayed = 0
	for i = 1, count do
		local entry = turns[i]
		if typeof(entry) ~= "table" then
			break
		end
		turnsPlayed += 1
		local barPos = if typeof(entry.bar) == "number" then math.clamp(entry.bar, 0, 1) else 0
		local bonus = if typeof(entry.bonus) == "string" then entry.bonus else "none"
		local dmg = GuardianClashMath.ComputeTurnDamage(stats.baseAttack, barPos, bonus)
		bossHp = math.max(0, bossHp - dmg)
		if bossHp <= 0 then
			return {
				won = true,
				playerHp = playerHp,
				bossHp = 0,
				playerMaxHp = stats.playerMaxHp,
				bossMaxHp = stats.bossMaxHp,
				turnsPlayed = turnsPlayed,
			}
		end

		playerHp = math.max(0, playerHp - stats.bossDamage)
		if playerHp <= 0 then
			return {
				won = false,
				playerHp = 0,
				bossHp = bossHp,
				playerMaxHp = stats.playerMaxHp,
				bossMaxHp = stats.bossMaxHp,
				turnsPlayed = turnsPlayed,
			}
		end
	end

	return {
		won = false,
		playerHp = playerHp,
		bossHp = bossHp,
		playerMaxHp = stats.playerMaxHp,
		bossMaxHp = stats.bossMaxHp,
		turnsPlayed = turnsPlayed,
	}
end
```

- [ ] **Step 4: Run test to verify it passes**

Run: `lune run tests/test_guardian_clash.luau`
Expected: `ALL GUARDIAN CLASH TESTS PASSED`

- [ ] **Step 5: Commit**

```bash
git add src/ReplicatedStorage/Shared/GuardianClashMath.luau tests/test_guardian_clash.luau
git commit -m "feat: add turn-based combat math and server replay simulator"
```

---

### Task 2: Timing Bar, Bonus Ring & Defeat Spiral Math (`GuardianFightMath`)

**Files:**
- Modify: `src/ReplicatedStorage/Shared/GuardianFightMath.luau`
- Test: `tests/test_guardian_fight_math.luau`

**Interfaces:**
- Consumes: none (pure Luau math module).
- Produces:
  - Constants:
    - `SPLIT_INTRO_FIRST_DURATION = 1.1`
    - `SPLIT_INTRO_REMATCH_DURATION = 0.7`
    - `CURTAIN_OPEN_DURATION = 0.45`
    - `TIMING_BAR_PERIOD = 0.95`
    - `TIMING_BAR_TIMEOUT = 5.0`
    - `BONUS_RING_DURATION = 1.6`
    - `BONUS_RING_RPS = 1.15`
    - `BONUS_PERFECT_HALF_DEG = 12`
    - `BONUS_GREAT_HALF_DEG = 28`
    - `DEFEAT_STAGGER_DURATION = 0.55`
    - `DEFEAT_SPIRAL_DURATION = 0.95`
    - `REWARD_SHOWCASE_DURATION = 2.4`
  - Functions:
    - `GuardianFightMath.TimingBarPosition(elapsed: number, period: number?) -> number` (returns `[0, 1]`, oscillating smoothly 0→1→0)
    - `GuardianFightMath.BonusRingAngle(elapsed: number, startAngleDeg: number?, rps: number?) -> number` (returns `[0, 360)`)
    - `GuardianFightMath.EvaluateBonusHit(needleDeg: number, targetDeg: number) -> ("perfect" | "great" | "none")`
    - `GuardianFightMath.DefeatSpiralSample(alpha: number) -> { heightOffset: number, yawRad: number, scale: number, fade: number }`

- [ ] **Step 1: Add failing tests to `tests/test_guardian_fight_math.luau`**

Append before `print("ALL test_guardian_fight_math PASS")`:

```lua
-- TimingBarPosition
Runner.assertNear(GuardianFightMath.TimingBarPosition(0, 1.0), 0, 1e-4, "TimingBar starts at 0")
Runner.assertNear(GuardianFightMath.TimingBarPosition(0.5, 1.0), 1.0, 1e-4, "TimingBar peaks at 1.0 at half period")
Runner.assertNear(GuardianFightMath.TimingBarPosition(1.0, 1.0), 0, 1e-4, "TimingBar returns to 0 at full period")

-- BonusRingAngle & EvaluateBonusHit (including 360/0 wrap-around)
Runner.assertNear(GuardianFightMath.BonusRingAngle(0, 45, 1.0), 45, 1e-4, "BonusRingAngle starts at startAngle")
Runner.assertNear(GuardianFightMath.BonusRingAngle(0.5, 0, 1.0), 180, 1e-4, "Half rotation == 180 deg")
Runner.assertEq(GuardianFightMath.EvaluateBonusHit(180, 180), "perfect", "Exact match is perfect")
Runner.assertEq(GuardianFightMath.EvaluateBonusHit(355, 5), "perfect", "Wrap-around 10 deg diff is perfect")
Runner.assertEq(GuardianFightMath.EvaluateBonusHit(20, 0), "great", "20 deg diff is great")
Runner.assertEq(GuardianFightMath.EvaluateBonusHit(340, 0), "great", "Wrap-around 20 deg diff is great")
Runner.assertEq(GuardianFightMath.EvaluateBonusHit(90, 0), "none", "90 deg diff is none")

-- DefeatSpiralSample
local sp0 = GuardianFightMath.DefeatSpiralSample(0)
local sp1 = GuardianFightMath.DefeatSpiralSample(1)
Runner.assertNear(sp0.heightOffset, 0, 1e-4, "Spiral starts at 0 height")
Runner.assertNear(sp0.scale, 1.0, 1e-4, "Spiral starts at 1.0 scale")
Runner.assertTrue(sp1.heightOffset >= 12, "Spiral rises upward")
Runner.assertTrue(sp1.yawRad >= math.pi * 3.5, "Spiral spins rapidly")
Runner.assertTrue(sp1.scale <= 0.1, "Spiral shrinks near zero")
Runner.assertNear(sp1.fade, 1.0, 1e-4, "Spiral fades to 1.0")
```

- [ ] **Step 2: Run test to verify it fails**

Run: `lune run tests/test_guardian_fight_math.luau`
Expected: FAIL with `attempt to call a nil value` (`TimingBarPosition`).

- [ ] **Step 3: Implement timing & defeat spiral helpers in `src/ReplicatedStorage/Shared/GuardianFightMath.luau`**

Add before `return GuardianFightMath`:

```lua
GuardianFightMath.SPLIT_INTRO_FIRST_DURATION = 1.1
GuardianFightMath.SPLIT_INTRO_REMATCH_DURATION = 0.7
GuardianFightMath.CURTAIN_OPEN_DURATION = 0.45
GuardianFightMath.TIMING_BAR_PERIOD = 0.95
GuardianFightMath.TIMING_BAR_TIMEOUT = 5.0
GuardianFightMath.BONUS_RING_DURATION = 1.6
GuardianFightMath.BONUS_RING_RPS = 1.15
GuardianFightMath.BONUS_PERFECT_HALF_DEG = 12
GuardianFightMath.BONUS_GREAT_HALF_DEG = 28
GuardianFightMath.DEFEAT_STAGGER_DURATION = 0.55
GuardianFightMath.DEFEAT_SPIRAL_DURATION = 0.95
GuardianFightMath.REWARD_SHOWCASE_DURATION = 2.4

-- Smooth 0 -> 1 -> 0 oscillation for the vertical power bar.
function GuardianFightMath.TimingBarPosition(elapsed: number, period: number?): number
	local p = math.max(0.2, period or GuardianFightMath.TIMING_BAR_PERIOD)
	local phase = (math.max(0, elapsed) % p) / p
	local tri = if phase <= 0.5 then (phase * 2) else ((1 - phase) * 2)
	return math.clamp(tri, 0, 1)
end

-- Rotating needle angle in degrees [0, 360).
function GuardianFightMath.BonusRingAngle(elapsed: number, startAngleDeg: number?, rps: number?): number
	local speed = rps or GuardianFightMath.BONUS_RING_RPS
	local startDeg = startAngleDeg or 0
	return (startDeg + math.max(0, elapsed) * speed * 360) % 360
end

-- Shortest angular distance check with 0/360 wrap-around.
function GuardianFightMath.EvaluateBonusHit(needleDeg: number, targetDeg: number): string
	local diff = math.abs((needleDeg - targetDeg + 180) % 360 - 180)
	if diff <= GuardianFightMath.BONUS_PERFECT_HALF_DEG then
		return "perfect"
	elseif diff <= GuardianFightMath.BONUS_GREAT_HALF_DEG then
		return "great"
	end
	return "none"
end

export type DefeatSpiral = {
	heightOffset: number,
	yawRad: number,
	scale: number,
	fade: number,
}

function GuardianFightMath.DefeatSpiralSample(alpha: number): DefeatSpiral
	local a = math.clamp(alpha, 0, 1)
	local ease = smoothstep(a)
	return {
		heightOffset = 14.0 * ease,
		yawRad = a * math.pi * 4.0,
		scale = math.max(0.05, 1.0 - 0.95 * ease),
		fade = ease,
	}
end
```

- [ ] **Step 4: Run test to verify it passes**

Run: `lune run tests/test_guardian_fight_math.luau`
Expected: `ALL test_guardian_fight_math PASS`

- [ ] **Step 5: Commit**

```bash
git add src/ReplicatedStorage/Shared/GuardianFightMath.luau tests/test_guardian_fight_math.luau
git commit -m "feat: add timing bar, bonus ring, and defeat spiral math"
```

---

### Task 3: Server Turn-Replay Verification (`RollService`)

**Files:**
- Modify: `src/ServerScriptService/RollService.luau:280-310`
- Test: `tests/test_guardian_roll.luau`

**Interfaces:**
- Consumes: `GuardianClashMath.SimulateTurnBattle(playerPower, requiredPower, clashMult, turns)` from Task 1.
- Produces: `RollService.ResolveClash(player: Player, rollId: any, turns: any)` returning the existing `{ ok, won, newlyDefeated, autoEquipped, guardianBuff, finalDistance, duration, trajectory, nextClash?, pet? }` shape.

- [ ] **Step 1: Update `tests/test_guardian_roll.luau` to test turn-based `ResolveClash`**

Replace lines 88-118 of `tests/test_guardian_roll.luau` with:

```lua
-- 1. First roll into Forest gate triggers clash with firstEncounter = true
local forestReq = GuardiansConfig.ByAreaKey.Forest.RequiredPower
local startRes = RollService.StartRoll(player, 1, forestReq * 0.85) -- 15% underpowered -> needs strong timing!
assert(startRes.ok == true, "StartRoll should succeed")
assert(startRes.clash ~= nil, "Expected clash at Forest gate")
assert(startRes.clash.areaKey == "Forest", "Expected Forest clash")
assert(startRes.clash.firstEncounter == true, "Expected firstEncounter = true")

-- 2. Losing the clash (sloppy turns) hatches a Forest pet and does not mark Forest beaten
local loseTurns = {
	{ bar = 0.2, bonus = "none" },
	{ bar = 0.2, bonus = "none" },
	{ bar = 0.2, bonus = "none" },
}
local loseRes = RollService.ResolveClash(player, startRes.rollId, loseTurns)
assert(loseRes.ok == true and loseRes.won == false, "Sloppy turns at 85% power should lose")
assert(profile.BeatenGuardians.Forest ~= true, "Forest should still be unbeaten")
assert(loseRes.pet ~= nil and loseRes.pet.area == "Forest", "Should hatch a Forest pet on loss")

-- 3. Malformed payload is rejected safely
local startResBad = RollService.StartRoll(player, 1, forestReq * 1.2)
assert(startResBad.ok == true and startResBad.clash ~= nil, "Expected clash on rematch")
assert(startResBad.clash.firstEncounter == false, "Expected firstEncounter = false on rematch")
local badRes = RollService.ResolveClash(player, startResBad.rollId, 25)
assert(badRes.ok == true and badRes.won == false, "Non-table legacy payload should be rejected with won=false")

-- 4. Clutching with green bar + perfect bonus rings bridges 15% gap and wins!
local startRes2 = RollService.StartRoll(player, 1, forestReq * 0.85)
assert(startRes2.ok == true and startRes2.clash ~= nil, "Expected clash on rematch")
local winTurns = {
	{ bar = 0.95, bonus = "perfect" },
	{ bar = 0.92, bonus = "perfect" },
	{ bar = 0.94, bonus = "perfect" },
}
local winRes = RollService.ResolveClash(player, startRes2.rollId, winTurns)
assert(winRes.ok == true and winRes.won == true, "Perfect turns at 85% power should bridge gap and win")
assert(profile.BeatenGuardians.Forest == true, "Forest should now be marked beaten")
assert(winRes.newlyDefeated == true, "First Forest win should return newlyDefeated = true")
assert(winRes.autoEquipped == true, "First Forest win with empty slots should return autoEquipped = true")
assert(typeof(winRes.guardianBuff) == "table" and winRes.guardianBuff.LuckBonus >= 1, "Win should return guardianBuff")
assert(#profile.EquippedSurfBuddies == 1 and profile.EquippedSurfBuddies[1] == "Forest", "Forest buddy should be auto-equipped")

print("ALL GUARDIAN ROLL TESTS PASSED")
```

- [ ] **Step 2: Run test to verify it fails**

Run: `lune run tests/test_guardian_roll.luau`
Expected: FAIL because `RollService.ResolveClash` still uses `EvaluateClash` with numeric `tapCount`.

- [ ] **Step 3: Update `RollService.ResolveClash` in `src/ServerScriptService/RollService.luau`**

Replace lines 280-299 of `src/ServerScriptService/RollService.luau`:

```lua
function RollService.ResolveClash(player: Player, rollId: any, turns: any)
	if not player or not playerData then
		return { ok = false, error = "Invalid player" }
	end
	if typeof(rollId) ~= "string" or rollId == "" then
		return { ok = false, error = "Invalid rollId" }
	end
	local entry = activeRolls[player.UserId]
	if not entry or entry.rollId ~= rollId or not entry.pendingClash then
		return { ok = false, error = "No active clash for roll" }
	end
	local pc = entry.pendingClash
	local g = GuardiansConfig.ByAreaKey[pc.areaKey]
	if not g then
		return { ok = false, error = "Unknown guardian" }
	end
	local res = GuardianClashMath.SimulateTurnBattle(pc.playerPower, g.RequiredPower, pc.clashMult, turns)
	if not res.won then
```

- [ ] **Step 4: Run test to verify it passes**

Run: `lune run tests/test_guardian_roll.luau`
Expected: `ALL GUARDIAN ROLL TESTS PASSED`

- [ ] **Step 5: Commit**

```bash
git add src/ServerScriptService/RollService.luau tests/test_guardian_roll.luau
git commit -m "feat: verify turn-based boss fight replay in RollService"
```

---

### Task 4: Rebuilt Boss Fight UI (`GuardianClashUI`)

**Files:**
- Modify: `src/StarterPlayer/StarterPlayerScripts/Client/GuardianClashUI.luau`
- Test: `tests/test_client_compile.luau`

**Interfaces:**
- Consumes: `UIStyle` (`Corner`, `Stroke`), `ReplicatedStorage.ZoneBosses` / `Animals` (for Boss intro `ViewportFrame`), `Players.LocalPlayer` (for Player avatar intro `ViewportFrame`).
- Produces: `GuardianClashUI.Create() -> ClashUIHandle` with methods:
  - `ShowSplitIntro(playerName: string, bossName: string, modelName: string, recommendedText: string, onSkip: () -> ())`
  - `OpenCurtain(duration: number)`
  - `ShowBattleHud(playerName: string, playerMaxHp: number, bossName: string, bossMaxHp: number)`
  - `SetPlayerHp(current: number, maxHp: number)`
  - `SetBossHp(current: number, maxHp: number)`
  - `ShowTimingBar(onLock: () -> ())`
  - `UpdateTimingBar(barPos: number, previewDamage: number)`
  - `HideTimingBar()`
  - `ShowBonusRing(targetDeg: number, onStrike: () -> ())`
  - `UpdateBonusRing(needleDeg: number, remainingSec: number, maxSec: number)`
  - `HideBonusRing()`
  - `SpawnHitPopup(text: string, color: Color3?, isBig: boolean?)`
  - `SetDangerVignette(alpha: number)`
  - `ShowSkipButton(onSkip: () -> ())`
  - `HideSkipButton()`
  - `ShowRewardCard(bossName: string, buffText: string, autoEquipped: boolean, onContinue: () -> ())`
  - `ShowOutcomeBanner(text: string, color: Color3, subText: string?)`
  - `Destroy()`

- [ ] **Step 1: Rewrite `src/StarterPlayer/StarterPlayerScripts/Client/GuardianClashUI.luau`**

Implement the clean, modular UI controller matching the spec:
1. **Blue/Red Diagonal Split Intro (`ShowSplitIntro` + `OpenCurtain`):**
   - Full-screen `SplitIntro` container (`ZIndex = 200`).
   - Left blue panel (`#2A75E8`) clipped diagonally (`Position = UDim2.fromScale(-0.08, -0.1)`, `Size = UDim2.fromScale(0.62, 1.2)`, `Rotation = 10` or angled divider mask) with `ViewportFrame` of cloned LocalPlayer character + bold outlined `DisplayName` at bottom-left.
   - Right red panel (`#D93838`) on the right half with `ViewportFrame` of cloned Boss model (`ZoneBosses`/`Animals`) + bold outlined `BossName` + gold `Recommended <Power>` badge at bottom-right.
   - Center angled white slash (`Rotation = 12°`) + pulsing gold `VS` badge.
   - Click anywhere / Space skips hold; `OpenCurtain(duration)` tweens left panel to `X = -1.1` and right panel to `X = 1.15` (`Quint.Out`) and fades out the slash + `VS` badge.
2. **Top VS HP Bar HUD (`ShowBattleHud`, `SetPlayerHp`, `SetBossHp`):**
   - Centered container at `Position = UDim2.new(0.5, 0, 0, 64)`, `AnchorPoint = Vector2.new(0.5, 0)`, `Size = UDim2.new(0, 680, 0, 56)`.
   - Left green HP bar (`PlayerName` above, `current / max` centered inside, white trail frame behind green fill).
   - Center bold gold `VS`.
   - Right red HP bar (`BossName` above, `current / max` centered inside, white trail frame behind red fill).
3. **Vertical Moving Timing Bar (`ShowTimingBar`, `UpdateTimingBar`, `HideTimingBar`):**
   - Anchored right-center (`Position = UDim2.new(1, -110, 0.52, 0)`).
   - Rounded dark-outlined vertical pill (`Size = UDim2.new(0, 54, 0, 260)`) with 5 colored segments from bottom to top: Red, Orange, Yellow, Light Green, Bright Green.
   - White horizontal cursor pill (`Size = UDim2.new(0, 74, 0, 18)`) positioned at `Y = 1 - barPos`.
   - Floating `+<previewDamage>` label to the right/left of the cursor and bold `TAP TO ATTACK!` label below.
   - Invisible full-screen click catcher + `UserInputService` `Space` key listener calls `onLock()` once per turn.
4. **Circular Bonus Timing Ring (`ShowBonusRing`, `UpdateBonusRing`, `HideBonusRing`):**
   - Anchored right-center (`Position = UDim2.new(1, -135, 0.52, 0)`).
   - Dark circular ring frame (`148x148` with `UICorner(1, 0)` + thick border + inner circle cutout + center hand/fist icon).
   - Target zone ticks placed around the perimeter at `targetDeg` (white outer ticks ±28°, bright gold center ticks ±12°).
   - Rotating needle container (`Rotation = needleDeg`) with a bright white pointer bar on the rim.
   - Countdown bar underneath (`1.6s` numeric label + shrinking orange-gold fill) and bottom-center green **`STRIKE!`** button (`Size = UDim2.new(0, 220, 0, 64)`), plus anywhere-click / `Space` binding.
5. **Popups, Vignette, Outcome Banner & Reward Card:**
   - `SpawnHitPopup` floats upward and fades out.
   - `ShowRewardCard` displays `NEW SURF BUDDY!`, boss name, buff pills, optional `AUTO-EQUIPPED!` badge, and `CONTINUE` button.

- [ ] **Step 2: Run client compile & shim test**

Run: `lune run tests/test_client_compile.luau`
Expected: PASS (no syntax or strict type/shim errors in `GuardianClashUI.luau`).

- [ ] **Step 3: Commit**

```bash
git add src/StarterPlayer/StarterPlayerScripts/Client/GuardianClashUI.luau
git commit -m "feat: rebuild GuardianClashUI with split intro, top VS HUD, timing bar, and bonus ring"
```

---

### Task 5: Turn-Based Director, Placeholder Animations & Cutscenes (`GuardianFightDirector`)

**Files:**
- Modify: `src/StarterPlayer/StarterPlayerScripts/Client/GuardianFightDirector.luau`
- Test: `tests/test_client_compile.luau`, `tests/test_guardian_clash.luau`, `tests/test_guardian_fight_math.luau`, `tests/test_guardian_roll.luau`

**Interfaces:**
- Consumes:
  - `GuardianClashMath.ComputeBattleStats`, `BarMultiplier`, `BonusMultiplier`, `ComputeTurnDamage` (Task 1)
  - `GuardianFightMath.TimingBarPosition`, `BonusRingAngle`, `EvaluateBonusHit`, `DefeatSpiralSample`, `Knockback`, `ArenaLayout` (Task 2)
  - `RollService.ResolveClash` via `Roll_ResolveGuardianClash:InvokeServer(rollId, turns)` (Task 3)
  - `GuardianClashUI.Create()` handle methods (Task 4)
- Produces: `GuardianFightDirector.Run(...)` keeping the exact signature called by `RollController.luau`.

- [ ] **Step 1: Refactor `src/StarterPlayer/StarterPlayerScripts/Client/GuardianFightDirector.luau`**

Implement the complete new flow with clean helper functions for each placeholder animation:
1. **Stage Setup & Split Intro Curtain:**
   - Call `ui:ShowSplitIntro(playerName, guardianName, modelName, bossPowerText, onSkip)`.
   - Spawn `BattleArenaStage`, spawn `BossRigAnimator` on `bossPadPos`, hide `eggVisual` and `surfMount` offscreen during battle, position `LocalPlayer.Character` (`HumanoidRootPart`) anchored on `playerPadPos` facing `bossPadPos`, and keep `surfBuddies` flanking `playerPadPos`.
   - Hold for `SPLIT_INTRO_FIRST_DURATION` (1.1s) or `SPLIT_INTRO_REMATCH_DURATION` (0.7s) unless skipped.
   - Set camera to over-the-shoulder battle angle behind player looking at boss (`FOV = 54`), then call `ui:OpenCurtain(GuardianFightMath.CURTAIN_OPEN_DURATION)` while stepping boss idle.
2. **Turn-Based Loop (`while playerHp > 0 and bossHp > 0 and #turns < MAX_TURNS`):**
   - **Player Turn — Vertical Bar:**
     - `ui:ShowTimingBar(onLock)` and loop on `RenderStepped` updating `barPos = GuardianFightMath.TimingBarPosition(elapsed)` and `previewDmg = GuardianClashMath.ComputeTurnDamage(stats.baseAttack, barPos, "none")` until locked or `TIMING_BAR_TIMEOUT`.
     - Lock `barPos`, hide timing bar.
   - **Player Turn — Windup + Circular Bonus Ring:**
     - Pick randomized `targetDeg = math.random(60, 300)`, `startAngleDeg = (targetDeg + 180) % 360`.
     - Play player charge windup pose (lean back `-12°` pitch + pulsing ground aura ring colored red/yellow/green by `barPos`).
     - `ui:ShowBonusRing(targetDeg, onStrike)` and loop up to `BONUS_RING_DURATION` (`1.6s`), updating `needleDeg = GuardianFightMath.BonusRingAngle(elapsed, startAngleDeg)` and countdown bar.
     - On click/timeout: `bonus = if clicked then GuardianFightMath.EvaluateBonusHit(needleDeg, targetDeg) else "none"`.
     - Hide bonus ring; record `{ bar = barPos, bonus = bonus }` in `turns`.
   - **Placeholder Animation — Player Attack (`playPlayerAttack`):**
     - Dash player avatar forward to boss (`0.16s`, `+25°` tilt), surf buddies hop.
     - Compute `dmg = GuardianClashMath.ComputeTurnDamage(stats.baseAttack, barPos, bonus)`.
     - Subtract from `bossHp`, call `ui:SetBossHp(bossHp, stats.bossMaxHp)`.
     - Spawn impact shockwave + burst + `ui:SpawnHitPopup("-" .. NumberFormat.Format(dmg), popupColor, bonus ~= "none")`.
     - If `bonus == "perfect"` or `"great"`: spawn bonus callout (`"PERFECT! +50%"` / `"GREAT! +25%"`), `0.07s` hit-stop, golden rays, stronger shake + FOV kick.
     - Trigger boss `FlashHit` + `Recoil` gesture + `2.5`-stud knockback hop.
     - Return player avatar to `playerPadPos` (`0.22s`).
   - **Win Check:** If `bossHp <= 0`, break out of loop immediately.
   - **Opponent Turn (`playBossAttack`):**
     - `0.4s` beat, show `"BOSS ATTACKS!"` popup.
     - Telegraph (`0.35s`): `boss:TriggerGesture("Attack", 0.5)` + red `FlashHit` + expanding red ground ring.
     - Strike (`0.20s` lunge + `0.25s` return): boss lunges forward, red ground shockwave hits player pad, subtract `stats.bossDamage` from `playerHp`, `ui:SetPlayerHp(playerHp, stats.playerMaxHp)`, `ui:SpawnHitPopup("-" .. stats.bossDamage, red)`, camera shake + red danger vignette, player avatar recoils `2` studs backward.
3. **Server Verification:**
   - `ResolveClashRF:InvokeServer(rollId, turns)`.
4. **Defeat Cutscene (`playBossDefeatCutscene`, when `finalRes.won == true`):**
   - `0.12s` hit-stop with camera zoom (`FOV 54 -> 46`).
   - `0.55s` KO Stagger: boss shakes, pitches `-25°`, flashes white twice, smoke bursts, **`KO!`** banner.
   - `0.95s` Spiral Pop: sample `GuardianFightMath.DefeatSpiralSample(u)` to lift, spin, shrink, and fade boss, ending with bright starburst shockwave + celebratory burst.
5. **Reward Cutscene (after Defeat Cutscene):**
   - If `finalRes.newlyDefeated == true`: spawn `miniBoss` (`5` studs tall) hopping joyfully at center stage with golden radial rays, call `ui:ShowRewardCard(guardianName, buffText, finalRes.autoEquipped == true, onContinue)` and wait up to `REWARD_SHOWCASE_DURATION` (`2.4s`) or until `CONTINUE` clicked.
   - Else (rematch): `ui:ShowOutcomeBanner("GATE CLEARED!", green, guardianName .. " defeated!")` for `0.9s`.
6. **Lose Sequence (when `finalRes.won ~= true`):**
   - Boss Roar + heavy slam, player avatar knockback arc (`GuardianFightMath.Knockback`), `ui:ShowOutcomeBanner("DEFEATED!", red, "Train Power or hit Perfect timing!")` for `1.2s`.
7. **Cleanup & Restore:**
   - Restore player character CFrame & `Anchored = false`, restore `eggVisual` and `surfMount` to `gatePos`, restore `cam.FieldOfView`, destroy arena, boss, miniBoss, and UI cleanly inside `cleanup()` even on error.

- [ ] **Step 2: Run the entire headless Luau test suite**

Run:
```bash
lune run tests/test_guardian_clash.luau
lune run tests/test_guardian_fight_math.luau
lune run tests/test_guardian_roll.luau
lune run tests/test_client_compile.luau
```
Expected: All 4 test files PASS with exit code 0.

- [ ] **Step 3: Commit**

```bash
git add src/StarterPlayer/StarterPlayerScripts/Client/GuardianFightDirector.luau
git commit -m "feat: implement turn-based boss fight director, placeholder animations, and cutscenes"
```

---

## Plan Self-Review Checklist
- Every spec requirement (Blue/Red diagonal split curtain intro, Top VS HP bars below topbar, Player-first vertical moving bar, Circular bonus ring during attack windup, Opponent turn, ~20–25% skill bridge, Server turn-log replay, Procedural placeholder attack & defeat animations, Reward cutscene) maps directly to Tasks 1–5.
- All function names and signatures are consistent across Tasks 1–5 (`ComputeBattleStats`, `BarMultiplier`, `BonusMultiplier`, `ComputeTurnDamage`, `SimulateTurnBattle`, `TimingBarPosition`, `BonusRingAngle`, `EvaluateBonusHit`, `DefeatSpiralSample`, `ShowSplitIntro`, `OpenCurtain`, `ShowBattleHud`, `ShowTimingBar`, `ShowBonusRing`, `ShowRewardCard`).
- `GuardianFightDirector.Run` preserves its signature for `RollController.luau`.
