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
local ProximityPromptService = game:GetService("ProximityPromptService")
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
local WIN_RED = Color3.fromHex("#D93829")
local WIN_DARK = Color3.fromHex("#0A0A0A")
local WIN_MUTED = Color3.fromHex("#9AA2AA")

local CHAOS_ORDER = { "standard", "mugMayhem", "nightShift", "crunchTime", "overtimePanic" }

local ShopHudController = {}

local activeTab: TabId = "ties"
local selectedEmoteId = "fake_typing"
local emoteMenuOpen = false
local rebuildListFn: (() -> ())? = nil

local function bindButton(btn: GuiButton, onFire: () -> ())
	local lastFired = 0.0
	local function fireOnce()
		local now = os.clock()
		if now - lastFired < 0.09 then
			return
		end
		lastFired = now
		onFire()
	end
	btn.Activated:Connect(fireOnce)
	btn.MouseButton1Click:Connect(fireOnce)
end

local function setShopStatus(msg: string, alsoToast: boolean?)
	ClientState.shopStatusMessage = msg
	if alsoToast then
		ClientState.pushToast(msg, 2.8)
	end
	if rebuildListFn then
		rebuildListFn()
	end
end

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

	if ClientState.shopStatusMessage == "" then
		ClientState.shopStatusMessage = if isZh
			then "點擊任何物品即可購買或裝備（即時喺角色及茶水間預覽）！"
			else "Click any item row to Buy, Equip, or Preview live on your avatar!"
	end

	local shopGui = Instance.new("ScreenGui")
	shopGui.Name = "QS_Win95ShopGui"
	shopGui.ResetOnSpawn = false
	shopGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	shopGui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	shopGui.DisplayOrder = 7
	shopGui.Parent = playerGui

	local function closeAllShopMenus()
		if ClientState.shopWindowOpen or emoteMenuOpen then
			ClientState.shopWindowOpen = false
			emoteMenuOpen = false
			AudioLightingController.playUiSfx("uiClick")
		end
	end

	-- Click-outside translucent backdrop so clicking anywhere outside PAYCHECK.EXE / Emote menu closes it!
	local modalBackdrop = Instance.new("TextButton")
	modalBackdrop.Name = "ModalBackdrop"
	modalBackdrop.Position = UDim2.fromOffset(-60, -60)
	modalBackdrop.Size = UDim2.new(1, 120, 1, 120)
	modalBackdrop.BackgroundColor3 = Color3.new(0, 0, 0)
	modalBackdrop.BackgroundTransparency = 0.55
	modalBackdrop.BorderSizePixel = 0
	modalBackdrop.AutoButtonColor = false
	modalBackdrop.Text = ""
	modalBackdrop.ZIndex = 2
	modalBackdrop.Visible = false
	modalBackdrop.Parent = shopGui
	bindButton(modalBackdrop, closeAllShopMenus)

	-- 1. Compact Top-Left Break Room Launcher Grid (Shift Start / Solo / 8-Bots + Shop + Tasks + Emotes + Chaos)
	local launcherBar = Instance.new("Frame")
	launcherBar.Name = "LobbyShopLauncher"
	launcherBar.Position = UDim2.fromOffset(10, 8)
	launcherBar.Size = UDim2.fromOffset(236, 96)
	launcherBar.BackgroundTransparency = 1
	launcherBar.ZIndex = 6
	launcherBar.Parent = shopGui

	local startShiftBtn = Instance.new("TextButton")
	startShiftBtn.Name = "StartShiftBtn"
	startShiftBtn.Size = UDim2.fromOffset(82, 28)
	styleWin95Box(startShiftBtn, WIN_READY, 2)
	startShiftBtn.Font = Enum.Font.GothamBlack
	startShiftBtn.TextSize = 10
	startShiftBtn.TextColor3 = WIN_DARK
	startShiftBtn.Text = if isZh then "▶ 開波" else "▶ START"
	startShiftBtn.Parent = launcherBar

	local startSoloBtn = Instance.new("TextButton")
	startSoloBtn.Name = "StartSoloBtn"
	startSoloBtn.Position = UDim2.fromOffset(86, 0)
	startSoloBtn.Size = UDim2.fromOffset(71, 28)
	styleWin95Box(startSoloBtn, WIN_NOTE, 2)
	startSoloBtn.Font = Enum.Font.GothamBlack
	startSoloBtn.TextSize = 10
	startSoloBtn.TextColor3 = WIN_DARK
	startSoloBtn.Text = if isZh then "🏃 單人" else "🏃 SOLO"
	startSoloBtn.Parent = launcherBar

	local startBotsBtn = Instance.new("TextButton")
	startBotsBtn.Name = "StartBotsBtn"
	startBotsBtn.Position = UDim2.fromOffset(161, 0)
	startBotsBtn.Size = UDim2.fromOffset(75, 28)
	styleWin95Box(startBotsBtn, Color3.fromHex("#D0EBFF"), 2)
	startBotsBtn.Font = Enum.Font.GothamBlack
	startBotsBtn.TextSize = 10
	startBotsBtn.TextColor3 = WIN_DARK
	startBotsBtn.Text = if isZh then "▶ 8人AI" else "▶ 8-BOTS"
	startBotsBtn.Parent = launcherBar

	local shopToggleBtn = Instance.new("TextButton")
	shopToggleBtn.Name = "OpenShopBtn"
	shopToggleBtn.Position = UDim2.fromOffset(0, 33)
	shopToggleBtn.Size = UDim2.fromOffset(128, 28)
	styleWin95Box(shopToggleBtn, WIN_GOLD, 2)
	shopToggleBtn.Font = Enum.Font.GothamBlack
	shopToggleBtn.TextSize = 11
	shopToggleBtn.TextColor3 = WIN_DARK
	shopToggleBtn.Text = if isZh then "商店 $450" else "SHOP $450"
	shopToggleBtn.Parent = launcherBar

	local tasksQuickBtn = Instance.new("TextButton")
	tasksQuickBtn.Name = "TasksBtn"
	tasksQuickBtn.Position = UDim2.fromOffset(134, 33)
	tasksQuickBtn.Size = UDim2.fromOffset(102, 28)
	styleWin95Box(tasksQuickBtn, WIN_NOTE, 2)
	tasksQuickBtn.Font = Enum.Font.GothamBlack
	tasksQuickBtn.TextSize = 11
	tasksQuickBtn.TextColor3 = WIN_DARK
	tasksQuickBtn.Text = if isZh then "任務 · 獎章" else "TASKS"
	tasksQuickBtn.Parent = launcherBar

	local emoteToggleBtn = Instance.new("TextButton")
	emoteToggleBtn.Name = "EmoteMenuBtn"
	emoteToggleBtn.Position = UDim2.fromOffset(0, 66)
	emoteToggleBtn.Size = UDim2.fromOffset(128, 28)
	styleWin95Box(emoteToggleBtn, WIN_FACE, 2)
	emoteToggleBtn.Font = Enum.Font.GothamBlack
	emoteToggleBtn.TextSize = 11
	emoteToggleBtn.TextColor3 = WIN_DARK
	emoteToggleBtn.Text = if isZh then "扮工動作 [G]" else "EMOTE [G]"
	emoteToggleBtn.Parent = launcherBar

	local chaosQuickBtn = Instance.new("TextButton")
	chaosQuickBtn.Name = "ChaosHostBtn"
	chaosQuickBtn.Position = UDim2.fromOffset(134, 66)
	chaosQuickBtn.Size = UDim2.fromOffset(102, 28)
	styleWin95Box(chaosQuickBtn, Color3.fromHex("#FFD6D6"), 2)
	chaosQuickBtn.Font = Enum.Font.GothamBlack
	chaosQuickBtn.TextSize = 11
	chaosQuickBtn.TextColor3 = WIN_DARK
	chaosQuickBtn.Text = if isZh then "混亂 · AI" else "CHAOS / AI"
	chaosQuickBtn.Parent = launcherBar

	-- Quick 4-Emote Dropdown Menu under EMOTE [G] (with title bar & [✕] close button!)
	local emoteDropdown = Instance.new("Frame")
	emoteDropdown.Name = "EmoteDropdown"
	emoteDropdown.Position = UDim2.fromOffset(10, 108)
	emoteDropdown.Size = UDim2.fromOffset(196, 158)
	emoteDropdown.Active = true
	emoteDropdown.ZIndex = 12
	styleWin95Box(emoteDropdown, WIN_FACE, 2)
	emoteDropdown.Visible = false
	emoteDropdown.Parent = shopGui

	local emoteHeader = Instance.new("Frame")
	emoteHeader.Position = UDim2.fromOffset(3, 3)
	emoteHeader.Size = UDim2.new(1, -6, 0, 22)
	emoteHeader.BackgroundColor3 = WIN_NAVY
	emoteHeader.BorderSizePixel = 0
	emoteHeader.Parent = emoteDropdown

	local emoteTitle = Instance.new("TextLabel")
	emoteTitle.Position = UDim2.fromOffset(6, 0)
	emoteTitle.Size = UDim2.new(1, -34, 1, 0)
	emoteTitle.BackgroundTransparency = 1
	emoteTitle.Font = Enum.Font.GothamBold
	emoteTitle.TextSize = 11
	emoteTitle.TextColor3 = Color3.new(1, 1, 1)
	emoteTitle.TextXAlignment = Enum.TextXAlignment.Left
	emoteTitle.Text = if isZh then "扮工動作選單" else "OFFICE EMOTES [G]"
	emoteTitle.Parent = emoteHeader

	local emoteCloseBtn = Instance.new("TextButton")
	emoteCloseBtn.AnchorPoint = Vector2.new(1, 0.5)
	emoteCloseBtn.Position = UDim2.new(1, -2, 0.5, 0)
	emoteCloseBtn.Size = UDim2.fromOffset(22, 18)
	emoteCloseBtn.BackgroundColor3 = WIN_RED
	emoteCloseBtn.BorderSizePixel = 1
	emoteCloseBtn.BorderColor3 = WIN_DARK
	emoteCloseBtn.Font = Enum.Font.GothamBlack
	emoteCloseBtn.TextSize = 11
	emoteCloseBtn.TextColor3 = Color3.new(1, 1, 1)
	emoteCloseBtn.Text = "✕"
	emoteCloseBtn.Parent = emoteHeader
	bindButton(emoteCloseBtn, function()
		emoteMenuOpen = false
		AudioLightingController.playUiSfx("uiClick")
	end)

	local emoteButtons: { [string]: TextButton } = {}
	for idx, em in ipairs(ShopConfig.Emotes) do
		local eb = Instance.new("TextButton")
		eb.Position = UDim2.fromOffset(5, 29 + (idx - 1) * 31)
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

		bindButton(eb, function()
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
	shopWin.Size = UDim2.fromOffset(516, 372)
	shopWin.Active = true
	shopWin.ZIndex = 10
	styleWin95Box(shopWin, WIN_FACE, 2)
	shopWin.Visible = false
	shopWin.Parent = shopGui

	local winScale = Instance.new("UIScale")
	winScale.Scale = 1.0
	winScale.Parent = shopWin

	local titleBar = Instance.new("Frame")
	titleBar.Position = UDim2.fromOffset(3, 3)
	titleBar.Size = UDim2.new(1, -6, 0, 26)
	titleBar.BackgroundColor3 = WIN_NAVY
	titleBar.BorderSizePixel = 0
	titleBar.Parent = shopWin

	local titleLbl = Instance.new("TextLabel")
	titleLbl.Position = UDim2.fromOffset(8, 0)
	titleLbl.Size = UDim2.new(1, -152, 1, 0)
	titleLbl.BackgroundTransparency = 1
	titleLbl.Font = Enum.Font.GothamBold
	titleLbl.TextSize = 12
	titleLbl.TextColor3 = Color3.new(1, 1, 1)
	titleLbl.TextXAlignment = Enum.TextXAlignment.Left
	titleLbl.Text = if isZh
		then "PAYCHECK.EXE — 福利部 · 任務獎章 · AI 主持"
		else "PAYCHECK.EXE — SHOP, CHALLENGES, BADGES & HOST"
	titleLbl.Parent = titleBar

	local balanceBadge = Instance.new("TextLabel")
	balanceBadge.AnchorPoint = Vector2.new(1, 0.5)
	balanceBadge.Position = UDim2.new(1, -40, 0.5, 0)
	balanceBadge.Size = UDim2.fromOffset(96, 20)
	balanceBadge.BackgroundColor3 = WIN_NOTE
	balanceBadge.BorderSizePixel = 1
	balanceBadge.BorderColor3 = WIN_DARK
	balanceBadge.Font = Enum.Font.GothamBlack
	balanceBadge.TextSize = 11
	balanceBadge.TextColor3 = WIN_GREEN
	balanceBadge.Text = "$450"
	balanceBadge.Parent = titleBar

	local closeBtn = Instance.new("TextButton")
	closeBtn.Name = "CloseShopBtn"
	closeBtn.AnchorPoint = Vector2.new(1, 0.5)
	closeBtn.Position = UDim2.new(1, -3, 0.5, 0)
	closeBtn.Size = UDim2.fromOffset(32, 22)
	closeBtn.BackgroundColor3 = WIN_RED
	closeBtn.BorderSizePixel = 1
	closeBtn.BorderColor3 = WIN_DARK
	closeBtn.Font = Enum.Font.GothamBlack
	closeBtn.TextSize = 13
	closeBtn.TextColor3 = Color3.new(1, 1, 1)
	closeBtn.Text = "✕"
	closeBtn.Parent = titleBar
	bindButton(closeBtn, closeAllShopMenus)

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
	tabRow.Position = UDim2.fromOffset(6, 33)
	tabRow.Size = UDim2.new(1, -12, 0, 26)
	tabRow.BackgroundTransparency = 1
	tabRow.Parent = shopWin

	local tabButtons: { [TabId]: TextButton } = {} :: any
	local tabW = math.floor((504 - 7 * 2) / 8)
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

		bindButton(tb, function()
			activeTab = td.id
			AudioLightingController.playUiSfx("uiClick")
			ShopHudController.refresh()
		end)
	end

	-- Scrollable Catalog Field
	local listFrame = Instance.new("ScrollingFrame")
	listFrame.Position = UDim2.fromOffset(6, 63)
	listFrame.Size = UDim2.new(1, -12, 1, -124)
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

	-- Live Win95 Action Feedback Strip (always tells the player what selecting an item did!)
	local statusBanner = Instance.new("TextLabel")
	statusBanner.Name = "ShopStatusBanner"
	statusBanner.Position = UDim2.new(0, 6, 1, -56)
	statusBanner.Size = UDim2.new(1, -12, 0, 23)
	statusBanner.BackgroundColor3 = WIN_NOTE
	statusBanner.BorderSizePixel = 1
	statusBanner.BorderColor3 = WIN_DARK
	statusBanner.Font = Enum.Font.GothamBold
	statusBanner.TextSize = 11
	statusBanner.TextColor3 = WIN_NAVY
	statusBanner.TextTruncate = Enum.TextTruncate.AtEnd
	statusBanner.Text = ClientState.shopStatusMessage
	statusBanner.Parent = shopWin

	local footerNote = Instance.new("TextLabel")
	footerNote.Position = UDim2.new(0, 8, 1, -27)
	footerNote.Size = UDim2.new(1, -116, 0, 20)
	footerNote.BackgroundTransparency = 1
	footerNote.Font = Enum.Font.Code
	footerNote.TextSize = 11
	footerNote.TextXAlignment = Enum.TextXAlignment.Left
	footerNote.TextColor3 = Color3.fromHex("#333333")
	footerNote.Text = if isZh
		then "純外觀裝飾 · 按 [✕] / [關閉] / 空白背景 / [Q] 即可關閉選單"
		else "100% Cosmetic · Click [✕], [CLOSE], outside backdrop, or [Q] to close"
	footerNote.Parent = shopWin

	local footerCloseBtn = Instance.new("TextButton")
	footerCloseBtn.Name = "FooterCloseBtn"
	footerCloseBtn.AnchorPoint = Vector2.new(1, 1)
	footerCloseBtn.Position = UDim2.new(1, -6, 1, -5)
	footerCloseBtn.Size = UDim2.fromOffset(96, 24)
	footerCloseBtn.BackgroundColor3 = WIN_RED
	footerCloseBtn.BorderSizePixel = 1
	footerCloseBtn.BorderColor3 = WIN_DARK
	footerCloseBtn.Font = Enum.Font.GothamBlack
	footerCloseBtn.TextSize = 11
	footerCloseBtn.TextColor3 = Color3.new(1, 1, 1)
	footerCloseBtn.Text = if isZh then "✕ 關閉選單" else "✕ CLOSE"
	footerCloseBtn.Parent = shopWin
	bindButton(footerCloseBtn, closeAllShopMenus)

	local function makeRowCard(
		order: number,
		swatchHex: string,
		titleText: string,
		descText: string,
		btnText: string,
		btnColor: Color3,
		btnTextColor: Color3,
		isHighlightedRow: boolean,
		onActivate: () -> ()
	)
		local row = Instance.new("TextButton")
		row.Name = `Row_{order}`
		row.LayoutOrder = order
		row.Size = UDim2.new(1, 0, 0, 54)
		row.BackgroundColor3 = if isHighlightedRow then Color3.fromHex("#E6F7EA") else Color3.fromHex("#F4F3EE")
		row.BorderSizePixel = 1
		row.BorderColor3 = if isHighlightedRow then WIN_GREEN else Color3.fromHex("#B5B2A8")
		row.AutoButtonColor = true
		row.Text = ""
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

		-- Both clicking anywhere on the row card AND clicking the right action button trigger selection!
		local rowDebounce = 0.0
		local function handleSelect()
			local now = os.clock()
			if now - rowDebounce < 0.12 then
				return
			end
			rowDebounce = now
			onActivate()
		end
		bindButton(row, handleSelect)
		bindButton(actBtn, handleSelect)
	end

	local function rebuildShopContents()
		isZh = (ClientState.locale == "zh-HK")
		local bucks = ClientState.shop.paycheckBucks
		shopToggleBtn.Text = if isZh then `商店 ${bucks}` else `SHOP ${bucks}`
		balanceBadge.Text = `${bucks}`
		statusBanner.Text = `  {ClientState.shopStatusMessage}`

		titleLbl.Text = if isZh
			then "PAYCHECK.EXE — 福利部 · 任務獎章 · AI 主持"
			else "PAYCHECK.EXE — SHOP, CHALLENGES, BADGES & HOST"
		footerNote.Text = if isZh
			then "純外觀裝飾 · 按 [✕] / [關閉] / 空白背景 / [Q] 即可關閉選單"
			else "100% Cosmetic · Click [✕], [CLOSE], outside backdrop, or [Q] to close"
		footerCloseBtn.Text = if isZh then "✕ 關閉選單" else "✕ CLOSE"
		emoteTitle.Text = if isZh then "扮工動作選單" else "OFFICE EMOTES [G]"
		emoteToggleBtn.Text = if isZh then "扮工動作 [G]" else "EMOTE [G]"
		chaosQuickBtn.Text = if isZh then "混亂 · AI" else "CHAOS / AI"
		startSoloBtn.Text = if isZh then "🏃 單人" else "🏃 SOLO"
		startBotsBtn.Text = if isZh then "▶ 8人AI" else "▶ 8-BOTS"

		for _, td in ipairs(tabDefs) do
			local tb = tabButtons[td.id]
			if tb then
				tb.Text = if isZh then td.zh else td.en
			end
		end

		local isErr = string.sub(ClientState.shopStatusMessage, 1, 3) == "✕"
			or string.find(ClientState.shopStatusMessage, "Need ") ~= nil
			or string.find(ClientState.shopStatusMessage, "還差") ~= nil
		statusBanner.TextColor3 = if isErr then WIN_RED else WIN_NAVY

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
			if child:IsA("GuiButton") or child:IsA("Frame") then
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
					local itemLabel = if isZh then item.nameZh else item.nameEn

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
						itemLabel,
						if isZh then item.descZh else item.descEn,
						btnText,
						btnBg,
						WIN_DARK,
						equipped,
						function()
							if equipped then
								AudioLightingController.playUiSfx("uiClick")
								Remotes.Reliable("ShopActionReq"):FireServer("PreviewItem", item.id)
								setShopStatus(
									if isZh
										then `✓ 正在預覽已裝備物品：「{itemLabel}」！`
										else `✓ Active & Previewing on your avatar: {itemLabel}!`,
									false
								)
								return
							end
							if not owned and not canAfford then
								AudioLightingController.playUiSfx("uiError")
								local short = math.max(1, item.priceBucks - bucks)
								setShopStatus(
									if isZh
										then `✕ 還差 ${short} 人工才可購買「{itemLabel}」— 跑一更收工即可賺取！`
										else `✕ Need ${short} more Paycheck $ for {itemLabel} — finish a shift to earn more!`,
									true
								)
								return
							end
							AudioLightingController.playUiSfx("objective")
							setShopStatus(
								if isZh then `處理中：「{itemLabel}」...` else `Applying {itemLabel}...`,
								false
							)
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
					local cLabel = if isZh then c.nameZh else c.nameEn
					local title = `{tagPrefix}{cLabel} ({prog}/{c.target})`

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
						ready,
						function()
							if claimed then
								AudioLightingController.playUiSfx("uiClick")
								setShopStatus(
									if isZh then `✓ 已領取「{cLabel}」獎金！` else `✓ Already claimed "${cLabel}"!`,
									false
								)
								return
							end
							if not ready then
								AudioLightingController.playUiSfx("uiClick")
								setShopStatus(
									if isZh
										then `任務進度 {prog}/{c.target}：完成收工競賽即可領取 +${c.rewardBucks}！`
										else `Progress {prog}/{c.target}: Play shifts to unlock Claim +${c.rewardBucks}!`,
									true
								)
								return
							end
							AudioLightingController.playUiSfx("objective")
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
				local bLabel = if isZh then b.nameZh else b.nameEn
				local bDesc = if isZh then b.descZh else b.descEn
				local btnText = if unlocked
					then (if isZh then "已解鎖 ✓" else "UNLOCKED ✓")
					else (if isZh then `獎金 +${b.bonusBucks}` else `BONUS +${b.bonusBucks}`)
				local btnBg = if unlocked then WIN_READY else WIN_FACE

				makeRowCard(
					idx,
					if unlocked then b.previewHex else "#8A8F96",
					bLabel,
					bDesc,
					btnText,
					btnBg,
					WIN_DARK,
					unlocked,
					function()
						AudioLightingController.playUiSfx("uiClick")
						if unlocked then
							setShopStatus(
								if isZh then `✓ 已獲得榮譽獎章：「{bLabel}」！` else `✓ Badge Earned: "${bLabel}"!`,
								false
							)
						else
							setShopStatus(
								if isZh
									then `獎章條件：{bDesc}（自動頒發 +${b.bonusBucks}）`
									else `To Unlock "${bLabel}": {bDesc} (Auto-awards +${b.bonusBucks})`,
								true
							)
						end
					end
				)
			end
		elseif activeTab == "passes" then
			local isStudioTest = RunService:IsStudio() and ShopConfig.AllowStudioFreePassTest
			for idx, gp in ipairs(ShopConfig.Gamepasses) do
				local owned = ClientState.shop.ownedPasses[gp.id] == true
				local gpLabel = if isZh then gp.nameZh else gp.nameEn
				local btnText = if owned
					then (if isZh then "已擁有 ✓" else "OWNED ✓")
					elseif (isStudioTest and gp.gamePassId == 0) then (if isZh then "免費測試解鎖" else "TEST FREE")
					else (if isZh then "解鎖通行證" else "GET PASS")
				local btnBg = if owned then WIN_READY else WIN_GOLD

				makeRowCard(
					idx,
					gp.previewHex,
					gpLabel,
					if isZh then gp.descZh else gp.descEn,
					btnText,
					btnBg,
					WIN_DARK,
					owned,
					function()
						if owned then
							AudioLightingController.playUiSfx("uiClick")
							setShopStatus(
								if isZh then `✓ 通行證已啟用：「{gpLabel}」！` else `✓ Pass already active: {gpLabel}!`,
								false
							)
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
				botsOn,
				function()
					if not canBots then
						activeTab = "passes"
						setShopStatus(
							if isZh then "請先解鎖「混亂模式主持證」！" else "Unlock Chaos Mutator Host Pass in [VIP] first!",
							false
						)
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
						else "Free for Private Server Owners, or unlock Chaos Mutator Host Pass in [VIP]!"
					local descZh = if canHost
						then "指定下一場全辦公室一齊玩呢個混亂模式！"
						else "私人伺服器房主免費使用，或於[通行證]解鎖「混亂模式主持證」！"

					makeRowCard(
						idx + 1,
						swatchHex,
						if isZh then mut.nameZh else mut.nameEn,
						if isZh then descZh else descEn,
						btnText,
						btnBg,
						WIN_DARK,
						isQueued,
						function()
							if not canHost then
								activeTab = "passes"
								setShopStatus(
									if isZh
										then "請於 [通行證] 免費測試解鎖「混亂模式主持證」！"
										else "Unlock Chaos Mutator Host Pass in [VIP] (Free 1-Click Test in Studio)!",
									false
								)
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

	-- 1-Click Shift Starter & Launcher Button Wiring
	bindButton(startShiftBtn, function()
		ClientState.shopWindowOpen = false
		emoteMenuOpen = false
		AudioLightingController.playUiSfx("start")
		Remotes.Reliable("MatchControlReq"):FireServer("StartNow")
	end)

	bindButton(startSoloBtn, function()
		ClientState.shopWindowOpen = false
		emoteMenuOpen = false
		AudioLightingController.playUiSfx("start")
		Remotes.Reliable("MatchControlReq"):FireServer("StartSolo")
	end)

	bindButton(startBotsBtn, function()
		ClientState.shopWindowOpen = false
		emoteMenuOpen = false
		AudioLightingController.playUiSfx("start")
		Remotes.Reliable("MatchControlReq"):FireServer("StartWithBots")
	end)

	bindButton(shopToggleBtn, function()
		if ClientState.shopWindowOpen and (activeTab ~= "tasks" and activeTab ~= "chaos") then
			ClientState.shopWindowOpen = false
			AudioLightingController.playUiSfx("uiClick")
		else
			if activeTab == "tasks" or activeTab == "chaos" then
				activeTab = "ties"
			end
			ClientState.shopWindowOpen = true
			emoteMenuOpen = false
			AudioLightingController.playUiSfx("uiClick")
			rebuildShopContents()
		end
	end)

	bindButton(tasksQuickBtn, function()
		if ClientState.shopWindowOpen and activeTab == "tasks" then
			ClientState.shopWindowOpen = false
			AudioLightingController.playUiSfx("uiClick")
		else
			activeTab = "tasks"
			ClientState.shopWindowOpen = true
			emoteMenuOpen = false
			AudioLightingController.playUiSfx("uiClick")
			rebuildShopContents()
		end
	end)

	bindButton(emoteToggleBtn, function()
		emoteMenuOpen = not emoteMenuOpen
		if emoteMenuOpen then
			ClientState.shopWindowOpen = false
			rebuildShopContents()
		end
		AudioLightingController.playUiSfx("uiClick")
	end)

	bindButton(chaosQuickBtn, function()
		if ClientState.shopWindowOpen and activeTab == "chaos" then
			ClientState.shopWindowOpen = false
			AudioLightingController.playUiSfx("uiClick")
		else
			activeTab = "chaos"
			ClientState.shopWindowOpen = true
			emoteMenuOpen = false
			AudioLightingController.playUiSfx("uiClick")
			rebuildShopContents()
		end
	end)

	-- Intentional Break Room `PaycheckShopKiosk` ProximityPrompt Trigger (replaces forced RenderStepped auto-popup!)
	ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt, who: Player)
		if who ~= LocalPlayer then
			return
		end
		if prompt.Name == "ShopKioskPrompt" and canUseLobbySocialTools() then
			ClientState.shopWindowOpen = not ClientState.shopWindowOpen
			emoteMenuOpen = false
			AudioLightingController.playUiSfx("uiClick")
			if ClientState.shopWindowOpen then
				rebuildShopContents()
			end
		end
	end)

	-- Keyboard [Q] / [Backspace] / Gamepad [B] Menu Close + [G] / DPadUp Quick Emote Shortcut
	UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
		if UserInputService:GetFocusedTextBox() then
			return
		end
		local kc = input.KeyCode
		if kc == Enum.KeyCode.Backspace or kc == Enum.KeyCode.Q or kc == Enum.KeyCode.ButtonB then
			if ClientState.howToOpen then
				ClientState.howToOpen = false
				AudioLightingController.playUiSfx("uiClick")
				return
			elseif ClientState.shopWindowOpen or emoteMenuOpen then
				closeAllShopMenus()
				return
			elseif ClientState.phase == "Podium" and not ClientState.podiumDismissed then
				ClientState.podiumDismissed = true
				AudioLightingController.playUiSfx("uiClick")
				return
			end
		end
		if gameProcessed then
			return
		end
		if kc == Enum.KeyCode.G or kc == Enum.KeyCode.DPadUp then
			ShopHudController.triggerQuickEmote(selectedEmoteId)
		end
	end)

	-- Live Frame Visibility, Solo Shopping Timer Pause & Portrait Scaling (no forced proximity re-open!)
	local lastSentShoppingOpen = false
	RunService.RenderStepped:Connect(function()
		local cam = workspace.CurrentCamera
		if cam then
			local vw = cam.ViewportSize.X
			winScale.Scale = if vw < 540 then math.clamp((vw - 16) / 516, 0.66, 1.0) else 1.0
		end

		local allowSocial = canUseLobbySocialTools()
		launcherBar.Visible = allowSocial

		if not allowSocial then
			ClientState.shopWindowOpen = false
			emoteMenuOpen = false
		end

		local showShop = allowSocial and ClientState.shopWindowOpen
		local showEmote = allowSocial and emoteMenuOpen
		shopWin.Visible = showShop
		emoteDropdown.Visible = showEmote
		modalBackdrop.Visible = showShop or showEmote

		if showShop ~= lastSentShoppingOpen then
			lastSentShoppingOpen = showShop
			Remotes.Reliable("MatchControlReq"):FireServer("SetShopping", if showShop then "open" else "closed")
		end

		local inPreShift = (ClientState.phase == "Intermission" or ClientState.phase == "Voting" or ClientState.phase == "Podium")
		local canBots = ClientState.shop.canManageBots
		local curZh = (ClientState.locale == "zh-HK")
		startShiftBtn.Visible = inPreShift
		startSoloBtn.Visible = inPreShift and canBots
		startBotsBtn.Visible = inPreShift and canBots
		if canBots then
			startShiftBtn.Size = UDim2.fromOffset(82, 28)
			startShiftBtn.Text = if curZh then "▶ 開波" else "▶ START"
		else
			startShiftBtn.Size = UDim2.fromOffset(236, 28)
			startShiftBtn.Text = if curZh then "▶ 立即開波" else "▶ START SHIFT"
		end

		local activeHost = (ClientState.shop.queuedMutatorId ~= nil) or ClientState.shop.botFillEnabled
		chaosQuickBtn.BackgroundColor3 = if activeHost then WIN_READY else Color3.fromHex("#FFD6D6")
	end)

	rebuildShopContents()
end

return table.freeze(ShopHudController)
