--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Config = ReplicatedStorage:WaitForChild("Config")
local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local AreasConfig = require(Config:WaitForChild("AreasConfig"))
local EggsConfig = require(Config:WaitForChild("EggsConfig"))
local IconImages = require(Config:WaitForChild("IconImages"))
local PetsConfig = require(Config:WaitForChild("PetsConfig"))
local RarityConfig = require(Config:WaitForChild("RarityConfig"))
local TrailsConfig = require(Config:WaitForChild("TrailsConfig"))
local ClientState = require(script.Parent:WaitForChild("ClientState"))
local UIStyle = require(script.Parent:WaitForChild("UIStyle"))

local IndexEquipTrailRF = Remotes:WaitForChild("Index_EquipTrail") :: RemoteFunction

local IndexController = {}

local function buildEggLookup(): { [string]: string }
	local byArea: { [string]: string } = {}
	for _, egg in ipairs(EggsConfig.List) do
		if typeof(egg.AreaKey) == "string" and typeof(egg.ModelName) == "string" and not byArea[egg.AreaKey] then
			byArea[egg.AreaKey] = egg.ModelName
		end
	end
	return byArea
end

local function collectDiscoveredPets(): { [string]: boolean }
	local discovered: { [string]: boolean } = {}
	for k, v in pairs(ClientState.DiscoveredPets or {}) do
		if v then
			discovered[k] = true
		end
	end
	for _, pet in pairs(ClientState.Data.PetInventory or {}) do
		if typeof(pet) == "table" and typeof(pet.petId) == "string" then
			discovered[pet.petId] = true
		end
	end
	return discovered
end

local function darkenColor(c: Color3, factor: number): Color3
	return Color3.new(c.R * factor, c.G * factor, c.B * factor)
end

function IndexController.Create(rootGui: ScreenGui): { Panel: Frame, Render: () -> () }
	local panel, header = UIStyle.ModalPanel(
		rootGui,
		"PetIndexModal",
		760,
		460,
		"Animal Index",
		{ Color3.fromRGB(56, 152, 255), Color3.fromRGB(24, 104, 232) }
	)
	header.ClipsDescendants = true
	UIStyle.AddStuds(header, {
		Corner = 12,
		Transparency = 0.6,
		ZIndex = 41,
	})
	UIStyle.AddStripes(header, {
		Corner = 12,
		Rotation = 20,
		Transparency = 0.88,
		ZIndex = 41,
	})
	UIStyle.AddShine(header, {
		Corner = 12,
		Rotation = 25,
		ZIndex = 41,
		Interval = 4.0,
	})
	local eggByArea = buildEggLookup()

	local selectedAreaKey: string = AreasConfig.List[1].Key
	local firstAreaPets = PetsConfig.ByArea[selectedAreaKey] or {}
	local selectedPetId: string? = if firstAreaPets[1] then firstAreaPets[1].Id else nil

	-- Left/Center Scrolling Area List
	local areaScroll = Instance.new("ScrollingFrame")
	areaScroll.Name = "AreaScroll"
	areaScroll.Size = UDim2.new(0.68, -10, 1, -114)
	areaScroll.Position = UDim2.fromOffset(14, 62)
	areaScroll.BackgroundColor3 = Color3.fromRGB(18, 22, 32)
	areaScroll.BorderSizePixel = 0
	areaScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	areaScroll.CanvasSize = UDim2.new(0, 0, 0, 0)
	areaScroll.ScrollBarThickness = 6
	areaScroll.ZIndex = 41
	areaScroll.Parent = panel
	UIStyle.Corner(areaScroll, 12)
	UIStyle.Stroke(areaScroll, 2.5, UIStyle.Colors.StrokeDark)

	local areaPad = Instance.new("UIPadding")
	areaPad.PaddingTop = UDim.new(0, 8)
	areaPad.PaddingBottom = UDim.new(0, 8)
	areaPad.PaddingLeft = UDim.new(0, 8)
	areaPad.PaddingRight = UDim.new(0, 10)
	areaPad.Parent = areaScroll

	local areaListLayout = Instance.new("UIListLayout")
	areaListLayout.Padding = UDim.new(0, 10)
	areaListLayout.SortOrder = Enum.SortOrder.LayoutOrder
	areaListLayout.Parent = areaScroll

	-- Bottom Total Bar (Bigger Book icon + Dynamic Green Unlocked: X/Y)
	local bottomBar = Instance.new("Frame")
	bottomBar.Name = "TotalUnlockedBar"
	bottomBar.Size = UDim2.new(0.68, -16, 0, 34)
	bottomBar.Position = UDim2.new(0, 20, 1, -42)
	bottomBar.BackgroundColor3 = Color3.fromRGB(24, 28, 40)
	bottomBar.ClipsDescendants = true
	bottomBar.ZIndex = 41
	bottomBar.Parent = panel
	UIStyle.Corner(bottomBar, 10)
	UIStyle.Stroke(bottomBar, 2.5, UIStyle.Colors.StrokeDark)

	local totalProgFill = Instance.new("Frame")
	totalProgFill.Name = "Fill"
	totalProgFill.Size = UDim2.fromScale(0, 1)
	totalProgFill.BackgroundColor3 = Color3.new(1, 1, 1)
	totalProgFill.BorderSizePixel = 0
	totalProgFill.Visible = false
	totalProgFill.ZIndex = 42
	totalProgFill.Parent = bottomBar
	UIStyle.Corner(totalProgFill, 10)
	UIStyle.Gradient(totalProgFill, UIStyle.Colors.GreenA, UIStyle.Colors.GreenB, 90)
	UIStyle.AddShine(totalProgFill, {
		Corner = 10,
		Rotation = 25,
		ZIndex = 43,
		Interval = 3.5,
	})

	local bookIcon = Instance.new("ImageLabel")
	bookIcon.Name = "BookIcon"
	bookIcon.Size = UDim2.fromOffset(54, 54)
	bookIcon.Position = UDim2.new(0, 22, 1, -26)
	bookIcon.AnchorPoint = Vector2.new(0.5, 0.5)
	bookIcon.Rotation = -10
	bookIcon.BackgroundTransparency = 1
	bookIcon.Image = IconImages.Index
	bookIcon.ScaleType = Enum.ScaleType.Fit
	bookIcon.ZIndex = 46
	bookIcon.Parent = panel

	local totalCountLbl = UIStyle.Text({
		Parent = bottomBar,
		Text = "Unlocked: 0/0",
		Size = UDim2.fromScale(1, 1),
		Position = UDim2.fromScale(0, 0),
		Color = Color3.new(1, 1, 1),
		StrokeThickness = 2.5,
		ZIndex = 44,
	})

	-- Right Sidebar: Selected Animal (top) + Trail Reward (bottom)
	local sidebar = Instance.new("Frame")
	sidebar.Name = "IndexSidebar"
	sidebar.Size = UDim2.new(0.30, -8, 1, -76)
	sidebar.Position = UDim2.new(0.70, 0, 0, 62)
	sidebar.BackgroundTransparency = 1
	sidebar.ZIndex = 41
	sidebar.Parent = panel

	local animalPanel = Instance.new("Frame")
	animalPanel.Name = "SelectedAnimalPanel"
	animalPanel.Size = UDim2.new(1, 0, 0.50, -5)
	animalPanel.BackgroundColor3 = Color3.new(1, 1, 1)
	animalPanel.ZIndex = 41
	animalPanel.Parent = sidebar
	UIStyle.Corner(animalPanel, 12)
	UIStyle.Stroke(animalPanel, 2.5, UIStyle.Colors.StrokeDark)
	UIStyle.Gradient(animalPanel, UIStyle.Colors.CardA, UIStyle.Colors.CardB, 90)

	local animalCardBg = Instance.new("Frame")
	animalCardBg.Size = UDim2.new(1, -20, 0.56, 0)
	animalCardBg.Position = UDim2.fromOffset(10, 10)
	animalCardBg.BackgroundColor3 = Color3.new(1, 1, 1)
	animalCardBg.ClipsDescendants = true
	animalCardBg.ZIndex = 42
	animalCardBg.Parent = animalPanel
	UIStyle.Corner(animalCardBg, 10)
	UIStyle.Stroke(animalCardBg, 2, UIStyle.Colors.StrokeDark)
	local animalCardGrad = UIStyle.Gradient(animalCardBg, Color3.fromRGB(115, 130, 155), Color3.fromRGB(65, 76, 98), 90)
	local animalSunrays = UIStyle.AddSunrays(animalCardBg, {
		Transparency = 0.45,
		SpeedDegPerSec = 22,
		Scale = 1.5,
		ZIndex = 42,
	})
	UIStyle.AddShine(animalCardBg, {
		Corner = 10,
		Rotation = 25,
		ZIndex = 44,
		Interval = 3.2,
	})

	local animalVp = Instance.new("ViewportFrame")
	animalVp.Size = UDim2.fromScale(0.9, 0.9)
	animalVp.Position = UDim2.fromScale(0.5, 0.5)
	animalVp.AnchorPoint = Vector2.new(0.5, 0.5)
	animalVp.BackgroundTransparency = 1
	animalVp.ZIndex = 43
	animalVp.Parent = animalCardBg

	local selectedAnimalName = UIStyle.Text({
		Parent = animalPanel,
		Text = "???",
		Size = UDim2.new(1, -16, 0, 26),
		Position = UDim2.new(0, 8, 0.64, 4),
		Color = Color3.new(1, 1, 1),
		StrokeThickness = 2.5,
		ZIndex = 43,
	})
	local selectedAnimalRarity = UIStyle.Text({
		Parent = animalPanel,
		Text = "Common",
		Size = UDim2.new(1, -16, 0, 20),
		Position = UDim2.new(0, 8, 0.80, 2),
		Color = Color3.fromRGB(210, 220, 235),
		StrokeThickness = 2,
		ZIndex = 43,
	})

	-- Trail Reward Panel
	local trailPanel = Instance.new("Frame")
	trailPanel.Name = "TrailRewardPanel"
	trailPanel.Size = UDim2.new(1, 0, 0.50, -5)
	trailPanel.Position = UDim2.new(0, 0, 0.50, 5)
	trailPanel.BackgroundColor3 = Color3.new(1, 1, 1)
	trailPanel.ZIndex = 41
	trailPanel.Parent = sidebar
	UIStyle.Corner(trailPanel, 12)
	UIStyle.Stroke(trailPanel, 2.5, UIStyle.Colors.StrokeDark)
	UIStyle.Gradient(trailPanel, UIStyle.Colors.CardA, UIStyle.Colors.CardB, 90)

	local trailSwatch = Instance.new("Frame")
	trailSwatch.Size = UDim2.fromOffset(52, 52)
	trailSwatch.Position = UDim2.fromOffset(12, 16)
	trailSwatch.BackgroundColor3 = Color3.new(1, 1, 1)
	trailSwatch.ClipsDescendants = true
	trailSwatch.ZIndex = 42
	trailSwatch.Parent = trailPanel
	UIStyle.Corner(trailSwatch, 12)
	UIStyle.Stroke(trailSwatch, 2.5, UIStyle.Colors.StrokeDark)
	local trailSwatchGrad = UIStyle.Gradient(trailSwatch, Color3.fromRGB(130, 240, 95), Color3.fromRGB(50, 165, 65), 45)
	local trailSunrays = UIStyle.AddSunrays(trailSwatch, {
		Transparency = 0.45,
		SpeedDegPerSec = 26,
		Scale = 1.5,
		ZIndex = 42,
	})

	local trailNameLbl = UIStyle.Text({
		Parent = trailPanel,
		Text = "Leaf Trail",
		Size = UDim2.new(1, -80, 0, 28),
		Position = UDim2.fromOffset(72, 16),
		Color = Color3.new(1, 1, 1),
		AlignX = Enum.TextXAlignment.Left,
		StrokeThickness = 2.5,
		ZIndex = 42,
	})

	local trailBoostLbl = UIStyle.Text({
		Parent = trailPanel,
		Text = "+2% Cash",
		Size = UDim2.new(1, -80, 0, 24),
		Position = UDim2.fromOffset(72, 46),
		Color = UIStyle.Colors.MoneyText,
		AlignX = Enum.TextXAlignment.Left,
		StrokeThickness = 2.2,
		ZIndex = 42,
	})

	local trailActionBtn = UIStyle.GlossButton({
		Parent = trailPanel,
		Text = "LOCKED",
		Size = UDim2.new(1, -24, 0, 44),
		Position = UDim2.new(0, 12, 1, -56),
		TopColor = UIStyle.Colors.GrayA,
		BottomColor = UIStyle.Colors.GrayB,
		Corner = 10,
		Stroke = 2.5,
		ZIndex = 42,
	})
	trailActionBtn.ClipsDescendants = true
	UIStyle.AddStuds(trailActionBtn, {
		Corner = 10,
		Transparency = 0.6,
		ZIndex = 42,
	})
	UIStyle.AddShine(trailActionBtn, {
		Corner = 10,
		Rotation = 25,
		ZIndex = 43,
		Interval = 3.8,
	})
	local trailActionLbl = trailActionBtn:FindFirstChild("Label") :: TextLabel?
	local trailActionGrad = trailActionBtn:FindFirstChildOfClass("UIGradient")

	local currentAreaUnlocked = false
	local currentTrailId = ""

	local function refreshSidebar(discovered: { [string]: boolean })
		local pet = if selectedPetId then PetsConfig.Get(selectedPetId) else nil
		local animalsFolder = ReplicatedStorage:FindFirstChild("Animals")
		if pet then
			local unlocked = discovered[pet.Id] == true
			local rar = RarityConfig.Get(pet.Rarity)
			animalCardGrad.Color = ColorSequence.new(
				if unlocked then rar.Color else Color3.fromRGB(58, 64, 78),
				if unlocked then darkenColor(rar.Color, 0.55) else Color3.fromRGB(34, 38, 48)
			)
			animalSunrays.Visible = unlocked
			animalVp.ImageColor3 = if unlocked then Color3.new(1, 1, 1) else Color3.fromRGB(16, 18, 22)
			if animalsFolder then
				UIStyle.ShowModelInViewport(animalVp, animalsFolder:FindFirstChild(pet.ModelName), 25)
			end
			selectedAnimalName.Text = if unlocked then pet.Name else "???"
			selectedAnimalName.TextColor3 = if unlocked then Color3.new(1, 1, 1) else Color3.fromRGB(170, 175, 190)
			selectedAnimalRarity.Text = rar.Name
			selectedAnimalRarity.TextColor3 = rar.Color
		end

		local areaPets = PetsConfig.ByArea[selectedAreaKey] or {}
		local found = 0
		for _, p in ipairs(areaPets) do
			if discovered[p.Id] then
				found += 1
			end
		end
		currentAreaUnlocked = (#areaPets > 0) and (found >= #areaPets)
		trailSunrays.Visible = currentAreaUnlocked

		local trail = TrailsConfig.GetForArea(selectedAreaKey)
		if trail then
			currentTrailId = trail.Id
			trailSwatchGrad.Color = ColorSequence.new(trail.ColorA, trail.ColorB)
			trailNameLbl.Text = trail.Name
			if trail.BoostType == "Money" then
				trailBoostLbl.Text = ("+%d%% Cash"):format(trail.BoostPercent)
				trailBoostLbl.TextColor3 = UIStyle.Colors.MoneyText
			else
				trailBoostLbl.Text = ("+%d%% Power"):format(trail.BoostPercent)
				trailBoostLbl.TextColor3 = UIStyle.Colors.CyanText
			end

			local equippedTrail = ClientState.Data.EquippedTrail or ""
			local isEquipped = currentAreaUnlocked and (equippedTrail == trail.Id)
			if not currentAreaUnlocked then
				if trailActionLbl then
					trailActionLbl.Text = "LOCKED"
				end
				if trailActionGrad then
					trailActionGrad.Color = ColorSequence.new(UIStyle.Colors.GrayA, UIStyle.Colors.GrayB)
				end
			elseif isEquipped then
				if trailActionLbl then
					trailActionLbl.Text = "EQUIPPED"
				end
				if trailActionGrad then
					trailActionGrad.Color = ColorSequence.new(UIStyle.Colors.BlueA, UIStyle.Colors.BlueB)
				end
			else
				if trailActionLbl then
					trailActionLbl.Text = "EQUIP"
				end
				if trailActionGrad then
					trailActionGrad.Color = ColorSequence.new(UIStyle.Colors.GreenA, UIStyle.Colors.GreenB)
				end
			end
		end
	end

	trailActionBtn.MouseButton1Click:Connect(function()
		if not currentAreaUnlocked or currentTrailId == "" then
			return
		end
		local res = IndexEquipTrailRF:InvokeServer(currentTrailId)
		if res and not res.ok then
			ClientState.Notify(res.error or "Could not equip trail", Color3.fromRGB(255, 95, 95))
		end
	end)

	local function render()
		for _, ch in ipairs(areaScroll:GetChildren()) do
			if ch:IsA("Frame") then
				ch:Destroy()
			end
		end

		local discovered = collectDiscoveredPets()
		local animalsFolder = ReplicatedStorage:FindFirstChild("Animals")
		local eggsFolder = ReplicatedStorage:FindFirstChild("Eggs")
		local totalPets = 0
		local totalFound = 0

		for areaIdx, area in ipairs(AreasConfig.List) do
			local areaPets = PetsConfig.ByArea[area.Key] or {}
			local areaTotal = #areaPets
			local areaFound = 0
			for _, pet in ipairs(areaPets) do
				totalPets += 1
				if discovered[pet.Id] then
					areaFound += 1
					totalFound += 1
				end
			end
			local rows = math.max(1, math.ceil(areaTotal / 4))
			local gridHeight = rows * 82 + (rows - 1) * 6
			local rowHeight = gridHeight + 34

			local row = Instance.new("Frame")
			row.Name = "Area_" .. area.Key
			row.Size = UDim2.new(1, 0, 0, rowHeight)
			row.LayoutOrder = areaIdx
			row.BackgroundTransparency = 1
			row.ZIndex = 42
			row.Parent = areaScroll

			-- Left Biome Card
			local biomeCard = Instance.new("TextButton")
			biomeCard.Size = UDim2.new(0, 108, 1, 0)
			biomeCard.BackgroundColor3 = Color3.new(1, 1, 1)
			biomeCard.Text = ""
			biomeCard.AutoButtonColor = false
			biomeCard.ClipsDescendants = true
			biomeCard.ZIndex = 43
			biomeCard.Parent = row
			UIStyle.Corner(biomeCard, 12)
			UIStyle.Stroke(biomeCard, if selectedAreaKey == area.Key then 3 else 2, if selectedAreaKey == area.Key then Color3.new(1, 1, 1) else UIStyle.Colors.StrokeDark)
			UIStyle.Gradient(biomeCard, area.Color, darkenColor(area.Color, 0.5), 90)
			UIStyle.AddStripes(biomeCard, {
				Corner = 12,
				Rotation = 20,
				Transparency = 0.91,
				ZIndex = 43,
			})

			UIStyle.Text({
				Parent = biomeCard,
				Text = area.Name,
				Size = UDim2.new(1, -8, 0, 26),
				Position = UDim2.fromOffset(4, 6),
				Color = Color3.new(1, 1, 1),
				StrokeThickness = 2.2,
				ZIndex = 44,
			})

			local eggVp = Instance.new("ViewportFrame")
			eggVp.Size = UDim2.new(0.82, 0, 0.56, 0)
			eggVp.Position = UDim2.fromScale(0.5, 0.52)
			eggVp.AnchorPoint = Vector2.new(0.5, 0.5)
			eggVp.BackgroundTransparency = 1
			eggVp.ZIndex = 44
			eggVp.Parent = biomeCard
			local eggModelName = eggByArea[area.Key] or (area.EggStyle and area.EggStyle.BaseModel)
			if eggsFolder and eggModelName then
				UIStyle.ShowModelInViewport(eggVp, eggsFolder:FindFirstChild(eggModelName), 25)
			end

			local pct = if areaTotal > 0 then math.floor((areaFound / areaTotal) * 100) else 0
			UIStyle.Text({
				Parent = biomeCard,
				Text = ("(%d%%)"):format(pct),
				Size = UDim2.new(1, -8, 0, 22),
				Position = UDim2.new(0, 4, 1, -26),
				Color = Color3.new(1, 1, 1),
				StrokeThickness = 2,
				ZIndex = 44,
			})

			biomeCard.MouseButton1Click:Connect(function()
				selectedAreaKey = area.Key
				if areaPets[1] then
					selectedPetId = areaPets[1].Id
				end
				render()
			end)

			-- Right Grid + Progress Bar Container
			local rightBox = Instance.new("Frame")
			rightBox.Size = UDim2.new(1, -116, 1, 0)
			rightBox.Position = UDim2.fromOffset(116, 0)
			rightBox.BackgroundTransparency = 1
			rightBox.ZIndex = 42
			rightBox.Parent = row

			local petGrid = Instance.new("Frame")
			petGrid.Size = UDim2.new(1, 0, 0, gridHeight)
			petGrid.BackgroundTransparency = 1
			petGrid.ZIndex = 42
			petGrid.Parent = rightBox

			local gridLayout = Instance.new("UIGridLayout")
			gridLayout.CellSize = UDim2.new(0.25, -5, 0, 82)
			gridLayout.CellPadding = UDim2.fromOffset(6, 6)
			gridLayout.SortOrder = Enum.SortOrder.LayoutOrder
			gridLayout.Parent = petGrid

			for petIdx, pet in ipairs(areaPets) do
				local unlocked = discovered[pet.Id] == true
				local rar = RarityConfig.Get(pet.Rarity)
				local isSelected = selectedPetId == pet.Id

				local card = Instance.new("TextButton")
				card.LayoutOrder = petIdx
				card.BackgroundColor3 = Color3.new(1, 1, 1)
				card.Text = ""
				card.AutoButtonColor = false
				card.ClipsDescendants = true
				card.ZIndex = 43
				card.Parent = petGrid
				UIStyle.Corner(card, 10)
				UIStyle.Stroke(card, if isSelected then 3 else 2, if isSelected then Color3.new(1, 1, 1) else UIStyle.Colors.StrokeDark)
				UIStyle.Gradient(card, rar.Color, darkenColor(rar.Color, 0.55), 90)
				if unlocked then
					UIStyle.AddStripes(card, {
						Corner = 10,
						Rotation = 20,
						Transparency = 0.9,
						ZIndex = 43,
					})
				end

				UIStyle.Text({
					Parent = card,
					Text = if unlocked then pet.Name else "???",
					Size = UDim2.fromScale(0.92, 0.22),
					Position = UDim2.fromScale(0.5, 0.13),
					AnchorPoint = Vector2.new(0.5, 0.5),
					Color = Color3.new(1, 1, 1),
					StrokeThickness = 1.8,
					ZIndex = 44,
				})

				local vp = Instance.new("ViewportFrame")
				vp.Size = UDim2.fromScale(0.74, 0.54)
				vp.Position = UDim2.fromScale(0.5, 0.50)
				vp.AnchorPoint = Vector2.new(0.5, 0.5)
				vp.BackgroundTransparency = 1
				vp.ImageColor3 = if unlocked then Color3.new(1, 1, 1) else Color3.fromRGB(16, 18, 22)
				vp.ZIndex = 43
				vp.Parent = card
				if animalsFolder then
					UIStyle.ShowModelInViewport(vp, animalsFolder:FindFirstChild(pet.ModelName), 25)
				end

				UIStyle.Text({
					Parent = card,
					Text = rar.Name,
					Size = UDim2.fromScale(0.92, 0.2),
					Position = UDim2.fromScale(0.5, 0.87),
					AnchorPoint = Vector2.new(0.5, 0.5),
					Color = Color3.new(1, 1, 1),
					StrokeThickness = 1.8,
					ZIndex = 44,
				})

				card.MouseButton1Click:Connect(function()
					selectedAreaKey = area.Key
					selectedPetId = pet.Id
					render()
				end)
			end

			-- Area Progress Bar + Trail Reward Badge
			local progBg = Instance.new("Frame")
			progBg.Size = UDim2.new(1, -34, 0, 22)
			progBg.Position = UDim2.new(0, 0, 1, -24)
			progBg.BackgroundColor3 = Color3.fromRGB(34, 38, 50)
			progBg.ZIndex = 43
			progBg.Parent = rightBox
			UIStyle.Corner(progBg, 8)
			UIStyle.Stroke(progBg, 2, UIStyle.Colors.StrokeDark)

			local progFill = Instance.new("Frame")
			progFill.Size = UDim2.fromScale(if areaTotal > 0 then math.clamp(areaFound / areaTotal, 0, 1) else 0, 1)
			progFill.BackgroundColor3 = Color3.new(1, 1, 1)
			progFill.ZIndex = 44
			progFill.Parent = progBg
			UIStyle.Corner(progFill, 8)
			UIStyle.Gradient(progFill, UIStyle.Colors.GreenA, UIStyle.Colors.GreenB, 90)

			UIStyle.Text({
				Parent = progBg,
				Text = ("%d/%d"):format(areaFound, areaTotal),
				Size = UDim2.fromScale(1, 1),
				Color = Color3.new(1, 1, 1),
				StrokeThickness = 2,
				ZIndex = 45,
			})

			local areaTrail = TrailsConfig.GetForArea(area.Key)
			local badge = Instance.new("Frame")
			badge.Size = UDim2.fromOffset(26, 26)
			badge.Position = UDim2.new(1, -28, 1, -26)
			badge.BackgroundColor3 = Color3.new(1, 1, 1)
			badge.ZIndex = 43
			badge.Parent = rightBox
			UIStyle.Corner(badge, 7)
			UIStyle.Stroke(badge, 2, UIStyle.Colors.StrokeDark)
			if areaTrail then
				UIStyle.Gradient(badge, areaTrail.ColorA, areaTrail.ColorB, 45)
			end
		end

		local totalFrac = if totalPets > 0 then math.clamp(totalFound / totalPets, 0, 1) else 0
		totalProgFill.Visible = totalFound > 0
		TweenService:Create(totalProgFill, TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Size = UDim2.fromScale(totalFrac, 1),
		}):Play()
		totalCountLbl.Text = ("Unlocked: %d/%d"):format(totalFound, totalPets)
		refreshSidebar(discovered)
	end

	ClientState.OnChanged(function()
		if panel.Visible then
			render()
		end
	end)

	return {
		Panel = panel,
		Render = render,
	}
end

return IndexController
