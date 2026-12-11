--!strict
-- Cartoon HUD & modal styling matching Throw Food For Animals (UITheme + Icons Pack).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Config = ReplicatedStorage:WaitForChild("Config")
local IconImages = require(Config:WaitForChild("IconImages"))

local UIStyle = {}

UIStyle.Font = Font.new("rbxasset://fonts/families/FredokaOne.json", Enum.FontWeight.Regular, Enum.FontStyle.Normal)

UIStyle.Colors = {
	StrokeDark = Color3.fromRGB(12, 14, 18),
	TileTop = Color3.fromRGB(54, 58, 68),
	TileBottom = Color3.fromRGB(22, 24, 30),
	PanelA = Color3.fromRGB(74, 74, 84),
	PanelB = Color3.fromRGB(52, 52, 60),
	CardA = Color3.fromRGB(62, 66, 78),
	CardB = Color3.fromRGB(44, 46, 56),
	HeaderA = Color3.fromRGB(248, 92, 232),
	HeaderB = Color3.fromRGB(200, 68, 222),
	GreenA = Color3.fromRGB(152, 246, 72),
	GreenB = Color3.fromRGB(98, 204, 34),
	RedA = Color3.fromRGB(250, 75, 75),
	RedB = Color3.fromRGB(195, 22, 22),
	BlueA = Color3.fromRGB(96, 205, 255),
	BlueB = Color3.fromRGB(28, 132, 235),
	YellowA = Color3.fromRGB(255, 220, 90),
	YellowB = Color3.fromRGB(240, 160, 20),
	GrayA = Color3.fromRGB(150, 150, 160),
	GrayB = Color3.fromRGB(100, 100, 110),
	MoneyText = Color3.fromRGB(120, 230, 90),
	PowerText = Color3.fromRGB(80, 200, 255),
	CyanText = Color3.fromRGB(96, 205, 255),
}

function UIStyle.Corner(inst: GuiObject, radius: number, scaleRadius: number?): UICorner
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(scaleRadius or 0, radius)
	c.Parent = inst
	return c
end

function UIStyle.Stroke(inst: GuiObject, thickness: number, color: Color3?, transparency: number?): UIStroke
	local s = Instance.new("UIStroke")
	s.Thickness = thickness
	s.Color = color or UIStyle.Colors.StrokeDark
	s.Transparency = transparency or 0
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Parent = inst
	return s
end

function UIStyle.Gradient(inst: GuiObject, topColor: Color3, bottomColor: Color3, rotation: number?): UIGradient
	local g = Instance.new("UIGradient")
	g.Color = ColorSequence.new(topColor, bottomColor)
	g.Rotation = rotation or 90
	g.Parent = inst
	return g
end

function UIStyle.Text(props: {
	Parent: Instance,
	Text: string,
	Size: UDim2,
	Position: UDim2?,
	AnchorPoint: Vector2?,
	Color: Color3?,
	StrokeThickness: number?,
	AlignX: Enum.TextXAlignment?,
	ZIndex: number?,
	Font: Font?,
}): TextLabel
	local lbl = Instance.new("TextLabel")
	lbl.Size = props.Size
	lbl.Position = props.Position or UDim2.fromScale(0, 0)
	lbl.AnchorPoint = props.AnchorPoint or Vector2.zero
	lbl.BackgroundTransparency = 1
	lbl.FontFace = props.Font or UIStyle.Font
	lbl.TextScaled = true
	lbl.TextColor3 = props.Color or Color3.new(1, 1, 1)
	lbl.TextXAlignment = props.AlignX or Enum.TextXAlignment.Center
	lbl.Text = props.Text
	lbl.ZIndex = props.ZIndex or 2
	lbl.Parent = props.Parent

	local st = Instance.new("UIStroke")
	st.Thickness = props.StrokeThickness or 3
	st.Color = UIStyle.Colors.StrokeDark
	st.Parent = lbl

	return lbl
end

function UIStyle.AddBounce(btn: GuiButton, hoverScale: number?, pressScale: number?, isEnabledFn: (() -> boolean)?)
	local sc = btn:FindFirstChildOfClass("UIScale")
	if not sc then
		sc = Instance.new("UIScale")
		sc.Parent = btn
	end
	local hScale = hoverScale or 1.08
	local pScale = pressScale or 0.92
	local tweenFast = TweenInfo.new(0.14, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
	local function canBounce(): boolean
		if btn:GetAttribute("BounceDisabled") == true then
			return false
		end
		if isEnabledFn and not isEnabledFn() then
			return false
		end
		return true
	end
	btn.MouseEnter:Connect(function()
		if not canBounce() then
			return
		end
		TweenService:Create(sc, tweenFast, { Scale = hScale }):Play()
	end)
	btn.MouseLeave:Connect(function()
		TweenService:Create(sc, tweenFast, { Scale = 1.0 }):Play()
	end)
	btn.MouseButton1Down:Connect(function()
		if not canBounce() then
			return
		end
		TweenService:Create(sc, TweenInfo.new(0.07, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Scale = pScale }):Play()
	end)
	btn.MouseButton1Up:Connect(function()
		TweenService:Create(sc, tweenFast, { Scale = if canBounce() then hScale else 1.0 }):Play()
	end)
end

-- Exact dark rounded side tile from Throw Food For Animals (Index / Shop / Animals / Eggs)
function UIStyle.SideTile(props: {
	Parent: Instance,
	Name: string,
	Label: string,
	IconImage: string,
	LayoutOrder: number?,
	LabelGradient: { Color3 }?,
	EnableShine: boolean?,
	OnClick: () -> (),
}): (TextButton, Frame)
	local btn = Instance.new("TextButton")
	btn.Name = props.Name
	btn.Text = ""
	btn.AutoButtonColor = false
	btn.Size = UDim2.fromOffset(82, 82)
	btn.BackgroundColor3 = Color3.new(1, 1, 1)
	btn.BackgroundTransparency = 0.12
	btn.BorderSizePixel = 0
	btn.LayoutOrder = props.LayoutOrder or 1
	btn.ZIndex = 5
	btn.Parent = props.Parent

	UIStyle.Corner(btn, 0, 0.2)
	UIStyle.Stroke(btn, 3.5, UIStyle.Colors.StrokeDark)
	UIStyle.Gradient(btn, UIStyle.Colors.TileTop, UIStyle.Colors.TileBottom, 90)

	local inner = Instance.new("Frame")
	inner.Name = "InnerBorder"
	inner.Size = UDim2.fromScale(0.86, 0.86)
	inner.Position = UDim2.fromScale(0.5, 0.5)
	inner.AnchorPoint = Vector2.new(0.5, 0.5)
	inner.BackgroundTransparency = 1
	inner.ZIndex = 6
	inner.Parent = btn
	UIStyle.Corner(inner, 0, 0.16)
	local innerStroke = UIStyle.Stroke(inner, 2, Color3.fromRGB(235, 240, 245), 0.5)

	local shine = Instance.new("Frame")
	shine.Name = "Shine"
	shine.Size = UDim2.fromScale(1, 1)
	shine.BackgroundColor3 = Color3.new(1, 1, 1)
	shine.BackgroundTransparency = 0
	shine.BorderSizePixel = 0
	shine.ZIndex = 6
	shine.Parent = btn
	UIStyle.Corner(shine, 0, 0.2)
	local shineGrad = Instance.new("UIGradient")
	shineGrad.Rotation = 25
	shineGrad.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.42, 1),
		NumberSequenceKeypoint.new(0.5, 0.74),
		NumberSequenceKeypoint.new(0.58, 1),
		NumberSequenceKeypoint.new(1, 1),
	})
	shineGrad.Offset = Vector2.new(-1, 0)
	shineGrad.Parent = shine

	local icon = Instance.new("ImageLabel")
	icon.Name = "Icon"
	icon.BackgroundTransparency = 1
	icon.Image = props.IconImage
	icon.ScaleType = Enum.ScaleType.Fit
	icon.Size = UDim2.fromScale(0.76, 0.76)
	icon.Position = UDim2.fromScale(0.5, 0.44)
	icon.AnchorPoint = Vector2.new(0.5, 0.5)
	icon.ZIndex = 7
	icon.Parent = btn

	local lbl = UIStyle.Text({
		Parent = btn,
		Text = props.Label,
		Size = UDim2.fromScale(1.12, 0.34),
		Position = UDim2.fromScale(0.5, 0.96),
		AnchorPoint = Vector2.new(0.5, 0.5),
		StrokeThickness = 3,
		ZIndex = 8,
	})
	lbl.Name = "Label"
	if props.LabelGradient and #props.LabelGradient >= 2 then
		lbl.TextColor3 = Color3.new(1, 1, 1)
		UIStyle.Gradient(lbl, props.LabelGradient[1], props.LabelGradient[2], 90)
	end

	UIStyle.AddBounce(btn, 1.1, 0.92)

	btn.MouseEnter:Connect(function()
		TweenService:Create(icon, TweenInfo.new(0.2, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
			Rotation = -8,
			Size = UDim2.fromScale(0.84, 0.84),
		}):Play()
		TweenService:Create(innerStroke, TweenInfo.new(0.15), {
			Transparency = 0.15,
		}):Play()
	end)
	btn.MouseLeave:Connect(function()
		TweenService:Create(icon, TweenInfo.new(0.25, Enum.EasingStyle.Quad), {
			Rotation = 0,
			Size = UDim2.fromScale(0.76, 0.76),
		}):Play()
		TweenService:Create(innerStroke, TweenInfo.new(0.2), {
			Transparency = 0.5,
		}):Play()
	end)
	btn.Activated:Connect(function()
		icon.Position = UDim2.fromScale(0.5, 0.36)
		TweenService:Create(icon, TweenInfo.new(0.45, Enum.EasingStyle.Bounce, Enum.EasingDirection.Out), {
			Position = UDim2.fromScale(0.5, 0.44),
		}):Play()
		props.OnClick()
	end)

	if props.EnableShine then
		task.spawn(function()
			while btn.Parent do
				shineGrad.Offset = Vector2.new(-1, 0)
				TweenService:Create(shineGrad, TweenInfo.new(0.8, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut), {
					Offset = Vector2.new(1, 0),
				}):Play()
				task.wait(3.5)
			end
		end)
	end

	-- Optional pill badge container in top-right (e.g. "FREE" / "x3")
	local badge = Instance.new("Frame")
	badge.Name = "Badge"
	badge.Size = UDim2.fromOffset(44, 20)
	badge.Position = UDim2.fromScale(0.88, 0.04)
	badge.AnchorPoint = Vector2.new(0.5, 0.3)
	badge.Rotation = -8
	badge.BackgroundColor3 = Color3.new(1, 1, 1)
	badge.Visible = false
	badge.ZIndex = 10
	badge.Parent = btn
	UIStyle.Corner(badge, 8)
	UIStyle.Stroke(badge, 2.5, UIStyle.Colors.StrokeDark)
	UIStyle.Gradient(badge, UIStyle.Colors.GreenA, UIStyle.Colors.GreenB, 90)
	local badgeLbl = UIStyle.Text({
		Parent = badge,
		Text = "NEW",
		Size = UDim2.fromScale(0.88, 0.85),
		Position = UDim2.fromScale(0.5, 0.5),
		AnchorPoint = Vector2.new(0.5, 0.5),
		StrokeThickness = 2,
		ZIndex = 11,
	})
	badgeLbl.Name = "BadgeText"

	return btn, badge
end

function UIStyle.GlossButton(props: {
	Parent: Instance,
	Text: string,
	Size: UDim2,
	Position: UDim2?,
	AnchorPoint: Vector2?,
	TopColor: Color3,
	BottomColor: Color3,
	Corner: number?,
	Stroke: number?,
	TextStroke: number?,
	ZIndex: number?,
	PadX: number?,
	PadY: number?,
}): TextButton
	local btn = Instance.new("TextButton")
	btn.Size = props.Size
	btn.Position = props.Position or UDim2.fromScale(0, 0)
	btn.AnchorPoint = props.AnchorPoint or Vector2.zero
	btn.BackgroundColor3 = Color3.new(1, 1, 1)
	btn.AutoButtonColor = false
	btn.FontFace = UIStyle.Font
	btn.TextScaled = true
	btn.TextColor3 = Color3.new(1, 1, 1)
	btn.Text = props.Text
	btn.ZIndex = props.ZIndex or 3
	btn.Parent = props.Parent

	UIStyle.Corner(btn, props.Corner or 10)
	UIStyle.Stroke(btn, props.Stroke or 3)
	UIStyle.Gradient(btn, props.TopColor, props.BottomColor, 90)

	local ts = Instance.new("UIStroke")
	ts.Thickness = props.TextStroke or 2.5
	ts.Color = UIStyle.Colors.StrokeDark
	ts.Parent = btn

	if (props.PadX and props.PadX > 0) or (props.PadY and props.PadY > 0) then
		local padX = props.PadX or 0
		local padY = props.PadY or 0
		local pad = Instance.new("UIPadding")
		pad.PaddingLeft = UDim.new(0, padX)
		pad.PaddingRight = UDim.new(0, padX)
		pad.PaddingTop = UDim.new(0, padY)
		pad.PaddingBottom = UDim.new(0, padY)
		pad.Parent = btn
	end

	UIStyle.AddBounce(btn)
	return btn
end

function UIStyle.ModalPanel(
	rootGui: ScreenGui,
	name: string,
	width: number,
	height: number,
	titleText: string,
	headerColors: { Color3 }?
): (Frame, Frame, TextButton)
	local panel = Instance.new("Frame")
	panel.Name = name
	panel.Size = UDim2.fromOffset(width, height)
	panel.Position = UDim2.fromScale(0.5, 0.5)
	panel.AnchorPoint = Vector2.new(0.5, 0.5)
	panel.BackgroundColor3 = Color3.new(1, 1, 1)
	panel.Visible = false
	panel.ZIndex = 40
	panel.Parent = rootGui
	UIStyle.Corner(panel, 18)
	UIStyle.Stroke(panel, 4.5)
	UIStyle.Gradient(panel, UIStyle.Colors.PanelA, UIStyle.Colors.PanelB, 90)

	local header = Instance.new("Frame")
	header.Name = "Header"
	header.Size = UDim2.new(1, -16, 0, 48)
	header.Position = UDim2.fromOffset(8, 8)
	header.BackgroundColor3 = Color3.new(1, 1, 1)
	header.ZIndex = 41
	header.Parent = panel
	UIStyle.Corner(header, 12)
	UIStyle.Stroke(header, 3)
	local topHeaderCol = if headerColors and headerColors[1] then headerColors[1] else UIStyle.Colors.HeaderA
	local botHeaderCol = if headerColors and headerColors[2] then headerColors[2] else UIStyle.Colors.HeaderB
	UIStyle.Gradient(header, topHeaderCol, botHeaderCol, 90)

	UIStyle.Text({
		Parent = header,
		Text = titleText,
		Size = UDim2.new(0.7, 0, 0.82, 0),
		Position = UDim2.fromOffset(14, 4),
		AlignX = Enum.TextXAlignment.Left,
		StrokeThickness = 3.5,
		ZIndex = 42,
	})

	local closeBtn = UIStyle.GlossButton({
		Parent = header,
		Text = "",
		Size = UDim2.fromOffset(38, 36),
		Position = UDim2.new(1, -6, 0.5, 0),
		AnchorPoint = Vector2.new(1, 0.5),
		TopColor = UIStyle.Colors.RedA,
		BottomColor = UIStyle.Colors.RedB,
		Corner = 9,
		Stroke = 3,
		ZIndex = 43,
	})
	local closeIcon = Instance.new("ImageLabel")
	closeIcon.Size = UDim2.fromScale(0.62, 0.62)
	closeIcon.Position = UDim2.fromScale(0.5, 0.5)
	closeIcon.AnchorPoint = Vector2.new(0.5, 0.5)
	closeIcon.BackgroundTransparency = 1
	closeIcon.Image = IconImages.Close
	closeIcon.ScaleType = Enum.ScaleType.Fit
	closeIcon.ZIndex = 44
	closeIcon.Parent = closeBtn

	closeBtn.MouseButton1Click:Connect(function()
		panel.Visible = false
	end)

	panel:GetPropertyChangedSignal("Visible"):Connect(function()
		if panel.Visible then
			for _, child in ipairs(rootGui:GetChildren()) do
				if child ~= panel and child:IsA("Frame") and string.sub(child.Name, -5) == "Modal" then
					child.Visible = false
				end
			end
		end
	end)

	return panel, header, closeBtn
end

-- Helper to render a ReplicatedStorage Model cleanly inside a ViewportFrame
function UIStyle.ShowModelInViewport(vp: ViewportFrame, template: Instance?, yawDeg: number?)
	for _, ch in ipairs(vp:GetChildren()) do
		ch:Destroy()
	end
	if not (template and template:IsA("Model")) then
		return
	end
	local worldModel = Instance.new("WorldModel")
	worldModel.Parent = vp

	local clone = template:Clone()
	for _, desc in ipairs(clone:GetDescendants()) do
		if desc:IsA("BasePart") then
			desc.Anchored = true
			desc.CanCollide = false
		elseif desc:IsA("AnimationController") or desc:IsA("Trail") or desc:IsA("ParticleEmitter") then
			desc:Destroy()
		end
	end
	clone:PivotTo(CFrame.Angles(0, math.rad(yawDeg or 25), 0))
	clone.Parent = worldModel

	local boxCf, boxSize = clone:GetBoundingBox()
	local radius = math.max(0.5, boxSize.Magnitude * 0.5)
	local cam = Instance.new("Camera")
	cam.FieldOfView = 38
	local dist = radius / math.tan(math.rad(19)) * 1.15
	cam.CFrame = CFrame.lookAt(boxCf.Position + Vector3.new(dist * 0.35, dist * 0.25, dist), boxCf.Position)
	cam.Parent = vp
	vp.CurrentCamera = cam
end

-- Connects a stall's ProximityPrompt, ZonePad auto-open/close, and ActivationCircle pulse to a modal panel.
function UIStyle.BindStallZone(
	stallModel: Instance,
	panel: Frame,
	onOpened: () -> (),
	canAutoOpen: (() -> boolean)?
)
	local insideZone = false
	local openedByZone = false
	local dismissedUntilExit = false

	local prompt = stallModel:FindFirstChildWhichIsA("ProximityPrompt", true)
	if prompt then
		prompt.Triggered:Connect(function()
			dismissedUntilExit = false
			openedByZone = insideZone
			panel.Visible = true
			onOpened()
		end)
	end

	panel:GetPropertyChangedSignal("Visible"):Connect(function()
		if not panel.Visible then
			if insideZone then
				dismissedUntilExit = true
			end
			openedByZone = false
		end
	end)

	local circle = stallModel:FindFirstChild("ActivationCircle", true)
	if circle and circle:IsA("BasePart") then
		task.spawn(function()
			local tweenInfo = TweenInfo.new(1.2, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut)
			while circle.Parent do
				TweenService:Create(circle, tweenInfo, { Transparency = 0.55 }):Play()
				task.wait(1.2)
				if not circle.Parent then
					break
				end
				TweenService:Create(circle, tweenInfo, { Transparency = 0.85 }):Play()
				task.wait(1.2)
			end
		end)
	end

	local zonePad = stallModel:FindFirstChild("ZonePad", true)
	if zonePad and zonePad:IsA("BasePart") then
		RunService.Heartbeat:Connect(function()
			local lp = Players.LocalPlayer
			local char = if lp then lp.Character else nil
			local hrp = if char then char:FindFirstChild("HumanoidRootPart") else nil
			if not (hrp and hrp:IsA("BasePart")) then
				if insideZone and panel.Visible and openedByZone then
					panel.Visible = false
				end
				insideZone = false
				openedByZone = false
				dismissedUntilExit = false
				return
			end

			local localPos = zonePad.CFrame:PointToObjectSpace(hrp.Position)
			local half = zonePad.Size * 0.5
			local radius = math.min(half.Y, half.Z)
			local horizDist = Vector2.new(localPos.Y, localPos.Z).Magnitude
			local inHeight = math.abs(localPos.X) <= (half.X + 2.0)

			if not insideZone then
				if inHeight and horizDist <= (radius + 0.25) then
					insideZone = true
					if not dismissedUntilExit and not panel.Visible and (not canAutoOpen or canAutoOpen()) then
						openedByZone = true
						panel.Visible = true
						onOpened()
					end
				end
			else
				if not inHeight or horizDist > (radius + 2.0) then
					insideZone = false
					dismissedUntilExit = false
					if panel.Visible and openedByZone then
						panel.Visible = false
					end
					openedByZone = false
				end
			end
		end)
	end
end

function UIStyle.AttachResponsiveScale(
	gui: ScreenGui,
	designWidth: number?,
	designHeight: number?,
	minScale: number?,
	maxScale: number?
): UIScale
	local existing = gui:FindFirstChild("ResponsiveUIScale")
	if existing and existing:IsA("UIScale") then
		return existing
	end
	local uiScale = Instance.new("UIScale")
	uiScale.Name = "ResponsiveUIScale"
	uiScale.Parent = gui

	local dw = designWidth or 1150
	local dh = designHeight or 680
	local lo = minScale or 0.56
	local hi = maxScale or 1.1
	local vpConn: RBXScriptConnection? = nil

	local function updateScale()
		local cam = Workspace.CurrentCamera
		if not cam then
			return
		end
		local vp = cam.ViewportSize
		if vp.X <= 0 or vp.Y <= 0 then
			return
		end
		local raw = math.min(vp.X / dw, vp.Y / dh)
		uiScale.Scale = math.clamp(raw, lo, hi)
	end

	local function bindCamera()
		if vpConn then
			vpConn:Disconnect()
			vpConn = nil
		end
		local cam = Workspace.CurrentCamera
		if cam then
			vpConn = cam:GetPropertyChangedSignal("ViewportSize"):Connect(updateScale)
			updateScale()
		end
	end

	Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(bindCamera)
	bindCamera()
	return uiScale
end

return UIStyle
