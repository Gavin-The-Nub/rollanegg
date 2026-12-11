--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")

local Config = ReplicatedStorage:WaitForChild("Config")
local SoundsConfig = require(Config:WaitForChild("SoundsConfig"))
local ClientState = require(script.Parent:WaitForChild("ClientState"))

local BASE_BGM_VOLUME = 0.22

local ClientAudio = {}

local function getSettings(): { [string]: any }?
	local data = ClientState.Data
	if typeof(data) == "table" and typeof(data.Settings) == "table" then
		return data.Settings
	end
	return nil
end

function ClientAudio.GetMusicVolume(): number
	local s = getSettings()
	if not s then
		return BASE_BGM_VOLUME
	end
	if s.MusicEnabled == false then
		return 0
	end
	local pct = math.clamp(tonumber(s.MusicVolume) or 100, 0, 100) / 100
	return BASE_BGM_VOLUME * pct
end

function ClientAudio.GetSoundsMultiplier(): number
	local s = getSettings()
	if not s then
		return 1
	end
	if s.SoundsEnabled == false then
		return 0
	end
	return math.clamp(tonumber(s.SoundsVolume) or 100, 0, 100) / 100
end

function ClientAudio.ApplyMusicVolume()
	local musicFolder = ReplicatedStorage:FindFirstChild("Music")
	local bgm = if musicFolder then musicFolder:FindFirstChild("Music") else nil
	if bgm and bgm:IsA("Sound") then
		bgm.Volume = ClientAudio.GetMusicVolume()
	end
end

function ClientAudio.PlaySound(name: string, volumeOverride: number?, pitchOverride: number?)
	local mult = ClientAudio.GetSoundsMultiplier()
	if mult <= 0 then
		return
	end
	local entry = SoundsConfig.Get(name)
	if not entry then
		return
	end
	local snd = Instance.new("Sound")
	snd.Name = "SFX_" .. name
	snd.SoundId = entry.SoundId
	snd.Volume = (volumeOverride or entry.Volume) * mult
	local pitch = pitchOverride
	if not pitch then
		if typeof(entry.Pitch) == "table" then
			local lo = entry.Pitch[1] or 1
			local hi = entry.Pitch[2] or lo
			pitch = lo + math.random() * (hi - lo)
		elseif typeof(entry.Pitch) == "number" then
			pitch = entry.Pitch
		else
			pitch = 1
		end
	end
	snd.PlaybackSpeed = pitch :: number
	snd.Parent = SoundService
	snd.Ended:Once(function()
		if snd.Parent then
			snd:Destroy()
		end
	end)
	snd:Play()
	task.delay(6, function()
		if snd.Parent then
			snd:Destroy()
		end
	end)
end

return ClientAudio
