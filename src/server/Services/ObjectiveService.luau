--!strict
--[[
	ObjectiveService.luau
	Manages active racer entries, randomized 8-seat assignment, distance-normalized
	personal objective stations (<= ±4% path spread via NavGrid), centralized mobility/anchoring
	state resolution, Leader Bounty ("CLOCKING OUT!") Highlight, Exit crossing, and 10Hz Anti-TP audit.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared.Config.GameConfig)
local LevelsConfig = require(Shared.Config.LevelsConfig)
local Localization = require(Shared.Core.Localization)
local MapSolids = require(Shared.Core.MapSolids)
local OfficeLayoutConfig = require(Shared.Config.OfficeLayoutConfig)
local PropsConfig = require(Shared.Config.PropsConfig)
local Remotes = require(Shared.Core.Remotes)
local VisionMath = require(Shared.Core.VisionMath)

local AvatarDressService = require(script.Parent.AvatarDressService)
local DataService = require(script.Parent.DataService)
local NavGrid = require(script.Parent.NavGrid)

export type BotSeedSpec = {
	userId: number,
	displayName: string,
	archetype: string,
	character: Model,
}

export type RacerEntry = {
	player: Player?,
	isBot: boolean,
	botArchetype: string?,
	botCharacter: Model?,
	userId: number,
	displayName: string,
	seatId: number,
	seatX: number,
	seatZ: number,
	seatYaw: number,
	assignedStation: LevelsConfig.ObjectiveStation,
	objectiveDone: boolean,
	heldItemId: string?, -- PickupNode id currently carried

	isCrouched: boolean,
	isAFK: boolean,
	idleSec: number,
	escaped: boolean,
	escapeTimeSec: number?,
	escapeRank: number?,

	-- Unified Timers (resolved cleanly by recomputeMobility)
	seatedIntroLeft: number,
	detentionLeft: number,
	detentionPhase: "none" | "catchBeat" | "deskLecture",
	detentionByHr: boolean,
	socialHoldLeft: number,
	socialHoldNpcId: string?,
	socialMashSaved: number,
	lastMashTick: number,
	stunLeft: number,
	stickySlowLeft: number,
	inWaterPuddle: boolean,
	puddleSlipCooldown: number,
	pvpImmunityLeft: number,
	stealthShieldLeft: number,

	-- Match Stats for Superlatives & Economy
	timesSpotted: number,
	detentionsCount: number,
	creditedSabotages: number,
	lastSabotageVictimId: number?,

	-- Anti-Teleport & Position Tracking
	x: number,
	z: number,
	angle: number,
	isMoving: boolean,
	lastAuditX: number,
	lastAuditZ: number,
	teleportGraceTicks: number,
	antiCheatStrikes: number,
	totalAntiCheatStrikes: number,
}

local ObjectiveService = {}

local activeRacers: { [number]: RacerEntry } = {}
local currentLevel: LevelsConfig.LevelDef? = nil
local escapeOrderCount = 0
local leaderUserId: number? = nil
local onRacerEscapedCallback: ((RacerEntry, number) -> ())? = nil

function ObjectiveService.getRacerCharacter(racer: RacerEntry): Model?
	if racer.isBot then
		return racer.botCharacter
	end
	return if racer.player then racer.player.Character else nil
end

function ObjectiveService.getTargetMoveSpeed(racer: RacerEntry): number
	if racer.escaped then
		return GameConfig.WalkSpeed
	end
	if
		racer.seatedIntroLeft > 0
		or racer.detentionLeft > 0
		or racer.socialHoldLeft > 0
		or racer.stunLeft > 0
	then
		return 0
	end
	if racer.isCrouched then
		return GameConfig.CrouchSpeed
	elseif racer.inWaterPuddle then
		return GameConfig.PuddleSlowSpeed
	elseif racer.stickySlowLeft > 0 then
		return GameConfig.StickySlowSpeed
	end
	return GameConfig.WalkSpeed
end

function ObjectiveService.setOnRacerEscaped(cb: (RacerEntry, number) -> ())
	onRacerEscapedCallback = cb
end

function ObjectiveService.getRacers(): { [number]: RacerEntry }
	return activeRacers
end

function ObjectiveService.getRacer(player: Player): RacerEntry?
	return activeRacers[player.UserId]
end

function ObjectiveService.getRacerByUserId(userId: number): RacerEntry?
	return activeRacers[userId]
end

function ObjectiveService.clearRacers()
	for _, r in pairs(activeRacers) do
		local char = ObjectiveService.getRacerCharacter(r)
		if char then
			AvatarDressService.setHeldThrowableVisual(char, nil, nil)
			local hl = char:FindFirstChild("QS_LeaderBounty")
			if hl then
				hl:Destroy()
			end
		end
	end
	table.clear(activeRacers)
	currentLevel = nil
	escapeOrderCount = 0
	leaderUserId = nil
end

--[[
	Authoritative server teleport that updates anti-cheat anchor coordinates
	so legitimate Round Start / Cubicle Detention teleports never trigger rubber-banding.
]]
function ObjectiveService.teleportRacer(racer: RacerEntry, worldX: number, worldY: number, worldZ: number, yawRad: number)
	racer.x = worldX
	racer.z = worldZ
	racer.angle = yawRad
	racer.lastAuditX = worldX
	racer.lastAuditZ = worldZ
	racer.teleportGraceTicks = 4

	local character = ObjectiveService.getRacerCharacter(racer)
	if character then
		local lookDir = Vector3.new(math.sin(yawRad), 0, math.cos(yawRad))
		local pos = Vector3.new(worldX, worldY, worldZ)
		character:PivotTo(CFrame.lookAt(pos, pos + lookDir))
	end
end

--[[
	Single source of truth for HRP.Anchored, WalkSpeed, and crouch HipHeight.
	Prevents timer overlap bugs (e.g. stun ending while player is still in Detention).
]]
function ObjectiveService.recomputeMobility(racer: RacerEntry)
	if racer.isBot then
		return
	end
	local character = ObjectiveService.getRacerCharacter(racer)
	if not character then
		return
	end
	local hrp = character:FindFirstChild("HumanoidRootPart")
	local hum = character:FindFirstChildOfClass("Humanoid")
	if not (hrp and hrp:IsA("BasePart") and hum) then
		return
	end

	if racer.escaped then
		hrp.Anchored = false
		hum.WalkSpeed = GameConfig.WalkSpeed
		hum.HipHeight = 2.0
		return
	end

	local speed = ObjectiveService.getTargetMoveSpeed(racer)
	if speed <= 0 then
		hrp.Anchored = true
		hum.WalkSpeed = 0
		return
	end

	hrp.Anchored = false
	hum.WalkSpeed = speed
	hum.HipHeight = if racer.isCrouched then math.max(0.65, 2.0 + GameConfig.CrouchHipHeightOffset) else 2.0
end

--[[
	Computes distance-normalized station assignments across all 8 seats using NavGrid
	so every seat's shortest legal route (Seat -> Station -> Exit) is within <= ±4%!
]]
local function computeBalancedStationMap(level: LevelsConfig.LevelDef): { [number]: LevelsConfig.ObjectiveStation }
	local solids = MapSolids.getSolids(level.carts)
	local navKey = `lvl_{level.id}`
	local ez = OfficeLayoutConfig.ExitZone

	local stationToExit: { [string]: number } = {}
	for _, st in ipairs(level.stations) do
		local _, distExit = NavGrid.findPath(navKey, solids, st.x, st.z, ez.x, ez.z, GameConfig.PlayerRadius)
		stationToExit[st.id] = distExit
	end

	local seatOptions: { [number]: { { dist: number, station: LevelsConfig.ObjectiveStation } } } = {}
	for _, seat in ipairs(OfficeLayoutConfig.PlayerSeats) do
		local opts = {}
		for _, st in ipairs(level.stations) do
			local _, distToSt = NavGrid.findPath(navKey, solids, seat.x, seat.z, st.x, st.z, GameConfig.PlayerRadius)
			table.insert(opts, {
				dist = distToSt + stationToExit[st.id],
				station = st,
			})
		end
		seatOptions[seat.seatId] = opts
	end

	-- Sweep candidate target distances (90..230 studs) to minimize max percentage spread across all 8 seats
	local bestSpread = math.huge
	local bestTarget = 140.0
	for cand = 90, 230, 2 do
		local minD = math.huge
		local maxD = -math.huge
		for _, seat in ipairs(OfficeLayoutConfig.PlayerSeats) do
			local opts = seatOptions[seat.seatId]
			local bestOpt = opts[1]
			local bestDiff = math.abs(bestOpt.dist - cand)
			for i = 2, #opts do
				local diff = math.abs(opts[i].dist - cand)
				if diff < bestDiff then
					bestDiff = diff
					bestOpt = opts[i]
				end
			end
			minD = math.min(minD, bestOpt.dist)
			maxD = math.max(maxD, bestOpt.dist)
		end
		local mid = (minD + maxD) * 0.5
		local spread = if mid > 0 then ((maxD - minD) * 0.5) / mid else math.huge
		if spread < bestSpread then
			bestSpread = spread
			bestTarget = cand
		end
	end

	local out: { [number]: LevelsConfig.ObjectiveStation } = {}
	for _, seat in ipairs(OfficeLayoutConfig.PlayerSeats) do
		local opts = seatOptions[seat.seatId]
		local chosen = opts[1]
		local bestDiff = math.abs(chosen.dist - bestTarget)
		for i = 2, #opts do
			local diff = math.abs(opts[i].dist - bestTarget)
			if diff < bestDiff then
				bestDiff = diff
				chosen = opts[i]
			end
		end
		out[seat.seatId] = chosen.station
	end
	return out
end

local function makeRacerEntry(
	player: Player?,
	botSpec: BotSeedSpec?,
	seat: any,
	station: LevelsConfig.ObjectiveStation
): RacerEntry
	local userId = if player then player.UserId else (botSpec :: BotSeedSpec).userId
	local displayName = if player then player.DisplayName else (botSpec :: BotSeedSpec).displayName
	return {
		player = player,
		isBot = (botSpec ~= nil),
		botArchetype = if botSpec then botSpec.archetype else nil,
		botCharacter = if botSpec then botSpec.character else nil,
		userId = userId,
		displayName = displayName,
		seatId = seat.seatId,
		seatX = seat.x,
		seatZ = seat.z,
		seatYaw = seat.yaw,
		assignedStation = station,
		objectiveDone = false,
		heldItemId = nil,

		isCrouched = false,
		isAFK = false,
		idleSec = 0,
		escaped = false,
		escapeTimeSec = nil,
		escapeRank = nil,

		seatedIntroLeft = GameConfig.SeatedIntroSec,
		detentionLeft = 0,
		detentionPhase = "none",
		detentionByHr = false,
		socialHoldLeft = 0,
		socialHoldNpcId = nil,
		socialMashSaved = 0,
		lastMashTick = 0,
		stunLeft = 0,
		stickySlowLeft = 0,
		inWaterPuddle = false,
		puddleSlipCooldown = 0,
		pvpImmunityLeft = GameConfig.SeatedIntroSec + GameConfig.RoundStartPvpShieldSec,
		stealthShieldLeft = 0,

		timesSpotted = 0,
		detentionsCount = 0,
		creditedSabotages = 0,
		lastSabotageVictimId = nil,

		x = seat.x,
		z = seat.z,
		angle = seat.yaw,
		isMoving = false,
		lastAuditX = seat.x,
		lastAuditZ = seat.z,
		teleportGraceTicks = 4,
		antiCheatStrikes = 0,
		totalAntiCheatStrikes = 0,
	}
end

function ObjectiveService.setupShiftRacers(
	playersToSeat: { Player },
	level: LevelsConfig.LevelDef,
	botSpecs: { BotSeedSpec }?
): { [number]: RacerEntry }
	ObjectiveService.clearRacers()
	currentLevel = level

	-- Shuffle the 8 balanced North Bullpen seats each shift
	local availableSeats = table.clone(OfficeLayoutConfig.PlayerSeats)
	for i = #availableSeats, 2, -1 do
		local j = math.random(1, i)
		availableSeats[i], availableSeats[j] = availableSeats[j], availableSeats[i]
	end

	local balancedMap = computeBalancedStationMap(level)
	local assignEvent = Remotes.Reliable("PersonalAssignment")
	local seatCursor = 0

	for _, player in ipairs(playersToSeat) do
		if seatCursor >= GameConfig.MaxActiveRacers then
			break
		end
		seatCursor += 1
		local seat = availableSeats[seatCursor]
		local station = balancedMap[seat.seatId] or level.stations[1]

		local entry = makeRacerEntry(player, nil, seat, station)
		activeRacers[player.UserId] = entry
		ObjectiveService.teleportRacer(entry, seat.x, 3.0, seat.z, seat.yaw)
		ObjectiveService.recomputeMobility(entry)

		assignEvent:FireClient(player, {
			seatId = seat.seatId,
			seatX = seat.x,
			seatZ = seat.z,
			station = station,
			objectiveDone = false,
			heldItemId = nil,
			ftueGuided = DataService.isFtueGuided(player),
		})
	end

	if botSpecs then
		for _, bSpec in ipairs(botSpecs) do
			if seatCursor >= GameConfig.MaxActiveRacers then
				break
			end
			seatCursor += 1
			local seat = availableSeats[seatCursor]
			local station = balancedMap[seat.seatId] or level.stations[1]

			local entry = makeRacerEntry(nil, bSpec, seat, station)
			activeRacers[bSpec.userId] = entry
			ObjectiveService.teleportRacer(entry, seat.x, 3.0, seat.z, seat.yaw)
		end
	end

	return activeRacers
end

function ObjectiveService.syncAssignmentToClient(racer: RacerEntry)
	local char = ObjectiveService.getRacerCharacter(racer)
	if char then
		local pNode = if racer.heldItemId then PropsConfig.PickupById[racer.heldItemId] else nil
		local skinHex = if racer.player then DataService.getEquippedThrowableSkinHex(racer.player) else nil
		AvatarDressService.setHeldThrowableVisual(char, if pNode then pNode.itemType else nil, skinHex)
	end

	if not racer.player then
		return
	end
	Remotes.Reliable("PersonalAssignment"):FireClient(racer.player, {
		seatId = racer.seatId,
		seatX = racer.seatX,
		seatZ = racer.seatZ,
		station = racer.assignedStation,
		objectiveDone = racer.objectiveDone,
		heldItemId = racer.heldItemId,
		ftueGuided = DataService.isFtueGuided(racer.player),
	})
end

function ObjectiveService.syncAllAssignments()
	for _, r in pairs(activeRacers) do
		if r.player then
			ObjectiveService.syncAssignmentToClient(r)
		end
	end
end

function ObjectiveService.tryCompleteObjective(racer: RacerEntry): boolean
	if racer.escaped or racer.objectiveDone then
		return false
	end
	if racer.seatedIntroLeft > 0 or racer.detentionLeft > 0 or racer.socialHoldLeft > 0 or racer.stunLeft > 0 then
		return false
	end

	local st = racer.assignedStation
	local dist = math.hypot(racer.x - st.x, racer.z - st.z)
	if dist > st.radius + 3.0 then
		return false
	end

	racer.objectiveDone = true
	racer.idleSec = 0
	racer.isAFK = false
	ObjectiveService.syncAssignmentToClient(racer)
	Remotes.Reliable("PlayerStatusSync"):FireAllClients(racer.userId, "ObjectiveDone", 0, st.id)
	return true
end

function ObjectiveService.getRaceCounts(): (number, number)
	local escapedCount = 0
	local totalCount = 0
	for _, r in pairs(activeRacers) do
		totalCount += 1
		if r.escaped then
			escapedCount += 1
		end
	end
	return escapedCount, totalCount
end

function ObjectiveService.setCrouchByUserId(userId: number, wantCrouch: boolean)
	local racer = activeRacers[userId]
	if not racer or racer.escaped then
		return
	end
	if racer.seatedIntroLeft > 0 or racer.detentionLeft > 0 or racer.socialHoldLeft > 0 or racer.stunLeft > 0 then
		return
	end
	if racer.isCrouched == (wantCrouch == true) then
		return
	end
	racer.isCrouched = wantCrouch == true
	racer.idleSec = 0
	if racer.isAFK then
		racer.isAFK = false
		Remotes.Reliable("PlayerStatusSync"):FireAllClients(racer.userId, "AFK", 0, false)
	end
	ObjectiveService.recomputeMobility(racer)
	Remotes.Reliable("PlayerStatusSync"):FireAllClients(racer.userId, "Crouch", 0, racer.isCrouched)
end

function ObjectiveService.setCrouch(player: Player, wantCrouch: boolean)
	local racer = activeRacers[player.UserId]
	if racer and not racer.escaped then
		ObjectiveService.setCrouchByUserId(player.UserId, wantCrouch)
		return
	end
	-- Break Room Lobby / Practice Corner real crouch speed & posture sync!
	local char = player.Character
	if not char then
		return
	end
	local crouched = (wantCrouch == true)
	char:SetAttribute("QS_LobbyCrouch", crouched)
	local hum = char:FindFirstChildOfClass("Humanoid")
	if hum then
		hum.WalkSpeed = if crouched then GameConfig.CrouchSpeed else GameConfig.WalkSpeed
		hum.HipHeight = if crouched then math.max(0.65, 2.0 + GameConfig.CrouchHipHeightOffset) else 2.0
	end
	Remotes.Reliable("PlayerStatusSync"):FireAllClients(player.UserId, "Crouch", 0, crouched)
end

local function updateLeaderBountyGlow()
	local bestCandidate: RacerEntry? = nil
	local bestExitDist = math.huge
	local ez = OfficeLayoutConfig.ExitZone

	for _, r in pairs(activeRacers) do
		if not r.escaped and r.objectiveDone and r.detentionLeft <= 0 then
			local d = math.hypot(r.x - ez.x, r.z - ez.z)
			if d < bestExitDist then
				bestExitDist = d
				bestCandidate = r
			end
		end
	end

	local nextLeaderId = if bestCandidate then bestCandidate.userId else nil
	if nextLeaderId == leaderUserId then
		return
	end

	-- Remove previous highlight
	if leaderUserId then
		local prev = activeRacers[leaderUserId]
		local prevChar = if prev then ObjectiveService.getRacerCharacter(prev) else nil
		if prevChar then
			local oldHl = prevChar:FindFirstChild("QS_LeaderBounty")
			if oldHl then
				oldHl:Destroy()
			end
		end
	end

	leaderUserId = nextLeaderId
	local candChar = if bestCandidate then ObjectiveService.getRacerCharacter(bestCandidate) else nil
	if candChar then
		local hl = Instance.new("Highlight")
		hl.Name = "QS_LeaderBounty"
		hl.FillColor = Color3.fromHex("#FFE14A")
		hl.FillTransparency = 0.72
		hl.OutlineColor = Color3.fromHex("#FF9F1A")
		hl.OutlineTransparency = 0.0
		hl.Parent = candChar
	end
end

--[[
	Steps racer timers, syncs real character XZ coordinates, enforces 10Hz Anti-Teleport audit,
	marks 15s AFK idlers (Audit Fix C1), updates Leader Bounty Glow, and validates Exit crossings.
]]
local auditAccum = 0.0
function ObjectiveService.stepRacers(dt: number, matchClockSec: number)
	local level = currentLevel
	if not level then
		return
	end

	auditAccum += dt
	local runAudit = false
	local auditDt = 0.1
	if auditAccum >= (1.0 / GameConfig.AntiCheatAuditHz) then
		runAudit = true
		auditDt = auditAccum
		auditAccum = 0.0
	end

	local solids = MapSolids.getSolids(level.carts)
	local ez = OfficeLayoutConfig.ExitZone

	for _, r in pairs(activeRacers) do
		if r.escaped then
			continue
		end

		local stateChanged = false

		if r.seatedIntroLeft > 0 then
			r.seatedIntroLeft = math.max(0, r.seatedIntroLeft - dt)
			if r.seatedIntroLeft == 0 then
				-- Scoot slightly out from chair into clear aisle
				local scootZ = if r.seatYaw == math.pi then r.seatZ - 1.2 else r.seatZ + 1.2
				ObjectiveService.teleportRacer(r, r.seatX, 3.0, scootZ, r.seatYaw)
				stateChanged = true
			end
		end

		if r.detentionLeft > 0 then
			local prevPhase = r.detentionPhase
			r.detentionLeft = math.max(0, r.detentionLeft - dt)
			local lectureThreshold = if r.detentionByHr
				then GameConfig.HrDetentionLectureSec
				else GameConfig.DetentionLectureSec

			if prevPhase == "catchBeat" and r.detentionLeft <= lectureThreshold then
				-- Teleport straight back into starting North Bullpen chair!
				r.detentionPhase = "deskLecture"
				r.isCrouched = false
				ObjectiveService.teleportRacer(r, r.seatX, 2.8, r.seatZ, r.seatYaw)
				Remotes.Reliable("PlayerStatusSync"):FireAllClients(r.userId, "DeskLecture", r.detentionLeft, r.seatId)
			end

			if r.detentionLeft == 0 then
				r.detentionPhase = "none"
				r.stealthShieldLeft = GameConfig.PostDetentionShieldSec
				r.pvpImmunityLeft = math.max(r.pvpImmunityLeft, GameConfig.PostDetentionShieldSec)
				local scootZ = if r.seatYaw == math.pi then r.seatZ - 1.2 else r.seatZ + 1.2
				ObjectiveService.teleportRacer(r, r.seatX, 3.0, scootZ, r.seatYaw)
				Remotes.Reliable("PlayerStatusSync"):FireAllClients(
					r.userId,
					"DetentionReleased",
					GameConfig.PostDetentionShieldSec,
					nil
				)
				stateChanged = true
			end
		end

		if r.socialHoldLeft > 0 then
			r.socialHoldLeft = math.max(0, r.socialHoldLeft - dt)
			if r.socialHoldLeft == 0 then
				r.socialHoldNpcId = nil
				r.socialMashSaved = 0
				Remotes.Reliable("PlayerStatusSync"):FireAllClients(r.userId, "SocialHoldEnd", 0, nil)
				stateChanged = true
			end
		end

		if r.stunLeft > 0 then
			r.stunLeft = math.max(0, r.stunLeft - dt)
			if r.stunLeft == 0 then
				Remotes.Reliable("PlayerStatusSync"):FireAllClients(r.userId, "StunEnd", 0, nil)
				stateChanged = true
			end
		end

		if r.stickySlowLeft > 0 then
			r.stickySlowLeft = math.max(0, r.stickySlowLeft - dt)
			if r.stickySlowLeft == 0 then
				stateChanged = true
			end
		end

		if r.puddleSlipCooldown > 0 then
			r.puddleSlipCooldown = math.max(0, r.puddleSlipCooldown - dt)
		end
		if r.pvpImmunityLeft > 0 then
			r.pvpImmunityLeft = math.max(0, r.pvpImmunityLeft - dt)
		end
		if r.stealthShieldLeft > 0 then
			r.stealthShieldLeft = math.max(0, r.stealthShieldLeft - dt)
		end

		if stateChanged then
			ObjectiveService.recomputeMobility(r)
		end

		-- Read character world position & audit displacement
		local character = ObjectiveService.getRacerCharacter(r)
		local hrp = if character then character:FindFirstChild("HumanoidRootPart") else nil
		if hrp and hrp:IsA("BasePart") then
			local pos = hrp.Position
			local prevX, prevZ = r.x, r.z
			local stepDist = math.hypot(pos.X - prevX, pos.Z - prevZ)
			r.isMoving = stepDist > 0.06
			if r.isMoving then
				r.angle = math.atan2(pos.X - prevX, pos.Z - prevZ)
				r.idleSec = 0
				if r.isAFK then
					r.isAFK = false
					Remotes.Reliable("PlayerStatusSync"):FireAllClients(r.userId, "AFK", 0, false)
				end
			elseif r.seatedIntroLeft <= 0 and r.detentionLeft <= 0 and r.socialHoldLeft <= 0 then
				r.idleSec += dt
				if not r.isAFK and r.idleSec >= GameConfig.AFKThresholdSec then
					r.isAFK = true
					Remotes.Reliable("PlayerStatusSync"):FireAllClients(r.userId, "AFK", 0, true)
				end
			end

			r.x = pos.X
			r.z = pos.Z

			-- 10Hz Anti-Teleport & Out-of-Bounds Audit (Audit Fix A4 — runs on both humans AND bots!)
			if runAudit and r.seatedIntroLeft <= 0 then
				if r.teleportGraceTicks > 0 then
					r.teleportGraceTicks -= 1
					r.lastAuditX = pos.X
					r.lastAuditZ = pos.Z
				else
					local auditDist = math.hypot(pos.X - r.lastAuditX, pos.Z - r.lastAuditZ)
					local maxAllowed = GameConfig.WalkSpeed * auditDt * GameConfig.AntiCheatSpeedTolerance
						+ GameConfig.AntiCheatFlatBufferStuds
					local outOfBounds = pos.X < 0.2
						or pos.X > GameConfig.FloorWidth - 0.2
						or pos.Z < -0.5
						or pos.Z > GameConfig.FloorHeight - 0.2
						or pos.Y < -2.0
						or pos.Y > 18.0

					if auditDist > maxAllowed or outOfBounds then
						r.antiCheatStrikes += 1
						r.totalAntiCheatStrikes += 1
						if r.antiCheatStrikes >= GameConfig.AntiCheatStrikesToRubberBand or outOfBounds then
							local safeX, safeZ = VisionMath.nearestFreePoint(
								solids,
								r.lastAuditX,
								r.lastAuditZ,
								GameConfig.PlayerRadius,
								GameConfig.FloorWidth,
								GameConfig.FloorHeight,
								ez
							)
							ObjectiveService.teleportRacer(r, safeX, 3.0, safeZ, r.angle)
							r.antiCheatStrikes = 0
						end
					else
						r.antiCheatStrikes = math.max(0, r.antiCheatStrikes - 1)
						r.lastAuditX = pos.X
						r.lastAuditZ = pos.Z
					end
				end
			end

			-- Check South Glass Exit Zone Crossing
			local inExit = r.x >= ez.minX and r.x <= ez.maxX and r.z >= ez.minZ and r.z <= ez.maxZ
			if inExit and r.detentionLeft <= 0 and r.seatedIntroLeft <= 0 then
				if not r.objectiveDone then
					-- Bounce gently back inside Lobby and remind player of their task
					ObjectiveService.teleportRacer(r, r.x, 3.0, ez.maxZ + 2.2, 0)
					if r.player then
						local locEn = Localization.getTable("en")
						local locZh = Localization.getTable("zh-HK")
						Remotes.Reliable("PlayerStatusSync"):FireClient(r.player, r.userId, "NeedTaskToast", 0, {
							en = Localization.format(locEn.toasts.needTask, r.assignedStation.promptEn),
							zh = Localization.format(locZh.toasts.needTask, r.assignedStation.promptZh),
						})
					end
				else
					r.escaped = true
					r.heldItemId = nil
					escapeOrderCount += 1
					r.escapeRank = escapeOrderCount
					r.escapeTimeSec = matchClockSec
					ObjectiveService.recomputeMobility(r)
					ObjectiveService.syncAssignmentToClient(r)

					-- Move escaped runner right through the glass doors into the Break Room Lobby!
					ObjectiveService.teleportRacer(
						r,
						OfficeLayoutConfig.Lobby.spawnPoint.x + ((escapeOrderCount - 1) % 4) * 3.5,
						3.0,
						OfficeLayoutConfig.Lobby.spawnPoint.z,
						math.pi
					)
					Remotes.Reliable("PlayerStatusSync"):FireAllClients(r.userId, "Escaped", matchClockSec, r.escapeRank)
					if onRacerEscapedCallback then
						onRacerEscapedCallback(r, r.escapeRank)
					end
				end
			end
		end
	end

	updateLeaderBountyGlow()
end

function ObjectiveService.removeRacerOnDisconnect(player: Player): string?
	local r = activeRacers[player.UserId]
	if not r then
		return nil
	end
	local droppedItem = r.heldItemId
	activeRacers[player.UserId] = nil
	if leaderUserId == player.UserId then
		leaderUserId = nil
	end
	return droppedItem
end

return table.freeze(ObjectiveService)
