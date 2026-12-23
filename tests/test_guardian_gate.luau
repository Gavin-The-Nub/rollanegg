--!strict
-- Unit & behavioral tests for GuardianGateMath (rear-end gate stance, lock-on tracking,
-- swept pass-through detection, tumble knockback + dizzy flop curve, orbiting stars)
-- and GuardianPatrolController's 3-state machine (Patrol -> GateBlock -> KnockedOut -> Patrol).

local roblox = require("@lune/roblox")
local Runner = require("./luau_test_runner")
Runner.installShims()

local GuardianGateMath = Runner.loadLuau("src/ReplicatedStorage/Shared/GuardianGateMath.luau", {
	Vector3 = roblox.Vector3,
})

-- 1. RearGateLocalZ places boss cleanly at the downhill (-Z) end of SlopeFloor
Runner.assertNear(GuardianGateMath.RearGateLocalZ(88), -88, 1e-4, "RearGateLocalZ maps positive limitZ to -limitZ")
Runner.assertNear(GuardianGateMath.RearGateLocalZ(0), 0, 1e-4, "RearGateLocalZ clamps zero cleanly")
Runner.assertNear(GuardianGateMath.RearGateLocalZ(-10), 0, 1e-4, "RearGateLocalZ clamps negative input to 0")

-- 2. StepRearApproachZ sprints smoothly from mid-biome patrol to rear gate edge in < 0.8s
do
	local z = 45.0
	local rearZ = -88.0
	for _ = 1, 50 do -- 50 * 0.016s = 0.8s
		z = GuardianGateMath.StepRearApproachZ(z, rearZ, 0.016)
	end
	Runner.assertNear(z, rearZ, 0.25, "Boss reaches rear end of biome rapidly during aim")
end

-- 3. StepGateTrack mirrors player lateralX tightly, clamps inside canyon limits, and faces uphill (+Z)
do
	local x = 0
	local limitX = 48
	local lastYaw = GuardianGateMath.FACE_UPHILL_YAW
	for _ = 1, 30 do
		local nx, _, yaw = GuardianGateMath.StepGateTrack(x, 32, limitX, 0.016)
		x = nx
		lastYaw = yaw
	end
	Runner.assertNear(x, 32, 0.5, "Lock-on tracker converges onto player lateralX=32")
	Runner.assertNear(lastYaw, math.pi, 0.08, "Once centered on player lane, boss faces straight uphill (+Z)")

	-- While actively moving right, boss leans yaw slightly right (+X) toward strafe direction
	local _, velR, yawR = GuardianGateMath.StepGateTrack(-20, 30, limitX, 0.016)
	Runner.assertTrue(velR > 0, "Moving toward +30 gives positive velocity")
	Runner.assertTrue(yawR > math.pi, "Strafing right banks aimYaw slightly right of +Z")

	-- While moving left, boss leans yaw slightly left (-X)
	local _, velL, yawL = GuardianGateMath.StepGateTrack(20, -30, limitX, 0.016)
	Runner.assertTrue(velL < 0, "Moving toward -30 gives negative velocity")
	Runner.assertTrue(yawL < math.pi, "Strafing left banks aimYaw slightly left of +Z")

	-- Extreme targetX clamps safely inside [-limitX, +limitX]
	local clampedR = GuardianGateMath.StepGateTrack(47, 999, limitX, 0.05)
	local clampedL = GuardianGateMath.StepGateTrack(-47, -999, limitX, 0.05)
	Runner.assertTrue(clampedR <= limitX, "Right tracking clamps inside limitX")
	Runner.assertTrue(clampedL >= -limitX, "Left tracking clamps inside -limitX")
end

-- 4. ChooseKnockbackSide pushes boss away from nearest canyon wall
Runner.assertEq(GuardianGateMath.ChooseKnockbackSide(15), -1, "Boss on right side knocks inward to left (-1)")
Runner.assertEq(GuardianGateMath.ChooseKnockbackSide(0), -1, "Boss on center knocks cleanly to -1")
Runner.assertEq(GuardianGateMath.ChooseKnockbackSide(-12), 1, "Boss on left side knocks inward to right (+1)")

-- 5. Exact visual contact trigger distance + swept pass-through trigger
do
	local triggerForest = GuardianGateMath.BossGateTriggerDistance(5, 168, 220, -88, 12)
	Runner.assertTrue(triggerForest > 140 and triggerForest < 165, "Forest visual trigger lines up right in front of rear-end boss")
	local triggerShadow = GuardianGateMath.BossGateTriggerDistance(3365, 840, 381, -160, 12)
	Runner.assertTrue(triggerShadow > 4090 and triggerShadow < 4140, "ShadowRealm visual trigger scales cleanly to late biome")
end
Runner.assertEq(GuardianGateMath.ShouldTriggerGatePass(5, 140, 173, false), false, "Does not trigger before impact lead window")
Runner.assertEq(GuardianGateMath.ShouldTriggerGatePass(150, 166, 173, false), true, "Triggers cleanly at gateDistance - IMPACT_LEAD_STUDS")
Runner.assertEq(GuardianGateMath.ShouldTriggerGatePass(140, 230, 173, false), true, "Swept check prevents high-speed tunneling across gate")
Runner.assertEq(GuardianGateMath.ShouldTriggerGatePass(150, 173, 173, true), false, "Never double-triggers when alreadyTriggered")
Runner.assertEq(GuardianGateMath.ShouldTriggerGatePass(341, 400, 173, false), false, "Does not re-trigger earlier biome when starting far past it")

-- 6. 3-phase cartoon tumble knockback + dizzy flop curve (blasts forward ahead of 160 studs/sec surfer!)
do
	local restH = 11.0
	local flopH = 5.0
	local s0 = GuardianGateMath.SampleKnockback(0.0, -1, restH, flopH)
	Runner.assertEq(s0.phase, "Launch", "t=0 starts in Launch phase")
	Runner.assertNear(s0.offsetX, 0, 1e-4, "t=0 starts at zero X offset")
	Runner.assertNear(s0.offsetZ, 0, 1e-4, "t=0 starts at zero Z offset")
	Runner.assertNear(s0.offsetY, restH, 1e-4, "t=0 starts at standing height")
	Runner.assertNear(s0.starsAlpha, 0, 1e-4, "Stars hidden at instant of impact")

	local tMid = GuardianGateMath.KNOCKBACK_ARC_DURATION * 0.5
	local sPeak = GuardianGateMath.SampleKnockback(tMid, -1, restH, flopH)
	Runner.assertEq(sPeak.phase, "Launch", "Mid-arc is in Launch phase")
	Runner.assertTrue(sPeak.offsetY > restH + 10, "Boss launches high into the air on impact")
	-- Surfer moves ~160*tMid ≈ 62 studs downhill; boss must fly well ahead of surfer so player watches it in front!
	Runner.assertTrue(-sPeak.offsetZ > 160 * tMid + 40, "Boss blasts ahead of 160 studs/sec surfer so knockback happens in front of camera")
	Runner.assertTrue(sPeak.offsetX < -5, "Boss with sideSign=-1 deflects left")
	Runner.assertTrue(sPeak.pitchRad < -math.pi, "Boss tumbles backward in mid-air")

	local tBounce = GuardianGateMath.KNOCKBACK_ARC_DURATION + 0.14
	local sBounce = GuardianGateMath.SampleKnockback(tBounce, 1, restH, flopH)
	Runner.assertEq(sBounce.phase, "Bounce", "Post-arc enters cartoon Bounce phase")
	Runner.assertTrue(sBounce.offsetY > flopH + 1.5, "Bounce lifts boss off the slope before settling")
	Runner.assertTrue(-sBounce.offsetZ > 160 * tBounce + 25, "Boss bounces right in front of the surfing player")
	Runner.assertTrue(sBounce.offsetX > 12, "Boss with sideSign=+1 deflects right")
	Runner.assertNear(sBounce.starsAlpha, 1.0, 1e-4, "Orbiting stars are full visibility during Bounce")

	local sDizzy1 = GuardianGateMath.SampleKnockback(2.0, -1, restH, flopH)
	local sDizzy2 = GuardianGateMath.SampleKnockback(2.4, -1, restH, flopH)
	Runner.assertEq(sDizzy1.phase, "Dizzy", "After flight boss settles into Dizzy flop")
	Runner.assertNear(sDizzy1.offsetY, flopH, 1e-4, "Dizzy boss rests grounded at flopHeightOffset")
	Runner.assertNear(sDizzy1.offsetX, -GuardianGateMath.KNOCKBACK_SIDE_STUDS, 1e-4, "Dizzy boss rests at full knockback X")
	Runner.assertNear(sDizzy1.offsetZ, -GuardianGateMath.KNOCKBACK_BACK_STUDS, 1e-4, "Dizzy boss rests at full forward knockback Z")
	Runner.assertNear(sDizzy1.starsAlpha, 1.0, 1e-4, "Dizzy stars remain fully visible")
	Runner.assertTrue(sDizzy2.starOrbitAngle > sDizzy1.starOrbitAngle, "Dizzy stars keep orbiting continuously")
end

-- 7. DizzyStarLocalOffset distributes stars evenly in a circle around the head
do
	local p1 = GuardianGateMath.DizzyStarLocalOffset(1, 5, 0, 4.0, 0)
	local p2 = GuardianGateMath.DizzyStarLocalOffset(2, 5, 0, 4.0, 0)
	local r1 = math.sqrt(p1.X * p1.X + p1.Z * p1.Z)
	local r2 = math.sqrt(p2.X * p2.X + p2.Z * p2.Z)
	Runner.assertNear(r1, 4.0, 1e-4, "Star 1 sits on orbit radius")
	Runner.assertNear(r2, 4.0, 1e-4, "Star 2 sits on orbit radius")
	Runner.assertTrue((p1 - p2).Magnitude > 3.5, "Adjacent stars are evenly spaced around the orbit")
end

-- 8. Behavioral test: GuardianPatrolController 3-state machine (Patrol -> GateBlock -> KnockedOut -> Patrol)
--    verifies rear-end positioning, lock-on tracking, beaten pass-through knockback + VFX, unbeaten protection,
--    stationary preview immunity, and clean reset on ExitGateBlockMode.
do
	local configCache: { [string]: any } = {}
	local configFolder: { [string]: any } = {}
	for _, n in ipairs({ "GameConfig", "AreasConfig" }) do
		configFolder[n] = { Name = n, _path = "src/ReplicatedStorage/Config/" .. n .. ".luau" }
	end
	function configFolder:WaitForChild(name: string)
		return configFolder[name]
	end

	local sharedFolder: { [string]: any } = {}
	for _, n in ipairs({ "SurfMath", "AnimalAnimator", "AnimalVisuals", "GuardianGateMath" }) do
		sharedFolder[n] = { Name = n, _path = "src/ReplicatedStorage/Shared/" .. n .. ".luau" }
	end
	function sharedFolder:WaitForChild(name: string)
		return sharedFolder[name]
	end

	local repStorage: any = {
		WaitForChild = function(_, name: string)
			if name == "Config" then return configFolder end
			if name == "Shared" then return sharedFolder end
			return nil
		end,
		FindFirstChild = function(_, name: string)
			if name == "Config" then return configFolder end
			if name == "Shared" then return sharedFolder end
			return nil
		end,
	}

	local impactCalls: { { pos: any, color: any } } = {}
	local bounceDustCalls = 0
	local crownCalls: { [string]: { headPos: any, alpha: number, orbitAngle: number } } = {}
	local clearAllCount = 0
	local mockKnockbackVFX = {
		SpawnImpactBurst = function(pos: any, color: any)
			table.insert(impactCalls, { pos = pos, color = color })
		end,
		SpawnBounceDust = function()
			bounceDustCalls += 1
		end,
		UpdateDizzyCrown = function(key: string, headPos: any, _radius: number, orbitAngle: number, alpha: number)
			crownCalls[key] = { headPos = headPos, alpha = alpha, orbitAngle = orbitAngle }
		end,
		ClearBoss = function(key: string)
			crownCalls[key] = nil
		end,
		ClearAll = function()
			clearAllCount += 1
			table.clear(crownCalls)
		end,
	}

	local function loadSharedOrCfg(target: any)
		if typeof(target) == "table" and target._mod then
			return target._mod
		end
		if typeof(target) == "table" and target._path then
			if configCache[target._path] == nil then
				local parent = if string.find(target._path, "/Config/") then configFolder else sharedFolder
				configCache[target._path] = Runner.loadLuau(target._path, {
					require = loadSharedOrCfg,
					script = { Name = target.Name, Parent = parent },
					Vector3 = roblox.Vector3,
					CFrame = roblox.CFrame,
					game = {
						GetService = function(_, svc: string)
							if svc == "ReplicatedStorage" then return repStorage end
							if svc == "RunService" then
								return { IsRunning = function() return false end, IsClient = function() return true end }
							end
							return {}
						end,
					},
				})
			end
			return configCache[target._path]
		end
		error("Unexpected require: " .. tostring(target))
	end

	local AreasConfig = loadSharedOrCfg(configFolder.AreasConfig)
	local SurfMath = loadSharedOrCfg(sharedFolder.SurfMath)

	local function makeMockStatue(name: string, parentObj: any, stationary: boolean)
		local rootCF = roblox.CFrame.new(0, 10, 0)
		local bodyPart: any = {
			Name = "Root",
			CFrame = rootCF,
			Size = roblox.Vector3.new(12, 20, 14),
			Anchored = true,
			CanCollide = false,
			CanQuery = false,
			CanTouch = false,
			Massless = false,
			PivotOffset = roblox.CFrame.identity,
			Parent = nil,
		}
		function bodyPart:IsA(cls: string)
			return cls == "BasePart" or cls == "Part"
		end

		local attrs: { [string]: any } = {
			GuardianModelName = name,
			StationaryShowcase = stationary,
		}
		local scaleVal = 1.0
		local statue: any = {
			Name = "GuardianStatue",
			PrimaryPart = bodyPart,
			WorldPivot = rootCF,
			Parent = parentObj,
		}
		bodyPart.Parent = statue
		function statue:IsA(cls: string)
			return cls == "Model"
		end
		function statue:GetAttribute(k: string)
			return attrs[k]
		end
		function statue:GetDescendants()
			return { bodyPart }
		end
		function statue:FindFirstChild(n: string)
			return if n == "Root" then bodyPart else nil
		end
		function statue:FindFirstChildWhichIsA(cls: string)
			if cls == "BasePart" then return bodyPart end
			return nil
		end
		function statue:GetPivot()
			return bodyPart.CFrame
		end
		function statue:GetScale()
			return scaleVal
		end
		function statue:ScaleTo(s: number)
			scaleVal = s
		end
		function statue:PivotTo(cf: any)
			bodyPart.CFrame = cf
			statue.WorldPivot = cf
		end
		return statue, bodyPart
	end

	local function makeMockZone(areaKey: string, centerZ: number, centerY: number, modelName: string?)
		local slopeCF = roblox.CFrame.new(0, centerY, centerZ) * roblox.CFrame.Angles(math.rad(-22), 0, 0)
		local slopeFloor: any = {
			Name = "SlopeFloor",
			CFrame = slopeCF,
			Size = roblox.Vector3.new(140, 8, 220),
			Parent = nil,
		}
		function slopeFloor:IsA(cls: string)
			return cls == "BasePart" or cls == "Part"
		end
		local zoneModel: any = { Name = areaKey, Parent = nil }
		local zoneProps: any = { Name = "ZoneProps", Parent = zoneModel }
		slopeFloor.Parent = zoneModel
		function zoneModel:IsA(cls: string) return cls == "Model" end
		function zoneModel:GetAttribute() return nil end
		function zoneModel:FindFirstChild(n: string)
			if n == "SlopeFloor" then return slopeFloor end
			if n == "ZoneProps" then return zoneProps end
			return nil
		end
		local statue, bodyPart = makeMockStatue(modelName or "Mesh_Tiger", zoneProps, false)
		return zoneModel, slopeFloor, statue, bodyPart
	end

	local forestZone, forestFloor, forestStatue, forestBody = makeMockZone("Forest", -180, 1400, "Mesh_Tiger")
	-- Savana uses winged Phoenix to verify winged bosses plant right on SlopeFloor like non-winged bosses!
	local savanaZone, savanaFloor, savanaStatue, savanaBody = makeMockZone("Savana", -400, 1300, "Phoenix")
	local previewFolder: any = { Name = "SafezoneBossPreview" }
	local previewStatue, previewBody = makeMockStatue("Mesh_Dragon", previewFolder, true)
	local previewStartPos = previewBody.CFrame.Position

	local mountainZones: any = {
		Name = "MountainZones",
		GetDescendants = function()
			return { forestZone, forestFloor, forestStatue, savanaZone, savanaFloor, savanaStatue }
		end,
		DescendantAdded = { Connect = function() return { Disconnect = function() end } end },
	}
	previewFolder.GetDescendants = function()
		return { previewStatue }
	end
	previewFolder.DescendantAdded = { Connect = function() return { Disconnect = function() end } end }

	local hbCb: (() -> ())? = nil
	local simClock = 100.0
	local mockWorkspace: any = {
		CurrentCamera = { CFrame = roblox.CFrame.new(0, 1450, -70) },
		FindFirstChild = function(_, name: string)
			if name == "MountainZones" then return mountainZones end
			if name == "SafezoneBossPreview" then return previewFolder end
			return nil
		end,
		Raycast = function() return nil end,
	}

	local mockClientFolder = {
		WaitForChild = function(_, name: string)
			if name == "BossKnockbackVFX" then
				return { _mod = mockKnockbackVFX }
			end
			error("Unexpected client child: " .. tostring(name))
		end,
	}

	local GuardianPatrolController = Runner.loadLuau("src/StarterPlayer/StarterPlayerScripts/Client/GuardianPatrolController.luau", {
		os = { clock = function() return simClock end, time = os.time },
		script = { Name = "GuardianPatrolController", Parent = mockClientFolder },
		require = loadSharedOrCfg,
		Vector3 = roblox.Vector3,
		CFrame = roblox.CFrame,
		RaycastParams = {
			new = function()
				return { FilterType = nil, FilterDescendantsInstances = {} }
			end,
		},
		Enum = {
			RaycastFilterType = { Exclude = "Exclude" },
		},
		game = {
			GetService = function(_, svc: string)
				if svc == "ReplicatedStorage" then return repStorage end
				if svc == "Workspace" then return mockWorkspace end
				if svc == "RunService" then
					return {
						Heartbeat = {
							Connect = function(_, fn: () -> ())
								hbCb = fn
								return { Disconnect = function() end }
							end,
						},
					}
				end
				return {}
			end,
		},
	})

	GuardianPatrolController.Init()
	Runner.assertTrue(hbCb ~= nil, "GuardianPatrolController connected Heartbeat")

	local stepFrames = function(n: number, dt: number?)
		local step = dt or 0.02
		for _ = 1, n do
			simClock += step
			;(hbCb :: () -> ())()
		end
	end

	-- Enter GateBlock mode (as when stepping onto the orange RollStrip)
	GuardianPatrolController.EnterGateBlockMode(18)
	stepFrames(60, 0.02)

	local limitX, limitZ = SurfMath.BiomePatrolBounds(forestFloor.Size, 12, 14)
	local expectedRearZ = GuardianGateMath.RearGateLocalZ(limitZ)
	local forestLocal = forestFloor.CFrame:ToObjectSpace(forestBody.CFrame)
	Runner.assertNear(forestLocal.Position.Z, expectedRearZ, 0.6, "Forest boss moved to rear end (-limitZ) of its biome")
	Runner.assertNear(forestLocal.Position.X, 18, 0.6, "Forest boss mirrored player initial X=18")

	-- Steer left to -26 during roll: both Forest and Savana bosses track player left!
	local forestGate = AreasConfig.ByKey.Forest.StartDistance + AreasConfig.ByKey.Forest.Length
	local savanaGate = AreasConfig.ByKey.Savana.StartDistance + AreasConfig.ByKey.Savana.Length
	local beaten = { Forest = true } -- Forest beaten, Savana NOT beaten

	local earlyImpacts = GuardianPatrolController.UpdateRollProgress(10, 90, -26, beaten, false)
	Runner.assertEq(#earlyImpacts, 0, "No knockback before reaching Forest gate")
	stepFrames(40, 0.02)

	local forestTracked = forestFloor.CFrame:ToObjectSpace(forestBody.CFrame)
	local savanaTracked = savanaFloor.CFrame:ToObjectSpace(savanaBody.CFrame)
	Runner.assertNear(forestTracked.Position.X, -26, 0.8, "Forest boss tracks player steering to X=-26")
	Runner.assertNear(savanaTracked.Position.X, -26, 0.8, "Winged Savana boss also tracks player steering to X=-26")
	Runner.assertNear(
		savanaTracked.Position.Y,
		forestTracked.Position.Y,
		0.5,
		"Winged Phoenix boss stands grounded on SlopeFloor at same height as non-winged Tiger boss"
	)

	-- Stationary preview statue in SafezoneBossPreview must NEVER move horizontally during GateBlock
	Runner.assertNear(previewBody.CFrame.Position.X, previewStartPos.X, 1e-3, "SafezoneBossPreview statue stays stationary in X")
	Runner.assertNear(previewBody.CFrame.Position.Z, previewStartPos.Z, 1e-3, "SafezoneBossPreview statue stays stationary in Z")

	-- Pass through beaten Forest boss (triggers right at visual front contact!) -> triggers comic knockback + dizzy stars!
	local forestTrigger = GuardianGateMath.BossGateTriggerDistance(
		AreasConfig.ByKey.Forest.StartDistance,
		AreasConfig.ByKey.Forest.Length,
		forestFloor.Size.Z,
		expectedRearZ
	)
	local passImpacts = GuardianPatrolController.UpdateRollProgress(forestTrigger - 15, forestTrigger + 1, -26, beaten, false)
	Runner.assertEq(#passImpacts, 1, "Crossing beaten Forest boss triggers exactly 1 knockback impact")
	Runner.assertEq(passImpacts[1].areaKey, "Forest", "Impact reports Forest areaKey")
	Runner.assertEq(#impactCalls, 1, "BossKnockbackVFX.SpawnImpactBurst called once on smash")

	-- Passing again does NOT double-trigger
	local dupImpacts = GuardianPatrolController.UpdateRollProgress(forestTrigger + 1, forestGate + 10, -26, beaten, false)
	Runner.assertEq(#dupImpacts, 0, "Beaten Forest boss does not double-trigger knockback")

	-- Step through flight into dizzy flop -> Forest boss blasts far downhill IN FRONT of surfer, bounces with dust VFX, and activates orbiting stars
	stepFrames(75, 0.02) -- 1.5s elapsed -> Dizzy phase
	local forestKnockedLocal = forestFloor.CFrame:ToObjectSpace(forestBody.CFrame)
	Runner.assertTrue(
		forestKnockedLocal.Position.Z < expectedRearZ - 180,
		"Knocked Forest boss blasted forward downhill in front of surfer"
	)
	Runner.assertEq(bounceDustCalls, 1, "Cartoon bounce dust VFX fired once when boss slammed onto slope")
	Runner.assertTrue(
		forestKnockedLocal.Position.X > -26 + 10,
		"Forest boss at X=-26 deflected inward (+X) away from left canyon wall"
	)
	Runner.assertTrue(crownCalls.Forest ~= nil, "Dizzy stars crown spawned and updated for Forest boss")
	Runner.assertNear(crownCalls.Forest.alpha, 1.0, 1e-3, "Dizzy stars reach full alpha during dizzy flop")

	-- Passing unbeaten Savana gate does NOT auto-knock Savana (server clash handles unbeaten bosses)
	local unbeatenImpacts = GuardianPatrolController.UpdateRollProgress(savanaGate - 20, savanaGate + 5, -26, beaten, false)
	Runner.assertEq(#unbeatenImpacts, 0, "Unbeaten Savana boss is not knocked back automatically")

	-- Winning Savana boss fight explicitly triggers knockback via TriggerBossKnockback
	local winKnock = GuardianPatrolController.TriggerBossKnockback("Savana", false)
	Runner.assertTrue(winKnock ~= nil and winKnock.areaKey == "Savana", "TriggerBossKnockback launches freshly defeated Savana boss")
	Runner.assertEq(#impactCalls, 2, "Second impact burst fired for Savana victory knockback")

	-- Exiting GateBlock mode clears all cartoon VFX and restores bosses cleanly inside patrol bounds
	local clearsBefore = clearAllCount
	GuardianPatrolController.ExitGateBlockMode()
	Runner.assertEq(clearAllCount, clearsBefore + 1, "ExitGateBlockMode calls BossKnockbackVFX.ClearAll")
	Runner.assertEq(crownCalls.Forest, nil, "Dizzy stars cleared on ExitGateBlockMode")
	local forestResetLocal = forestFloor.CFrame:ToObjectSpace(forestBody.CFrame)
	Runner.assertTrue(
		math.abs(forestResetLocal.Position.X) <= limitX + 0.1 and math.abs(forestResetLocal.Position.Z) <= limitZ + 0.1,
		"Forest boss returns inside biome patrol bounds on ExitGateBlockMode"
	)
end

print("ALL GUARDIAN GATE MATH & CONTROLLER TESTS PASSED")
