# Boss Fight UI, Defeat VFX/SFX & Pet Unlock Celebration Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Upgrade the Guardian Boss Fight UI to align with the game's `UIStyle` cartoon visual language and deliver a skippable 4–5s cinematic KO Shatter → Golden Orb Drop → Spotlight Pedestal Pet Hatch → Orbiting 3D Pet Showcase with layered SFX and procedural VFX.

**Architecture:** Isolate boss-specific 3D VFX and layered SFX into two self-cleaning client modules (`BossFightVFX.luau` and `BossFightSFX.luau`), add pure deterministic animation math to `GuardianFightMath.luau`, restyle `GuardianClashUI.luau` using `UIStyle` primitives (studs, stripes, shine, sunrays, glossy gradients, portrait medallions, lower-screen reward card), and orchestrate the full sequence in `GuardianFightDirector.luau` with guaranteed skip and cleanup safety.

**Tech Stack:** Luau (`--!strict`), Roblox Studio client APIs (`TweenService`, `RunService`, `Workspace`, `Players`), `UIStyle.luau`, `ClientAudio.luau`, `SoundsConfig.luau`, `lune` headless Luau test runner (`tests/luau_test_runner.luau`).

## Global Constraints

- Zero literal `rbxassetid://` strings in any file under `src/StarterPlayer/StarterPlayerScripts/Client/` (enforced by `tests/test_client_compile.luau`). Use `rbxasset://textures/particles/...` for procedural particles, `UIStyle` / `IconImages` for UI assets, and `ClientAudio.PlaySound` + `SoundsConfig` names for sounds.
- All files must use `--!strict` and compile cleanly with `@lune/luau`.
- Every temporary 3D instance created during boss fight VFX must live under a single owned `Folder` and be destroyed by `vfx:Cleanup()` on exit, skip, or error.
- Every delayed SFX callback must check a session cancel token so `sfx:Cancel()` immediately silences any scheduled chimes on skip or exit.
- `isLowGraphics == true` scales particle burst counts to ~35% and skips background celebration fireworks during the showcase.
- `ScreenGui` Top VS HUD stays anchored safely below Roblox's topbar inset (`Y = 64px`).

---

### Task 1: Pure Defeat & Showcase Math Helpers (`GuardianFightMath.luau`)

**Files:**
- Modify: `src/ReplicatedStorage/Shared/GuardianFightMath.luau:280-333`
- Test: `tests/test_guardian_clash.luau`

**Interfaces:**
- Produces:
  - `GuardianFightMath.ORB_DROP_DURATION = 0.75`
  - `GuardianFightMath.ORB_HATCH_DURATION = 0.50`
  - `GuardianFightMath.PET_POPIN_DURATION = 0.35`
  - `GuardianFightMath.OrbDropSample(alpha: number, startPos: Vector3, padPos: Vector3): { pos: Vector3, bounceIndex: number }`
  - `GuardianFightMath.PetPopScale(alpha: number): number`
  - `GuardianFightMath.ShowcaseOrbitCamera(elapsed: number, padPos: Vector3, baseCamPos: Vector3): (Vector3, Vector3)`

- [ ] **Step 1: Write the failing unit tests in `tests/test_guardian_clash.luau`**

Append tests for `OrbDropSample`, `PetPopScale`, and `ShowcaseOrbitCamera` to `tests/test_guardian_clash.luau`:

```lua
-- 6. Defeat & Pet Showcase math helpers (GuardianFightMath)
local GuardianFightMath = Runner.loadLuau("src/ReplicatedStorage/Shared/GuardianFightMath.luau")

assert(GuardianFightMath.ORB_DROP_DURATION > 0, "ORB_DROP_DURATION should be positive")
assert(GuardianFightMath.ORB_HATCH_DURATION > 0, "ORB_HATCH_DURATION should be positive")
assert(GuardianFightMath.PET_POPIN_DURATION > 0, "PET_POPIN_DURATION should be positive")

local startP = Vector3.new(10, 4014, -12)
local padP = Vector3.new(10, 4000.2, -12)
local orbStart = GuardianFightMath.OrbDropSample(0, startP, padP)
local orbMid = GuardianFightMath.OrbDropSample(0.65, startP, padP)
local orbEnd = GuardianFightMath.OrbDropSample(1, startP, padP)
assert(math.abs(orbStart.pos.Y - startP.Y) < 0.1, "Orb starts at burstPos height")
assert(orbMid.pos.Y > padP.Y + 0.5, "Orb bounces above pad during mid-drop")
assert(orbMid.bounceIndex >= 1, "Orb registers bounce after first impact")
assert(math.abs(orbEnd.pos.Y - (padP.Y + 1.5)) < 0.2, "Orb settles at hover height above pad")
assert(orbEnd.bounceIndex == 2, "Orb completes 2 bounces by alpha = 1")

local pop0 = GuardianFightMath.PetPopScale(0)
local popMid = GuardianFightMath.PetPopScale(0.62)
local popEnd = GuardianFightMath.PetPopScale(1)
assert(pop0 <= 0.25, "PetPopScale starts small")
assert(popMid > 1.05, "PetPopScale overshoots > 1.0 for juicy spring pop")
assert(math.abs(popEnd - 1.0) < 1e-3, "PetPopScale settles at 1.0")

local baseCam = Vector3.new(-3, 4006.5, 6)
local camPos0, lookPos0 = GuardianFightMath.ShowcaseOrbitCamera(0, padP, baseCam)
local camPos1, lookPos1 = GuardianFightMath.ShowcaseOrbitCamera(1.2, padP, baseCam)
assert((camPos0 - baseCam).Magnitude < 0.5, "Orbit starts near baseCamPos")
assert((camPos1 - camPos0).Magnitude > 1.0, "Orbit moves camera smoothly over time")
assert(lookPos0.Y < padP.Y + 2.5 and lookPos1.Y < padP.Y + 2.5, "Look target frames pet cleanly above lower reward card")
```

- [ ] **Step 2: Run test to verify it fails**

Run: `lune run tests/test_guardian_clash.luau`
Expected: FAIL because `ORB_DROP_DURATION` / `OrbDropSample` / `PetPopScale` / `ShowcaseOrbitCamera` are nil.

- [ ] **Step 3: Implement the math helpers in `src/ReplicatedStorage/Shared/GuardianFightMath.luau`**

Add before `return GuardianFightMath`:

```lua
GuardianFightMath.ORB_DROP_DURATION = 0.75
GuardianFightMath.ORB_HATCH_DURATION = 0.50
GuardianFightMath.PET_POPIN_DURATION = 0.35

export type OrbDropResult = {
	pos: Vector3,
	bounceIndex: number,
}

-- Golden orb arcs from burstPos down onto padPos with 2 diminishing bounces,
-- settling at padPos + (0, 1.5, 0) ready to hatch.
function GuardianFightMath.OrbDropSample(alpha: number, startPos: Vector3, padPos: Vector3): OrbDropResult
	local a = math.clamp(alpha, 0, 1)
	local restPos = padPos + Vector3.new(0, 1.5, 0)
	local horiz = Vector3.new(
		startPos.X + (restPos.X - startPos.X) * smoothstep(math.min(a / 0.48, 1)),
		0,
		startPos.Z + (restPos.Z - startPos.Z) * smoothstep(math.min(a / 0.48, 1))
	)
	local y: number
	local bounceIndex = 0
	if a < 0.48 then
		-- Initial drop onto pad
		local u = a / 0.48
		local fall = u * u
		y = startPos.Y + (padPos.Y + 0.9 - startPos.Y) * fall
		bounceIndex = 0
	elseif a < 0.78 then
		-- First big bounce
		local u = (a - 0.48) / 0.30
		y = (padPos.Y + 0.9) + math.sin(u * math.pi) * 5.2
		bounceIndex = 1
	else
		-- Second smaller hop settling to restPos.Y
		local u = (a - 0.78) / 0.22
		local baseH = (padPos.Y + 0.9) + (restPos.Y - (padPos.Y + 0.9)) * u
		y = baseH + math.sin(u * math.pi) * 2.1
		bounceIndex = 2
	end
	return {
		pos = Vector3.new(horiz.X, y, horiz.Z),
		bounceIndex = bounceIndex,
	}
end

-- Squash-and-stretch spring scale curve (0.2 -> 1.18 overshoot -> 1.0).
function GuardianFightMath.PetPopScale(alpha: number): number
	local a = math.clamp(alpha, 0, 1)
	if a <= 0 then
		return 0.2
	elseif a >= 1 then
		return 1.0
	elseif a < 0.65 then
		local u = a / 0.65
		local easeOut = 1 - (1 - u) * (1 - u)
		return 0.2 + 0.98 * easeOut
	else
		local u = (a - 0.65) / 0.35
		return 1.18 - 0.18 * smoothstep(u)
	end
end

-- Gentle +/-18 deg horizontal orbit around padPos, aiming slightly lower so
-- the 3D pet sits in the upper-center viewport above the lower reward card.
function GuardianFightMath.ShowcaseOrbitCamera(elapsed: number, padPos: Vector3, baseCamPos: Vector3): (Vector3, Vector3)
	local offset = baseCamPos - padPos
	local angle = math.sin(math.max(0, elapsed) * 0.95) * math.rad(18)
	local c = math.cos(angle)
	local s = math.sin(angle)
	local rx = offset.X * c - offset.Z * s
	local rz = offset.X * s + offset.Z * c
	local camPos = Vector3.new(padPos.X + rx, baseCamPos.Y + math.sin(elapsed * 1.4) * 0.25, padPos.Z + rz)
	local lookPos = padPos + Vector3.new(0, 1.35, 0)
	return camPos, lookPos
end
```

- [ ] **Step 4: Run test to verify it passes**

Run: `lune run tests/test_guardian_clash.luau`
Expected: `ALL GUARDIAN CLASH TESTS PASSED`

- [ ] **Step 5: Commit**

```bash
git add src/ReplicatedStorage/Shared/GuardianFightMath.luau tests/test_guardian_clash.luau
git commit -m "feat(boss): add orb drop, pet pop-in, and showcase orbit math helpers"
```

---

### Task 2: Layered Boss Audio Choreographer (`BossFightSFX.luau`)

**Files:**
- Create: `src/StarterPlayer/StarterPlayerScripts/Client/BossFightSFX.luau`
- Modify: `tests/test_client_compile.luau`

**Interfaces:**
- Consumes: `ClientAudio.PlaySound(name: string, volumeOverride: number?, pitchOverride: number?, startPosition: number?)`
- Produces:
  - `BossFightSFX.Create(): SfxSession`
  - `SfxSession:PlayUiLock(barPos: number)`
  - `SfxSession:PlayUiHitBonus(bonus: string)`
  - `SfxSession:PlayKoImpact()`
  - `SfxSession:PlayStaggerTick(stepIndex: number)`
  - `SfxSession:PlaySpiralRiser()`
  - `SfxSession:PlaySupernovaShatter()`
  - `SfxSession:PlayOrbBounce(bounceIndex: number)`
  - `SfxSession:PlayPetHatchBurst()`
  - `SfxSession:PlayPetUnlockFanfare()`
  - `SfxSession:PlayGateClearedFanfare()`
  - `SfxSession:PlayFireworkPop()`
  - `SfxSession:Cancel()`

- [ ] **Step 1: Add `BossFightSFX.luau` to `CLIENT_FILES` and unit tests in `tests/test_client_compile.luau`**

Add `"BossFightSFX.luau"` to `CLIENT_FILES` in `tests/test_client_compile.luau`, and add a unit test block verifying `BossFightSFX.Create()`, layered calls, and `Cancel()` suppressing delayed chimes:

```lua
-- 11. Unit-test BossFightSFX layered cues & Cancel()
local playedSfx: { { name: string, vol: number?, pitch: number? } } = {}
local scheduledFns: { () -> () } = {}
local mockAudioForBoss = {
	PlaySound = function(name: string, vol: number?, pitch: number?)
		table.insert(playedSfx, { name = name, vol = vol, pitch = pitch })
	end,
}
local BossFightSFX = Runner.loadLuau(CLIENT_DIR .. "/BossFightSFX.luau", {
	task = {
		delay = function(_sec: number, fn: () -> ())
			table.insert(scheduledFns, fn)
		end,
	},
	script = {
		Parent = {
			WaitForChild = function(_, name: string)
				if name == "ClientAudio" then
					return { _mod = mockAudioForBoss }
				end
				return nil
			end,
		},
	},
	require = function(target: any)
		if typeof(target) == "table" and target._mod ~= nil then
			return target._mod
		end
		error("Unexpected require: " .. tostring(target))
	end,
})

local sfx = BossFightSFX.Create()
sfx:PlayKoImpact()
Runner.assertTrue(#playedSfx >= 2, "PlayKoImpact plays layered sounds")

local beforeFanfare = #playedSfx
local beforeScheduled = #scheduledFns
sfx:PlayPetUnlockFanfare()
Runner.assertTrue(#playedSfx > beforeFanfare, "PlayPetUnlockFanfare plays immediate chord")
Runner.assertTrue(#scheduledFns > beforeScheduled, "PlayPetUnlockFanfare schedules ascending chimes")

-- Cancelling must suppress all queued delayed chimes
local countBeforeCancel = #playedSfx
sfx:Cancel()
for _, fn in ipairs(scheduledFns) do
	fn()
end
Runner.assertEq(#playedSfx, countBeforeCancel, "Cancel() suppresses all scheduled delayed chimes")
```

- [ ] **Step 2: Run test to verify it fails**

Run: `lune run tests/test_client_compile.luau`
Expected: FAIL with `Missing client file: src/StarterPlayer/StarterPlayerScripts/Client/BossFightSFX.luau`.

- [ ] **Step 3: Create `src/StarterPlayer/StarterPlayerScripts/Client/BossFightSFX.luau`**

```lua
--!strict
-- Layered procedural SFX choreographer for Guardian Boss Fights.
-- Wraps ClientAudio.PlaySound using SoundsConfig entries (no raw rbxassetid://)
-- and provides a cancellable session so skipping silences queued delayed chimes.

local ClientAudio = require(script.Parent:WaitForChild("ClientAudio"))

local BossFightSFX = {}

export type SfxSession = {
	PlayUiLock: (self: SfxSession, barPos: number) -> (),
	PlayUiHitBonus: (self: SfxSession, bonus: string) -> (),
	PlayKoImpact: (self: SfxSession) -> (),
	PlayStaggerTick: (self: SfxSession, stepIndex: number) -> (),
	PlaySpiralRiser: (self: SfxSession) -> (),
	PlaySupernovaShatter: (self: SfxSession) -> (),
	PlayOrbBounce: (self: SfxSession, bounceIndex: number) -> (),
	PlayPetHatchBurst: (self: SfxSession) -> (),
	PlayPetUnlockFanfare: (self: SfxSession) -> (),
	PlayGateClearedFanfare: (self: SfxSession) -> (),
	PlayFireworkPop: (self: SfxSession) -> (),
	Cancel: (self: SfxSession) -> (),
}

function BossFightSFX.Create(): SfxSession
	local token = 0

	local function playDelayed(delaySec: number, soundName: string, vol: number, pitch: number)
		local myToken = token
		task.delay(delaySec, function()
			if token ~= myToken then
				return
			end
			ClientAudio.PlaySound(soundName, vol, pitch)
		end)
	end

	local session = {} :: SfxSession

	function session:PlayUiLock(barPos: number)
		local p = math.clamp(barPos, 0, 1)
		ClientAudio.PlaySound("EggWobble", 0.5, 0.9 + p * 0.45)
		if p >= 0.85 then
			ClientAudio.PlaySound("TapBonusAppear", 0.45, 1.55)
		end
	end

	function session:PlayUiHitBonus(bonus: string)
		if bonus == "perfect" then
			ClientAudio.PlaySound("BassHit", 0.82, 1.24)
			ClientAudio.PlaySound("TapBonusClaim", 0.72, 1.4)
			playDelayed(0.06, "RewardShine", 0.55, 1.35)
		elseif bonus == "great" then
			ClientAudio.PlaySound("BassHit", 0.68, 1.1)
			ClientAudio.PlaySound("TapBonusClaim", 0.55, 1.2)
		else
			ClientAudio.PlaySound("BassHit", 0.54, 0.95)
		end
	end

	function session:PlayKoImpact()
		ClientAudio.PlaySound("BassHit", 0.92, 0.78)
		ClientAudio.PlaySound("LandingHard", 0.78, 0.72)
	end

	function session:PlayStaggerTick(stepIndex: number)
		local pitchBoost = math.clamp(stepIndex, 1, 4) * 0.12
		ClientAudio.PlaySound("EggCrack", 0.65, 0.72 + pitchBoost)
		ClientAudio.PlaySound("EggWobble", 0.45, 0.95 + pitchBoost)
	end

	function session:PlaySpiralRiser()
		ClientAudio.PlaySound("EggRiser", 0.8, 1.05)
		ClientAudio.PlaySound("SpinWhoosh", 0.65, 1.15)
	end

	function session:PlaySupernovaShatter()
		ClientAudio.PlaySound("EggBurst", 0.95, 1.05)
		ClientAudio.PlaySound("BassHit", 0.82, 0.92)
		playDelayed(0.08, "CoinBurst", 0.65, 1.12)
	end

	function session:PlayOrbBounce(bounceIndex: number)
		local idx = math.clamp(bounceIndex, 1, 3)
		ClientAudio.PlaySound("LuckTick", 0.55, 1.0 + idx * 0.18)
		ClientAudio.PlaySound("TapBonusAppear", 0.48, 1.25 + idx * 0.2)
	end

	function session:PlayPetHatchBurst()
		ClientAudio.PlaySound("EggBurst", 0.88, 1.22)
		ClientAudio.PlaySound("RareReveal", 0.9, 1.0)
	end

	function session:PlayPetUnlockFanfare()
		ClientAudio.PlaySound("LevelUp", 0.92, 1.0)
		ClientAudio.PlaySound("Reveal", 0.75, 1.05)
		playDelayed(0.12, "RewardShine", 0.72, 1.05)
		playDelayed(0.26, "TapBonusClaim", 0.68, 1.25)
		playDelayed(0.42, "CoinBurst", 0.72, 1.15)
		playDelayed(0.58, "RewardShine", 0.8, 1.38)
	end

	function session:PlayGateClearedFanfare()
		ClientAudio.PlaySound("LevelUp", 0.82, 1.06)
		playDelayed(0.14, "RewardShine", 0.75, 1.18)
		playDelayed(0.30, "CoinBurst", 0.62, 1.22)
	end

	function session:PlayFireworkPop()
		ClientAudio.PlaySound("TapBonusAppear", 0.32, 1.35 + math.random() * 0.45)
		playDelayed(0.05, "XpTick", 0.24, 1.2 + math.random() * 0.35)
	end

	function session:Cancel()
		token += 1
	end

	return session
end

return BossFightSFX
```

- [ ] **Step 4: Run test to verify it passes**

Run: `lune run tests/test_client_compile.luau`
Expected: `ALL CLIENT COMPILE & STATE TESTS PASSED`

- [ ] **Step 5: Commit**

```bash
git add src/StarterPlayer/StarterPlayerScripts/Client/BossFightSFX.luau tests/test_client_compile.luau
git commit -m "feat(boss): add layered cancellable BossFightSFX module"
```

---

### Task 3: Procedural 3D Boss Defeat & Pet Reveal VFX (`BossFightVFX.luau`)

**Files:**
- Create: `src/StarterPlayer/StarterPlayerScripts/Client/BossFightVFX.luau`
- Modify: `tests/test_client_compile.luau`

**Interfaces:**
- Produces:
  - `BossFightVFX.Create(isLowGraphics: boolean?): BossVfxHandle`
  - `BossVfxHandle:SpawnKoStaggerSparks(pos: Vector3, zoneColor: Color3)`
  - `BossVfxHandle:UpdateImplosionCore(pos: Vector3, alpha: number, zoneColor: Color3)`
  - `BossVfxHandle:ClearImplosionCore()`
  - `BossVfxHandle:SpawnSupernovaShatter(pos: Vector3, camPos: Vector3?, zoneColor: Color3)`
  - `BossVfxHandle:UpdateRewardOrb(pos: Vector3, scale: number, glowAlpha: number)`
  - `BossVfxHandle:ClearRewardOrb()`
  - `BossVfxHandle:SpawnOrbBounceRing(padPos: Vector3)`
  - `BossVfxHandle:StartPedestalSpotlight(padPos: Vector3, zoneColor: Color3)`
  - `BossVfxHandle:StepPedestalSpotlight(elapsed: number)`
  - `BossVfxHandle:SpawnPetHatchBurst(pos: Vector3, camPos: Vector3?, zoneColor: Color3)`
  - `BossVfxHandle:SpawnCelebrationFirework(padPos: Vector3, zoneColor: Color3)`
  - `BossVfxHandle:Cleanup()`

- [ ] **Step 1: Add `"BossFightVFX.luau"` to `CLIENT_FILES` in `tests/test_client_compile.luau`**

Add `"BossFightVFX.luau"` right after `"BossFightSFX.luau"` in `CLIENT_FILES`.

- [ ] **Step 2: Run test to verify it fails**

Run: `lune run tests/test_client_compile.luau`
Expected: FAIL with `Missing client file: src/StarterPlayer/StarterPlayerScripts/Client/BossFightVFX.luau`.

- [ ] **Step 3: Create `src/StarterPlayer/StarterPlayerScripts/Client/BossFightVFX.luau`**

Implement the self-cleaning 3D VFX handle:
- Creates a single `Folder` named `BossFightVFXTemp` in `Workspace`.
- All parts, shockwaves, radial rays, confetti/sparkle emitters, implosion core, golden reward orb (with sparkle trail), and spotlight pedestal (translucent neon beam + dual rotating halo rings) are parented inside that folder.
- Particle counts scale down by `0.35` when `isLowGraphics == true`, and `SpawnCelebrationFirework` returns immediately on low graphics.
- `Cleanup()` destroys the folder and clears all references.

```lua
--!strict
-- Self-cleaning procedural 3D VFX helper for Guardian Boss Defeat & Pet Reveal.
-- Every temporary Part/Emitter lives inside a single Workspace Folder so
-- Cleanup() is guaranteed to leave zero orphan instances on skip, exit, or error.

local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local BossFightVFX = {}

local SPARKLES = "rbxasset://textures/particles/sparkles_main.dds"
local SMOKE = "rbxasset://textures/particles/smoke_main.dds"

local COLOR_GOLD = Color3.fromRGB(255, 215, 65)
local COLOR_WHITE = Color3.new(1, 1, 1)
local CONFETTI_COLORS: { Color3 } = {
	Color3.fromRGB(255, 220, 65),
	Color3.fromRGB(96, 205, 255),
	Color3.fromRGB(152, 246, 72),
	Color3.fromRGB(255, 110, 210),
	Color3.fromRGB(255, 145, 55),
}

export type BossVfxHandle = {
	SpawnKoStaggerSparks: (self: BossVfxHandle, pos: Vector3, zoneColor: Color3) -> (),
	UpdateImplosionCore: (self: BossVfxHandle, pos: Vector3, alpha: number, zoneColor: Color3) -> (),
	ClearImplosionCore: (self: BossVfxHandle) -> (),
	SpawnSupernovaShatter: (self: BossVfxHandle, pos: Vector3, camPos: Vector3?, zoneColor: Color3) -> (),
	UpdateRewardOrb: (self: BossVfxHandle, pos: Vector3, scale: number, glowAlpha: number) -> (),
	ClearRewardOrb: (self: BossVfxHandle) -> (),
	SpawnOrbBounceRing: (self: BossVfxHandle, padPos: Vector3) -> (),
	StartPedestalSpotlight: (self: BossVfxHandle, padPos: Vector3, zoneColor: Color3) -> (),
	StepPedestalSpotlight: (self: BossVfxHandle, elapsed: number) -> (),
	SpawnPetHatchBurst: (self: BossVfxHandle, pos: Vector3, camPos: Vector3?, zoneColor: Color3) -> (),
	SpawnCelebrationFirework: (self: BossVfxHandle, padPos: Vector3, zoneColor: Color3) -> (),
	Cleanup: (self: BossVfxHandle) -> (),
}

local function makeFxPart(parent: Instance, name: string, shape: Enum.PartType?): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	if shape then
		part.Shape = shape
	end
	part.Parent = parent
	return part
end

local function destroyLater(inst: Instance, sec: number)
	task.delay(sec, function()
		if inst.Parent then
			inst:Destroy()
		end
	end)
end

function BossFightVFX.Create(isLowGraphics: boolean?): BossVfxHandle
	local lowGfx = isLowGraphics == true
	local cleaned = false

	local folder = Instance.new("Folder")
	folder.Name = "BossFightVFXTemp"
	folder.Parent = Workspace

	local implosionCore: Part? = nil
	local rewardOrb: Part? = nil
	local rewardOrbHalo: Part? = nil
	local pedestalBeam: Part? = nil
	local pedestalRingInner: Part? = nil
	local pedestalRingOuter: Part? = nil
	local pedestalPadPos: Vector3? = nil

	local function scaledCount(baseCount: number): number
		if lowGfx then
			return math.max(4, math.floor(baseCount * 0.35 + 0.5))
		end
		return baseCount
	end

	local function emitBurst(
		pos: Vector3,
		count: number,
		colorSeq: ColorSequence,
		speed: NumberRange,
		lifetime: NumberRange,
		sizeSeq: NumberSequence?,
		texture: string?,
		accel: Vector3?,
		drag: number?,
		lightEmission: number?
	)
		if cleaned or not folder.Parent then
			return
		end
		local host = makeFxPart(folder, "BurstHost")
		host.Transparency = 1
		host.Size = Vector3.new(1, 1, 1)
		host.Position = pos

		local emitter = Instance.new("ParticleEmitter")
		emitter.Texture = texture or SPARKLES
		emitter.Color = colorSeq
		emitter.Size = sizeSeq
			or NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.2),
				NumberSequenceKeypoint.new(0.25, 1.35),
				NumberSequenceKeypoint.new(1, 0),
			})
		emitter.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0),
			NumberSequenceKeypoint.new(0.75, 0.2),
			NumberSequenceKeypoint.new(1, 1),
		})
		emitter.Lifetime = lifetime
		emitter.Speed = speed
		emitter.SpreadAngle = Vector2.new(180, 180)
		emitter.Acceleration = accel or Vector3.zero
		emitter.Drag = drag or 1.2
		emitter.LightEmission = if lightEmission ~= nil then lightEmission else 1
		emitter.Rotation = NumberRange.new(0, 360)
		emitter.RotSpeed = NumberRange.new(-160, 160)
		emitter.Rate = 0
		emitter.Parent = host
		emitter:Emit(scaledCount(count))

		destroyLater(host, lifetime.Max + 0.4)
	end

	local function spawnShockwave(pos: Vector3, color: Color3, radius: number, duration: number, flatGround: boolean?)
		if cleaned or not folder.Parent then
			return
		end
		local ring = makeFxPart(folder, "ShockwaveRing", Enum.PartType.Cylinder)
		ring.Material = Enum.Material.Neon
		ring.Color = color
		ring.Transparency = 0.12
		ring.Size = Vector3.new(0.26, 2, 2)
		if flatGround then
			ring.CFrame = CFrame.new(pos + Vector3.new(0, 0.14, 0)) * CFrame.Angles(0, 0, math.pi * 0.5)
		else
			ring.CFrame = CFrame.new(pos) * CFrame.Angles(0, math.pi * 0.5, 0)
		end
		TweenService:Create(ring, TweenInfo.new(duration, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {
			Transparency = 1,
			Size = Vector3.new(0.26, radius * 2, radius * 2),
		}):Play()
		destroyLater(ring, duration + 0.1)
	end

	local function spawnRays(pos: Vector3, camPos: Vector3?, color: Color3, rayCount: number, length: number, duration: number)
		if cleaned or not folder.Parent then
			return
		end
		local count = if lowGfx then math.max(5, math.floor(rayCount * 0.5)) else rayCount
		local lookTarget = camPos or (pos + Vector3.new(0, 0, 10))
		local baseCF = CFrame.lookAt(pos, lookTarget)
		for i = 1, count do
			local angle = (i / count) * math.pi * 2
			local ray = makeFxPart(folder, "GodRay")
			ray.Material = Enum.Material.Neon
			ray.Color = if i % 2 == 0 then COLOR_WHITE else color
			ray.Transparency = 0.18
			ray.Size = Vector3.new(0.42, 0.5, 0.16)
			local rayCF = baseCF * CFrame.Angles(0, 0, angle)
			ray.CFrame = rayCF * CFrame.new(0, 1.0, 0)
			TweenService:Create(ray, TweenInfo.new(duration, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {
				Size = Vector3.new(0.18, length, 0.12),
				CFrame = rayCF * CFrame.new(0, length * 0.55, 0),
				Transparency = 1,
			}):Play()
			destroyLater(ray, duration + 0.1)
		end
	end

	local handle = {} :: BossVfxHandle

	function handle:SpawnKoStaggerSparks(pos: Vector3, zoneColor: Color3)
		emitBurst(
			pos,
			22,
			ColorSequence.new(COLOR_WHITE, COLOR_GOLD),
			NumberRange.new(10, 22),
			NumberRange.new(0.3, 0.65),
			nil,
			SPARKLES,
			Vector3.new(0, 6, 0),
			1.5,
			1
		)
		emitBurst(
			pos,
			14,
			ColorSequence.new(Color3.fromRGB(245, 245, 250), zoneColor),
			NumberRange.new(5, 13),
			NumberRange.new(0.35, 0.7),
			NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.6),
				NumberSequenceKeypoint.new(0.5, 1.8),
				NumberSequenceKeypoint.new(1, 0.2),
			}),
			SMOKE,
			Vector3.new(0, 5, 0),
			2,
			0.2
		)
	end

	function handle:UpdateImplosionCore(pos: Vector3, alpha: number, zoneColor: Color3)
		if cleaned or not folder.Parent then
			return
		end
		if not (implosionCore and implosionCore.Parent) then
			local core = makeFxPart(folder, "ImplosionCore", Enum.PartType.Ball)
			core.Material = Enum.Material.Neon
			core.Color = COLOR_GOLD
			core.Transparency = 0.35
			implosionCore = core
		end
		local core = implosionCore :: Part
		local a = math.clamp(alpha, 0, 1)
		-- Swells to peak around 0.72 then compresses tightly right before supernova
		local dia = if a < 0.75
			then (1.2 + 4.8 * (a / 0.75))
			else (6.0 - 4.2 * ((a - 0.75) / 0.25))
		core.Size = Vector3.new(dia, dia, dia)
		core.Position = pos
		core.Color = zoneColor:Lerp(COLOR_WHITE, a)
		core.Transparency = 0.45 * (1 - a)
	end

	function handle:ClearImplosionCore()
		if implosionCore and implosionCore.Parent then
			implosionCore:Destroy()
		end
		implosionCore = nil
	end

	function handle:SpawnSupernovaShatter(pos: Vector3, camPos: Vector3?, zoneColor: Color3)
		handle:ClearImplosionCore()
		spawnShockwave(pos, COLOR_GOLD, 32, 0.58, false)
		spawnShockwave(pos, zoneColor, 24, 0.46, true)
		spawnRays(pos, camPos, COLOR_GOLD, 16, 22, 0.62)
		emitBurst(
			pos,
			46,
			ColorSequence.new({
				ColorSequenceKeypoint.new(0, COLOR_WHITE),
				ColorSequenceKeypoint.new(0.4, COLOR_GOLD),
				ColorSequenceKeypoint.new(1, zoneColor),
			}),
			NumberRange.new(14, 34),
			NumberRange.new(0.5, 1.05),
			NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.4),
				NumberSequenceKeypoint.new(0.2, 1.8),
				NumberSequenceKeypoint.new(1, 0),
			}),
			SPARKLES,
			Vector3.new(0, -14, 0),
			1.0,
			1
		)
	end

	function handle:UpdateRewardOrb(pos: Vector3, scale: number, glowAlpha: number)
		if cleaned or not folder.Parent then
			return
		end
		if not (rewardOrb and rewardOrb.Parent) then
			local orb = makeFxPart(folder, "RewardOrb", Enum.PartType.Ball)
			orb.Material = Enum.Material.Neon
			orb.Color = COLOR_GOLD
			orb.Transparency = 0.05

			local trailEmitter = Instance.new("ParticleEmitter")
			trailEmitter.Texture = SPARKLES
			trailEmitter.Color = ColorSequence.new(COLOR_WHITE, COLOR_GOLD)
			trailEmitter.Size = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.9),
				NumberSequenceKeypoint.new(1, 0),
			})
			trailEmitter.Lifetime = NumberRange.new(0.25, 0.45)
			trailEmitter.Speed = NumberRange.new(1, 4)
			trailEmitter.SpreadAngle = Vector2.new(180, 180)
			trailEmitter.LightEmission = 1
			trailEmitter.Rate = if lowGfx then 14 else 36
			trailEmitter.Parent = orb
			rewardOrb = orb

			local halo = makeFxPart(folder, "RewardOrbHalo", Enum.PartType.Ball)
			halo.Material = Enum.Material.Neon
			halo.Color = COLOR_WHITE
			halo.Transparency = 0.72
			rewardOrbHalo = halo
		end
		local s = math.max(0.4, scale)
		local orb = rewardOrb :: Part
		orb.Position = pos
		orb.Size = Vector3.new(2.2 * s, 2.2 * s, 2.2 * s)
		orb.Color = COLOR_GOLD:Lerp(COLOR_WHITE, math.clamp(glowAlpha, 0, 1))
		if rewardOrbHalo and rewardOrbHalo.Parent then
			rewardOrbHalo.Position = pos
			rewardOrbHalo.Size = Vector3.new(3.2 * s, 3.2 * s, 3.2 * s)
			rewardOrbHalo.Transparency = 0.78 - 0.35 * math.clamp(glowAlpha, 0, 1)
		end
	end

	function handle:ClearRewardOrb()
		if rewardOrb and rewardOrb.Parent then
			rewardOrb:Destroy()
		end
		rewardOrb = nil
		if rewardOrbHalo and rewardOrbHalo.Parent then
			rewardOrbHalo:Destroy()
		end
		rewardOrbHalo = nil
	end

	function handle:SpawnOrbBounceRing(padPos: Vector3)
		spawnShockwave(padPos, COLOR_GOLD, 9.5, 0.35, true)
		emitBurst(
			padPos + Vector3.new(0, 0.6, 0),
			14,
			ColorSequence.new(COLOR_WHITE, COLOR_GOLD),
			NumberRange.new(6, 14),
			NumberRange.new(0.25, 0.5),
			nil,
			SPARKLES,
			Vector3.new(0, -10, 0),
			1.5,
			1
		)
	end

	function handle:StartPedestalSpotlight(padPos: Vector3, zoneColor: Color3)
		if cleaned or not folder.Parent then
			return
		end
		pedestalPadPos = padPos
		if not (pedestalBeam and pedestalBeam.Parent) then
			local beam = makeFxPart(folder, "PedestalSpotlightBeam", Enum.PartType.Cylinder)
			beam.Material = Enum.Material.Neon
			beam.Color = COLOR_GOLD
			beam.Transparency = 0.96
			beam.Size = Vector3.new(26, 8.5, 8.5)
			beam.CFrame = CFrame.new(padPos + Vector3.new(0, 13, 0)) * CFrame.Angles(0, 0, math.pi * 0.5)
			TweenService:Create(beam, TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				Transparency = 0.84,
			}):Play()
			pedestalBeam = beam
		end
		if not (pedestalRingInner and pedestalRingInner.Parent) then
			local inner = makeFxPart(folder, "PedestalHaloInner", Enum.PartType.Cylinder)
			inner.Material = Enum.Material.Neon
			inner.Color = COLOR_GOLD
			inner.Transparency = 0.28
			inner.Size = Vector3.new(0.16, 7.5, 7.5)
			inner.CFrame = CFrame.new(padPos + Vector3.new(0, 0.16, 0)) * CFrame.Angles(0, 0, math.pi * 0.5)
			pedestalRingInner = inner
		end
		if not (pedestalRingOuter and pedestalRingOuter.Parent) then
			local outer = makeFxPart(folder, "PedestalHaloOuter", Enum.PartType.Cylinder)
			outer.Material = Enum.Material.Neon
			outer.Color = zoneColor
			outer.Transparency = 0.45
			outer.Size = Vector3.new(0.12, 11.0, 11.0)
			outer.CFrame = CFrame.new(padPos + Vector3.new(0, 0.12, 0)) * CFrame.Angles(0, 0, math.pi * 0.5)
			pedestalRingOuter = outer
		end
	end

	function handle:StepPedestalSpotlight(elapsed: number)
		if cleaned or not pedestalPadPos then
			return
		end
		local pulse = 0.5 + 0.5 * math.sin(elapsed * 4.5)
		if pedestalRingInner and pedestalRingInner.Parent then
			local d = 7.4 + 0.7 * pulse
			pedestalRingInner.Size = Vector3.new(0.16, d, d)
		end
		if pedestalRingOuter and pedestalRingOuter.Parent then
			local d = 10.6 + 1.1 * (1 - pulse)
			pedestalRingOuter.Size = Vector3.new(0.12, d, d)
		end
		if pedestalBeam and pedestalBeam.Parent then
			pedestalBeam.Transparency = 0.82 + 0.06 * pulse
		end
	end

	function handle:SpawnPetHatchBurst(pos: Vector3, camPos: Vector3?, zoneColor: Color3)
		handle:ClearRewardOrb()
		spawnShockwave(pos, COLOR_GOLD, 22, 0.55, false)
		spawnShockwave(pos - Vector3.new(0, 1.2, 0), zoneColor, 18, 0.5, true)
		spawnRays(pos, camPos, COLOR_GOLD, 16, 18, 0.85)

		-- Golden core burst
		emitBurst(
			pos,
			34,
			ColorSequence.new(COLOR_WHITE, COLOR_GOLD),
			NumberRange.new(10, 24),
			NumberRange.new(0.5, 1.0),
			nil,
			SPARKLES,
			Vector3.new(0, -10, 0),
			1.2,
			1
		)

		-- Multi-color celebratory confetti/starburst fountain
		for i, col in ipairs(CONFETTI_COLORS) do
			if lowGfx and i > 2 then
				break
			end
			emitBurst(
				pos + Vector3.new(0, 0.8, 0),
				14,
				ColorSequence.new(col, COLOR_WHITE),
				NumberRange.new(12, 26),
				NumberRange.new(0.75, 1.35),
				NumberSequence.new({
					NumberSequenceKeypoint.new(0, 0.85),
					NumberSequenceKeypoint.new(0.7, 0.85),
					NumberSequenceKeypoint.new(1, 0),
				}),
				SPARKLES,
				Vector3.new(0, -20, 0),
				1.6,
				0.8
			)
		end
	end

	function handle:SpawnCelebrationFirework(padPos: Vector3, zoneColor: Color3)
		if cleaned or lowGfx or not folder.Parent then
			return
		end
		local side = if math.random() < 0.5 then -1 else 1
		local fwPos = padPos + Vector3.new(side * (4 + math.random() * 4.5), 5.5 + math.random() * 4.0, -2 - math.random() * 3.5)
		local col = CONFETTI_COLORS[math.random(1, #CONFETTI_COLORS)]
		spawnShockwave(fwPos, col, 7.5, 0.4, false)
		emitBurst(
			fwPos,
			22,
			ColorSequence.new(col, zoneColor),
			NumberRange.new(8, 18),
			NumberRange.new(0.55, 1.0),
			nil,
			SPARKLES,
			Vector3.new(0, -14, 0),
			1.8,
			1
		)
	end

	function handle:Cleanup()
		if cleaned then
			return
		end
		cleaned = true
		implosionCore = nil
		rewardOrb = nil
		rewardOrbHalo = nil
		pedestalBeam = nil
		pedestalRingInner = nil
		pedestalRingOuter = nil
		pedestalPadPos = nil
		if folder.Parent then
			folder:Destroy()
		end
	end

	return handle
end

return BossFightVFX
```

- [ ] **Step 4: Run test to verify it passes**

Run: `lune run tests/test_client_compile.luau`
Expected: `ALL CLIENT COMPILE & STATE TESTS PASSED`

- [ ] **Step 5: Commit**

```bash
git add src/StarterPlayer/StarterPlayerScripts/Client/BossFightVFX.luau tests/test_client_compile.luau
git commit -m "feat(boss): add self-cleaning procedural BossFightVFX module"
```

---

### Task 4: `UIStyle`-Aligned Boss Fight UI (`GuardianClashUI.luau`)

**Files:**
- Modify: `src/StarterPlayer/StarterPlayerScripts/Client/GuardianClashUI.luau`
- Test: `tests/test_client_compile.luau`

**Interfaces:**
- Consumes: `UIStyle` (`Colors`, `Corner`, `Stroke`, `Gradient`, `AddStuds`, `AddStripes`, `AddShine`, `AddSunrays`, `AddBounce`, `GlossButton`)
- Produces (updated `ClashUIHandle`):
  - `ShowBattleHud(self, playerName: string, playerMaxHp: number, bossName: string, bossMaxHp: number, modelName: string?, zoneColor: Color3?)` (backwards-compatible optional `modelName` and `zoneColor` for portrait medallion & accent)
  - `SetComboStreak(self, streak: number, label: string?)` (shows/hides combo pill under VS badge)
  - `FlashScreen(self, color: Color3, peakAlpha: number, duration: number)`
  - All existing methods preserved (`ShowSplitIntro`, `OpenCurtain`, `SetPlayerHp`, `SetBossHp`, `ShowTimingBar`, `UpdateTimingBar`, `HideTimingBar`, `ShowBonusRing`, `UpdateBonusRing`, `HideBonusRing`, `SpawnHitPopup`, `SetDangerVignette`, `ShowSkipButton`, `HideSkipButton`, `ShowRewardCard`, `ShowOutcomeBanner`, `Destroy`)

- [ ] **Step 1: Upgrade `GuardianClashUI.luau` to align with `UIStyle`**

Apply these cohesive upgrades inside `src/StarterPlayer/StarterPlayerScripts/Client/GuardianClashUI.luau`:
1. **Split Intro (`ShowSplitIntro`):**
   - Add `UIStyle.AddStuds(leftBg, { TileSize = 64, Transparency = 0.86, ZIndex = 202 })` and `UIStyle.AddStripes(leftBg, { Rotation = 20, Transparency = 0.92, ZIndex = 203 })` (and same for `rightBg`).
   - Add rotating `UIStyle.AddSunrays` behind `VsEmblem`.
   - Add `UIStyle.AddShine` on `RecommendedBadge` and use `UIStyle.Colors.YellowA` / `YellowB`.
2. **Top VS HP Bar HUD (`ShowBattleHud`, `SetPlayerHp`, `SetBossHp`, `SetComboStreak`):**
   - Expand `TopVsBattleHud` max width to `720px`, height `68px`, anchored at `Y = 64px`.
   - Add circular `52×52` **Player Portrait Medallion** on the left and **Boss Portrait Medallion** on the right (`ViewportFrame` populated by `populatePlayerAvatarViewport` / `populateBossViewport`, `UIStyle.Corner(0, 1)`, `UIStyle.Stroke(3.5, StrokeDark)`, `UIStyle.Gradient(TileTop, TileBottom)`).
   - Style HP bar tracks with `UIStyle.Gradient(TileTop, TileBottom)` and fills with `UIStyle.Gradient(GreenA, GreenB)` (player) / `UIStyle.Gradient(RedA, RedB)` (boss) plus a subtle top-half glossy highlight strip (`Transparency = 0.72`).
   - Add a `UIScale` pop (`1.0 → 1.05 → 1.0`) on the HP track whenever damage is taken.
   - Add a `ComboBadge` pill right below `HudVsLabel` updated via `SetComboStreak(streak, label)`.
3. **Vertical Timing Bar & Circular Bonus Ring:**
   - Wrap the vertical timing pill in a glossy rounded backing frame (`TileTop/Bottom`, `StrokeDark`, `AddStuds`) and add a pulsing gold sweet-spot cap highlight at the top 15%.
   - Give `CircularBonusRing` a glossy bezel (`TileTop/Bottom`), `UIStyle.GlossButton` for `StrikeButton` (with `UIStyle.AddShine`), and `UIStyle.GlossButton` for `SkipButton`.
4. **Screen Impact Flash (`FlashScreen`):**
   - Add a full-screen `ImpactFlash` Frame (`ZIndex = 190`, `BackgroundTransparency = 1`) animated by `FlashScreen(color, peakAlpha, duration)` clamped to `peakAlpha <= 0.65`.
5. **Lower-Screen Pet Unlock Reward UI (`ShowRewardCard`):**
   - Replace the center-blocking box with:
     - **Top Celebratory Header Ribbon** (`Y = 0.12`) with rotating golden `UIStyle.AddSunrays` behind `"NEW SURF BUDDY!"` in bold gold `FredokaOne`.
     - **Lower-Third Glossy Card** (`Position = UDim2.fromScale(0.5, 0.80)`, max size `520 × 188`) styled with `UIStyle.Gradient(PanelA, PanelB)`, gold `UIStyle.Stroke`, `UIStyle.AddStuds`, and `UIStyle.AddShine`.
     - Color-coded stat buff pills (`Speed` in `BlueA/B`, `Clash` in `RedA/B`, `Luck` in `YellowA/B`), optional glossy green `AUTO-EQUIPPED!` badge, and a bouncy `UIStyle.GlossButton` (`AWESOME!`) with `UIStyle.AddShine`.
6. **Outcome Banner (`ShowOutcomeBanner`):**
   - Style with `UIStyle.Gradient(PanelA, PanelB)`, `UIStyle.AddStuds`, `UIStyle.AddShine`, and rotating `UIStyle.AddSunrays` behind `KO!` / `GATE CLEARED!`.

- [ ] **Step 2: Add static verification assertions in `tests/test_client_compile.luau`**

Verify `GuardianClashUI.luau` compiles cleanly, has zero `rbxassetid://`, and exposes `FlashScreen`, `SetComboStreak`, `AddSunrays`, `AddStuds`, and `GlossButton`:

```lua
local clashUiSrc = fs.readFile(CLIENT_DIR .. "/GuardianClashUI.luau")
Runner.assertTrue(string.find(clashUiSrc, "FlashScreen", 1, true) ~= nil, "GuardianClashUI must expose FlashScreen")
Runner.assertTrue(string.find(clashUiSrc, "SetComboStreak", 1, true) ~= nil, "GuardianClashUI must expose SetComboStreak")
Runner.assertTrue(string.find(clashUiSrc, "AddSunrays", 1, true) ~= nil, "GuardianClashUI must use UIStyle.AddSunrays")
Runner.assertTrue(string.find(clashUiSrc, "AddStuds", 1, true) ~= nil, "GuardianClashUI must use UIStyle.AddStuds")
Runner.assertTrue(string.find(clashUiSrc, "GlossButton", 1, true) ~= nil, "GuardianClashUI must use UIStyle.GlossButton")
```

- [ ] **Step 3: Run tests to verify compilation & static checks pass**

Run: `lune run tests/test_client_compile.luau`
Expected: `ALL CLIENT COMPILE & STATE TESTS PASSED`

- [ ] **Step 4: Commit**

```bash
git add src/StarterPlayer/StarterPlayerScripts/Client/GuardianClashUI.luau tests/test_client_compile.luau
git commit -m "feat(boss): align GuardianClashUI with UIStyle and lower-screen pet reveal card"
```

---

### Task 5: Orchestrate Full Defeat & Pet-Obtain Celebration (`GuardianFightDirector.luau`)

**Files:**
- Modify: `src/StarterPlayer/StarterPlayerScripts/Client/GuardianFightDirector.luau`
- Test: `tests/test_client_compile.luau`, `tests/test_guardian_clash.luau`, `tests/test_guardian_roll.luau`, `tests/test_guardian_service.luau`

**Interfaces:**
- Consumes:
  - `BossFightVFX.Create(lowGfx)`
  - `BossFightSFX.Create()`
  - `GuardianFightMath.OrbDropSample`, `PetPopScale`, `ShowcaseOrbitCamera`
  - `GuardianClashUI` (`ShowBattleHud` with `modelName, color`, `SetComboStreak`, `FlashScreen`)

- [ ] **Step 1: Wire `BossFightVFX`, `BossFightSFX`, and upgraded `GuardianClashUI` into `GuardianFightDirector.luau`**

Update `GuardianFightDirector.luau`:
1. Require `BossFightVFX` and `BossFightSFX`, instantiate `local vfx = BossFightVFX.Create(lowGfx)` and `local sfx = BossFightSFX.Create()` inside `GuardianFightDirector.Run`, attach both to `StageContext`, and call `vfx:Cleanup()` + `sfx:Cancel()` inside `cleanup()`.
2. Pass `modelName, color` into `ui:ShowBattleHud(...)`.
3. Track `comboStreak` across turns: increment on `bonus == "perfect"` or `bonus == "great"`, reset on `"none"`, call `ui:SetComboStreak(...)`, and use `sfx:PlayUiLock(barPos)` / `sfx:PlayUiHitBonus(bonus)`.
4. Upgrade `playBossDefeatCutscene`:
   - **Hitstop (0.14s):** `ui:FlashScreen(Color3.new(1, 1, 1), 0.55, 0.16)`, `sfx:PlayKoImpact()`, FOV `54 → 44`.
   - **KO Stagger (0.50s):** `ui:ShowOutcomeBanner("KO!", COLOR_GOLD, nil)`, `vfx:SpawnKoStaggerSparks(...)` + `sfx:PlayStaggerTick(1)` / `sfx:PlayStaggerTick(2)` with boss recoil + flashes.
   - **Spiral Implosion & Supernova (0.85s):** `sfx:PlaySpiralRiser()`, `vfx:UpdateImplosionCore(...)` during spiral, then at detonation `ui:FlashScreen(COLOR_GOLD, 0.50, 0.28)`, `vfx:SpawnSupernovaShatter(...)`, `sfx:PlaySupernovaShatter()`.
   - Keep `SKIP >>` active; on skip call `sfx:Cancel()`, `vfx:ClearImplosionCore()`, and hide the boss immediately.
5. Upgrade `playRewardCutscene`:
   - **Newly defeated (`finalRes.newlyDefeated == true`):**
     - **Phase 2A — Orb Drop & Double Bounce (`ORB_DROP_DURATION = 0.75s`, skippable):** Drive `vfx:UpdateRewardOrb(sample.pos, 1.0, 0.2)` via `GuardianFightMath.OrbDropSample`, firing `vfx:SpawnOrbBounceRing(bossPadPos)` and `sfx:PlayOrbBounce(bounceIndex)` on each bounce transition.
     - **Phase 2B — Pedestal Spotlight & Hatch (`ORB_HATCH_DURATION = 0.50s`, skippable):** `vfx:StartPedestalSpotlight(bossPadPos, ctx.color)`, swell & brighten orb, then detonate: `ui:FlashScreen(Color3.new(1, 1, 1), 0.45, 0.24)`, `vfx:SpawnPetHatchBurst(...)`, `sfx:PlayPetHatchBurst()`, `sfx:PlayPetUnlockFanfare()`.
     - **Phase 3 — 3D Pet Showcase & Orbiting Camera:** Spawn `miniBoss` on `bossPadPos`, show lower-screen `ui:ShowRewardCard(...)`, animate squash-and-stretch spring pop-in (`PetPopScale`) + joyful hops/twirls + `vfx:StepPedestalSpotlight(elapsed)` + `GuardianFightMath.ShowcaseOrbitCamera(...)` + periodic `vfx:SpawnCelebrationFirework(...)` + `sfx:PlayFireworkPop()` every `0.9s` (when not low graphics).
   - **Repeat clear:** `vfx:SpawnPetHatchBurst(ctx.bossPos + Vector3.new(0, 4, 0), ...)`, `sfx:PlayGateClearedFanfare()`, `ui:ShowOutcomeBanner("GATE CLEARED!", COLOR_GREEN, ctx.guardianName .. " defeated!")`.

- [ ] **Step 2: Run the full Luau test suite**

Run:
```bash
lune run tests/test_client_compile.luau && lune run tests/test_guardian_clash.luau && lune run tests/test_guardian_roll.luau && lune run tests/test_guardian_service.luau
```
Expected: All 4 test suites pass with exit code 0.

- [ ] **Step 3: Commit**

```bash
git add src/StarterPlayer/StarterPlayerScripts/Client/GuardianFightDirector.luau
git commit -m "feat(boss): orchestrate cinematic defeat shatter, orb hatch, and pet showcase"
```
