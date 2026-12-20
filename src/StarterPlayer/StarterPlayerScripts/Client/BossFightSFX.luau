--!strict
-- Layered procedural SFX choreographer for Guardian Boss Fights.
-- Wraps ClientAudio.PlaySound using SoundsConfig entries (no raw asset IDs)
-- and provides a cancellable session so skipping silences queued delayed chimes.

local ClientAudio = require(script.Parent:WaitForChild("ClientAudio"))

local BossFightSFX = {}

export type SfxSession = {
	PlayUiLock: (self: SfxSession, barPos: number) -> (),
	PlayUiHitBonus: (self: SfxSession, bonus: string) -> (),
	PlayKoImpact: (self: SfxSession) -> (),
	PlayStaggerTick: (self: SfxSession, stepIndex: number) -> (),
	PlaySpiralRiser: (self: SfxSession) -> (),
	PlaySupernovaShatter: (self: SfxSession) -> (),
	PlayOrbBounce: (self: SfxSession, bounceIndex: number) -> (),
	PlayPetHatchBurst: (self: SfxSession) -> (),
	PlayPetUnlockFanfare: (self: SfxSession) -> (),
	PlayGateClearedFanfare: (self: SfxSession) -> (),
	PlayFireworkPop: (self: SfxSession) -> (),
	Cancel: (self: SfxSession) -> (),
}

function BossFightSFX.Create(): SfxSession
	local token = 0

	local function playDelayed(delaySec: number, soundName: string, vol: number, pitch: number)
		local myToken = token
		task.delay(delaySec, function()
			if token ~= myToken then
				return
			end
			ClientAudio.PlaySound(soundName, vol, pitch)
		end)
	end

	local session = {} :: SfxSession

	function session:PlayUiLock(barPos: number)
		local p = math.clamp(barPos, 0, 1)
		ClientAudio.PlaySound("EggWobble", 0.5, 0.9 + p * 0.45)
		if p >= 0.85 then
			ClientAudio.PlaySound("TapBonusAppear", 0.45, 1.55)
		end
	end

	function session:PlayUiHitBonus(bonus: string)
		if bonus == "perfect" then
			ClientAudio.PlaySound("BassHit", 0.82, 1.24)
			ClientAudio.PlaySound("TapBonusClaim", 0.72, 1.4)
			playDelayed(0.06, "RewardShine", 0.55, 1.35)
		elseif bonus == "great" then
			ClientAudio.PlaySound("BassHit", 0.68, 1.1)
			ClientAudio.PlaySound("TapBonusClaim", 0.55, 1.2)
		else
			ClientAudio.PlaySound("BassHit", 0.54, 0.95)
		end
	end

	function session:PlayKoImpact()
		ClientAudio.PlaySound("BassHit", 0.92, 0.78)
		ClientAudio.PlaySound("LandingHard", 0.78, 0.72)
	end

	function session:PlayStaggerTick(stepIndex: number)
		local pitchBoost = math.clamp(stepIndex, 1, 4) * 0.12
		ClientAudio.PlaySound("EggCrack", 0.65, 0.72 + pitchBoost)
		ClientAudio.PlaySound("EggWobble", 0.45, 0.95 + pitchBoost)
	end

	function session:PlaySpiralRiser()
		ClientAudio.PlaySound("EggRiser", 0.8, 1.05)
		ClientAudio.PlaySound("SpinWhoosh", 0.65, 1.15)
	end

	function session:PlaySupernovaShatter()
		ClientAudio.PlaySound("EggBurst", 0.95, 1.05)
		ClientAudio.PlaySound("BassHit", 0.82, 0.92)
		playDelayed(0.08, "CoinBurst", 0.65, 1.12)
	end

	function session:PlayOrbBounce(bounceIndex: number)
		local idx = math.clamp(bounceIndex, 1, 3)
		ClientAudio.PlaySound("LuckTick", 0.55, 1.0 + idx * 0.18)
		ClientAudio.PlaySound("TapBonusAppear", 0.48, 1.25 + idx * 0.2)
	end

	function session:PlayPetHatchBurst()
		ClientAudio.PlaySound("EggBurst", 0.88, 1.22)
		ClientAudio.PlaySound("RareReveal", 0.9, 1.0)
	end

	function session:PlayPetUnlockFanfare()
		ClientAudio.PlaySound("LevelUp", 0.92, 1.0)
		ClientAudio.PlaySound("Reveal", 0.75, 1.05)
		playDelayed(0.12, "RewardShine", 0.72, 1.05)
		playDelayed(0.26, "TapBonusClaim", 0.68, 1.25)
		playDelayed(0.42, "CoinBurst", 0.72, 1.15)
		playDelayed(0.58, "RewardShine", 0.8, 1.38)
	end

	function session:PlayGateClearedFanfare()
		ClientAudio.PlaySound("LevelUp", 0.82, 1.06)
		playDelayed(0.14, "RewardShine", 0.75, 1.18)
		playDelayed(0.30, "CoinBurst", 0.62, 1.22)
	end

	function session:PlayFireworkPop()
		ClientAudio.PlaySound("TapBonusAppear", 0.32, 1.35 + math.random() * 0.45)
		playDelayed(0.05, "XpTick", 0.24, 1.2 + math.random() * 0.35)
	end

	function session:Cancel()
		token += 1
	end

	return session
end

return BossFightSFX
