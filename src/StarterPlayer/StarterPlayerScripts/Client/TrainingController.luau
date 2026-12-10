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

local TrainingController = {}
local isTraining = false

local function getStationBarPosition(stationModel: Instance?, promptParent: Instance): Vector3
	if stationModel then
		local standModel = stationModel:FindFirstChild("StandModel")
		if standModel then
			local barFolder = standModel:FindFirstChild("Bar")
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
		local stopRequested = false

		local padPart = if prompt.Parent and prompt.Parent:IsA("BasePart") then prompt.Parent else nil
		local barPos = getStationBarPosition(stationModel, prompt.Parent :: Instance)

		local prevPromptEnabled = prompt.Enabled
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

		-- Collect Motor6Ds by Part1 name
		local motorsByPart: { [string]: Motor6D } = {}
		for _, desc in ipairs(char:GetDescendants()) do
			if desc:IsA("Motor6D") and desc.Part1 then
				motorsByPart[desc.Part1.Name] = desc
			end
		end

		local leftHand = char:FindFirstChild("LeftHand") :: BasePart?
		local rightHand = char:FindFirstChild("RightHand") :: BasePart?
		local isR15 = leftHand ~= nil and rightHand ~= nil and motorsByPart["LowerTorso"] ~= nil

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

		local function applyPullUpPose(elapsed: number)
			local timePos = PullUpAnimMath.SampleTimePosition(elapsed, repInterval, 1)
			if isR15 then
				for boneName, motor in pairs(motorsByPart) do
					if PullUpAnimMath.R15_TRACKS[boneName] then
						motor.Transform = PullUpAnimMath.SampleBoneCFrame(boneName, timePos)
					end
				end
			else
				-- R6 fallback mapped to the exact LowerTorso lift curve
				local ltPos = PullUpAnimMath.SampleBonePosition("LowerTorso", timePos)
				local phase = math.clamp((ltPos.Y - 0.55) / (1.625 - 0.55), 0, 1)
				local rootJoint = motorsByPart["Torso"]
				if rootJoint then
					rootJoint.Transform = CFrame.new(0, 0, ltPos.Y - 0.55)
				end
				local lShoulder = motorsByPart["Left Arm"]
				if lShoulder then
					lShoulder.Transform = CFrame.Angles(0, 0, -math.rad(165 - 65 * phase))
				end
				local rShoulder = motorsByPart["Right Arm"]
				if rShoulder then
					rShoulder.Transform = CFrame.Angles(0, 0, math.rad(165 - 65 * phase))
				end
			end
		end

		local function snapHandsToBar()
			if isR15 and leftHand and rightHand and leftHand.Parent and rightHand.Parent then
				local offset = PullUpAnimMath.ComputeHandLockOffset(barPos, leftHand.Position, rightHand.Position)
				if offset.Magnitude > 0.001 then
					hrp.CFrame = hrp.CFrame + offset
				end
			elseif not isR15 then
				local lArm = char:FindFirstChild("Left Arm") :: BasePart?
				local rArm = char:FindFirstChild("Right Arm") :: BasePart?
				if lArm and rArm then
					local midTop = (lArm.Position + rArm.Position) * 0.5 + Vector3.new(0, 0.9, 0)
					local offset = barPos - midTop
					if offset.Magnitude > 0.001 then
						hrp.CFrame = hrp.CFrame + offset
					end
				end
			end
		end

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
			applyPullUpPose(os.clock() - trainStart)
		end)
		local renderConn = RunService.RenderStepped:Connect(function()
			applyPullUpPose(os.clock() - trainStart)
			if cam then
				local camPos, focusPos = PullUpAnimMath.ComputeTrainingCamera(barPos)
				cam.CFrame = CFrame.lookAt(camPos, focusPos)
				cam.FieldOfView = 70 + EggHatchMath.ComputePunchFOV(os.clock() - fovPunchStart, 7, 0.06, 0.5)
			end
		end)
		local heartbeatConn = RunService.Heartbeat:Connect(function()
			snapHandsToBar()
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

		for _, motor in pairs(motorsByPart) do
			if motor.Parent then
				motor.Transform = CFrame.new()
			end
		end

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
			prompt.Enabled = prevPromptEnabled
		end
		if cam then
			cam.CameraType = prevCamType
			cam.FieldOfView = prevFov
		end

		ClientState.SetHudVisible(true)
		isTraining = false
	end

	task.spawn(function()
		local stationsFolder = Workspace:WaitForChild("TrainingStations", 10)
		if not stationsFolder then
			return
		end
		for _, station in ipairs(stationsFolder:GetChildren()) do
			for _, desc in ipairs(station:GetDescendants()) do
				if desc:IsA("ProximityPrompt") then
					desc.Triggered:Connect(function()
						task.spawn(startTrainingSession, desc, station)
					end)
				end
			end
		end
	end)
end

return TrainingController
