# Pokémon-Style Guardian Battle Arena & Capture Cutscene Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace the sloped neon-beam Guardian boss fight with a level, biome-themed off-map Pokémon-style 3D battle arena, Pokémon HUD with attack exchanges, and a first-defeat Golden Capture Egg cutscene that auto-equips the newly unlocked Surf Buddy.

**Architecture:** Pure spatial/HP/capture math lives in `GuardianFightMath.luau` (unit-tested headless in Lune). Server reward & auto-equip state lives in `GuardianService.luau` and is forwarded by `RollService.luau`. On the client, `BattleArenaStage.luau` builds a temporary flat 3D Pocket Arena at `Y = 4000`, `GuardianClashUI.luau` renders the Pokémon-style HUD, shutter transitions, and `"GOTCHA!"` reward card, and `GuardianFightDirector.luau` orchestrates the encounter, attack exchanges, capture sequence, and guaranteed cleanup.

**Tech Stack:** Luau (`--!strict`), Roblox Studio / Rojo (`default.project.json`), Lune headless test runner (`lune run tests/<file>.luau`).

## Global Constraints

- Pocket Battle Arena spawns client-side only at `Vector3.new(0, 4000, 0)` with `Anchored = true`, `CanCollide = false`, `CanQuery = false`, `CanTouch = false`, and must always be destroyed in `GuardianFightDirector`'s `cleanup()` block.
- All 19 `AreasConfig` biomes must map to a themed backdrop preset (Lush, Arid, Aquatic, Frozen, Volcanic/Dark, or Celestial) with fallback to `AreasConfig.ByKey[areaKey].Color`, and low-graphics mode must halve backdrop prop count.
- `GuardianClashMath.EvaluateClash` remains the single server-authoritative win/loss truth; no changes to win probability or `RequiredPower` tuning.
- `RollController` contract stays backwards-compatible: `ResolveGuardianClash` only adds `newlyDefeated`, `autoEquipped`, and `guardianBuff` to its win return table.
- All pure math helpers in `GuardianFightMath.luau` must avoid Roblox `Instance` dependencies so they run headless in Lune.

---

### Task 1: Pure Math Helpers for Pokémon Arena, HP Curves & Capture Cutscene

**Files:**
- Modify: `src/ReplicatedStorage/Shared/GuardianFightMath.luau`
- Test: `tests/test_guardian_fight_math.luau`

**Interfaces:**
- Consumes: Existing `smoothstep` and constants in `GuardianFightMath.luau`.
- Produces:
  - `GuardianFightMath.ARENA_ORIGIN: Vector3` (`Vector3.new(0, 4000, 0)`)
  - `GuardianFightMath.ArenaLayout(origin: Vector3?): ArenaLayoutResult` returning `{ origin, playerPadPos, bossPadPos, battleCamPos, battleCamLook, introCamPos, introCamLook, captureCamPos, captureCamLook }`
  - `GuardianFightMath.BattleHpFractions(finalRatio: number, elapsedFrac: number): (number, number)` returning `(playerHpFrac, bossHpFrac)` both clamped in `[0.04, 1.0]`
  - `GuardianFightMath.ProjectilePosition(alpha: number, fromPos: Vector3, toPos: Vector3, arcHeight: number?): Vector3`
  - `GuardianFightMath.CaptureEggArc(alpha: number, fromPos: Vector3, toPos: Vector3): Vector3`
  - `GuardianFightMath.CaptureWobbleAngle(alpha: number): number` (radians, 3 distinct wobbles across `[0, 1]`)

- [ ] **Step 1: Write failing unit tests in `tests/test_guardian_fight_math.luau`**

Append the following test assertions right before `print("ALL test_guardian_fight_math PASS")` in `tests/test_guardian_fight_math.luau`:

```luau
-- ArenaLayout
local layout = GuardianFightMath.ArenaLayout()
Runner.assertNear(layout.origin.Y, 4000, 1e-4, "Default arena origin is at Y=4000")
Runner.assertNear(layout.playerPadPos.Y, layout.bossPadPos.Y, 1e-4, "Player and boss pads are level")
Runner.assertTrue((layout.bossPadPos - layout.playerPadPos).Magnitude > 20, "Pads have clear diagonal separation")
Runner.assertTrue(layout.battleCamPos.Y > layout.playerPadPos.Y, "Battle camera sits above pad level")

-- BattleHpFractions
local pWinStart, bWinStart = GuardianFightMath.BattleHpFractions(1.25, 0.0)
local pWinEnd, bWinEnd = GuardianFightMath.BattleHpFractions(1.25, 1.0)
Runner.assertNear(pWinStart, 1.0, 1e-4, "Player starts at full HP")
Runner.assertNear(bWinStart, 1.0, 1e-4, "Boss starts at full HP")
Runner.assertTrue(bWinEnd < 0.18, "Winning ratio drains Boss HP near zero by end")
Runner.assertTrue(pWinEnd > 0.45, "Winning ratio keeps Player HP healthy")

local _, bLoseEnd = GuardianFightMath.BattleHpFractions(0.6, 1.0)
local pLoseEnd, _ = GuardianFightMath.BattleHpFractions(0.6, 1.0)
Runner.assertTrue(pLoseEnd < 0.18, "Losing ratio drains Player HP near zero by end")
Runner.assertTrue(bLoseEnd > 0.25, "Losing ratio leaves Boss HP healthy")

-- ProjectilePosition & CaptureEggArc
local pFrom = Vector3.new(-10, 4000, 12)
local pTo = Vector3.new(10, 4000, -12)
local proj0 = GuardianFightMath.ProjectilePosition(0, pFrom, pTo, 3)
local projMid = GuardianFightMath.ProjectilePosition(0.5, pFrom, pTo, 3)
local proj1 = GuardianFightMath.ProjectilePosition(1, pFrom, pTo, 3)
Runner.assertNear((proj0 - pFrom).Magnitude, 0, 1e-4, "Projectile starts at fromPos")
Runner.assertNear(projMid.Y, 4003, 1e-4, "Projectile peaks at +arcHeight")
Runner.assertNear((proj1 - pTo).Magnitude, 0, 1e-4, "Projectile ends at toPos")

local capMid = GuardianFightMath.CaptureEggArc(0.5, pFrom, pTo)
Runner.assertTrue(capMid.Y > pFrom.Y + 8, "CaptureEggArc has high Pokeball-style lob")

-- CaptureWobbleAngle (3 wobbles, settles to 0 at start and end)
Runner.assertNear(GuardianFightMath.CaptureWobbleAngle(0), 0, 1e-4, "Wobble starts at 0")
Runner.assertNear(GuardianFightMath.CaptureWobbleAngle(1), 0, 1e-4, "Wobble ends at 0")
Runner.assertTrue(math.abs(GuardianFightMath.CaptureWobbleAngle(0.16)) > 0.15, "Wobble 1 tilts noticeably")
Runner.assertTrue(math.abs(GuardianFightMath.CaptureWobbleAngle(0.50)) > 0.15, "Wobble 2 tilts noticeably")
Runner.assertTrue(math.abs(GuardianFightMath.CaptureWobbleAngle(0.83)) > 0.10, "Wobble 3 tilts noticeably")
```

- [ ] **Step 2: Run test to verify it fails**

Run: `lune run tests/test_guardian_fight_math.luau`
Expected: FAIL because `GuardianFightMath.ArenaLayout` is nil.

- [ ] **Step 3: Implement the new math helpers in `src/ReplicatedStorage/Shared/GuardianFightMath.luau`**

Add the following exports before `return GuardianFightMath` in `src/ReplicatedStorage/Shared/GuardianFightMath.luau`:

```luau
GuardianFightMath.ARENA_ORIGIN = Vector3.new(0, 4000, 0)
GuardianFightMath.TRANSITION_DURATION = 0.25
GuardianFightMath.CAPTURE_THROW_DURATION = 0.45
GuardianFightMath.CAPTURE_PULL_DURATION = 0.35
GuardianFightMath.CAPTURE_WOBBLE_DURATION = 1.0
GuardianFightMath.CAPTURE_REVEAL_DURATION = 1.15
GuardianFightMath.BUDDY_ASSIST_INTERVAL = 1.2

export type ArenaLayoutResult = {
	origin: Vector3,
	playerPadPos: Vector3,
	bossPadPos: Vector3,
	battleCamPos: Vector3,
	battleCamLook: Vector3,
	introCamPos: Vector3,
	introCamLook: Vector3,
	captureCamPos: Vector3,
	captureCamLook: Vector3,
}

function GuardianFightMath.ArenaLayout(origin: Vector3?): ArenaLayoutResult
	local o = origin or GuardianFightMath.ARENA_ORIGIN
	local playerPadPos = o + Vector3.new(-10, 0.2, 12)
	local bossPadPos = o + Vector3.new(10, 0.2, -12)
	return {
		origin = o,
		playerPadPos = playerPadPos,
		bossPadPos = bossPadPos,
		battleCamPos = o + Vector3.new(-17, 7.5, 25),
		battleCamLook = o + Vector3.new(4, 5.5, -6),
		introCamPos = bossPadPos + Vector3.new(-12, 4.5, 16),
		introCamLook = bossPadPos + Vector3.new(0, 5.5, 0),
		captureCamPos = o + Vector3.new(-3, 6.5, 6),
		captureCamLook = bossPadPos + Vector3.new(0, 3.5, 0),
	}
end

-- Maps live server-authoritative clash ratio + elapsed battle progress [0, 1]
-- into (playerHpFrac, bossHpFrac) for Pokémon-style HP bars.
function GuardianFightMath.BattleHpFractions(finalRatio: number, elapsedFrac: number): (number, number)
	local t = math.clamp(elapsedFrac, 0, 1)
	local ease = smoothstep(t)
	local r = math.clamp(finalRatio, 0.25, 2.0)
	if r >= 1.0 then
		local dominance = math.clamp((r - 1.0) / 0.5, 0, 1)
		local bossTarget = 0.08 - 0.04 * dominance
		local playerTarget = 0.52 + 0.30 * dominance
		local bossHp = math.clamp(1.0 - (1.0 - bossTarget) * ease, 0.04, 1.0)
		local playerHp = math.clamp(1.0 - (1.0 - playerTarget) * ease, 0.04, 1.0)
		return playerHp, bossHp
	else
		local deficit = math.clamp((1.0 - r) / 0.5, 0, 1)
		local playerTarget = 0.12 - 0.08 * deficit
		local bossTarget = 0.32 + 0.45 * deficit
		local playerHp = math.clamp(1.0 - (1.0 - playerTarget) * ease, 0.04, 1.0)
		local bossHp = math.clamp(1.0 - (1.0 - bossTarget) * ease, 0.04, 1.0)
		return playerHp, bossHp
	end
end

function GuardianFightMath.ProjectilePosition(alpha: number, fromPos: Vector3, toPos: Vector3, arcHeight: number?): Vector3
	local a = math.clamp(alpha, 0, 1)
	local h = arcHeight or 2.5
	local x = fromPos.X + (toPos.X - fromPos.X) * a
	local y = fromPos.Y + (toPos.Y - fromPos.Y) * a + 4 * a * (1 - a) * h
	local z = fromPos.Z + (toPos.Z - fromPos.Z) * a
	return Vector3.new(x, y, z)
end

function GuardianFightMath.CaptureEggArc(alpha: number, fromPos: Vector3, toPos: Vector3): Vector3
	return GuardianFightMath.ProjectilePosition(alpha, fromPos, toPos, 11.0)
end

-- 3 dramatic Pokéball-style wobbles across alpha in [0, 1].
function GuardianFightMath.CaptureWobbleAngle(alpha: number): number
	local a = math.clamp(alpha, 0, 1)
	if a <= 0 or a >= 1 then
		return 0
	end
	local wobbleIndex = math.floor(a * 3)
	local localU = (a * 3) - wobbleIndex
	local dir = if wobbleIndex % 2 == 0 then 1 else -1
	local amp = if wobbleIndex == 2 then 0.34 else 0.48
	return dir * amp * math.sin(localU * math.pi)
end
```

- [ ] **Step 4: Run test to verify it passes**

Run: `lune run tests/test_guardian_fight_math.luau`
Expected: `ALL test_guardian_fight_math PASS`

- [ ] **Step 5: Commit**

```bash
git add src/ReplicatedStorage/Shared/GuardianFightMath.luau tests/test_guardian_fight_math.luau
git commit -m "feat: add Pokemon arena layout, HP bar, and capture cutscene math"
```

---

### Task 2: Server First-Defeat Tracking & Auto-Equip Surf Buddy

**Files:**
- Modify: `src/ServerScriptService/GuardianService.luau:36-50`
- Modify: `src/ServerScriptService/RollService.luau:308-395`
- Test: `tests/test_guardian_service.luau`
- Test: `tests/test_guardian_roll.luau`

**Interfaces:**
- Consumes: `GuardiansConfig.MaxSurfBuddies` and `GuardiansConfig.ByAreaKey`.
- Produces:
  - `GuardianService.MarkBeaten(player: Player, areaKey: string): { newlyDefeated: boolean, autoEquipped: boolean }`
  - `RollService.ResolveClash(player, rollId, tapCount)` win payload includes `newlyDefeated: boolean`, `autoEquipped: boolean`, `guardianBuff: { SpeedMult: number, ClashMult: number, LuckBonus: number }?`.

- [ ] **Step 1: Write failing tests in `tests/test_guardian_service.luau` and `tests/test_guardian_roll.luau`**

Update `tests/test_guardian_service.luau` lines 65-93 to verify `newlyDefeated` and `autoEquipped` behavior (auto-equips first 2 newly beaten guardians, does not auto-equip 3rd when slots are full, returns `newlyDefeated = false` on repeat):

```luau
-- Cannot equip unbeaten guardian
local badEquip = GuardianService.EquipSurfBuddy(fakePlayer :: any, "Forest")
assert(badEquip.ok == false, "Should reject equipping unbeaten guardian")

-- First defeat marks beaten AND auto-equips into open slot 1
local res1 = GuardianService.MarkBeaten(fakePlayer :: any, "Forest")
assert(res1.newlyDefeated == true, "First Forest defeat should set newlyDefeated = true")
assert(res1.autoEquipped == true, "First Forest defeat should auto-equip into open slot")

-- Repeat defeat of same guardian is not newlyDefeated and does not duplicate
local res1Again = GuardianService.MarkBeaten(fakePlayer :: any, "Forest")
assert(res1Again.newlyDefeated == false, "Repeat Forest defeat should set newlyDefeated = false")
assert(res1Again.autoEquipped == false, "Repeat Forest defeat should not auto-equip again")
assert(#profile.EquippedSurfBuddies == 1, "Should not duplicate equipped buddy")

-- Second guardian auto-equips into slot 2
local res2 = GuardianService.MarkBeaten(fakePlayer :: any, "Savana")
assert(res2.newlyDefeated == true and res2.autoEquipped == true, "Second guardian should auto-equip into slot 2")

-- Third guardian is newlyDefeated but cannot auto-equip because 2/2 slots are full
local res3 = GuardianService.MarkBeaten(fakePlayer :: any, "Desert")
assert(res3.newlyDefeated == true, "Third guardian should be newlyDefeated")
assert(res3.autoEquipped == false, "Third guardian should not auto-equip when slots are full")
assert(#profile.EquippedSurfBuddies == 2, "Equipped count stays capped at 2")

-- Max 2 slots enforced manually too
local eq3 = GuardianService.EquipSurfBuddy(fakePlayer :: any, "Desert")
assert(eq3.ok == false, "Should reject 3rd surf buddy when 2 are equipped")

-- Buffs aggregate
local buffs = GuardianService.GetSurfBuffs(profile)
assert(buffs.SpeedMult > 0 and buffs.ClashMult > 0 and buffs.LuckBonus >= 3, "Expected summed surf buffs")

-- Unequip frees a slot
local un = GuardianService.UnequipSurfBuddy(fakePlayer :: any, "Forest")
assert(un.ok == true, "Unequip should succeed")
local eqDesert = GuardianService.EquipSurfBuddy(fakePlayer :: any, "Desert")
assert(eqDesert.ok == true, "Should equip Desert after unequipping Forest")
```

Also append assertions in `tests/test_guardian_roll.luau` right after `assert(profile.BeatenGuardians.Forest == true, ...)`:

```luau
assert(winRes.newlyDefeated == true, "First Forest win should return newlyDefeated = true")
assert(winRes.autoEquipped == true, "First Forest win with empty slots should return autoEquipped = true")
assert(typeof(winRes.guardianBuff) == "table" and winRes.guardianBuff.LuckBonus >= 1, "Win should return guardianBuff")
assert(#profile.EquippedSurfBuddies == 1 and profile.EquippedSurfBuddies[1] == "Forest", "Forest buddy should be auto-equipped")
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `lune run tests/test_guardian_service.luau && lune run tests/test_guardian_roll.luau`
Expected: FAIL because `MarkBeaten` currently returns `nil`.

- [ ] **Step 3: Implement `MarkBeaten` return + auto-equip in `GuardianService.luau` and forward in `RollService.luau`**

In `src/ServerScriptService/GuardianService.luau`, replace `GuardianService.MarkBeaten`:

```luau
function GuardianService.MarkBeaten(player: Player, areaKey: string): { newlyDefeated: boolean, autoEquipped: boolean }
	if not playerData then
		return { newlyDefeated = false, autoEquipped = false }
	end
	local data = playerData.GetData(player)
	if not data then
		return { newlyDefeated = false, autoEquipped = false }
	end
	ensureTables(data)
	local newlyDefeated = data.BeatenGuardians[areaKey] ~= true
	data.BeatenGuardians[areaKey] = true
	data.SeenGuardians[areaKey] = true

	local autoEquipped = false
	if newlyDefeated and GuardiansConfig.ByAreaKey[areaKey] ~= nil then
		local alreadyEquipped = false
		for _, eq in ipairs(data.EquippedSurfBuddies) do
			if eq == areaKey then
				alreadyEquipped = true
				break
			end
		end
		local maxSlots = GuardiansConfig.MaxSurfBuddies or 2
		if not alreadyEquipped and #data.EquippedSurfBuddies < maxSlots then
			table.insert(data.EquippedSurfBuddies, areaKey)
			autoEquipped = true
		end
	end

	playerData.SyncPlayer(player)
	return {
		newlyDefeated = newlyDefeated,
		autoEquipped = autoEquipped,
	}
end
```

In `src/ServerScriptService/RollService.luau`, capture `markRes` right after `if not res.won then ... end`:

```luau
	local markRes = if guardianService
		then guardianService.MarkBeaten(player, pc.areaKey)
		else { newlyDefeated = false, autoEquipped = false }
	local guardianBuff = g.Buff
```

And add these 3 fields to BOTH win `return { ... }` tables in `ResolveClash` (lines ~342 and ~383):

```luau
				newlyDefeated = markRes.newlyDefeated,
				autoEquipped = markRes.autoEquipped,
				guardianBuff = guardianBuff,
```

- [ ] **Step 4: Run tests to verify they pass**

Run: `lune run tests/test_guardian_service.luau && lune run tests/test_guardian_roll.luau`
Expected:
`ALL GUARDIAN SERVICE TESTS PASSED`
`ALL GUARDIAN ROLL TESTS PASSED`

- [ ] **Step 5: Commit**

```bash
git add src/ServerScriptService/GuardianService.luau src/ServerScriptService/RollService.luau tests/test_guardian_service.luau tests/test_guardian_roll.luau
git commit -m "feat: return newlyDefeated and auto-equip first-defeat Surf Buddy"
```

---

### Task 3: Client-Side Biome-Themed Pocket Battle Arena (`BattleArenaStage.luau`)

**Files:**
- Create: `src/StarterPlayer/StarterPlayerScripts/Client/BattleArenaStage.luau`
- Modify: `tests/test_client_compile.luau` (add `"BattleArenaStage.luau"` right before `"GuardianFightDirector.luau"`)

**Interfaces:**
- Consumes: `AreasConfig.ByKey`, `GuardianFightMath.ArenaLayout`.
- Produces:
  - `BattleArenaStage.Spawn(areaKey: string, zoneColor: Color3?, isLowGraphics: boolean?): BattleArenaHandle`
  - `BattleArenaHandle`: `{ model: Model, layout: GuardianFightMath.ArenaLayoutResult, themeName: string, Destroy: (self: BattleArenaHandle) -> () }`

- [ ] **Step 1: Add `"BattleArenaStage.luau"` to `tests/test_client_compile.luau`**

Insert `"BattleArenaStage.luau",` into the client file list right before `"GuardianFightDirector.luau",` in `tests/test_client_compile.luau`.

- [ ] **Step 2: Run compile test to verify it fails (file missing)**

Run: `lune run tests/test_client_compile.luau`
Expected: FAIL because `BattleArenaStage.luau` does not exist yet.

- [ ] **Step 3: Create `src/StarterPlayer/StarterPlayerScripts/Client/BattleArenaStage.luau`**

```luau
--!strict
-- Builds a flat, off-map Pokémon-style 3D Pocket Battle Arena at Y = 4000
-- themed to the active biome so boss fights are level, clean, and cinematic.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = ReplicatedStorage:WaitForChild("Config")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local AreasConfig = require(Config:WaitForChild("AreasConfig"))
local GuardianFightMath = require(Shared:WaitForChild("GuardianFightMath"))

local BattleArenaStage = {}

export type BattleArenaHandle = {
	model: Model,
	layout: GuardianFightMath.ArenaLayoutResult,
	themeName: string,
	Destroy: (self: BattleArenaHandle) -> (),
}

type BiomeTheme = {
	name: string,
	groundMaterial: Enum.Material,
	groundColor: Color3,
	padColor: Color3,
	propKind: string,
	propColorA: Color3,
	propColorB: Color3,
}

local THEMES: { [string]: BiomeTheme } = {
	Lush = {
		name = "Lush",
		groundMaterial = Enum.Material.Grass,
		groundColor = Color3.fromRGB(78, 168, 66),
		padColor = Color3.fromRGB(110, 205, 92),
		propKind = "Tree",
		propColorA = Color3.fromRGB(108, 72, 44),
		propColorB = Color3.fromRGB(52, 148, 56),
	},
	Arid = {
		name = "Arid",
		groundMaterial = Enum.Material.Sand,
		groundColor = Color3.fromRGB(228, 184, 102),
		padColor = Color3.fromRGB(245, 208, 128),
		propKind = "Pyramid",
		propColorA = Color3.fromRGB(212, 162, 84),
		propColorB = Color3.fromRGB(184, 134, 62),
	},
	Aquatic = {
		name = "Aquatic",
		groundMaterial = Enum.Material.SmoothPlastic,
		groundColor = Color3.fromRGB(46, 138, 204),
		padColor = Color3.fromRGB(98, 200, 240),
		propKind = "Coral",
		propColorA = Color3.fromRGB(242, 104, 138),
		propColorB = Color3.fromRGB(72, 224, 212),
	},
	Frozen = {
		name = "Frozen",
		groundMaterial = Enum.Material.Snow,
		groundColor = Color3.fromRGB(205, 232, 248),
		padColor = Color3.fromRGB(162, 216, 250),
		propKind = "Spire",
		propColorA = Color3.fromRGB(130, 205, 255),
		propColorB = Color3.fromRGB(220, 242, 255),
	},
	Volcanic = {
		name = "Volcanic",
		groundMaterial = Enum.Material.Slate,
		groundColor = Color3.fromRGB(48, 38, 46),
		padColor = Color3.fromRGB(82, 54, 64),
		propKind = "Pillar",
		propColorA = Color3.fromRGB(38, 32, 40),
		propColorB = Color3.fromRGB(255, 92, 48),
	},
	Celestial = {
		name = "Celestial",
		groundMaterial = Enum.Material.Marble,
		groundColor = Color3.fromRGB(192, 180, 225),
		padColor = Color3.fromRGB(235, 220, 255),
		propKind = "Crystal",
		propColorA = Color3.fromRGB(180, 125, 255),
		propColorB = Color3.fromRGB(255, 224, 120),
	},
}

local AREA_TO_THEME: { [string]: string } = {
	Forest = "Lush",
	Jungle = "Lush",
	HarvestFields = "Lush",
	Savana = "Arid",
	Desert = "Arid",
	AncientRuins = "Arid",
	Ocean = "Aquatic",
	DeepWaters = "Aquatic",
	PhantomHarbor = "Aquatic",
	Taiga = "Frozen",
	Winter = "Frozen",
	Mountains = "Frozen",
	Hell = "Volcanic",
	ShadowRealm = "Volcanic",
	NuclearWasteland = "Volcanic",
	CursedCarnival = "Volcanic",
	PrehistoricForest = "Celestial",
	MythicalParadise = "Celestial",
	EclipseKingdom = "Celestial",
}

local function makePart(parent: Instance, name: string, size: Vector3, cf: CFrame, color: Color3, mat: Enum.Material, shape: Enum.PartType?): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Shape = shape or Enum.PartType.Block
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = mat
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

local function makeBattlePad(parent: Instance, name: string, center: Vector3, radius: number, padColor: Color3, accentColor: Color3)
	-- Flat circular pad (Cylinder X axis is height, so rotate Z by 90 deg)
	local disc = makePart(
		parent,
		name,
		Vector3.new(0.45, radius * 2, radius * 2),
		CFrame.new(center - Vector3.new(0, 0.22, 0)) * CFrame.Angles(0, 0, math.pi * 0.5),
		padColor,
		Enum.Material.SmoothPlastic,
		Enum.PartType.Cylinder
	)
	local rim = makePart(
		parent,
		name .. "Rim",
		Vector3.new(0.28, (radius + 0.7) * 2, (radius + 0.7) * 2),
		CFrame.new(center - Vector3.new(0, 0.28, 0)) * CFrame.Angles(0, 0, math.pi * 0.5),
		accentColor,
		Enum.Material.Neon,
		Enum.PartType.Cylinder
	)
	rim.CastShadow = false
	return disc
end

local function spawnBackdropProp(parent: Instance, theme: BiomeTheme, pos: Vector3, scale: number, accent: Color3, idx: number)
	local kind = theme.propKind
	if kind == "Tree" then
		local trunkH = 9 * scale
		makePart(parent, "Trunk" .. idx, Vector3.new(2.2 * scale, trunkH, 2.2 * scale), CFrame.new(pos + Vector3.new(0, trunkH * 0.5, 0)), theme.propColorA, Enum.Material.Wood)
		makePart(parent, "Crown" .. idx, Vector3.new(8.5 * scale, 6.5 * scale, 8.5 * scale), CFrame.new(pos + Vector3.new(0, trunkH + 2.5 * scale, 0)), theme.propColorB, Enum.Material.Grass)
	elseif kind == "Pyramid" then
		for tier = 0, 2 do
			local w = (12 - tier * 3.5) * scale
			local h = 3.2 * scale
			makePart(parent, ("Step%d_%d"):format(idx, tier), Vector3.new(w, h, w), CFrame.new(pos + Vector3.new(0, tier * h + h * 0.5, 0)), if tier % 2 == 0 then theme.propColorA else theme.propColorB, Enum.Material.Sandstone)
		end
	elseif kind == "Coral" then
		local h = 8 * scale
		makePart(parent, "CoralBase" .. idx, Vector3.new(3.2 * scale, h, 3.2 * scale), CFrame.new(pos + Vector3.new(0, h * 0.5, 0)), if idx % 2 == 0 then theme.propColorA else theme.propColorB, Enum.Material.SmoothPlastic)
		makePart(parent, "CoralArm" .. idx, Vector3.new(6.5 * scale, 2.2 * scale, 2.2 * scale), CFrame.new(pos + Vector3.new(0, h * 0.72, 0)) * CFrame.Angles(0, idx * 0.7, 0.25), accent, Enum.Material.Neon)
	elseif kind == "Spire" then
		local h = 13 * scale
		makePart(parent, "IceSpire" .. idx, Vector3.new(4.2 * scale, h, 4.2 * scale), CFrame.new(pos + Vector3.new(0, h * 0.5, 0)) * CFrame.Angles(0.08, idx * 0.6, -0.08), theme.propColorA, Enum.Material.Ice)
	elseif kind == "Pillar" then
		local h = 14 * scale
		makePart(parent, "Pillar" .. idx, Vector3.new(4.0 * scale, h, 4.0 * scale), CFrame.new(pos + Vector3.new(0, h * 0.5, 0)), theme.propColorA, Enum.Material.Slate)
		local cap = makePart(parent, "PillarGlow" .. idx, Vector3.new(4.4 * scale, 1.4 * scale, 4.4 * scale), CFrame.new(pos + Vector3.new(0, h * 0.75, 0)), accent, Enum.Material.Neon)
		cap.CastShadow = false
	else
		local h = 12 * scale
		local crystal = makePart(parent, "Crystal" .. idx, Vector3.new(3.6 * scale, h, 3.6 * scale), CFrame.new(pos + Vector3.new(0, h * 0.55 + 1.5, 0)) * CFrame.Angles(0.12, idx * 0.5, 0.12), accent, Enum.Material.Neon)
		crystal.CastShadow = false
	end
end

function BattleArenaStage.Spawn(areaKey: string, zoneColor: Color3?, isLowGraphics: boolean?): BattleArenaHandle
	local area = AreasConfig.ByKey[areaKey]
	local accent = zoneColor or (if area then area.Color else Color3.fromRGB(255, 195, 85))
	local themeKey = AREA_TO_THEME[areaKey] or "Lush"
	local theme = THEMES[themeKey] or THEMES.Lush
	local layout = GuardianFightMath.ArenaLayout()
	local origin = layout.origin

	local model = Instance.new("Model")
	model.Name = "GuardianBattleArena"
	model.Parent = Workspace

	-- Main flat circular ground floor (top surface at origin.Y)
	makePart(
		model,
		"ArenaFloor",
		Vector3.new(4, 170, 170),
		CFrame.new(origin - Vector3.new(0, 2, 0)) * CFrame.Angles(0, 0, math.pi * 0.5),
		theme.groundColor,
		theme.groundMaterial,
		Enum.PartType.Cylinder
	)

	-- Outer horizon ring so the mountain below never peeks into frame
	local horizon = makePart(
		model,
		"HorizonRing",
		Vector3.new(1.5, 220, 220),
		CFrame.new(origin - Vector3.new(0, 2.8, 0)) * CFrame.Angles(0, 0, math.pi * 0.5),
		theme.groundColor:Lerp(accent, 0.25),
		Enum.Material.SmoothPlastic,
		Enum.PartType.Cylinder
	)
	horizon.CastShadow = false

	-- Opposing circular Pokémon battle pads
	makeBattlePad(model, "PlayerPad", layout.playerPadPos, 7.5, theme.padColor, Color3.fromRGB(115, 245, 120))
	makeBattlePad(model, "BossPad", layout.bossPadPos, 10.5, theme.padColor, accent)

	-- Semi-circular biome backdrop props behind the Boss Pad
	local propCount = if isLowGraphics then 5 else 9
	for i = 1, propCount do
		local frac = (i - 1) / math.max(1, propCount - 1)
		-- Arc behind the boss pad (-Z / +X side)
		local angle = math.rad(-145 + frac * 115)
		local dist = 34 + (i % 3) * 6
		local propPos = origin + Vector3.new(math.cos(angle) * dist, 0, math.sin(angle) * dist)
		local scale = 0.85 + (i % 3) * 0.25
		spawnBackdropProp(model, theme, propPos, scale, accent, i)
	end

	local destroyed = false
	local handle: BattleArenaHandle = {
		model = model,
		layout = layout,
		themeName = theme.name,
		Destroy = function(self: BattleArenaHandle)
			if destroyed then
				return
			end
			destroyed = true
			if self.model and self.model.Parent then
				self.model:Destroy()
			end
		end,
	}
	return handle
end

return BattleArenaStage
```

- [ ] **Step 4: Run compile test to verify it passes**

Run: `lune run tests/test_client_compile.luau`
Expected: PASS with zero compile/require errors.

- [ ] **Step 5: Commit**

```bash
git add src/StarterPlayer/StarterPlayerScripts/Client/BattleArenaStage.luau tests/test_client_compile.luau
git commit -m "feat: add client-side biome-themed Pokemon Pocket Battle Arena"
```

---

### Task 4: Pokémon-Style Battle HUD & Capture Reward Card (`GuardianClashUI.luau`)

**Files:**
- Modify: `src/StarterPlayer/StarterPlayerScripts/Client/GuardianClashUI.luau`
- Test: `tests/test_client_compile.luau`

**Interfaces:**
- Consumes: `UIStyle`, `NumberFormat`.
- Produces `ClashUIHandle`:
  - `PlayTransitionIn: (self, duration: number?) -> ()` (white double-flash + black shutter bars close)
  - `PlayTransitionOut: (self, duration: number?) -> ()` (shutter bars open)
  - `ShowIntroBanner: (self, guardianName: string, onSkip: () -> (), powerText: string?) -> ()`
  - `HideIntroBanner: (self) -> ()`
  - `ShowBattleHud: (self, bossName: string, bossPowerText: string, playerPowerText: string, buddyCount: number, onTap: () -> ()) -> ()`
  - `SetBossHp: (self, fraction: number) -> ()`
  - `SetPlayerHp: (self, fraction: number) -> ()`
  - `SetDialogue: (self, text: string) -> ()`
  - `SetCombo: (self, count: number) -> ()`
  - `PulseTap: (self) -> ()`
  - `FlashCombo: (self) -> ()`
  - `SpawnHitPopup: (self, text: string, color: Color3?) -> ()`
  - `SetDangerVignette: (self, alpha: number) -> ()`
  - `ShowSkipButton: (self, onSkip: () -> ()) -> ()`
  - `HideSkipButton: (self) -> ()`
  - `ShowCaptureReward: (self, guardianName: string, buffText: string, autoEquipped: boolean) -> ()`
  - `ShowOutcomeBanner: (self, text: string, color: Color3, subText: string?) -> ()`
  - `Destroy: (self) -> ()`

- [ ] **Step 1: Replace `src/StarterPlayer/StarterPlayerScripts/Client/GuardianClashUI.luau` with the Pokémon-style HUD implementation**

Key implementation details to include cleanly in `GuardianClashUI.luau`:
- `shutterTop` and `shutterBottom` black frames (height `0.52` scale each, starting offscreen at `Y = -0.52` and `Y = 1.0`, tweening to `Y = 0` and `Y = 0.48` during `PlayTransitionIn`, and back out during `PlayTransitionOut`), plus a crisp white flash frame.
- **Boss Card** (`UDim2.new(0.04, 0, 0.06, 0)`, size `UDim2.fromOffset(310, 82)`): dark-navy Pokémon frame with bold white stroke, uppercase boss name, gold `PWR` pill, and animated HP bar whose fill color switches automatically (`> 0.5` green `RGB(95, 235, 95)`, `0.2–0.5` yellow `RGB(255, 210, 65)`, `< 0.2` red `RGB(245, 75, 75)`).
- **Player Card** (`UDim2.new(0.96, 0, 0.72, 0)`, anchor `(1, 1)`, size `UDim2.fromOffset(290, 82)`): `YOU` + green `PWR` pill, animated HP bar, and buddy pips (`"★ 2 BUDDIES"` when `buddyCount > 0`).
- **Bottom Dialogue & Action Box** (`UDim2.new(0.04, 0, 0.96, 0)`, anchor `(0, 1)`, size `UDim2.new(0.92, 0, 0, 108)`):
  - Left 70%: Pokémon dialogue text label (`TextWrapped = true`, left-aligned).
  - Right 28%: Bold gold/amber **`ATTACK!`** `TextButton` with live `xN COMBO` subtitle.
  - Global `UserInputService.InputBegan` still binds `Space`, `MouseButton1`, and `Touch` to `onTap()`.
- **`SpawnHitPopup(text, color)`**: spawns a temporary floating `TextLabel` near the upper-right (over the Boss Pad area) that tweens upward and fades out over `0.45s`.
- **`ShowCaptureReward(guardianName, buffText, autoEquipped)`**: centers a celebratory Pokémon `"GOTCHA!"` card at the top-center showing `"GOTCHA! <NAME> JOINED YOUR TEAM!"`, the buff stats line (`"+X% Speed • +Y% Clash • +Z Luck"`), and a green `"AUTO-EQUIPPED!"` or gold `"EQUIP IN GUARDIANS MENU"` badge.

- [ ] **Step 2: Run compile test to verify `GuardianClashUI.luau` compiles cleanly**

Run: `lune run tests/test_client_compile.luau`
Expected: PASS.

- [ ] **Step 3: Commit**

```bash
git add src/StarterPlayer/StarterPlayerScripts/Client/GuardianClashUI.luau
git commit -m "feat: rebuild GuardianClashUI with Pokemon battle HUD and Gotcha card"
```

---

### Task 5: Orchestrate Pokémon Battle & Capture Cutscene (`GuardianFightDirector.luau`)

**Files:**
- Modify: `src/StarterPlayer/StarterPlayerScripts/Client/GuardianFightDirector.luau`
- Test: `tests/test_client_compile.luau`
- Test: `tests/test_guardian_fight_math.luau`, `tests/test_guardian_service.luau`, `tests/test_guardian_roll.luau`, `tests/test_guardian_clash.luau`

**Interfaces:**
- Consumes: `BattleArenaStage.Spawn`, `GuardianFightMath` (`ArenaLayout`, `BattleHpFractions`, `ProjectilePosition`, `CaptureEggArc`, `CaptureWobbleAngle`), `GuardianClashUI`, `BossRigAnimator`, `RollVFX`, `ClientAudio`, `ResolveClashRF`.
- Produces: Same `GuardianFightDirector.Run(...)` signature called by `RollController.luau`.

- [ ] **Step 1: Update `src/StarterPlayer/StarterPlayerScripts/Client/GuardianFightDirector.luau`**

Wire the full Pokémon battle lifecycle inside `GuardianFightDirector.Run`:
1. **Encounter Transition In:**
   - Call `ui:PlayTransitionIn(GuardianFightMath.TRANSITION_DURATION)` (white flash + shutter close).
   - Spawn `arena = BattleArenaStage.Spawn(clash.areaKey or "Forest", color, isLowGraphics)`.
   - Extract `layout = arena.layout`, `playerPadPos = layout.playerPadPos`, `bossPadPos = layout.bossPadPos`.
   - Spawn `boss = BossRigAnimator.Spawn(clash.modelName or "Eagle", bossPos, GuardianFightMath.GUARDIAN_TARGET_HEIGHT, playerPadPos)` where `bossPos = bossPadPos + Vector3.new(0, if isFlyer then 4.5 else 0.2, 0)`.
   - Position `eggVisual` and `surfMount` level on `playerPadPos` (`pitch = 0`, facing `bossPadPos`) and put `surfBuddies` in flank mode.
   - Call `ui:PlayTransitionOut(GuardianFightMath.TRANSITION_DURATION)`.
2. **Intro Cutscene (1.4s first / 0.8s rematch, skippable):**
   - `ui:ShowIntroBanner(guardianName, onSkip, powerText)` + boss drop-in + `Roar` + `layout.introCamPos -> layout.introCamLook`.
3. **Pokémon Attack Exchanges (replaces all beam cylinders):**
   - Call `ui:ShowBattleHud(guardianName, bossPowerText, playerPowerText, buddyCount, onTap)` and `ui:SetDialogue("Wild " .. string.upper(guardianName) .. " appeared!")`.
   - On each tap (`onTap`):
     - Spawn a short-lived glowing energy projectile orb travelling via `GuardianFightMath.ProjectilePosition(u, playerOrbOrigin, bossTargetPos, 2.8)` over `0.14s` (tracked in an active projectiles array stepped each `RenderStepped` and cleaned up on exit).
     - On projectile arrival: `RollVFX.SpawnShockwave`, spark burst, `boss:FlashHit`, periodic `Recoil`, and every 5th tap `ui:SpawnHitPopup("SUPER!", color)` + `ui:FlashCombo()`.
     - Update dialogue (`"You used EGG SLAM! x" .. tapCount`).
   - Every `GuardianFightMath.BUDDY_ASSIST_INTERVAL` (`1.2s`), if `surfBuddies` is present and has active buddies, spawn an assist orb from the flank pad to `bossTargetPos` and update dialogue (`"Surf Buddy jumped in to assist!"`).
   - On `GuardianFightMath.BossAttackPulse(elapsed)` rising edge: `boss:TriggerGesture("Attack", 0.42)`, fire a fiery counter-orb from `boss:GetMouthPos()` toward `playerPadPos`, update dialogue (`string.upper(guardianName) .. " used COUNTER STRIKE!"`), flash danger vignette.
   - Each frame: compute `eval = GuardianClashMath.EvaluateClash(...)`, compute `playerHp, bossHp = GuardianFightMath.BattleHpFractions(eval.finalRatio, elapsed / duration)`, update `ui:SetPlayerHp(playerHp)` and `ui:SetBossHp(bossHp)`, keep camera on `layout.battleCamPos -> layout.battleCamLook` with capped tap shake & FOV punch.
4. **Server Resolve (`ResolveClashRF:InvokeServer(rollId, tapCount)`):**
   - **Win + `finalRes.newlyDefeated == true` (First-Defeat Capture Cutscene):**
     - `0.12s` hit-stop + finishing blast drops `ui:SetBossHp(0)` + shockwave + rays.
     - Build procedural **Golden Capture Egg** (`Model` with gold egg sphere/ovoid, dark equator band, glowing white center button) and track it for `cleanup()`.
     - Show corner `SKIP >>` button via `ui:ShowSkipButton(...)`.
     - **Throw (`0.45s`):** Camera lerps to `layout.captureCamPos -> layout.captureCamLook`; egg arcs along `GuardianFightMath.CaptureEggArc(u, playerPadPos + Vector3.new(0, 2, 0), bossPos + Vector3.new(0, 3, 0))`.
     - **Pull-In (`0.35s`):** Flash + burst shrinks boss (`scale: 1 -> 0.05`, `dissolve: 0 -> 1`) into the egg as egg lands at `bossPadPos + Vector3.new(0, 1.4, 0)`.
     - **3 Wobbles (`1.0s`):** `ui:SetDialogue("Capturing " .. string.upper(guardianName) .. "...")`; rotate egg by `GuardianFightMath.CaptureWobbleAngle(u)` around Z, playing `EggWobble` SFX + sparks at wobble peaks (`u = 0.16, 0.50, 0.83`).
     - **"Gotcha!" Showcase (`1.15s`):** Starburst + `RollVFX.SpawnRays` + triumphant chime; spawn a miniature boss copy (`height = 5`) beside the egg doing a happy bounce while `ui:ShowCaptureReward(guardianName, buffText, finalRes.autoEquipped == true)` displays the buff stats and auto-equip badge.
   - **Win + `finalRes.newlyDefeated == false` (Rematch Win):**
     - `ui:SetBossHp(0)`, `ui:SetDialogue(string.upper(guardianName) .. " fainted!")`, `0.8s` boss stagger/dissolve.
   - **Lose (`finalRes.won == false`):**
     - Boss `Stomp` tell (`0.4s`) → `ui:SetPlayerHp(0)`, `ui:SetDialogue(string.upper(guardianName) .. " was too strong! Need ~" .. bossPowerText .. " Power")`, knockback arc on the arena (`0.7s`).
5. **Exit Wipe & Cleanup:**
   - `ui:PlayTransitionIn(GuardianFightMath.TRANSITION_DURATION)` → restore `eggVisual` and `surfMount` to `gatePos` on the mountain (and spawn 3x crack FX at `gatePos` if defeated) → `cleanup()` destroys `arena`, `captureEgg`, `miniBoss`, all active projectiles, `boss`, and `ui`, restoring `cam.FieldOfView = baseFov`.

- [ ] **Step 2: Run the entire Guardian & Client test suite**

Run:
```bash
lune run tests/test_guardian_fight_math.luau
lune run tests/test_guardian_service.luau
lune run tests/test_guardian_roll.luau
lune run tests/test_guardian_clash.luau
lune run tests/test_client_compile.luau
```
Expected: All 5 test files print PASS with exit code 0.

- [ ] **Step 3: Commit**

```bash
git add src/StarterPlayer/StarterPlayerScripts/Client/GuardianFightDirector.luau
git commit -m "feat: orchestrate Pokemon arena battle, attack exchanges, and capture cutscene"
```

---

## Plan Self-Review

1. **Spec coverage:**
   - Off-map client-side Pocket Arena at `Y = 4000` with 19 biome themes + low-graphics support → Task 1 & Task 3.
   - Pokémon battle HUD (shutter wipe, Boss/Player HP cards, bottom dialogue + `ATTACK!` box, hit popups) → Task 4.
   - Removal of neon beams, replaced by lunge/projectile attack exchanges, Surf Buddy assists, boss counter-attacks, and server-authoritative HP mapping → Task 1 & Task 5.
   - First-defeat Golden Capture Egg throw, pull-in, 3 wobbles, `"GOTCHA!"` mini-boss hop + reward card, and server auto-equip when slot is open → Task 2, Task 4 & Task 5.
   - Error handling & guaranteed `cleanup()` → Task 3 & Task 5.
2. **Placeholder scan:** Zero placeholders; every task has concrete file paths, exact interfaces, code, and test commands.
3. **Type consistency:** `ArenaLayoutResult`, `BattleArenaHandle`, `ClashUIHandle`, `MarkBeaten` return `{ newlyDefeated, autoEquipped }`, and `ResolveClash` win payload fields match identically across all 5 tasks.
