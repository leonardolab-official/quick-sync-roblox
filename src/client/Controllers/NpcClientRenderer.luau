--!strict
--[[
	NpcClientRenderer.luau
	Unpacks 15Hz 10-byte `buffer` snapshots from AIService, smoothly interpolates
	all Blocky Office Bear rigs + Ambient Colleagues + Break Room Training Bear at display FPS,
	updates `!` / `?` badges and Win95 Clippy Speech Balloons, and renders thrown
	projectile arcs, WC water puddles, coffee spills, and sound ripple rings!
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local BearModelFactory = require(Shared.Core.BearModelFactory)
local CastConfig = require(Shared.Config.CastConfig)
local GameConfig = require(Shared.Config.GameConfig)
local Localization = require(Shared.Core.Localization)
local OfficeLayoutConfig = require(Shared.Config.OfficeLayoutConfig)
local Remotes = require(Shared.Core.Remotes)
local VisionMath = require(Shared.Core.VisionMath)

local AudioLightingController = require(script.Parent.AudioLightingController)
local ClientState = require(script.Parent.ClientState)

local LocalPlayer = Players.LocalPlayer

type ActiveSpeech = {
	text: string,
	left: number,
	total: number,
}

type FlyingProjVisual = {
	part: Part,
	sx: number,
	sz: number,
	tx: number,
	tz: number,
	elapsed: number,
	dur: number,
}

type RippleVisual = {
	part: Part,
	x: number,
	z: number,
	maxRadius: number,
	elapsed: number,
	dur: number,
}

local NpcClientRenderer = {}

local rigsByNumId: { [number]: BearModelFactory.BearRig } = {}
local prevBadgeByNumId: { [number]: number } = {} -- 0=none, 1=suspicious, 2=alert
local speechByActorId: { [string]: ActiveSpeech } = {}
local flyingProjectiles: { FlyingProjVisual } = {}
local activeRipples: { RippleVisual } = {}
local spillPartsPool: { Part } = {}

local npcFolder: Folder
local fxFolder: Folder
local waterPuddlePart: Part
local exitBeaconPart: Part
local exitBeaconGui: BillboardGui
local exitBeaconPill: TextLabel

local stunUntilByUser: { [number]: number } = {}
local shieldUntilByUser: { [number]: number } = {}
local starTriosByUser: { [number]: { Part } } = {}

local PROP_SHORT_EN: { [string]: string } = {
	copier = "🖨 COPIER",
	microwave = "🔔 MICROWAVE",
	blinds = "🪟 BLINDS",
	toilet = "💦 WC FLOOD",
	power = "⚡ BLACKOUT",
	phone = "☎ PHONE",
}
local PROP_SHORT_ZH: { [string]: string } = {
	copier = "🖨 影印機",
	microwave = "🔔 微波爐",
	blinds = "🪟 老細簾",
	toilet = "💦 爆水喉",
	power = "⚡ 熄總掣",
	phone = "☎ 電話",
}
local PICKUP_SHORT_EN: { [string]: string } = {
	cup = "☕ MUG",
	can = "🥫 SODA",
	stapler = "📎 STAPLER",
}
local PICKUP_SHORT_ZH: { [string]: string } = {
	cup = "☕ 咖啡杯",
	can = "🥫 汽水罐",
	stapler = "📎 釘書機",
}

local function ensureMicroTag(adornee: BasePart, tagName: string, offsetY: number, bgHex: string, fgHex: string): (BillboardGui, TextLabel)
	local existing = adornee:FindFirstChild(tagName)
	if existing and existing:IsA("BillboardGui") then
		local lbl = existing:FindFirstChild("TagLabel")
		if lbl and lbl:IsA("TextLabel") then
			return existing, lbl
		end
	end
	local bb = Instance.new("BillboardGui")
	bb.Name = tagName
	bb.Size = UDim2.fromOffset(92, 20)
	bb.StudsOffset = Vector3.new(0, offsetY, 0)
	bb.AlwaysOnTop = false
	bb.MaxDistance = 28
	bb.Parent = adornee

	local lbl = Instance.new("TextLabel")
	lbl.Name = "TagLabel"
	lbl.Size = UDim2.fromScale(1, 1)
	lbl.BackgroundColor3 = Color3.fromHex(bgHex)
	lbl.BackgroundTransparency = 0.15
	lbl.BorderSizePixel = 0
	lbl.Font = Enum.Font.GothamBlack
	lbl.TextSize = 10
	lbl.TextColor3 = Color3.fromHex(fgHex)
	lbl.Parent = bb
	Instance.new("UICorner", lbl).CornerRadius = UDim.new(0, 5)
	return bb, lbl
end

local function getOrCreateStarTrio(userId: number): { Part }
	local existing = starTriosByUser[userId]
	if existing then
		return existing
	end
	local trio: { Part } = {}
	for i = 1, 3 do
		local st = Instance.new("Part")
		st.Name = `StunStar_{userId}_{i}`
		st.Size = Vector3.new(0.36, 0.36, 0.36)
		st.Anchored = true
		st.CanCollide = false
		st.CanQuery = false
		st.CanTouch = false
		st.CastShadow = false
		st.Material = Enum.Material.Neon
		st.Color = Color3.fromHex("#FFE14A")
		st.Transparency = 1
		st.Position = Vector3.new(0, -500, 0)
		st.Parent = fxFolder
		table.insert(trio, st)
	end
	starTriosByUser[userId] = trio
	return trio
end

local function ensureContainers()
	npcFolder = Instance.new("Folder")
	npcFolder.Name = "QS_ClientBears"
	npcFolder.Parent = workspace

	fxFolder = Instance.new("Folder")
	fxFolder.Name = "QS_ClientVFX"
	fxFolder.Parent = workspace

	waterPuddlePart = Instance.new("Part")
	waterPuddlePart.Name = "WcFloodPuddle"
	waterPuddlePart.Shape = Enum.PartType.Cylinder
	waterPuddlePart.Anchored = true
	waterPuddlePart.CanCollide = false
	waterPuddlePart.CanQuery = false
	waterPuddlePart.CanTouch = false
	waterPuddlePart.CastShadow = false
	waterPuddlePart.Material = Enum.Material.Neon
	waterPuddlePart.Color = Color3.fromHex("#5EC8FF")
	waterPuddlePart.Transparency = 1
	waterPuddlePart.Size = Vector3.new(0.08, 1, 1)
	waterPuddlePart.Parent = fxFolder

	-- Permanent Post-Task 3D Exit Beacon above SouthGlassExitMat (visible across ALL shifts once task is done!)
	local ez = OfficeLayoutConfig.ExitZone
	exitBeaconPart = Instance.new("Part")
	exitBeaconPart.Name = "QS_ExitOpenBeaconAnchor"
	exitBeaconPart.Size = Vector3.new(0.4, 0.4, 0.4)
	exitBeaconPart.Transparency = 1
	exitBeaconPart.Anchored = true
	exitBeaconPart.CanCollide = false
	exitBeaconPart.CanQuery = false
	exitBeaconPart.CanTouch = false
	exitBeaconPart.Position = Vector3.new(ez.x, 4.9, ez.z + 1.2)
	exitBeaconPart.Parent = fxFolder

	exitBeaconGui = Instance.new("BillboardGui")
	exitBeaconGui.Name = "QS_ExitOpenBillboard"
	exitBeaconGui.Size = UDim2.fromOffset(214, 36)
	exitBeaconGui.StudsOffset = Vector3.new(0, 0, 0)
	exitBeaconGui.AlwaysOnTop = true
	exitBeaconGui.MaxDistance = 160
	exitBeaconGui.Enabled = false
	exitBeaconGui.Parent = exitBeaconPart

	exitBeaconPill = Instance.new("TextLabel")
	exitBeaconPill.Size = UDim2.fromScale(1, 1)
	exitBeaconPill.BackgroundColor3 = Color3.fromHex("#27AE60")
	exitBeaconPill.BorderSizePixel = 0
	exitBeaconPill.Font = Enum.Font.GothamBlack
	exitBeaconPill.TextSize = 12
	exitBeaconPill.TextColor3 = Color3.new(1, 1, 1)
	exitBeaconPill.Text = "▲ EXIT OPEN! CLOCK OUT HERE!"
	exitBeaconPill.Parent = exitBeaconGui
	Instance.new("UICorner", exitBeaconPill).CornerRadius = UDim.new(0, 8)
	local exStroke = Instance.new("UIStroke", exitBeaconPill)
	exStroke.Color = Color3.fromHex("#0A0A0A")
	exStroke.Thickness = 2.2

	-- Build all 10 named Cast Bear Rigs
	local isZh = (ClientState.locale == "zh-HK")
	for _, spec in ipairs(CastConfig.List) do
		local rig = BearModelFactory.createBear({
			name = if isZh then spec.nameZh else spec.nameEn,
			shirtHex = spec.shirtHex,
			furIndex = spec.furIndex,
			scale = spec.scale,
			isBoss = (spec.role == "boss"),
			showNameplate = true,
			withBriefcase = false,
		})
		rig.model.Parent = npcFolder
		rigsByNumId[spec.numId] = rig
	end

	-- Build 12 Ambient Desk Colleague Bear Rigs
	for idx, _ in ipairs(OfficeLayoutConfig.ColleagueSeats) do
		local numId = CastConfig.ColleagueBaseNumId + idx
		local shirt = CastConfig.ColleagueShirts[((idx - 1) % #CastConfig.ColleagueShirts) + 1]
		local rig = BearModelFactory.createBear({
			name = `Colleague_{idx}`,
			shirtHex = shirt,
			furIndex = (idx % 4) + 1,
			scale = 1.04,
			isBoss = false,
			showNameplate = false,
			withBriefcase = true,
		})
		rig.model.Parent = npcFolder
		rigsByNumId[numId] = rig
	end
end

local function setRigVisible(rig: BearModelFactory.BearRig, visible: boolean, showBriefcase: boolean)
	for _, p in ipairs(rig.parts) do
		if p == rig.briefcase then
			p.Transparency = if (visible and showBriefcase) then 0 else 1
		elseif p == rig.clipboard then
			-- Managed by applyPose
		else
			p.Transparency = if visible then 0 else 1
		end
	end
	local np = rig.root:FindFirstChild("Nameplate")
	if np and np:IsA("BillboardGui") then
		np.Enabled = visible
	end
	if not visible then
		rig.bangGui.Enabled = false
		rig.qmarkGui.Enabled = false
		rig.speechGui.Enabled = false
	end
end

local function spawnClientProjectile(
	itemType: string,
	sx: number,
	sz: number,
	tx: number,
	tz: number,
	dur: number,
	skinId: string?
)
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Material = Enum.Material.SmoothPlastic
	if itemType == "cup" then
		p.Shape = Enum.PartType.Cylinder
		p.Size = Vector3.new(0.95, 0.80, 0.80)
		p.Color = Color3.fromHex("#F7F5EE")
	elseif itemType == "can" then
		p.Shape = Enum.PartType.Cylinder
		p.Size = Vector3.new(0.98, 0.65, 0.65)
		p.Color = Color3.fromHex("#E53935")
	else
		p.Size = Vector3.new(0.95, 0.45, 0.4)
		p.Color = Color3.fromHex("#3B6EE8")
	end

	-- Apply equipped Paycheck Shop Throwable Skin override
	if skinId == "skin_golden_mug" then
		p.Color = Color3.fromHex("#FFD700")
		p.Material = Enum.Material.Neon
	elseif skinId == "skin_energy_can" then
		p.Color = Color3.fromHex("#00F5D4")
		p.Material = Enum.Material.Neon
	elseif skinId == "skin_red_stapler" then
		p.Color = Color3.fromHex("#D62828")
		p.Material = Enum.Material.Metal
	elseif skinId == "skin_rubber_chicken" then
		p.Shape = Enum.PartType.Block
		p.Size = Vector3.new(1.10, 0.55, 0.50)
		p.Color = Color3.fromHex("#FFBE0B")
	end

	p.Position = Vector3.new(sx, 3.2, sz)
	p.Parent = fxFolder
	AudioLightingController.attachProjectileWhoosh(p)

	table.insert(flyingProjectiles, {
		part = p,
		sx = sx,
		sz = sz,
		tx = tx,
		tz = tz,
		elapsed = 0,
		dur = math.max(0.1, dur),
	})
end

local function spawnSoundRipple(x: number, z: number, radius: number, colorHex: string)
	local ring = Instance.new("Part")
	ring.Shape = Enum.PartType.Cylinder
	ring.Anchored = true
	ring.CanCollide = false
	ring.CanQuery = false
	ring.CanTouch = false
	ring.CastShadow = false
	ring.Material = Enum.Material.Neon
	ring.Color = Color3.fromHex(colorHex)
	ring.Size = Vector3.new(0.07, 1.5, 1.5)
	ring.CFrame = CFrame.new(x, 0.09, z) * CFrame.Angles(0, 0, math.rad(90))
	ring.Transparency = 0.35
	ring.Parent = fxFolder

	table.insert(activeRipples, {
		part = ring,
		x = x,
		z = z,
		maxRadius = radius,
		elapsed = 0,
		dur = 0.72,
	})
end

function NpcClientRenderer.init()
	ensureContainers()

	Remotes.Unreliable("NpcSnapshot").OnClientEvent:Connect(function(buf: buffer)
		if typeof(buf) ~= "buffer" then
			return
		end
		local now = os.clock()
		local records = Remotes.decodeNpcSnapshots(buf)
		for _, rec in ipairs(records) do
			local existing = ClientState.npcs[rec.numId]
			if not existing then
				ClientState.npcs[rec.numId] = {
					numId = rec.numId,
					x = rec.x,
					z = rec.z,
					angle = rec.angle,
					targetX = rec.x,
					targetZ = rec.z,
					targetAngle = rec.angle,
					stateCode = rec.stateCode,
					flags = rec.flags,
					walkPhase = 0,
					lastSeenAt = now,
				}
			else
				-- Snap if teleported >18 studs (e.g. round reset)
				if math.hypot(rec.x - existing.x, rec.z - existing.z) > 18.0 then
					existing.x = rec.x
					existing.z = rec.z
					existing.angle = rec.angle
				end
				existing.targetX = rec.x
				existing.targetZ = rec.z
				existing.targetAngle = rec.angle
				existing.stateCode = rec.stateCode
				existing.flags = rec.flags
				existing.lastSeenAt = now
			end
		end
	end)

	Remotes.Reliable("NpcSpeech").OnClientEvent:Connect(function(actorId: string, keyOrText: string, dur: number)
		local loc = Localization.getTable(ClientState.locale)
		local line = (loc.speech :: any)[keyOrText]
		if not line then
			local spec = CastConfig.ById[actorId]
			if spec then
				line = if ClientState.locale == "zh-HK" then spec.chatLineZh else spec.chatLineEn
			else
				line = keyOrText
			end
		end
		speechByActorId[actorId] = {
			text = line,
			left = dur,
			total = math.max(0.1, dur),
		}
	end)

	Remotes.Unreliable("ProjectileArc").OnClientEvent:Connect(
		function(itemType: string, sx: number, sz: number, tx: number, tz: number, flightSec: number, skinId: string?)
			spawnClientProjectile(itemType, sx, sz, tx, tz, flightSec, skinId)
		end
	)

	Remotes.Unreliable("SoundRipple").OnClientEvent:Connect(
		function(x: number, z: number, radius: number, colorHex: string, _sfxName: string)
			spawnSoundRipple(x, z, radius, colorHex)
		end
	)

	-- Track 3D stun & Grace Shield durations across ALL human players and AI Coworker Bots!
	Remotes.Reliable("PlayerStatusSync").OnClientEvent:Connect(
		function(userId: number, statusType: string, dur: number, _extra: any)
			local now = os.clock()
			if statusType == "Stunned" or statusType == "PuddleSlip" then
				stunUntilByUser[userId] = math.max(stunUntilByUser[userId] or 0, now + dur)
				shieldUntilByUser[userId] = math.max(shieldUntilByUser[userId] or 0, now + GameConfig.PostHitImmunitySec)
			elseif statusType == "StunEnd" then
				stunUntilByUser[userId] = 0
			elseif statusType == "StickySlow" then
				shieldUntilByUser[userId] = math.max(shieldUntilByUser[userId] or 0, now + GameConfig.PostHitImmunitySec)
			elseif statusType == "DetentionReleased" then
				stunUntilByUser[userId] = 0
				shieldUntilByUser[userId] = math.max(shieldUntilByUser[userId] or 0, now + dur)
			elseif statusType == "Detained" or statusType == "Escaped" then
				stunUntilByUser[userId] = 0
				shieldUntilByUser[userId] = 0
			end
		end
	)

	RunService.RenderStepped:Connect(function(rawDt: number)
		local dt = math.min(0.06, rawDt)
		local now = os.clock()
		local lerpAlpha = 1.0 - math.pow(0.0004, dt)
		local isZh = (ClientState.locale == "zh-HK")
		local loc = Localization.getTable(ClientState.locale)
		local inRace = (
			ClientState.phase == "Racing"
			or ClientState.phase == "SoloTrial"
			or ClientState.phase == "SeatedIntro"
		)

		-- Permanent Post-Task 3D Exit Beacon (active across ALL matches once personal task is complete!)
		local showExitBeacon = inRace
			and ClientState.isActiveRacer
			and ClientState.objectiveDone
			and (not ClientState.isEscaped)
		exitBeaconGui.Enabled = showExitBeacon
		if showExitBeacon then
			exitBeaconPill.Text = loc.ui.exitOpenBeacon
			local bob = math.sin(now * 5.0) * 0.42
			exitBeaconGui.StudsOffset = Vector3.new(0, bob, 0)
			exitBeaconPill.BackgroundColor3 = if math.floor(now * 4) % 2 == 0
				then Color3.fromHex("#27AE60")
				else Color3.fromHex("#2ECC71")
		end

		-- Local player XZ for distance culling & spot tension meter
		local myX, myZ = 66.0, 44.0
		local char = LocalPlayer.Character
		local hrp = if char then char:FindFirstChild("HumanoidRootPart") else nil
		if hrp and hrp:IsA("BasePart") then
			myX, myZ = hrp.Position.X, hrp.Position.Z
		end

		local maxThreat = 0.0

		for numId, rig in pairs(rigsByNumId) do
			local snap = ClientState.npcs[numId]
			local visible = (snap ~= nil) and ((now - snap.lastSeenAt) < 0.65) and (snap.stateCode ~= 0)
			if not visible or not snap then
				setRigVisible(rig, false, false)
				continue
			end

			local showBag = bit32.band(snap.flags, 16) ~= 0
			setRigVisible(rig, true, showBag)

			local prevX, prevZ = snap.x, snap.z
			snap.x += (snap.targetX - snap.x) * lerpAlpha
			snap.z += (snap.targetZ - snap.z) * lerpAlpha
			local angDiff = VisionMath.wrapAngle(snap.targetAngle - snap.angle)
			snap.angle += angDiff * lerpAlpha

			local isMoving = bit32.band(snap.flags, 1) ~= 0
			local stepMoved = math.hypot(snap.x - prevX, snap.z - prevZ)
			if isMoving then
				snap.walkPhase += math.max(stepMoved * 1.15, dt * 7.5)
			end

			local mode: "walk" | "seated" | "clipboard" = "walk"
			if snap.stateCode == 5 then
				mode = "seated"
			elseif snap.stateCode == 7 then
				mode = "clipboard"
			end

			BearModelFactory.applyPose(rig, snap.x, snap.z, snap.angle, mode, snap.walkPhase, isMoving, now)

			-- Alert `!` / `?` Badges & Clippy Speech Balloons for named Cast Bears
			local spec = CastConfig.ByNumId[numId]
			if spec then
				local isAlert = bit32.band(snap.flags, 2) ~= 0
				local isSusp = bit32.band(snap.flags, 4) ~= 0
				rig.bangGui.Enabled = isAlert
				rig.qmarkGui.Enabled = (not isAlert) and isSusp

				local nextBadge = if isAlert then 2 elseif isSusp then 1 else 0
				local prevBadge = prevBadgeByNumId[numId] or 0
				if nextBadge ~= prevBadge then
					prevBadgeByNumId[numId] = nextBadge
					if nextBadge == 2 then
						AudioLightingController.playSpatialSfx("npcAlertSpot", snap.x, snap.z, 4.6)
					elseif nextBadge == 1 and prevBadge == 0 then
						AudioLightingController.playSpatialSfx("npcSuspicious", snap.x, snap.z, 4.4)
					end
				end

				if isAlert and ClientState.isActiveRacer and not ClientState.isEscaped then
					local d = math.hypot(snap.x - myX, snap.z - myZ)
					if d < 36.0 then
						local weight = if spec.role == "boss" then 1.0 else 0.65
						maxThreat = math.max(maxThreat, weight * (1.0 - d / 36.0))
					end
				end

				local sp = speechByActorId[spec.id]
				if sp then
					sp.left -= dt
					if sp.left <= 0 then
						speechByActorId[spec.id] = nil
						rig.speechGui.Enabled = false
					else
						rig.speechGui.Enabled = true
						rig.speechText.Text = sp.text
						rig.speechFill.Size = UDim2.fromScale(math.clamp(sp.left / sp.total, 0, 1), 1)
					end
				else
					rig.speechGui.Enabled = false
				end
			end
		end

		if maxThreat > 0 then
			ClientState.spotTension = math.min(0.92, ClientState.spotTension + maxThreat * dt * 2.2)
		else
			ClientState.spotTension = math.max(0.0, ClientState.spotTension - dt * 1.6)
		end

		-- Animate Spinning Prop & Pickup Beacons + Short-Range 3D Micro-Tags + Assigned Objective Ring
		for _, beacon in ipairs(CollectionService:GetTagged(GameConfig.Tags.Interactable)) do
			if beacon:IsA("BasePart") then
				local pid = beacon:GetAttribute("PropId")
				local cd = if typeof(pid) == "string" then (ClientState.propCooldowns[pid] or 0) else 0
				local pKind = tostring(beacon:GetAttribute("PropKind") or "")
				local disabledPower = (pKind == "power" and ClientState.permanentBlackout)
				local hideBlinds = (pKind == "blinds" and ClientState.blindsLeft > 0 and ClientState.blindsLockedLeft > 0)
				local ready = (cd <= 0 and not disabledPower and not hideBlinds)

				beacon.Transparency = if ready then 0.1 else 1.0
				local baseY = (beacon:GetAttribute("BaseY") :: number?) or 5.6
				beacon.CFrame = CFrame.new(beacon.Position.X, baseY + math.sin(now * 3.5) * 0.35, beacon.Position.Z)
					* CFrame.Angles(math.rad(45), now * 1.9, math.rad(45))

				local tagBb, tagLbl = ensureMicroTag(beacon, "QS_PropMicroTag", 1.1, "#12161C", "#FFE14A")
				local shortMap = if isZh then PROP_SHORT_ZH else PROP_SHORT_EN
				tagLbl.Text = shortMap[pKind] or string.upper(pKind)
				tagBb.Enabled = inRace and ready
			end
		end

		for _, pickupInst in ipairs(CollectionService:GetTagged(GameConfig.Tags.PickupNode)) do
			if pickupInst:IsA("Model") then
				local pickupId = tostring(pickupInst:GetAttribute("PickupId") or "")
				local itemType = tostring(pickupInst:GetAttribute("ItemType") or "")
				local anchorPart = pickupInst:FindFirstChild("Beacon")
				if not (anchorPart and anchorPart:IsA("BasePart")) then
					anchorPart = pickupInst.PrimaryPart
				end
				if anchorPart and anchorPart:IsA("BasePart") then
					local available = (ClientState.availablePickups[pickupId] == true) and (anchorPart.Transparency < 0.95)
					local tagBb, tagLbl = ensureMicroTag(anchorPart, "QS_PickupMicroTag", 1.05, "#FFFFE1", "#0A0A0A")
					local shortMap = if isZh then PICKUP_SHORT_ZH else PICKUP_SHORT_EN
					tagLbl.Text = shortMap[itemType] or string.upper(itemType)
					tagBb.Enabled = inRace and available
				end
			end
		end

		for _, ring in ipairs(CollectionService:GetTagged(GameConfig.Tags.ObjectiveStation)) do
			if ring:IsA("BasePart") then
				local stId = ring:GetAttribute("StationId")
				local stSpec = ClientState.assignedStation
				local isMine = ClientState.isActiveRacer
					and not ClientState.objectiveDone
					and stSpec ~= nil
					and stSpec.id == stId

				local taskPrompt = ring:FindFirstChild("QS_LocalTaskPrompt") :: ProximityPrompt?
				local taskBill = ring:FindFirstChild("QS_LocalTaskBillboard") :: BillboardGui?

				if isMine and stSpec then
					local pulse = 4.4 + math.sin(now * 5.2) * 0.85
					ring.Transparency = 0.15
					ring.Size = Vector3.new(0.18, pulse, pulse)

					if not taskPrompt then
						local pp = Instance.new("ProximityPrompt")
						pp.Name = "QS_LocalTaskPrompt"
						pp.HoldDuration = 0
						pp.KeyboardKeyCode = Enum.KeyCode.E
						pp.GamepadKeyCode = Enum.KeyCode.ButtonX
						pp.ClickablePrompt = true
						pp.RequiresLineOfSight = false
						pp.MaxActivationDistance = 7.5
						pp.Triggered:Connect(function(who: Player)
							if who == LocalPlayer and ClientState.assignedStation and not ClientState.objectiveDone then
								Remotes.Reliable("RequestInteract"):FireServer("objective", ClientState.assignedStation.id)
							end
						end)
						pp.Parent = ring
						taskPrompt = pp
					end
					if taskPrompt then
						taskPrompt.ObjectText = if isZh then "收工手尾" else "18:00 TASK"
						taskPrompt.ActionText = if isZh then stSpec.promptZh else stSpec.promptEn
						taskPrompt.Enabled = true
					end

					if not taskBill then
						local bb = Instance.new("BillboardGui")
						bb.Name = "QS_LocalTaskBillboard"
						bb.Size = UDim2.fromOffset(148, 34)
						bb.StudsOffset = Vector3.new(0, 4.4, 0)
						bb.AlwaysOnTop = true
						bb.MaxDistance = 120
						bb.Parent = ring

						local pill = Instance.new("TextLabel")
						pill.Name = "TaskPill"
						pill.Size = UDim2.fromScale(1, 1)
						pill.BackgroundColor3 = Color3.fromHex("#FFE14A")
						pill.BorderSizePixel = 0
						pill.Font = Enum.Font.GothamBlack
						pill.TextSize = 12
						pill.TextColor3 = Color3.fromHex("#0A0A0A")
						pill.Parent = bb
						Instance.new("UICorner", pill).CornerRadius = UDim.new(0, 6)
						local stStroke = Instance.new("UIStroke", pill)
						stStroke.Color = Color3.fromHex("#0A0A0A")
						stStroke.Thickness = 2
						taskBill = bb
					end
					if taskBill then
						local pill = taskBill:FindFirstChild("TaskPill")
						if pill and pill:IsA("TextLabel") then
							pill.Text = `▼ {if isZh then stSpec.hudZh else stSpec.hudEn}`
						end
						taskBill.Enabled = true
					end
				else
					ring.Transparency = 1.0
					if taskPrompt then
						taskPrompt.Enabled = false
					end
					if taskBill then
						taskBill.Enabled = false
					end
				end
			end
		end

		-- 3D Character Status VFX (Orbiting Stun Stars + Cyan Grace Shield Highlight across all racers & bots)
		local activeRacerModels: { [number]: Model } = {}
		if inRace then
			for _, p in ipairs(Players:GetPlayers()) do
				if p.Character and p.Character.Parent then
					activeRacerModels[p.UserId] = p.Character
				end
			end
			local botFolder = workspace:FindFirstChild("QS_BotRacers")
			if botFolder then
				for _, bm in ipairs(botFolder:GetChildren()) do
					if bm:IsA("Model") then
						local bUid = bm:GetAttribute("BotUserId")
						if typeof(bUid) == "number" then
							activeRacerModels[bUid] = bm
						end
					end
				end
			end
		else
			table.clear(stunUntilByUser)
			table.clear(shieldUntilByUser)
		end

		for uid, trio in pairs(starTriosByUser) do
			local m = activeRacerModels[uid]
			local stunEnd = stunUntilByUser[uid] or 0
			local headPart = if m then (m:FindFirstChild("Head") or m:FindFirstChild("HumanoidRootPart")) else nil
			if inRace and now < stunEnd and headPart and headPart:IsA("BasePart") and headPart.Position.Z > 0.5 then
				local cx, cy, cz = headPart.Position.X, headPart.Position.Y + 1.25, headPart.Position.Z
				for idx, star in ipairs(trio) do
					local ang = now * 5.2 + (idx - 1) * ((math.pi * 2) / 3)
					star.Transparency = 0.05
					star.CFrame = CFrame.new(cx + math.cos(ang) * 1.15, cy + math.sin(now * 8 + idx) * 0.12, cz + math.sin(ang) * 1.15)
						* CFrame.Angles(math.rad(45), ang, math.rad(45))
				end
			else
				for _, star in ipairs(trio) do
					if star.Transparency < 1 then
						star.Transparency = 1
						star.Position = Vector3.new(0, -500, 0)
					end
				end
			end
		end
		-- Ensure newly stunned users have their star trio instantiated immediately
		for uid, stunEnd in pairs(stunUntilByUser) do
			if inRace and now < stunEnd and not starTriosByUser[uid] then
				getOrCreateStarTrio(uid)
			end
		end

		for uid, m in pairs(activeRacerModels) do
			local shieldEnd = shieldUntilByUser[uid] or 0
			local stunEnd = stunUntilByUser[uid] or 0
			local wantShield = inRace and (now < shieldEnd) and (now >= stunEnd)
			local hl = m:FindFirstChild("QS_GraceShieldVfx")
			if wantShield then
				if not (hl and hl:IsA("Highlight")) then
					local newHl = Instance.new("Highlight")
					newHl.Name = "QS_GraceShieldVfx"
					newHl.DepthMode = Enum.HighlightDepthMode.Occluded
					newHl.FillColor = Color3.fromHex("#5EC8FF")
					newHl.OutlineColor = Color3.fromHex("#E6FBFF")
					newHl.Parent = m
					hl = newHl
				end
				if hl and hl:IsA("Highlight") then
					hl.Enabled = true
					hl.FillTransparency = 0.65 + math.sin(now * 9.0) * 0.12
					hl.OutlineTransparency = 0.12
				end
			elseif hl and hl:IsA("Highlight") then
				hl.Enabled = false
			end
		end

		-- Render WC Flood Puddle & Coffee Spills
		local puddle = ClientState.waterPuddle
		if puddle and puddle.left > 0 then
			waterPuddlePart.Transparency = 0.42
			local diam = puddle.radius * 2
			waterPuddlePart.Size = Vector3.new(0.08, diam, diam)
			waterPuddlePart.CFrame = CFrame.new(puddle.x, 0.06, puddle.z) * CFrame.Angles(0, 0, math.rad(90))
		else
			waterPuddlePart.Transparency = 1.0
		end

		local spills = ClientState.coffeeSpills
		while #spillPartsPool < #spills do
			local sp = Instance.new("Part")
			sp.Shape = Enum.PartType.Cylinder
			sp.Anchored = true
			sp.CanCollide = false
			sp.CanQuery = false
			sp.CanTouch = false
			sp.CastShadow = false
			sp.Color = Color3.fromHex("#4B2E1E")
			sp.Parent = fxFolder
			table.insert(spillPartsPool, sp)
		end
		for i = 1, #spillPartsPool do
			local spData = spills[i]
			local part = spillPartsPool[i]
			if spData then
				local diam = spData.radius * 2
				part.Transparency = 0.25
				part.Size = Vector3.new(0.06, diam, diam)
				part.CFrame = CFrame.new(spData.x, 0.05, spData.z) * CFrame.Angles(0, 0, math.rad(90))
			else
				part.Transparency = 1.0
			end
		end

		-- Step Flying Projectiles (0.42s Parabolic Arc)
		for i = #flyingProjectiles, 1, -1 do
			local pr = flyingProjectiles[i]
			pr.elapsed += dt
			local t = math.clamp(pr.elapsed / pr.dur, 0, 1)
			local px = pr.sx + (pr.tx - pr.sx) * t
			local pz = pr.sz + (pr.tz - pr.sz) * t
			local py = 3.2 * (1 - t) + 0.35 * t + 4.0 * t * (1 - t) * GameConfig.ThrowArcPeakStuds
			pr.part.CFrame = CFrame.new(px, py, pz) * CFrame.Angles(t * 9.0, t * 5.0, t * 6.0)
			if t >= 1.0 then
				pr.part:Destroy()
				table.remove(flyingProjectiles, i)
			end
		end

		-- Step Expanding Sound Ripples
		for i = #activeRipples, 1, -1 do
			local rp = activeRipples[i]
			rp.elapsed += dt
			local t = math.clamp(rp.elapsed / rp.dur, 0, 1)
			local diam = (1.5 + t * rp.maxRadius) * 2
			rp.part.Size = Vector3.new(0.07, diam, diam)
			rp.part.CFrame = CFrame.new(rp.x, 0.09, rp.z) * CFrame.Angles(0, 0, math.rad(90))
			rp.part.Transparency = 0.32 + t * 0.68
			if t >= 1.0 then
				rp.part:Destroy()
				table.remove(activeRipples, i)
			end
		end
	end)
end

return table.freeze(NpcClientRenderer)
