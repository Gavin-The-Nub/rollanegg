--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = ReplicatedStorage:WaitForChild("Config")
local RewardsConfig = require(Config:WaitForChild("RewardsConfig"))

local RewardService = {}
local playerData: any = nil
local getBaseIncomeFn: ((Player, any) -> number)? = nil
local sessionJoinTimes: { [number]: number } = {}
local sessionClaimedGifts: { [number]: { [number]: boolean } } = {}
local sessionOffline: { [number]: { amount: number, seconds: number } } = {}
local customTimeProvider: (() -> number)? = nil

local function nowEpoch(): number
	if customTimeProvider then
		return customTimeProvider()
	end
	return os.time()
end

function RewardService.Init(dataService: any, incomeFn: ((Player, any) -> number)?)
	playerData = dataService
	getBaseIncomeFn = incomeFn
end

function RewardService.SetTimeProvider(fn: (() -> number)?)
	customTimeProvider = fn
end

function RewardService.OnPlayerJoined(player: Player, offlineAmount: number?, offlineSeconds: number?)
	if not player then
		return
	end
	local uid = player.UserId
	sessionJoinTimes[uid] = nowEpoch()
	sessionClaimedGifts[uid] = {}
	sessionOffline[uid] = {
		amount = math.max(0, math.floor(offlineAmount or 0)),
		seconds = math.max(0, math.floor(offlineSeconds or 0)),
	}
end

function RewardService.ClearPlayer(player: Player)
	if not player then
		return
	end
	local uid = player.UserId
	sessionJoinTimes[uid] = nil
	sessionClaimedGifts[uid] = nil
	sessionOffline[uid] = nil
end

local function getPlotBaseIncome(player: Player, data: any): number
	if getBaseIncomeFn then
		return math.max(0, getBaseIncomeFn(player, data))
	end
	local perSec = 0
	for _, uid in pairs(data.PlacedPets or {}) do
		local pet = if data.PetInventory then data.PetInventory[uid] else nil
		if pet then
			perSec += pet.finalIncome or 0
		end
	end
	return perSec
end

local function applyBoost(data: any, boostSpec: any, now: number)
	if not boostSpec then
		return
	end
	if typeof(data.ActiveBoosts) ~= "table" then
		data.ActiveBoosts = { LuckMult = 1, LuckExpiresAt = 0, MoneyMult = 1, MoneyExpiresAt = 0, XpMult = 1, XpExpiresAt = 0 }
	end
	local multKey = boostSpec.Kind .. "Mult"
	local expKey = boostSpec.Kind .. "ExpiresAt"
	local curMult = data.ActiveBoosts[multKey] or 1
	local curExp = data.ActiveBoosts[expKey] or 0
	if curExp > now and curMult == boostSpec.Mult then
		data.ActiveBoosts[expKey] = curExp + boostSpec.DurationSeconds
	elseif curExp > now and curMult > boostSpec.Mult then
		-- Preserve stronger active multiplier and extend its remaining time proportionally
		local rem = curExp - now
		local bonus = math.floor(boostSpec.DurationSeconds * (boostSpec.Mult / curMult))
		data.ActiveBoosts[expKey] = now + rem + math.max(1, bonus)
	else
		data.ActiveBoosts[multKey] = boostSpec.Mult
		data.ActiveBoosts[expKey] = now + boostSpec.DurationSeconds
	end
end

local function applyLuckyThrows(data: any, ltSpec: any)
	if not ltSpec then
		return
	end
	if typeof(data.LuckyThrows) ~= "table" then
		data.LuckyThrows = { x10 = 0, x50 = 0 }
	end
	local key = ltSpec.Tier
	data.LuckyThrows[key] = (data.LuckyThrows[key] or 0) + ltSpec.Count
end

local function formatLuckyThrowsSummary(ltSpec: any): string
	local count = ltSpec.Count
	return ("%d Lucky Throw%s (%s)"):format(count, if count == 1 then "" else "s", ltSpec.Tier)
end

local function computeNextDailyDay(dailyState: any, now: number): number
	local lastClaim = dailyState.LastClaimTime or 0
	local streak = dailyState.StreakDay or 0
	if lastClaim <= 0 or (now - lastClaim) > RewardsConfig.DAILY_GRACE_SECONDS then
		return 1
	end
	return (streak % #RewardsConfig.DailyRewards) + 1
end

function RewardService.GetRewardState(player: Player): any
	if not player or not playerData then
		return nil
	end
	local data = playerData.GetData(player)
	if not data then
		return nil
	end
	local uid = player.UserId
	if not sessionJoinTimes[uid] then
		RewardService.OnPlayerJoined(player, 0, 0)
	end
	local now = nowEpoch()
	local joinTime = sessionJoinTimes[uid]
	local claimed = sessionClaimedGifts[uid] or {}
	local baseIncome = getPlotBaseIncome(player, data)

	local readyGifts = 0
	local giftSlots = {}
	for _, g in ipairs(RewardsConfig.FreeGifts) do
		local unlockAt = joinTime + g.UnlockSeconds
		local isClaimed = claimed[g.Slot] == true
		local isReady = (not isClaimed) and now >= unlockAt
		if isReady then
			readyGifts += 1
		end
		local cashAmount = if g.Cash then RewardsConfig.ComputeCashReward(g.Cash, baseIncome) else 0
		table.insert(giftSlots, {
			slot = g.Slot,
			unlockAt = unlockAt,
			remainingSeconds = math.max(0, unlockAt - now),
			claimed = isClaimed,
			ready = isReady,
			cashAmount = cashAmount,
		})
	end

	local daily = data.DailyReward or { StreakDay = 0, LastClaimTime = 0 }
	local lastClaim = daily.LastClaimTime or 0
	local nextDailyAt = if lastClaim > 0 then (lastClaim + RewardsConfig.DAILY_COOLDOWN_SECONDS) else 0
	local dailyReady = (lastClaim <= 0) or (now >= nextDailyAt)
	local nextDay = computeNextDailyDay(daily, now)

	local dailyCashByDay: { [number]: number } = {}
	for _, d in ipairs(RewardsConfig.DailyRewards) do
		if d.Cash then
			dailyCashByDay[d.Day] = RewardsConfig.ComputeCashReward(d.Cash, baseIncome)
		end
	end

	local claimableCount = readyGifts + (if dailyReady then 1 else 0)
	return {
		serverNow = now,
		joinTime = joinTime,
		claimableCount = claimableCount,
		readyGifts = readyGifts,
		gifts = giftSlots,
		dailyReady = dailyReady,
		dailyStreak = daily.StreakDay or 0,
		nextDailyDay = nextDay,
		nextDailyAt = nextDailyAt,
		dailyRemainingSeconds = if dailyReady then 0 else math.max(0, nextDailyAt - now),
		dailyCashByDay = dailyCashByDay,
		activeBoosts = data.ActiveBoosts,
		luckyThrows = data.LuckyThrows,
		offlineEarned = sessionOffline[uid] or { amount = 0, seconds = 0 },
	}
end

function RewardService.ClaimFreeGift(player: Player, slotIndex: any)
	if not player or not playerData then
		return { ok = false, error = "Service not initialized" }
	end
	if typeof(slotIndex) ~= "number" or slotIndex ~= slotIndex or math.floor(slotIndex) ~= slotIndex then
		return { ok = false, error = "Invalid gift slot" }
	end
	local giftCfg = RewardsConfig.FreeGifts[slotIndex]
	if not giftCfg then
		return { ok = false, error = "Unknown gift slot" }
	end
	local data = playerData.GetData(player)
	if not data then
		return { ok = false, error = "Profile not loaded" }
	end
	local uid = player.UserId
	if not sessionJoinTimes[uid] then
		RewardService.OnPlayerJoined(player, 0, 0)
	end
	local claimed = sessionClaimedGifts[uid]
	if claimed[slotIndex] then
		return { ok = false, error = "Gift already claimed" }
	end
	local now = nowEpoch()
	local unlockAt = sessionJoinTimes[uid] + giftCfg.UnlockSeconds
	if now < unlockAt then
		return { ok = false, error = "Gift is still locked" }
	end

	claimed[slotIndex] = true
	local parts: { string } = {}
	if giftCfg.Cash then
		local cash = RewardsConfig.ComputeCashReward(giftCfg.Cash, getPlotBaseIncome(player, data))
		data.Money = (data.Money or 0) + cash
		table.insert(parts, "$" .. tostring(cash))
	end
	if giftCfg.Boost then
		applyBoost(data, giftCfg.Boost, now)
		table.insert(parts, ("%dx %s"):format(giftCfg.Boost.Mult, giftCfg.Boost.Kind))
	end
	if giftCfg.LuckyThrows then
		applyLuckyThrows(data, giftCfg.LuckyThrows)
		table.insert(parts, formatLuckyThrowsSummary(giftCfg.LuckyThrows))
	end

	playerData.SyncPlayer(player)
	return {
		ok = true,
		slot = slotIndex,
		summary = table.concat(parts, " + "),
		state = RewardService.GetRewardState(player),
	}
end

function RewardService.ClaimDailyReward(player: Player)
	if not player or not playerData then
		return { ok = false, error = "Service not initialized" }
	end
	local data = playerData.GetData(player)
	if not data then
		return { ok = false, error = "Profile not loaded" }
	end
	if typeof(data.DailyReward) ~= "table" then
		data.DailyReward = { StreakDay = 0, LastClaimTime = 0 }
	end
	local now = nowEpoch()
	local lastClaim = data.DailyReward.LastClaimTime or 0
	if lastClaim > 0 and now < (lastClaim + RewardsConfig.DAILY_COOLDOWN_SECONDS) then
		return { ok = false, error = "Daily reward is on cooldown" }
	end

	local nextDay = computeNextDailyDay(data.DailyReward, now)
	local dayCfg = RewardsConfig.DailyRewards[nextDay]
	data.DailyReward.StreakDay = nextDay
	data.DailyReward.LastClaimTime = now

	local parts: { string } = {}
	if dayCfg.Cash then
		local cash = RewardsConfig.ComputeCashReward(dayCfg.Cash, getPlotBaseIncome(player, data))
		data.Money = (data.Money or 0) + cash
		table.insert(parts, "$" .. tostring(cash))
	end
	if dayCfg.Boosts then
		for _, b in ipairs(dayCfg.Boosts) do
			applyBoost(data, b, now)
			table.insert(parts, ("%dx %s"):format(b.Mult, b.Kind))
		end
	end
	if dayCfg.LuckyThrows then
		applyLuckyThrows(data, dayCfg.LuckyThrows)
		table.insert(parts, formatLuckyThrowsSummary(dayCfg.LuckyThrows))
	end

	playerData.SyncPlayer(player)
	return {
		ok = true,
		day = nextDay,
		summary = table.concat(parts, " + "),
		state = RewardService.GetRewardState(player),
	}
end

return RewardService
