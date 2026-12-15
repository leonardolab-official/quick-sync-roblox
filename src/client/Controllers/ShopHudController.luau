--!strict
--[[
	ShopHudController.luau
	Win95 `PAYCHECK.EXE` Cosmetics, 3D Cubicle Decor, Daily/Weekly Shift Challenges,
	Roblox BadgeService Milestones, Robux Gamepasses, Chaos Mutator & 8-Bot Host UI
	+ Break Room / Podium Office Emote Launcher (`[G]` key & touch dropdown).
	- Uses `Enum.ScreenInsets.CoreUISafeInsets` (`DisplayOrder = 7`) and sits in the top-left
	  safe zone ONLY during Break Room Lobby / Podium / Post-Escape Spectator states so the
	  mobile left-thumbstick and active-race Stealth HUD are 100% unobstructed.
	- Auto-scales cleanly on narrow portrait mobile viewports (`< 520px`).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local ChallengesConfig = require(Shared.Config.ChallengesConfig)
local LevelsConfig = require(Shared.Config.LevelsConfig)
local Remotes = require(Shared.Core.Remotes)
local ShopConfig = require(Shared.Config.ShopConfig)

local AudioLightingController = require(script.Parent.AudioLightingController)
local ClientState = require(script.Parent.ClientState)

local LocalPlayer = Players.LocalPlayer

type TabId = "ties" | "throwables" | "cubicle" | "victory" | "tasks" | "badges" | "passes" | "chaos"

local WIN_FACE = Color3.fromHex("#C0C0C0")
local WIN_FIELD = Color3.fromHex("#FFFFFF")
local WIN_NOTE = Color3.fromHex("#FFFFE1")
local WIN_NAVY = Color3.fromHex("#000080")
local WIN_GREEN = Color3.fromHex("#137333")
local WIN_READY = Color3.fromHex("#8CE99A")
local WIN_GOLD = Color3.fromHex("#FFE14A")
local WIN_DARK = Color3.fromHex("#0A0A0A")
local WIN_MUTED = Color3.fromHex("#9AA2AA")

local CHAOS_ORDER = { "standard", "mugMayhem", "nightShift", "crunchTime", "overtimePanic" }

local ShopHudController = {}

local activeTab: TabId = "ties"
local selectedEmoteId = "fake_typing"
local emoteMenuOpen = false
local wasNearKiosk = false
local rebuildListFn: (() -> ())? = nil

local function styleWin95Box(frame: GuiObject, bg: Color3?, thickness: number?)
	frame.BackgroundColor3 = bg or WIN_FACE
	frame.BorderSizePixel = 0
	local stroke = Instance.new("UIStroke")
	stroke.Color = WIN_DARK
	stroke.Thickness = thickness or 2
	stroke.Parent = frame
end

local function isEquippedItem(item: ShopConfig.ShopItemDef): boolean
	local eq = ClientState.shop.equipped
	if item.category == "ties" then
		return eq.tieId == item.id
	elseif item.category == "throwables" then
		return eq.throwableSkinId == item.id
	elseif item.category == "cubicle" then
		return eq.cubicleDecorId == item.id
	elseif item.category == "victory" then
		return eq.victoryId == item.id
	end
	return false
end

local function isOwnedItem(item: ShopConfig.ShopItemDef): boolean
	if ClientState.shop.ownedItems[item.id] == true then
		return true
	end
	if item.requiresPassId and ClientState.shop.ownedPasses[item.requiresPassId] == true then
		return true
	end
	return false
end

local function canUseLobbySocialTools(): boolean
	local inActiveRace = (
		ClientState.phase == "SeatedIntro"
		or ClientState.phase == "Racing"
		or ClientState.phase == "SoloTrial"
	) and ClientState.isActiveRacer and not ClientState.isEscaped
	return not inActiveRace
end

local function countReadyChallenges(): number
	local chState = ClientState.challenges
	local count = 0
	for _, c in ipairs(ChallengesConfig.getActiveDailyChallenges(chState.dayBucket)) do
		if not chState.dailyClaimed[c.id] and (chState.dailyProgress[c.id] or 0) >= c.target then
			count += 1
		end
	end
	for _, c in ipairs(ChallengesConfig.getActiveWeeklyChallenges(chState.weekBucket)) do
		if not chState.weeklyClaimed[c.id] and (chState.weeklyProgress[c.id] or 0) >= c.target then
			count += 1
		end
	end
	return count
end

function ShopHudController.refresh()
	if rebuildListFn then
		rebuildListFn()
	end
end

function ShopHudController.triggerQuickEmote(emoteId: string?)
	if not canUseLobbySocialTools() then
		return
	end
	local id = emoteId or selectedEmoteId
	local em = ShopConfig.EmoteById[id]
	if not em then
		return
	end
	if em.requiresPass and not ClientState.shop.ownedPasses["emote_wheel"] then
		activeTab = "passes"
		ClientState.shopWindowOpen = true
		ShopHudController.refresh()
		return
	end
	selectedEmoteId = em.id
	AudioLightingController.playUiSfx("crouch")
	Remotes.Reliable("ShopActionReq"):FireServer("PlayEmote", em.id)
end

function ShopHudController.init()
	local playerGui = LocalPlayer:WaitForChild("PlayerGui")
	local isZh = (ClientState.locale == "zh-HK")

	local shopGui = Instance.new("ScreenGui")
	shopGui.Name = "QS_Win95ShopGui"
	shopGui.ResetOnSpawn = false
	shopGui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	shopGui.DisplayOrder = 7
	shopGui.Parent = playerGui

	-- 1. Compact 2x2 Top-Left Lobby / Spectator Launcher Grid (portrait-safe & thumbstick-clear!)
	local launcherBar = Instance.new("Frame")
	launcherBar.Name = "LobbyShopLauncher"
	launcherBar.Position = UDim2.fromOffset(10, 8)
	launcherBar.Size = UDim2.fromOffset(224, 62)
	launcherBar.BackgroundTransparency = 1
	launcherBar.Parent = shopGui

	local shopToggleBtn = Instance.new("TextButton")
	shopToggleBtn.Name = "OpenShopBtn"
	shopToggleBtn.Size = UDim2.fromOffset(122, 28)
	styleWin95Box(shopToggleBtn, WIN_GOLD, 2)
	shopToggleBtn.Font = Enum.Font.GothamBlack
	shopToggleBtn.TextSize = 11
	shopToggleBtn.TextColor3 = WIN_DARK
	shopToggleBtn.Text = if isZh then "商店 $150" else "SHOP $150"
	shopToggleBtn.Parent = launcherBar

	local tasksQuickBtn = Instance.new("TextButton")
	tasksQuickBtn.Name = "TasksBtn"
	tasksQuickBtn.Position = UDim2.fromOffset(128, 0)
	tasksQuickBtn.Size = UDim2.fromOffset(96, 28)
	styleWin95Box(tasksQuickBtn, WIN_NOTE, 2)
	tasksQuickBtn.Font = Enum.Font.GothamBlack
	tasksQuickBtn.TextSize = 11
	tasksQuickBtn.TextColor3 = WIN_DARK
	tasksQuickBtn.Text = if isZh then "任務 · 獎章" else "TASKS"
	tasksQuickBtn.Parent = launcherBar

	local emoteToggleBtn = Instance.new("TextButton")
	emoteToggleBtn.Name = "EmoteMenuBtn"
	emoteToggleBtn.Position = UDim2.fromOffset(0, 33)
	emoteToggleBtn.Size = UDim2.fromOffset(122, 28)
	styleWin95Box(emoteToggleBtn, WIN_FACE, 2)
	emoteToggleBtn.Font = Enum.Font.GothamBlack
	emoteToggleBtn.TextSize = 11
	emoteToggleBtn.TextColor3 = WIN_DARK
	emoteToggleBtn.Text = if isZh then "扮工動作 [G]" else "EMOTE [G]"
	emoteToggleBtn.Parent = launcherBar

	local chaosQuickBtn = Instance.new("TextButton")
	chaosQuickBtn.Name = "ChaosHostBtn"
	chaosQuickBtn.Position = UDim2.fromOffset(128, 33)
	chaosQuickBtn.Size = UDim2.fromOffset(96, 28)
	styleWin95Box(chaosQuickBtn, Color3.fromHex("#FFD6D6"), 2)
	chaosQuickBtn.Font = Enum.Font.GothamBlack
	chaosQuickBtn.TextSize = 11
	chaosQuickBtn.TextColor3 = WIN_DARK
	chaosQuickBtn.Text = if isZh then "混亂 · AI" else "CHAOS / AI"
	chaosQuickBtn.Parent = launcherBar

	-- Quick 4-Emote Dropdown Menu under EMOTE [G]
	local emoteDropdown = Instance.new("Frame")
	emoteDropdown.Name = "EmoteDropdown"
	emoteDropdown.Position = UDim2.fromOffset(10, 74)
	emoteDropdown.Size = UDim2.fromOffset(182, 134)
	styleWin95Box(emoteDropdown, WIN_FACE, 2)
	emoteDropdown.Visible = false
	emoteDropdown.Parent = shopGui

	local emoteButtons: { [string]: TextButton } = {}
	for idx, em in ipairs(ShopConfig.Emotes) do
		local eb = Instance.new("TextButton")
		eb.Position = UDim2.fromOffset(5, 5 + (idx - 1) * 31)
		eb.Size = UDim2.new(1, -10, 0, 27)
		eb.BackgroundColor3 = WIN_FIELD
		eb.BorderSizePixel = 1
		eb.BorderColor3 = WIN_DARK
		eb.Font = Enum.Font.GothamBold
		eb.TextSize = 11
		eb.TextColor3 = WIN_DARK
		eb.TextXAlignment = Enum.TextXAlignment.Left
		eb.Parent = emoteDropdown
		emoteButtons[em.id] = eb

		eb.Activated:Connect(function()
			emoteMenuOpen = false
			emoteDropdown.Visible = false
			ShopHudController.triggerQuickEmote(em.id)
		end)
	end

	-- 2. Main Win95 `PAYCHECK.EXE` 8-Tab Window
	local shopWin = Instance.new("Frame")
	shopWin.Name = "PaycheckShopWindow"
	shopWin.AnchorPoint = Vector2.new(0.5, 0.5)
	shopWin.Position = UDim2.fromScale(0.5, 0.53)
	shopWin.Size = UDim2.fromOffset(508, 344)
	styleWin95Box(shopWin, WIN_FACE, 2)
	shopWin.Visible = false
	shopWin.Parent = shopGui

	local winScale = Instance.new("UIScale")
	winScale.Scale = 1.0
	winScale.Parent = shopWin

	local titleBar = Instance.new("Frame")
	titleBar.Position = UDim2.fromOffset(3, 3)
	titleBar.Size = UDim2.new(1, -6, 0, 24)
	titleBar.BackgroundColor3 = WIN_NAVY
	titleBar.BorderSizePixel = 0
	titleBar.Parent = shopWin

	local titleLbl = Instance.new("TextLabel")
	titleLbl.Position = UDim2.fromOffset(8, 0)
	titleLbl.Size = UDim2.new(1, -140, 1, 0)
	titleLbl.BackgroundTransparency = 1
	titleLbl.Font = Enum.Font.GothamBold
	titleLbl.TextSize = 12
	titleLbl.TextColor3 = Color3.new(1, 1, 1)
	titleLbl.TextXAlignment = Enum.TextXAlignment.Left
	titleLbl.Text = if isZh
		then "PAYCHECK.EXE — 福利部 · 任務獎章 · AI 及混亂主持"
		else "PAYCHECK.EXE — SHOP, CHALLENGES, BADGES & HOST"
	titleLbl.Parent = titleBar

	local balanceBadge = Instance.new("TextLabel")
	balanceBadge.AnchorPoint = Vector2.new(1, 0.5)
	balanceBadge.Position = UDim2.new(1, -28, 0.5, 0)
	balanceBadge.Size = UDim2.fromOffset(96, 18)
	balanceBadge.BackgroundColor3 = WIN_NOTE
	balanceBadge.BorderSizePixel = 1
	balanceBadge.BorderColor3 = WIN_DARK
	balanceBadge.Font = Enum.Font.GothamBlack
	balanceBadge.TextSize = 11
	balanceBadge.TextColor3 = WIN_GREEN
	balanceBadge.Text = "$150"
	balanceBadge.Parent = titleBar

	local closeBtn = Instance.new("TextButton")
	closeBtn.AnchorPoint = Vector2.new(1, 0.5)
	closeBtn.Position = UDim2.new(1, -3, 0.5, 0)
	closeBtn.Size = UDim2.fromOffset(20, 18)
	closeBtn.BackgroundColor3 = WIN_FACE
	closeBtn.BorderSizePixel = 1
	closeBtn.BorderColor3 = WIN_DARK
	closeBtn.Font = Enum.Font.GothamBlack
	closeBtn.TextSize = 11
	closeBtn.TextColor3 = WIN_DARK
	closeBtn.Text = "X"
	closeBtn.Parent = titleBar

	closeBtn.Activated:Connect(function()
		ClientState.shopWindowOpen = false
	end)

	-- 8 Category Tabs
	local tabDefs: { { id: TabId, en: string, zh: string } } = {
		{ id = "ties", en = "Ties", zh = "領呔" },
		{ id = "throwables", en = "Skins", zh = "暗器" },
		{ id = "cubicle", en = "Cubicle", zh = "辦公枱" },
		{ id = "victory", en = "Victory", zh = "勝利" },
		{ id = "tasks", en = "Tasks", zh = "任務" },
		{ id = "badges", en = "Badges", zh = "獎章" },
		{ id = "passes", en = "VIP", zh = "通行證" },
		{ id = "chaos", en = "Chaos", zh = "混亂" },
	}

	local tabRow = Instance.new("Frame")
	tabRow.Position = UDim2.fromOffset(6, 31)
	tabRow.Size = UDim2.new(1, -12, 0, 26)
	tabRow.BackgroundTransparency = 1
	tabRow.Parent = shopWin

	local tabButtons: { [TabId]: TextButton } = {} :: any
	local tabW = math.floor((496 - 7 * 2) / 8)
	for idx, td in ipairs(tabDefs) do
		local tb = Instance.new("TextButton")
		tb.Position = UDim2.fromOffset((idx - 1) * (tabW + 2), 0)
		tb.Size = UDim2.fromOffset(tabW, 26)
		tb.BackgroundColor3 = WIN_FACE
		tb.BorderSizePixel = 1
		tb.BorderColor3 = WIN_DARK
		tb.Font = Enum.Font.GothamBold
		tb.TextSize = 10
		tb.TextColor3 = WIN_DARK
		tb.Text = if isZh then td.zh else td.en
		tb.Parent = tabRow
		tabButtons[td.id] = tb

		tb.Activated:Connect(function()
			activeTab = td.id
			AudioLightingController.playUiSfx("uiClick")
			ShopHudController.refresh()
		end)
	end

	-- Scrollable Catalog Field
	local listFrame = Instance.new("ScrollingFrame")
	listFrame.Position = UDim2.fromOffset(6, 61)
	listFrame.Size = UDim2.new(1, -12, 1, -91)
	listFrame.BackgroundColor3 = WIN_FIELD
	listFrame.BorderSizePixel = 1
	listFrame.BorderColor3 = Color3.fromHex("#808080")
	listFrame.ScrollBarThickness = 8
	listFrame.CanvasSize = UDim2.fromOffset(0, 0)
	listFrame.AutomaticCanvasSize = Enum.AutomaticSize.Y
	listFrame.Parent = shopWin

	local listLayout = Instance.new("UIListLayout")
	listLayout.Padding = UDim.new(0, 5)
	listLayout.SortOrder = Enum.SortOrder.LayoutOrder
	listLayout.Parent = listFrame

	local listPad = Instance.new("UIPadding")
	listPad.PaddingTop = UDim.new(0, 6)
	listPad.PaddingBottom = UDim.new(0, 6)
	listPad.PaddingLeft = UDim.new(0, 6)
	listPad.PaddingRight = UDim.new(0, 10)
	listPad.Parent = listFrame

	local footerNote = Instance.new("TextLabel")
	footerNote.Position = UDim2.new(0, 8, 1, -24)
	footerNote.Size = UDim2.new(1, -16, 0, 18)
	footerNote.BackgroundTransparency = 1
	footerNote.Font = Enum.Font.Code
	footerNote.TextSize = 11
	footerNote.TextXAlignment = Enum.TextXAlignment.Left
	footerNote.TextColor3 = Color3.fromHex("#333333")
	footerNote.Text = if isZh
		then "純外觀裝飾（零課金數值優勢）· 完成每日任務及榮譽獎章賺取額外人工 $"
		else "100% Cosmetic (Zero Pay-to-Win) · Complete Daily Tasks & Badges for bonus Paycheck $!"
	footerNote.Parent = shopWin

	local function makeRowCard(
		order: number,
		swatchHex: string,
		titleText: string,
		descText: string,
		btnText: string,
		btnColor: Color3,
		btnTextColor: Color3,
		onActivate: () -> ()
	)
		local row = Instance.new("Frame")
		row.LayoutOrder = order
		row.Size = UDim2.new(1, 0, 0, 54)
		row.BackgroundColor3 = Color3.fromHex("#F4F3EE")
		row.BorderSizePixel = 1
		row.BorderColor3 = Color3.fromHex("#B5B2A8")
		row.Parent = listFrame

		local swatch = Instance.new("Frame")
		swatch.Position = UDim2.fromOffset(7, 8)
		swatch.Size = UDim2.fromOffset(38, 38)
		swatch.BackgroundColor3 = Color3.fromHex(swatchHex)
		swatch.BorderSizePixel = 1
		swatch.BorderColor3 = WIN_DARK
		swatch.Parent = row

		local nameLbl = Instance.new("TextLabel")
		nameLbl.Position = UDim2.fromOffset(53, 5)
		nameLbl.Size = UDim2.new(1, -174, 0, 18)
		nameLbl.BackgroundTransparency = 1
		nameLbl.Font = Enum.Font.GothamBlack
		nameLbl.TextSize = 12
		nameLbl.TextColor3 = WIN_DARK
		nameLbl.TextXAlignment = Enum.TextXAlignment.Left
		nameLbl.TextTruncate = Enum.TextTruncate.AtEnd
		nameLbl.Text = titleText
		nameLbl.Parent = row

		local descLbl = Instance.new("TextLabel")
		descLbl.Position = UDim2.fromOffset(53, 23)
		descLbl.Size = UDim2.new(1, -174, 0, 26)
		descLbl.BackgroundTransparency = 1
		descLbl.Font = Enum.Font.Gotham
		descLbl.TextSize = 11
		descLbl.TextColor3 = Color3.fromHex("#444444")
		nameLbl.ZIndex = 2
		descLbl.TextXAlignment = Enum.TextXAlignment.Left
		descLbl.TextWrapped = true
		descLbl.Text = descText
		descLbl.Parent = row

		local actBtn = Instance.new("TextButton")
		actBtn.AnchorPoint = Vector2.new(1, 0.5)
		actBtn.Position = UDim2.new(1, -7, 0.5, 0)
		actBtn.Size = UDim2.fromOffset(108, 34)
		actBtn.BackgroundColor3 = btnColor
		actBtn.BorderSizePixel = 1
		actBtn.BorderColor3 = WIN_DARK
		actBtn.Font = Enum.Font.GothamBlack
		actBtn.TextSize = 11
		actBtn.TextColor3 = btnTextColor
		actBtn.Text = btnText
		actBtn.Parent = row

		actBtn.Activated:Connect(onActivate)
	end

	local function rebuildShopContents()
		local bucks = ClientState.shop.paycheckBucks
		shopToggleBtn.Text = if isZh then `商店 ${bucks}` else `SHOP ${bucks}`
		balanceBadge.Text = `${bucks}`

		local readyCount = countReadyChallenges()
		if readyCount > 0 then
			tasksQuickBtn.BackgroundColor3 = WIN_READY
			tasksQuickBtn.Text = if isZh then `任務 ({readyCount}!)` else `TASKS ({readyCount}!)`
		else
			tasksQuickBtn.BackgroundColor3 = WIN_NOTE
			tasksQuickBtn.Text = if isZh then "任務 · 獎章" else "TASKS"
		end

		local hasEmotePass = ClientState.shop.ownedPasses["emote_wheel"] == true
		for _, em in ipairs(ShopConfig.Emotes) do
			local eb = emoteButtons[em.id]
			if eb then
				local unlocked = (not em.requiresPass) or hasEmotePass
				local label = if isZh then em.nameZh else em.nameEn
				local prefix = if selectedEmoteId == em.id then " > " else "   "
				local lockSuffix = if unlocked then "" else " [VIP]"
				eb.Text = `{prefix}{label}{lockSuffix}`
				eb.BackgroundColor3 = if unlocked then WIN_FIELD else Color3.fromHex("#E6E6E6")
			end
		end

		for tid, tb in pairs(tabButtons) do
			local isSel = (tid == activeTab)
			if tid == "tasks" and readyCount > 0 and not isSel then
				tb.BackgroundColor3 = WIN_READY
			else
				tb.BackgroundColor3 = if isSel then WIN_NOTE else WIN_FACE
			end
			tb.TextColor3 = if isSel then WIN_NAVY else WIN_DARK
		end

		for _, child in ipairs(listFrame:GetChildren()) do
			if child:IsA("Frame") then
				child:Destroy()
			end
		end

		if activeTab == "ties" or activeTab == "throwables" or activeTab == "cubicle" or activeTab == "victory" then
			local order = 0
			for _, item in ipairs(ShopConfig.Items) do
				if item.category == activeTab then
					order += 1
					local equipped = isEquippedItem(item)
					local owned = isOwnedItem(item)
					local canAfford = bucks >= item.priceBucks

					local btnText: string
					local btnBg: Color3
					if equipped then
						btnText = if isZh then "已裝備 ✓" else "EQUIPPED ✓"
						btnBg = WIN_READY
					elseif owned then
						btnText = if isZh then "裝備" else "EQUIP"
						btnBg = Color3.fromHex("#D0EBFF")
					elseif canAfford then
						btnText = if isZh then `購買 ${item.priceBucks}` else `BUY ${item.priceBucks}`
						btnBg = WIN_GOLD
					else
						btnText = `${item.priceBucks}`
						btnBg = WIN_MUTED
					end

					makeRowCard(
						order,
						item.previewHex,
						if isZh then item.nameZh else item.nameEn,
						if isZh then item.descZh else item.descEn,
						btnText,
						btnBg,
						WIN_DARK,
						function()
							if equipped then
								return
							end
							if not owned and not canAfford then
								AudioLightingController.playUiSfx("uiError")
								return
							end
							AudioLightingController.playUiSfx("objective")
							Remotes.Reliable("ShopActionReq"):FireServer("BuyOrEquip", item.id)
						end
					)
				end
			end
		elseif activeTab == "tasks" then
			local chState = ClientState.challenges
			local order = 0

			local function renderChallengeList(list: { ChallengesConfig.ChallengeDef }, isWeekly: boolean)
				local progMap = if isWeekly then chState.weeklyProgress else chState.dailyProgress
				local claimMap = if isWeekly then chState.weeklyClaimed else chState.dailyClaimed
				local actionName = if isWeekly then "ClaimWeekly" else "ClaimDaily"

				for _, c in ipairs(list) do
					order += 1
					local prog = math.min(c.target, progMap[c.id] or 0)
					local claimed = claimMap[c.id] == true
					local ready = (prog >= c.target) and not claimed

					local tagPrefix = if isWeekly
						then (if isZh then "[每週] " else "[WEEKLY] ")
						else (if isZh then "[每日] " else "[DAILY] ")
					local title = `{tagPrefix}{if isZh then c.nameZh else c.nameEn} ({prog}/{c.target})`

					local btnText = if claimed
						then (if isZh then "已領取 ✓" else "CLAIMED ✓")
						elseif ready then (if isZh then `領取 +${c.rewardBucks}` else `CLAIM +${c.rewardBucks}`)
						else `{prog}/{c.target} (+${c.rewardBucks})`

					local btnBg = if claimed
						then Color3.fromHex("#D8E2DC")
						elseif ready then WIN_READY
						else WIN_NOTE

					makeRowCard(
						order,
						c.previewHex,
						title,
						if isZh then c.descZh else c.descEn,
						btnText,
						btnBg,
						WIN_DARK,
						function()
							if not ready then
								return
							end
							Remotes.Reliable("ChallengeActionReq"):FireServer(actionName, c.id)
						end
					)
				end
			end

			renderChallengeList(ChallengesConfig.getActiveDailyChallenges(chState.dayBucket), false)
			renderChallengeList(ChallengesConfig.getActiveWeeklyChallenges(chState.weekBucket), true)
		elseif activeTab == "badges" then
			local earnedMap = ClientState.challenges.earnedBadges
			for idx, b in ipairs(ChallengesConfig.Badges) do
				local unlocked = earnedMap[b.id] == true
				local btnText = if unlocked
					then (if isZh then "已解鎖 ✓" else "UNLOCKED ✓")
					else (if isZh then `獎金 +${b.bonusBucks}` else `BONUS +${b.bonusBucks}`)
				local btnBg = if unlocked then WIN_READY else WIN_FACE

				makeRowCard(
					idx,
					if unlocked then b.previewHex else "#8A8F96",
					if isZh then b.nameZh else b.nameEn,
					if isZh then b.descZh else b.descEn,
					btnText,
					btnBg,
					WIN_DARK,
					function() end
				)
			end
		elseif activeTab == "passes" then
			local isStudioTest = RunService:IsStudio() and ShopConfig.AllowStudioFreePassTest
			for idx, gp in ipairs(ShopConfig.Gamepasses) do
				local owned = ClientState.shop.ownedPasses[gp.id] == true
				local btnText = if owned
					then (if isZh then "已擁有 ✓" else "OWNED ✓")
					elseif (isStudioTest and gp.gamePassId == 0) then (if isZh then "Studio 測試" else "TEST FREE")
					else (if isZh then "解鎖通行證" else "GET PASS")
				local btnBg = if owned then WIN_READY else WIN_GOLD

				makeRowCard(
					idx,
					gp.previewHex,
					if isZh then gp.nameZh else gp.nameEn,
					if isZh then gp.descZh else gp.descEn,
					btnText,
					btnBg,
					WIN_DARK,
					function()
						if owned then
							return
						end
						AudioLightingController.playUiSfx("objective")
						Remotes.Reliable("ShopActionReq"):FireServer("PromptPass", gp.id)
					end
				)
			end
		elseif activeTab == "chaos" then
			local canHost = ClientState.shop.canHostChaos
			local canBots = ClientState.shop.canManageBots
			local botsOn = ClientState.shop.botFillEnabled
			local queued = ClientState.shop.queuedMutatorId

			-- Row 1: 1-Click 8-Player Autonomous AI Coworker Bot Fill (Studio & Host!)
			local botBtnText = if botsOn
				then (if isZh then "AI 同事：開 ✓" else "8-BOTS: ON ✓")
				elseif canBots then (if isZh then "補滿 8 位 AI" else "FILL 8 BOTS")
				else (if isZh then "需要主持證" else "HOST PASS")
			local botBtnBg = if botsOn then WIN_READY elseif canBots then Color3.fromHex("#D0EBFF") else WIN_GOLD

			makeRowCard(
				1,
				"#5EC8FF",
				if isZh then "AI 同事陪跑測試（自動補滿 8 人）" else "AI Coworker Bot Runners (Fill to 8 Seats)",
				if isZh
					then "加入聰明潛行、飛杯整蠱及衝線 AI 同事一齊鬥快收工！"
					else "Fill empty seats up to 8 racers with Speedrunner, Ghost & Saboteur bots!",
				botBtnText,
				botBtnBg,
				WIN_DARK,
				function()
					if not canBots then
						activeTab = "passes"
						rebuildShopContents()
						return
					end
					AudioLightingController.playUiSfx("objective")
					Remotes.Reliable("ShopActionReq"):FireServer("ToggleBotFill", "toggle")
				end
			)

			for idx, mutId in ipairs(CHAOS_ORDER) do
				local mut = LevelsConfig.Mutators[mutId]
				if mut then
					local isQueued = (queued == mutId)
					local swatchHex = if mutId == "overtimePanic"
						then "#FF5A4A"
						elseif mutId == "nightShift" then "#243B6B"
						elseif mutId == "crunchTime" then "#9B5DE5"
						elseif mutId == "mugMayhem" then "#FF9F1A"
						else "#3DBA6A"

					local btnText = if isQueued
						then (if isZh then "下一場已排 ✓" else "QUEUED ✓")
						elseif canHost then (if isZh then "排入下一場" else "QUEUE NEXT")
						else (if isZh then "需要主持證" else "HOST PASS")
					local btnBg = if isQueued
						then WIN_READY
						elseif canHost then Color3.fromHex("#FFD6D6")
						else WIN_GOLD

					local descEn = if canHost
						then "Override next shift's mutator for the whole office!"
						else "Free for Private Server Owners, or unlock Chaos Mutator Host Pass!"
					local descZh = if canHost
						then "指定下一場全辦公室一齊玩呢個混亂模式！"
						else "私人伺服器房主免費使用，或解鎖「混亂模式主持證」！"

					makeRowCard(
						idx + 1,
						swatchHex,
						if isZh then mut.nameZh else mut.nameEn,
						if isZh then descZh else descEn,
						btnText,
						btnBg,
						WIN_DARK,
						function()
							if not canHost then
								activeTab = "passes"
								rebuildShopContents()
								return
							end
							local nextTarget = if isQueued then "clear" else mutId
							AudioLightingController.playUiSfx("objective")
							Remotes.Reliable("ShopActionReq"):FireServer("QueueChaosMutator", nextTarget)
						end
					)
				end
			end
		end
	end

	rebuildListFn = rebuildShopContents

	-- Launcher Button Wiring
	shopToggleBtn.Activated:Connect(function()
		if ClientState.shopWindowOpen and (activeTab ~= "tasks" and activeTab ~= "chaos") then
			ClientState.shopWindowOpen = false
		else
			if activeTab == "tasks" or activeTab == "chaos" then
				activeTab = "ties"
			end
			ClientState.shopWindowOpen = true
			emoteMenuOpen = false
			rebuildShopContents()
		end
	end)

	tasksQuickBtn.Activated:Connect(function()
		if ClientState.shopWindowOpen and activeTab == "tasks" then
			ClientState.shopWindowOpen = false
		else
			activeTab = "tasks"
			ClientState.shopWindowOpen = true
			emoteMenuOpen = false
			rebuildShopContents()
		end
	end)

	emoteToggleBtn.Activated:Connect(function()
		emoteMenuOpen = not emoteMenuOpen
		if emoteMenuOpen then
			rebuildShopContents()
		end
	end)

	chaosQuickBtn.Activated:Connect(function()
		if ClientState.shopWindowOpen and activeTab == "chaos" then
			ClientState.shopWindowOpen = false
		else
			activeTab = "chaos"
			ClientState.shopWindowOpen = true
			emoteMenuOpen = false
			rebuildShopContents()
		end
	end)

	-- Keyboard [G] / Gamepad DPadUp Quick Office Emote Shortcut
	UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
		if gameProcessed or UserInputService:GetFocusedTextBox() then
			return
		end
		if input.KeyCode == Enum.KeyCode.G or input.KeyCode == Enum.KeyCode.DPadUp then
			ShopHudController.triggerQuickEmote(selectedEmoteId)
		end
	end)

	-- Live Frame Visibility, Portrait Scaling & Physical Break Room `PaycheckShopKiosk` Proximity Trigger
	RunService.RenderStepped:Connect(function()
		local cam = workspace.CurrentCamera
		if cam then
			local vw = cam.ViewportSize.X
			winScale.Scale = if vw < 530 then math.clamp((vw - 16) / 508, 0.68, 1.0) else 1.0
		end

		local allowSocial = canUseLobbySocialTools()
		launcherBar.Visible = allowSocial

		if not allowSocial then
			ClientState.shopWindowOpen = false
			emoteMenuOpen = false
			wasNearKiosk = false
		else
			local char = LocalPlayer.Character
			local hrp = if char then char:FindFirstChild("HumanoidRootPart") else nil
			if hrp and hrp:IsA("BasePart") then
				local distToKiosk = math.hypot(hrp.Position.X - 18.5, hrp.Position.Z - (-24.0))
				if distToKiosk < 6.8 and not wasNearKiosk then
					wasNearKiosk = true
					ClientState.shopWindowOpen = true
					rebuildShopContents()
				elseif distToKiosk > 9.2 and wasNearKiosk then
					wasNearKiosk = false
				end
			end
		end

		shopWin.Visible = allowSocial and ClientState.shopWindowOpen
		emoteDropdown.Visible = allowSocial and emoteMenuOpen

		local activeHost = (ClientState.shop.queuedMutatorId ~= nil) or ClientState.shop.botFillEnabled
		chaosQuickBtn.BackgroundColor3 = if activeHost then WIN_READY else Color3.fromHex("#FFD6D6")
	end)

	rebuildShopContents()
end

return table.freeze(ShopHudController)
