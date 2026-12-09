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

local PlotPlacePet = Remotes:WaitForChild("Plot_PlacePet") :: RemoteFunction
local PlotPickUpPet = Remotes:WaitForChild("Plot_PickUpPet") :: RemoteFunction
local PlotEquipBest = Remotes:WaitForChild("Plot_EquipBest") :: RemoteFunction
local PlotSellPet = Remotes:WaitForChild("Plot_SellPet") :: RemoteFunction
local PlotClaimIncome = Remotes:WaitForChild("Plot_ClaimIncome") :: RemoteFunction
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
	local panel = Instance.new("Frame")
	panel.Size = UDim2.fromOffset(480, 380)
	panel.Position = UDim2.new(0.5, -240, 0.5, -190)
	panel.BackgroundColor3 = Color3.fromRGB(22, 26, 36)
	panel.Visible = false
	panel.Parent = rootGui
	local pc = Instance.new("UICorner")
	pc.CornerRadius = UDim.new(0, 14)
	pc.Parent = panel

	local title = Instance.new("TextLabel")
	title.Size = UDim2.fromOffset(140, 32)
	title.Position = UDim2.fromOffset(12, 10)
	title.BackgroundTransparency = 1
	title.Font = Enum.Font.GothamBlack
	title.TextColor3 = Color3.new(1, 1, 1)
	title.TextScaled = true
	title.TextXAlignment = Enum.TextXAlignment.Left
	title.Text = "MY PETS"
	title.Parent = panel

	local isSellingBatch = false
	local sellCommonsBtn = Instance.new("TextButton")
	sellCommonsBtn.Size = UDim2.fromOffset(126, 32)
	sellCommonsBtn.Position = UDim2.new(1, -296, 0, 10)
	sellCommonsBtn.BackgroundColor3 = Color3.fromRGB(185, 95, 50)
	sellCommonsBtn.Font = Enum.Font.GothamBold
	sellCommonsBtn.TextColor3 = Color3.new(1, 1, 1)
	sellCommonsBtn.TextScaled = true
	sellCommonsBtn.Text = "Sell Commons"
	sellCommonsBtn.Parent = panel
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

	local equipBestBtn = Instance.new("TextButton")
	equipBestBtn.Size = UDim2.fromOffset(112, 32)
	equipBestBtn.Position = UDim2.new(1, -162, 0, 10)
	equipBestBtn.BackgroundColor3 = Color3.fromRGB(55, 175, 95)
	equipBestBtn.Font = Enum.Font.GothamBold
	equipBestBtn.TextColor3 = Color3.new(1, 1, 1)
	equipBestBtn.TextScaled = true
	equipBestBtn.Text = "Equip Best"
	equipBestBtn.Parent = panel
	equipBestBtn.MouseButton1Click:Connect(function()
		local res = PlotEquipBest:InvokeServer()
		notifyIfError(res, "Equip Best failed")
	end)

	local closeBtn = Instance.new("TextButton")
	closeBtn.Size = UDim2.fromOffset(36, 32)
	closeBtn.Position = UDim2.new(1, -44, 0, 10)
	closeBtn.BackgroundColor3 = Color3.fromRGB(190, 60, 60)
	closeBtn.Font = Enum.Font.GothamBlack
	closeBtn.TextColor3 = Color3.new(1, 1, 1)
	closeBtn.Text = "X"
	closeBtn.Parent = panel
	closeBtn.MouseButton1Click:Connect(function()
		panel.Visible = false
	end)

	local scroll = Instance.new("ScrollingFrame")
	scroll.Size = UDim2.new(1, -24, 1, -60)
	scroll.Position = UDim2.fromOffset(12, 50)
	scroll.BackgroundTransparency = 1
	scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scroll.Parent = panel

	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 6)
	layout.Parent = scroll

	local function render()
		for _, ch in ipairs(scroll:GetChildren()) do
			if ch:IsA("Frame") then ch:Destroy() end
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
		for _, item in ipairs(list) do
			local row = Instance.new("Frame")
			row.Size = UDim2.new(1, -8, 0, 44)
			row.BackgroundColor3 = Color3.fromRGB(34, 40, 56)
			row.Parent = scroll

			local rar = RarityConfig.Get(item.pet.rarity)
			local lbl = Instance.new("TextLabel")
			lbl.Size = UDim2.new(0.50, 0, 1, 0)
			lbl.Position = UDim2.fromOffset(8, 0)
			lbl.BackgroundTransparency = 1
			lbl.Font = Enum.Font.GothamBold
			lbl.TextColor3 = rar.Color
			lbl.TextScaled = true
			lbl.TextXAlignment = Enum.TextXAlignment.Left
			lbl.Text = ("%s [%s] - $%s/s"):format(item.pet.name, item.pet.rarity, NumberFormat.Format(item.pet.finalIncome or 0))
			lbl.Parent = row

			local placedPad = placedByUid[item.uid]
			local placeBtn = Instance.new("TextButton")
			placeBtn.Size = UDim2.new(0.22, 0, 0.78, 0)
			placeBtn.Position = UDim2.new(0.52, 0, 0.11, 0)
			placeBtn.BackgroundColor3 = if placedPad then Color3.fromRGB(70, 125, 215) else Color3.fromRGB(55, 175, 95)
			placeBtn.Font = Enum.Font.GothamBold
			placeBtn.TextColor3 = Color3.new(1, 1, 1)
			placeBtn.TextScaled = true
			placeBtn.Text = if placedPad then "Pick Up" else "Place"
			placeBtn.Parent = row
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

			local sellBtn = Instance.new("TextButton")
			sellBtn.Size = UDim2.new(0.20, 0, 0.78, 0)
			sellBtn.Position = UDim2.new(0.76, 0, 0.11, 0)
			sellBtn.BackgroundColor3 = Color3.fromRGB(215, 110, 45)
			sellBtn.Font = Enum.Font.GothamBold
			sellBtn.TextColor3 = Color3.new(1, 1, 1)
			sellBtn.TextScaled = true
			sellBtn.Text = "Sell"
			sellBtn.Parent = row
			sellBtn.MouseButton1Click:Connect(function()
				local res = PlotSellPet:InvokeServer(item.uid)
				notifyIfError(res, "Could not sell pet")
			end)
		end
	end

	ClientState.OnChanged(function()
		if panel.Visible then render() end
	end)

	local localPlayer = Players.LocalPlayer
	local function isOwnPlot(plotModel: Instance): boolean
		local myIdx = localPlayer and localPlayer:GetAttribute("PlotIndex")
		return typeof(myIdx) == "number" and myIdx > 0 and plotModel.Name == ("Plot_" .. tostring(myIdx))
	end

	-- Bind Claim & Fence prompts on plots, filtered to LocalPlayer's assigned plot
	task.spawn(function()
		local plots = Workspace:WaitForChild("Plots", 10)
		if not plots then
			return
		end
		for _, plotModel in ipairs(plots:GetChildren()) do
			for _, desc in ipairs(plotModel:GetDescendants()) do
				if desc:IsA("ProximityPrompt") then
					if desc.Name == "ClaimPrompt" then
						desc.Triggered:Connect(function()
							if not isOwnPlot(plotModel) then return end
							local res = PlotClaimIncome:InvokeServer()
							if not notifyIfError(res, "Could not claim income") and (res.claimed or 0) > 0 then
								ClientState.Notify("Claimed $" .. NumberFormat.Format(res.claimed) .. "!", Color3.fromRGB(115, 255, 130))
							end
						end)
					elseif desc.Name == "FencePrompt" then
						desc.Triggered:Connect(function()
							if not isOwnPlot(plotModel) then return end
							local res = PlotUpgradeFence:InvokeServer()
							notifyIfError(res, "Upgrade failed")
						end)
					end
				end
			end
		end
	end)

	return function()
		panel.Visible = not panel.Visible
		if panel.Visible then render() end
	end
end

return PlotController
