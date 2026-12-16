--!strict
--[[
	BotRunnerService.luau
	Automated 8-Player Server Bot Runners & Multi-Shift Soak/Balance Harness for Quick Sync?.
	- Spawns up to 8 visible 3D Blocky Office Employee Bot Rigs (`Workspace.QS_BotRacers`) across
	  4 distinct player archetypes:
	    1. `Speedrunner` (optimal A* route + reactive last-second crouch cover)
	    2. `Ghost` (proactive stealth crouch, closes Boss Blinds, triggers lures to clear guards)
	    3. `Saboteur` (grabs Mugs/Cans/Staplers, leads & snipes rivals, floods WC, cuts power, yanks Blinds open!)
	    4. `Panicker` (casual sprinter testing Detention teleports, WC puddle wipeouts & Social Hold mashing)
	- Runs bots through the EXACT same server-authoritative `ObjectiveService` (including 10Hz Anti-TP
	  audit!), `AIService` vision/detention/social-hold checks, and `SabotageService` throw/prop rules.
	- Supports both:
	    * 1-Click In-Game "Fill to 8 with AI Bots" toggle (Studio & Private Server / Chaos Host)
	    * Zero-Player Studio `Run (F8)` 8-Bot Continuous Soak Test (`tools/Run8BotSoakTest.commandbar.luau`)
	      printing structured per-day Escape %, Gold/Median clock-out times, Sabotage, & Anti-Cheat reports!
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared.Config.GameConfig)
local LevelsConfig = require(Shared.Config.LevelsConfig)
local MapSolids = require(Shared.Core.MapSolids)
local OfficeLayoutConfig = require(Shared.Config.OfficeLayoutConfig)
local PropsConfig = require(Shared.Config.PropsConfig)
local VisionMath = require(Shared.Core.VisionMath)

local AIService = require(script.Parent.AIService)
local NavGrid = require(script.Parent.NavGrid)
local ObjectiveService = require(script.Parent.ObjectiveService)
local SabotageService = require(script.Parent.SabotageService)

export type BotArchetype = "Speedrunner" | "Ghost" | "Saboteur" | "Panicker"

type RosterDef = {
	slot: number,
	userId: number,
	displayName: string,
	archetype: BotArchetype,
	shirtHex: string,
	tieHex: string,
	hairHex: string,
	skinHex: string,
}

type BotRig = {
	model: Model,
	hrp: Part,
	torso: Part,
	head: Part,
	tie: Part,
	lanyardL: Part,
	lanyardR: Part,
	armL: Part,
	armR: Part,
	legL: Part,
	legR: Part,
}

type BotAgent = {
	def: RosterDef,
	rig: BotRig,
	goalX: number,
	goalZ: number,
	nav: { NavGrid.PathPoint },
	navIdx: number,
	repathTimer: number,
	thinkTimer: number,
	mashTimer: number,
	throwCd: number,
	propCd: number,
	walkPhase: number,
	detourPickupId: string?,
	detourPropId: string?,
}

type DaySoakBucket = {
	dayId: string,
	goldSec: number,
	shifts: number,
	racers: number,
	escaped: number,
	escapeTimes: { number },
	fastestSec: number?,
	detentions: number,
	throws: number,
	hits: number,
	vestibuleSaves: number,
	puddleSlips: number,
	antiCheatStrikes: number,
}

local BOT_ROSTER: { RosterDef } = {
	{ slot = 1, userId = -9001, displayName = "[BOT] Sam", archetype = "Speedrunner", shirtHex = "#DCE8F7", tieHex = "#C81E1E", hairHex = "#2C1E16", skinHex = "#F3C9A2" },
	{ slot = 2, userId = -9002, displayName = "[BOT] Mei", archetype = "Ghost", shirtHex = "#E4F2EE", tieHex = "#008080", hairHex = "#181619", skinHex = "#F5D4B8" },
	{ slot = 3, userId = -9003, displayName = "[BOT] Kai", archetype = "Saboteur", shirtHex = "#F8E9D6", tieHex = "#F0B429", hairHex = "#4A2E1B", skinHex = "#E0AC7E" },
	{ slot = 4, userId = -9004, displayName = "[BOT] Alex", archetype = "Panicker", shirtHex = "#EAE6F8", tieHex = "#1A3A6B", hairHex = "#6E4726", skinHex = "#F2C6A0" },
	{ slot = 5, userId = -9005, displayName = "[BOT] Chloe", archetype = "Speedrunner", shirtHex = "#E5F5E0", tieHex = "#2FA044", hairHex = "#8C5428", skinHex = "#F6D7BE" },
	{ slot = 6, userId = -9006, displayName = "[BOT] Zoe", archetype = "Saboteur", shirtHex = "#FADCE8", tieHex = "#C81E1E", hairHex = "#241C24", skinHex = "#C68B59" },
	{ slot = 7, userId = -9007, displayName = "[BOT] Lucas", archetype = "Ghost", shirtHex = "#E6EEF4", tieHex = "#181412", hairHex = "#3B2B20", skinHex = "#E8B892" },
	{ slot = 8, userId = -9008, displayName = "[BOT] Toby", archetype = "Panicker", shirtHex = "#FFF1DB", tieHex = "#1A3A6B", hairHex = "#5A3821", skinHex = "#D99E6A" },
}

local BotRunnerService = {}

local botFolder: Folder? = nil
local agentsByUserId: { [number]: BotAgent } = {}

local botFillEnabled = false
local soloAutoBotsEnabled = true
local soloAutoBotTotal = 6
local targetTotalRacers = 8
local soakModeActive = false
local fastIntermissionEnabled = false
local printEveryShift = true

local currentLevelRef: LevelsConfig.LevelDef? = nil
local totalShiftsSoaked = 0
local stepDtSamples = 0
local stepDtSum = 0.0
local soakByDay: { [string]: DaySoakBucket } = {}

for _, lvl in ipairs(LevelsConfig.List) do
	soakByDay[lvl.id] = {
		dayId = lvl.id,
		goldSec = lvl.goldSec,
		shifts = 0,
		racers = 0,
		escaped = 0,
		escapeTimes = {},
		fastestSec = nil,
		detentions = 0,
		throws = 0,
		hits = 0,
		vestibuleSaves = 0,
		puddleSlips = 0,
		antiCheatStrikes = 0,
	}
end

local function ensureBotFolder(): Folder
	if botFolder and botFolder.Parent then
		return botFolder
	end
	local existing = workspace:FindFirstChild("QS_BotRacers")
	if existing and existing:IsA("Folder") then
		botFolder = existing
		return existing
	end
	local f = Instance.new("Folder")
	f.Name = "QS_BotRacers"
	f.Parent = workspace
	botFolder = f
	return f
end

local function makeBotPart(parent: Instance, name: string, size: Vector3, hex: string): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Material = Enum.Material.SmoothPlastic
	p.CollisionGroup = GameConfig.CollisionGroups.Players
	p.Size = size
	p.Color = Color3.fromHex(hex)
	p.Parent = parent
	return p
end

local function createBotRig(def: RosterDef): BotRig
	local folder = ensureBotFolder()
	local model = Instance.new("Model")
	model.Name = `BotRacer_{def.slot}`
	model:SetAttribute("IsBotRacer", true)
	model:SetAttribute("BotUserId", def.userId)
	model:SetAttribute("Archetype", def.archetype)

	local hrp = makeBotPart(model, "HumanoidRootPart", Vector3.new(2.0, 2.0, 1.0), def.shirtHex)
	hrp.Transparency = 1
	hrp.CastShadow = false

	local torso = makeBotPart(model, "UpperTorso", Vector3.new(1.9, 1.9, 0.95), def.shirtHex)
	local head = makeBotPart(model, "Head", Vector3.new(1.18, 1.18, 1.18), def.skinHex)
	local hair = makeBotPart(model, "HairCap", Vector3.new(1.24, 0.42, 1.24), def.hairHex)
	hair.CastShadow = false

	local badgeColor = GameConfig.RacerColors[((def.slot - 1) % #GameConfig.RacerColors) + 1]
	local tie = makeBotPart(model, "ClipOnTie", Vector3.new(0.22, 0.90, 0.06), def.tieHex)
	tie.CastShadow = false
	local lanyardL = makeBotPart(model, "LanyardL", Vector3.new(0.11, 0.90, 0.06), "#FFFFFF")
	lanyardL.Color = badgeColor
	lanyardL.CastShadow = false
	local lanyardR = makeBotPart(model, "LanyardR", Vector3.new(0.11, 0.90, 0.06), "#FFFFFF")
	lanyardR.Color = badgeColor
	lanyardR.CastShadow = false

	local armL = makeBotPart(model, "LeftArm", Vector3.new(0.82, 1.85, 0.82), def.shirtHex)
	local armR = makeBotPart(model, "RightArm", Vector3.new(0.82, 1.85, 0.82), def.shirtHex)
	local legL = makeBotPart(model, "LeftLeg", Vector3.new(0.86, 1.90, 0.86), "#2B3038")
	local legR = makeBotPart(model, "RightLeg", Vector3.new(0.86, 1.90, 0.86), "#2B3038")

	-- Nameplate BillboardGui
	local bb = Instance.new("BillboardGui")
	bb.Name = "BotNameplate"
	bb.Adornee = head
	bb.Size = UDim2.fromOffset(132, 26)
	bb.StudsOffset = Vector3.new(0, 1.45, 0)
	bb.MaxDistance = 85
	bb.AlwaysOnTop = false
	bb.Parent = head

	local lbl = Instance.new("TextLabel")
	lbl.Size = UDim2.fromScale(1, 1)
	lbl.BackgroundColor3 = Color3.fromHex("#12161C")
	lbl.BackgroundTransparency = 0.25
	lbl.BorderSizePixel = 0
	lbl.Font = Enum.Font.GothamBold
	lbl.TextSize = 11
	lbl.TextColor3 = badgeColor
	lbl.Text = `{def.displayName} · {string.sub(def.archetype, 1, 5)}`
	lbl.Parent = bb
	Instance.new("UICorner", lbl).CornerRadius = UDim.new(0, 5)

	-- Keep HairCap welded visually in applyBotPose via head CFrame
	head:SetAttribute("HasHair", true)
	model.PrimaryPart = hrp
	model.Parent = folder

	return {
		model = model,
		hrp = hrp,
		torso = torso,
		head = head,
		tie = tie,
		lanyardL = lanyardL,
		lanyardR = lanyardR,
		armL = armL,
		armR = armR,
		legL = legL,
		legR = legR,
	}
end

local function applyBotRigPose(
	rig: BotRig,
	rootCf: CFrame,
	mode: "stand" | "crouch" | "typing" | "stumble" | "victory",
	phase: number,
	isMoving: boolean
)
	rig.hrp.CFrame = rootCf
	local hair = rig.head.Parent and rig.head.Parent:FindFirstChild("HairCap")

	local dropY = 0.0
	local torsoTilt = 0.0
	local swing = if isMoving then math.sin(phase) * 0.55 else 0.0
	local armPitchL = -swing * 0.75
	local armPitchR = swing * 0.75
	local legPitchL = swing
	local legPitchR = -swing

	if mode == "crouch" then
		dropY = -1.18
		torsoTilt = math.rad(-24)
		legPitchL = math.rad(48) + swing * 0.45
		legPitchR = math.rad(48) - swing * 0.45
		armPitchL = math.rad(25) - swing * 0.35
		armPitchR = math.rad(25) + swing * 0.35
	elseif mode == "typing" then
		dropY = -0.78
		torsoTilt = math.rad(-12)
		legPitchL = math.rad(76)
		legPitchR = math.rad(76)
		armPitchL = math.rad(62) + math.sin(phase * 3.0) * 0.18
		armPitchR = math.rad(62) + math.cos(phase * 3.1) * 0.18
	elseif mode == "stumble" then
		torsoTilt = math.rad(16) + math.sin(phase * 2.2) * 0.22
		armPitchL = math.rad(122) + math.sin(phase * 2.5) * 0.32
		armPitchR = math.rad(122) - math.sin(phase * 2.5) * 0.32
	elseif mode == "victory" then
		dropY = math.abs(math.sin(phase * 0.9)) * 0.25
		armPitchL = math.rad(148)
		armPitchR = math.rad(148)
	end

	local torsoCf = rootCf * CFrame.new(0, dropY, 0) * CFrame.Angles(torsoTilt, 0, 0)
	rig.torso.CFrame = torsoCf
	rig.head.CFrame = torsoCf * CFrame.new(0, 1.56, 0)
	if hair and hair:IsA("BasePart") then
		hair.CFrame = rig.head.CFrame * CFrame.new(0, 0.44, 0.02)
	end

	rig.tie.CFrame = torsoCf * CFrame.new(0, 0.16, -0.50)
	rig.lanyardL.CFrame = torsoCf * CFrame.new(-0.24, 0.24, -0.49) * CFrame.Angles(0, 0, math.rad(-14))
	rig.lanyardR.CFrame = torsoCf * CFrame.new(0.24, 0.24, -0.49) * CFrame.Angles(0, 0, math.rad(14))

	rig.armL.CFrame = torsoCf * CFrame.new(-1.38, 0.72, 0) * CFrame.Angles(armPitchL, 0, 0) * CFrame.new(0, -0.72, 0)
	rig.armR.CFrame = torsoCf * CFrame.new(1.38, 0.72, 0) * CFrame.Angles(armPitchR, 0, 0) * CFrame.new(0, -0.72, 0)
	rig.legL.CFrame = rootCf * CFrame.new(-0.48, -0.95 + dropY * 0.45, 0) * CFrame.Angles(legPitchL, 0, 0) * CFrame.new(0, -0.82, 0)
	rig.legR.CFrame = rootCf * CFrame.new(0.48, -0.95 + dropY * 0.45, 0) * CFrame.Angles(legPitchR, 0, 0) * CFrame.new(0, -0.82, 0)
end

local function getOrCreateAgent(def: RosterDef): BotAgent
	local existing = agentsByUserId[def.userId]
	if existing and existing.rig.model.Parent then
		return existing
	end
	local rig = createBotRig(def)
	local agent: BotAgent = {
		def = def,
		rig = rig,
		goalX = 44.0,
		goalZ = -18.0,
		nav = {},
		navIdx = 1,
		repathTimer = 0,
		thinkTimer = def.slot * 0.03,
		mashTimer = 0,
		throwCd = 0,
		propCd = 0,
		walkPhase = def.slot * 0.9,
		detourPickupId = nil,
		detourPropId = nil,
	}
	agentsByUserId[def.userId] = agent
	return agent
end

-- =========================================================================
-- PUBLIC CONTROLS (In-Game Studio/Host Toggle + Command Bar Soak Runner)
-- =========================================================================

function BotRunnerService.isBotFillEnabled(): boolean
	if botFillEnabled then
		return true
	end
	return soloAutoBotsEnabled and #Players:GetPlayers() <= 1
end

function BotRunnerService.isSoakModeActive(): boolean
	return soakModeActive
end

function BotRunnerService.isFastIntermission(): boolean
	return fastIntermissionEnabled
end

function BotRunnerService.getDesiredBotCount(humanCount: number): number
	if humanCount == 0 and not soakModeActive then
		return 0
	end
	if soakModeActive or botFillEnabled then
		return math.clamp(targetTotalRacers - humanCount, 0, GameConfig.MaxActiveRacers)
	end
	if soloAutoBotsEnabled and humanCount == 1 then
		return math.clamp(soloAutoBotTotal - 1, 0, GameConfig.MaxActiveRacers - 1)
	end
	return 0
end

function BotRunnerService.setBotFillEnabled(enabled: boolean, desiredTotal: number?)
	botFillEnabled = enabled
	soloAutoBotsEnabled = enabled
	if desiredTotal then
		targetTotalRacers = math.clamp(desiredTotal, 2, GameConfig.MaxActiveRacers)
	end
	if not botFillEnabled and not soakModeActive then
		BotRunnerService.parkOrClearBots(true)
	end
end

function BotRunnerService.startSoakTest(opts: { targetTotal: number?, fastIntermission: boolean?, printEveryShift: boolean? }?)
	soakModeActive = true
	botFillEnabled = true
	targetTotalRacers = if opts and opts.targetTotal then math.clamp(opts.targetTotal, 2, 8) else 8
	fastIntermissionEnabled = if opts and opts.fastIntermission ~= nil then opts.fastIntermission else true
	printEveryShift = if opts and opts.printEveryShift ~= nil then opts.printEveryShift else true
	print(
		string.format(
			"[QuickSync SoakTest] STARTED — Target Racers: %d (FastIntermission=%s). Cycling Mon->Fri shifts autonomously...",
			targetTotalRacers,
			tostring(fastIntermissionEnabled)
		)
	)
end

function BotRunnerService.stopSoakTest()
	soakModeActive = false
	botFillEnabled = false
	fastIntermissionEnabled = false
	BotRunnerService.parkOrClearBots(true)
	print("[QuickSync SoakTest] STOPPED and cleared bot rigs.")
end

function BotRunnerService.parkOrClearBots(destroyRigs: boolean)
	if destroyRigs then
		for uid, ag in pairs(agentsByUserId) do
			if ag.rig.model.Parent then
				ag.rig.model:Destroy()
			end
			agentsByUserId[uid] = nil
		end
		return
	end
	local sp = OfficeLayoutConfig.Lobby.spawnPoint
	for _, ag in pairs(agentsByUserId) do
		local col = (ag.def.slot - 1) % 4
		local row = math.floor((ag.def.slot - 1) / 4)
		local pos = Vector3.new(sp.x + (col - 1.5) * 3.6, 3.0, sp.z - 4.0 - row * 3.6)
		applyBotRigPose(ag.rig, CFrame.new(pos), "stand", ag.walkPhase, false)
	end
end

function BotRunnerService.prepareShiftBotSeeds(humanCount: number, level: LevelsConfig.LevelDef): { ObjectiveService.BotSeedSpec }
	currentLevelRef = level
	local needed = BotRunnerService.getDesiredBotCount(humanCount)
	local seeds: { ObjectiveService.BotSeedSpec } = {}
	if needed <= 0 then
		BotRunnerService.parkOrClearBots(true)
		return seeds
	end

	for i = 1, needed do
		local def = BOT_ROSTER[i]
		local ag = getOrCreateAgent(def)
		ag.nav = {}
		ag.navIdx = 1
		ag.repathTimer = 0
		ag.detourPickupId = nil
		ag.detourPropId = nil
		table.insert(seeds, {
			userId = def.userId,
			displayName = def.displayName,
			archetype = def.archetype,
			character = ag.rig.model,
		})
	end

	-- Remove excess bot rigs if human players joined and took seats
	for i = needed + 1, #BOT_ROSTER do
		local extraId = BOT_ROSTER[i].userId
		local extra = agentsByUserId[extraId]
		if extra then
			extra.rig.model:Destroy()
			agentsByUserId[extraId] = nil
		end
	end

	return seeds
end

function BotRunnerService.placeBotOnPodium(userId: number, pedX: number, pedY: number, pedZ: number)
	local ag = agentsByUserId[userId]
	if not ag then
		return
	end
	local pos = Vector3.new(pedX, pedY + 3.0, pedZ)
	local cf = CFrame.lookAt(pos, pos + Vector3.new(0, 0, 1))
	applyBotRigPose(ag.rig, cf, "victory", ag.walkPhase, false)
end

-- =========================================================================
-- AUTONOMOUS BOT AI DECISION & A* LOCOMOTION LOOP
-- =========================================================================

local function evaluateStealthCrouch(
	racer: ObjectiveService.RacerEntry,
	archetype: BotArchetype,
	threats: { AIService.BearThreatSnapshot },
	blindsDown: boolean,
	solids: { VisionMath.SolidBox }
): boolean
	if archetype == "Panicker" then
		-- Panickers only crouch when a Boss/HR Bear is right on top of them (< 10.5 studs)
		for _, b in ipairs(threats) do
			if b.role == "boss" or b.role == "hr" then
				if math.hypot(racer.x - b.x, racer.z - b.z) < 10.5 then
					return true
				end
			end
		end
		return false
	end

	local cautionDist = if archetype == "Ghost" then 23.5 elseif archetype == "Speedrunner" then 16.5 else 18.0
	for _, b in ipairs(threats) do
		local dx = racer.x - b.x
		local dz = racer.z - b.z
		local dist = math.hypot(dx, dz)
		if dist <= math.min(cautionDist, b.viewRange + 2.0) then
			local bearing = math.atan2(dx, dz)
			local angDiff = math.abs(VisionMath.wrapAngle(bearing - b.angle))
			if angDiff <= b.halfFovRad + 0.38 or b.state == "chase" then
				-- Check if standing upright would expose us whereas crouching behind 3.4-stud cover hides us!
				local uprightLos = VisionMath.castVisionRay(b.x, b.z, bearing, dist + 0.4, false, blindsDown, solids)
				if uprightLos + 0.5 >= dist then
					return true
				end
			end
		end
	end
	return false
end

local function stepBotDecision(
	ag: BotAgent,
	racer: ObjectiveService.RacerEntry,
	level: LevelsConfig.LevelDef,
	solids: { VisionMath.SolidBox },
	threats: { AIService.BearThreatSnapshot },
	worldView: any
)
	local arch = ag.def.archetype
	local blindsDown = worldView.blindsLeft > 0

	-- 1. Stealth Crouch Decision
	local wantCrouch = evaluateStealthCrouch(racer, arch, threats, blindsDown, solids)
	ObjectiveService.setCrouchByUserId(racer.userId, wantCrouch)

	-- 2. Complete Assigned Personal Objective when in range!
	if not racer.objectiveDone then
		local st = racer.assignedStation
		if math.hypot(racer.x - st.x, racer.z - st.z) <= st.radius + 0.5 then
			SabotageService.tryInteractByRacer(racer, "objective", st.id)
		end
	end

	-- 3. If holding a throwable, look for a rival target to snipe!
	if racer.heldItemId ~= nil and ag.throwCd <= 0 then
		local pSpec = PropsConfig.PickupById[racer.heldItemId]
		if pSpec then
			local bestVictim: ObjectiveService.RacerEntry? = nil
			local bestDist = pSpec.throwDist + 1.5
			for _, other in pairs(ObjectiveService.getRacers()) do
				if
					other.userId ~= racer.userId
					and not other.escaped
					and other.seatedIntroLeft <= 0
					and other.detentionLeft <= 0
					and other.pvpImmunityLeft <= 0
				then
					local d = math.hypot(other.x - racer.x, other.z - racer.z)
					if d >= 2.5 and d <= bestDist then
						bestDist = d
						bestVictim = other
					end
				end
			end
			if bestVictim then
				-- Lead moving rivals slightly along their heading
				local lead = if bestVictim.isMoving then 2.2 else 0.0
				local tx = bestVictim.x + math.sin(bestVictim.angle) * lead
				local tz = bestVictim.z + math.cos(bestVictim.angle) * lead
				local dx = tx - racer.x
				local dz = tz - racer.z
				local len = math.hypot(dx, dz)
				if len > 0.1 then
					SabotageService.tryThrowByRacer(racer, dx / len, dz / len)
					ag.throwCd = 1.5
					return
				end
			end
		end
	end

	-- 4. Opportunistic Pickups & Fixed Prop Sabotage / Lures
	ag.detourPickupId = nil
	ag.detourPropId = nil

	if arch == "Saboteur" or arch == "Ghost" then
		-- Pick up nearby available throwable
		if racer.heldItemId == nil then
			local maxDetour = if arch == "Saboteur" then 21.0 else 9.0
			local bestNode: PropsConfig.PickupNodeSpec? = nil
			local bestD = maxDetour
			for _, node in ipairs(PropsConfig.PickupNodes) do
				if worldView.pickupAvailable[node.id] == true then
					local d = math.hypot(racer.x - node.x, racer.z - node.z)
					if d <= node.interactRadius then
						SabotageService.tryInteractByRacer(racer, "pickup", node.id)
						return
					elseif d < bestD then
						bestD = d
						bestNode = node
					end
				end
			end
			if bestNode then
				ag.detourPickupId = bestNode.id
			end
		end

		-- Interact with nearby off-cooldown fixed props
		if ag.propCd <= 0 then
			for _, prop in ipairs(PropsConfig.FixedProps) do
				local cd = worldView.propCooldowns[prop.id] or 0
				if cd <= 0 then
					local d = math.hypot(racer.x - prop.x, racer.z - prop.z)
					local shouldUse = false
					if prop.kind == "blinds" then
						if arch == "Ghost" and not blindsDown then
							shouldUse = true
						elseif arch == "Saboteur" and blindsDown and worldView.blindsLockedLeft <= 0 then
							-- Saboteur yanks Boss Blinds BACK OPEN to blindside rivals!
							shouldUse = true
						end
					elseif prop.kind == "toilet" or prop.kind == "power" then
						shouldUse = (arch == "Saboteur") and not worldView.permanentBlackout
					else
						-- Copier, Microwave, Desk Phones
						shouldUse = true
					end

					if shouldUse then
						if d <= prop.interactRadius then
							SabotageService.tryInteractByRacer(racer, "fixed", prop.id)
							ag.propCd = 4.0
							return
						elseif arch == "Saboteur" and d < 14.0 and not ag.detourPickupId then
							ag.detourPropId = prop.id
						end
					end
				end
			end
		end
	end

	-- 5. Choose Primary Navigation Goal (Detour -> Assigned Station -> South Glass Exit)
	local ez = OfficeLayoutConfig.ExitZone
	local gx, gz: number, number
	if ag.detourPickupId and PropsConfig.PickupById[ag.detourPickupId] then
		local p = PropsConfig.PickupById[ag.detourPickupId]
		gx, gz = p.x, p.z
	elseif ag.detourPropId and PropsConfig.FixedById[ag.detourPropId] then
		local fp = PropsConfig.FixedById[ag.detourPropId]
		gx, gz = fp.x, fp.z
	elseif not racer.objectiveDone then
		gx, gz = racer.assignedStation.x, racer.assignedStation.z
	else
		gx, gz = ez.x, ez.z
	end

	local goalMoved = math.hypot(gx - ag.goalX, gz - ag.goalZ) > 2.5
	if goalMoved or #ag.nav == 0 or ag.navIdx > #ag.nav or ag.repathTimer <= 0 then
		ag.goalX = gx
		ag.goalZ = gz
		ag.repathTimer = 1.1 + math.random() * 0.4
		local navKey = `lvl_{level.id}`
		local path, _ = NavGrid.findPath(navKey, solids, racer.x, racer.z, gx, gz, GameConfig.PlayerRadius)
		ag.nav = path
		ag.navIdx = if #path >= 2 then 2 else 1
	end
end

function BotRunnerService.step(dt: number, phase: string)
	if next(agentsByUserId) == nil then
		return
	end
	local t0 = os.clock()
	local level = currentLevelRef
	if not level then
		return
	end

	if phase ~= "SeatedIntro" and phase ~= "Racing" and phase ~= "SoloTrial" then
		return
	end

	local solids = MapSolids.getSolids(level.carts)
	local threats = AIService.getActiveBearThreats()
	local worldView = SabotageService.getBotWorldState()
	local ez = OfficeLayoutConfig.ExitZone

	for userId, ag in pairs(agentsByUserId) do
		local racer = ObjectiveService.getRacerByUserId(userId)
		if not racer then
			continue
		end
		if racer.escaped then
			applyBotRigPose(ag.rig, ag.rig.hrp.CFrame, "stand", ag.walkPhase, false)
			continue
		end

		if ag.throwCd > 0 then
			ag.throwCd = math.max(0, ag.throwCd - dt)
		end
		if ag.propCd > 0 then
			ag.propCd = math.max(0, ag.propCd - dt)
		end
		if ag.repathTimer > 0 then
			ag.repathTimer -= dt
		end

		-- Social Hold mashing ("Nod Politely!" at ~3.8 Hz)
		if racer.socialHoldLeft > 0 then
			ag.mashTimer += dt
			if ag.mashTimer >= 0.26 then
				ag.mashTimer = 0
				AIService.handleSocialMashByUserId(userId)
			end
		end

		-- Visual pose while immobilized
		if racer.seatedIntroLeft > 0 or racer.detentionPhase == "deskLecture" then
			ag.walkPhase += dt * 7.5
			local cf = CFrame.new(racer.x, 3.0, racer.z) * CFrame.Angles(0, racer.seatYaw, 0)
			applyBotRigPose(ag.rig, cf, "typing", ag.walkPhase, false)
			continue
		elseif racer.stunLeft > 0 then
			ag.walkPhase += dt * 7.5
			local cf = CFrame.new(racer.x, 3.0, racer.z) * CFrame.Angles(0, racer.angle, 0)
			applyBotRigPose(ag.rig, cf, "stumble", ag.walkPhase, false)
			continue
		elseif racer.detentionLeft > 0 or racer.socialHoldLeft > 0 then
			local cf = CFrame.new(racer.x, 3.0, racer.z) * CFrame.Angles(0, racer.angle, 0)
			applyBotRigPose(ag.rig, cf, "stand", ag.walkPhase, false)
			continue
		end

		-- 6Hz AI Think Tick
		ag.thinkTimer -= dt
		if ag.thinkTimer <= 0 then
			ag.thinkTimer = 0.16 + (ag.def.slot % 3) * 0.02
			stepBotDecision(ag, racer, level, solids, threats, worldView)
		end

		-- Smooth 60Hz A* Waypoint Locomotion (strictly <= target speed so 10Hz Anti-TP passes 100%!)
		local moveSpeed = ObjectiveService.getTargetMoveSpeed(racer)
		local curX, curZ = ag.rig.hrp.Position.X, ag.rig.hrp.Position.Z
		local moved = false
		local yaw = racer.angle

		if moveSpeed > 0 and #ag.nav > 0 and ag.navIdx <= #ag.nav then
			local remStep = moveSpeed * dt
			while remStep > 0.001 and ag.navIdx <= #ag.nav do
				local wp = ag.nav[ag.navIdx]
				local dx = wp.x - curX
				local dz = wp.z - curZ
				local d = math.hypot(dx, dz)
				if d <= 0.65 then
					ag.navIdx += 1
				elseif d <= remStep then
					curX, curZ = wp.x, wp.z
					remStep -= d
					ag.navIdx += 1
					moved = true
					yaw = math.atan2(dx, dz)
				else
					curX += (dx / d) * remStep
					curZ += (dz / d) * remStep
					remStep = 0
					moved = true
					yaw = math.atan2(dx, dz)
				end
			end

			if
				VisionMath.isBlocked(
					curX,
					curZ,
					GameConfig.PlayerRadius * 0.85,
					solids,
					GameConfig.FloorWidth,
					GameConfig.FloorHeight,
					ez
				)
			then
				curX, curZ = VisionMath.nearestFreePoint(
					solids,
					curX,
					curZ,
					GameConfig.PlayerRadius,
					GameConfig.FloorWidth,
					GameConfig.FloorHeight,
					ez
				)
				ag.repathTimer = 0
			end
		end

		if moved then
			ag.walkPhase += dt * (if racer.isCrouched then 7.2 else 11.5)
		end
		local lookDir = Vector3.new(math.sin(yaw), 0, math.cos(yaw))
		local pos = Vector3.new(curX, 3.0, curZ)
		local nextCf = CFrame.lookAt(pos, pos + lookDir)
		applyBotRigPose(ag.rig, nextCf, if racer.isCrouched then "crouch" else "stand", ag.walkPhase, moved)
	end

	stepDtSamples += 1
	stepDtSum += (os.clock() - t0) * 1000.0
end

-- =========================================================================
-- AUTOMATED BALANCE & STRESS SOAK TELEMETRY REPORTER
-- =========================================================================

function BotRunnerService.recordShiftSummary(
	level: LevelsConfig.LevelDef,
	mutatorId: string,
	racers: { [number]: ObjectiveService.RacerEntry }
)
	local sabSnap = SabotageService.getAndResetShiftSoakStats()
	local bucket = soakByDay[level.id]
	if not bucket then
		return
	end

	local count = 0
	local escaped = 0
	local detentions = 0
	local strikes = 0
	local bestThisShift: number? = nil

	for _, r in pairs(racers) do
		count += 1
		detentions += r.detentionsCount
		strikes += r.totalAntiCheatStrikes
		if r.escaped and r.escapeTimeSec then
			escaped += 1
			table.insert(bucket.escapeTimes, r.escapeTimeSec)
			if not bestThisShift or r.escapeTimeSec < bestThisShift then
				bestThisShift = r.escapeTimeSec
			end
			if not bucket.fastestSec or r.escapeTimeSec < bucket.fastestSec then
				bucket.fastestSec = r.escapeTimeSec
			end
		end
	end

	if count == 0 then
		return
	end

	totalShiftsSoaked += 1
	bucket.shifts += 1
	bucket.racers += count
	bucket.escaped += escaped
	bucket.detentions += detentions
	bucket.throws += sabSnap.projectileThrows
	bucket.hits += sabSnap.projectileHits
	bucket.vestibuleSaves += sabSnap.vestibuleSaves
	bucket.puddleSlips += sabSnap.puddleSlips
	bucket.antiCheatStrikes += strikes

	if (soakModeActive or botFillEnabled) and printEveryShift then
		local avgBotMs = if stepDtSamples > 0 then (stepDtSum / stepDtSamples) else 0
		local escPct = math.round((escaped / count) * 100)
		local bestStr = if bestThisShift then string.format("%.1fs", bestThisShift) else "DNF"
		print(
			string.format(
				"[QuickSync Soak #%d] %s (%s) | Escaped: %d/%d (%d%%) | Best: %s (Gold %ds) | Detentions: %d | Throws/Hits: %d/%d | VestibuleSaves: %d | AntiTP Strikes: %d | BotStep: %.3fms",
				totalShiftsSoaked,
				string.upper(level.id),
				mutatorId,
				escaped,
				count,
				escPct,
				bestStr,
				level.goldSec,
				detentions,
				sabSnap.projectileThrows,
				sabSnap.projectileHits,
				sabSnap.vestibuleSaves,
				strikes,
				avgBotMs
			)
		)
		if totalShiftsSoaked % 5 == 0 then
			BotRunnerService.printSoakReport()
		end
	end
end

function BotRunnerService.printSoakReport()
	local avgBotMs = if stepDtSamples > 0 then (stepDtSum / stepDtSamples) else 0
	local lines = {
		"==========================================================================================",
		string.format(" QUICK SYNC? — 8-BOT SOAK & BALANCE REPORT (%d Shifts | Avg Bot CPU: %.3f ms/frame)", totalShiftsSoaked, avgBotMs),
		"------------------------------------------------------------------------------------------",
		" DAY  | SHIFTS | ESCAPE % | FASTEST | MEDIAN  | GOLD PAR | DETENTIONS | HITS | ANTITP_ERR ",
		"------------------------------------------------------------------------------------------",
	}

	for _, lvl in ipairs(LevelsConfig.List) do
		local b = soakByDay[lvl.id]
		local pct = if b.racers > 0 then math.round((b.escaped / b.racers) * 100) else 0
		local fastStr = if b.fastestSec then string.format("%5.1fs", b.fastestSec) else "  --  "
		local medStr = "  --  "
		if #b.escapeTimes > 0 then
			table.sort(b.escapeTimes)
			local mid = b.escapeTimes[math.ceil(#b.escapeTimes * 0.5)]
			medStr = string.format("%5.1fs", mid)
		end
		table.insert(
			lines,
			string.format(
				" %-4s | %6d | %7d%% | %7s | %7s | %6ds  | %10d | %4d | %10d ",
				string.upper(lvl.id),
				b.shifts,
				pct,
				fastStr,
				medStr,
				b.goldSec,
				b.detentions,
				b.hits,
				b.antiCheatStrikes
			)
		)
	end
	table.insert(lines, "==========================================================================================")
	print("\n" .. table.concat(lines, "\n"))
end

return table.freeze(BotRunnerService)
