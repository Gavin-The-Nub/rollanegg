--!strict
local GuardianClashMath = {}

GuardianClashMath.MAX_TAPS_PER_SEC = 12
GuardianClashMath.TAP_BONUS_PER_TAP = 0.008

export type BlockResult = {
	blocked: boolean,
	areaIndex: number?,
	areaKey: string?,
	gateDistance: number?,
}

export type ClashResult = {
	won: boolean,
	finalRatio: number,
	clampedTaps: number,
	effectivePower: number,
}

function GuardianClashMath.FindBlockingBiome(
	areasList: { any },
	beatenGuardians: { [string]: boolean }?,
	targetDistance: number
): BlockResult
	local beaten = beatenGuardians or {}
	local count = #areasList
	for i = 1, count - 1 do
		local area = areasList[i]
		local gateDistance = area.StartDistance + area.Length
		if targetDistance >= gateDistance and beaten[area.Key] ~= true then
			return {
				blocked = true,
				areaIndex = i,
				areaKey = area.Key,
				gateDistance = gateDistance,
			}
		end
	end
	return { blocked = false }
end

function GuardianClashMath.EvaluateClash(
	playerPower: number,
	requiredPower: number,
	tapCount: number,
	clashDuration: number,
	clashMult: number
): ClashResult
	local safeDuration = math.max(1, clashDuration)
	local maxTaps = math.floor(GuardianClashMath.MAX_TAPS_PER_SEC * safeDuration)
	local clampedTaps = math.clamp(math.floor(tapCount or 0), 0, maxTaps)
	local safeReq = math.max(1, requiredPower)
	local effectivePower = math.max(0, playerPower)
		* (1 + math.max(0, clashMult or 0))
		* (1 + GuardianClashMath.TAP_BONUS_PER_TAP * clampedTaps)
	local ratio = effectivePower / safeReq
	return {
		won = effectivePower >= safeReq,
		finalRatio = ratio,
		clampedTaps = clampedTaps,
		effectivePower = effectivePower,
	}
end

GuardianClashMath.PLAYER_MAX_HP = 100
GuardianClashMath.BOSS_DAMAGE_PER_TURN = 34
GuardianClashMath.MAX_TURNS = 6

export type BattleStats = {
	playerMaxHp: number,
	bossMaxHp: number,
	effectivePower: number,
	baseAttack: number,
	bossDamage: number,
}

export type TurnInput = {
	bar: number,
	bonus: string,
}

export type TurnBattleResult = {
	won: boolean,
	playerHp: number,
	bossHp: number,
	playerMaxHp: number,
	bossMaxHp: number,
	turnsPlayed: number,
}

function GuardianClashMath.ComputeBattleStats(
	playerPower: number,
	requiredPower: number,
	clashMult: number?
): BattleStats
	local safeReq = math.max(1, requiredPower or 1)
	local effectivePower = math.max(0, playerPower or 0) * (1 + math.max(0, clashMult or 0))
	local bossMaxHp = math.max(50, math.floor(safeReq * 2.2 + 0.5))
	-- 0.74 lets 100% power + Perfect (1.5x) clear 2.2x boss HP in 2 turns (2.22x >= 2.2x)
	-- while <= 65% power (<= 2.16x over 3 turns) still cannot win.
	local baseAttack = math.max(1, effectivePower * 0.74)
	return {
		playerMaxHp = GuardianClashMath.PLAYER_MAX_HP,
		bossMaxHp = bossMaxHp,
		effectivePower = effectivePower,
		baseAttack = baseAttack,
		bossDamage = GuardianClashMath.BOSS_DAMAGE_PER_TURN,
	}
end

function GuardianClashMath.BarMultiplier(barPos: number): number
	if typeof(barPos) ~= "number" or barPos ~= barPos then
		return 0.45
	end
	local p = math.clamp(barPos, 0, 1)
	if p >= 0.85 then
		return 1.0
	end
	return 0.45 + 0.55 * (p / 0.85)
end

function GuardianClashMath.BonusMultiplier(bonus: string?): number
	if bonus == "perfect" then
		return 1.50
	elseif bonus == "great" then
		return 1.25
	end
	return 1.0
end

function GuardianClashMath.ComputeTurnDamage(baseAttack: number, barPos: number, bonus: string?): number
	local mult = GuardianClashMath.BarMultiplier(barPos) * GuardianClashMath.BonusMultiplier(bonus)
	return math.max(1, math.floor(math.max(1, baseAttack) * mult + 0.5))
end

function GuardianClashMath.SimulateTurnBattle(
	playerPower: number,
	requiredPower: number,
	clashMult: number?,
	turns: any
): TurnBattleResult
	local stats = GuardianClashMath.ComputeBattleStats(playerPower, requiredPower, clashMult)
	local playerHp = stats.playerMaxHp
	local bossHp = stats.bossMaxHp
	if typeof(turns) ~= "table" then
		return {
			won = false,
			playerHp = 0,
			bossHp = bossHp,
			playerMaxHp = stats.playerMaxHp,
			bossMaxHp = stats.bossMaxHp,
			turnsPlayed = 0,
		}
	end

	local count = math.min(#turns, GuardianClashMath.MAX_TURNS)
	local turnsPlayed = 0
	for i = 1, count do
		local entry = turns[i]
		if typeof(entry) ~= "table" then
			break
		end
		turnsPlayed += 1
		local barPos = if typeof(entry.bar) == "number" and entry.bar == entry.bar then math.clamp(entry.bar, 0, 1) else 0
		local bonus = if typeof(entry.bonus) == "string" then entry.bonus else "none"
		local dmg = GuardianClashMath.ComputeTurnDamage(stats.baseAttack, barPos, bonus)
		bossHp = math.max(0, bossHp - dmg)
		if bossHp <= 0 then
			return {
				won = true,
				playerHp = playerHp,
				bossHp = 0,
				playerMaxHp = stats.playerMaxHp,
				bossMaxHp = stats.bossMaxHp,
				turnsPlayed = turnsPlayed,
			}
		end

		playerHp = math.max(0, playerHp - stats.bossDamage)
		if playerHp <= 0 then
			return {
				won = false,
				playerHp = 0,
				bossHp = bossHp,
				playerMaxHp = stats.playerMaxHp,
				bossMaxHp = stats.bossMaxHp,
				turnsPlayed = turnsPlayed,
			}
		end
	end

	return {
		won = false,
		playerHp = playerHp,
		bossHp = bossHp,
		playerMaxHp = stats.playerMaxHp,
		bossMaxHp = stats.bossMaxHp,
		turnsPlayed = turnsPlayed,
	}
end

return GuardianClashMath
