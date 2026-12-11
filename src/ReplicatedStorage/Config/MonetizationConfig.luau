--!strict
-- Fill in your Roblox Creator Dashboard IDs (> 0) when ready to publish Game Passes / Developer Products.

export type GamePassEntry = {
	Key: string,
	Id: number,
	Attr: string,
	Value: number,
	DisplayName: string,
}

export type DevProductEntry = {
	Key: string,
	Id: number,
	Kind: "LuckyThrow" | "Boost" | "Cash",
	Tier: ("x10" | "x50")?,
	Count: number?,
	BoostKind: ("Luck" | "Money" | "Xp")?,
	Mult: number?,
	DurationSeconds: number?,
	CashAmount: number?,
}

local MonetizationConfig = {}

MonetizationConfig.GamePasses = {
	{
		Key = "DoubleCash",
		Id = 0, -- Replace with Game Pass ID
		Attr = "GamepassCashMult",
		Value = 2,
		DisplayName = "2x Cash",
	},
	{
		Key = "DoubleXp",
		Id = 0, -- Replace with Game Pass ID
		Attr = "GamepassXpMult",
		Value = 2,
		DisplayName = "2x XP",
	},
	{
		Key = "DoubleLuck",
		Id = 0, -- Replace with Game Pass ID
		Attr = "GamepassLuckMult",
		Value = 2,
		DisplayName = "2x Luck",
	},
} :: { GamePassEntry }

MonetizationConfig.DeveloperProducts = {
	LuckyThrow10 = {
		Key = "LuckyThrow10",
		Id = 0, -- Replace with Developer Product ID
		Kind = "LuckyThrow",
		Tier = "x10",
		Count = 3,
	},
	LuckyThrow50 = {
		Key = "LuckyThrow50",
		Id = 0, -- Replace with Developer Product ID
		Kind = "LuckyThrow",
		Tier = "x50",
		Count = 3,
	},
	LuckBoost2x = {
		Key = "LuckBoost2x",
		Id = 0, -- Replace with Developer Product ID
		Kind = "Boost",
		BoostKind = "Luck",
		Mult = 2,
		DurationSeconds = 900,
	},
	MoneyBoost2x = {
		Key = "MoneyBoost2x",
		Id = 0, -- Replace with Developer Product ID
		Kind = "Boost",
		BoostKind = "Money",
		Mult = 2,
		DurationSeconds = 900,
	},
	XpBoost2x = {
		Key = "XpBoost2x",
		Id = 0, -- Replace with Developer Product ID
		Kind = "Boost",
		BoostKind = "Xp",
		Mult = 2,
		DurationSeconds = 900,
	},
} :: { [string]: DevProductEntry }

function MonetizationConfig.GetProductById(productId: number): DevProductEntry?
	if typeof(productId) ~= "number" or productId <= 0 then
		return nil
	end
	for _, entry in pairs(MonetizationConfig.DeveloperProducts) do
		if entry.Id == productId then
			return entry
		end
	end
	return nil
end

return MonetizationConfig
