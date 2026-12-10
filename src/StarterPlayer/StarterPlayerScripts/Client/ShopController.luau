--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = ReplicatedStorage:WaitForChild("Config")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local TrailsConfig = require(Config:WaitForChild("TrailsConfig"))
local NumberFormat = require(Shared:WaitForChild("NumberFormat"))
local ClientState = require(script.Parent:WaitForChild("ClientState"))
local UIStyle = require(script.Parent:WaitForChild("UIStyle"))

local ShopBuyTrail = Remotes:WaitForChild("Shop_BuyTrail") :: RemoteFunction
local ShopEquipTrail = Remotes:WaitForChild("Shop_EquipTrail") :: RemoteFunction

local ShopController = {}

local function formatMult(mult: number): string
	if mult >= 100 then
		return string.format("%dx", math.floor(mult + 0.5))
	end
	local s = string.format("%.2f", mult):gsub("0+$", ""):gsub("%.$", "")
	return s .. "x"
end

function ShopController.Init(rootGui: ScreenGui): (string?) -> ()
	local panel = UIStyle.ModalPanel(rootGui, "ShopModal", 520, 420, "TRAIL SHOP")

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

	local function notifyIfError(res: any, fallback: string): boolean
		if res and res.ok then
			return false
		end
		ClientState.Notify((res and res.error) or fallback, Color3.fromRGB(255, 95, 95))
		return true
	end

	local function render()
		for _, ch in ipairs(scroll:GetChildren()) do
			if ch:IsA("Frame") then
				ch:Destroy()
			end
		end

		local ownedMap = ClientState.Data.OwnedTrails or {}
		local equippedId = ClientState.Data.EquippedTrail or "StarterTrail"
		local money = ClientState.Data.Money or 0
		for _, trail in ipairs(TrailsConfig.List) do
			local isOwned = ownedMap[trail.Id] == true
			local isEquipped = equippedId == trail.Id

			local row = Instance.new("Frame")
			row.Size = UDim2.new(1, -10, 0, 62)
			row.BackgroundColor3 = Color3.new(1, 1, 1)
			row.ZIndex = 42
			row.Parent = scroll
			UIStyle.Corner(row, 12)
			UIStyle.Stroke(row, if isEquipped then 3.5 else 2.5, if isEquipped then Color3.fromRGB(115, 255, 115) else UIStyle.Colors.StrokeDark)
			UIStyle.Gradient(row, UIStyle.Colors.CardA, UIStyle.Colors.CardB, 90)

			-- Trail color ribbon preview
			local swatch = Instance.new("Frame")
			swatch.Size = UDim2.fromOffset(48, 48)
			swatch.Position = UDim2.fromOffset(8, 7)
			swatch.BackgroundColor3 = Color3.new(1, 1, 1)
			swatch.ZIndex = 43
			swatch.Parent = row
			UIStyle.Corner(swatch, 10)
			UIStyle.Stroke(swatch, 2)
			UIStyle.Gradient(swatch, trail.ColorA, trail.ColorB, 45)

			UIStyle.Text({
				Parent = row,
				Text = trail.Name,
				Size = UDim2.new(0.54, 0, 0.44, 0),
				Position = UDim2.fromOffset(66, 6),
				Color = trail.ColorA,
				AlignX = Enum.TextXAlignment.Left,
				StrokeThickness = 2.5,
				ZIndex = 43,
			})
			UIStyle.Text({
				Parent = row,
				Text = ("%s Training XP"):format(formatMult(trail.XpMultiplier)),
				Size = UDim2.new(0.54, 0, 0.34, 0),
				Position = UDim2.fromOffset(66, 34),
				Color = Color3.fromRGB(120, 235, 255),
				AlignX = Enum.TextXAlignment.Left,
				StrokeThickness = 2,
				ZIndex = 43,
			})

			local btnText: string
			local topCol: Color3
			local botCol: Color3
			if isEquipped then
				btnText = "EQUIPPED"
				topCol = UIStyle.Colors.GrayA
				botCol = UIStyle.Colors.GrayB
			elseif isOwned then
				btnText = "EQUIP"
				topCol = UIStyle.Colors.BlueA
				botCol = UIStyle.Colors.BlueB
			elseif money >= trail.Price then
				btnText = "$" .. NumberFormat.Format(trail.Price)
				topCol = UIStyle.Colors.GreenA
				botCol = UIStyle.Colors.GreenB
			else
				btnText = "$" .. NumberFormat.Format(trail.Price)
				topCol = UIStyle.Colors.RedA
				botCol = UIStyle.Colors.RedB
			end

			local actionBtn = UIStyle.GlossButton({
				Parent = row,
				Text = btnText,
				Size = UDim2.new(0.25, 0, 0.72, 0),
				Position = UDim2.new(0.73, 0, 0.14, 0),
				TopColor = topCol,
				BottomColor = botCol,
				Corner = 10,
				Stroke = 2.5,
				ZIndex = 43,
			})
			actionBtn.MouseButton1Click:Connect(function()
				if isEquipped then
					return
				end
				if isOwned then
					local res = ShopEquipTrail:InvokeServer(trail.Id)
					notifyIfError(res, "Could not equip trail")
				else
					local res = ShopBuyTrail:InvokeServer(trail.Id)
					notifyIfError(res, "Purchase failed")
				end
			end)
		end
	end

	ClientState.OnChanged(function()
		if panel.Visible then
			render()
		end
	end)

	task.spawn(function()
		local shopModel = Workspace:WaitForChild("Shop", 10)
		if shopModel then
			local prompt = shopModel:FindFirstChildWhichIsA("ProximityPrompt", true)
			if prompt then
				prompt.Triggered:Connect(function()
					panel.Visible = true
					render()
				end)
			end
		end
	end)

	return function(_forceTab: string?)
		if _forceTab then
			panel.Visible = true
			render()
			return
		end
		panel.Visible = not panel.Visible
		if panel.Visible then
			render()
		end
	end
end

return ShopController
