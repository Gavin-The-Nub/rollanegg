--!strict
-- Sound library entries extracted from Throw Food For Animals.

export type SoundEntry = {
	SoundId: string,
	Volume: number,
	Pitch: number | { number }?,
}

local SoundsConfig = {}

SoundsConfig.Library = {
	CameraWhoosh = {
		SoundId = "rbxassetid://9126233950",
		Volume = 0.6,
		Pitch = { 0.95, 1.05 },
	},
	LevelUp = {
		SoundId = "rbxassetid://112485797063762",
		Volume = 0.9,
		Pitch = 1,
	},
	XpTick = {
		SoundId = "rbxassetid://140323850218372",
		Volume = 0.25,
		Pitch = { 1.1, 1.3 },
	},
	TapBonusAppear = {
		SoundId = "rbxassetid://113397864512278",
		Volume = 0.4,
		Pitch = { 1.6, 1.8 },
	},
	TapBonusClaim = {
		SoundId = "rbxassetid://96102213526905",
		Volume = 0.75,
		Pitch = 1.35,
	},
	TapBonusBurst = {
		SoundId = "rbxassetid://9118614058",
		Volume = 0.6,
		Pitch = { 1.7, 1.9 },
	},
	TapBonusXp = {
		SoundId = "rbxassetid://140323850218372",
		Volume = 0.4,
		Pitch = { 1.55, 1.7 },
	},
} :: { [string]: SoundEntry }

function SoundsConfig.Get(name: string): SoundEntry?
	return SoundsConfig.Library[name]
end

return SoundsConfig
