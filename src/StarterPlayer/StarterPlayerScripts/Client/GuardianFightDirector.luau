--!strict
-- Orchestrates the Turn-Based Guardian Boss Fight, Placeholder Animations & Cutscenes:
--   1. Blue/Red Diagonal Split Intro ("Curtain Reveal") while spawning off-map Pocket Arena at Y = 4000
--   2. Arena Staging: LocalPlayer avatar on PlayerPad, Surf Buddies flanking, Boss on BossPad, egg/surfMount parked at gatePos
--   3. Turn-Based Timing Loop (Player-first):
--      - Hit 1: Vertical Moving Power Bar ONLY -> locks barPos
--      - Hits 2+: Windup + Circular Bonus Ring ONLY -> evaluates "perfect" / "great" / "none"
--      - Procedural Player Attack ("Charge -> Dash Strike")
--      - Win Check -> if boss survives, Procedural Boss Attack ("Red Telegraph -> Lunge Slam")
--   4. Server-Authoritative Turn Replay via Roll_ResolveGuardianClash:InvokeServer(rollId, turns)
--   5. Outcome Cutscenes:
--      - Win: Boss Defeat Cutscene ("KO Stagger -> Spiral Pop") -> Reward Cutscene (New Surf Buddy or Gate Cleared)
--      - Lose: Boss Heavy Slam + Player Knockback + Defeated Banner
--   6. Guaranteed Cleanup & Restore of character, eggVisual, surfMount, surfBuddies, camera, and arena.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Config = ReplicatedStorage:WaitForChild("Config")
local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local GuardiansConfig = require(Config:WaitForChild("GuardiansConfig"))
local GuardianClashMath = require(Shared:WaitForChild("GuardianClashMath"))
local GuardianFightMath = require(Shared:WaitForChild("GuardianFightMath"))
local NumberFormat = require(Shared:WaitForChild("NumberFormat"))
local SlopeMath = require(Shared:WaitForChild("SlopeMath"))
local SurfMath = require(Shared:WaitForChild("SurfMath"))
local BattleArenaStage = require(script.Parent:WaitForChild("BattleArenaStage"))
local BossFightSFX = require(script.Parent:WaitForChild("BossFightSFX"))
local BossFightVFX = require(script.Parent:WaitForChild("BossFightVFX"))
local BossRigAnimator = require(script.Parent:WaitForChild("BossRigAnimator"))
local ClientAudio = require(script.Parent:WaitForChild("ClientAudio"))
local GuardianClashUI = require(script.Parent:WaitForChild("GuardianClashUI"))
local RollVFX = require(script.Parent:WaitForChild("RollVFX"))

local ResolveClashRF = Remotes:WaitForChild("Roll_ResolveGuardianClash") :: RemoteFunction

local GuardianFightDirector = {}

local COLOR_GOLD = Color3.fromRGB(255, 215, 65)
local COLOR_GREEN = Color3.fromRGB(110, 245, 120)
local COLOR_RED = Color3.fromRGB(255, 80, 70)
local COLOR_CYAN = Color3.fromRGB(115, 235, 255)
local BATTLE_FOV = 54

type StageContext = {
	ui: GuardianClashUI.ClashUIHandle,
	vfx: BossFightVFX.BossVfxHandle,
	sfx: BossFightSFX.SfxSession,
	layout: GuardianFightMath.ArenaLayoutResult,
	boss: BossRigAnimator.BossHandle?,
	bossPos: Vector3,
	playerPadPos: Vector3,
	bossPadPos: Vector3,
	playerStandPos: Vector3,
	lungeDir: Vector3,
	cam: Camera?,
	color: Color3,
	shakeScale: number,
	isLowGraphics: boolean,
	guardianName: string,
	modelName: string,
	areaKey: string,
	stepBoss: (now: number) -> number,
	setPlayerPose: (pos: Vector3, lookAtPos: Vector3, pitch: number?, yaw: number?, roll: number?) -> (),
	updateBuddies: (anchorPos: Vector3, elapsed: number, dt: number) -> (),
	flashPlayerHit: (flashColor: Color3, duration: number) -> (),
	setChargeAura: (visible: boolean, auraColor: Color3?, pulse: number?) -> (),
	setMiniBoss: (handle: BossRigAnimator.BossHandle?) -> (),
}

local function setEggPivot(eggVisual: Instance?, pos: Vector3, spinX: number, lookAtPos: Vector3?)
	if not eggVisual then
		return
	end
	local cf: CFrame
	if lookAtPos then
		local flatTarget = Vector3.new(lookAtPos.X, pos.Y, lookAtPos.Z)
		if (flatTarget - pos).Magnitude > 0.05 then
			cf = CFrame.lookAt(pos, flatTarget) * CFrame.Angles(-spinX, 0, 0)
		else
			cf = CFrame.new(pos) * CFrame.Angles(-spinX, 0, 0)
		end
	else
		cf = CFrame.new(pos) * CFrame.Angles(-spinX, 0, 0)
	end
	if eggVisual:IsA("Model") then
		eggVisual:PivotTo(cf)
	elseif eggVisual:IsA("BasePart") then
		eggVisual.CFrame = cf
	end
end

local function computeHipToRoot(char: Model?, hrp: BasePart?, hum: Humanoid?): number
	if not (char and hrp) then
		return 3.0
	end
	if hum and hum.RigType == Enum.HumanoidRigType.R15 and hum.HipHeight > 0 then
		return hum.HipHeight + hrp.Size.Y * 0.5
	end
	local leg = char:FindFirstChild("Left Leg") or char:FindFirstChild("LeftLowerLeg")
	local legH = if leg and leg:IsA("BasePart") then leg.Size.Y else 2.0
	return hrp.Size.Y * 0.5 + legH
end

local function colorForBarPos(barPos: number): Color3
	if barPos >= 0.85 then
		return Color3.fromRGB(68, 240, 96)
	elseif barPos >= 0.6 then
		return Color3.fromRGB(168, 240, 78)
	elseif barPos >= 0.4 then
		return COLOR_GOLD
	elseif barPos >= 0.2 then
		return Color3.fromRGB(255, 148, 52)
	end
	return Color3.fromRGB(245, 72, 72)
end

local function formatBuffText(buff: any, areaKey: string): string
	local resolved = buff
	if typeof(resolved) ~= "table" then
		local entry = GuardiansConfig.ByAreaKey[areaKey]
		resolved = if entry then entry.Buff else nil
	end
	if typeof(resolved) ~= "table" then
		return "Surf Buddy Unlocked!"
	end
	local speedPct = math.floor(((resolved.SpeedMult or 0) :: number) * 100 + 0.5)
	local clashPct = math.floor(((resolved.ClashMult or 0) :: number) * 100 + 0.5)
	local luckBonus = math.floor(((resolved.LuckBonus or 0) :: number) + 0.5)
	return string.format("+%d%% Speed  •  +%d%% Clash  •  +%d Luck", speedPct, clashPct, luckBonus)
end

local function applyBattleCamera(
	cam: Camera?,
	layout: GuardianFightMath.ArenaLayoutResult,
	elapsed: number,
	shake: number,
	fovOffset: number
)
	if not cam then
		return
	end
	local swayX = math.sin(elapsed * 1.3) * 0.22
	local swayY = math.cos(elapsed * 1.7) * 0.14
	local sx = if shake > 0.001 then (math.random() - 0.5) * shake else 0
	local sy = if shake > 0.001 then (math.random() - 0.5) * shake else 0
	cam.CFrame = CFrame.lookAt(
		layout.battleCamPos + Vector3.new(swayX + sx, swayY + sy, 0),
		layout.battleCamLook
	)
	cam.FieldOfView = BATTLE_FOV + fovOffset
end

-- ============================================================================
-- Procedural Placeholder Animations (isolated for future AnimationTrack swap)
-- ============================================================================

local function playPlayerAttack(
	ctx: StageContext,
	barPos: number,
	bonus: string,
	stats: GuardianClashMath.BattleStats,
	bossHp: number
): number
	local strikePos = Vector3.new(ctx.bossPadPos.X, ctx.playerStandPos.Y, ctx.bossPadPos.Z) - ctx.lungeDir * 6
	local bossHitPos = ctx.bossPos + Vector3.new(0, 4.5, 0)
	local isBonus = bonus == "perfect" or bonus == "great"
	local isPerfect = bonus == "perfect"

	-- Dash forward (0.16s, -25 deg tilt forward) + Surf Buddies hop
	local dashDur = 0.16
	local dashStart = os.clock()
	while (os.clock() - dashStart) < dashDur do
		local now = os.clock()
		local u = math.clamp((now - dashStart) / dashDur, 0, 1)
		local ease = u * u
		local dt = ctx.stepBoss(now)
		local pos = ctx.playerStandPos:Lerp(strikePos, ease)
		ctx.setPlayerPose(pos, ctx.bossPadPos, math.rad(-25) * ease, 0, 0)
		local hopY = math.sin(u * math.pi) * 2.4
		ctx.updateBuddies(ctx.playerPadPos + Vector3.new(0, 1.8 + hopY, 0), now - dashStart, dt)
		applyBattleCamera(ctx.cam, ctx.layout, now, 0, -1.2 * ease)
		RunService.RenderStepped:Wait()
	end

	-- Impact & Damage calculation
	local dmg = GuardianClashMath.ComputeTurnDamage(stats.baseAttack, barPos, bonus)
	local nextBossHp = math.max(0, bossHp - dmg)
	ctx.ui:SetBossHp(nextBossHp, stats.bossMaxHp)

	local impactColor = if isPerfect then COLOR_GOLD elseif bonus == "great" then COLOR_GREEN else colorForBarPos(barPos)
	RollVFX.SpawnShockwave(bossHitPos, impactColor, if isPerfect then 20 elseif bonus == "great" then 15 else 11, 0.34)
	RollVFX.EmitBurst(bossHitPos, {
		Count = if ctx.isLowGraphics then 8 else (if isBonus then 24 else 14),
		Color = ColorSequence.new(Color3.new(1, 1, 1), impactColor),
		Speed = NumberRange.new(10, if isBonus then 24 else 17),
		Lifetime = NumberRange.new(0.25, 0.55),
	})

	local dmgText = "-" .. NumberFormat.Format(dmg) .. (if isPerfect then " CRIT!" else "")
	ctx.ui:SpawnHitPopup(dmgText, impactColor, isBonus)
	if isPerfect then
		ctx.ui:SpawnHitPopup("PERFECT! +50%", COLOR_GOLD, true)
	elseif bonus == "great" then
		ctx.ui:SpawnHitPopup("GREAT! +25%", COLOR_GREEN, true)
	end

	ctx.sfx:PlayUiHitBonus(bonus)

	if ctx.boss then
		ctx.boss:FlashHit(if isPerfect then COLOR_GOLD else Color3.new(1, 1, 1), 0.14)
		ctx.boss:TriggerGesture("Recoil", 0.35)
	end

	local shake = (if isPerfect then 1.1 elseif bonus == "great" then 0.8 else 0.45) * ctx.shakeScale
	local fovKick = if isPerfect then 4.5 elseif bonus == "great" then 3.0 else 1.5

	-- Hit-stop & golden rays on bonus hits (0.07s)
	if isBonus then
		if ctx.cam then
			RollVFX.SpawnRays(
				bossHitPos,
				ctx.cam.CFrame.Position,
				if isPerfect then COLOR_GOLD else COLOR_GREEN,
				12,
				15,
				0.42
			)
		end
		local hsStart = os.clock()
		while (os.clock() - hsStart) < 0.07 do
			local now = os.clock()
			ctx.stepBoss(now)
			applyBattleCamera(ctx.cam, ctx.layout, now, shake, fovKick)
			RunService.RenderStepped:Wait()
		end
	end

	-- Return player to pad (0.22s) while boss does a 2.5-stud knockback hop
	local retDur = 0.22
	local retStart = os.clock()
	while (os.clock() - retStart) < retDur do
		local now = os.clock()
		local u = math.clamp((now - retStart) / retDur, 0, 1)
		local dt = ctx.stepBoss(now)
		local pos = strikePos:Lerp(ctx.playerStandPos, u)
		ctx.setPlayerPose(pos, ctx.bossPadPos, math.rad(-25) * (1 - u), 0, 0)

		if ctx.boss then
			local kbWave = math.sin(u * math.pi)
			local kbOffset = ctx.lungeDir * (2.5 * kbWave) + Vector3.new(0, 1.4 * kbWave, 0)
			ctx.boss:SetTransform(ctx.bossPos + kbOffset, ctx.playerPadPos)
		end

		ctx.updateBuddies(ctx.playerPadPos + Vector3.new(0, 1.8, 0), now - retStart, dt)
		applyBattleCamera(ctx.cam, ctx.layout, now, shake * (1 - u), fovKick * (1 - u))
		RunService.RenderStepped:Wait()
	end

	ctx.setPlayerPose(ctx.playerStandPos, ctx.bossPadPos, 0, 0, 0)
	if ctx.boss then
		ctx.boss:SetTransform(ctx.bossPos, ctx.playerPadPos)
	end
	return nextBossHp
end

local function playBossAttack(
	ctx: StageContext,
	stats: GuardianClashMath.BattleStats,
	playerHp: number
): number
	-- 0.4s beat before boss acts
	local beatStart = os.clock()
	while (os.clock() - beatStart) < 0.4 do
		local now = os.clock()
		local dt = ctx.stepBoss(now)
		ctx.setPlayerPose(ctx.playerStandPos, ctx.bossPadPos, 0, 0, 0)
		ctx.updateBuddies(ctx.playerPadPos + Vector3.new(0, 1.8, 0), now - beatStart, dt)
		applyBattleCamera(ctx.cam, ctx.layout, now, 0, 0)
		RunService.RenderStepped:Wait()
	end

	ctx.ui:SpawnHitPopup("BOSS ATTACKS!", COLOR_RED, false)

	-- Telegraph (0.35s)
	if ctx.boss then
		ctx.boss:TriggerGesture("Attack", 0.5)
		ctx.boss:FlashHit(COLOR_RED, 0.25)
	end
	RollVFX.SpawnGroundRing(ctx.bossPadPos, 0, COLOR_RED, 13, 0.4, 0.15)
	ClientAudio.PlaySound("BassHit", 0.48, 0.72)

	local teleDur = 0.35
	local teleStart = os.clock()
	while (os.clock() - teleStart) < teleDur do
		local now = os.clock()
		local dt = ctx.stepBoss(now)
		if ctx.boss then
			ctx.boss:SetTransform(ctx.bossPos, ctx.playerPadPos)
		end
		ctx.setPlayerPose(ctx.playerStandPos, ctx.bossPadPos, 0, 0, 0)
		ctx.updateBuddies(ctx.playerPadPos + Vector3.new(0, 1.8, 0), now - teleStart, dt)
		applyBattleCamera(ctx.cam, ctx.layout, now, 0.2 * ctx.shakeScale, 0)
		RunService.RenderStepped:Wait()
	end

	-- Strike Lunge (0.20s)
	local bossLungePos = ctx.bossPos - ctx.lungeDir * 7.5
	local lungeDur = 0.20
	local lungeStart = os.clock()
	while (os.clock() - lungeStart) < lungeDur do
		local now = os.clock()
		local u = math.clamp((now - lungeStart) / lungeDur, 0, 1)
		local dt = ctx.stepBoss(now)
		if ctx.boss then
			ctx.boss:SetTransform(ctx.bossPos:Lerp(bossLungePos, u * u), ctx.playerPadPos)
		end
		ctx.setPlayerPose(ctx.playerStandPos, ctx.bossPadPos, 0, 0, 0)
		ctx.updateBuddies(ctx.playerPadPos + Vector3.new(0, 1.8, 0), now - lungeStart, dt)
		applyBattleCamera(ctx.cam, ctx.layout, now, 0.3 * ctx.shakeScale, 0)
		RunService.RenderStepped:Wait()
	end

	-- Impact on Player Pad
	local nextPlayerHp = math.max(0, playerHp - stats.bossDamage)
	ctx.ui:SetPlayerHp(nextPlayerHp, stats.playerMaxHp)
	ctx.ui:SpawnHitPopup("-" .. tostring(stats.bossDamage), COLOR_RED, true)
	ctx.ui:SetDangerVignette(0.32)
	ctx.flashPlayerHit(COLOR_RED, 0.24)
	ClientAudio.PlaySound("BassHit", 0.7, 0.65)

	RollVFX.SpawnGroundRing(ctx.playerPadPos, 0, COLOR_RED, 11, 0.35, 0.15)
	RollVFX.SpawnShockwave(ctx.playerStandPos, COLOR_RED, 12, 0.32)
	RollVFX.EmitBurst(ctx.playerStandPos, {
		Count = if ctx.isLowGraphics then 6 else 16,
		Color = ColorSequence.new(COLOR_RED, Color3.fromRGB(255, 190, 90)),
		Speed = NumberRange.new(8, 18),
		Lifetime = NumberRange.new(0.25, 0.5),
	})

	-- Return boss (0.25s) + Player 2-stud recoil + decaying shake/vignette
	local retDur = 0.25
	local retStart = os.clock()
	while (os.clock() - retStart) < retDur do
		local now = os.clock()
		local u = math.clamp((now - retStart) / retDur, 0, 1)
		local dt = ctx.stepBoss(now)
		if ctx.boss then
			ctx.boss:SetTransform(bossLungePos:Lerp(ctx.bossPos, u), ctx.playerPadPos)
		end
		local recoilWave = math.sin(u * math.pi)
		local recoilPos = ctx.playerStandPos - ctx.lungeDir * (2.0 * recoilWave)
		ctx.setPlayerPose(recoilPos, ctx.bossPadPos, math.rad(14) * recoilWave, 0, 0)
		ctx.updateBuddies(ctx.playerPadPos + Vector3.new(0, 1.8, 0), now - retStart, dt)
		ctx.ui:SetDangerVignette(0.32 * (1 - u))
		applyBattleCamera(ctx.cam, ctx.layout, now, 0.85 * ctx.shakeScale * (1 - u), 2.5 * (1 - u))
		RunService.RenderStepped:Wait()
	end

	ctx.ui:SetDangerVignette(0)
	ctx.setPlayerPose(ctx.playerStandPos, ctx.bossPadPos, 0, 0, 0)
	if ctx.boss then
		ctx.boss:SetTransform(ctx.bossPos, ctx.playerPadPos)
	end
	return nextPlayerHp
end

local function playBossDefeatCutscene(ctx: StageContext, bossMaxHp: number): boolean
	ctx.ui:SetBossHp(0, bossMaxHp)
	local skipped = false
	ctx.ui:ShowSkipButton(function()
		skipped = true
	end)

	-- 1. Hit-Stop (0.14s) with white flash, KO impact SFX, and camera punch (FOV 54 -> 44)
	local hsDur = 0.14
	ctx.ui:FlashScreen(Color3.new(1, 1, 1), 0.55, 0.16)
	ctx.sfx:PlayKoImpact()
	local hsStart = os.clock()
	while not skipped and (os.clock() - hsStart) < hsDur do
		local now = os.clock()
		local u = math.clamp((now - hsStart) / hsDur, 0, 1)
		ctx.stepBoss(now)
		if ctx.cam then
			ctx.cam.CFrame = CFrame.lookAt(ctx.layout.battleCamPos, ctx.bossPos + Vector3.new(0, 4, 0))
			ctx.cam.FieldOfView = BATTLE_FOV - 10 * u
		end
		RunService.RenderStepped:Wait()
	end

	-- 2. KO Stagger (0.50s): KO! banner, stagger sparks, ascending crack ticks, boss recoil + flashes
	local stagDur = 0.50
	if not skipped then
		ctx.ui:ShowOutcomeBanner("KO!", COLOR_GOLD, nil)
		ctx.sfx:PlayStaggerTick(1)
		ctx.vfx:SpawnKoStaggerSparks(ctx.bossPos + Vector3.new(0, 4, 0), ctx.color)
		if ctx.boss then
			ctx.boss:FlashHit(Color3.new(1, 1, 1), 0.16)
			ctx.boss:TriggerGesture("Recoil", stagDur)
		end
	end

	local koPitch = (if ctx.boss and ctx.boss.facesPlusZ then -1 else 1) * math.rad(25)
	local secondFlashDone = false
	local stagStart = os.clock()
	while not skipped and (os.clock() - stagStart) < stagDur do
		local now = os.clock()
		local u = math.clamp((now - stagStart) / stagDur, 0, 1)
		local dt = ctx.stepBoss(now)
		if u >= 0.5 and not secondFlashDone then
			secondFlashDone = true
			ctx.sfx:PlayStaggerTick(2)
			ctx.vfx:SpawnKoStaggerSparks(ctx.bossPos + Vector3.new(0, 5, 0), ctx.color)
			if ctx.boss then
				ctx.boss:FlashHit(COLOR_GOLD, 0.16)
			end
		end
		if ctx.boss then
			local shakeX = (math.random() - 0.5) * 2.2
			ctx.boss:SetTransform(
				ctx.bossPos + Vector3.new(shakeX, 0, 0),
				ctx.playerPadPos,
				koPitch * u,
				0,
				0
			)
		end
		ctx.updateBuddies(ctx.playerPadPos + Vector3.new(0, 1.8, 0), now - stagStart, dt)
		if ctx.cam then
			local sx = (math.random() - 0.5) * 0.45 * ctx.shakeScale
			ctx.cam.CFrame = CFrame.lookAt(
				ctx.layout.battleCamPos + Vector3.new(sx, 0, 0),
				ctx.bossPos + Vector3.new(0, 4, 0)
			)
			ctx.cam.FieldOfView = 44
		end
		RunService.RenderStepped:Wait()
	end

	-- 3. Spiral Implosion & Supernova Detonation (0.85s)
	local spiralDur = 0.85
	if not skipped then
		ctx.sfx:PlaySpiralRiser()
	end
	local spiralStart = os.clock()
	while not skipped and (os.clock() - spiralStart) < spiralDur do
		local now = os.clock()
		local u = math.clamp((now - spiralStart) / spiralDur, 0, 1)
		local dt = ctx.stepBoss(now)
		local sample = GuardianFightMath.DefeatSpiralSample(u)
		local liftedPos = ctx.bossPos + Vector3.new(0, sample.heightOffset, 0)
		if ctx.boss then
			ctx.boss:SetScaleAndFade(sample.scale, sample.fade)
			ctx.boss:SetTransform(
				liftedPos,
				ctx.playerPadPos,
				koPitch,
				sample.yawRad,
				0
			)
		end
		ctx.vfx:UpdateImplosionCore(liftedPos + Vector3.new(0, 2.5, 0), u, ctx.color)
		ctx.updateBuddies(ctx.playerPadPos + Vector3.new(0, 1.8, 0), now - spiralStart, dt)
		if ctx.cam then
			ctx.cam.CFrame = CFrame.lookAt(
				ctx.layout.battleCamPos,
				ctx.bossPos + Vector3.new(0, 4 + sample.heightOffset * 0.65, 0)
			)
			ctx.cam.FieldOfView = 44 + 8 * u
		end
		RunService.RenderStepped:Wait()
	end

	if ctx.boss then
		ctx.boss:SetScaleAndFade(0.05, 1)
	end

	local burstPos = ctx.bossPos + Vector3.new(0, 14, 0)
	if skipped then
		ctx.sfx:Cancel()
		ctx.vfx:ClearImplosionCore()
	else
		ctx.ui:FlashScreen(COLOR_GOLD, 0.50, 0.28)
		ctx.vfx:SpawnSupernovaShatter(
			burstPos,
			if ctx.cam then ctx.cam.CFrame.Position else nil,
			ctx.color
		)
		ctx.sfx:PlaySupernovaShatter()
	end

	return skipped
end

local function playRewardCutscene(ctx: StageContext, finalRes: any, phase1Skipped: boolean)
	if finalRes.newlyDefeated == true then
		local skipped = phase1Skipped
		if not skipped then
			ctx.ui:ShowSkipButton(function()
				skipped = true
			end)
		end

		local burstPos = ctx.bossPos + Vector3.new(0, 14, 0)
		local restOrbPos = ctx.bossPadPos + Vector3.new(0, 1.5, 0)

		-- Phase 2A: Golden Orb Drop & Double Bounce (0.75s, skippable)
		if not skipped then
			local dropDur = GuardianFightMath.ORB_DROP_DURATION
			local dropStart = os.clock()
			local lastBounceIndex = 0
			while not skipped and (os.clock() - dropStart) < dropDur do
				local now = os.clock()
				local u = math.clamp((now - dropStart) / dropDur, 0, 1)
				local dt = ctx.stepBoss(now)
				local sample = GuardianFightMath.OrbDropSample(u, burstPos, ctx.bossPadPos)
				ctx.vfx:UpdateRewardOrb(sample.pos, 1.0, 0.2)
				if sample.bounceIndex > lastBounceIndex then
					lastBounceIndex = sample.bounceIndex
					ctx.vfx:SpawnOrbBounceRing(ctx.bossPadPos)
					ctx.sfx:PlayOrbBounce(sample.bounceIndex)
				end
				ctx.updateBuddies(ctx.playerPadPos + Vector3.new(0, 1.8, 0), now - dropStart, dt)
				if ctx.cam then
					local camPos = ctx.layout.battleCamPos:Lerp(ctx.layout.captureCamPos, u * 0.65)
					ctx.cam.CFrame = CFrame.lookAt(camPos, sample.pos)
					ctx.cam.FieldOfView = 52 - 2 * u
				end
				RunService.RenderStepped:Wait()
			end
		end

		-- Phase 2B: Pedestal Spotlight & Hatch Swell (0.50s, skippable)
		if not skipped then
			ctx.vfx:StartPedestalSpotlight(ctx.bossPadPos, ctx.color)
			local hatchDur = GuardianFightMath.ORB_HATCH_DURATION
			local hatchStart = os.clock()
			while not skipped and (os.clock() - hatchStart) < hatchDur do
				local now = os.clock()
				local elapsed = now - hatchStart
				local u = math.clamp(elapsed / hatchDur, 0, 1)
				local dt = ctx.stepBoss(now)
				local pulse = 0.5 + 0.5 * math.sin(elapsed * 28)
				local orbScale = 1.0 + 0.65 * u + 0.14 * pulse
				local glowAlpha = math.clamp(0.25 + 0.75 * u, 0, 1)
				ctx.vfx:UpdateRewardOrb(restOrbPos, orbScale, glowAlpha)
				ctx.vfx:StepPedestalSpotlight(elapsed)
				ctx.updateBuddies(ctx.playerPadPos + Vector3.new(0, 1.8, 0), elapsed, dt)
				if ctx.cam then
					local camPos = ctx.layout.battleCamPos:Lerp(ctx.layout.captureCamPos, 0.65 + 0.35 * u)
					ctx.cam.CFrame = CFrame.lookAt(camPos, restOrbPos)
					ctx.cam.FieldOfView = 50 - 3 * u
				end
				RunService.RenderStepped:Wait()
			end
		end

		ctx.ui:HideSkipButton()

		if skipped then
			ctx.sfx:Cancel()
			ctx.vfx:ClearRewardOrb()
			ctx.vfx:StartPedestalSpotlight(ctx.bossPadPos, ctx.color)
		else
			ctx.ui:FlashScreen(Color3.new(1, 1, 1), 0.45, 0.24)
			ctx.vfx:SpawnPetHatchBurst(restOrbPos, ctx.layout.captureCamPos, ctx.color)
			ctx.sfx:PlayPetHatchBurst()
			ctx.sfx:PlayPetUnlockFanfare()
		end

		-- Phase 3: 3D Pet Showcase & Orbiting Camera
		local miniBasePos = ctx.bossPadPos + Vector3.new(0, 0.2, 0)
		local miniBoss = BossRigAnimator.Spawn(ctx.modelName, miniBasePos, 5, ctx.layout.captureCamPos)
		ctx.setMiniBoss(miniBoss)
		if miniBoss then
			miniBoss:SetScaleAndFade(GuardianFightMath.PetPopScale(0), 0)
		end

		local continued = false
		local buffText = formatBuffText(finalRes.guardianBuff, ctx.areaKey)
		ctx.ui:ShowRewardCard(ctx.guardianName, buffText, finalRes.autoEquipped == true, function()
			continued = true
		end)

		local revStart = os.clock()
		local revDur = GuardianFightMath.REWARD_SHOWCASE_DURATION
		local lastTick = revStart
		local popDone = false
		local nextFireworkAt = 0.9
		while not continued and (os.clock() - revStart) < revDur do
			local now = os.clock()
			local elapsed = now - revStart
			local dt = math.clamp(now - lastTick, 1 / 240, 0.1)
			lastTick = now

			ctx.vfx:StepPedestalSpotlight(elapsed)
			local camPos, lookPos = GuardianFightMath.ShowcaseOrbitCamera(
				elapsed,
				ctx.bossPadPos,
				ctx.layout.captureCamPos
			)

			if miniBoss then
				if not popDone then
					local popAlpha = math.clamp(elapsed / GuardianFightMath.PET_POPIN_DURATION, 0, 1)
					miniBoss:SetScaleAndFade(GuardianFightMath.PetPopScale(popAlpha), 0)
					if popAlpha >= 1 then
						popDone = true
					end
				end
				local hopY = math.abs(math.sin(elapsed * 7.5)) * 2.0
				local twirlYaw = if elapsed > GuardianFightMath.PET_POPIN_DURATION
					then math.sin((elapsed - GuardianFightMath.PET_POPIN_DURATION) * 2.8) * 0.45
					else 0
				miniBoss:SetTransform(miniBasePos + Vector3.new(0, hopY, 0), camPos, 0, twirlYaw, 0)
				miniBoss:Update(dt, elapsed)
			end

			if ctx.cam then
				ctx.cam.CFrame = CFrame.lookAt(camPos, lookPos)
				ctx.cam.FieldOfView = 48
			end

			if not ctx.isLowGraphics and elapsed >= nextFireworkAt then
				nextFireworkAt += 0.9
				ctx.vfx:SpawnCelebrationFirework(ctx.bossPadPos, ctx.color)
				ctx.sfx:PlayFireworkPop()
			end

			RunService.RenderStepped:Wait()
		end
	else
		ctx.ui:HideSkipButton()
		if phase1Skipped then
			return
		end

		ctx.vfx:SpawnPetHatchBurst(
			ctx.bossPos + Vector3.new(0, 4, 0),
			if ctx.cam then ctx.cam.CFrame.Position else nil,
			COLOR_GREEN
		)
		ctx.sfx:PlayGateClearedFanfare()
		ctx.ui:ShowOutcomeBanner("GATE CLEARED!", COLOR_GREEN, ctx.guardianName .. " defeated!")

		local startT = os.clock()
		while (os.clock() - startT) < 1.1 do
			local now = os.clock()
			local dt = ctx.stepBoss(now)
			ctx.updateBuddies(ctx.playerPadPos + Vector3.new(0, 1.8, 0), now - startT, dt)
			applyBattleCamera(ctx.cam, ctx.layout, now, 0, 0)
			RunService.RenderStepped:Wait()
		end
	end
end

local function playLoseSequence(ctx: StageContext, playerMaxHp: number)
	ctx.ui:SetPlayerHp(0, playerMaxHp)
	if ctx.boss then
		ctx.boss:TriggerGesture("Roar", 0.75)
		ctx.boss:FlashHit(COLOR_RED, 0.25)
	end
	RollVFX.SpawnShockwave(ctx.playerStandPos, COLOR_RED, 18, 0.45)
	RollVFX.SpawnGroundRing(ctx.playerPadPos, 0, COLOR_RED, 14, 0.45, 0.15)
	ClientAudio.PlaySound("BassHit", 0.8, 0.62)
	ctx.flashPlayerHit(COLOR_RED, 0.35)

	ctx.ui:ShowOutcomeBanner("DEFEATED!", COLOR_RED, "Train Power or hit Perfect timing!")

	local backDir = -ctx.lungeDir
	local kbDur = 0.7
	local totalDur = 1.2
	local startT = os.clock()
	while (os.clock() - startT) < totalDur do
		local now = os.clock()
		local elapsed = now - startT
		local a = math.clamp(elapsed / kbDur, 0, 1)
		local dt = ctx.stepBoss(now)
		if ctx.boss then
			ctx.boss:SetTransform(ctx.bossPos, ctx.playerPadPos)
		end
		local kbOff, spin = GuardianFightMath.Knockback(a, 14, 6)
		local kbPos = ctx.playerStandPos + backDir * kbOff.Z + Vector3.new(0, kbOff.Y, 0)
		ctx.setPlayerPose(kbPos, ctx.bossPadPos, spin * 0.25, 0, spin * 0.15)
		ctx.updateBuddies(ctx.playerPadPos + Vector3.new(0, 1.8, 0), elapsed, dt)
		if ctx.cam then
			local sx = (math.random() - 0.5) * 0.55 * ctx.shakeScale * (1 - a)
			ctx.cam.CFrame = CFrame.lookAt(ctx.layout.battleCamPos + Vector3.new(sx, 0, 0), kbPos)
			ctx.cam.FieldOfView = BATTLE_FOV
		end
		RunService.RenderStepped:Wait()
	end
end

-- ============================================================================
-- Public Entry Point
-- ============================================================================

function GuardianFightDirector.Run(
	rollId: string,
	clash: any,
	gatePos: Vector3,
	eggVisual: Instance?,
	surfMount: RollVFX.SurfMountHandle?,
	surfBuddies: RollVFX.SurfBuddiesHandle?,
	cam: Camera?,
	zoneColor: Color3?,
	isLowGraphics: boolean?,
	onFightStart: (() -> ())?,
	customResolve: ((turns: { GuardianClashMath.TurnInput }, stats: any, playerHp: number, bossHp: number) -> any)?
): any
	local color = zoneColor or Color3.fromRGB(255, 190, 90)
	local lowGfx = isLowGraphics == true
	local shakeScale = if lowGfx then 0.5 else 1.0
	local areaKey = if typeof(clash.areaKey) == "string" then clash.areaKey else "Forest"
	local guardianName = if typeof(clash.guardianName) == "string" then clash.guardianName else "Guardian"
	local modelName = if typeof(clash.modelName) == "string" then clash.modelName else "Eagle"

	local localPlayer = Players.LocalPlayer
	local playerName = if localPlayer
		then (if #localPlayer.DisplayName > 0 then localPlayer.DisplayName else localPlayer.Name)
		else "Player"

	-- Capture character state for safe restore
	local char: Model? = if localPlayer then localPlayer.Character else nil
	local rawHrp = if char then char:FindFirstChild("HumanoidRootPart") else nil
	local hrp: BasePart? = if rawHrp and rawHrp:IsA("BasePart") then rawHrp else nil
	local hum: Humanoid? = if char then char:FindFirstChildOfClass("Humanoid") else nil

	local savedHrpCF: CFrame? = if hrp then hrp.CFrame else nil
	local savedHrpAnchored: boolean? = if hrp then hrp.Anchored else nil
	local savedAutoRotate: boolean? = if hum then hum.AutoRotate else nil
	local rawRim = if char then char:FindFirstChild("SurfRimHighlight") else nil
	local savedRimHighlight: Highlight? = if rawRim and rawRim:IsA("Highlight") then rawRim else nil
	local savedRimEnabled: boolean? = if savedRimHighlight then savedRimHighlight.Enabled else nil
	local hipToRoot = computeHipToRoot(char, hrp, hum)

	local ui = GuardianClashUI.Create()
	local vfx = BossFightVFX.Create(lowGfx)
	local sfx = BossFightSFX.Create()
	local baseFov = if cam then cam.FieldOfView else 70

	local arena: BattleArenaStage.BattleArenaHandle? = nil
	local boss: BossRigAnimator.BossHandle? = nil
	local miniBoss: BossRigAnimator.BossHandle? = nil
	local chargeAuraPart: Part? = nil
	local playerHitHighlight: Highlight? = nil

	local function destroyStageActors()
		if chargeAuraPart and chargeAuraPart.Parent then
			chargeAuraPart:Destroy()
		end
		chargeAuraPart = nil
		if playerHitHighlight and playerHitHighlight.Parent then
			playerHitHighlight:Destroy()
		end
		playerHitHighlight = nil
		if miniBoss then
			miniBoss:Destroy()
			miniBoss = nil
		end
		if boss then
			boss:Destroy()
			boss = nil
		end
		if arena then
			arena:Destroy()
			arena = nil
		end
	end

	local function restoreMountainState()
		if hrp and hrp.Parent then
			hrp.AssemblyLinearVelocity = Vector3.zero
			hrp.AssemblyAngularVelocity = Vector3.zero
			if savedHrpCF then
				hrp.CFrame = savedHrpCF
			end
			if savedHrpAnchored ~= nil then
				hrp.Anchored = savedHrpAnchored
			else
				hrp.Anchored = false
			end
		end
		if hum and hum.Parent and savedAutoRotate ~= nil then
			hum.AutoRotate = savedAutoRotate
		end
		if savedRimHighlight and savedRimHighlight.Parent and savedRimEnabled ~= nil then
			savedRimHighlight.Enabled = savedRimEnabled
		end
		setEggPivot(eggVisual, gatePos, 0)
		if surfMount then
			surfMount:SetCombatPose("Surf")
			local _, slopePitch = SlopeMath.LogicalToWorld(0, 0)
			surfMount:Update(gatePos, 0, SurfMath.MOUNT_DURATION + 1, gatePos.Y - 2.2, slopePitch, SurfMath.EGG_SURF_SCALE)
		end
		if surfBuddies then
			surfBuddies:SetFlankMode(false)
			surfBuddies:Update(gatePos, SurfMath.BUDDY_ENTRANCE_DURATION + 2, 1 / 60, nil, 0, if cam then cam.CFrame.Position else nil)
		end
	end

	local function cleanup()
		sfx:Cancel()
		vfx:Cleanup()
		destroyStageActors()
		restoreMountainState()
		ui:Destroy()
		if cam then
			cam.FieldOfView = baseFov
		end
	end

	local okRun, result = pcall(function()
		if onFightStart then
			onFightStart()
		end

		local bossPowerText = if typeof(clash.requiredPower) == "number"
			then NumberFormat.Format(clash.requiredPower)
			else "?"

		local stats = GuardianClashMath.ComputeBattleStats(
			clash.playerPower or 1,
			clash.requiredPower or 1,
			clash.clashMult or 0
		)
		local playerHp = stats.playerMaxHp
		local bossHp = stats.bossMaxHp

		-- 1. Split Intro Curtain (covers screen while 3D arena spawns)
		local introSkipped = false
		ClientAudio.PlaySound("CameraWhoosh", 0.7, 1.0)
		ui:ShowSplitIntro(playerName, guardianName, modelName, bossPowerText, function()
			introSkipped = true
		end)

		-- Spawn off-map Pocket Arena & Boss
		arena = BattleArenaStage.Spawn(areaKey, color, lowGfx)
		local layout = (arena :: BattleArenaStage.BattleArenaHandle).layout
		local playerPadPos = layout.playerPadPos
		local bossPadPos = layout.bossPadPos
		local playerStandPos = playerPadPos + Vector3.new(0, hipToRoot, 0)

		local toBossFlat = Vector3.new(bossPadPos.X - playerPadPos.X, 0, bossPadPos.Z - playerPadPos.Z)
		local lungeDir = if toBossFlat.Magnitude > 0.05 then toBossFlat.Unit else Vector3.new(0, 0, -1)

		boss = BossRigAnimator.Spawn(modelName, bossPadPos, GuardianFightMath.GUARDIAN_TARGET_HEIGHT, playerPadPos)
		local isFlyer = if boss then boss.isFlyer else false
		local bossPos = bossPadPos + Vector3.new(0, if isFlyer then 4.5 else 0.2, 0)
		if boss then
			boss:SetTransform(bossPos, playerPadPos)
		end

		-- Park eggVisual & surfMount at gatePos (far below Y=4000 arena) and stage player avatar on playerPadPos
		setEggPivot(eggVisual, gatePos, 0)
		if surfMount then
			surfMount:SetCombatPose("Surf")
		end

		local function setPlayerPose(pos: Vector3, lookAtPos: Vector3, pitch: number?, yaw: number?, roll: number?)
			if not (hrp and hrp.Parent) then
				return
			end
			local flatTarget = Vector3.new(lookAtPos.X, pos.Y, lookAtPos.Z)
			local baseCF = if (flatTarget - pos).Magnitude > 0.05
				then CFrame.lookAt(pos, flatTarget)
				else CFrame.new(pos)
			hrp.CFrame = baseCF * CFrame.Angles(pitch or 0, yaw or 0, roll or 0)
		end

		if hrp and hrp.Parent then
			hrp.Anchored = true
			hrp.AssemblyLinearVelocity = Vector3.zero
			hrp.AssemblyAngularVelocity = Vector3.zero
		end
		if hum and hum.Parent then
			hum.AutoRotate = false
		end
		if char and char.Parent then
			for _, d in ipairs(char:GetDescendants()) do
				if d:IsA("Motor6D") then
					d.Transform = CFrame.identity
				end
			end
		end
		if savedRimHighlight and savedRimHighlight.Parent then
			savedRimHighlight.Enabled = false
		end
		setPlayerPose(playerStandPos, bossPadPos, 0, 0, 0)

		if surfBuddies then
			surfBuddies:SetFlankMode(true)
			surfBuddies:RoarAll()
		end

		local fightStart = os.clock()
		local function updateBuddies(anchorPos: Vector3, _elapsed: number, dt: number)
			if surfBuddies then
				local buddyElapsed = SurfMath.BUDDY_ENTRANCE_DURATION + 2 + (os.clock() - fightStart)
				surfBuddies:Update(anchorPos, buddyElapsed, dt, nil, 0, if cam then cam.CFrame.Position else nil)
			end
		end

		-- Create reusable player charge aura ring & hit flash highlight
		local aura = Instance.new("Part")
		aura.Name = "PlayerChargeAura"
		aura.Shape = Enum.PartType.Cylinder
		aura.Material = Enum.Material.Neon
		aura.Color = COLOR_GOLD
		aura.Transparency = 1
		aura.Size = Vector3.new(0.18, 6.5, 6.5)
		aura.CFrame = CFrame.new(playerPadPos + Vector3.new(0, 0.14, 0)) * CFrame.Angles(0, 0, math.pi * 0.5)
		aura.Anchored = true
		aura.CanCollide = false
		aura.CanQuery = false
		aura.CanTouch = false
		aura.CastShadow = false
		aura.Parent = Workspace
		chargeAuraPart = aura

		local function setChargeAura(visible: boolean, auraColor: Color3?, pulse: number?)
			if not (chargeAuraPart and chargeAuraPart.Parent) then
				return
			end
			if not visible then
				chargeAuraPart.Transparency = 1
				return
			end
			local p = pulse or 0.5
			chargeAuraPart.Color = auraColor or COLOR_GOLD
			chargeAuraPart.Transparency = 0.25 + 0.25 * (1 - p)
			local diameter = 6.2 + 2.0 * p
			chargeAuraPart.Size = Vector3.new(0.18, diameter, diameter)
			chargeAuraPart.CFrame = CFrame.new(playerPadPos + Vector3.new(0, 0.14, 0)) * CFrame.Angles(0, 0, math.pi * 0.5)
		end

		local playerFlashEnd = 0
		local playerFlashDur = 0.2
		if char and char.Parent then
			local hl = Instance.new("Highlight")
			hl.Name = "PlayerBattleHitFlash"
			hl.DepthMode = Enum.HighlightDepthMode.Occluded
			hl.FillColor = COLOR_RED
			hl.OutlineColor = COLOR_RED
			hl.FillTransparency = 1
			hl.OutlineTransparency = 1
			hl.Adornee = char
			hl.Parent = char
			playerHitHighlight = hl
		end

		local function flashPlayerHit(flashColor: Color3, duration: number)
			if not (playerHitHighlight and playerHitHighlight.Parent) then
				return
			end
			playerHitHighlight.FillColor = flashColor
			playerHitHighlight.OutlineColor = flashColor
			playerFlashDur = math.max(0.05, duration)
			playerFlashEnd = os.clock() + playerFlashDur
		end

		local lastBossTick = fightStart

		local function stepBoss(now: number): number
			local dt = math.clamp(now - lastBossTick, 1 / 240, 0.1)
			lastBossTick = now
			if boss then
				boss:Update(dt, now - fightStart)
			end
			if playerHitHighlight and playerHitHighlight.Parent then
				if now < playerFlashEnd then
					local a = math.clamp((playerFlashEnd - now) / playerFlashDur, 0, 1)
					playerHitHighlight.FillTransparency = 1 - 0.55 * a
					playerHitHighlight.OutlineTransparency = 1 - 0.85 * a
				else
					playerHitHighlight.FillTransparency = 1
					playerHitHighlight.OutlineTransparency = 1
				end
			end
			return dt
		end

		local ctx: StageContext = {
			ui = ui,
			vfx = vfx,
			sfx = sfx,
			layout = layout,
			boss = boss,
			bossPos = bossPos,
			playerPadPos = playerPadPos,
			bossPadPos = bossPadPos,
			playerStandPos = playerStandPos,
			lungeDir = lungeDir,
			cam = cam,
			color = color,
			shakeScale = shakeScale,
			isLowGraphics = lowGfx,
			guardianName = guardianName,
			modelName = modelName,
			areaKey = areaKey,
			stepBoss = stepBoss,
			setPlayerPose = setPlayerPose,
			updateBuddies = updateBuddies,
			flashPlayerHit = flashPlayerHit,
			setChargeAura = setChargeAura,
			setMiniBoss = function(handle: BossRigAnimator.BossHandle?)
				miniBoss = handle
			end,
		}

		updateBuddies(playerPadPos + Vector3.new(0, 1.8, 0), 0, 1 / 60)

		-- Hold Split Intro curtain (1.1s first / 0.7s rematch, skippable)
		local introDur = if clash.firstEncounter == true
			then GuardianFightMath.SPLIT_INTRO_FIRST_DURATION
			else GuardianFightMath.SPLIT_INTRO_REMATCH_DURATION
		local introStart = os.clock()
		while not introSkipped and (os.clock() - introStart) < introDur do
			local now = os.clock()
			local dt = stepBoss(now)
			updateBuddies(playerPadPos + Vector3.new(0, 1.8, 0), now - introStart, dt)
			applyBattleCamera(cam, layout, now, 0, 0)
			RunService.RenderStepped:Wait()
		end

		-- Set battle camera, show Top VS HUD, and open the split curtain
		applyBattleCamera(cam, layout, os.clock(), 0, 0)
		ui:ShowBattleHud(playerName, stats.playerMaxHp, guardianName, stats.bossMaxHp, modelName, color)
		ui:OpenCurtain(GuardianFightMath.CURTAIN_OPEN_DURATION)

		if boss then
			boss:TriggerGesture("Roar", 0.65)
		end
		RollVFX.SpawnGroundRing(bossPadPos, 0, color, 14, 0.55, 0.2)

		local openStart = os.clock()
		while (os.clock() - openStart) < GuardianFightMath.CURTAIN_OPEN_DURATION do
			local now = os.clock()
			local dt = stepBoss(now)
			if boss then
				boss:SetTransform(bossPos, playerPadPos)
			end
			setPlayerPose(playerStandPos, bossPadPos, 0, 0, 0)
			updateBuddies(playerPadPos + Vector3.new(0, 1.8, 0), now - openStart, dt)
			applyBattleCamera(cam, layout, now, 0, 0)
			RunService.RenderStepped:Wait()
		end

		-- 2. Turn-Based Combat Loop
		local turns: { GuardianClashMath.TurnInput } = {}
		local comboStreak = 0

		while playerHp > 0 and bossHp > 0 and #turns < GuardianClashMath.MAX_TURNS do
			local turnIndex = #turns + 1
			ui:SpawnHitPopup("YOUR TURN!", COLOR_CYAN, false)

			local barPos = 1.0
			local bonus = "none"

			if turnIndex == 1 then
				-- Hit 1: Vertical Moving Power Bar ONLY
				local barLocked = false
				barPos = 0.25
				ui:ShowTimingBar(function()
					barLocked = true
				end)

				local barStart = os.clock()
				while not barLocked and (os.clock() - barStart) < GuardianFightMath.TIMING_BAR_TIMEOUT do
					local now = os.clock()
					local elapsed = now - barStart
					local dt = stepBoss(now)
					barPos = GuardianFightMath.TimingBarPosition(elapsed)
					local previewDmg = GuardianClashMath.ComputeTurnDamage(stats.baseAttack, barPos, "none")
					ui:UpdateTimingBar(barPos, previewDmg)
					if boss then
						boss:SetTransform(bossPos, playerPadPos)
					end
					setPlayerPose(playerStandPos, bossPadPos, 0, 0, 0)
					updateBuddies(playerPadPos + Vector3.new(0, 1.8, 0), elapsed, dt)
					applyBattleCamera(cam, layout, now, 0, 0)
					RunService.RenderStepped:Wait()
				end

				if not barLocked then
					barPos = 0.25
				end
				ui:HideTimingBar()
				sfx:PlayUiLock(barPos)
			else
				-- Hits 2+: Attack Windup + Circular Bonus Ring ONLY
				local targetDeg = math.random(60, 300)
				local startAngleDeg = (targetDeg + 180) % 360
				local auraColor = COLOR_GOLD
				local bonusClicked = false
				local needleDeg = startAngleDeg

				ui:ShowBonusRing(targetDeg, function()
					bonusClicked = true
				end)

				local ringStart = os.clock()
				local ringDur = GuardianFightMath.BONUS_RING_DURATION
				while not bonusClicked and (os.clock() - ringStart) < ringDur do
					local now = os.clock()
					local elapsed = now - ringStart
					local dt = stepBoss(now)
					needleDeg = GuardianFightMath.BonusRingAngle(elapsed, startAngleDeg)
					ui:UpdateBonusRing(needleDeg, math.max(0, ringDur - elapsed), ringDur)

					local pulse = 0.5 + 0.5 * math.sin(elapsed * 14)
					setChargeAura(true, auraColor, pulse)
					setPlayerPose(playerStandPos, bossPadPos, math.rad(12), 0, 0)
					if boss then
						boss:SetTransform(bossPos, playerPadPos)
					end
					updateBuddies(playerPadPos + Vector3.new(0, 1.8, 0), elapsed, dt)
					applyBattleCamera(cam, layout, now, 0, -1.2 * math.clamp(elapsed / 0.35, 0, 1))
					RunService.RenderStepped:Wait()
				end

				setChargeAura(false)
				bonus = if bonusClicked
					then GuardianFightMath.EvaluateBonusHit(needleDeg, targetDeg)
					else "none"
				ui:HideBonusRing()
			end

			if bonus == "perfect" then
				comboStreak += 1
				ui:SetComboStreak(comboStreak, "PERFECT!")
			elseif bonus == "great" then
				comboStreak += 1
				ui:SetComboStreak(comboStreak, "GREAT!")
			else
				comboStreak = 0
				ui:SetComboStreak(0, nil)
			end

			table.insert(turns, {
				bar = barPos,
				bonus = bonus,
			})

			-- Step 2c: Player Attack Animation & Damage
			bossHp = playPlayerAttack(ctx, barPos, bonus, stats, bossHp)

			-- Step 2d: Win Check (no boss counterattack if boss KO'd)
			if bossHp <= 0 then
				break
			end

			-- Step 2e: Opponent Turn
			playerHp = playBossAttack(ctx, stats, playerHp)
		end

		-- 3. Server-Authoritative Verification (or Studio dev customResolve)
		local finalRes: any
		if customResolve then
			local okCustom, customRes = pcall(function()
				return customResolve(turns, stats, playerHp, bossHp)
			end)
			finalRes = if okCustom and typeof(customRes) == "table"
				then customRes
				else { ok = false, won = false }
		else
			local okInvoke, resolveRes = pcall(function()
				return ResolveClashRF:InvokeServer(rollId, turns)
			end)
			finalRes = if okInvoke and typeof(resolveRes) == "table"
				then resolveRes
				else { ok = false, won = false }
		end

		-- 4. Outcome Cutscenes
		if finalRes.won == true then
			local phase1Skipped = playBossDefeatCutscene(ctx, stats.bossMaxHp)
			playRewardCutscene(ctx, finalRes, phase1Skipped)
		else
			playLoseSequence(ctx, stats.playerMaxHp)
		end

		-- 5. Clean exit back to mountain gatePos
		destroyStageActors()
		restoreMountainState()
		if cam then
			cam.FieldOfView = baseFov
		end
		if finalRes.won ~= true then
			for _ = 1, 3 do
				RollVFX.SpawnCrackFX(gatePos, SurfMath.BASE_EGG_HEIGHT, color, Color3.new(1, 1, 1))
			end
		end

		return finalRes
	end)

	cleanup()
	if okRun then
		return result
	end
	warn("GuardianFightDirector error:", result)
	return { ok = false, won = false }
end

return GuardianFightDirector
