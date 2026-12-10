--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Config = ReplicatedStorage:WaitForChild("Config")
local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local EggsConfig = require(Config:WaitForChild("EggsConfig"))
local RarityConfig = require(Config:WaitForChild("RarityConfig"))
local NumberFormat = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("NumberFormat"))
local ClientState = require(script.Parent:WaitForChild("ClientState"))

local RollStart = Remotes:WaitForChild("Roll_Start") :: RemoteFunction
local RollFinish = Remotes:WaitForChild("Roll_Finish") :: RemoteFunction

local RollController = {}
local isRolling = false

local function attachTrail(targetPart: BasePart, accentColor: Color3)
	local a0 = Instance.new("Attachment")
	a0.Position = Vector3.new(0, 1.5, 0)
	a0.Parent = targetPart
	local a1 = Instance.new("Attachment")
	a1.Position = Vector3.new(0, -1.5, 0)
	a1.Parent = targetPart

	local trail = Instance.new("Trail")
	trail.Attachment0 = a0
	trail.Attachment1 = a1
	trail.Lifetime = 0.55
	trail.Color = ColorSequence.new(accentColor)
	trail.Parent = targetPart
end

local function spawnEggVisual(eggId: string): Instance
	local eggCfg = EggsConfig.Get(eggId)
	local accent = if eggCfg then eggCfg.AccentColor else Color3.new(1, 1, 1)
	local eggsFolder = ReplicatedStorage:FindFirstChild("Eggs")
	local modelName = if eggCfg and eggCfg.ModelName then eggCfg.ModelName else eggId
	local template = if eggsFolder then eggsFolder:FindFirstChild(modelName) else nil
	if template and template:IsA("Model") then
		local model = template:Clone()
		model.Name = "RollingEgg"
		for _, desc in ipairs(model:GetDescendants()) do
			if desc:IsA("BasePart") then
				desc.Anchored = true
				desc.CanCollide = false
				desc.CanQuery = false
				desc.CanTouch = false
			end
		end
		local anchor = model.PrimaryPart or model:FindFirstChildWhichIsA("BasePart", true)
		if anchor then
			attachTrail(anchor, accent)
		end
		model.Parent = Workspace
		return model
	end

	local part = Instance.new("Part")
	part.Name = "RollingEgg"
	part.Size = Vector3.new(4.2, 5.2, 4.2)
	part.Shape = Enum.PartType.Ball
	part.Anchored = true
	part.CanCollide = false
	part.Material = Enum.Material.SmoothPlastic
	part.Color = if eggCfg then eggCfg.Color else Color3.fromRGB(245, 240, 225)
	part.Parent = Workspace
	attachTrail(part, accent)
	return part
end

local function setVisualCFrame(inst: Instance, cf: CFrame)
	if inst:IsA("Model") then
		inst:PivotTo(cf)
	elseif inst:IsA("BasePart") then
		inst.CFrame = cf
	end
end

local function spawnHatchAnimal(pet: any, landingPos: Vector3, rarityColor: Color3): Model?
	local animalsFolder = ReplicatedStorage:FindFirstChild("Animals")
	local modelName = pet and pet.modelName
	local tpl = if animalsFolder and typeof(modelName) == "string" then animalsFolder:FindFirstChild(modelName) else nil
	if not (tpl and tpl:IsA("Model")) then
		return nil
	end
	local model = tpl:Clone()
	model.Name = "HatchRevealPet"
	for _, desc in ipairs(model:GetDescendants()) do
		if desc:IsA("BasePart") then
			desc.Anchored = true
			desc.CanCollide = false
		elseif desc:IsA("AnimationController") then
			desc:Destroy()
		end
	end
	local _, sz = model:GetBoundingBox()
	local maxDim = math.max(sz.X, sz.Y, sz.Z)
	if maxDim > 0.05 then
		model:ScaleTo(model:GetScale() * (5.2 / maxDim))
	end
	local hl = Instance.new("Highlight")
	hl.FillColor = rarityColor
	hl.FillTransparency = 0.72
	hl.OutlineColor = rarityColor
	hl.OutlineTransparency = 0.05
	hl.Parent = model
	model:PivotTo(CFrame.new(landingPos + Vector3.new(0, 2.8, 0)))
	model.Parent = Workspace
	return model
end

function RollController.Init(rootGui: ScreenGui)
	-- Launch Meter Overlay
	local meterFrame = Instance.new("Frame")
	meterFrame.Size = UDim2.fromOffset(320, 74)
	meterFrame.Position = UDim2.new(0.5, -160, 0.78, 0)
	meterFrame.BackgroundColor3 = Color3.fromRGB(20, 24, 34)
	meterFrame.Visible = false
	meterFrame.Parent = rootGui
	local mc = Instance.new("UICorner")
	mc.CornerRadius = UDim.new(0, 12)
	mc.Parent = meterFrame

	local barBg = Instance.new("Frame")
	barBg.Size = UDim2.fromScale(0.9, 0.35)
	barBg.Position = UDim2.fromScale(0.05, 0.14)
	barBg.BackgroundColor3 = Color3.fromRGB(50, 56, 70)
	barBg.Parent = meterFrame

	local barFill = Instance.new("Frame")
	barFill.Size = UDim2.fromScale(0.5, 1)
	barFill.BackgroundColor3 = Color3.fromRGB(90, 245, 120)
	barFill.Parent = barBg

	local rollBtn = Instance.new("TextButton")
	rollBtn.Size = UDim2.fromScale(0.60, 0.38)
	rollBtn.Position = UDim2.fromScale(0.05, 0.54)
	rollBtn.BackgroundColor3 = Color3.fromRGB(255, 155, 45)
	rollBtn.Font = Enum.Font.GothamBlack
	rollBtn.TextColor3 = Color3.new(1, 1, 1)
	rollBtn.TextScaled = true
	rollBtn.Text = "RELEASE EGG!"
	rollBtn.Parent = meterFrame

	local cancelBtn = Instance.new("TextButton")
	cancelBtn.Size = UDim2.fromScale(0.26, 0.38)
	cancelBtn.Position = UDim2.fromScale(0.69, 0.54)
	cancelBtn.BackgroundColor3 = Color3.fromRGB(165, 65, 65)
	cancelBtn.Font = Enum.Font.GothamBlack
	cancelBtn.TextColor3 = Color3.new(1, 1, 1)
	cancelBtn.TextScaled = true
	cancelBtn.Text = "Cancel"
	cancelBtn.Parent = meterFrame

	local skipBtn = Instance.new("TextButton")
	skipBtn.Size = UDim2.fromOffset(140, 42)
	skipBtn.Position = UDim2.new(0.5, -70, 0.84, 0)
	skipBtn.BackgroundColor3 = Color3.fromRGB(60, 70, 90)
	skipBtn.Font = Enum.Font.GothamBlack
	skipBtn.TextColor3 = Color3.new(1, 1, 1)
	skipBtn.TextScaled = true
	skipBtn.Text = "Skip"
	skipBtn.Visible = false
	skipBtn.Parent = rootGui
	local sc = Instance.new("UICorner")
	sc.CornerRadius = UDim.new(0, 10)
	sc.Parent = skipBtn

	-- Hatch Reveal Banner
	local hatchCard = Instance.new("Frame")
	hatchCard.Size = UDim2.fromOffset(360, 150)
	hatchCard.Position = UDim2.new(0.5, -180, 0.25, 0)
	hatchCard.BackgroundColor3 = Color3.fromRGB(18, 22, 32)
	hatchCard.Visible = false
	hatchCard.Parent = rootGui
	local hc = Instance.new("UICorner")
	hc.CornerRadius = UDim.new(0, 16)
	hc.Parent = hatchCard

	local hatchTitle = Instance.new("TextLabel")
	hatchTitle.Size = UDim2.fromScale(0.92, 0.32)
	hatchTitle.Position = UDim2.fromScale(0.04, 0.08)
	hatchTitle.BackgroundTransparency = 1
	hatchTitle.Font = Enum.Font.GothamBlack
	hatchTitle.TextScaled = true
	hatchTitle.Parent = hatchCard

	local hatchBody = Instance.new("TextLabel")
	hatchBody.Size = UDim2.fromScale(0.92, 0.48)
	hatchBody.Position = UDim2.fromScale(0.04, 0.44)
	hatchBody.BackgroundTransparency = 1
	hatchBody.Font = Enum.Font.GothamBold
	hatchBody.TextColor3 = Color3.new(1, 1, 1)
	hatchBody.TextScaled = true
	hatchBody.Parent = hatchCard

	local meterVal = 0.5
	local meterActive = false
	local skipRequested = false
	RunService.RenderStepped:Connect(function()
		if meterActive then
			meterVal = 0.5 + 0.5 * math.sin(os.clock() * 4.2)
			barFill.Size = UDim2.fromScale(meterVal, 1)
		end
	end)

	cancelBtn.MouseButton1Click:Connect(function()
		meterActive = false
		meterFrame.Visible = false
	end)

	skipBtn.MouseButton1Click:Connect(function()
		skipRequested = true
	end)

	local function executeRoll()
		if isRolling then return end
		meterActive = false
		meterFrame.Visible = false
		isRolling = true
		skipRequested = false

		local eggVisual: Instance? = nil
		local hatchPetVisual: Model? = nil
		local cam = Workspace.CurrentCamera
		local prevCamType = if cam then cam.CameraType else Enum.CameraType.Custom

		local ok, err = pcall(function()
			local res = RollStart:InvokeServer(ClientState.SelectedEggId, meterVal)
			if not res or not res.ok then
				ClientState.Notify((res and res.error) or "Could not start roll", Color3.fromRGB(255, 95, 95))
				return
			end

			local musicFolder = ReplicatedStorage:FindFirstChild("Music")
			local throwSfx = if musicFolder then musicFolder:FindFirstChild("ThrowSequence") else nil
			if throwSfx and throwSfx:IsA("Sound") then
				throwSfx.Volume = 0.45
				throwSfx:Play()
			end

			eggVisual = spawnEggVisual(res.eggId)
			if cam then
				cam.CameraType = Enum.CameraType.Scriptable
			end

			skipBtn.Visible = true
			local traj = res.trajectory
			local duration = math.max(0.05, res.duration or 1)
			local startTime = os.clock()
			while not skipRequested do
				local elapsed = os.clock() - startTime
				local alpha = math.clamp(elapsed / duration, 0, 1)
				local exactIdx = 1 + alpha * (#traj - 1)
				local i0 = math.floor(exactIdx)
				local i1 = math.min(#traj, i0 + 1)
				local frac = exactIdx - i0
				local p0 = traj[i0]
				local p1 = traj[i1]
				local pos = p0.pos:Lerp(p1.pos, frac)
				local rot = p0.rotX + (p1.rotX - p0.rotX) * frac
				if eggVisual then
					setVisualCFrame(eggVisual, CFrame.new(pos) * CFrame.Angles(-rot, 0, 0))
				end
				if cam then
					local camPos = pos + Vector3.new(14, 10, 20)
					cam.CFrame = CFrame.lookAt(camPos, pos + Vector3.new(0, 0, -12))
				end
				if alpha >= 1 then
					break
				end
				RunService.RenderStepped:Wait()
			end
			skipBtn.Visible = false

			local finalPos = Vector3.new(0, 1450, -65)
			if #traj > 0 then
				local finalPt = traj[#traj]
				finalPos = finalPt.pos
				if eggVisual then
					setVisualCFrame(eggVisual, CFrame.new(finalPt.pos) * CFrame.Angles(-finalPt.rotX, 0, 0))
				end
				if cam then
					local camPos = finalPt.pos + Vector3.new(14, 10, 20)
					cam.CFrame = CFrame.lookAt(camPos, finalPt.pos + Vector3.new(0, 0, -12))
				end
			end

			local finishRes = RollFinish:InvokeServer(res.rollId)
			if not finishRes or not finishRes.ok then
				ClientState.Notify((finishRes and finishRes.error) or "Could not finish roll", Color3.fromRGB(255, 95, 95))
				return
			end

			if eggVisual then
				eggVisual:Destroy()
				eggVisual = nil
			end

			local rar = RarityConfig.Get(res.pet.rarity)
			hatchPetVisual = spawnHatchAnimal(res.pet, finalPos, rar.Color)
			hatchTitle.Text = ("%s (%s)"):format(res.pet.name, res.pet.rarity)
			hatchTitle.TextColor3 = rar.Color
			local mutText = if res.pet.mutation ~= "None" then ("[%s] "):format(res.pet.mutation) else ""
			hatchBody.Text = ("%sZone: %s\nIncome: $%s/s"):format(mutText, res.zoneName, NumberFormat.Format(res.pet.finalIncome))
			hatchCard.Visible = true

			local revealStart = os.clock()
			while os.clock() - revealStart < 2.4 do
				local t = os.clock() - revealStart
				if hatchPetVisual then
					hatchPetVisual:PivotTo(CFrame.new(finalPos + Vector3.new(0, 3.0 + 0.35 * math.sin(t * 4), 0)) * CFrame.Angles(0, t * 2.2, 0))
				end
				RunService.RenderStepped:Wait()
			end
		end)

		if not ok then
			warn("[RollController] Roll error: " .. tostring(err))
			ClientState.Notify("Roll failed", Color3.fromRGB(255, 95, 95))
		end

		skipBtn.Visible = false
		hatchCard.Visible = false
		if eggVisual then
			eggVisual:Destroy()
		end
		if hatchPetVisual then
			hatchPetVisual:Destroy()
		end
		if cam then
			cam.CameraType = prevCamType
		end
		isRolling = false
	end

	rollBtn.MouseButton1Click:Connect(executeRoll)

	task.spawn(function()
		local ramp = Workspace:WaitForChild("LaunchRamp", 10)
		if ramp then
			local prompt = ramp:FindFirstChildWhichIsA("ProximityPrompt", true)
			if prompt then
				prompt.Triggered:Connect(function()
					if isRolling then return end
					local inv = ClientState.Data.EggInventory or {}
					if (inv[ClientState.SelectedEggId] or 0) <= 0 then
						ClientState.Notify("No eggs left! Buy one at the Shop.", Color3.fromRGB(255, 185, 75))
						return
					end
					meterActive = true
					meterFrame.Visible = true
				end)
			end
		end
	end)
end

return RollController
