--!strict
local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = ReplicatedStorage:WaitForChild("Config")
local MonetizationConfig = require(Config:WaitForChild("MonetizationConfig"))

local MonetizationService = {}
local playerData: any = nil
local onProductGranted: ((Player, any) -> ())? = nil
local onPassUpdated: ((Player) -> ())? = nil
local customProductLookup: ((number) -> any)? = nil
local marketplaceBound = false

function MonetizationService.Init(
	dataService: any,
	opts: {
		OnProductGranted: ((Player, any) -> ())?,
		OnPassUpdated: ((Player) -> ())?,
	}?
)
	playerData = dataService
	onProductGranted = if opts then opts.OnProductGranted else nil
	onPassUpdated = if opts then opts.OnPassUpdated else nil
end

function MonetizationService.SetProductLookup(fn: ((number) -> any)?)
	customProductLookup = fn
end

local function lookupProduct(productId: number): any
	if customProductLookup then
		return customProductLookup(productId)
	end
	return MonetizationConfig.GetProductById(productId)
end

local function applyBoostReward(data: any, kind: string, mult: number, durationSec: number)
	if typeof(data.ActiveBoosts) ~= "table" then
		data.ActiveBoosts = { LuckMult = 1, LuckExpiresAt = 0, MoneyMult = 1, MoneyExpiresAt = 0, XpMult = 1, XpExpiresAt = 0 }
	end
	local now = os.time()
	local multKey = kind .. "Mult"
	local expKey = kind .. "ExpiresAt"
	local curMult = data.ActiveBoosts[multKey] or 1
	local curExp = data.ActiveBoosts[expKey] or 0
	if curExp > now and curMult == mult then
		data.ActiveBoosts[expKey] = curExp + durationSec
	elseif curExp > now and curMult > mult then
		local rem = curExp - now
		local bonus = math.floor(durationSec * (mult / curMult))
		data.ActiveBoosts[expKey] = now + rem + math.max(1, bonus)
	else
		data.ActiveBoosts[multKey] = mult
		data.ActiveBoosts[expKey] = now + durationSec
	end
end

local function cloneTable(t: any): any
	if typeof(t) ~= "table" then
		return t
	end
	local out = {}
	for k, v in pairs(t) do
		out[k] = cloneTable(v)
	end
	return out
end

function MonetizationService.ProcessReceipt(receiptInfo: any): Enum.ProductPurchaseDecision
	local notProcessed = Enum.ProductPurchaseDecision.NotProcessedYet
	local granted = Enum.ProductPurchaseDecision.PurchaseGranted

	if typeof(receiptInfo) ~= "table" then
		return notProcessed
	end
	local userId = receiptInfo.PlayerId
	local productId = receiptInfo.ProductId
	local purchaseId = tostring(receiptInfo.PurchaseId or "")
	if typeof(userId) ~= "number" or typeof(productId) ~= "number" or purchaseId == "" then
		return notProcessed
	end

	local player = Players:GetPlayerByUserId(userId)
	if not player or not playerData then
		return notProcessed
	end
	local data = playerData.GetData(player)
	if not data then
		return notProcessed
	end
	if typeof((player :: any).GetAttribute) == "function" and player:GetAttribute("DataLoadFailed") == true then
		return notProcessed
	end

	-- Idempotent replay protection
	if playerData.HasProcessedReceipt(player, purchaseId) then
		return granted
	end

	local spec = lookupProduct(productId)
	if not spec then
		warn(("[MonetizationService] Unknown Developer Product ID %d"):format(productId))
		return notProcessed
	end

	-- Snapshot mutable fields so we can roll back cleanly if SavePlayer fails
	local prevMoney = data.Money
	local prevLucky = cloneTable(data.LuckyThrows)
	local prevBoosts = cloneTable(data.ActiveBoosts)
	local prevReceipts = cloneTable(data.ProcessedReceipts)

	local applyOk = pcall(function()
		if spec.Kind == "LuckyThrow" and spec.Tier and (spec.Count or 0) > 0 then
			if typeof(data.LuckyThrows) ~= "table" then
				data.LuckyThrows = { x10 = 0, x50 = 0 }
			end
			data.LuckyThrows[spec.Tier] = (data.LuckyThrows[spec.Tier] or 0) + spec.Count
		elseif spec.Kind == "Boost" and spec.BoostKind and spec.Mult and spec.DurationSeconds then
			applyBoostReward(data, spec.BoostKind, spec.Mult, spec.DurationSeconds)
		elseif spec.Kind == "Cash" and (spec.CashAmount or 0) > 0 then
			data.Money = (data.Money or 0) + spec.CashAmount
		else
			error("Invalid product spec")
		end
		playerData.RecordProcessedReceipt(player, purchaseId)
	end)

	if not applyOk then
		data.Money = prevMoney
		data.LuckyThrows = prevLucky
		data.ActiveBoosts = prevBoosts
		data.ProcessedReceipts = prevReceipts
		return notProcessed
	end

	local saved = playerData.SavePlayer(player)
	if not saved then
		data.Money = prevMoney
		data.LuckyThrows = prevLucky
		data.ActiveBoosts = prevBoosts
		data.ProcessedReceipts = prevReceipts
		return notProcessed
	end

	playerData.SyncPlayer(player)
	if onProductGranted then
		task.spawn(onProductGranted, player, spec)
	end
	return granted
end

function MonetizationService.SyncGamePasses(player: Player)
	if not player or not player.UserId or player.UserId <= 0 then
		return
	end
	for _, pass in ipairs(MonetizationConfig.GamePasses) do
		if pass.Id > 0 then
			local ok, owns = pcall(function()
				return MarketplaceService:UserOwnsGamePassAsync(player.UserId, pass.Id)
			end)
			if ok and owns == true and typeof((player :: any).SetAttribute) == "function" then
				player:SetAttribute(pass.Attr, pass.Value)
			end
		end
	end
end

function MonetizationService.BindMarketplace()
	if marketplaceBound then
		return
	end
	marketplaceBound = true
	pcall(function()
		MarketplaceService.ProcessReceipt = function(receiptInfo)
			local ok, decision = pcall(MonetizationService.ProcessReceipt, receiptInfo)
			if not ok then
				warn("[MonetizationService] ProcessReceipt error: " .. tostring(decision))
				return Enum.ProductPurchaseDecision.NotProcessedYet
			end
			return decision
		end
	end)
	pcall(function()
		MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(player: Player, gamePassId: number, wasPurchased: boolean)
			if not wasPurchased or not player or not player:IsDescendantOf(game) then
				return
			end
			for _, pass in ipairs(MonetizationConfig.GamePasses) do
				if pass.Id > 0 and pass.Id == gamePassId then
					local ok, owns = pcall(function()
						return MarketplaceService:UserOwnsGamePassAsync(player.UserId, pass.Id)
					end)
					if ok and owns == true then
						player:SetAttribute(pass.Attr, pass.Value)
						if playerData then
							playerData.SyncPlayer(player)
							playerData.NotifyPlayer(player, ("Unlocked %s!"):format(pass.DisplayName), Color3.fromRGB(120, 245, 130))
						end
						if onPassUpdated then
							task.spawn(onPassUpdated, player)
						end
					end
					break
				end
			end
		end)
	end)
end

return MonetizationService
