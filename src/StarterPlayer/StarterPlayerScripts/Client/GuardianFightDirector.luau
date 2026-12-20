--!strict
-- Orchestrates the cinematic Guardian Boss Fight at a biome gate:
--   1. Intro Cutscene (always plays, 2.0s first / 1.1s rematch, skippable): boss drops in + Roar + banner + low-angle camera
--   2. FaceOff (0.7s): combat stance, buddies flank & roar, hero two-shot camera
--   3. Clash charge: 3D energy clash beam + clash core, per-tap player Strike poses & combo, periodic boss counter-attacks
--   4. Resolve: Win (hit-stop, beam breakthrough, boss stagger/dissolve) or Lose (Stomp tell, knockback + 3x crack FX)

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local GuardianClashMath = require(Shared:WaitForChild("GuardianClashMath"))
local GuardianFightMath = require(Shared:WaitForChild("GuardianFightMath"))
local NumberFormat = require(Shared:WaitForChild("NumberFormat"))
local SlopeMath = require(Shared:WaitForChild("SlopeMath"))
local SurfMath = require(Shared:WaitForChild("SurfMath"))
local BossRigAnimator = require(script.Parent:WaitForChild("BossRigAnimator"))
local ClientAudio = require(script.Parent:WaitForChild("ClientAudio"))
local GuardianClashUI = require(script.Parent:WaitForChild("GuardianClashUI"))
local RollVFX = require(script.Parent:WaitForChild("RollVFX"))

local ResolveClashRF = Remotes:WaitForChild("Roll_ResolveGuardianClash") :: RemoteFunction

local GuardianFightDirector = {}

local function setEggPivot(eggVisual: Instance?, pos: Vector3, spinX: number)
	if not eggVisual then
		return
	end
	local cf = CFrame.new(pos) * CFrame.Angles(-spinX, 0, 0)
	if eggVisual:IsA("Model") then
		eggVisual:PivotTo(cf)
	elseif eggVisual:IsA("BasePart") then
		eggVisual.CFrame = cf
	end
end

local function makeBeamPart(name: string, shape: Enum.PartType, partColor: Color3): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Shape = shape
	p.Material = Enum.Material.Neon
	p.Color = partColor
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Parent = Workspace
	return p
end

local function orientCylinder(part: BasePart, a: Vector3, b: Vector3, mid: Vector3, len: number, diameter: number)
	part.Size = Vector3.new(math.max(0.2, len), diameter, diameter)
	if (b - a).Magnitude > 0.01 then
		part.CFrame = CFrame.lookAt(mid, b) * CFrame.Angles(0, math.pi * 0.5, 0)
	else
		part.CFrame = CFrame.new(mid)
	end
end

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
	onFightStart: (() -> ())?
): any
	local color = zoneColor or Color3.fromRGB(255, 190, 90)
	local shakeScale = if isLowGraphics then 0.5 else 1.0

	local initialBossPos = gatePos + Vector3.new(0, 2, -22)
	local boss = BossRigAnimator.Spawn(
		clash.modelName or "Eagle",
		initialBossPos,
		GuardianFightMath.GUARDIAN_TARGET_HEIGHT,
		gatePos
	)
	local isFlyer = if boss then boss.isFlyer else false
	local bossPos = gatePos + Vector3.new(0, if isFlyer then 6 else 2, -22)
	if boss and isFlyer then
		boss:SetTransform(bossPos, gatePos)
	end

	local ui = GuardianClashUI.Create()
	local baseFov = if cam then cam.FieldOfView else 70
	local playerBeam: Part? = nil
	local bossBeam: Part? = nil
	local clashCore: Part? = nil

	local function destroyBeams()
		if playerBeam and playerBeam.Parent then
			playerBeam:Destroy()
		end
		playerBeam = nil
		if bossBeam and bossBeam.Parent then
			bossBeam:Destroy()
		end
		bossBeam = nil
		if clashCore and clashCore.Parent then
			clashCore:Destroy()
		end
		clashCore = nil
	end

	local function cleanup()
		destroyBeams()
		if surfMount then
			surfMount:SetCombatPose("Surf")
		end
		if surfBuddies then
			surfBuddies:SetFlankMode(false)
		end
		if boss then
			boss:Destroy()
		end
		ui:Destroy()
		if cam then
			cam.FieldOfView = baseFov
		end
	end

	local okRun, result = pcall(function()
		if onFightStart then
			onFightStart()
		end

		local fightStart = os.clock()
		local lastBossTick = fightStart

		local function stepBoss(now: number): number
			local dt = math.clamp(now - lastBossTick, 1 / 240, 0.1)
			lastBossTick = now
			if boss then
				boss:Update(dt, now - fightStart)
			end
			return dt
		end

		local function getBossOrigin(): Vector3
			if boss then
				return boss:GetMouthPos()
			end
			return bossPos + Vector3.new(0, 4, 4)
		end

		local function updateMountAt(eggPos: Vector3, t: number, dt: number?)
			if surfMount then
				local _, pitch = SlopeMath.LogicalToWorld(0, 0)
				surfMount:Update(eggPos, 0, SurfMath.MOUNT_DURATION + 1 + t, eggPos.Y - 2.2, pitch, SurfMath.EGG_SURF_SCALE)
			end
			if surfBuddies then
				surfBuddies:Update(eggPos, t, dt or (1 / 60), nil, 0, if cam then cam.CFrame.Position else nil)
			end
		end

		-- 1. Intro Cutscene (always plays: 2.0s first encounter, 1.1s rematch, skippable)
		do
			local introDuration = GuardianFightMath.IntroDuration(clash.firstEncounter == true)
			local skipped = false
			local powerText = if typeof(clash.requiredPower) == "number"
				then NumberFormat.Format(clash.requiredPower)
				else nil
			ui:ShowIntroBanner(clash.guardianName or "Guardian", function()
				skipped = true
			end, powerText)

			RollVFX.SpawnGroundRing(gatePos - Vector3.new(0, 2, 0), -0.35, color, 14, 0.7, 0.2)
			RollVFX.EmitBurst(bossPos, {
				Count = if isLowGraphics then 10 else 24,
				Color = color,
				Speed = NumberRange.new(10, 22),
				Lifetime = NumberRange.new(0.4, 0.8),
			})
			RollVFX.SpawnShockwave(bossPos, color, 22, 0.55)
			ClientAudio.PlaySound("BassHit", 0.65, 0.8)

			if boss then
				boss:TriggerGesture("Roar", 1.2)
			end

			local revealStart = os.clock()
			while not skipped and (os.clock() - revealStart) < introDuration do
				local now = os.clock()
				local elapsed = now - revealStart
				local alpha = math.clamp(elapsed / introDuration, 0, 1)
				local dt = stepBoss(now)
				local dropY = (1 - math.min(1, alpha * 3)) * 12
				if boss then
					boss:SetTransform(bossPos + Vector3.new(0, dropY, 0), gatePos)
				end
				-- Camera Cut 1: Low-angle Boss Reveal
				if cam then
					local shake = (1 - alpha) * 0.55 * shakeScale
					local sx = (math.random() - 0.5) * shake
					local sy = (math.random() - 0.5) * shake
					local camPos = bossPos + Vector3.new(9 - alpha * 3, 5, 16) + Vector3.new(sx, sy, 0)
					cam.CFrame = CFrame.lookAt(camPos, bossPos + Vector3.new(0, 3, 0))
					cam.FieldOfView = 60
				end
				updateMountAt(gatePos, elapsed, dt)
				RunService.RenderStepped:Wait()
			end
			if boss then
				boss:SetTransform(bossPos, gatePos)
			end
			ui:HideIntroBanner()
		end

		-- 2. Face-Off (0.7s) + Combat Stance
		if surfMount then
			surfMount:SetCombatPose("Ready")
		end
		if surfBuddies then
			surfBuddies:SetFlankMode(true)
			surfBuddies:RoarAll()
		end
		-- Camera Cut 2: Hero Two-Shot (player bottom-left, boss upper-right)
		local midpoint = gatePos:Lerp(bossPos, 0.5)
		local twoShotPos = midpoint + Vector3.new(19, 5.0, 9)
		local twoShotLook = midpoint + Vector3.new(0, 2.5, 0)
		local faceStart = os.clock()
		local faceDuration = 0.7
		while (os.clock() - faceStart) < faceDuration do
			local now = os.clock()
			local elapsed = now - faceStart
			local dt = stepBoss(now)
			if boss then
				boss:SetTransform(bossPos, gatePos)
			end
			if cam then
				cam.CFrame = CFrame.lookAt(twoShotPos, twoShotLook)
				cam.FieldOfView = 54
			end
			updateMountAt(gatePos, elapsed, dt)
			RunService.RenderStepped:Wait()
		end

		-- 3. Clash Charge with 3D Energy Clash Beam
		local playerBeamOrigin = gatePos + Vector3.new(0, 1.4, -1.8)
		playerBeam = makeBeamPart("ClashPlayerBeam", Enum.PartType.Cylinder, color)
		bossBeam = makeBeamPart("ClashBossBeam", Enum.PartType.Cylinder, Color3.fromRGB(255, 85, 55))
		clashCore = makeBeamPart("ClashCore", Enum.PartType.Ball, Color3.fromRGB(255, 245, 200))

		local tapCount = 0
		local lastTapTime = -10
		local lurchOffset = 0
		local tapShake = 0
		local tapFovPunch = 0
		local currentRatio = 1.0
		local displayRatio = 0.5
		local beamBias = 0
		local lastBeamFrac = 0.5

		local clashActive = true
		local function onTap()
			if not clashActive then
				return
			end
			tapCount += 1
			lastTapTime = os.clock()
			ui:PulseTap()
			ui:SetCombo(tapCount)

			local punch = GuardianFightMath.TapPunch(tapCount, currentRatio)
			tapShake = math.max(tapShake, punch.shake * shakeScale)
			tapFovPunch = math.max(tapFovPunch, punch.fovPunch)
			lurchOffset = 2.4
			beamBias = math.min(0.05, beamBias + 0.035)

			local geo = GuardianFightMath.ClashBeamGeometry(
				playerBeamOrigin,
				getBossOrigin(),
				math.clamp(displayRatio + beamBias, 0.06, 0.94)
			)
			RollVFX.SpawnShockwave(geo.corePos, color, punch.shockwaveRadius, 0.28)
			RollVFX.EmitBurst(geo.corePos, {
				Count = if isLowGraphics then 4 else 10,
				Color = color,
				Speed = NumberRange.new(8, 16),
				Lifetime = NumberRange.new(0.2, 0.45),
			})
			ClientAudio.PlaySound("EggWobble", 0.35, 0.85 + math.min(0.6, (tapCount % 10) * 0.06))

			if boss then
				boss:FlashHit(Color3.new(1, 1, 1), 0.12)
				if tapCount % 3 == 0 then
					boss:TriggerGesture("Recoil", 0.3)
				end
			end

			if punch.comboFlash then
				ui:FlashCombo()
				RollVFX.EmitBurst(geo.corePos, {
					Count = if isLowGraphics then 6 else 14,
					Color = ColorSequence.new(Color3.new(1, 1, 1), color),
					Speed = NumberRange.new(8, 18),
					Lifetime = NumberRange.new(0.25, 0.5),
				})
				ClientAudio.PlaySound("BassHit", 0.55, 1.15)
			end
		end

		ui:ShowClashBar(clash.guardianName or "Guardian", onTap)

		local duration = math.max(2.5, clash.clashDuration or 4)
		local startT = os.clock()
		local thrashTriggered = false
		local wasBossPulseActive = false

		while (os.clock() - startT) < duration do
			local now = os.clock()
			local elapsed = now - startT
			local remaining = duration - elapsed
			local dt = stepBoss(now)

			local eval = GuardianClashMath.EvaluateClash(
				clash.playerPower or 1,
				clash.requiredPower or 1,
				tapCount,
				duration,
				clash.clashMult or 0
			)
			currentRatio = eval.finalRatio
			local targetFrac = GuardianFightMath.NeedleFraction(eval.finalRatio)
			displayRatio += (targetFrac - displayRatio) * 0.22

			-- Periodic Boss Counter-Attack
			local pulse = GuardianFightMath.BossAttackPulse(elapsed)
			if pulse.active and not wasBossPulseActive then
				if boss then
					boss:TriggerGesture("Attack", 0.42)
					boss:FlashHit(Color3.fromRGB(255, 85, 50), 0.2)
				end
			end
			wasBossPulseActive = pulse.active
			if pulse.active then
				if (now - lastTapTime) > 0.18 then
					beamBias = math.max(-0.08, beamBias - 0.25 * pulse.blastProgress * dt)
				end
			else
				beamBias *= math.exp(-6 * dt)
			end

			local beamFrac = math.clamp(displayRatio + beamBias, 0.06, 0.94)
			lastBeamFrac = beamFrac
			ui:SetProgress(beamFrac)

			-- Player Strike / Ready pose
			if surfMount then
				local atk = GuardianFightMath.PlayerAttackPose(tapCount, now - lastTapTime)
				if atk.weight > 0.01 then
					surfMount:SetCombatPose("Strike", atk.side, atk.weight)
				else
					surfMount:SetCombatPose("Ready")
				end
			end

			-- Last 1s danger vignette & boss thrash
			if remaining <= 1.0 then
				ui:SetDangerVignette((1.0 - remaining) * 0.3)
				if not thrashTriggered then
					thrashTriggered = true
					if boss then
						boss:TriggerGesture("Thrash", 0.9)
					end
				end
			end

			lurchOffset *= math.exp(-12 * dt)
			tapShake *= math.exp(-10 * dt)
			tapFovPunch *= math.exp(-9 * dt)

			local eggLurchPos = gatePos + Vector3.new(0, 0, -lurchOffset)
			setEggPivot(eggVisual, eggLurchPos, lurchOffset * 0.2)
			updateMountAt(eggLurchPos, elapsed, dt)

			if boss then
				local bossRumble = if remaining <= 1.0 then (math.random() - 0.5) * 1.4 else 0
				local bossPush = (displayRatio - 0.5) * 4.0
				boss:SetTransform(bossPos + Vector3.new(bossRumble, 0, -bossPush), gatePos)
			end

			-- Update 3D Energy Clash Beam
			local bossOrigin = getBossOrigin()
			local geo = GuardianFightMath.ClashBeamGeometry(playerBeamOrigin, bossOrigin, beamFrac)
			local playerDiam = 1.15 + (if (now - lastTapTime) < 0.18 then 0.55 else 0)
			local bossDiam = 1.2 + (if pulse.active then 0.85 * pulse.blastProgress else 0)
			if playerBeam and playerBeam.Parent then
				orientCylinder(playerBeam, playerBeamOrigin, geo.corePos, geo.playerMid, geo.playerLen, playerDiam)
			end
			if bossBeam and bossBeam.Parent then
				orientCylinder(bossBeam, geo.corePos, bossOrigin, geo.bossMid, geo.bossLen, bossDiam)
			end
			if clashCore and clashCore.Parent then
				local coreSize = 2.2 + 0.5 * math.sin(elapsed * 18)
				clashCore.Size = Vector3.new(coreSize, coreSize, coreSize)
				clashCore.CFrame = CFrame.new(geo.corePos)
			end

			if cam then
				local sx = (math.random() - 0.5) * tapShake
				local sy = (math.random() - 0.5) * tapShake
				cam.CFrame = CFrame.lookAt(twoShotPos + Vector3.new(sx, sy, 0), twoShotLook)
				cam.FieldOfView = 54 + tapFovPunch
			end

			RunService.RenderStepped:Wait()
		end

		clashActive = false

		local okInvoke, resolveRes = pcall(function()
			return ResolveClashRF:InvokeServer(rollId, tapCount)
		end)
		local finalRes = if okInvoke and typeof(resolveRes) == "table"
			then resolveRes
			else { ok = false, won = false }

		-- 4. Resolve
		if finalRes.won then
			-- Hit-stop (0.12s)
			local hitStart = os.clock()
			while (os.clock() - hitStart) < GuardianFightMath.HITSTOP_DURATION do
				stepBoss(os.clock())
				RunService.RenderStepped:Wait()
			end

			-- Beam breakthrough: slam clashCore all the way into boss:GetMouthPos() over 0.25s
			local breakStart = os.clock()
			local breakDur = 0.25
			while (os.clock() - breakStart) < breakDur do
				local now = os.clock()
				local u = math.clamp((now - breakStart) / breakDur, 0, 1)
				local dt = stepBoss(now)
				local bossOrigin = getBossOrigin()
				local slamFrac = lastBeamFrac + (1.0 - lastBeamFrac) * u
				local corePos = playerBeamOrigin:Lerp(bossOrigin, slamFrac)
				local pMid = playerBeamOrigin:Lerp(corePos, 0.5)
				local pLen = math.max(0.2, (corePos - playerBeamOrigin).Magnitude)
				local bMid = corePos:Lerp(bossOrigin, 0.5)
				local bLen = math.max(0.2, (bossOrigin - corePos).Magnitude)
				if playerBeam and playerBeam.Parent then
					orientCylinder(playerBeam, playerBeamOrigin, corePos, pMid, pLen, 1.6 + u * 0.8)
				end
				if bossBeam and bossBeam.Parent then
					orientCylinder(bossBeam, corePos, bossOrigin, bMid, bLen, math.max(0.15, 1.2 * (1 - u)))
				end
				if clashCore and clashCore.Parent then
					local coreSz = 2.6 + u * 2.4
					clashCore.Size = Vector3.new(coreSz, coreSz, coreSz)
					clashCore.CFrame = CFrame.new(corePos)
				end
				updateMountAt(gatePos, u, dt)
				RunService.RenderStepped:Wait()
			end

			destroyBeams()

			RollVFX.SpawnShockwave(bossPos, Color3.fromRGB(120, 255, 130), 34, 0.55)
			if cam then
				RollVFX.SpawnRays(
					bossPos + Vector3.new(0, 4, 0),
					cam.CFrame.Position,
					Color3.fromRGB(160, 255, 140),
					12,
					16,
					0.45
				)
			end
			if boss then
				boss:FlashHit(Color3.fromRGB(140, 255, 140), 0.4)
			end
			ClientAudio.PlaySound("BassHit", 0.75, 1.0)
			ui:ShowOutcomeBanner(
				"GUARDIAN DEFEATED!",
				Color3.fromRGB(125, 255, 120),
				if clash.firstEncounter then "Surf Buddy Unlocked!" else nil
			)

			local resStart = os.clock()
			local resDur = 1.2
			while (os.clock() - resStart) < resDur do
				local now = os.clock()
				local a = math.clamp((now - resStart) / resDur, 0, 1)
				local dt = stepBoss(now)
				local stag = GuardianFightMath.BossStagger(a)
				if boss then
					boss:SetScaleAndFade(stag.scale, stag.dissolve)
					boss:SetTransform(
						bossPos + Vector3.new(0, a * 2, -stag.pushBack),
						gatePos,
						a * 0.6,
						a * 1.4,
						a * 0.4
					)
				end
				updateMountAt(gatePos, a, dt)
				RunService.RenderStepped:Wait()
			end
		else
			-- Lose: Boss Stomp tell (0.4s) -> knockback arc + 3x crack FX
			destroyBeams()
			if boss then
				boss:TriggerGesture("Stomp", 0.5)
			end
			local tellStart = os.clock()
			while (os.clock() - tellStart) < 0.4 do
				local now = os.clock()
				local dt = stepBoss(now)
				if boss then
					boss:SetTransform(bossPos, gatePos)
				end
				updateMountAt(gatePos, now - tellStart, dt)
				RunService.RenderStepped:Wait()
			end

			ClientAudio.PlaySound("BassHit", 0.75, 0.65)
			ui:ShowOutcomeBanner("TRY AGAIN — BEEF UP YOUR POWER!", Color3.fromRGB(255, 105, 85))
			if surfMount then
				surfMount:SetCombatPose("Surf")
			end

			local kbStart = os.clock()
			local kbDur = 0.9
			while (os.clock() - kbStart) < kbDur do
				local now = os.clock()
				local a = math.clamp((now - kbStart) / kbDur, 0, 1)
				local dt = stepBoss(now)
				if boss then
					boss:SetTransform(bossPos, gatePos)
				end
				local kbOff, spin = GuardianFightMath.Knockback(a, 16, 7)
				local kbPos = gatePos + kbOff
				setEggPivot(eggVisual, kbPos, spin)
				updateMountAt(kbPos, a, dt)
				if cam then
					local sx = (math.random() - 0.5) * 0.5 * shakeScale
					cam.CFrame = CFrame.lookAt(twoShotPos + Vector3.new(sx, 0, 0), kbPos)
				end
				RunService.RenderStepped:Wait()
			end

			local finalKbPos = gatePos + Vector3.new(0, 0, 16)
			for _ = 1, 3 do
				RollVFX.SpawnCrackFX(finalKbPos, SurfMath.BASE_EGG_HEIGHT, color, Color3.new(1, 1, 1))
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
