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

local ClientState = require(script.Parent.ClientState)
local InputController = require(script.Parent.InputController)

local LocalPlayer = Players.LocalPlayer

local WIN_FACE = Color3.fromHex("#C0C0C0")
local WIN_FIELD = Color3.fromHex("#FFFFFF")
local WIN_NOTE = Color3.fromHex("#FFFFE1")
local WIN_NAVY = Color3.fromHex("#000080")
local WIN_GREEN = Color3.fromHex("#006633")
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
	local isZh = (ClientState.locale == "zh-HK")
	local loc = Localization.getTable(ClientState.locale)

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

	-- Solo Shift Quick Bar (Top-Left above MidLeftStack, visible only during SoloTrial so solo players can open Shop or launch 8-Bot Race anytime!)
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
	returnLobbyBtn.Text = if isZh then "↩ 茶水間 · 商店" else "↩ LOBBY / SHOP"
	returnLobbyBtn.Parent = soloBar

	returnLobbyBtn.Activated:Connect(function()
		Remotes.Reliable("MatchControlReq"):FireServer("ReturnToLobby")
	end)

	local quickBotsBtn = Instance.new("TextButton")
	quickBotsBtn.Name = "QuickBotsBtn"
	quickBotsBtn.Position = UDim2.fromOffset(118, 0)
	quickBotsBtn.Size = UDim2.fromOffset(110, 28)
	quickBotsBtn.BackgroundColor3 = Color3.fromHex("#8CE99A")
	quickBotsBtn.BorderSizePixel = 2
	quickBotsBtn.BorderColor3 = WIN_DARK
	quickBotsBtn.Font = Enum.Font.GothamBlack
	quickBotsBtn.TextSize = 10
	quickBotsBtn.TextColor3 = WIN_DARK
	quickBotsBtn.Text = if isZh then "▶ 8人AI競賽" else "▶ RACE 8 BOTS"
	quickBotsBtn.Parent = soloBar

	quickBotsBtn.Activated:Connect(function()
		Remotes.Reliable("MatchControlReq"):FireServer("StartWithBots")
	end)

	-- Top-Center Mechanical Flip Clock + Phase / Cutoff Ticker
	local topCenter = Instance.new("Frame")
	topCenter.Name = "TopCenterClock"
	topCenter.AnchorPoint = Vector2.new(0.5, 0)
	topCenter.Position = UDim2.new(0.5, 0, 0, 4)
	topCenter.Size = UDim2.fromOffset(230, 68)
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

	local phaseTicker = Instance.new("TextLabel")
	phaseTicker.AnchorPoint = Vector2.new(0.5, 0)
	phaseTicker.Position = UDim2.new(0.5, 0, 0, 48)
	phaseTicker.Size = UDim2.fromOffset(320, 20)
	phaseTicker.BackgroundColor3 = WIN_NAVY
	phaseTicker.TextColor3 = Color3.new(1, 1, 1)
	phaseTicker.Font = Enum.Font.GothamBold
	phaseTicker.TextSize = 12
	phaseTicker.Text = loc.phase.Intermission
	phaseTicker.Parent = topCenter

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
	stealthLabel.Text = loc.stealth.normal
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
	task2Label.Text = `[ ] {loc.reachExit}`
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

	-- Top-Right Sabotage Killfeed + Lobby Friend Invite Button (Audit Fix C5)
	local rightFeed = Instance.new("Frame")
	rightFeed.AnchorPoint = Vector2.new(1, 0)
	rightFeed.Position = UDim2.new(1, -10, 0, 10)
	rightFeed.Size = UDim2.fromOffset(250, 120)
	rightFeed.BackgroundTransparency = 1
	rightFeed.Parent = hudGui

	local inviteBtn = Instance.new("TextButton")
	inviteBtn.Size = UDim2.new(1, 0, 0, 30)
	inviteBtn.BackgroundColor3 = Color3.fromHex("#FFE14A")
	inviteBtn.BorderSizePixel = 2
	inviteBtn.BorderColor3 = WIN_DARK
	inviteBtn.Font = Enum.Font.GothamBlack
	inviteBtn.TextSize = 12
	inviteBtn.TextColor3 = WIN_DARK
	inviteBtn.Text = if isZh then "+ 邀請同事一齊閃 (+15% 人工!)" else "+ INVITE COWORKERS (+15% PAY!)"
	inviteBtn.Parent = rightFeed

	inviteBtn.Activated:Connect(function()
		pcall(function()
			SocialService:PromptGameInvite(LocalPlayer)
		end)
	end)

	local feedLabels: { TextLabel } = {}
	for i = 1, 3 do
		local fl = Instance.new("TextLabel")
		fl.Position = UDim2.fromOffset(0, 34 + (i - 1) * 26)
		fl.Size = UDim2.new(1, 0, 0, 23)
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

	local feedEntries: { { text: string, expiresAt: number } } = {}
	local function pushKillfeed(text: string)
		table.insert(feedEntries, 1, { text = text, expiresAt = os.clock() + 5.5 })
		while #feedEntries > 3 do
			table.remove(feedEntries)
		end
	end

	-- Static Blueprint Win95 Floorplan Minimap (Bottom-Center, <0.05ms/frame! Audit Fix B4)
	local minimapWin = Instance.new("Frame")
	minimapWin.Name = "Win95Minimap"
	minimapWin.AnchorPoint = Vector2.new(0.5, 1)
	minimapWin.Position = UDim2.new(0.5, 0, 1, -8)
	minimapWin.Size = UDim2.fromOffset(172, 118)
	styleWin95Window(minimapWin)
	minimapWin.Parent = hudGui

	local mapCanvas = Instance.new("Frame")
	mapCanvas.Position = UDim2.fromOffset(4, 4)
	mapCanvas.Size = UDim2.new(1, -8, 1, -8)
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

	local myMiniDot = Instance.new("Frame")
	myMiniDot.AnchorPoint = Vector2.new(0.5, 0.5)
	myMiniDot.Size = UDim2.fromOffset(8, 8)
	myMiniDot.BackgroundColor3 = WIN_DARK
	myMiniDot.ZIndex = 6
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
			dot.ZIndex = 5
			dot.Visible = false
			dot.Parent = mapCanvas
			Instance.new("UICorner", dot).CornerRadius = UDim.new(1, 0)
			npcMiniDots[spec.numId] = dot
		end
	end

	-- Right-Thumb Action Buttons (Decoupled Use, Throw & Crouch + Social Hold Mash! Audit Fix A2)
	local actionCluster = Instance.new("Frame")
	actionCluster.Name = "RightActionCluster"
	actionCluster.AnchorPoint = Vector2.new(1, 1)
	actionCluster.Position = UDim2.new(1, -14, 1, -18)
	actionCluster.Size = UDim2.fromOffset(170, 178)
	actionCluster.BackgroundTransparency = 1
	actionCluster.Parent = hudGui

	local function makeActionBtn(name: string, label: string, pos: UDim2, size: UDim2, bg: Color3): TextButton
		local btn = Instance.new("TextButton")
		btn.Name = name
		btn.Position = pos
		btn.Size = size
		btn.BackgroundColor3 = bg
		btn.BorderSizePixel = 0
		btn.Font = Enum.Font.GothamBlack
		btn.TextSize = 13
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

	local crouchBtn = makeActionBtn("CrouchBtn", "CROUCH", UDim2.new(1, -78, 1, -74), UDim2.fromOffset(78, 70), WIN_FACE)
	local useBtn = makeActionBtn("UseBtn", loc.actUse, UDim2.new(0, 0, 1, -74), UDim2.fromOffset(84, 70), Color3.fromHex("#D5DCE2"))
	local throwBtn = makeActionBtn("ThrowBtn", loc.actThrow, UDim2.new(1, -124, 0, 14), UDim2.fromOffset(124, 58), Color3.fromHex("#FFE14A"))
	throwBtn.Visible = false

	crouchBtn.Activated:Connect(InputController.triggerCrouchToggle)
	useBtn.Activated:Connect(InputController.triggerInteract)
	throwBtn.Activated:Connect(InputController.triggerThrow)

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
	mashBtn.Text = `[SPACE / TAP] {loc.actMash}`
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
	specBar.Position = UDim2.new(0.5, 0, 1, -134)
	specBar.Size = UDim2.fromOffset(356, 36)
	styleWin95Window(specBar)
	specBar.Visible = false
	specBar.Parent = hudGui

	local function makeSpecTab(txt: string, xScale: number, onClick: () -> ())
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
	end

	makeSpecTab("TOP VIEW", 0.0, function()
		ClientState.spectateMode = "overview"
	end)
	makeSpecTab("NEXT RACER", 0.333, function()
		ClientState.spectateMode = "follow"
		ClientState.spectateTargetIndex += 1
	end)
	makeSpecTab("PRACTICE BEAR", 0.666, function()
		ClientState.spectateMode = "practice"
		Remotes.Reliable("SpectateReq"):FireServer(true)
	end)

	-- Win95 Podium Results & Comedic Superlatives Modal
	local podiumModal = Instance.new("Frame")
	podiumModal.AnchorPoint = Vector2.new(0.5, 0.5)
	podiumModal.Position = UDim2.fromScale(0.5, 0.48)
	podiumModal.Size = UDim2.fromOffset(420, 290)
	styleWin95Window(podiumModal)
	podiumModal.Visible = false
	podiumModal.Parent = hudGui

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
	podiumCloseBtn.ZIndex = 3
	podiumCloseBtn.Parent = podiumModal

	podiumCloseBtn.Activated:Connect(function()
		ClientState.podiumDismissed = true
		podiumModal.Visible = false
	end)

	local podiumBody = Instance.new("TextLabel")
	podiumBody.Position = UDim2.fromOffset(10, 32)
	podiumBody.Size = UDim2.new(1, -20, 1, -42)
	podiumBody.BackgroundColor3 = WIN_FIELD
	podiumBody.BorderSizePixel = 1
	podiumBody.BorderColor3 = Color3.fromHex("#808080")
	podiumBody.Font = Enum.Font.Code
	podiumBody.TextSize = 13
	podiumBody.TextXAlignment = Enum.TextXAlignment.Left
	podiumBody.TextYAlignment = Enum.TextYAlignment.Top
	podiumBody.TextWrapped = true
	podiumBody.TextColor3 = WIN_DARK
	podiumBody.Text = ""
	podiumBody.Parent = podiumModal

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

	-- Listen to SabotageFeed & PodiumResults
	Remotes.Reliable("SabotageFeed").OnClientEvent:Connect(function(payload: any)
		if typeof(payload) == "table" and typeof(payload.message) == "string" then
			local txt = payload.message
			if typeof(payload.bucksAwarded) == "number" and payload.bucksAwarded > 0 and payload.actorUserId == LocalPlayer.UserId then
				txt = `{txt} (+${payload.bucksAwarded})`
			end
			pushKillfeed(txt)
			ClientState.pushToast(txt, 2.8)
		end
	end)

	Remotes.Reliable("PodiumResults").OnClientEvent:Connect(function(data: any)
		if typeof(data) ~= "table" then
			return
		end
		ClientState.podiumDismissed = false
		podiumTitle.Text = `  {string.upper(tostring(data.dayNameEn or "SHIFT"))} — ELEVATOR RESULTS`
		local lines: { string } = {}
		if typeof(data.placements) == "table" then
			for i, pl in ipairs(data.placements) do
				if i <= 8 then
					local timeStr = if pl.escaped and typeof(pl.timeSec) == "number"
						then string.format("18:00:%04.1f", pl.timeSec)
						else "OVERTIME (DNF)"
					table.insert(lines, string.format(" #%d %-14s %s  +$%d", i, tostring(pl.displayName), timeStr, tonumber(pl.bucksEarned) or 0))
				end
			end
		end
		if typeof(data.superlatives) == "table" and #data.superlatives > 0 then
			table.insert(lines, "")
			table.insert(lines, " --- SHIFT SUPERLATIVES ---")
			for _, sup in ipairs(data.superlatives) do
				table.insert(lines, ` * {sup.title}: {sup.winner}`)
			end
		end
		podiumBody.Text = "\n" .. table.concat(lines, "\n")
		podiumModal.Visible = true
	end)

	-- Live UI Frame Sync Loop
	RunService.RenderStepped:Connect(function()
		local now = os.clock()
		local inRace = (ClientState.phase == "Racing" or ClientState.phase == "SoloTrial" or ClientState.phase == "SeatedIntro")

		if ClientState.phase ~= "Podium" or ClientState.podiumDismissed then
			podiumModal.Visible = false
		end
		inviteBtn.Visible = not inRace
		soloBar.Visible = (ClientState.phase == "SoloTrial") and ClientState.isActiveRacer and (not ClientState.isEscaped)

		-- Vignette
		vignetteFrame.BackgroundTransparency = 1.0 - math.clamp(ClientState.spotTension * 0.55, 0, 0.55)

		-- Flip Clock & Urgency Lamp
		local hh, mm, ss = formatFlipClock(if inRace then ClientState.clockSec else 0)
		clockDigitsLabel.Text = `{hh}:{mm}:{ss}`
		local urgent = inRace and (ClientState.lastElevatorLeft ~= nil or ClientState.clockSec > ClientState.goldSec)
		urgencyLamp.BackgroundColor3 = if (urgent and math.floor(now * 3) % 2 == 0)
			then Color3.fromHex("#FF5A4A")
			else Color3.fromHex("#7A201B")

		if ClientState.lastElevatorLeft ~= nil and inRace then
			phaseTicker.BackgroundColor3 = WIN_ALERT
			phaseTicker.Text = string.format("LAST ELEVATOR CLOSING: %.1fs!", math.max(0, ClientState.lastElevatorLeft))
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
			stealthLabel.Text = if ClientState.isCrouched then `{loc.stealth.normal} (CROUCH)` else loc.stealth.normal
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
				local throwHint = if isZh then "[撳掣/F 掟出]" else "[CLICK / F]"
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
				feedLabels[i].Text = ` {entry.text}`
				feedLabels[i].Visible = true
			else
				feedLabels[i].Visible = false
			end
		end

		-- Right Action Cluster & Social Mash Button
		local showTouchCluster = UserInputService.TouchEnabled or inRace
		actionCluster.Visible = showTouchCluster and (not ClientState.isEscaped)
		crouchBtn.BackgroundColor3 = if ClientState.isCrouched then Color3.fromHex("#7ED321") else WIN_FACE
		crouchBtn.Text = if ClientState.isCrouched then "CROUCHED" else "CROUCH"

		useBtn.BackgroundColor3 = if pr ~= nil then Color3.fromHex("#5EC8FF") else Color3.fromHex("#9AA2AA")
		useBtn.Text = if pr and pr.kind == "pickup" then loc.actPickUp else loc.actUse
		throwBtn.Visible = (ClientState.heldItemId ~= nil) and ClientState.isActiveRacer and not ClientState.isEscaped
		mashBtn.Visible = ClientState.socialHoldLeft > 0

		-- Minimap Live Dots + FTUE Floor GPS Beam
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

		for numId, dot in pairs(npcMiniDots) do
			local snap = ClientState.npcs[numId]
			if snap and (now - snap.lastSeenAt) < 0.65 and snap.stateCode ~= 0 then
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
