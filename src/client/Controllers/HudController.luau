--!strict
--[[
	HudController.luau
	Implements Audit Fixes B1, B4, C2 & C5:
	- Win95 Workstation HUD (`ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets`)
	  positioned cleanly away from Roblox's permanent Top-Left Menu/Chat/Voice controls
	- Top-Center Mechanical Flip Clock (`18:00:00`) + Phase / Last-Elevator Ticker
	- Mid-Left Stealth LED Status Pill + Personal Checklist Window + Held Item Tooltip
	- Static Pre-Rendered Blueprint Floorplan Minimap (`<0.05ms/frame` pooled Frame dots)
	- Mobile/Touch Right-Thumb Cluster: Crouch Toggle, Context Use/PickUp, separate Throw Button,
	  and Social Hold "NOD POLITELY!" Mash Button
	- FTUE First-3-Matches Dotted Floor GPS `Beam` (HRP -> Objective -> South Glass Exit)
	- Spectator Mode Toolbar + Lobby "Invite Coworkers (+15% $)" button + Win95 Podium Window
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SocialService = game:GetService("SocialService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local CastConfig = require(Shared.Config.CastConfig)
local GameConfig = require(Shared.Config.GameConfig)
local Localization = require(Shared.Core.Localization)
local OfficeLayoutConfig = require(Shared.Config.OfficeLayoutConfig)
local PropsConfig = require(Shared.Config.PropsConfig)
local Remotes = require(Shared.Core.Remotes)

local AudioLightingController = require(script.Parent.AudioLightingController)
local ClientState = require(script.Parent.ClientState)
local InputController = require(script.Parent.InputController)
local ShopHudController = require(script.Parent.ShopHudController)

local LocalPlayer = Players.LocalPlayer

local WIN_FACE = Color3.fromHex("#C0C0C0")
local WIN_FIELD = Color3.fromHex("#FFFFFF")
local WIN_NOTE = Color3.fromHex("#FFFFE1")
local WIN_NAVY = Color3.fromHex("#000080")
local WIN_GREEN = Color3.fromHex("#006633")
local WIN_READY = Color3.fromHex("#8CE99A")
local WIN_ALERT = Color3.fromHex("#C81E1E")
local WIN_DARK = Color3.fromHex("#0A0A0A")

local HudController = {}

local function styleWin95Window(frame: Frame, borderColor: Color3?)
	frame.BackgroundColor3 = WIN_FACE
	frame.BorderSizePixel = 0
	local stroke = Instance.new("UIStroke")
	stroke.Color = borderColor or WIN_DARK
	stroke.Thickness = 2
	stroke.Parent = frame
end

local function makeTitleBar(parent: Frame, titleText: string, bgColor: Color3?): TextLabel
	local bar = Instance.new("TextLabel")
	bar.Name = "TitleBar"
	bar.Size = UDim2.new(1, -6, 0, 22)
	bar.Position = UDim2.fromOffset(3, 3)
	bar.BackgroundColor3 = bgColor or WIN_NAVY
	bar.BorderSizePixel = 0
	bar.Font = Enum.Font.GothamBold
	bar.TextSize = 12
	bar.TextColor3 = Color3.new(1, 1, 1)
	bar.TextXAlignment = Enum.TextXAlignment.Left
	bar.Text = `  {titleText}`
	bar.Parent = parent
	return bar
end

local function formatFlipClock(sec: number): (string, string, string)
	local s = math.max(0, math.floor(sec))
	local mm = math.floor(s / 60) % 60
	local ss = s % 60
	return "18", string.format("%02d", mm), string.format("%02d", ss)
end

function HudController.init()
	local playerGui = LocalPlayer:WaitForChild("PlayerGui")
	local initLoc = Localization.getTable(ClientState.locale)

	-- 1. Fullscreen Red Tension Vignette (FullScreen inset)
	local vignetteGui = Instance.new("ScreenGui")
	vignetteGui.Name = "QS_VignetteGui"
	vignetteGui.ResetOnSpawn = false
	vignetteGui.IgnoreGuiInset = true
	vignetteGui.DisplayOrder = 1
	vignetteGui.Parent = playerGui

	local vignetteFrame = Instance.new("Frame")
	vignetteFrame.Size = UDim2.fromScale(1, 1)
	vignetteFrame.BackgroundColor3 = Color3.fromRGB(190, 20, 20)
	vignetteFrame.BackgroundTransparency = 1
	vignetteFrame.BorderSizePixel = 0
	vignetteFrame.Active = false
	vignetteFrame.Parent = vignetteGui

	-- 2. Main Win95 Workstation HUD (CoreUISafeInsets prevents Topbar overlap! Audit Fix B1)
	local hudGui = Instance.new("ScreenGui")
	hudGui.Name = "QS_Win95Hud"
	hudGui.ResetOnSpawn = false
	hudGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	hudGui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	hudGui.DisplayOrder = 5
	hudGui.Parent = playerGui

	-- Solo Shift Quick Bar (Top-Left above MidLeftStack, visible whenever 1 human player is in SoloTrial or solo-vs-bots Racing!)
	local soloBar = Instance.new("Frame")
	soloBar.Name = "SoloControlBar"
	soloBar.Position = UDim2.fromOffset(10, 8)
	soloBar.Size = UDim2.fromOffset(228, 30)
	soloBar.BackgroundTransparency = 1
	soloBar.Visible = false
	soloBar.Parent = hudGui

	local returnLobbyBtn = Instance.new("TextButton")
	returnLobbyBtn.Name = "ReturnLobbyBtn"
	returnLobbyBtn.Size = UDim2.fromOffset(112, 28)
	returnLobbyBtn.BackgroundColor3 = WIN_NOTE
	returnLobbyBtn.BorderSizePixel = 2
	returnLobbyBtn.BorderColor3 = WIN_DARK
	returnLobbyBtn.Font = Enum.Font.GothamBlack
	returnLobbyBtn.TextSize = 10
	returnLobbyBtn.TextColor3 = WIN_DARK
	returnLobbyBtn.Text = "↩ LOBBY / SHOP"
	returnLobbyBtn.Parent = soloBar

	returnLobbyBtn.Activated:Connect(function()
		AudioLightingController.playUiSfx("uiClick")
		Remotes.Reliable("MatchControlReq"):FireServer("ReturnToLobby")
	end)

	local quickBotsBtn = Instance.new("TextButton")
	quickBotsBtn.Name = "QuickBotsBtn"
	quickBotsBtn.Position = UDim2.fromOffset(118, 0)
	quickBotsBtn.Size = UDim2.fromOffset(110, 28)
	quickBotsBtn.BackgroundColor3 = WIN_READY
	quickBotsBtn.BorderSizePixel = 2
	quickBotsBtn.BorderColor3 = WIN_DARK
	quickBotsBtn.Font = Enum.Font.GothamBlack
	quickBotsBtn.TextSize = 10
	quickBotsBtn.TextColor3 = WIN_DARK
	quickBotsBtn.Text = "▶ 8-BOT RACE"
	quickBotsBtn.Parent = soloBar

	quickBotsBtn.Activated:Connect(function()
		AudioLightingController.playUiSfx("start")
		if ClientState.phase == "Racing" then
			Remotes.Reliable("MatchControlReq"):FireServer("StartSolo")
		else
			Remotes.Reliable("MatchControlReq"):FireServer("StartWithBots")
		end
	end)

	-- Top-Center Mechanical Flip Clock + Live Escaped Counter (`OUT: X/Y`) + Phase / Cutoff Ticker
	local topCenter = Instance.new("Frame")
	topCenter.Name = "TopCenterClock"
	topCenter.AnchorPoint = Vector2.new(0.5, 0)
	topCenter.Position = UDim2.new(0.5, 0, 0, 4)
	topCenter.Size = UDim2.fromOffset(280, 70)
	topCenter.BackgroundTransparency = 1
	topCenter.Parent = hudGui

	local clockCase = Instance.new("Frame")
	clockCase.AnchorPoint = Vector2.new(0.5, 0)
	clockCase.Position = UDim2.fromScale(0.5, 0)
	clockCase.Size = UDim2.fromOffset(186, 44)
	clockCase.BackgroundColor3 = Color3.fromHex("#EFECE4")
	clockCase.BorderSizePixel = 0
	clockCase.Parent = topCenter

	local clockCorner = Instance.new("UICorner")
	clockCorner.CornerRadius = UDim.new(0, 10)
	clockCorner.Parent = clockCase

	local clockStroke = Instance.new("UIStroke")
	clockStroke.Color = WIN_DARK
	clockStroke.Thickness = 2
	clockStroke.Parent = clockCase

	local clockDigitsLabel = Instance.new("TextLabel")
	clockDigitsLabel.Size = UDim2.new(1, -22, 1, -6)
	clockDigitsLabel.Position = UDim2.fromOffset(6, 3)
	clockDigitsLabel.BackgroundColor3 = Color3.fromHex("#121212")
	clockDigitsLabel.TextColor3 = Color3.fromHex("#EAE6DC")
	clockDigitsLabel.Font = Enum.Font.Code
	clockDigitsLabel.TextSize = 24
	clockDigitsLabel.Text = "18:00:00"
	clockDigitsLabel.Parent = clockCase

	local dcCorner = Instance.new("UICorner")
	dcCorner.CornerRadius = UDim.new(0, 6)
	dcCorner.Parent = clockDigitsLabel

	local urgencyLamp = Instance.new("Frame")
	urgencyLamp.AnchorPoint = Vector2.new(1, 0.5)
	urgencyLamp.Position = UDim2.new(1, -6, 0.5, 0)
	urgencyLamp.Size = UDim2.fromOffset(8, 8)
	urgencyLamp.BackgroundColor3 = Color3.fromHex("#8A241E")
	urgencyLamp.Parent = clockCase

	local lampCorner = Instance.new("UICorner")
	lampCorner.CornerRadius = UDim.new(1, 0)
	lampCorner.Parent = urgencyLamp

	-- Live Escaped Racer Counter Pill (`OUT: 2/6`) next to Flip Clock
	local escapedBadge = Instance.new("TextLabel")
	escapedBadge.Name = "EscapedCounterBadge"
	escapedBadge.AnchorPoint = Vector2.new(0, 0.5)
	escapedBadge.Position = UDim2.new(0.5, 99, 0, 22)
	escapedBadge.Size = UDim2.fromOffset(72, 24)
	escapedBadge.BackgroundColor3 = WIN_GREEN
	escapedBadge.BorderSizePixel = 0
	escapedBadge.Font = Enum.Font.GothamBlack
	escapedBadge.TextSize = 11
	escapedBadge.TextColor3 = Color3.new(1, 1, 1)
	escapedBadge.Text = "OUT: 0/6"
	escapedBadge.Visible = false
	escapedBadge.Parent = topCenter
	Instance.new("UICorner", escapedBadge).CornerRadius = UDim.new(0, 6)
	local ebStroke = Instance.new("UIStroke", escapedBadge)
	ebStroke.Color = WIN_DARK
	ebStroke.Thickness = 1.8

	local phaseTicker = Instance.new("TextLabel")
	phaseTicker.AnchorPoint = Vector2.new(0.5, 0)
	phaseTicker.Position = UDim2.new(0.5, 0, 0, 48)
	phaseTicker.Size = UDim2.fromOffset(320, 20)
	phaseTicker.BackgroundColor3 = WIN_NAVY
	phaseTicker.TextColor3 = Color3.new(1, 1, 1)
	phaseTicker.Font = Enum.Font.GothamBold
	phaseTicker.TextScaled = true
	phaseTicker.Text = initLoc.phase.Intermission
	phaseTicker.Parent = topCenter

	local ptConstraint = Instance.new("UITextSizeConstraint")
	ptConstraint.MinTextSize = 9
	ptConstraint.MaxTextSize = 12
	ptConstraint.Parent = phaseTicker

	local ptPad = Instance.new("UIPadding")
	ptPad.PaddingLeft = UDim.new(0, 6)
	ptPad.PaddingRight = UDim.new(0, 6)
	ptPad.Parent = phaseTicker

	local ptStroke = Instance.new("UIStroke")
	ptStroke.Color = WIN_DARK
	ptStroke.Thickness = 1.5
	ptStroke.Parent = phaseTicker

	-- Mid-Left Stack (Safely below Roblox Top-Left Experience Controls! Audit Fix B1)
	local leftStack = Instance.new("Frame")
	leftStack.Name = "MidLeftStack"
	leftStack.Position = UDim2.new(0, 10, 0, 56)
	leftStack.Size = UDim2.fromOffset(228, 165)
	leftStack.BackgroundTransparency = 1
	leftStack.Parent = hudGui

	local stealthPill = Instance.new("Frame")
	stealthPill.Size = UDim2.new(1, 0, 0, 30)
	styleWin95Window(stealthPill)
	stealthPill.BackgroundColor3 = Color3.fromHex("#D4E8D4")
	stealthPill.Parent = leftStack

	local stealthLed = Instance.new("Frame")
	stealthLed.Position = UDim2.fromOffset(9, 9)
	stealthLed.Size = UDim2.fromOffset(12, 12)
	stealthLed.BackgroundColor3 = Color3.fromHex("#16A34A")
	stealthLed.BorderSizePixel = 1
	stealthLed.BorderColor3 = WIN_DARK
	stealthLed.Parent = stealthPill

	local stealthLabel = Instance.new("TextLabel")
	stealthLabel.Position = UDim2.fromOffset(28, 0)
	stealthLabel.Size = UDim2.new(1, -34, 1, 0)
	stealthLabel.BackgroundTransparency = 1
	stealthLabel.Font = Enum.Font.GothamBlack
	stealthLabel.TextSize = 13
	stealthLabel.TextXAlignment = Enum.TextXAlignment.Left
	stealthLabel.TextColor3 = Color3.fromHex("#06401B")
	stealthLabel.Text = initLoc.stealth.normal
	stealthLabel.Parent = stealthPill

	local checklistWin = Instance.new("Frame")
	checklistWin.Position = UDim2.fromOffset(0, 36)
	checklistWin.Size = UDim2.new(1, 0, 0, 84)
	styleWin95Window(checklistWin)
	checklistWin.Parent = leftStack

	local dayTitleBar = makeTitleBar(checklistWin, "MONDAY · CLEAN BREAK", WIN_NAVY)

	local checkField = Instance.new("Frame")
	checkField.Position = UDim2.fromOffset(4, 28)
	checkField.Size = UDim2.new(1, -8, 1, -32)
	checkField.BackgroundColor3 = WIN_FIELD
	checkField.BorderSizePixel = 1
	checkField.BorderColor3 = Color3.fromHex("#808080")
	checkField.Parent = checklistWin

	local task1Label = Instance.new("TextLabel")
	task1Label.Position = UDim2.fromOffset(6, 3)
	task1Label.Size = UDim2.new(1, -12, 0, 22)
	task1Label.BackgroundTransparency = 1
	task1Label.Font = Enum.Font.GothamBold
	task1Label.TextSize = 11
	task1Label.TextXAlignment = Enum.TextXAlignment.Left
	task1Label.TextColor3 = WIN_DARK
	task1Label.Text = "[ ] Tap Timecard"
	task1Label.Parent = checkField

	local task2Label = Instance.new("TextLabel")
	task2Label.Position = UDim2.fromOffset(6, 25)
	task2Label.Size = UDim2.new(1, -12, 0, 22)
	task2Label.BackgroundTransparency = 1
	task2Label.Font = Enum.Font.GothamBold
	task2Label.TextSize = 11
	task2Label.TextXAlignment = Enum.TextXAlignment.Left
	task2Label.TextColor3 = WIN_DARK
	task2Label.Text = `[ ] {initLoc.reachExit}`
	task2Label.Parent = checkField

	local heldBadge = Instance.new("TextButton")
	heldBadge.Position = UDim2.fromOffset(0, 126)
	heldBadge.Size = UDim2.new(1, 0, 0, 28)
	heldBadge.BackgroundColor3 = Color3.fromHex("#FFE14A")
	heldBadge.BorderSizePixel = 2
	heldBadge.BorderColor3 = WIN_DARK
	heldBadge.Font = Enum.Font.GothamBlack
	heldBadge.TextSize = 11
	heldBadge.TextColor3 = WIN_DARK
	heldBadge.Text = ""
	heldBadge.Visible = false
	heldBadge.Parent = leftStack
	heldBadge.Activated:Connect(InputController.triggerThrow)

	-- Center Toast, Context Prompt & FTUE Hint Banner
	local centerNotes = Instance.new("Frame")
	centerNotes.AnchorPoint = Vector2.new(0.5, 0)
	centerNotes.Position = UDim2.new(0.5, 0, 0, 76)
	centerNotes.Size = UDim2.fromOffset(330, 88)
	centerNotes.BackgroundTransparency = 1
	centerNotes.Parent = hudGui

	local toastStrip = Instance.new("TextLabel")
	toastStrip.Size = UDim2.new(1, 0, 0, 26)
	toastStrip.BackgroundColor3 = WIN_NOTE
	toastStrip.BorderSizePixel = 1
	toastStrip.BorderColor3 = WIN_DARK
	toastStrip.Font = Enum.Font.GothamBold
	toastStrip.TextSize = 12
	toastStrip.TextWrapped = true
	toastStrip.TextColor3 = WIN_DARK
	toastStrip.Visible = false
	toastStrip.Parent = centerNotes

	local promptStrip = Instance.new("TextLabel")
	promptStrip.Position = UDim2.fromOffset(0, 30)
	promptStrip.Size = UDim2.new(1, 0, 0, 28)
	promptStrip.BackgroundColor3 = WIN_NAVY
	promptStrip.BorderSizePixel = 2
	promptStrip.BorderColor3 = WIN_FACE
	promptStrip.Font = Enum.Font.GothamBlack
	promptStrip.TextSize = 13
	promptStrip.TextColor3 = Color3.new(1, 1, 1)
	promptStrip.Visible = false
	promptStrip.Parent = centerNotes

	local ftueStrip = Instance.new("TextLabel")
	ftueStrip.Position = UDim2.fromOffset(0, 62)
	ftueStrip.Size = UDim2.new(1, 0, 0, 24)
	ftueStrip.BackgroundColor3 = Color3.fromHex("#FFE14A")
	ftueStrip.BorderSizePixel = 1
	ftueStrip.BorderColor3 = WIN_DARK
	ftueStrip.Font = Enum.Font.GothamBlack
	ftueStrip.TextSize = 12
	ftueStrip.TextColor3 = WIN_DARK
	ftueStrip.Visible = false
	ftueStrip.Parent = centerNotes

	-- Center Status Lockout / Grace Shield Countdown Progress Bar (P0 #2)
	local statusBarWin = Instance.new("Frame")
	statusBarWin.Name = "StatusCountdownBar"
	statusBarWin.AnchorPoint = Vector2.new(0.5, 1)
	statusBarWin.Position = UDim2.new(0.5, 0, 1, -148)
	statusBarWin.Size = UDim2.fromOffset(296, 40)
	styleWin95Window(statusBarWin)
	statusBarWin.Visible = false
	statusBarWin.ZIndex = 7
	statusBarWin.Parent = hudGui

	local statusBarLabel = Instance.new("TextLabel")
	statusBarLabel.Position = UDim2.fromOffset(6, 3)
	statusBarLabel.Size = UDim2.new(1, -12, 0, 20)
	statusBarLabel.BackgroundTransparency = 1
	statusBarLabel.Font = Enum.Font.GothamBlack
	statusBarLabel.TextScaled = true
	statusBarLabel.TextColor3 = WIN_DARK
	statusBarLabel.Text = ""
	statusBarLabel.Parent = statusBarWin
	local sblConstraint = Instance.new("UITextSizeConstraint", statusBarLabel)
	sblConstraint.MinTextSize = 9
	sblConstraint.MaxTextSize = 12

	local statusTrack = Instance.new("Frame")
	statusTrack.Position = UDim2.fromOffset(6, 25)
	statusTrack.Size = UDim2.new(1, -12, 0, 10)
	statusTrack.BackgroundColor3 = Color3.fromHex("#22252A")
	statusTrack.BorderSizePixel = 1
	statusTrack.BorderColor3 = WIN_DARK
	statusTrack.Parent = statusBarWin

	local statusFill = Instance.new("Frame")
	statusFill.Size = UDim2.fromScale(1, 1)
	statusFill.BackgroundColor3 = WIN_ALERT
	statusFill.BorderSizePixel = 0
	statusFill.Parent = statusTrack

	-- Top-Right Utility Pill ([?], [Mute], [EN/粵], [AFK]) + Invite Button + Sabotage Killfeed
	local rightFeed = Instance.new("Frame")
	rightFeed.Name = "TopRightCluster"
	rightFeed.AnchorPoint = Vector2.new(1, 0)
	rightFeed.Position = UDim2.new(1, -10, 0, 8)
	rightFeed.Size = UDim2.fromOffset(250, 152)
	rightFeed.BackgroundTransparency = 1
	rightFeed.Parent = hudGui

	local utilRow = Instance.new("Frame")
	utilRow.Name = "UtilityToolbar"
	utilRow.Size = UDim2.new(1, 0, 0, 26)
	utilRow.BackgroundTransparency = 1
	utilRow.Parent = rightFeed

	local function makeUtilBtn(name: string, posX: number, width: number, bg: Color3, txt: string): TextButton
		local b = Instance.new("TextButton")
		b.Name = name
		b.AnchorPoint = Vector2.new(1, 0)
		b.Position = UDim2.new(1, -posX, 0, 0)
		b.Size = UDim2.fromOffset(width, 25)
		b.BackgroundColor3 = bg
		b.BorderSizePixel = 2
		b.BorderColor3 = WIN_DARK
		b.Font = Enum.Font.GothamBlack
		b.TextSize = 11
		b.TextColor3 = WIN_DARK
		b.Text = txt
		b.Parent = utilRow
		return b
	end

	local helpBtn = makeUtilBtn("HowToBtn", 0, 32, Color3.fromHex("#FFE14A"), "?")
	local muteBtn = makeUtilBtn("MuteBtn", 36, 36, WIN_FACE, "🔊")
	local langBtn = makeUtilBtn("LangBtn", 76, 46, WIN_NOTE, "粵/EN")
	local afkBtn = makeUtilBtn("AfkBtn", 126, 78, WIN_FACE, "AFK: OFF")

	helpBtn.Activated:Connect(function()
		ClientState.howToOpen = not ClientState.howToOpen
		AudioLightingController.playUiSfx("uiClick")
	end)

	muteBtn.Activated:Connect(function()
		AudioLightingController.toggleMute()
	end)

	local lastPodiumPayload: any = nil
	local renderPodiumPayload: ((data: any) -> ())? = nil

	langBtn.Activated:Connect(function()
		ClientState.locale = if ClientState.locale == "zh-HK" then "en" else "zh-HK"
		AudioLightingController.playUiSfx("uiClick")
		ShopHudController.refresh()
		if lastPodiumPayload and renderPodiumPayload then
			renderPodiumPayload(lastPodiumPayload)
		end
	end)

	afkBtn.Activated:Connect(function()
		AudioLightingController.playUiSfx("uiClick")
		Remotes.Reliable("MatchControlReq"):FireServer("ToggleAFK")
	end)

	local inviteBtn = Instance.new("TextButton")
	inviteBtn.Position = UDim2.fromOffset(0, 30)
	inviteBtn.Size = UDim2.new(1, 0, 0, 28)
	inviteBtn.BackgroundColor3 = Color3.fromHex("#FFE14A")
	inviteBtn.BorderSizePixel = 2
	inviteBtn.BorderColor3 = WIN_DARK
	inviteBtn.Font = Enum.Font.GothamBlack
	inviteBtn.TextSize = 11
	inviteBtn.TextColor3 = WIN_DARK
	inviteBtn.Text = "+ INVITE COWORKERS (+15% PAY!)"
	inviteBtn.Parent = rightFeed

	inviteBtn.Activated:Connect(function()
		pcall(function()
			SocialService:PromptGameInvite(LocalPlayer)
		end)
	end)

	local feedLabels: { TextLabel } = {}
	for i = 1, 3 do
		local fl = Instance.new("TextLabel")
		fl.Position = UDim2.fromOffset(0, 32 + (i - 1) * 25)
		fl.Size = UDim2.new(1, 0, 0, 22)
		fl.BackgroundColor3 = WIN_NOTE
		fl.BackgroundTransparency = 0.1
		fl.BorderSizePixel = 1
		fl.BorderColor3 = WIN_DARK
		fl.Font = Enum.Font.GothamBold
		fl.TextSize = 11
		fl.TextTruncate = Enum.TextTruncate.AtEnd
		fl.TextColor3 = WIN_DARK
		fl.Visible = false
		fl.Parent = rightFeed
		table.insert(feedLabels, fl)
	end

	local feedEntries: { { textEn: string, textZh: string, expiresAt: number } } = {}
	local function pushKillfeed(textEn: string, textZh: string)
		table.insert(feedEntries, 1, { textEn = textEn, textZh = textZh, expiresAt = os.clock() + 5.5 })
		while #feedEntries > 3 do
			table.remove(feedEntries)
		end
	end

	-- Static Blueprint Win95 Floorplan Minimap (Responsive Docking + Collapse Toggle + 8 Rival Dots!)
	local minimapWin = Instance.new("Frame")
	minimapWin.Name = "Win95Minimap"
	minimapWin.AnchorPoint = Vector2.new(0.5, 1)
	minimapWin.Position = UDim2.new(0.5, 0, 1, -8)
	minimapWin.Size = UDim2.fromOffset(172, 134)
	styleWin95Window(minimapWin)
	minimapWin.Parent = hudGui

	local mapToggleBtn = Instance.new("TextButton")
	mapToggleBtn.Name = "MinimapHeaderBtn"
	mapToggleBtn.Position = UDim2.fromOffset(3, 3)
	mapToggleBtn.Size = UDim2.new(1, -6, 0, 16)
	mapToggleBtn.BackgroundColor3 = WIN_NAVY
	mapToggleBtn.BorderSizePixel = 0
	mapToggleBtn.Font = Enum.Font.GothamBlack
	mapToggleBtn.TextSize = 10
	mapToggleBtn.TextColor3 = Color3.new(1, 1, 1)
	mapToggleBtn.Text = "MAP ▾"
	mapToggleBtn.Parent = minimapWin

	mapToggleBtn.Activated:Connect(function()
		ClientState.minimapCollapsed = not ClientState.minimapCollapsed
		AudioLightingController.playUiSfx("uiClick")
	end)

	local mapCanvas = Instance.new("Frame")
	mapCanvas.Position = UDim2.fromOffset(4, 21)
	mapCanvas.Size = UDim2.new(1, -8, 1, -25)
	mapCanvas.BackgroundColor3 = Color3.fromHex("#F2F1EC")
	mapCanvas.BorderSizePixel = 1
	mapCanvas.BorderColor3 = Color3.fromHex("#808080")
	mapCanvas.ClipsDescendants = true
	mapCanvas.Parent = minimapWin

	-- Bake static blueprint furniture & walls ONCE into mapCanvas
	for _, spec in ipairs(OfficeLayoutConfig.BaseParts) do
		if spec.kind ~= "cover" then
			local block = Instance.new("Frame")
			block.BorderSizePixel = 0
			block.Position = UDim2.fromScale((spec.x - spec.w * 0.5) / GameConfig.FloorWidth, (spec.z - spec.d * 0.5) / GameConfig.FloorHeight)
			block.Size = UDim2.fromScale(spec.w / GameConfig.FloorWidth, spec.d / GameConfig.FloorHeight)
			block.BackgroundColor3 = if spec.kind == "glass"
				then Color3.fromHex("#8FC3D9")
				elseif (spec.kind == "tall" or spec.kind == "interior") then Color3.fromHex("#8A7F70")
				else Color3.fromHex("#CBB898")
			block.Parent = mapCanvas
		end
	end

	local ez = OfficeLayoutConfig.ExitZone
	local exitMiniBar = Instance.new("Frame")
	exitMiniBar.BorderSizePixel = 0
	exitMiniBar.Position = UDim2.fromScale(ez.minX / GameConfig.FloorWidth, 0)
	exitMiniBar.Size = UDim2.fromScale((ez.maxX - ez.minX) / GameConfig.FloorWidth, 0.06)
	exitMiniBar.BackgroundColor3 = Color3.fromHex("#3DBA6A")
	exitMiniBar.ZIndex = 3
	exitMiniBar.Parent = mapCanvas

	local objMiniDot = Instance.new("Frame")
	objMiniDot.AnchorPoint = Vector2.new(0.5, 0.5)
	objMiniDot.Size = UDim2.fromOffset(10, 10)
	objMiniDot.BackgroundColor3 = Color3.fromHex("#FF9F1A")
	objMiniDot.ZIndex = 4
	objMiniDot.Visible = false
	objMiniDot.Parent = mapCanvas
	Instance.new("UICorner", objMiniDot).CornerRadius = UDim.new(1, 0)

	-- 8 Pooled Color-Coded Rival Racer Dots (Humans + AI Coworker Bots!)
	local rivalMiniDots: { Frame } = {}
	for i = 1, 8 do
		local rDot = Instance.new("Frame")
		rDot.Name = `RivalDot_{i}`
		rDot.AnchorPoint = Vector2.new(0.5, 0.5)
		rDot.Size = UDim2.fromOffset(6, 6)
		rDot.BackgroundColor3 = GameConfig.RacerColors[((i - 1) % #GameConfig.RacerColors) + 1]
		rDot.ZIndex = 5
		rDot.Visible = false
		rDot.Parent = mapCanvas
		Instance.new("UICorner", rDot).CornerRadius = UDim.new(1, 0)
		local rs = Instance.new("UIStroke", rDot)
		rs.Color = WIN_DARK
		rs.Thickness = 1
		table.insert(rivalMiniDots, rDot)
	end

	local myMiniDot = Instance.new("Frame")
	myMiniDot.AnchorPoint = Vector2.new(0.5, 0.5)
	myMiniDot.Size = UDim2.fromOffset(8, 8)
	myMiniDot.BackgroundColor3 = WIN_DARK
	myMiniDot.ZIndex = 7
	myMiniDot.Parent = mapCanvas
	Instance.new("UICorner", myMiniDot).CornerRadius = UDim.new(1, 0)
	local myDotStroke = Instance.new("UIStroke")
	myDotStroke.Color = Color3.fromHex("#FFE14A")
	myDotStroke.Thickness = 1.8
	myDotStroke.Parent = myMiniDot

	local npcMiniDots: { [number]: Frame } = {}
	for _, spec in ipairs(CastConfig.List) do
		if spec.role ~= "trainer" then
			local dot = Instance.new("Frame")
			dot.AnchorPoint = Vector2.new(0.5, 0.5)
			local sz = if spec.role == "boss" then 8 else 6
			dot.Size = UDim2.fromOffset(sz, sz)
			dot.BackgroundColor3 = if spec.role == "boss"
				then Color3.fromHex("#E53935")
				elseif spec.role == "hr" then Color3.fromHex("#9B5DE5")
				else Color3.fromHex("#E07A3D")
			dot.ZIndex = 6
			dot.Visible = false
			dot.Parent = mapCanvas
			Instance.new("UICorner", dot).CornerRadius = UDim.new(1, 0)
			npcMiniDots[spec.numId] = dot
		end
	end

	-- Mobile/Touch Right-Thumb Action Buttons (Hidden on Desktop Keyboard/Mouse in favor of sleek PC Keybind Strip!)
	local actionCluster = Instance.new("Frame")
	actionCluster.Name = "RightActionCluster"
	actionCluster.AnchorPoint = Vector2.new(1, 1)
	actionCluster.Position = UDim2.new(1, -14, 1, -18)
	actionCluster.Size = UDim2.fromOffset(172, 182)
	actionCluster.BackgroundTransparency = 1
	actionCluster.Visible = false
	actionCluster.Parent = hudGui

	local function makeActionBtn(name: string, label: string, pos: UDim2, size: UDim2, bg: Color3): TextButton
		local btn = Instance.new("TextButton")
		btn.Name = name
		btn.Position = pos
		btn.Size = size
		btn.BackgroundColor3 = bg
		btn.BorderSizePixel = 0
		btn.Font = Enum.Font.GothamBlack
		btn.TextSize = 12
		btn.TextColor3 = WIN_DARK
		btn.Text = label
		btn.Parent = actionCluster

		local c = Instance.new("UICorner")
		c.CornerRadius = UDim.new(0, 8)
		c.Parent = btn

		local s = Instance.new("UIStroke")
		s.Color = WIN_DARK
		s.Thickness = 2.5
		s.Parent = btn
		return btn
	end

	local crouchBtn = makeActionBtn("CrouchBtn", initLoc.ui.crouch, UDim2.new(1, -78, 1, -72), UDim2.fromOffset(78, 68), WIN_FACE)
	local useBtn = makeActionBtn("UseBtn", initLoc.actUse, UDim2.new(0, 0, 1, -72), UDim2.fromOffset(84, 68), Color3.fromHex("#D5DCE2"))
	local throwBtn = makeActionBtn("ThrowBtn", initLoc.actThrow, UDim2.new(1, -108, 0, 16), UDim2.fromOffset(108, 56), Color3.fromHex("#FFE14A"))
	local dropBtn = makeActionBtn("DropBtn", "DROP", UDim2.new(0, 0, 0, 24), UDim2.fromOffset(56, 44), WIN_NOTE)
	throwBtn.Visible = false
	dropBtn.Visible = false

	crouchBtn.Activated:Connect(InputController.triggerCrouchToggle)
	useBtn.Activated:Connect(InputController.triggerInteract)
	throwBtn.Activated:Connect(InputController.triggerThrow)
	dropBtn.Activated:Connect(InputController.triggerDropItem)

	-- Sleek Desktop PC Keybind Strip (Bottom-Right, shown only on Keyboard/Mouse during active shifts!)
	local pcKeybindStrip = Instance.new("TextLabel")
	pcKeybindStrip.Name = "PcKeybindStrip"
	pcKeybindStrip.AnchorPoint = Vector2.new(1, 1)
	pcKeybindStrip.Position = UDim2.new(1, -10, 1, -8)
	pcKeybindStrip.Size = UDim2.fromOffset(346, 22)
	pcKeybindStrip.BackgroundColor3 = Color3.fromHex("#12161C")
	pcKeybindStrip.BackgroundTransparency = 0.18
	pcKeybindStrip.BorderSizePixel = 0
	pcKeybindStrip.Font = Enum.Font.GothamBold
	pcKeybindStrip.TextSize = 10
	pcKeybindStrip.TextColor3 = Color3.fromHex("#EAE6DC")
	pcKeybindStrip.Text = initLoc.ui.pcKeybinds
	pcKeybindStrip.Visible = false
	pcKeybindStrip.Parent = hudGui
	Instance.new("UICorner", pcKeybindStrip).CornerRadius = UDim.new(0, 6)

	-- Center Social Hold Mash Button ("NOD POLITELY!")
	local mashBtn = Instance.new("TextButton")
	mashBtn.Name = "SocialMashBtn"
	mashBtn.AnchorPoint = Vector2.new(0.5, 0.5)
	mashBtn.Position = UDim2.fromScale(0.5, 0.64)
	mashBtn.Size = UDim2.fromOffset(230, 56)
	mashBtn.BackgroundColor3 = Color3.fromHex("#FFE14A")
	mashBtn.Font = Enum.Font.GothamBlack
	mashBtn.TextSize = 16
	mashBtn.TextColor3 = WIN_DARK
	mashBtn.Text = `[SPACE / TAP] {initLoc.actMash}`
	mashBtn.Visible = false
	mashBtn.Parent = hudGui
	Instance.new("UICorner", mashBtn).CornerRadius = UDim.new(0, 8)
	local ms = Instance.new("UIStroke", mashBtn)
	ms.Color = WIN_DARK
	ms.Thickness = 3
	mashBtn.Activated:Connect(InputController.triggerSocialMash)

	-- Spectator Bar (Audit Fix C1: Top-Down Overview / Follow Racer / Practice Stealth)
	local specBar = Instance.new("Frame")
	specBar.AnchorPoint = Vector2.new(0.5, 1)
	specBar.Position = UDim2.new(0.5, 0, 1, -148)
	specBar.Size = UDim2.fromOffset(330, 34)
	styleWin95Window(specBar)
	specBar.Visible = false
	specBar.Parent = hudGui

	local function makeSpecTab(txt: string, xScale: number, onClick: () -> ()): TextButton
		local b = Instance.new("TextButton")
		b.Position = UDim2.new(xScale, 3, 0, 3)
		b.Size = UDim2.new(0.333, -6, 1, -6)
		b.BackgroundColor3 = WIN_FIELD
		b.BorderSizePixel = 1
		b.BorderColor3 = WIN_DARK
		b.Font = Enum.Font.GothamBold
		b.TextSize = 11
		b.TextColor3 = WIN_DARK
		b.Text = txt
		b.Parent = specBar
		b.Activated:Connect(onClick)
		return b
	end

	local specTopTab = makeSpecTab(initLoc.ui.topView, 0.0, function()
		ClientState.spectateMode = "overview"
	end)
	local specNextTab = makeSpecTab(initLoc.ui.nextRacer, 0.333, function()
		ClientState.spectateMode = "follow"
		ClientState.spectateTargetIndex += 1
	end)
	local specPracticeTab = makeSpecTab(initLoc.ui.practiceBear, 0.666, function()
		ClientState.spectateMode = "practice"
		Remotes.Reliable("SpectateReq"):FireServer(true)
	end)

	-- Win95 Podium Results & Comedic Superlatives Modal (+ UIScale & [▶ NEXT SHIFT] Ready Button!)
	local podiumModal = Instance.new("Frame")
	podiumModal.Name = "PodiumModal"
	podiumModal.AnchorPoint = Vector2.new(0.5, 0.5)
	podiumModal.Position = UDim2.fromScale(0.5, 0.49)
	podiumModal.Size = UDim2.fromOffset(424, 318)
	podiumModal.ZIndex = 12
	styleWin95Window(podiumModal)
	podiumModal.Visible = false
	podiumModal.Parent = hudGui

	local podiumScale = Instance.new("UIScale")
	podiumScale.Scale = 1.0
	podiumScale.Parent = podiumModal

	local podiumTitle = makeTitleBar(podiumModal, "18:00 SHIFT RESULTS — ELEVATOR PODIUM", WIN_NAVY)

	local podiumCloseBtn = Instance.new("TextButton")
	podiumCloseBtn.Name = "ClosePodiumBtn"
	podiumCloseBtn.AnchorPoint = Vector2.new(1, 0)
	podiumCloseBtn.Position = UDim2.new(1, -5, 0, 4)
	podiumCloseBtn.Size = UDim2.fromOffset(28, 20)
	podiumCloseBtn.BackgroundColor3 = Color3.fromHex("#D93829")
	podiumCloseBtn.BorderSizePixel = 1
	podiumCloseBtn.BorderColor3 = WIN_DARK
	podiumCloseBtn.Font = Enum.Font.GothamBlack
	podiumCloseBtn.TextSize = 12
	podiumCloseBtn.TextColor3 = Color3.new(1, 1, 1)
	podiumCloseBtn.Text = "✕"
	podiumCloseBtn.ZIndex = 14
	podiumCloseBtn.Parent = podiumModal

	podiumCloseBtn.Activated:Connect(function()
		ClientState.podiumDismissed = true
		podiumModal.Visible = false
		AudioLightingController.playUiSfx("uiClick")
	end)

	local podiumBody = Instance.new("TextLabel")
	podiumBody.Position = UDim2.fromOffset(10, 30)
	podiumBody.Size = UDim2.new(1, -20, 1, -74)
	podiumBody.BackgroundColor3 = WIN_FIELD
	podiumBody.BorderSizePixel = 1
	podiumBody.BorderColor3 = Color3.fromHex("#808080")
	podiumBody.Font = Enum.Font.Code
	podiumBody.TextSize = 12
	podiumBody.TextXAlignment = Enum.TextXAlignment.Left
	podiumBody.TextYAlignment = Enum.TextYAlignment.Top
	podiumBody.TextWrapped = true
	podiumBody.TextColor3 = WIN_DARK
	podiumBody.Text = ""
	podiumBody.ZIndex = 13
	podiumBody.Parent = podiumModal

	local nextShiftBtn = Instance.new("TextButton")
	nextShiftBtn.Name = "ReadyNextShiftBtn"
	nextShiftBtn.AnchorPoint = Vector2.new(1, 1)
	nextShiftBtn.Position = UDim2.new(1, -10, 1, -8)
	nextShiftBtn.Size = UDim2.fromOffset(186, 30)
	nextShiftBtn.BackgroundColor3 = WIN_READY
	nextShiftBtn.BorderSizePixel = 2
	nextShiftBtn.BorderColor3 = WIN_DARK
	nextShiftBtn.Font = Enum.Font.GothamBlack
	nextShiftBtn.TextSize = 12
	nextShiftBtn.TextColor3 = WIN_DARK
	nextShiftBtn.Text = initLoc.ui.nextShiftSolo
	nextShiftBtn.ZIndex = 14
	nextShiftBtn.Parent = podiumModal

	nextShiftBtn.Activated:Connect(function()
		AudioLightingController.playUiSfx("start")
		Remotes.Reliable("MatchControlReq"):FireServer("ReadyNextShift")
	end)

	-- Win95 `[?]` How-To-Play Quick Guide Modal (+ UIScale + Click-Outside Backdrop!)
	local howToBackdrop = Instance.new("TextButton")
	howToBackdrop.Name = "HowToBackdrop"
	howToBackdrop.Position = UDim2.fromOffset(-60, -60)
	howToBackdrop.Size = UDim2.new(1, 120, 1, 120)
	howToBackdrop.BackgroundColor3 = Color3.new(0, 0, 0)
	howToBackdrop.BackgroundTransparency = 0.55
	howToBackdrop.BorderSizePixel = 0
	howToBackdrop.AutoButtonColor = false
	howToBackdrop.Text = ""
	howToBackdrop.ZIndex = 15
	howToBackdrop.Visible = false
	howToBackdrop.Parent = hudGui
	howToBackdrop.Activated:Connect(function()
		ClientState.howToOpen = false
		AudioLightingController.playUiSfx("uiClick")
	end)

	local howToModal = Instance.new("Frame")
	howToModal.Name = "HowToPlayModal"
	howToModal.AnchorPoint = Vector2.new(0.5, 0.5)
	howToModal.Position = UDim2.fromScale(0.5, 0.50)
	howToModal.Size = UDim2.fromOffset(432, 316)
	howToModal.Active = true
	howToModal.ZIndex = 16
	styleWin95Window(howToModal)
	howToModal.Visible = false
	howToModal.Parent = hudGui

	local howToScale = Instance.new("UIScale")
	howToScale.Scale = 1.0
	howToScale.Parent = howToModal

	local howToTitleBar = makeTitleBar(howToModal, initLoc.ui.howToTitle, WIN_NAVY)
	howToTitleBar.ZIndex = 17

	local howToCloseBtn = Instance.new("TextButton")
	howToCloseBtn.AnchorPoint = Vector2.new(1, 0)
	howToCloseBtn.Position = UDim2.new(1, -5, 0, 4)
	howToCloseBtn.Size = UDim2.fromOffset(28, 20)
	howToCloseBtn.BackgroundColor3 = Color3.fromHex("#D93829")
	howToCloseBtn.BorderSizePixel = 1
	howToCloseBtn.BorderColor3 = WIN_DARK
	howToCloseBtn.Font = Enum.Font.GothamBlack
	howToCloseBtn.TextSize = 12
	howToCloseBtn.TextColor3 = Color3.new(1, 1, 1)
	howToCloseBtn.Text = "✕"
	howToCloseBtn.ZIndex = 18
	howToCloseBtn.Parent = howToModal
	howToCloseBtn.Activated:Connect(function()
		ClientState.howToOpen = false
		AudioLightingController.playUiSfx("uiClick")
	end)

	local howToBodyLbl = Instance.new("TextLabel")
	howToBodyLbl.Position = UDim2.fromOffset(10, 30)
	howToBodyLbl.Size = UDim2.new(1, -20, 1, -40)
	howToBodyLbl.BackgroundColor3 = WIN_NOTE
	howToBodyLbl.BorderSizePixel = 1
	howToBodyLbl.BorderColor3 = WIN_DARK
	howToBodyLbl.Font = Enum.Font.GothamBold
	howToBodyLbl.TextSize = 12
	howToBodyLbl.TextXAlignment = Enum.TextXAlignment.Left
	howToBodyLbl.TextYAlignment = Enum.TextYAlignment.Top
	howToBodyLbl.TextWrapped = true
	howToBodyLbl.TextColor3 = WIN_DARK
	howToBodyLbl.Text = initLoc.ui.howToBody
	howToBodyLbl.ZIndex = 17
	howToBodyLbl.Parent = howToModal
	local htbPad = Instance.new("UIPadding", howToBodyLbl)
	htbPad.PaddingTop = UDim.new(0, 8)
	htbPad.PaddingLeft = UDim.new(0, 10)
	htbPad.PaddingRight = UDim.new(0, 10)

	-- FTUE Dotted Floor GPS Beam (First 3 Shifts! Audit Fix C2)
	local gpsAnchorPart = Instance.new("Part")
	gpsAnchorPart.Name = "QS_FtueGpsTarget"
	gpsAnchorPart.Size = Vector3.new(0.4, 0.4, 0.4)
	gpsAnchorPart.Transparency = 1
	gpsAnchorPart.Anchored = true
	gpsAnchorPart.CanCollide = false
	gpsAnchorPart.CanQuery = false
	gpsAnchorPart.CanTouch = false
	gpsAnchorPart.Parent = workspace

	local gpsTargetAtt = Instance.new("Attachment")
	gpsTargetAtt.Parent = gpsAnchorPart

	local gpsPlayerAtt: Attachment? = nil
	local gpsBeam = Instance.new("Beam")
	gpsBeam.Name = "QS_FtueFloorBeam"
	gpsBeam.FaceCamera = true
	gpsBeam.Width0 = 0.65
	gpsBeam.Width1 = 0.65
	gpsBeam.Color = ColorSequence.new(Color3.fromHex("#FFE14A"), Color3.fromHex("#3DBA6A"))
	gpsBeam.Transparency = NumberSequence.new(0.22)
	gpsBeam.LightEmission = 0.85
	gpsBeam.Enabled = false
	gpsBeam.Parent = gpsAnchorPart

	-- Listen to SabotageFeed & PodiumResults (Bilingual EN + zh-HK!)
	Remotes.Reliable("SabotageFeed").OnClientEvent:Connect(function(payload: any)
		if typeof(payload) == "table" and typeof(payload.message) == "string" then
			local txtEn = payload.message
			local txtZh = if typeof(payload.messageZh) == "string" and payload.messageZh ~= ""
				then payload.messageZh
				else txtEn
			if typeof(payload.bucksAwarded) == "number" and payload.bucksAwarded > 0 and payload.actorUserId == LocalPlayer.UserId then
				txtEn = `{txtEn} (+${payload.bucksAwarded})`
				txtZh = `{txtZh} (+${payload.bucksAwarded})`
			end
			pushKillfeed(txtEn, txtZh)
			ClientState.pushToast(if ClientState.locale == "zh-HK" then txtZh else txtEn, 2.8)
		end
	end)

	local function buildPodiumDisplay(data: any)
		local isZh = (ClientState.locale == "zh-HK")
		local loc = Localization.getTable(ClientState.locale)
		local dayStr = if isZh
			then tostring(data.dayNameZh or data.dayNameEn or "收工")
			else string.upper(tostring(data.dayNameEn or "SHIFT"))
		podiumTitle.Text = `  {Localization.format(loc.ui.podiumHeader, dayStr)}`

		local lines: { string } = {}
		local myDailyBonus = 0
		if typeof(data.placements) == "table" then
			for i, pl in ipairs(data.placements) do
				if pl.userId == LocalPlayer.UserId and typeof(pl.dailyFirstBonus) == "number" then
					myDailyBonus = pl.dailyFirstBonus
				end
				if i <= 8 then
					local timeStr = if pl.escaped and typeof(pl.timeSec) == "number"
						then string.format("18:00:%04.1f", pl.timeSec)
						else (if isZh then "強制OT (未出)" else "OVERTIME (DNF)")
					table.insert(
						lines,
						string.format(" #%d %-14s %s  +$%d", i, tostring(pl.displayName), timeStr, tonumber(pl.bucksEarned) or 0)
					)
				end
			end
		end
		if myDailyBonus > 0 then
			table.insert(lines, ` {Localization.format(loc.ui.dailyFirstBonus, myDailyBonus)}`)
		end
		if typeof(data.superlatives) == "table" and #data.superlatives > 0 then
			table.insert(lines, "")
			table.insert(lines, if isZh then " --- 今場辦公室之最 ---" else " --- SHIFT SUPERLATIVES ---")
			for _, sup in ipairs(data.superlatives) do
				local sTitle = if isZh and typeof(sup.titleZh) == "string" then sup.titleZh else tostring(sup.title)
				table.insert(lines, ` * {sTitle}: {sup.winner}`)
			end
		end
		podiumBody.Text = "\n" .. table.concat(lines, "\n")
	end
	renderPodiumPayload = buildPodiumDisplay

	Remotes.Reliable("PodiumResults").OnClientEvent:Connect(function(data: any)
		if typeof(data) ~= "table" then
			return
		end
		lastPodiumPayload = data
		ClientState.podiumDismissed = false
		buildPodiumDisplay(data)
		podiumModal.Visible = true
	end)

	-- Live UI Frame Sync Loop
	RunService.RenderStepped:Connect(function()
		local now = os.clock()
		local isZh = (ClientState.locale == "zh-HK")
		local loc = Localization.getTable(ClientState.locale)
		local inRace = (ClientState.phase == "Racing" or ClientState.phase == "SoloTrial" or ClientState.phase == "SeatedIntro")

		-- Responsive Viewport Scaling & Mobile Portrait Minimap Docking
		local vw = 1024
		local cam = workspace.CurrentCamera
		if cam then
			vw = cam.ViewportSize.X
		end
		local modalScale = if vw < 460 then math.clamp((vw - 16) / 432, 0.66, 1.0) else 1.0
		podiumScale.Scale = modalScale
		howToScale.Scale = modalScale
		phaseTicker.Size = UDim2.fromOffset(math.clamp(vw - 24, 216, 336), 20)

		local compactMobile = (vw < 620)
		local mmCollapsed = ClientState.minimapCollapsed
		mapToggleBtn.Text = if mmCollapsed
			then (if isZh then "地圖 ▴" else "MAP ▴")
			else (if isZh then "地圖 ▾" else "MAP ▾")
		mapCanvas.Visible = not mmCollapsed
		if compactMobile then
			minimapWin.AnchorPoint = Vector2.new(1, 0)
			minimapWin.Position = UDim2.new(1, -10, 0, 38)
			minimapWin.Size = if mmCollapsed then UDim2.fromOffset(92, 22) else UDim2.fromOffset(146, 114)
		else
			minimapWin.AnchorPoint = Vector2.new(0.5, 1)
			minimapWin.Position = UDim2.new(0.5, 0, 1, -8)
			minimapWin.Size = if mmCollapsed then UDim2.fromOffset(104, 22) else UDim2.fromOffset(172, 134)
		end

		-- Modals & Utility Buttons
		if ClientState.phase ~= "Podium" or ClientState.podiumDismissed then
			podiumModal.Visible = false
		else
			if ClientState.podiumTotalHumans <= 1 then
				nextShiftBtn.Text = loc.ui.nextShiftSolo
			else
				nextShiftBtn.Text = Localization.format(loc.ui.nextShiftBtn, ClientState.podiumReadyCount, ClientState.podiumTotalHumans)
			end
		end

		howToModal.Visible = ClientState.howToOpen
		howToBackdrop.Visible = ClientState.howToOpen
		if ClientState.howToOpen then
			howToTitleBar.Text = `  {loc.ui.howToTitle}`
			howToBodyLbl.Text = loc.ui.howToBody
		end

		muteBtn.Text = if ClientState.audioMuted then "🔇" else "🔊"
		muteBtn.BackgroundColor3 = if ClientState.audioMuted then Color3.fromHex("#FFD6D6") else WIN_FACE
		langBtn.Text = if isZh then "EN" else "粵語"
		afkBtn.Visible = not inRace
		afkBtn.Text = if ClientState.isAfkBenched then loc.ui.afkOn else loc.ui.afkOff
		afkBtn.BackgroundColor3 = if ClientState.isAfkBenched then Color3.fromHex("#FFE14A") else WIN_FACE

		inviteBtn.Visible = not inRace
		inviteBtn.Text = if isZh then "+ 邀請同事一齊閃 (+15% 人工!)" else "+ INVITE COWORKERS (+15% PAY!)"
		local feedBaseY = if not inRace then 62 elseif compactMobile then 156 else 30
		for i = 1, 3 do
			feedLabels[i].Position = UDim2.fromOffset(0, feedBaseY + (i - 1) * 24)
		end

		-- Solo Shift Quick Bar (1 human player in SoloTrial OR solo-vs-bots Racing!)
		local isSingleHuman = (#Players:GetPlayers() <= 1)
		soloBar.Visible = isSingleHuman and inRace and ClientState.isActiveRacer and (not ClientState.isEscaped)
		if soloBar.Visible then
			returnLobbyBtn.Text = if isZh then "↩ 茶水間 · 商店" else "↩ LOBBY / SHOP"
			if ClientState.phase == "Racing" then
				quickBotsBtn.Text = if isZh then "🏃 純單人計時" else "🏃 SOLO (0 BOT)"
				quickBotsBtn.BackgroundColor3 = Color3.fromHex("#D0EBFF")
			else
				quickBotsBtn.Text = if isZh then "▶ 8人AI競賽" else "▶ 8-BOT RACE"
				quickBotsBtn.BackgroundColor3 = WIN_READY
			end
		end

		-- Vignette
		vignetteFrame.BackgroundTransparency = 1.0 - math.clamp(ClientState.spotTension * 0.55, 0, 0.55)

		-- Flip Clock, Escaped Counter & Urgency Lamp
		local hh, mm, ss = formatFlipClock(if inRace then ClientState.clockSec else 0)
		clockDigitsLabel.Text = `{hh}:{mm}:{ss}`
		local urgent = inRace and (ClientState.lastElevatorLeft ~= nil or ClientState.clockSec > ClientState.goldSec)
		urgencyLamp.BackgroundColor3 = if (urgent and math.floor(now * 3) % 2 == 0)
			then Color3.fromHex("#FF5A4A")
			else Color3.fromHex("#7A201B")

		escapedBadge.Visible = inRace and (ClientState.totalRacers > 0) and (vw >= 380)
		if escapedBadge.Visible then
			escapedBadge.Text = Localization.format(loc.ui.escapedCounter, ClientState.escapedCount, ClientState.totalRacers)
		end

		if ClientState.lastElevatorLeft ~= nil and inRace then
			phaseTicker.BackgroundColor3 = WIN_ALERT
			phaseTicker.Text = Localization.format(loc.ui.lastElevatorClosing, math.max(0, ClientState.lastElevatorLeft))
		elseif ClientState.shoppingPaused and ClientState.phase == "Intermission" then
			phaseTicker.BackgroundColor3 = WIN_GREEN
			phaseTicker.Text = loc.ui.shoppingPaused
		else
			phaseTicker.BackgroundColor3 = WIN_NAVY
			local pText = (loc.phase :: any)[ClientState.phase] or ClientState.phase
			if ClientState.phase == "Intermission" or ClientState.phase == "Voting" then
				phaseTicker.Text = string.format("%s (%ds)", pText, math.max(0, math.ceil(ClientState.phaseTimer)))
			else
				phaseTicker.Text = pText
			end
		end

		-- Left Stack & Spectator Bar Visibility
		leftStack.Visible = inRace and ClientState.isActiveRacer
		minimapWin.Visible = inRace
		specBar.Visible = inRace and (not ClientState.isActiveRacer or ClientState.isEscaped)
		if specBar.Visible then
			specTopTab.Text = loc.ui.topView
			specNextTab.Text = loc.ui.nextRacer
			specPracticeTab.Text = loc.ui.practiceBear
			specBar.Position = if compactMobile then UDim2.new(0.5, 0, 1, -14) else UDim2.new(0.5, 0, 1, -148)
		end

		-- Center Status Lockout / Grace Shield Countdown Bar (P0 #2)
		statusBarWin.Position = if compactMobile or mmCollapsed
			then UDim2.new(0.5, 0, 1, -34)
			else UDim2.new(0.5, 0, 1, -148)
		if inRace and ClientState.detentionLeft > 0 then
			statusBarWin.Visible = true
			statusBarWin.BackgroundColor3 = Color3.fromHex("#FFD6D6")
			statusBarLabel.Text = Localization.format(loc.statusBars.detention, ClientState.detentionLeft)
			statusFill.BackgroundColor3 = WIN_ALERT
			statusFill.Size = UDim2.fromScale(math.clamp(ClientState.detentionLeft / math.max(0.5, ClientState.detentionTotal), 0, 1), 1)
		elseif inRace and ClientState.socialHoldLeft > 0 then
			statusBarWin.Visible = true
			statusBarWin.BackgroundColor3 = Color3.fromHex("#FFF3BF")
			statusBarLabel.Text = Localization.format(loc.statusBars.socialHold, ClientState.socialHoldLeft)
			statusFill.BackgroundColor3 = Color3.fromHex("#F08C00")
			statusFill.Size = UDim2.fromScale(math.clamp(ClientState.socialHoldLeft / math.max(0.5, ClientState.socialHoldTotal), 0, 1), 1)
		elseif inRace and ClientState.stunLeft > 0 then
			statusBarWin.Visible = true
			statusBarWin.BackgroundColor3 = Color3.fromHex("#FFE8CC")
			statusBarLabel.Text = Localization.format(loc.statusBars.stunned, ClientState.stunLeft)
			statusFill.BackgroundColor3 = Color3.fromHex("#E8590C")
			statusFill.Size = UDim2.fromScale(math.clamp(ClientState.stunLeft / math.max(0.4, ClientState.stunTotal), 0, 1), 1)
		elseif inRace and ClientState.stickySlowLeft > 0 then
			statusBarWin.Visible = true
			statusBarWin.BackgroundColor3 = Color3.fromHex("#FFF0F6")
			statusBarLabel.Text = Localization.format(loc.statusBars.stickySlow, ClientState.stickySlowLeft)
			statusFill.BackgroundColor3 = Color3.fromHex("#D6336C")
			statusFill.Size = UDim2.fromScale(math.clamp(ClientState.stickySlowLeft / math.max(0.5, ClientState.stickySlowTotal), 0, 1), 1)
		elseif inRace and ClientState.shieldLeft > 0 then
			statusBarWin.Visible = true
			statusBarWin.BackgroundColor3 = Color3.fromHex("#D7EBFA")
			statusBarLabel.Text = Localization.format(loc.statusBars.graceShield, ClientState.shieldLeft)
			statusFill.BackgroundColor3 = Color3.fromHex("#1C7ED6")
			statusFill.Size = UDim2.fromScale(math.clamp(ClientState.shieldLeft / math.max(0.5, ClientState.shieldTotal), 0, 1), 1)
		else
			statusBarWin.Visible = false
		end

		-- Stealth Status Pill
		if ClientState.detentionLeft > 0 or ClientState.socialHoldLeft > 0 or ClientState.stunLeft > 0 then
			stealthPill.BackgroundColor3 = WIN_DARK
			stealthLed.BackgroundColor3 = Color3.fromHex("#FF3B30")
			stealthLabel.TextColor3 = Color3.fromHex("#FF5A4A")
			stealthLabel.Text = loc.stealth.caught
		elseif ClientState.shieldLeft > 0 then
			stealthPill.BackgroundColor3 = Color3.fromHex("#D7EBFA")
			stealthLed.BackgroundColor3 = Color3.fromHex("#5EC8FF")
			stealthLabel.TextColor3 = WIN_NAVY
			stealthLabel.Text = loc.stealth.shielded
		elseif ClientState.spotTension > 0.15 then
			stealthPill.BackgroundColor3 = WIN_ALERT
			stealthLed.BackgroundColor3 = Color3.fromHex("#FFE14A")
			stealthLabel.TextColor3 = Color3.new(1, 1, 1)
			stealthLabel.Text = loc.stealth.spotted
		else
			stealthPill.BackgroundColor3 = Color3.fromHex("#D4E8D4")
			stealthLed.BackgroundColor3 = Color3.fromHex("#16A34A")
			stealthLabel.TextColor3 = Color3.fromHex("#06401B")
			stealthLabel.Text = if ClientState.isCrouched
				then `{loc.stealth.normal} ({loc.ui.crouched})`
				else loc.stealth.normal
		end

		-- Personal Checklist Window
		local dayName = if isZh then ClientState.dayNameZh else ClientState.dayNameEn
		local headName = if isZh then ClientState.headlineZh else ClientState.headlineEn
		dayTitleBar.Text = `  {string.upper(dayName)} · {string.upper(headName)}`
		dayTitleBar.BackgroundColor3 = if ClientState.objectiveDone then WIN_GREEN else WIN_NAVY

		local st = ClientState.assignedStation
		if st then
			local stHud = if isZh then st.hudZh else st.hudEn
			task1Label.Text = `{if ClientState.objectiveDone then "[✓]" else "[ ]"} {stHud}`
			task1Label.TextColor3 = if ClientState.objectiveDone then Color3.fromHex("#006622") else WIN_DARK
		end
		task2Label.Text = `{if ClientState.isEscaped then "[✓]" else "[ ]"} {loc.reachExit}`

		-- Held Item Badge (clickable to throw!)
		if ClientState.heldItemId then
			local pSpec = PropsConfig.PickupById[ClientState.heldItemId]
			if pSpec then
				local itemName = if isZh then pSpec.nameZh else pSpec.nameEn
				local throwHint = if isZh then "[左鍵/F 掟 · Q 放]" else "[CLICK/F · Q DROP]"
				heldBadge.Text = `{loc.holdingPrefix}{itemName} {throwHint}`
				heldBadge.Visible = true
			end
		else
			heldBadge.Visible = false
		end

		-- Toast, Prompt & Killfeed
		if ClientState.latestToast ~= "" and now < ClientState.latestToastExpiresAt then
			toastStrip.Text = ClientState.latestToast
			toastStrip.Visible = true
		else
			toastStrip.Visible = false
		end

		local pr = ClientState.currentPrompt
		if pr then
			local prText = if isZh then pr.labelZh else pr.labelEn
			local keyHint = if UserInputService.TouchEnabled then loc.actUse else "[E]"
			promptStrip.Text = `{keyHint} · {prText}`
			promptStrip.Visible = true
		else
			promptStrip.Visible = false
		end

		for i = #feedEntries, 1, -1 do
			if now >= feedEntries[i].expiresAt then
				table.remove(feedEntries, i)
			end
		end
		for i = 1, 3 do
			local entry = feedEntries[i]
			if entry then
				local fTxt = if isZh then entry.textZh else entry.textEn
				feedLabels[i].Text = ` {fTxt}`
				feedLabels[i].Visible = true
			else
				feedLabels[i].Visible = false
			end
		end

		-- Touch Right-Thumb Cluster vs. Sleek Desktop PC Keybind Strip
		local isTouchDevice = UserInputService.TouchEnabled
		actionCluster.Visible = isTouchDevice and (not ClientState.isEscaped) and (not ClientState.shopWindowOpen) and (not ClientState.howToOpen)
		if actionCluster.Visible then
			crouchBtn.BackgroundColor3 = if ClientState.isCrouched then Color3.fromHex("#7ED321") else WIN_FACE
			crouchBtn.Text = if ClientState.isCrouched then loc.ui.crouched else loc.ui.crouch
			useBtn.Visible = inRace
			useBtn.BackgroundColor3 = if pr ~= nil then Color3.fromHex("#5EC8FF") else Color3.fromHex("#9AA2AA")
			useBtn.Text = if pr and pr.kind == "pickup" then loc.actPickUp else loc.actUse
			local hasHeld = (ClientState.heldItemId ~= nil) and inRace and ClientState.isActiveRacer
			throwBtn.Visible = hasHeld
			throwBtn.Text = loc.actThrow
			dropBtn.Visible = hasHeld
			dropBtn.Text = if isZh then "放低" else "DROP"
		end

		pcKeybindStrip.Visible = (not isTouchDevice) and inRace and ClientState.isActiveRacer and (not ClientState.isEscaped)
		if pcKeybindStrip.Visible then
			pcKeybindStrip.Text = loc.ui.pcKeybinds
		end

		mashBtn.Visible = ClientState.socialHoldLeft > 0
		if mashBtn.Visible then
			mashBtn.Text = `[SPACE / TAP] {loc.actMash}`
		end

		-- Minimap Live Dots (Player + Objective + 8 Rivals + Cast Bears) + FTUE Floor GPS Beam
		local char = LocalPlayer.Character
		local hrp = if char then char:FindFirstChild("HumanoidRootPart") else nil
		if hrp and hrp:IsA("BasePart") then
			myMiniDot.Position = UDim2.fromScale(
				math.clamp(hrp.Position.X / GameConfig.FloorWidth, 0, 1),
				math.clamp(hrp.Position.Z / GameConfig.FloorHeight, 0, 1)
			)

			-- FTUE Dotted Floor GPS Beam (First 3 Matches)
			if inRace and ClientState.isActiveRacer and not ClientState.isEscaped and ClientState.ftueGuided then
				if not gpsPlayerAtt or gpsPlayerAtt.Parent ~= hrp then
					if gpsPlayerAtt then
						gpsPlayerAtt:Destroy()
					end
					local att = Instance.new("Attachment")
					att.Position = Vector3.new(0, -1.6, 0)
					att.Parent = hrp
					gpsPlayerAtt = att
					gpsBeam.Attachment0 = att
					gpsBeam.Attachment1 = gpsTargetAtt
				end
				local goalX = if (not ClientState.objectiveDone and st) then st.x else ez.x
				local goalZ = if (not ClientState.objectiveDone and st) then st.z else ez.z
				gpsAnchorPart.Position = Vector3.new(goalX, 0.35, goalZ)
				gpsBeam.Enabled = true

				ftueStrip.Visible = true
				ftueStrip.Text = if ClientState.heldItemId ~= nil
					then loc.ftue.throwHint
					elseif ClientState.objectiveDone then loc.ftue.taskDoneHint
					else loc.ftue.crouchHint
			else
				gpsBeam.Enabled = false
				ftueStrip.Visible = false
			end
		else
			gpsBeam.Enabled = false
			ftueStrip.Visible = false
		end

		if st and not ClientState.objectiveDone and ClientState.isActiveRacer then
			objMiniDot.Visible = true
			objMiniDot.Position = UDim2.fromScale(st.x / GameConfig.FloorWidth, st.z / GameConfig.FloorHeight)
		else
			objMiniDot.Visible = false
		end

		-- Update 8 Pooled Rival Minimap Dots (human coworkers + AI Coworker Bots on the office floor)
		local rivalIdx = 0
		if inRace and not mmCollapsed then
			for _, other in ipairs(Players:GetPlayers()) do
				if other ~= LocalPlayer and other.Character and rivalIdx < 8 then
					local oHrp = other.Character:FindFirstChild("HumanoidRootPart")
					if oHrp and oHrp:IsA("BasePart") and oHrp.Position.Z > 0.5 then
						rivalIdx += 1
						local rDot = rivalMiniDots[rivalIdx]
						rDot.Visible = true
						rDot.Position = UDim2.fromScale(
							math.clamp(oHrp.Position.X / GameConfig.FloorWidth, 0, 1),
							math.clamp(oHrp.Position.Z / GameConfig.FloorHeight, 0, 1)
						)
					end
				end
			end
			local botFolder = workspace:FindFirstChild("QS_BotRacers")
			if botFolder then
				for _, bm in ipairs(botFolder:GetChildren()) do
					if rivalIdx >= 8 then
						break
					end
					local bHrp = bm:FindFirstChild("HumanoidRootPart")
					if bHrp and bHrp:IsA("BasePart") and bHrp.Position.Z > 0.5 then
						rivalIdx += 1
						local rDot = rivalMiniDots[rivalIdx]
						rDot.Visible = true
						rDot.Position = UDim2.fromScale(
							math.clamp(bHrp.Position.X / GameConfig.FloorWidth, 0, 1),
							math.clamp(bHrp.Position.Z / GameConfig.FloorHeight, 0, 1)
						)
					end
				end
			end
		end
		for i = rivalIdx + 1, 8 do
			rivalMiniDots[i].Visible = false
		end

		for numId, dot in pairs(npcMiniDots) do
			local snap = ClientState.npcs[numId]
			if not mmCollapsed and snap and (now - snap.lastSeenAt) < 0.65 and snap.stateCode ~= 0 then
				dot.Visible = true
				dot.Position = UDim2.fromScale(
					math.clamp(snap.x / GameConfig.FloorWidth, 0, 1),
					math.clamp(snap.z / GameConfig.FloorHeight, 0, 1)
				)
			else
				dot.Visible = false
			end
		end
	end)
end

return table.freeze(HudController)
