--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Config = ReplicatedStorage:WaitForChild("Config")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local GameConfig = require(Config:WaitForChild("GameConfig"))
local LevelConfig = require(Config:WaitForChild("LevelConfig"))
local EggHatchMath = require(Shared:WaitForChild("EggHatchMath"))
local PullUpAnimMath = require(Shared:WaitForChild("PullUpAnimMath"))
local ClientState = require(script.Parent:WaitForChild("ClientState"))
local UIStyle = require(script.Parent:WaitForChild("UIStyle"))
local TrainRep = Remotes:WaitForChild("Train_Rep") :: RemoteFunction
local TrainSetState = Remotes:WaitForChild("Train_SetState") :: RemoteEvent

local TrainingController = {}
local isTraining = false

type CharRig = {
	motorsByPart: { [string]: Motor6D },
	isR15: boolean,
	hrp: BasePart?,
	leftHand: BasePart?,
	rightHand: BasePart?,
}

local rigCache: { [Model]: CharRig } = {}

local function getCharRig(char: Model): CharRig
	local cached = rigCache[char]
	if cached then
		return cached
	end
	local motorsByPart: { [string]: Motor6D } = {}
	for _, desc in ipairs(char:GetDescendants()) do
		if desc:IsA("Motor6D") and desc.Part1 then
			motorsByPart[desc.Part1.Name] = desc
		end
	end
	local leftHand = char:FindFirstChild("LeftHand") :: BasePart?
	local rightHand = char:FindFirstChild("RightHand") :: BasePart?
	local rig: CharRig = {
		motorsByPart = motorsByPart,
		isR15 = leftHand ~= nil and rightHand ~= nil and motorsByPart["LowerTorso"] ~= nil,
		hrp = char:FindFirstChild("HumanoidRootPart") :: BasePart?,
		leftHand = leftHand,
		rightHand = rightHand,
	}
	rigCache[char] = rig
	return rig
end

local function resetCharMotors(char: Model)
	for _, desc in ipairs(char:GetDescendants()) do
		if desc:IsA("Motor6D") then
			desc.Transform = CFrame.new()
		end
	end
end

local function applyCharacterPullUpPose(char: Model, barPos: Vector3, elapsed: number, repInterval: number, snapHands: boolean, isRemote: boolean)
	local rig = getCharRig(char)
	local timePos = PullUpAnimMath.SampleTimePosition(elapsed, repInterval, 1)

	local function withRemoteBarShift(motor: Motor6D, baseTransform: CFrame): CFrame
		if not isRemote or not rig.hrp or not rig.hrp.Parent then
			return baseTransform
		end
		local targetRootPos = barPos - Vector3.new(0, 3.2, 0)
		local deltaWorld = targetRootPos - rig.hrp.Position
		if deltaWorld.Magnitude > 0.25 and deltaWorld.Magnitude < 25 then
			local localShift = (rig.hrp.CFrame * motor.C0):VectorToObjectSpace(deltaWorld)
			return CFrame.new(localShift) * baseTransform
		end
		return baseTransform
	end

	if rig.isR15 then
		for boneName, motor in pairs(rig.motorsByPart) do
			if PullUpAnimMath.R15_TRACKS[boneName] and motor.Parent then
				local cf = PullUpAnimMath.SampleBoneCFrame(boneName, timePos)
				if boneName == "LowerTorso" then
					cf = withRemoteBarShift(motor, cf)
				end
				motor.Transform = cf
			end
		end
	else
		-- R6 fallback mapped to the exact LowerTorso lift curve
		local ltPos = PullUpAnimMath.SampleBonePosition("LowerTorso", timePos)
		local phase = math.clamp((ltPos.Y - 0.55) / (1.625 - 0.55), 0, 1)
		local rootJoint = rig.motorsByPart["Torso"]
		if rootJoint and rootJoint.Parent then
			rootJoint.Transform = withRemoteBarShift(rootJoint, CFrame.new(0, 0, ltPos.Y - 0.55))
		end
		local lShoulder = rig.motorsByPart["Left Arm"]
		if lShoulder and lShoulder.Parent then
			lShoulder.Transform = CFrame.Angles(0, 0, -math.rad(165 - 65 * phase))
		end
		local rShoulder = rig.motorsByPart["Right Arm"]
		if rShoulder and rShoulder.Parent then
			rShoulder.Transform = CFrame.Angles(0, 0, math.rad(165 - 65 * phase))
		end
	end

	if snapHands and rig.hrp and rig.hrp.Parent then
		if rig.isR15 and rig.leftHand and rig.rightHand and rig.leftHand.Parent and rig.rightHand.Parent then
			local offset = PullUpAnimMath.ComputeHandLockOffset(barPos, rig.leftHand.Position, rig.rightHand.Position)
			if offset.Magnitude > 0.001 then
				rig.hrp.CFrame = rig.hrp.CFrame + offset
			end
		elseif not rig.isR15 then
			local lArm = char:FindFirstChild("Left Arm") :: BasePart?
			local rArm = char:FindFirstChild("Right Arm") :: BasePart?
			if lArm and rArm then
				local midTop = (lArm.Position + rArm.Position) * 0.5 + Vector3.new(0, 0.9, 0)
				local offset = barPos - midTop
				if offset.Magnitude > 0.001 then
					rig.hrp.CFrame = rig.hrp.CFrame + offset
				end
			end
		end
	end
end

local function getStationBarPosition(trainingArea: Instance?, promptParent: Instance): Vector3
	if trainingArea then
		local standModel = trainingArea:FindFirstChild("StandModel")
		if standModel then
			local barFolder = standModel:FindFirstChild("Bar", true)
			if barFolder then
				local mainBar = barFolder:FindFirstChild("Main")
				if mainBar and mainBar:IsA("BasePart") then
					return mainBar.Position
				end
				local sum = Vector3.zero
				local count = 0
				for _, desc in ipairs(barFolder:GetDescendants()) do
					if desc:IsA("BasePart") then
						sum += desc.Position
						count += 1
					end
				end
				if count > 0 then
					return sum / count
				end
			end
		end
	end
	if promptParent:IsA("BasePart") then
		return promptParent.Position + Vector3.new(0, 9.9, 0)
	end
	return Vector3.new(62, 1460.5, -42)
end

local function isPlotOwnedBy(plotModel: Instance, player: Player?): boolean
	if not player then
		return false
	end
	local ownerId = plotModel:GetAttribute("OwnerUserId")
	if ownerId ~= nil then
		return ownerId == player.UserId
	end
	local myIdx = player:GetAttribute("PlotIndex")
	return typeof(myIdx) == "number" and myIdx > 0 and plotModel.Name == ("Plot_" .. tostring(myIdx))
end

local function findPlotForPlayer(player: Player): Instance?
	local plots = Workspace:FindFirstChild("Plots")
	if not plots then
		return nil
	end
	local plotIdx = player:GetAttribute("PlotIndex")
	if typeof(plotIdx) == "number" and plotIdx > 0 then
		local direct = plots:FindFirstChild("Plot_" .. tostring(plotIdx))
		if direct then
			return direct
		end
	end
	for _, plotModel in ipairs(plots:GetChildren()) do
		if plotModel:GetAttribute("OwnerUserId") == player.UserId then
			return plotModel
		end
	end
	return nil
end

function TrainingController.Init(rootGui: ScreenGui)
	local stopBtn = UIStyle.GlossButton({
		Parent = rootGui,
		Text = "STOP",
		Size = UDim2.fromOffset(156, 46),
		Position = UDim2.fromScale(0.5, 0.86),
		AnchorPoint = Vector2.new(0.5, 1),
		TopColor = UIStyle.Colors.RedA,
		BottomColor = UIStyle.Colors.RedB,
		Corner = 12,
		Stroke = 3.5,
		ZIndex = 25,
	})
	stopBtn.Name = "StopTrainingBtn"
	stopBtn.Visible = false

	local function startTrainingSession(prompt: ProximityPrompt, stationModel: Instance?)
		if isTraining then
			return
		end
		local localPlayer = Players.LocalPlayer
		local char = if localPlayer then localPlayer.Character else nil
		if not char then
			return
		end
		local hrp = char:FindFirstChild("HumanoidRootPart") :: BasePart?
		local humanoid = char:FindFirstChildOfClass("Humanoid")
		if not hrp or not humanoid or humanoid.Health <= 0 then
			return
		end

		isTraining = true
		ClientState.SetHudVisible(false)
		TrainSetState:FireServer(true)
		local stopRequested = false

		local padPart = if prompt.Parent and prompt.Parent:IsA("BasePart") then prompt.Parent else nil
		local barPos = getStationBarPosition(stationModel, prompt.Parent :: Instance)

		local prevPromptEnabled = prompt.Enabled
		prompt:SetAttribute("SessionActive", true)
		prompt.Enabled = false

		local animateScript = char:FindFirstChild("Animate")
		local prevAnimateDisabled = if animateScript and animateScript:IsA("LocalScript") then animateScript.Disabled else false
		if animateScript and animateScript:IsA("LocalScript") then
			animateScript.Disabled = true
		end

		local animator = humanoid:FindFirstChildOfClass("Animator")
		if animator then
			for _, track in ipairs(animator:GetPlayingAnimationTracks()) do
				track:Stop(0)
			end
		end

		local prevAnchored = hrp.Anchored
		local prevAutoRotate = humanoid.AutoRotate
		local prevPlatformStand = humanoid.PlatformStand
		local prevWalkSpeed = humanoid.WalkSpeed

		hrp.Anchored = true
		hrp.AssemblyLinearVelocity = Vector3.zero
		hrp.AssemblyAngularVelocity = Vector3.zero
		humanoid.AutoRotate = false
		humanoid.PlatformStand = true
		humanoid.WalkSpeed = 0

		-- Face +Z toward the training camera
		local initialRootPos = barPos - Vector3.new(0, 3.2, 0)
		hrp.CFrame = CFrame.lookAt(initialRootPos, initialRootPos + Vector3.new(0, 0, 1))

		rigCache[char] = nil
		getCharRig(char)

		local cam = Workspace.CurrentCamera
		local prevCamType = if cam then cam.CameraType else Enum.CameraType.Custom
		local prevFov = if cam then cam.FieldOfView else 70
		if cam then
			cam.CameraType = Enum.CameraType.Scriptable
		end

		local fovPunchStart = -100
		local repInterval = math.max(GameConfig.TrainCooldown or 0.45, PullUpAnimMath.DEFAULT_REP_INTERVAL)
		local trainStart = os.clock()
		local lastRepIdx = -1
		local repInFlight = false

		stopBtn.Visible = true
		local stopClickConn = stopBtn.MouseButton1Click:Connect(function()
			stopRequested = true
		end)
		local inputConn = UserInputService.InputBegan:Connect(function(input, gameProcessed)
			if gameProcessed then
				return
			end
			if input.KeyCode == Enum.KeyCode.Space or input.KeyCode == Enum.KeyCode.Backspace or input.KeyCode == Enum.KeyCode.Escape then
				stopRequested = true
			end
		end)
		local diedConn = humanoid.Died:Connect(function()
			stopRequested = true
		end)

		local steppedConn = RunService.Stepped:Connect(function()
			applyCharacterPullUpPose(char, barPos, os.clock() - trainStart, repInterval, false, false)
		end)
		local renderConn = RunService.RenderStepped:Connect(function()
			applyCharacterPullUpPose(char, barPos, os.clock() - trainStart, repInterval, false, false)
			if cam then
				local camPos, focusPos = PullUpAnimMath.ComputeTrainingCamera(barPos)
				cam.CFrame = CFrame.lookAt(camPos, focusPos)
				cam.FieldOfView = 70 + EggHatchMath.ComputePunchFOV(os.clock() - fovPunchStart, 7, 0.06, 0.5)
			end
		end)
		local heartbeatConn = RunService.Heartbeat:Connect(function()
			applyCharacterPullUpPose(char, barPos, os.clock() - trainStart, repInterval, true, false)
		end)

		local function flashLevelUp()
			fovPunchStart = os.clock()
			local f = Instance.new("Frame")
			f.Size = UDim2.fromScale(1, 1)
			f.BackgroundColor3 = Color3.fromRGB(70, 185, 255)
			f.BackgroundTransparency = 0.75
			f.BorderSizePixel = 0
			f.ZIndex = 20
			f.Parent = rootGui
			local tw = TweenService:Create(f, TweenInfo.new(0.5, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				BackgroundTransparency = 1,
			})
			tw:Play()
			tw.Completed:Once(function()
				if f.Parent then
					f:Destroy()
				end
			end)
		end

		while not stopRequested do
			if not char.Parent or not hrp.Parent or humanoid.Health <= 0 then
				break
			end
			local elapsed = os.clock() - trainStart
			local repIdx = math.floor(elapsed / repInterval)
			if repIdx > lastRepIdx and not repInFlight then
				lastRepIdx = repIdx
				repInFlight = true
				task.spawn(function()
					local ok, res = pcall(function()
						return TrainRep:InvokeServer()
					end)
					repInFlight = false
					if not ok or not res or not res.ok then
						return
					end

					if res.leveledUp then
						flashLevelUp()
						ClientState.Notify(("LEVEL UP! Lv.%d (+%d Throw Power)"):format(res.newLevel, LevelConfig.PowerPerLevel), Color3.fromRGB(255, 225, 70))
					end
				end)
			end
			task.wait(0.05)
		end

		-- Restore character, camera, and Motor6Ds cleanly
		steppedConn:Disconnect()
		renderConn:Disconnect()
		heartbeatConn:Disconnect()
		stopClickConn:Disconnect()
		inputConn:Disconnect()
		diedConn:Disconnect()
		stopBtn.Visible = false

		resetCharMotors(char)
		rigCache[char] = nil

		if hrp.Parent then
			hrp.Anchored = prevAnchored
			hrp.AssemblyLinearVelocity = Vector3.zero
			if padPart and padPart.Parent then
				hrp.CFrame = CFrame.new(padPart.Position + Vector3.new(0, 4, 0))
			end
		end
		if humanoid.Parent then
			humanoid.AutoRotate = prevAutoRotate
			humanoid.PlatformStand = prevPlatformStand
			humanoid.WalkSpeed = prevWalkSpeed
		end
		if animateScript and animateScript:IsA("LocalScript") and animateScript.Parent then
			animateScript.Disabled = prevAnimateDisabled
		end
		if prompt.Parent then
			prompt:SetAttribute("SessionActive", nil)
			prompt.Enabled = prevPromptEnabled
		end
		if cam then
			cam.CameraType = prevCamType
			cam.FieldOfView = prevFov
		end

		TrainSetState:FireServer(false)
		ClientState.SetHudVisible(true)
		isTraining = false
	end

	task.spawn(function()
		local plotsFolder = Workspace:WaitForChild("Plots", 10)
		if not plotsFolder then
			return
		end
		local function bindPlotTrainPrompt(plotModel: Instance)
			local trainingArea = plotModel:FindFirstChild("TrainingArea")
			if not trainingArea then
				return
			end
			for _, desc in ipairs(trainingArea:GetDescendants()) do
				if desc:IsA("ProximityPrompt") and desc.Name == "TrainPrompt" then
					desc.Triggered:Connect(function()
						if not isPlotOwnedBy(plotModel, Players.LocalPlayer) then
							return
						end
						task.spawn(startTrainingSession, desc, trainingArea)
					end)
				end
			end
		end
		for _, plotModel in ipairs(plotsFolder:GetChildren()) do
			bindPlotTrainPrompt(plotModel)
		end
		plotsFolder.ChildAdded:Connect(bindPlotTrainPrompt)
	end)

	-- Animate other players who are training on their own plots
	local remoteTrainers: { [Player]: { startClock: number, char: Model? } } = {}
	local function stopRemoteTrainer(otherPlayer: Player)
		local entry = remoteTrainers[otherPlayer]
		if entry then
			if entry.char then
				if entry.char.Parent then
					resetCharMotors(entry.char)
				end
				rigCache[entry.char] = nil
			end
			remoteTrainers[otherPlayer] = nil
		end
	end

	local function watchPlayerTrainingAttr(p: Player)
		if p == Players.LocalPlayer then
			return
		end
		p:GetAttributeChangedSignal("IsTraining"):Connect(function()
			if p:GetAttribute("IsTraining") ~= true then
				stopRemoteTrainer(p)
			end
		end)
	end

	for _, p in ipairs(Players:GetPlayers()) do
		watchPlayerTrainingAttr(p)
	end
	Players.PlayerAdded:Connect(watchPlayerTrainingAttr)
	Players.PlayerRemoving:Connect(stopRemoteTrainer)

	RunService.RenderStepped:Connect(function()
		local repInterval = math.max(GameConfig.TrainCooldown or 0.45, PullUpAnimMath.DEFAULT_REP_INTERVAL)
		local localPlayer = Players.LocalPlayer
		local now = os.clock()
		for _, otherPlayer in ipairs(Players:GetPlayers()) do
			if otherPlayer ~= localPlayer then
				local active = otherPlayer:GetAttribute("IsTraining") == true
				local char = otherPlayer.Character
				if active and char and char.Parent then
					local plotModel = findPlotForPlayer(otherPlayer)
					if not plotModel then
						stopRemoteTrainer(otherPlayer)
						continue
					end
					local entry = remoteTrainers[otherPlayer]
					if not entry then
						entry = { startClock = now, char = char }
						remoteTrainers[otherPlayer] = entry
					elseif entry.char ~= char then
						if entry.char then
							if entry.char.Parent then
								resetCharMotors(entry.char)
							end
							rigCache[entry.char] = nil
						end
						entry.char = char
						entry.startClock = now
					end
					local trainingArea = plotModel:FindFirstChild("TrainingArea")
					local trainingSpot = if trainingArea then trainingArea:FindFirstChild("TrainingSpot") else nil
					local barPos = getStationBarPosition(trainingArea, trainingSpot or (char :: Instance))
					applyCharacterPullUpPose(char, barPos, now - entry.startClock, repInterval, false, true)
				else
					stopRemoteTrainer(otherPlayer)
				end
			end
		end
	end)
end

return TrainingController
