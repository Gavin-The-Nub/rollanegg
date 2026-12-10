--!strict
export type CashSpec = {
	BaseMin: number,
	IncomeSeconds: number,
}

export type BoostSpec = {
	Kind: "Luck" | "Money" | "Xp",
	Mult: number,
	DurationSeconds: number,
}

export type LuckyThrowSpec = {
	Tier: "x10" | "x50",
	Count: number,
}

export type GiftEntry = {
	Slot: number,
	UnlockSeconds: number,
	IconType: "Cash" | "Luck" | "Money" | "Xp" | "LuckyThrow",
	Label: string,
	Cash: CashSpec?,
	Boost: BoostSpec?,
	LuckyThrows: LuckyThrowSpec?,
}

export type DailyEntry = {
	Day: number,
	IconType: "Cash" | "Luck" | "Money" | "Xp" | "LuckyThrow" | "Mega",
	Label: string,
	Cash: CashSpec?,
	Boosts: { BoostSpec }?,
	LuckyThrows: LuckyThrowSpec?,
}

local RewardsConfig = {}

RewardsConfig.DAILY_COOLDOWN_SECONDS = 86400
RewardsConfig.DAILY_GRACE_SECONDS = 172800

RewardsConfig.FreeGifts = {
	{
		Slot = 1,
		UnlockSeconds = 0,
		IconType = "Cash",
		Label = "$1K",
		Cash = { BaseMin = 1000, IncomeSeconds = 60 },
	},
	{
		Slot = 2,
		UnlockSeconds = 120,
		IconType = "Luck",
		Label = "2x Luck 3 min",
		Boost = { Kind = "Luck", Mult = 2, DurationSeconds = 180 },
	},
	{
		Slot = 3,
		UnlockSeconds = 240,
		IconType = "Cash",
		Label = "$1.6K",
		Cash = { BaseMin = 1600, IncomeSeconds = 120 },
	},
	{
		Slot = 4,
		UnlockSeconds = 420,
		IconType = "Money",
		Label = "2x Money 5 min",
		Boost = { Kind = "Money", Mult = 2, DurationSeconds = 300 },
	},
	{
		Slot = 5,
		UnlockSeconds = 660,
		IconType = "Xp",
		Label = "2x XP 5 min",
		Boost = { Kind = "Xp", Mult = 2, DurationSeconds = 300 },
	},
	{
		Slot = 6,
		UnlockSeconds = 840,
		IconType = "Cash",
		Label = "$5K",
		Cash = { BaseMin = 5000, IncomeSeconds = 300 },
	},
	{
		Slot = 7,
		UnlockSeconds = 1140,
		IconType = "LuckyThrow",
		Label = "Lucky Throw (10x Luck)",
		LuckyThrows = { Tier = "x10", Count = 1 },
	},
	{
		Slot = 8,
		UnlockSeconds = 1740,
		IconType = "Money",
		Label = "2x Money 10 min\n2 Lucky Throws (10x)",
		Boost = { Kind = "Money", Mult = 2, DurationSeconds = 600 },
		LuckyThrows = { Tier = "x10", Count = 2 },
	},
} :: { GiftEntry }

RewardsConfig.DailyRewards = {
	{
		Day = 1,
		IconType = "Cash",
		Label = "$2.5K",
		Cash = { BaseMin = 2500, IncomeSeconds = 180 },
	},
	{
		Day = 2,
		IconType = "Luck",
		Label = "2x Luck 5 min",
		Boosts = {
			{ Kind = "Luck", Mult = 2, DurationSeconds = 300 },
		},
	},
	{
		Day = 3,
		IconType = "LuckyThrow",
		Label = "$6K\n2 Lucky Throws (10x)",
		Cash = { BaseMin = 6000, IncomeSeconds = 360 },
		LuckyThrows = { Tier = "x10", Count = 2 },
	},
	{
		Day = 4,
		IconType = "Xp",
		Label = "2x XP 10 min",
		Boosts = {
			{ Kind = "Xp", Mult = 2, DurationSeconds = 600 },
		},
	},
	{
		Day = 5,
		IconType = "Luck",
		Label = "5x Luck 5 min",
		Boosts = {
			{ Kind = "Luck", Mult = 5, DurationSeconds = 300 },
		},
	},
	{
		Day = 6,
		IconType = "LuckyThrow",
		Label = "$15K\n2 Lucky Throws (50x)",
		Cash = { BaseMin = 15000, IncomeSeconds = 720 },
		LuckyThrows = { Tier = "x50", Count = 2 },
	},
	{
		Day = 7,
		IconType = "Mega",
		Label = "$40K\n5x Luck 15 min\n2x Money 15 min\n3 Lucky Throws (50x)",
		Cash = { BaseMin = 40000, IncomeSeconds = 1200 },
		Boosts = {
			{ Kind = "Luck", Mult = 5, DurationSeconds = 900 },
			{ Kind = "Money", Mult = 2, DurationSeconds = 900 },
		},
		LuckyThrows = { Tier = "x50", Count = 3 },
	},
} :: { DailyEntry }

function RewardsConfig.ComputeCashReward(spec: CashSpec, plotIncomePerSec: number?): number
	local income = math.max(0, tonumber(plotIncomePerSec) or 0)
	return math.max(spec.BaseMin, math.floor(income * spec.IncomeSeconds + 0.5))
end

return RewardsConfig
