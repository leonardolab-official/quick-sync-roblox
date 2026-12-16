--!strict
--[[
	ClientMain.client.luau
	Client bootstrapper for Quick Sync? (Roblox v2 Production Spec).
	- Disables conflicting Roblox CoreGui (Backpack, Health) per Audit Fix B1
	- Connects Reliable server state sync events into ClientState
	- Initializes all 7 client controllers in deterministic order
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local ChallengesConfig = require(Shared.Config.ChallengesConfig)
local GameConfig = require(Shared.Config.GameConfig)
local Localization = require(Shared.Core.Localization)
local Remotes = require(Shared.Core.Remotes)

local Controllers = script.Parent:WaitForChild("Controllers")
local AimPreviewController = require(Controllers.AimPreviewController)
local AudioLightingController = require(Controllers.AudioLightingController)
local ClientState = require(Controllers.ClientState)
local HudController = require(Controllers.HudController)
local InputController = require(Controllers.InputController)
local NpcClientRenderer = require(Controllers.NpcClientRenderer)
local PlayerAnimationController = require(Controllers.PlayerAnimationController)
local ShopHudController = require(Controllers.ShopHudController)
local TacticalCameraController = require(Controllers.TacticalCameraController)
local VisionConeRenderer = require(Controllers.VisionConeRenderer)

local LocalPlayer = Players.LocalPlayer

-- 1. Disable conflicting default CoreGui (Audit Fix B1)
task.spawn(function()
	for _ = 1, 8 do
		local ok1 = pcall(function()
			StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Backpack, false)
			StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Health, false)
		end)
		if ok1 then
			break
		end
		task.wait(0.5)
	end
end)

-- 2. Bind Server -> Client State Synchronization
Remotes.Reliable("MatchState").OnClientEvent:Connect(function(data: any)
	if typeof(data) ~= "table" then
		return
	end
	local prevPhase = ClientState.phase
	ClientState.phase = tostring(data.phase or ClientState.phase)
	ClientState.dayId = tostring(data.dayId or ClientState.dayId)
	ClientState.dayNameEn = tostring(data.dayNameEn or ClientState.dayNameEn)
	ClientState.dayNameZh = tostring(data.dayNameZh or ClientState.dayNameZh)
	ClientState.headlineEn = tostring(data.headlineEn or ClientState.headlineEn)
	ClientState.headlineZh = tostring(data.headlineZh or ClientState.headlineZh)
	ClientState.mutatorId = tostring(data.mutatorId or ClientState.mutatorId)
	ClientState.mutatorNameEn = tostring(data.mutatorNameEn or ClientState.mutatorNameEn)
	ClientState.mutatorNameZh = tostring(data.mutatorNameZh or ClientState.mutatorNameZh)

	ClientState.clockSec = tonumber(data.clockSec) or ClientState.clockSec
	ClientState.phaseTimer = tonumber(data.phaseTimer) or ClientState.phaseTimer
	ClientState.hardCapSec = tonumber(data.hardCapSec) or ClientState.hardCapSec
	ClientState.goldSec = tonumber(data.goldSec) or ClientState.goldSec
	ClientState.lastElevatorLeft = data.lastElevatorLeft

	ClientState.lightsOut = data.lightsOut == true
	ClientState.blindsDown = data.blindsDown == true
	ClientState.radioLeft = tonumber(data.radioLeft) or 0
	ClientState.radioX = tonumber(data.radioX) or 0
	ClientState.radioZ = tonumber(data.radioZ) or 0

	ClientState.escapedCount = tonumber(data.escapedCount) or 0
	ClientState.totalRacers = tonumber(data.totalRacers) or 0
	ClientState.podiumReadyCount = tonumber(data.podiumReadyCount) or 0
	ClientState.podiumTotalHumans = math.max(1, tonumber(data.podiumTotalHumans) or 1)
	ClientState.shoppingPaused = data.shoppingPaused == true
	if typeof(data.afkUsers) == "table" then
		ClientState.isAfkBenched = (
			data.afkUsers[LocalPlayer.UserId] == true
			or data.afkUsers[tostring(LocalPlayer.UserId)] == true
		)
	else
		ClientState.isAfkBenched = false
	end

	if ClientState.phase == "Podium" and prevPhase ~= "Podium" then
		ClientState.podiumDismissed = false
	end

	if ClientState.phase == "Intermission" or ClientState.phase == "Voting" or ClientState.phase == "Podium" then
		ClientState.isActiveRacer = false
		ClientState.isEscaped = false
		if prevPhase == "Racing" or prevPhase == "SoloTrial" or prevPhase == "SeatedIntro" then
			ClientState.isCrouched = false
		end
		ClientState.heldItemId = nil
		ClientState.detentionLeft = 0
		ClientState.inDeskLecture = false
		ClientState.socialHoldLeft = 0
		ClientState.stunLeft = 0
		ClientState.stickySlowLeft = 0
		ClientState.shieldLeft = 0
	elseif (prevPhase == "SeatedIntro" and (ClientState.phase == "Racing" or ClientState.phase == "SoloTrial")) then
		AudioLightingController.playUiSfx("start")
		local loc = Localization.getTable(ClientState.locale)
		local dayLabel = if ClientState.locale == "zh-HK" then ClientState.dayNameZh else ClientState.dayNameEn
		ClientState.pushToast(Localization.format(loc.toasts.shiftStart, dayLabel), 3.2)
	end
end)

Remotes.Reliable("PersonalAssignment").OnClientEvent:Connect(function(data: any)
	if typeof(data) ~= "table" then
		return
	end
	local prevHeld = ClientState.heldItemId
	ClientState.isActiveRacer = true
	ClientState.isEscaped = false
	ClientState.seatId = tonumber(data.seatId)
	ClientState.seatX = tonumber(data.seatX) or ClientState.seatX
	ClientState.seatZ = tonumber(data.seatZ) or ClientState.seatZ
	ClientState.assignedStation = data.station
	ClientState.objectiveDone = data.objectiveDone == true
	ClientState.heldItemId = data.heldItemId
	ClientState.ftueGuided = data.ftueGuided == true
	if ClientState.heldItemId ~= nil and ClientState.heldItemId ~= prevHeld then
		AudioLightingController.playUiSfx("pickup")
	end
end)

Remotes.Reliable("WorldPropsSync").OnClientEvent:Connect(function(data: any)
	if typeof(data) ~= "table" then
		return
	end
	ClientState.propCooldowns = data.propCooldowns or {}
	ClientState.availablePickups = data.availablePickups or {}
	ClientState.blindsLeft = tonumber(data.blindsLeft) or 0
	ClientState.blindsLockedLeft = tonumber(data.blindsLockedLeft) or 0
	ClientState.blindsDown = ClientState.blindsLeft > 0
	ClientState.lightsOut = data.lightsOut == true
	ClientState.permanentBlackout = data.permanentBlackout == true
	ClientState.waterPuddle = data.waterPuddle
	ClientState.coffeeSpills = data.coffeeSpills or {}
end)

Remotes.Reliable("PlayerStatusSync").OnClientEvent:Connect(
	function(userId: number, statusType: string, dur: number, extra: any)
		if userId ~= LocalPlayer.UserId then
			return
		end
		local loc = Localization.getTable(ClientState.locale)
		local isZh = (ClientState.locale == "zh-HK")

		if statusType == "Crouch" then
			ClientState.isCrouched = (extra == true)
		elseif statusType == "ObjectiveDone" then
			ClientState.objectiveDone = true
			AudioLightingController.playUiSfx("objective")
			ClientState.pushToast(loc.toasts.taskDone, 3.0)
		elseif statusType == "VestibuleSaved" then
			ClientState.pushToast(loc.toasts.vestibuleSaved, 2.6)
		elseif statusType == "NeedTaskToast" then
			if typeof(extra) == "table" then
				local msg = if isZh and typeof(extra.zh) == "string" then extra.zh else tostring(extra.en or "")
				if msg ~= "" then
					ClientState.pushToast(msg, 2.6)
				end
			elseif typeof(extra) == "string" then
				ClientState.pushToast(extra, 2.6)
			end
		elseif statusType == "Detained" then
			ClientState.detentionLeft = dur
			ClientState.detentionTotal = math.max(0.5, dur)
			ClientState.inDeskLecture = false
			ClientState.isCrouched = false
			AudioLightingController.playUiSfx("caught")
			local byHr = typeof(extra) == "table" and extra.byHr == true
			ClientState.pushToast(if byHr then loc.toasts.hrDetained else loc.toasts.detained, 3.5)
		elseif statusType == "DeskLecture" then
			ClientState.detentionLeft = dur
			ClientState.detentionTotal = math.max(ClientState.detentionTotal, dur)
			ClientState.inDeskLecture = true
		elseif statusType == "DetentionReleased" then
			ClientState.detentionLeft = 0
			ClientState.inDeskLecture = false
			ClientState.shieldLeft = dur
			ClientState.shieldTotal = math.max(0.5, dur)
		elseif statusType == "SocialHold" then
			ClientState.socialHoldLeft = dur
			ClientState.socialHoldTotal = math.max(0.5, dur)
			AudioLightingController.playUiSfx("caught")
		elseif statusType == "SocialMashPulse" then
			ClientState.socialHoldLeft = dur
		elseif statusType == "SocialHoldEnd" then
			ClientState.socialHoldLeft = 0
		elseif statusType == "PuddleSlip" then
			ClientState.stunLeft = dur
			ClientState.stunTotal = math.max(0.4, dur)
			ClientState.shieldLeft = math.max(ClientState.shieldLeft, GameConfig.PostHitImmunitySec)
			ClientState.shieldTotal = math.max(ClientState.shieldLeft, GameConfig.PostHitImmunitySec)
			AudioLightingController.playUiSfx("puddleSlip")
		elseif statusType == "Stunned" then
			ClientState.stunLeft = dur
			ClientState.stunTotal = math.max(0.4, dur)
			ClientState.shieldLeft = math.max(ClientState.shieldLeft, GameConfig.PostHitImmunitySec)
			ClientState.shieldTotal = math.max(ClientState.shieldLeft, GameConfig.PostHitImmunitySec)
			AudioLightingController.playUiSfx("clatter")
		elseif statusType == "StunEnd" then
			ClientState.stunLeft = 0
		elseif statusType == "StickySlow" then
			ClientState.stickySlowLeft = dur
			ClientState.stickySlowTotal = math.max(0.5, dur)
			ClientState.shieldLeft = math.max(ClientState.shieldLeft, GameConfig.PostHitImmunitySec)
			ClientState.shieldTotal = math.max(ClientState.shieldLeft, GameConfig.PostHitImmunitySec)
		elseif statusType == "Escaped" then
			ClientState.isEscaped = true
			ClientState.escapeRank = tonumber(extra)
			ClientState.spectateMode = "overview"
			AudioLightingController.playUiSfx("win")
		end
	end
)

Remotes.Reliable("ShopStateSync").OnClientEvent:Connect(function(data: any)
	if typeof(data) ~= "table" then
		return
	end
	if typeof(data.paycheckBucks) == "number" then
		ClientState.shop.paycheckBucks = data.paycheckBucks
	end
	if typeof(data.ownedItems) == "table" then
		ClientState.shop.ownedItems = data.ownedItems
	end
	if typeof(data.equipped) == "table" then
		ClientState.shop.equipped = data.equipped
	end
	if typeof(data.ownedPasses) == "table" then
		ClientState.shop.ownedPasses = data.ownedPasses
	end
	ClientState.shop.canHostChaos = data.canHostChaos == true
	ClientState.shop.canManageBots = data.canManageBots == true
	ClientState.shop.botFillEnabled = data.botFillEnabled == true
	ClientState.shop.queuedMutatorId = if typeof(data.queuedMutatorId) == "string" then data.queuedMutatorId else nil

	local isZh = (ClientState.locale == "zh-HK")
	local fb = if isZh and typeof(data.feedbackZh) == "string"
		then data.feedbackZh
		elseif typeof(data.feedbackEn) == "string" then data.feedbackEn
		else nil
	if fb and fb ~= "" then
		ClientState.shopStatusMessage = fb
		ClientState.pushToast(fb, 3.0)
	end
	ShopHudController.refresh()
end)

Remotes.Reliable("ChallengeStateSync").OnClientEvent:Connect(function(data: any)
	if typeof(data) ~= "table" then
		return
	end
	if typeof(data.dayBucket) == "number" then
		ClientState.challenges.dayBucket = data.dayBucket
	end
	if typeof(data.weekBucket) == "number" then
		ClientState.challenges.weekBucket = data.weekBucket
	end
	if typeof(data.dailyProgress) == "table" then
		ClientState.challenges.dailyProgress = data.dailyProgress
	end
	if typeof(data.dailyClaimed) == "table" then
		ClientState.challenges.dailyClaimed = data.dailyClaimed
	end
	if typeof(data.weeklyProgress) == "table" then
		ClientState.challenges.weeklyProgress = data.weeklyProgress
	end
	if typeof(data.weeklyClaimed) == "table" then
		ClientState.challenges.weeklyClaimed = data.weeklyClaimed
	end
	if typeof(data.earnedBadges) == "table" then
		ClientState.challenges.earnedBadges = data.earnedBadges
	end

	if typeof(data.banner) == "table" then
		local b = data.banner
		local isZh = (ClientState.locale == "zh-HK")
		local bucks = tonumber(b.bucks) or 0
		if b.kind == "badge" then
			local def = ChallengesConfig.BadgeById[tostring(b.id or "")]
			if def then
				local title = if isZh then def.nameZh else def.nameEn
				local msg = if isZh
					then `解鎖榮譽獎章：「{title}」 (+${bucks})`
					else `BADGE UNLOCKED: "{title}" (+${bucks})`
				AudioLightingController.playUiSfx("win")
				ClientState.pushToast(msg, 4.2)
			end
		elseif b.kind == "challengeReady" then
			local def = ChallengesConfig.ChallengeById[tostring(b.id or "")]
			if def then
				local title = if isZh then def.nameZh else def.nameEn
				local msg = if isZh
					then `任務完成：「{title}」！打開[任務]領取 +${bucks}`
					else `TASK READY: "{title}"! Open [TASKS] to claim +${bucks}`
				AudioLightingController.playUiSfx("objective")
				ClientState.pushToast(msg, 3.8)
			end
		elseif b.kind == "claimed" then
			local msg = if isZh then `✓ 已領取任務獎金 +${bucks}！` else `✓ Claimed Challenge Reward +${bucks}!`
			ClientState.shopStatusMessage = msg
			ClientState.pushToast(msg, 3.0)
			AudioLightingController.playUiSfx("objective")
		end
	end

	ShopHudController.refresh()
end)

-- Local smooth clock, status countdown interpolation & self-healing assignment sync
local resyncCheckAccum = 0.0
RunService.Heartbeat:Connect(function(dt: number)
	if ClientState.phase == "Racing" or ClientState.phase == "SoloTrial" then
		ClientState.clockSec += dt
		if ClientState.lastElevatorLeft ~= nil then
			ClientState.lastElevatorLeft = math.max(0, ClientState.lastElevatorLeft - dt)
		end
	elseif ClientState.phase == "Intermission" or ClientState.phase == "Voting" or ClientState.phase == "Podium" then
		if not ClientState.shoppingPaused then
			ClientState.phaseTimer = math.max(0, ClientState.phaseTimer - dt)
		end
	end

	-- Self-healing guard: if client booted mid-SeatedIntro/SoloTrial and missed initial PersonalAssignment
	if
		(ClientState.phase == "SeatedIntro" or ClientState.phase == "Racing" or ClientState.phase == "SoloTrial")
		and ClientState.assignedStation == nil
		and not ClientState.isEscaped
	then
		resyncCheckAccum += dt
		if resyncCheckAccum >= 1.5 then
			resyncCheckAccum = 0.0
			local char = LocalPlayer.Character
			local hrp = if char then char:FindFirstChild("HumanoidRootPart") else nil
			if hrp and hrp:IsA("BasePart") and hrp.Position.Z > 1.0 then
				Remotes.Reliable("ClientReadyReq"):FireServer()
			end
		end
	else
		resyncCheckAccum = 0.0
	end

	if ClientState.detentionLeft > 0 then
		ClientState.detentionLeft = math.max(0, ClientState.detentionLeft - dt)
	end
	if ClientState.socialHoldLeft > 0 then
		ClientState.socialHoldLeft = math.max(0, ClientState.socialHoldLeft - dt)
	end
	if ClientState.stunLeft > 0 then
		ClientState.stunLeft = math.max(0, ClientState.stunLeft - dt)
	end
	if ClientState.stickySlowLeft > 0 then
		ClientState.stickySlowLeft = math.max(0, ClientState.stickySlowLeft - dt)
	end
	if ClientState.shieldLeft > 0 then
		ClientState.shieldLeft = math.max(0, ClientState.shieldLeft - dt)
	end
end)

-- 3. Boot Client Controllers
AudioLightingController.init()
TacticalCameraController.init()
NpcClientRenderer.init()
PlayerAnimationController.init()
VisionConeRenderer.init()
AimPreviewController.init()
InputController.init()
HudController.init()
ShopHudController.init()

-- 4. Notify server that all client listeners & UI controllers are ready for authoritative sync!
Remotes.Reliable("ClientReadyReq"):FireServer()

print("[QuickSync] Client booted successfully (v5 Live Handshake, Sealed Bounds & Responsive Shop).")
