--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local NumberFormat = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("NumberFormat"))

local LeaderboardService = {}

local WRITE_DEBOUNCE_SECONDS = 5
local MAX_ROWS = 10
local MAX_SAFE_SCORE = 9007199254740991 -- 2^53 - 1 safe integer bound for OrderedDataStore
local UNAVAILABLE_TEXT = "Publish place to enable Global Leaderboards"

type BoardDef = {
	Key: string,
	StoreName: string,
	ModelName: string,
	Field: string,
	SkipZero: boolean,
}

local BOARDS: { BoardDef } = {
	{ Key = "TopMoney", StoreName = "LB_TopMoney_v1", ModelName = "Leaderboard_TopMoney", Field = "Money", SkipZero = false },
	{ Key = "LuckiestRoll", StoreName = "LB_LuckiestRoll_v1", ModelName = "Leaderboard_LuckiestRoll", Field = "BestLuckOneIn", SkipZero = true },
	{ Key = "MostEggs", StoreName = "LB_MostEggs_v1", ModelName = "Leaderboard_MostEggs", Field = "TotalEggsRolled", SkipZero = false },
}

local playerData: any = nil
local stores: { [string]: any } = {}
local nameCache: { [number]: string } = {}
local lastWriteAt: { [number]: number } = {}
local lastWrittenScores: { [number]: { [string]: number } } = {}

local okDs, dss = pcall(function()
	return game:GetService("DataStoreService")
end)
if okDs and dss then
	for _, board in ipairs(BOARDS) do
		local okStore, store = pcall(function()
			return (dss :: any):GetOrderedDataStore(board.StoreName)
		end)
		if okStore and store then
			stores[board.Key] = store
		end
	end
end

local function findChild(parent: any, name: string): any
	if parent and typeof(parent.FindFirstChild) == "function" then
		return parent:FindFirstChild(name)
	end
	return nil
end

local function resolvePlayerName(uid: number): string
	if uid <= 0 then
		return "Player " .. tostring(uid)
	end
	local cached = nameCache[uid]
	if cached then
		return cached
	end
	local ok, resolved = pcall(function()
		return Players:GetNameFromUserIdAsync(uid)
	end)
	if ok and typeof(resolved) == "string" and resolved ~= "" then
		nameCache[uid] = resolved
		return resolved
	end
	return "Player " .. tostring(uid)
end

local function setBoardUnavailable(statusLabel: any, rowsContainer: any)
	if statusLabel then
		statusLabel.Text = UNAVAILABLE_TEXT
		statusLabel.Visible = true
	end
	if rowsContainer then
		for rank = 1, MAX_ROWS do
			local row = findChild(rowsContainer, "Row_" .. tostring(rank))
			if row then
				row.Visible = false
			end
		end
	end
end

function LeaderboardService.Init(dataService: any)
	playerData = dataService
end

function LeaderboardService.ClearPlayer(player: Player)
	if not player or not player.UserId then
		return
	end
	local uid = player.UserId
	lastWriteAt[uid] = nil
	lastWrittenScores[uid] = nil
end

function LeaderboardService.FormatValue(boardKey: string, value: number): string
	if boardKey == "TopMoney" then
		return "$" .. NumberFormat.Format(value)
	elseif boardKey == "LuckiestRoll" then
		return "1 in " .. NumberFormat.Format(value)
	end
	return NumberFormat.Format(value)
end

function LeaderboardService.UpdatePlayerScores(player: Player, force: boolean?)
	if not player or not player.UserId or player.UserId <= 0 or not playerData then
		return
	end
	if typeof((player :: any).GetAttribute) == "function" and player:GetAttribute("DataLoadFailed") == true then
		return
	end
	local data = playerData.GetData(player)
	if not data then
		return
	end

	local uid = player.UserId
	local now = os.clock()
	if not force and lastWriteAt[uid] ~= nil and (now - lastWriteAt[uid]) < WRITE_DEBOUNCE_SECONDS then
		return
	end

	-- Snapshot only changed board scores before yielding on SetAsync so UnloadPlayer/ClearPlayer cannot race pending writes.
	local written = lastWrittenScores[uid]
	local pendingWrites: { { key: string, store: any, score: number, prevScore: number? } } = {}
	for _, board in ipairs(BOARDS) do
		local store = stores[board.Key]
		if store then
			local rawVal = data[board.Field]
			if typeof(rawVal) == "number" and rawVal == rawVal and math.abs(rawVal) ~= math.huge then
				local score = math.min(math.max(0, math.floor(rawVal)), MAX_SAFE_SCORE)
				if not (board.SkipZero and score <= 0) then
					local prevScore = if written then written[board.Key] else nil
					if prevScore == nil or prevScore ~= score then
						table.insert(pendingWrites, { key = board.Key, store = store, score = score, prevScore = prevScore })
					end
				end
			end
		end
	end

	if #pendingWrites == 0 then
		return
	end

	lastWriteAt[uid] = now
	if not written then
		written = {}
		lastWrittenScores[uid] = written
	end
	for _, item in ipairs(pendingWrites) do
		written[item.key] = item.score
	end

	local key = tostring(uid)
	for _, item in ipairs(pendingWrites) do
		local ok = pcall(function()
			item.store:SetAsync(key, item.score)
		end)
		if not ok and lastWrittenScores[uid] == written then
			written[item.key] = item.prevScore
		end
	end
end

function LeaderboardService.RefreshBoards()
	local leaderboardsFolder = findChild(Workspace, "Leaderboards")

	for _, board in ipairs(BOARDS) do
		local boardModel = findChild(leaderboardsFolder, board.ModelName)
		local boardScreen = findChild(boardModel, "BoardScreen")
		local boardGui = findChild(boardScreen, "BoardGui")
		if boardGui and boardScreen then
			boardGui.Adornee = boardScreen
		end
		local statusLabel = findChild(boardGui, "StatusLabel")
		local rowsContainer = findChild(boardGui, "RowsContainer")

		local store = stores[board.Key]
		if not store then
			setBoardUnavailable(statusLabel, rowsContainer)
			continue
		end

		local okPages, pages = pcall(function()
			return store:GetSortedAsync(false, MAX_ROWS)
		end)
		if not okPages or not pages then
			setBoardUnavailable(statusLabel, rowsContainer)
			continue
		end

		local okEntries, entries = pcall(function()
			return pages:GetCurrentPage()
		end)
		if not okEntries or typeof(entries) ~= "table" then
			setBoardUnavailable(statusLabel, rowsContainer)
			continue
		end

		if statusLabel then
			statusLabel.Visible = false
		end

		if rowsContainer then
			for rank = 1, MAX_ROWS do
				local row = findChild(rowsContainer, "Row_" .. tostring(rank))
				if row then
					local entry = entries[rank]
					if entry then
						local uid = tonumber(entry.key) or 0
						local value = tonumber(entry.value) or 0
						row.Visible = true

						local rankLabel = findChild(row, "RankLabel")
						if rankLabel then
							rankLabel.Text = "#" .. tostring(rank)
						end
						local avatarImg = findChild(row, "AvatarImage")
						if avatarImg then
							avatarImg.Image = if uid > 0
								then ("rbxthumb://type=AvatarHeadShot&id=%d&w=100&h=100"):format(uid)
								else ""
						end
						local playerNameLbl = findChild(row, "PlayerName")
						if playerNameLbl then
							playerNameLbl.Text = resolvePlayerName(uid)
						end
						local valueLabel = findChild(row, "ValueLabel")
						if valueLabel then
							valueLabel.Text = LeaderboardService.FormatValue(board.Key, value)
						end
					else
						row.Visible = false
					end
				end
			end
		end
	end
end

return LeaderboardService
