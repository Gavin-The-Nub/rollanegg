--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = ReplicatedStorage:WaitForChild("Config")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local FenceConfig = require(Config:WaitForChild("FenceConfig"))
local RarityConfig = require(Config:WaitForChild("RarityConfig"))
local NumberFormat = require(Shared:WaitForChild("NumberFormat"))
local ClientState = require(script.Parent:WaitForChild("ClientState"))
local UIStyle = require(script.Parent:WaitForChild("UIStyle"))

local PlotPlacePet = Remotes:WaitForChild("Plot_PlacePet") :: RemoteFunction
local PlotPickUpPet = Remotes:WaitForChild("Plot_PickUpPet") :: RemoteFunction
local PlotEquipBest = Remotes:WaitForChild("Plot_EquipBest") :: RemoteFunction
local PlotSellPet = Remotes:WaitForChild("Plot_SellPet") :: RemoteFunction
local PlotUpgradeFence = Remotes:WaitForChild("Plot_UpgradeFence") :: RemoteFunction

local PlotController = {}

local function notifyIfError(res: any, fallback: string): boolean
	if res and res.ok then
		return false
	end
	ClientState.Notify((res and res.error) or fallback, Color3.fromRGB(255, 95, 95))
	return true
end

function PlotController.Init(rootGui: ScreenGui): () -> ()
	local panel, header = UIStyle.ModalPanel(rootGui, "MyPetsModal", 540, 420, "MY PETS")

	local isSellingBatch = false
	local sellCommonsBtn = UIStyle.GlossButton({
		Parent = header,
		Text = "Sell Commons",
		Size = UDim2.fromOffset(124, 34),
		Position = UDim2.new(1, -172, 0.5, 0),
		AnchorPoint = Vector2.new(1, 0.5),
		TopColor = UIStyle.Colors.YellowA,
		BottomColor = UIStyle.Colors.YellowB,
		Corner = 9,
		Stroke = 2.5,
		ZIndex = 43,
	})
	sellCommonsBtn.MouseButton1Click:Connect(function()
		if isSellingBatch then
			return
		end
		local placedByUid: { [string]: boolean } = {}
		for _, uid in pairs(ClientState.Data.PlacedPets or {}) do
			placedByUid[uid] = true
		end
		local toSell: { string } = {}
		for uid, pet in pairs(ClientState.Data.PetInventory or {}) do
			if not placedByUid[uid] and (pet.rarity == "Common" or pet.rarity == "Uncommon") then
				table.insert(toSell, uid)
			end
		end
		if #toSell == 0 then
			ClientState.Notify("No unequipped Common/Uncommon pets to sell.", Color3.fromRGB(255, 195, 75))
			return
		end
		isSellingBatch = true
		task.spawn(function()
			local soldCount = 0
			for i, uid in ipairs(toSell) do
				if i > 1 then
					task.wait(0.18)
				end
				local res = PlotSellPet:InvokeServer(uid)
				if res and res.ok then
					soldCount += 1
				else
					notifyIfError(res, "Could not sell pet")
					break
				end
			end
			if soldCount > 0 then
				ClientState.Notify(("Sold %d Common/Uncommon pet(s)."):format(soldCount), Color3.fromRGB(115, 255, 130))
			end
			isSellingBatch = false
		end)
	end)

	local equipBestBtn = UIStyle.GlossButton({
		Parent = header,
		Text = "Equip Best",
		Size = UDim2.fromOffset(114, 34),
		Position = UDim2.new(1, -50, 0.5, 0),
		AnchorPoint = Vector2.new(1, 0.5),
		TopColor = UIStyle.Colors.GreenA,
		BottomColor = UIStyle.Colors.GreenB,
		Corner = 9,
		Stroke = 2.5,
		ZIndex = 43,
	})
	equipBestBtn.MouseButton1Click:Connect(function()
		local res = PlotEquipBest:InvokeServer()
		notifyIfError(res, "Equip Best failed")
	end)

	local scroll = Instance.new("ScrollingFrame")
	scroll.Size = UDim2.new(1, -28, 1, -76)
	scroll.Position = UDim2.fromOffset(14, 64)
	scroll.BackgroundTransparency = 1
	scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scroll.ScrollBarThickness = 6
	scroll.ZIndex = 41
	scroll.Parent = panel

	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 8)
	layout.Parent = scroll

	local function render()
		for _, ch in ipairs(scroll:GetChildren()) do
			if ch:IsA("Frame") then
				ch:Destroy()
			end
		end
		local placedByUid: { [string]: number } = {}
		local placed = ClientState.Data.PlacedPets or {}
		for padKey, petUid in pairs(placed) do
			local padNum = tonumber(padKey)
			if padNum then
				placedByUid[petUid] = padNum
			end
		end

		local list = {}
		for uid, pet in pairs(ClientState.Data.PetInventory or {}) do
			table.insert(list, { uid = uid, pet = pet })
		end
		table.sort(list, function(a, b)
			return (a.pet.finalIncome or 0) > (b.pet.finalIncome or 0)
		end)

		local animalsFolder = ReplicatedStorage:FindFirstChild("Animals")
		for _, item in ipairs(list) do
			local rar = RarityConfig.Get(item.pet.rarity)
			local row = Instance.new("Frame")
			row.Size = UDim2.new(1, -10, 0, 58)
			row.BackgroundColor3 = Color3.new(1, 1, 1)
			row.ZIndex = 42
			row.Parent = scroll
			UIStyle.Corner(row, 12)
			UIStyle.Stroke(row, 2.5, rar.Color)
			UIStyle.Gradient(row, UIStyle.Colors.CardA, UIStyle.Colors.CardB, 90)

			local vp = Instance.new("ViewportFrame")
			vp.Size = UDim2.fromOffset(48, 48)
			vp.Position = UDim2.fromOffset(6, 5)
			vp.BackgroundTransparency = 1
			vp.ZIndex = 43
			vp.Parent = row
			if animalsFolder and typeof(item.pet.modelName) == "string" then
				UIStyle.ShowModelInViewport(vp, animalsFolder:FindFirstChild(item.pet.modelName), 25)
			end

			UIStyle.Text({
				Parent = row,
				Text = ("%s [%s]"):format(item.pet.name, item.pet.rarity),
				Size = UDim2.new(0.42, 0, 0.44, 0),
				Position = UDim2.fromOffset(58, 5),
				Color = rar.Color,
				AlignX = Enum.TextXAlignment.Left,
				StrokeThickness = 2.5,
				ZIndex = 43,
			})

			local mutPrefix = if item.pet.mutation and item.pet.mutation ~= "None" then ("[" .. item.pet.mutation .. "] ") else ""
			UIStyle.Text({
				Parent = row,
				Text = ("%s$%s/s"):format(mutPrefix, NumberFormat.Format(item.pet.finalIncome or 0)),
				Size = UDim2.new(0.42, 0, 0.36, 0),
				Position = UDim2.fromOffset(58, 31),
				Color = UIStyle.Colors.MoneyText,
				AlignX = Enum.TextXAlignment.Left,
				StrokeThickness = 2,
				ZIndex = 43,
			})

			local placedPad = placedByUid[item.uid]
			local placeBtn = UIStyle.GlossButton({
				Parent = row,
				Text = if placedPad then "Pick Up" else "Place",
				Size = UDim2.new(0.21, 0, 0.72, 0),
				Position = UDim2.new(0.55, 0, 0.14, 0),
				TopColor = if placedPad then UIStyle.Colors.BlueA else UIStyle.Colors.GreenA,
				BottomColor = if placedPad then UIStyle.Colors.BlueB else UIStyle.Colors.GreenB,
				Corner = 9,
				Stroke = 2.5,
				ZIndex = 43,
			})
			placeBtn.MouseButton1Click:Connect(function()
				if placedPad then
					local res = PlotPickUpPet:InvokeServer(placedPad)
					notifyIfError(res, "Could not pick up pet")
				else
					local curPlaced = ClientState.Data.PlacedPets or {}
					local maxSlots = FenceConfig.SlotsFor(ClientState.Data.FenceLevel or 0)
					local freePad: number? = nil
					for padIdx = 1, maxSlots do
						if not curPlaced[tostring(padIdx)] then
							freePad = padIdx
							break
						end
					end
					if not freePad then
						ClientState.Notify("No empty plot pads! Pick up a pet or upgrade slots.", Color3.fromRGB(255, 95, 95))
						return
					end
					local res = PlotPlacePet:InvokeServer(item.uid, freePad)
					notifyIfError(res, "Could not place pet")
				end
			end)

			local sellBtn = UIStyle.GlossButton({
				Parent = row,
				Text = "Sell",
				Size = UDim2.new(0.19, 0, 0.72, 0),
				Position = UDim2.new(0.78, 0, 0.14, 0),
				TopColor = UIStyle.Colors.RedA,
				BottomColor = UIStyle.Colors.RedB,
				Corner = 9,
				Stroke = 2.5,
				ZIndex = 43,
			})
			sellBtn.MouseButton1Click:Connect(function()
				local res = PlotSellPet:InvokeServer(item.uid)
				notifyIfError(res, "Could not sell pet")
			end)
		end
	end

	ClientState.OnChanged(function()
		if panel.Visible then
			render()
		end
	end)

	local localPlayer = Players.LocalPlayer
	local function isOwnPlot(plotModel: Instance): boolean
		local myIdx = localPlayer and localPlayer:GetAttribute("PlotIndex")
		return typeof(myIdx) == "number" and myIdx > 0 and plotModel.Name == ("Plot_" .. tostring(myIdx))
	end

	-- Bind Fence prompts on plots, filtered to LocalPlayer's assigned plot
	task.spawn(function()
		local plots = Workspace:WaitForChild("Plots", 10)
		if not plots then
			return
		end
		for _, plotModel in ipairs(plots:GetChildren()) do
			for _, desc in ipairs(plotModel:GetDescendants()) do
				if desc:IsA("ProximityPrompt") and desc.Name == "FencePrompt" then
					desc.Triggered:Connect(function()
						if not isOwnPlot(plotModel) then
							return
						end
						local res = PlotUpgradeFence:InvokeServer()
						notifyIfError(res, "Upgrade failed")
					end)
				end
			end
		end
	end)

	return function()
		panel.Visible = not panel.Visible
		if panel.Visible then
			render()
		end
	end
end

return PlotController
