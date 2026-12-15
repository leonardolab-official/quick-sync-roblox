--!strict
--[[
	LeaderboardService.luau
	Drives the physical Retro 90s Green-Phosphor CRT Wall Board in Workspace.BreakRoomLobby.
	- Merges Global `OrderedDataStore` Top 8 records (polled gently every 60s within DataStore budgets)
	  with an instant **In-Server Live Session Cache** so new fastest clock-outs appear on the
	  CRT monitor immediately—even in offline Roblox Studio 4-player tests!
	- Cycles Monday -> Friday pages every 5.5s on the Break Room wall.
]]

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local LevelsConfig = require(Shared.Config.LevelsConfig)

export type RecordRow = {
	userId: number,
	name: string,
	timeSec: number,
}

local RECORD_BOARD_PREFIX = "QuickSync_FastestTenths_"
local MAX_ROWS = 8
local PAGE_CYCLE_SEC = 5.5
local CLOUD_REFRESH_SEC = 65.0

local LeaderboardService = {}

local recordsByDay: { [string]: { RecordRow } } = {}
local nameCache: { [number]: string } = {}
local currentPageDayIndex = 1

for _, lvl in ipairs(LevelsConfig.List) do
	recordsByDay[lvl.id] = {}
end

local function resolvePlayerName(userId: number, fallback: string?): string
	if nameCache[userId] then
		return nameCache[userId]
	end
	local online = Players:GetPlayerByUserId(userId)
	if online then
		nameCache[userId] = online.DisplayName
		return online.DisplayName
	end
	if userId <= 0 then
		-- Roblox Studio Local Server test players have negative UserIds (-1, -2, -3, -4)
		local studioName = fallback or `Player{math.abs(userId)}`
		nameCache[userId] = studioName
		return studioName
	end
	local ok, fetched = pcall(function()
		return Players:GetNameFromUserIdAsync(userId)
	end)
	local finalName = if (ok and typeof(fetched) == "string" and fetched ~= "")
		then fetched
		else (fallback or `Employee#{userId}`)
	nameCache[userId] = finalName
	return finalName
end

local function upsertDayRecord(dayId: string, userId: number, displayName: string, timeSec: number)
	local list = recordsByDay[dayId]
	if not list then
		list = {}
		recordsByDay[dayId] = list
	end
	nameCache[userId] = displayName

	local updated = false
	for _, row in ipairs(list) do
		if row.userId == userId then
			if timeSec < row.timeSec then
				row.timeSec = timeSec
				row.name = displayName
			end
			updated = true
			break
		end
	end
	if not updated then
		table.insert(list, {
			userId = userId,
			name = displayName,
			timeSec = timeSec,
		})
	end

	table.sort(list, function(a, b)
		return a.timeSec < b.timeSec
	end)
	while #list > MAX_ROWS do
		table.remove(list)
	end
end

local function ensureCrtScreenLabels(): (TextLabel?, TextLabel?)
	local lobby = workspace:FindFirstChild("BreakRoomLobby")
	if not lobby then
		return nil, nil
	end

	local screenPart = lobby:FindFirstChild("CrtLeaderboardScreen")
	if not screenPart then
		-- Upgrade or attach right below CrtLeaderboardHeader if an older map was persisted
		local part = Instance.new("Part")
		part.Name = "CrtLeaderboardScreen"
		part.Anchored = true
		part.CanCollide = false
		part.CanQuery = false
		part.CastShadow = false
		part.Size = Vector3.new(26.0, 4.4, 0.35)
		part.Position = Vector3.new(46.0, 2.35, -37.15)
		part.Color = Color3.fromHex("#0B1114")
		part.Material = Enum.Material.SmoothPlastic
		part.Parent = lobby
		screenPart = part
	end

	if not screenPart:IsA("BasePart") then
		return nil, nil
	end

	-- Back face points toward +Z (directly facing Lobby players & Tactical Camera!)
	local sg = screenPart:FindFirstChild("CrtGui")
	if not sg then
		local newSg = Instance.new("SurfaceGui")
		newSg.Name = "CrtGui"
		newSg.Face = Enum.NormalId.Back
		newSg.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		newSg.PixelsPerStud = 32
		newSg.Parent = screenPart

		local border = Instance.new("Frame")
		border.Name = "TerminalFrame"
		border.Size = UDim2.fromScale(1, 1)
		border.BackgroundColor3 = Color3.fromHex("#091013")
		border.BorderSizePixel = 3
		border.BorderColor3 = Color3.fromHex("#3A424A")
		border.Parent = newSg

		local header = Instance.new("TextLabel")
		header.Name = "DayHeader"
		header.Position = UDim2.fromOffset(14, 6)
		header.Size = UDim2.new(1, -28, 0, 26)
		header.BackgroundColor3 = Color3.fromHex("#13281C")
		header.BorderSizePixel = 0
		header.Font = Enum.Font.Code
		header.TextSize = 19
		header.TextColor3 = Color3.fromHex("#7ED321")
		header.TextXAlignment = Enum.TextXAlignment.Left
		header.Text = "  [1/5] MONDAY · CLEAN BREAK — TOP CLOCK-OUTS"
		header.Parent = border

		local body = Instance.new("TextLabel")
		body.Name = "RowsBody"
		body.Position = UDim2.fromOffset(18, 36)
		body.Size = UDim2.new(1, -36, 1, -42)
		body.BackgroundTransparency = 1
		body.Font = Enum.Font.Code
		body.TextSize = 16
		body.TextColor3 = Color3.fromHex("#99F24E")
		body.TextXAlignment = Enum.TextXAlignment.Left
		body.TextYAlignment = Enum.TextYAlignment.Top
		body.Text = ""
		body.Parent = border

		sg = newSg
	end

	local frame = sg:FindFirstChild("TerminalFrame")
	local headerLbl = if frame then frame:FindFirstChild("DayHeader") else nil
	local bodyLbl = if frame then frame:FindFirstChild("RowsBody") else nil
	if headerLbl and headerLbl:IsA("TextLabel") and bodyLbl and bodyLbl:IsA("TextLabel") then
		return headerLbl, bodyLbl
	end
	return nil, nil
end

function LeaderboardService.renderCurrentPage()
	local headerLbl, bodyLbl = ensureCrtScreenLabels()
	if not headerLbl or not bodyLbl then
		return
	end

	local lvl = LevelsConfig.List[currentPageDayIndex] or LevelsConfig.List[1]
	headerLbl.Text = string.format(
		"  [%d/%d] %s · %s (GOLD <= %ds)",
		lvl.index,
		#LevelsConfig.List,
		string.upper(lvl.dayEn),
		string.upper(lvl.headlineEn),
		lvl.goldSec
	)

	local list = recordsByDay[lvl.id] or {}
	if #list == 0 then
		bodyLbl.Text = "\n  NO VERIFIED ESCAPES LOGGED YET — BE THE FIRST OUT AT 18:00!"
		return
	end

	-- Render two crisp 4-row columns on the wide 26-stud CRT screen
	local colLeft: { string } = {}
	local colRight: { string } = {}
	for rank = 1, MAX_ROWS do
		local row = list[rank]
		if row then
			local medalTag = if row.timeSec <= lvl.goldSec then "★" else " "
			local formatted = string.format("#%d %s %-13s 18:00:%04.1f", rank, medalTag, string.sub(row.name, 1, 13), row.timeSec)
			if rank <= 4 then
				table.insert(colLeft, formatted)
			else
				table.insert(colRight, formatted)
			end
		end
	end

	local combined: { string } = {}
	for r = 1, 4 do
		local leftStr = colLeft[r] or ""
		local rightStr = colRight[r] or ""
		if rightStr ~= "" then
			table.insert(combined, string.format("%-34s   %s", leftStr, rightStr))
		elseif leftStr ~= "" then
			table.insert(combined, leftStr)
		end
	end

	bodyLbl.Text = table.concat(combined, "\n")
end

function LeaderboardService.recordLiveEscape(player: Player, dayId: string, elapsedSec: number)
	upsertDayRecord(dayId, player.UserId, player.DisplayName, elapsedSec)
	local currentLvl = LevelsConfig.List[currentPageDayIndex]
	if currentLvl and currentLvl.id == dayId then
		LeaderboardService.renderCurrentPage()
	end
end

local function refreshFromOrderedDataStores()
	for _, lvl in ipairs(LevelsConfig.List) do
		local ok, pages = pcall(function()
			local ods = DataStoreService:GetOrderedDataStore(`{RECORD_BOARD_PREFIX}{lvl.id}`)
			return ods:GetSortedAsync(true, MAX_ROWS)
		end)
		if ok and pages then
			local pageOk, entries = pcall(function()
				return pages:GetCurrentPage()
			end)
			if pageOk and typeof(entries) == "table" then
				for _, item in ipairs(entries) do
					local rawKey = tostring(item.key or "")
					local uidStr = string.match(rawKey, "^u_(-?%d+)$")
					local uid = tonumber(uidStr)
					local tenths = tonumber(item.value)
					if uid and tenths and tenths > 0 then
						local pName = resolvePlayerName(uid, nil)
						upsertDayRecord(lvl.id, uid, pName, tenths / 10.0)
					end
				end
			end
		end
		task.wait(1.2) -- Stagger queries gently across days
	end
	LeaderboardService.renderCurrentPage()
end

function LeaderboardService.init()
	LeaderboardService.renderCurrentPage()

	-- Cycle Mon -> Fri CRT page every 5.5s
	task.spawn(function()
		while true do
			task.wait(PAGE_CYCLE_SEC)
			currentPageDayIndex = (currentPageDayIndex % #LevelsConfig.List) + 1
			LeaderboardService.renderCurrentPage()
		end
	end)

	-- Periodic background OrderedDataStore sync
	task.spawn(function()
		task.wait(2.0)
		while true do
			refreshFromOrderedDataStores()
			task.wait(CLOUD_REFRESH_SEC)
		end
	end)
end

return table.freeze(LeaderboardService)
