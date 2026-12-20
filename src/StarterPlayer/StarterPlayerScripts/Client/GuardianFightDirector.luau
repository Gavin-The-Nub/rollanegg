--!strict
-- Orchestrates the Pokémon-style Guardian Battle Arena & Capture Cutscene:
--   1. Encounter Transition In: white flash + shutter close -> spawn off-map Pocket Arena at Y = 4000 -> shutter open
--   2. Intro Cutscene (1.4s first / 0.8s rematch, skippable): boss drop-in + Roar + intro banner + reveal camera
--   3. Pokémon Attack Exchanges: projectile orbs, Surf Buddy flank assists, periodic boss counter-orbs, HP bars & dialogue
--   4. Server Resolve:
--      - First-defeat Win: hit-stop + Golden Capture Egg throw, pull-in, 3 wobbles, "GOTCHA!" mini-boss hop + reward card
--      - Rematch Win: boss faint + stagger/dissolve
--      - Lose: boss Stomp tell + arena knockback
--   5. Exit Wipe & Cleanup: shutter close -> restore egg & mount to gatePos on mountain -> shutter open -> cleanup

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
local BossRigAnimator = require(script.Parent:WaitForChild("BossRigAnimator"))
local ClientAudio = require(script.Parent:WaitForChild("ClientAudio"))
local ClientState = require(script.Parent:WaitForChild("ClientState"))
local GuardianClashUI = require(script.Parent:WaitForChild("GuardianClashUI"))
local RollVFX = require(script.Parent:WaitForChild("RollVFX"))

local ResolveClashRF = Remotes:WaitForChild("Roll_ResolveGuardianClash") :: RemoteFunction

local GuardianFightDirector = {}

type ActiveProjectile = {
	part: Part,
	fromPos: Vector3,
	toPos: Vector3,
	arcHeight: number,
	startTime: number,
	duration: number,
	onArrive: (() -> ())?,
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

local function makeOrbPart(name: string, orbColor: Color3, diameter: number, pos: Vector3): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Shape = Enum.PartType.Ball
	p.Material = Enum.Material.Neon
	p.Color = orbColor
	p.Size = Vector3.new(diameter, diameter, diameter)
	p.CFrame = CFrame.new(pos)
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Parent = Workspace
	return p
end

local function buildCaptureEgg(pos: Vector3): Model
	local model = Instance.new("Model")
	model.Name = "GoldenCaptureEgg"

	local baseCF = CFrame.new(pos)

	local shell = Instance.new("Part")
	shell.Name = "GoldShell"
	shell.Shape = Enum.PartType.Ball
	shell.Material = Enum.Material.SmoothPlastic
	shell.Color = Color3.fromRGB(255, 208, 60)
	shell.Size = Vector3.new(2.8, 3.4, 2.8)
	shell.CFrame = baseCF
	shell.Anchored = true
	shell.CanCollide = false
	shell.CanQuery = false
	shell.CanTouch = false
	shell.CastShadow = false
	shell.Parent = model

	local band = Instance.new("Part")
	band.Name = "EquatorBand"
	band.Shape = Enum.PartType.Cylinder
	band.Material = Enum.Material.SmoothPlastic
	band.Color = Color3.fromRGB(26, 30, 44)
	band.Size = Vector3.new(0.45, 2.94, 2.94)
	band.CFrame = baseCF * CFrame.Angles(0, 0, math.pi * 0.5)
	band.Anchored = true
	band.CanCollide = false
	band.CanQuery = false
	band.CanTouch = false
	band.CastShadow = false
	band.Parent = model

	local button = Instance.new("Part")
	button.Name = "CenterButton"
	button.Shape = Enum.PartType.Ball
	button.Material = Enum.Material.Neon
	button.Color = Color3.fromRGB(255, 255, 255)
	button.Size = Vector3.new(0.85, 0.85, 0.5)
	button.CFrame = baseCF * CFrame.new(0, 0, -1.38)
	button.Anchored = true
	button.CanCollide = false
	button.CanQuery = false
	button.CanTouch = false
	button.CastShadow = false
	button.Parent = model

	model.PrimaryPart = shell
	model.Parent = Workspace
	return model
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
	local areaKey = if typeof(clash.areaKey) == "string" then clash.areaKey else "Forest"
	local guardianName = if typeof(clash.guardianName) == "string" then clash.guardianName else "Guardian"
	local modelName = if typeof(clash.modelName) == "string" then clash.modelName else "Eagle"

	local ui = GuardianClashUI.Create()
	local baseFov = if cam then cam.FieldOfView else 70

	local arena: BattleArenaStage.BattleArenaHandle? = nil
	local boss: BossRigAnimator.BossHandle? = nil
	local miniBoss: BossRigAnimator.BossHandle? = nil
	local captureEgg: Model? = nil
	local projectiles: { ActiveProjectile } = {}

	local function destroyProjectiles()
		for i = #projectiles, 1, -1 do
			local proj = projectiles[i]
			if proj.part and proj.part.Parent then
				proj.part:Destroy()
			end
			table.remove(projectiles, i)
		end
	end

	local function destroyStageActors()
		destroyProjectiles()
		if captureEgg and captureEgg.Parent then
			captureEgg:Destroy()
		end
		captureEgg = nil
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

	local function cleanup()
		destroyStageActors()
		if surfMount then
			surfMount:SetCombatPose("Surf")
		end
		if surfBuddies then
			surfBuddies:SetFlankMode(false)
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

		local function spawnProjectile(
			fromPos: Vector3,
			toPos: Vector3,
			orbColor: Color3,
			diameter: number,
			arcHeight: number,
			duration: number,
			onArrive: (() -> ())?
		)
			local part = makeOrbPart("BattleEnergyOrb", orbColor, diameter, fromPos)
			table.insert(projectiles, {
				part = part,
				fromPos = fromPos,
				toPos = toPos,
				arcHeight = arcHeight,
				startTime = os.clock(),
				duration = math.max(0.05, duration),
				onArrive = onArrive,
			})
		end

		local function stepProjectiles(now: number)
			for i = #projectiles, 1, -1 do
				local proj = projectiles[i]
				local u = math.clamp((now - proj.startTime) / proj.duration, 0, 1)
				if proj.part and proj.part.Parent then
					proj.part.CFrame = CFrame.new(
						GuardianFightMath.ProjectilePosition(u, proj.fromPos, proj.toPos, proj.arcHeight)
					)
				end
				if u >= 1 then
					if proj.part and proj.part.Parent then
						proj.part:Destroy()
					end
					table.remove(projectiles, i)
					if proj.onArrive then
						proj.onArrive()
					end
				end
			end
		end

		local function updateMountAt(eggPos: Vector3, t: number, dt: number?, onArena: boolean)
			if surfMount then
				local pitch = 0
				local groundY = eggPos.Y - 1.8
				if not onArena then
					local _, slopePitch = SlopeMath.LogicalToWorld(0, 0)
					pitch = slopePitch
					groundY = eggPos.Y - 2.2
				end
				surfMount:Update(eggPos, 0, SurfMath.MOUNT_DURATION + 1 + t, groundY, pitch, SurfMath.EGG_SURF_SCALE)
			end
			if surfBuddies then
				surfBuddies:Update(eggPos, t, dt or (1 / 60), nil, 0, if cam then cam.CFrame.Position else nil)
			end
		end

		local equippedBuddies = if typeof(ClientState.Data) == "table"
				and typeof(ClientState.Data.EquippedSurfBuddies) == "table"
			then ClientState.Data.EquippedSurfBuddies
			else nil
		local buddyCount = if surfBuddies and equippedBuddies
			then math.min(#equippedBuddies, GuardiansConfig.MaxSurfBuddies or 2)
			else 0

		local bossPowerText = if typeof(clash.requiredPower) == "number"
			then NumberFormat.Format(clash.requiredPower)
			else "?"
		local playerPowerText = if typeof(clash.playerPower) == "number"
			then NumberFormat.Format(clash.playerPower)
			else "1"

		-- 1. Encounter Transition In (white double-flash + shutter close -> spawn off-map Pocket Arena)
		ClientAudio.PlaySound("CameraWhoosh", 0.7, 1.0)
		ui:PlayTransitionIn(GuardianFightMath.TRANSITION_DURATION)

		arena = BattleArenaStage.Spawn(areaKey, color, isLowGraphics)
		local layout = (arena :: BattleArenaStage.BattleArenaHandle).layout
		local playerPadPos = layout.playerPadPos
		local bossPadPos = layout.bossPadPos
		local playerEggPos = playerPadPos + Vector3.new(0, 1.8, 0)

		boss = BossRigAnimator.Spawn(modelName, bossPadPos, GuardianFightMath.GUARDIAN_TARGET_HEIGHT, playerPadPos)
		local isFlyer = if boss then boss.isFlyer else false
		local bossPos = bossPadPos + Vector3.new(0, if isFlyer then 4.5 else 0.2, 0)
		if boss then
			boss:SetTransform(bossPos, playerPadPos)
		end

		local function getBossOrigin(): Vector3
			if boss then
				return boss:GetMouthPos()
			end
			return bossPos + Vector3.new(0, 4, 4)
		end

		if surfMount then
			surfMount:SetCombatPose("Ready")
		end
		if surfBuddies then
			surfBuddies:SetFlankMode(true)
			surfBuddies:RoarAll()
		end
		setEggPivot(eggVisual, playerEggPos, 0, bossPadPos)
		updateMountAt(playerEggPos, 0, 1 / 60, true)

		if cam then
			cam.CFrame = CFrame.lookAt(layout.introCamPos, layout.introCamLook)
			cam.FieldOfView = 58
		end

		ui:PlayTransitionOut(GuardianFightMath.TRANSITION_DURATION)

		-- 2. Intro Cutscene (1.4s first / 0.8s rematch, skippable)
		do
			local introDuration = if clash.firstEncounter == true then 1.4 else 0.8
			local skipped = false
			ui:ShowIntroBanner(guardianName, function()
				skipped = true
			end, bossPowerText)

			RollVFX.SpawnGroundRing(bossPadPos, 0, color, 14, 0.7, 0.2)
			RollVFX.EmitBurst(bossPos, {
				Count = if isLowGraphics then 10 else 24,
				Color = color,
				Speed = NumberRange.new(10, 22),
				Lifetime = NumberRange.new(0.4, 0.8),
			})
			RollVFX.SpawnShockwave(bossPos, color, 22, 0.55)
			ClientAudio.PlaySound("BassHit", 0.65, 0.8)

			if boss then
				boss:TriggerGesture("Roar", 1.1)
			end

			local revealStart = os.clock()
			while not skipped and (os.clock() - revealStart) < introDuration do
				local now = os.clock()
				local elapsed = now - revealStart
				local alpha = math.clamp(elapsed / introDuration, 0, 1)
				local dt = stepBoss(now)
				local dropY = (1 - math.min(1, alpha * 3)) * 12
				if boss then
					boss:SetTransform(bossPos + Vector3.new(0, dropY, 0), playerPadPos)
				end
				if cam then
					local shake = (1 - alpha) * 0.5 * shakeScale
					local sx = (math.random() - 0.5) * shake
					local sy = (math.random() - 0.5) * shake
					cam.CFrame = CFrame.lookAt(layout.introCamPos + Vector3.new(sx, sy, 0), layout.introCamLook)
					cam.FieldOfView = 58
				end
				setEggPivot(eggVisual, playerEggPos, 0, bossPadPos)
				updateMountAt(playerEggPos, elapsed, dt, true)
				RunService.RenderStepped:Wait()
			end
			if boss then
				boss:SetTransform(bossPos, playerPadPos)
			end
			ui:HideIntroBanner()
		end

		-- 3. Pokémon Attack Exchanges (no beam cylinders; lunge + projectiles + buddy assists + boss counters)
		local playerOrbOrigin = playerEggPos + Vector3.new(0, 1.4, 0)
		local bossTargetPos = bossPos + Vector3.new(0, 4.5, 0)
		local toBossFlat = Vector3.new(bossPadPos.X - playerPadPos.X, 0, bossPadPos.Z - playerPadPos.Z)
		local lungeDir = if toBossFlat.Magnitude > 0.05 then toBossFlat.Unit else Vector3.new(0, 0, -1)

		local tapCount = 0
		local lastTapTime = -10
		local lurchOffset = 0
		local tapShake = 0
		local tapFovPunch = 0
		local currentRatio = 1.0
		local counterVignette = 0
		local clashActive = true

		local function onTap()
			if not clashActive then
				return
			end
			tapCount += 1
			lastTapTime = os.clock()
			ui:PulseTap()
			ui:SetCombo(tapCount)
			ui:SetDialogue("You used EGG SLAM! x" .. tostring(tapCount))

			local punch = GuardianFightMath.TapPunch(tapCount, currentRatio)
			tapShake = math.max(tapShake, punch.shake * shakeScale)
			tapFovPunch = math.max(tapFovPunch, punch.fovPunch)
			lurchOffset = 2.6

			ClientAudio.PlaySound("EggWobble", 0.35, 0.85 + math.min(0.6, (tapCount % 10) * 0.06))

			local thisTap = tapCount
			local thisPunch = punch
			spawnProjectile(playerOrbOrigin, bossTargetPos, color, 1.9, 2.8, 0.14, function()
				RollVFX.SpawnShockwave(bossTargetPos, color, thisPunch.shockwaveRadius, 0.28)
				RollVFX.EmitBurst(bossTargetPos, {
					Count = if isLowGraphics then 4 else 10,
					Color = color,
					Speed = NumberRange.new(8, 16),
					Lifetime = NumberRange.new(0.2, 0.45),
				})
				if boss then
					boss:FlashHit(Color3.new(1, 1, 1), 0.12)
					if thisTap % 3 == 0 then
						boss:TriggerGesture("Recoil", 0.3)
					end
				end
				if thisPunch.comboFlash then
					ui:SpawnHitPopup("SUPER!", color)
					ui:FlashCombo()
					RollVFX.EmitBurst(bossTargetPos, {
						Count = if isLowGraphics then 6 else 14,
						Color = ColorSequence.new(Color3.new(1, 1, 1), color),
						Speed = NumberRange.new(8, 18),
						Lifetime = NumberRange.new(0.25, 0.5),
					})
					ClientAudio.PlaySound("BassHit", 0.55, 1.15)
				end
			end)
		end

		ui:ShowBattleHud(guardianName, bossPowerText, playerPowerText, buddyCount, onTap)
		ui:SetDialogue("Wild " .. string.upper(guardianName) .. " appeared!")
		ui:SetPlayerHp(1)
		ui:SetBossHp(1)

		local duration = math.max(2.5, clash.clashDuration or 4)
		local startT = os.clock()
		local thrashTriggered = false
		local wasBossPulseActive = false
		local nextAssistTime = GuardianFightMath.BUDDY_ASSIST_INTERVAL
		local assistIndex = 0

		while (os.clock() - startT) < duration do
			local now = os.clock()
			local elapsed = now - startT
			local remaining = duration - elapsed
			local dt = stepBoss(now)
			stepProjectiles(now)

			local eval = GuardianClashMath.EvaluateClash(
				clash.playerPower or 1,
				clash.requiredPower or 1,
				tapCount,
				duration,
				clash.clashMult or 0
			)
			currentRatio = eval.finalRatio
			local playerHp, bossHp = GuardianFightMath.BattleHpFractions(eval.finalRatio, elapsed / duration)
			ui:SetPlayerHp(playerHp)
			ui:SetBossHp(bossHp)

			-- Periodic Surf Buddy Assist
			if surfBuddies and buddyCount > 0 and elapsed >= nextAssistTime then
				nextAssistTime += GuardianFightMath.BUDDY_ASSIST_INTERVAL
				assistIndex += 1
				local flankX = if assistIndex % 2 == 1 then -6.5 else 6.5
				local flankOrigin = playerEggPos + Vector3.new(flankX, 2.2, 1.5)
				local assistColor = Color3.fromRGB(115, 235, 255)
				ui:SetDialogue("Surf Buddy jumped in to assist!")
				spawnProjectile(flankOrigin, bossTargetPos, assistColor, 1.7, 3.6, 0.22, function()
					RollVFX.SpawnShockwave(bossTargetPos, assistColor, 10, 0.25)
					RollVFX.EmitBurst(bossTargetPos, {
						Count = if isLowGraphics then 4 else 10,
						Color = assistColor,
						Speed = NumberRange.new(7, 14),
						Lifetime = NumberRange.new(0.2, 0.4),
					})
					if boss then
						boss:FlashHit(assistColor, 0.12)
					end
					ui:SpawnHitPopup("ASSIST!", assistColor)
				end)
			end

			-- Periodic Boss Counter-Attack
			local pulse = GuardianFightMath.BossAttackPulse(elapsed)
			if pulse.active and not wasBossPulseActive then
				if boss then
					boss:TriggerGesture("Attack", 0.42)
					boss:FlashHit(Color3.fromRGB(255, 85, 50), 0.2)
				end
				local counterColor = Color3.fromRGB(255, 85, 45)
				ui:SetDialogue(string.upper(guardianName) .. " used COUNTER STRIKE!")
				ClientAudio.PlaySound("BassHit", 0.45, 0.72)
				spawnProjectile(getBossOrigin(), playerEggPos, counterColor, 2.3, 3.2, 0.24, function()
					RollVFX.SpawnShockwave(playerEggPos, counterColor, 10, 0.25)
					RollVFX.EmitBurst(playerEggPos, {
						Count = if isLowGraphics then 4 else 10,
						Color = counterColor,
						Speed = NumberRange.new(7, 15),
						Lifetime = NumberRange.new(0.2, 0.45),
					})
					tapShake = math.max(tapShake, 0.55 * shakeScale)
					counterVignette = 0.28
				end)
			end
			wasBossPulseActive = pulse.active

			-- Player Strike / Ready pose
			if surfMount then
				local atk = GuardianFightMath.PlayerAttackPose(tapCount, now - lastTapTime)
				if atk.weight > 0.01 then
					surfMount:SetCombatPose("Strike", atk.side, atk.weight)
				else
					surfMount:SetCombatPose("Ready")
				end
			end

			-- Danger vignette (counter-hit flash + final second urgency) & boss thrash
			counterVignette *= math.exp(-6 * dt)
			local endUrgency = if remaining <= 1.0 then (1.0 - remaining) * 0.3 else 0
			ui:SetDangerVignette(math.max(counterVignette, endUrgency))
			if remaining <= 1.0 and not thrashTriggered then
				thrashTriggered = true
				if boss then
					boss:TriggerGesture("Thrash", 0.9)
				end
			end

			lurchOffset *= math.exp(-12 * dt)
			tapShake *= math.exp(-10 * dt)
			tapFovPunch *= math.exp(-9 * dt)

			local eggLurchPos = playerEggPos + lungeDir * lurchOffset
			setEggPivot(eggVisual, eggLurchPos, lurchOffset * 0.2, bossPadPos)
			updateMountAt(eggLurchPos, elapsed, dt, true)

			if boss then
				local bossRumble = if remaining <= 1.0 then (math.random() - 0.5) * 1.4 else 0
				boss:SetTransform(bossPos + Vector3.new(bossRumble, 0, 0), playerPadPos)
			end

			if cam then
				local sx = (math.random() - 0.5) * tapShake
				local sy = (math.random() - 0.5) * tapShake
				cam.CFrame = CFrame.lookAt(layout.battleCamPos + Vector3.new(sx, sy, 0), layout.battleCamLook)
				cam.FieldOfView = 54 + tapFovPunch
			end

			RunService.RenderStepped:Wait()
		end

		clashActive = false
		destroyProjectiles()
		ui:SetDangerVignette(0)

		local okInvoke, resolveRes = pcall(function()
			return ResolveClashRF:InvokeServer(rollId, tapCount)
		end)
		local finalRes = if okInvoke and typeof(resolveRes) == "table"
			then resolveRes
			else { ok = false, won = false }

		-- 4. Resolve
		if finalRes.won then
			if finalRes.newlyDefeated == true then
				-- First-Defeat Golden Capture Egg Cutscene
				local hitStart = os.clock()
				while (os.clock() - hitStart) < GuardianFightMath.HITSTOP_DURATION do
					stepBoss(os.clock())
					RunService.RenderStepped:Wait()
				end

				ui:SetBossHp(0)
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
					boss:FlashHit(Color3.fromRGB(140, 255, 140), 0.35)
				end
				ClientAudio.PlaySound("BassHit", 0.75, 1.0)

				local throwFrom = playerPadPos + Vector3.new(0, 2, 0)
				local throwTo = bossPos + Vector3.new(0, 3, 0)
				local eggLandPos = bossPadPos + Vector3.new(0, 1.4, 0)

				captureEgg = buildCaptureEgg(throwFrom)
				local captureSkipped = false
				ui:ShowSkipButton(function()
					captureSkipped = true
				end)

				-- Phase 4a: Throw (0.45s)
				ui:SetDialogue("Throwing Golden Capture Egg!")
				ClientAudio.PlaySound("ThrowWhoosh", 0.75, 1.05)
				local throwStart = os.clock()
				local throwDur = GuardianFightMath.CAPTURE_THROW_DURATION
				while not captureSkipped and (os.clock() - throwStart) < throwDur do
					local now = os.clock()
					local u = math.clamp((now - throwStart) / throwDur, 0, 1)
					local dt = stepBoss(now)
					local arcPos = GuardianFightMath.CaptureEggArc(u, throwFrom, throwTo)
					if captureEgg and captureEgg.Parent then
						captureEgg:PivotTo(CFrame.new(arcPos) * CFrame.Angles(u * math.pi * 4, 0, 0))
					end
					if cam then
						local cPos = layout.battleCamPos:Lerp(layout.captureCamPos, u)
						local cLook = layout.battleCamLook:Lerp(layout.captureCamLook, u)
						cam.CFrame = CFrame.lookAt(cPos, cLook)
						cam.FieldOfView = 54 - 2 * u
					end
					updateMountAt(playerEggPos, now - throwStart, dt, true)
					RunService.RenderStepped:Wait()
				end

				-- Phase 4b: Pull-In (0.35s)
				if not captureSkipped then
					RollVFX.EmitBurst(throwTo, {
						Count = if isLowGraphics then 10 else 24,
						Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(255, 220, 90)),
						Speed = NumberRange.new(10, 22),
						Lifetime = NumberRange.new(0.25, 0.55),
					})
					RollVFX.SpawnShockwave(throwTo, Color3.fromRGB(255, 225, 95), 18, 0.35)
					ClientAudio.PlaySound("EggBurst", 0.65, 1.2)
				end

				local pullStart = os.clock()
				local pullDur = GuardianFightMath.CAPTURE_PULL_DURATION
				while not captureSkipped and (os.clock() - pullStart) < pullDur do
					local now = os.clock()
					local u = math.clamp((now - pullStart) / pullDur, 0, 1)
					local dt = stepBoss(now)
					if boss then
						boss:SetScaleAndFade(1.0 - 0.95 * u, u)
						boss:SetTransform(bossPos:Lerp(eggLandPos, u), playerPadPos)
					end
					if captureEgg and captureEgg.Parent then
						local eggPos = throwTo:Lerp(eggLandPos, u)
						captureEgg:PivotTo(CFrame.lookAt(eggPos, Vector3.new(layout.captureCamPos.X, eggPos.Y, layout.captureCamPos.Z)))
					end
					if cam then
						cam.CFrame = CFrame.lookAt(layout.captureCamPos, layout.captureCamLook)
						cam.FieldOfView = 52
					end
					updateMountAt(playerEggPos, now - pullStart, dt, true)
					RunService.RenderStepped:Wait()
				end

				if boss then
					boss:SetScaleAndFade(0.05, 1)
				end
				local eggFaceCF = CFrame.lookAt(
					eggLandPos,
					Vector3.new(layout.captureCamPos.X, eggLandPos.Y, layout.captureCamPos.Z)
				)
				if captureEgg and captureEgg.Parent then
					captureEgg:PivotTo(eggFaceCF)
				end

				-- Phase 4c: 3 Wobbles (1.0s)
				ui:SetDialogue("Capturing " .. string.upper(guardianName) .. "...")
				local wobblePeaks = { 0.16, 0.50, 0.83 }
				local nextPeakIdx = 1
				local wobbleStart = os.clock()
				local wobbleDur = GuardianFightMath.CAPTURE_WOBBLE_DURATION
				while not captureSkipped and (os.clock() - wobbleStart) < wobbleDur do
					local now = os.clock()
					local u = math.clamp((now - wobbleStart) / wobbleDur, 0, 1)
					local dt = stepBoss(now)
					local angle = GuardianFightMath.CaptureWobbleAngle(u)
					if captureEgg and captureEgg.Parent then
						captureEgg:PivotTo(eggFaceCF * CFrame.Angles(0, 0, angle))
					end
					if nextPeakIdx <= #wobblePeaks and u >= wobblePeaks[nextPeakIdx] then
						nextPeakIdx += 1
						ClientAudio.PlaySound("EggWobble", 0.55, 0.9 + nextPeakIdx * 0.08)
						RollVFX.EmitBurst(eggLandPos + Vector3.new(0, 1.2, 0), {
							Count = if isLowGraphics then 4 else 10,
							Color = Color3.fromRGB(255, 225, 95),
							Speed = NumberRange.new(5, 11),
							Lifetime = NumberRange.new(0.2, 0.45),
						})
					end
					if cam then
						cam.CFrame = CFrame.lookAt(layout.captureCamPos, layout.captureCamLook)
						cam.FieldOfView = 52
					end
					updateMountAt(playerEggPos, now - wobbleStart, dt, true)
					RunService.RenderStepped:Wait()
				end

				if captureEgg and captureEgg.Parent then
					captureEgg:PivotTo(eggFaceCF)
				end

				-- Phase 4d: "Gotcha!" Showcase (1.15s)
				ui:HideSkipButton()
				RollVFX.EmitBurst(eggLandPos + Vector3.new(0, 1.5, 0), {
					Count = if isLowGraphics then 12 else 28,
					Color = ColorSequence.new(Color3.fromRGB(255, 230, 90), Color3.new(1, 1, 1)),
					Speed = NumberRange.new(10, 22),
					Lifetime = NumberRange.new(0.4, 0.85),
				})
				RollVFX.SpawnShockwave(eggLandPos, Color3.fromRGB(255, 225, 95), 20, 0.45)
				if cam then
					RollVFX.SpawnRays(
						eggLandPos + Vector3.new(0, 1.8, 0),
						cam.CFrame.Position,
						Color3.fromRGB(255, 230, 110),
						12,
						14,
						0.55
					)
				end
				ClientAudio.PlaySound("RewardShine", 0.85, 1.0)

				local miniBasePos = bossPadPos + Vector3.new(-4.5, 0.2, 2.2)
				miniBoss = BossRigAnimator.Spawn(modelName, miniBasePos, 5, layout.captureCamPos)

				local buffText = formatBuffText(finalRes.guardianBuff, areaKey)
				ui:ShowCaptureReward(guardianName, buffText, finalRes.autoEquipped == true)

				local revStart = os.clock()
				local revDur = GuardianFightMath.CAPTURE_REVEAL_DURATION
				local lastMiniTick = revStart
				while not captureSkipped and (os.clock() - revStart) < revDur do
					local now = os.clock()
					local elapsed = now - revStart
					local dt = math.clamp(now - lastMiniTick, 1 / 240, 0.1)
					lastMiniTick = now
					if miniBoss then
						local hopY = math.abs(math.sin(elapsed * 8.5)) * 2.2
						miniBoss:SetTransform(miniBasePos + Vector3.new(0, hopY, 0), layout.captureCamPos)
						miniBoss:Update(dt, elapsed)
					end
					if cam then
						cam.CFrame = CFrame.lookAt(layout.captureCamPos, layout.captureCamLook)
						cam.FieldOfView = 52
					end
					updateMountAt(playerEggPos, elapsed, dt, true)
					RunService.RenderStepped:Wait()
				end
			else
				-- Rematch Win: quick faint + 0.8s boss stagger/dissolve
				ui:SetBossHp(0)
				ui:SetDialogue(string.upper(guardianName) .. " fainted!")
				RollVFX.SpawnShockwave(bossPos, Color3.fromRGB(120, 255, 130), 30, 0.5)
				if cam then
					RollVFX.SpawnRays(
						bossPos + Vector3.new(0, 4, 0),
						cam.CFrame.Position,
						Color3.fromRGB(160, 255, 140),
						10,
						14,
						0.4
					)
				end
				if boss then
					boss:FlashHit(Color3.fromRGB(140, 255, 140), 0.35)
				end
				ClientAudio.PlaySound("BassHit", 0.75, 1.0)
				ui:ShowOutcomeBanner("GUARDIAN DEFEATED!", Color3.fromRGB(125, 255, 120))

				local resStart = os.clock()
				local resDur = 0.8
				while (os.clock() - resStart) < resDur do
					local now = os.clock()
					local a = math.clamp((now - resStart) / resDur, 0, 1)
					local dt = stepBoss(now)
					local stag = GuardianFightMath.BossStagger(a)
					if boss then
						boss:SetScaleAndFade(stag.scale, stag.dissolve)
						boss:SetTransform(
							bossPos + Vector3.new(0, a * 2, -stag.pushBack),
							playerPadPos,
							a * 0.6,
							a * 1.4,
							a * 0.4
						)
					end
					updateMountAt(playerEggPos, a, dt, true)
					RunService.RenderStepped:Wait()
				end
			end
		else
			-- Lose: Boss Stomp tell (0.4s) -> knockback arc on arena (0.7s)
			if boss then
				boss:TriggerGesture("Stomp", 0.5)
			end
			local tellStart = os.clock()
			while (os.clock() - tellStart) < 0.4 do
				local now = os.clock()
				local dt = stepBoss(now)
				if boss then
					boss:SetTransform(bossPos, playerPadPos)
				end
				updateMountAt(playerEggPos, now - tellStart, dt, true)
				RunService.RenderStepped:Wait()
			end

			ui:SetPlayerHp(0)
			ui:SetDialogue(string.upper(guardianName) .. " was too strong! Need ~" .. bossPowerText .. " Power")
			ui:ShowOutcomeBanner("TRY AGAIN — BEEF UP YOUR POWER!", Color3.fromRGB(255, 105, 85))
			ClientAudio.PlaySound("BassHit", 0.75, 0.65)
			if surfMount then
				surfMount:SetCombatPose("Surf")
			end

			local backDir = -lungeDir
			local kbStart = os.clock()
			local kbDur = 0.7
			while (os.clock() - kbStart) < kbDur do
				local now = os.clock()
				local a = math.clamp((now - kbStart) / kbDur, 0, 1)
				local dt = stepBoss(now)
				if boss then
					boss:SetTransform(bossPos, playerPadPos)
				end
				local kbOff, spin = GuardianFightMath.Knockback(a, 14, 6)
				local kbPos = playerEggPos + backDir * kbOff.Z + Vector3.new(0, kbOff.Y, 0)
				setEggPivot(eggVisual, kbPos, spin)
				updateMountAt(kbPos, a, dt, true)
				if cam then
					local sx = (math.random() - 0.5) * 0.5 * shakeScale
					cam.CFrame = CFrame.lookAt(layout.battleCamPos + Vector3.new(sx, 0, 0), kbPos)
				end
				RunService.RenderStepped:Wait()
			end
		end

		-- 5. Exit Wipe: shutter close -> restore to mountain gatePos -> shutter open
		ui:PlayTransitionIn(GuardianFightMath.TRANSITION_DURATION)
		destroyStageActors()
		if surfMount then
			surfMount:SetCombatPose("Surf")
		end
		if surfBuddies then
			surfBuddies:SetFlankMode(false)
		end
		setEggPivot(eggVisual, gatePos, 0)
		updateMountAt(gatePos, 0, 1 / 60, false)
		if cam then
			cam.FieldOfView = baseFov
		end
		if not finalRes.won then
			for _ = 1, 3 do
				RollVFX.SpawnCrackFX(gatePos, SurfMath.BASE_EGG_HEIGHT, color, Color3.new(1, 1, 1))
			end
		end
		ui:PlayTransitionOut(GuardianFightMath.TRANSITION_DURATION)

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
