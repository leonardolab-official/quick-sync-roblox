--!strict
--[[
	AIService.luau
	Server-authoritative 15Hz Multi-Target Bear AI, Ambient Colleague Decoy Leavers,
	Break Room Lobby Training Bear, 0.22s Ping-Fair Spotted Grace, Cubicle-Teleport
	Quick Sync Detention, Interactive Social Hold, and 10-byte `buffer` snapshot replication.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local CastConfig = require(Shared.Config.CastConfig)
local GameConfig = require(Shared.Config.GameConfig)
local LevelsConfig = require(Shared.Config.LevelsConfig)
local Localization = require(Shared.Core.Localization)
local MapSolids = require(Shared.Core.MapSolids)
local OfficeLayoutConfig = require(Shared.Config.OfficeLayoutConfig)
local Remotes = require(Shared.Core.Remotes)
local VisionMath = require(Shared.Core.VisionMath)

local NavGrid = require(script.Parent.NavGrid)
local ObjectiveService = require(script.Parent.ObjectiveService)
local SabotageService = require(script.Parent.SabotageService)

type ActorRuntime = {
	spec: CastConfig.CastSpec,
	id: string,
	numId: number,
	role: CastConfig.NpcRole,
	present: boolean,
	x: number,
	z: number,
	angle: number,
	waypoints: { CastConfig.Waypoint },
	wi: number,
	pause: number,
	state: "patrol" | "post" | "investigate" | "distract" | "search" | "chase",
	tx: number,
	tz: number,
	timer: number,
	nav: { NavGrid.PathPoint },
	navIdx: number,
	navAge: number,
	navGoalX: number,
	navGoalZ: number,
	stuckTimer: number,
	slideSign: number,
	moving: boolean,

	targetUserId: number?,
	targetStickiness: number,
	spotGraceByUser: { [number]: number },
	markTimer: number,
	catchCooldown: number,
	clipboardTimer: number,
	chatCooldown: number,
	alertCooldown: number,
	fixingPower: boolean,
	slipTalkCd: number,
	syncDecoyTimer: number,
	holdingUserIds: { number },
	lureInstigatorUserId: number?,
	lureCreditExpiresAt: number,
}

type ColleagueRuntime = {
	idx: number,
	numId: number,
	seatX: number,
	seatZ: number,
	seatYaw: number,
	x: number,
	z: number,
	angle: number,
	status: "seated" | "leaving" | "gone",
	standTimer: number,
	holdTimer: number,
	nav: { NavGrid.PathPoint },
	navIdx: number,
	moving: boolean,
	adaGreeted: boolean,
	bossDecoyed: boolean,
}

local AIService = {}

local actors: { ActorRuntime } = {}
local actorsById: { [string]: ActorRuntime } = {}
local colleagues: { ColleagueRuntime } = {}

local currentNavKey = "lvl_mon"
local currentSolids: { VisionMath.SolidBox } = OfficeLayoutConfig.getFallbackSolids(nil)
local radioLeft = 0.0
local radioX = 0.0
local radioZ = 0.0
local radioEnabled = false
local speedMul = 1.0
local leaverTimer = 4.0
local maxConcurrentLeavers = 2
local isRaceActive = false

local function emitSpeech(actorId: string, speechKey: string, dur: number)
	Remotes.Reliable("NpcSpeech"):FireAllClients(actorId, speechKey, dur)
end

local function createActorsOnce()
	if #actors > 0 then
		return
	end
	for _, spec in ipairs(CastConfig.List) do
		local wps = CastConfig.Patrols[spec.id] or {}
		local rt: ActorRuntime = {
			spec = spec,
			id = spec.id,
			numId = spec.numId,
			role = spec.role,
			present = (spec.role == "trainer"),
			x = spec.home.x,
			z = spec.home.z,
			angle = spec.home.angle,
			waypoints = wps,
			wi = 1,
			pause = 0.6,
			state = if #wps > 0 then "patrol" else "post",
			tx = spec.home.x,
			tz = spec.home.z,
			timer = 0,
			nav = {},
			navIdx = 1,
			navAge = 99,
			navGoalX = -999,
			navGoalZ = -999,
			stuckTimer = 0,
			slideSign = 1,
			moving = false,
			targetUserId = nil,
			targetStickiness = 0,
			spotGraceByUser = {},
			markTimer = 0,
			catchCooldown = 0,
			clipboardTimer = 0,
			chatCooldown = 0,
			alertCooldown = 0,
			fixingPower = false,
			slipTalkCd = 0,
			syncDecoyTimer = 0,
			holdingUserIds = {},
			lureInstigatorUserId = nil,
			lureCreditExpiresAt = 0,
		}
		table.insert(actors, rt)
		actorsById[spec.id] = rt
	end

	for idx, seat in ipairs(OfficeLayoutConfig.ColleagueSeats) do
		table.insert(colleagues, {
			idx = idx,
			numId = CastConfig.ColleagueBaseNumId + idx,
			seatX = seat.x,
			seatZ = seat.z,
			seatYaw = seat.yaw,
			x = seat.x,
			z = seat.z,
			angle = seat.yaw,
			status = "seated",
			standTimer = 0,
			holdTimer = 0,
			nav = {},
			navIdx = 1,
			moving = false,
			adaGreeted = false,
			bossDecoyed = false,
		})
	end
end

function AIService.init()
	createActorsOnce()
	SabotageService.bindAiCallbacks(AIService.broadcastSound, AIService.dispatchPowerFixer)
end

function AIService.getRadioState(): (number, number, number)
	return radioLeft, radioX, radioZ
end

function AIService.configureForShift(
	level: LevelsConfig.LevelDef,
	mutator: LevelsConfig.MutatorDef,
	activeRacerCount: number
)
	createActorsOnce()
	currentNavKey = `lvl_{level.id}`
	currentSolids = MapSolids.getSolids(level.carts)
	radioEnabled = level.radio
	radioLeft = 0
	isRaceActive = true

	-- Dynamic Lobby Scaling (2-8 Racers)
	local bossSpeedBoost = if activeRacerCount >= 3 and activeRacerCount <= 5 then 1.08 else 1.0
	speedMul = mutator.speedMultiplier * bossSpeedBoost
	maxConcurrentLeavers = if activeRacerCount >= 3 then 3 else 2
	leaverTimer = if level.index <= 2 then 3.5 else 5.5

	local castSet: { [string]: boolean } = {}
	for _, cid in ipairs(level.cast) do
		castSet[cid] = true
	end
	-- Spawn HR Manager mini-boss at 6-8 racers on Wed-Fri (or Crunch Time mutator!)
	if (activeRacerCount >= 6 and level.index >= 3) or mutator.extraBosses > 0 then
		castSet["hr"] = true
	end
	castSet["trainer"] = true -- Break Room Lobby Training Bear is always active!

	for _, a in ipairs(actors) do
		local spec = a.spec
		local routeKey = if a.id == "boss" then level.bossRoute else a.id
		local wps = CastConfig.Patrols[routeKey] or {}

		a.present = castSet[a.id] == true
		a.x = spec.home.x
		a.z = spec.home.z
		a.angle = spec.home.angle
		a.waypoints = wps
		a.wi = 1
		a.pause = 0.5 + math.random() * 0.5
		a.state = if #wps > 0 then "patrol" else "post"
		a.tx = spec.home.x
		a.tz = spec.home.z
		a.timer = 0
		a.nav = {}
		a.navIdx = 1
		a.navAge = 99
		a.stuckTimer = 0
		a.moving = false
		a.targetUserId = nil
		a.targetStickiness = 0
		table.clear(a.spotGraceByUser)
		a.markTimer = 0
		a.catchCooldown = 0
		a.clipboardTimer = 0
		a.chatCooldown = 0
		a.alertCooldown = 0
		a.fixingPower = false
		a.slipTalkCd = 0
		a.syncDecoyTimer = 0
		table.clear(a.holdingUserIds)
		a.lureInstigatorUserId = nil
		a.lureCreditExpiresAt = 0
	end

	for _, col in ipairs(colleagues) do
		col.x = col.seatX
		col.z = col.seatZ
		col.angle = col.seatYaw
		col.status = "seated"
		col.standTimer = 0
		col.holdTimer = 0
		col.nav = {}
		col.navIdx = 1
		col.moving = false
		col.adaGreeted = false
		col.bossDecoyed = false
	end
end

function AIService.setLobbyIdleMode()
	createActorsOnce()
	isRaceActive = false
	radioLeft = 0
	for _, a in ipairs(actors) do
		a.present = (a.role == "trainer")
		a.x = a.spec.home.x
		a.z = a.spec.home.z
		a.angle = a.spec.home.angle
		a.moving = false
		table.clear(a.holdingUserIds)
	end
	for _, col in ipairs(colleagues) do
		col.x = col.seatX
		col.z = col.seatZ
		col.angle = col.seatYaw
		col.status = "seated"
		col.moving = false
	end
end

function AIService.alertBossTo(x: number, z: number, speechKey: string?)
	local boss = actorsById["boss"]
	if not boss or not boss.present then
		return
	end
	if boss.state ~= "chase" then
		local sx, sz = VisionMath.nearestFreePoint(
			currentSolids,
			x,
			z,
			GameConfig.NavClearance,
			GameConfig.FloorWidth,
			GameConfig.FloorHeight,
			OfficeLayoutConfig.ExitZone
		)
		boss.state = "investigate"
		boss.tx = sx
		boss.tz = sz
		boss.timer = 9.0
		boss.navAge = 99
		boss.stuckTimer = 0
		boss.markTimer = 2.2
		if speechKey then
			emitSpeech("boss", speechKey, 1.8)
		end
	end
end

function AIService.broadcastSound(
	x: number,
	z: number,
	radius: number,
	isDistraction: boolean,
	durSec: number,
	opts: { forceBoss: boolean?, colorHex: string?, speechKey: string?, instigatorUserId: number? }?
): number
	local sx, sz = VisionMath.nearestFreePoint(
		currentSolids,
		x,
		z,
		GameConfig.NavClearance,
		GameConfig.FloorWidth,
		GameConfig.FloorHeight,
		OfficeLayoutConfig.ExitZone
	)

	local lured = 0
	local slot = 0
	for _, a in ipairs(actors) do
		if not a.present or a.role == "witness" or a.role == "trainer" or a.state == "chase" or #a.holdingUserIds > 0 then
			continue
		end
		local dist = math.hypot(a.x - x, a.z - z)
		if dist > radius then
			continue
		end
		local forceBoss = opts and opts.forceBoss == true
		if isDistraction and (a.role == "boss" or a.role == "hr") and not forceBoss and dist > radius * 0.7 then
			continue
		end

		local tx, tz = sx, sz
		if slot > 0 then
			local ringAng = math.atan2(a.x - sx, a.z - sz) + (if slot % 2 == 1 then 0.55 else -0.55)
			tx, tz = VisionMath.nearestFreePoint(
				currentSolids,
				sx + math.sin(ringAng) * 2.8,
				sz + math.cos(ringAng) * 2.8,
				GameConfig.NavClearance,
				GameConfig.FloorWidth,
				GameConfig.FloorHeight,
				OfficeLayoutConfig.ExitZone
			)
		end
		slot += 1

		a.state = if isDistraction then "distract" else "investigate"
		a.tx = tx
		a.tz = tz
		a.timer = durSec
		a.navAge = 99
		a.stuckTimer = 0
		a.fixingPower = false

		if opts and opts.instigatorUserId then
			a.lureInstigatorUserId = opts.instigatorUserId
			a.lureCreditExpiresAt = os.clock() + durSec + 3.0
		end

		if isDistraction then
			lured += 1
			emitSpeech(a.id, (opts and opts.speechKey) or "noise", 1.8)
		end
	end

	return lured
end

function AIService.dispatchPowerFixer(switchX: number, switchZ: number, blackoutDur: number)
	local fixer: ActorRuntime? = nil
	local bestD = math.huge
	for _, a in ipairs(actors) do
		if not a.present or a.role == "witness" or a.role == "trainer" or a.state == "chase" or #a.holdingUserIds > 0 then
			continue
		end
		local d = math.hypot(a.x - switchX, a.z - switchZ)
		if d < bestD then
			bestD = d
			fixer = a
		end
	end

	if fixer then
		local sx, sz = VisionMath.nearestFreePoint(
			currentSolids,
			switchX,
			switchZ,
			GameConfig.NavClearance,
			GameConfig.FloorWidth,
			GameConfig.FloorHeight,
			OfficeLayoutConfig.ExitZone
		)
		fixer.state = "distract"
		fixer.tx = sx
		fixer.tz = sz
		fixer.timer = blackoutDur + 3.0
		fixer.navAge = 99
		fixer.stuckTimer = 0
		fixer.fixingPower = true
		emitSpeech(fixer.id, "breaker", 1.8)
	end
end

export type BearThreatSnapshot = {
	id: string,
	role: CastConfig.NpcRole,
	x: number,
	z: number,
	angle: number,
	viewRange: number,
	halfFovRad: number,
	state: string,
}

function AIService.getActiveBearThreats(): { BearThreatSnapshot }
	local list: { BearThreatSnapshot } = {}
	if not isRaceActive then
		return list
	end
	local dark = SabotageService.isLightsOut()
	for _, a in ipairs(actors) do
		if a.present and a.role ~= "trainer" then
			local vr = if dark then a.spec.visionRange * GameConfig.BlackoutVisionMultiplier else a.spec.visionRange
			table.insert(list, {
				id = a.id,
				role = a.role,
				x = a.x,
				z = a.z,
				angle = a.angle,
				viewRange = vr,
				halfFovRad = a.spec.fov,
				state = a.state,
			})
		end
	end
	return list
end

function AIService.handleSocialMashByUserId(userId: number)
	local racer = ObjectiveService.getRacerByUserId(userId)
	if not racer or racer.socialHoldLeft <= 0 then
		return
	end

	local now = os.clock()
	if now - racer.lastMashTick < (1.0 / GameConfig.SocialMashMaxRateHz) then
		return
	end
	racer.lastMashTick = now

	if racer.socialMashSaved < GameConfig.SocialMashMaxSaveSec then
		local shave = math.min(GameConfig.SocialMashReductionSec, GameConfig.SocialMashMaxSaveSec - racer.socialMashSaved)
		racer.socialMashSaved += shave
		racer.socialHoldLeft = math.max(0.05, racer.socialHoldLeft - shave)
		if racer.player then
			Remotes.Reliable("PlayerStatusSync"):FireClient(
				racer.player,
				racer.userId,
				"SocialMashPulse",
				racer.socialHoldLeft,
				nil
			)
		end
	end
end

function AIService.handleSocialMash(player: Player)
	AIService.handleSocialMashByUserId(player.UserId)
end

function AIService.releaseDisconnectedPlayer(userId: number)
	for _, a in ipairs(actors) do
		if a.targetUserId == userId then
			a.targetUserId = nil
		end
		a.spotGraceByUser[userId] = nil
		for i = #a.holdingUserIds, 1, -1 do
			if a.holdingUserIds[i] == userId then
				table.remove(a.holdingUserIds, i)
			end
		end
	end
end

local function moveActorToward(actor: ActorRuntime, tx: number, tz: number, baseSpeed: number, dt: number): number
	-- Lobby Training Bear moves strictly in Break Room Z < 0 without office grid clamping
	if actor.role == "trainer" then
		local dx = tx - actor.x
		local dz = tz - actor.z
		local dist = math.hypot(dx, dz)
		if dist < 0.2 then
			actor.moving = false
			return 0
		end
		actor.angle = VisionMath.turnToward(actor.angle, math.atan2(dx, dz), dt, 6.0)
		local step = math.min(baseSpeed * dt, dist)
		actor.x += (dx / dist) * step
		actor.z += (dz / dist) * step
		actor.moving = true
		return dist - step
	end

	local ez = OfficeLayoutConfig.ExitZone
	if
		VisionMath.isBlocked(
			actor.x,
			actor.z,
			GameConfig.NpcRadius,
			currentSolids,
			GameConfig.FloorWidth,
			GameConfig.FloorHeight,
			ez
		)
	then
		local sx, sz = VisionMath.nearestFreePoint(
			currentSolids,
			actor.x,
			actor.z,
			GameConfig.NpcRadius + 0.15,
			GameConfig.FloorWidth,
			GameConfig.FloorHeight,
			ez
		)
		actor.x, actor.z = sx, sz
		actor.navAge = 99
	end

	local gx, gz = VisionMath.nearestFreePoint(
		currentSolids,
		tx,
		tz,
		GameConfig.NavClearance,
		GameConfig.FloorWidth,
		GameConfig.FloorHeight,
		ez
	)

	actor.navAge += dt
	local targetMoved = (#actor.nav == 0) or (math.hypot(actor.navGoalX - gx, actor.navGoalZ - gz) > 2.0)
	if actor.navAge > 0.6 or targetMoved or actor.stuckTimer > 0.35 then
		local path, _ = NavGrid.findPath(currentNavKey, currentSolids, actor.x, actor.z, gx, gz, GameConfig.NavClearance)
		actor.nav = path
		actor.navIdx = 1
		actor.navAge = 0
		actor.navGoalX = gx
		actor.navGoalZ = gz
	end

	while
		actor.navIdx < #actor.nav
		and math.hypot(actor.nav[actor.navIdx].x - actor.x, actor.nav[actor.navIdx].z - actor.z) < 1.1
	do
		actor.navIdx += 1
	end

	local wp = actor.nav[actor.navIdx] or { x = gx, z = gz }
	local dx = wp.x - actor.x
	local dz = wp.z - actor.z
	local dist = math.hypot(dx, dz)
	if dist < 0.22 then
		actor.moving = false
		actor.stuckTimer = 0
		return math.hypot(gx - actor.x, gz - actor.z)
	end

	actor.angle = VisionMath.turnToward(actor.angle, math.atan2(dx, dz), dt, 6.2)

	local effSpeed = baseSpeed * (if actor.role == "boss" then speedMul else 1.0)
	local puddle = SabotageService.getWaterPuddle()
	if puddle and puddle.left > 0 then
		if math.hypot(actor.x - puddle.x, actor.z - puddle.z) <= puddle.radius + 0.6 then
			effSpeed *= 0.45
			if actor.slipTalkCd <= 0 then
				actor.slipTalkCd = 4.5
				emitSpeech(actor.id, "wetFloor", 1.4)
			end
		end
	end

	local step = math.min(effSpeed * dt, dist)
	local dirX = dx / dist
	local dirZ = dz / dist
	local ox, oz = actor.x, actor.z

	local function tryMove(vx: number, vz: number, frac: number): boolean
		local m = math.hypot(vx, vz)
		if m < 1e-4 then
			return false
		end
		local nx = actor.x + (vx / m) * step * frac
		local nz = actor.z + (vz / m) * step * frac
		if
			not VisionMath.isBlocked(
				nx,
				nz,
				GameConfig.NpcRadius,
				currentSolids,
				GameConfig.FloorWidth,
				GameConfig.FloorHeight,
				ez
			)
		then
			actor.x = nx
			actor.z = nz
			return true
		end
		return false
	end

	local moved = tryMove(dirX, dirZ, 1.0)
	if not moved then
		if math.abs(dirX) >= math.abs(dirZ) then
			moved = tryMove(math.sign(dirX), 0, 0.9) or tryMove(0, math.sign(dirZ), 0.9)
		else
			moved = tryMove(0, math.sign(dirZ), 0.9) or tryMove(math.sign(dirX), 0, 0.9)
		end
	end
	if not moved then
		local px = -dirZ * actor.slideSign
		local pz = dirX * actor.slideSign
		moved = tryMove(px, pz, 0.85)
		if not moved then
			actor.slideSign *= -1
			moved = tryMove(-px, -pz, 0.85)
		end
	end

	local progress = math.hypot(actor.x - ox, actor.z - oz)
	actor.moving = progress > 0.02
	if actor.moving then
		actor.stuckTimer = if progress < step * 0.25
			then actor.stuckTimer + dt
			else math.max(0, actor.stuckTimer - dt * 2)
	else
		actor.stuckTimer += dt
	end

	return math.hypot(gx - actor.x, gz - actor.z)
end

local function canActorSeeRacer(actor: ActorRuntime, racer: ObjectiveService.RacerEntry): number?
	if racer.escaped or racer.isAFK or racer.seatedIntroLeft > 0 or racer.detentionLeft > 0 or racer.stealthShieldLeft > 0 then
		return nil
	end
	local dx = racer.x - actor.x
	local dz = racer.z - actor.z
	local dist = math.hypot(dx, dz)
	local blackoutMul = if SabotageService.isLightsOut() then GameConfig.BlackoutVisionMultiplier else 1.0
	local maxRange = actor.spec.visionRange * blackoutMul
	if dist > maxRange then
		return nil
	end
	local ang = math.atan2(dx, dz)
	if math.abs(VisionMath.wrapAngle(ang - actor.angle)) > actor.spec.fov then
		return nil
	end
	local hitDist = VisionMath.castVisionRay(
		actor.x,
		actor.z,
		ang,
		maxRange,
		racer.isCrouched,
		SabotageService.isBlindsDown(),
		currentSolids
	)
	if dist <= hitDist + 0.7 then
		return dist
	end
	return nil
end

local function checkLureSabotageCredit(actor: ActorRuntime, caughtVictim: ObjectiveService.RacerEntry)
	if not actor.lureInstigatorUserId or os.clock() > actor.lureCreditExpiresAt then
		return
	end
	local instigatorId = actor.lureInstigatorUserId
	actor.lureInstigatorUserId = nil
	if instigatorId == caughtVictim.userId then
		return
	end
	local instigator = ObjectiveService.getRacerByUserId(instigatorId)
	if instigator then
		local locEn = Localization.getTable("en")
		local locZh = Localization.getTable("zh-HK")
		local msgEn = Localization.format(locEn.sabotage.luredOnto, instigator.displayName, actor.spec.nameEn, caughtVictim.displayName)
		local msgZh = Localization.format(locZh.sabotage.luredOnto, instigator.displayName, actor.spec.nameZh, caughtVictim.displayName)
		SabotageService.creditSabotage(instigator.userId, instigator.displayName, caughtVictim.userId, caughtVictim.displayName, msgEn, msgZh)
	end
end

local function stepColleagues(dt: number)
	if not isRaceActive then
		return
	end

	local activeCount = 0
	local seatedList: { ColleagueRuntime } = {}
	for _, c in ipairs(colleagues) do
		if c.status == "leaving" then
			activeCount += 1
		elseif c.status == "seated" then
			table.insert(seatedList, c)
		end
	end

	leaverTimer -= dt
	if leaverTimer <= 0 then
		if activeCount < maxConcurrentLeavers and #seatedList > 0 then
			local pick = seatedList[math.random(1, #seatedList)]
			pick.status = "leaving"
			pick.standTimer = 0.55
			local ez = OfficeLayoutConfig.ExitZone
			local path, _ = NavGrid.findPath(currentNavKey, currentSolids, pick.x, pick.z, ez.x, ez.z, GameConfig.NavClearance)
			pick.nav = path
			pick.navIdx = 1
		end
		leaverTimer = 6.0 + math.random() * 3.5
	end

	local boss = actorsById["boss"]
	local ada = actorsById["ada"]
	local ez = OfficeLayoutConfig.ExitZone

	for _, c in ipairs(colleagues) do
		if c.status ~= "leaving" then
			continue
		end
		if c.standTimer > 0 then
			c.standTimer = math.max(0, c.standTimer - dt)
			c.moving = false
			continue
		end
		if c.holdTimer > 0 then
			c.holdTimer = math.max(0, c.holdTimer - dt)
			c.moving = false
			continue
		end

		-- Boss Decoy: Boss intercepts leaving colleague for a 3.5s "Quick sync?"
		if boss and boss.present and boss.state ~= "chase" and boss.syncDecoyTimer <= 0 and not c.bossDecoyed then
			local dx = c.x - boss.x
			local dz = c.z - boss.z
			local dist = math.hypot(dx, dz)
			if dist < 13.5 then
				local ang = math.atan2(dx, dz)
				local inCone = math.abs(VisionMath.wrapAngle(ang - boss.angle)) <= boss.spec.fov or dist < 5.5
				if inCone then
					local hit = VisionMath.castVisionRay(boss.x, boss.z, ang, dist, false, SabotageService.isBlindsDown(), currentSolids)
					if hit + 0.7 >= dist then
						c.bossDecoyed = true
						c.holdTimer = 3.5
						c.moving = false
						c.angle = math.atan2(boss.x - c.x, boss.z - c.z)
						boss.syncDecoyTimer = 3.5
						boss.moving = false
						boss.angle = ang
						emitSpeech("boss", "bossSpot", 3.2)
						continue
					end
				end
			end
		end

		-- Ada Reception Decoy: leaving colleague draws Ada's "Good night!" for 3.5s
		if ada and ada.present and ada.alertCooldown <= 0 and not c.adaGreeted then
			if math.hypot(c.x - ada.x, c.z - ada.z) < 12.5 then
				c.adaGreeted = true
				ada.alertCooldown = 3.5
				emitSpeech("ada", "adaBye", 2.0)
			end
		end

		while c.navIdx < #c.nav and math.hypot(c.nav[c.navIdx].x - c.x, c.nav[c.navIdx].z - c.z) < 1.2 do
			c.navIdx += 1
		end
		local wp = c.nav[c.navIdx]
		if not wp then
			c.status = "gone"
			continue
		end
		local dx = wp.x - c.x
		local dz = wp.z - c.z
		local dist = math.hypot(dx, dz)
		if dist < 0.8 and c.navIdx >= #c.nav then
			c.status = "gone"
			continue
		end
		local step = math.min(10.5 * dt, dist)
		if dist > 0.05 then
			c.angle = VisionMath.turnToward(c.angle, math.atan2(dx, dz), dt, 7.0)
			c.x += (dx / dist) * step
			c.z += (dz / dist) * step
			c.moving = true
		end
		if c.z < ez.maxZ and c.x > ez.minX and c.x < ez.maxX then
			c.status = "gone"
		end
	end
end

function AIService.step(dt: number, elapsedSec: number)
	createActorsOnce()
	if radioLeft > 0 then
		radioLeft = math.max(0, radioLeft - dt)
	end

	stepColleagues(dt)

	local racers = ObjectiveService.getRacers()

	-- 1. Upright Footstep Noise Detection (halved through tall/interior walls, doubled in Blackout)
	if isRaceActive then
		local baseHear = if SabotageService.isLightsOut()
			then GameConfig.FootstepHearBlackout
			else GameConfig.FootstepHearNormal

		for _, r in pairs(racers) do
			if r.escaped or r.isAFK or not r.isMoving or r.isCrouched or r.stealthShieldLeft > 0 then
				continue
			end
			for _, a in ipairs(actors) do
				if
					not a.present
					or a.role == "witness"
					or a.role == "trainer"
					or a.state == "chase"
					or a.state == "distract"
					or a.fixingPower
					or #a.holdingUserIds > 0
				then
					continue
				end
				local dx = r.x - a.x
				local dz = r.z - a.z
				local dist = math.hypot(dx, dz)
				if dist < baseHear then
					local hitDist = VisionMath.castVisionRay(a.x, a.z, math.atan2(dx, dz), dist, false, false, currentSolids)
					local effHear = if (hitDist + 0.6 < dist) then baseHear * GameConfig.WallMuffleFactor else baseHear
					if dist < effHear then
						local movedGoal = (a.state ~= "investigate") or (math.hypot(a.tx - r.x, a.tz - r.z) > 2.5)
						a.state = "investigate"
						a.timer = 3.2
						if movedGoal then
							a.tx = r.x
							a.tz = r.z
							a.navAge = 99
						end
					end
				end
			end
		end
	end

	-- 2. Step Each Bear Actor
	for _, a in ipairs(actors) do
		if not a.present then
			continue
		end

		-- Break Room Lobby Training Bear (FTUE Practice Corner — live sofa stealth feedback!)
		if a.role == "trainer" then
			if a.chatCooldown > 0 then
				a.chatCooldown = math.max(0, a.chatCooldown - dt)
			end
			if a.markTimer > 0 then
				a.markTimer = math.max(0, a.markTimer - dt)
			end

			local wp = a.waypoints[((a.wi - 1) % #a.waypoints) + 1]
			if wp then
				if a.pause > 0 then
					a.pause -= dt
					a.moving = false
					if wp.face ~= nil then
						a.angle = VisionMath.turnToward(a.angle, wp.face, dt, 3.0)
					end
				else
					local rem = moveActorToward(a, wp.x, wp.z, a.spec.speedPatrol, dt)
					if rem < 0.5 then
						a.pause = wp.pause
						a.wi = (a.wi % #a.waypoints) + 1
					end
				end
			end

			local practiceSolids = { OfficeLayoutConfig.toSolidBox(OfficeLayoutConfig.Lobby.practiceSofa) }
			local spottedInLobby = false
			local hiddenBehindSofa = false
			for _, p in ipairs(Players:GetPlayers()) do
				local char = p.Character
				local hrp = if char then char:FindFirstChild("HumanoidRootPart") else nil
				if char and hrp and hrp:IsA("BasePart") then
					local px, pz = hrp.Position.X, hrp.Position.Z
					if px >= 88.0 and px <= 120.0 and pz >= -36.0 and pz <= -10.5 then
						local isCrouched = (char:GetAttribute("QS_LobbyCrouch") == true)
						local dx = px - a.x
						local dz = pz - a.z
						local dist = math.hypot(dx, dz)
						if dist <= a.spec.visionRange then
							local ang = math.atan2(dx, dz)
							if math.abs(VisionMath.wrapAngle(ang - a.angle)) <= a.spec.fov then
								local hitDist = VisionMath.castVisionRay(
									a.x,
									a.z,
									ang,
									a.spec.visionRange,
									isCrouched,
									false,
									practiceSolids
								)
								if dist <= hitDist + 0.6 then
									spottedInLobby = true
								elseif isCrouched and pz < -20.2 and px >= 96.0 and px <= 112.0 then
									hiddenBehindSofa = true
								end
							end
						end
					end
				end
			end

			if spottedInLobby then
				a.state = "chase"
				a.markTimer = 1.2
				if a.chatCooldown <= 0 then
					a.chatCooldown = 3.8
					emitSpeech("trainer", "trainerSpot", 2.8)
				end
			else
				a.state = "patrol"
				if hiddenBehindSofa and a.chatCooldown <= 0 then
					a.chatCooldown = 5.0
					emitSpeech("trainer", "trainerHide", 3.2)
				end
			end
			continue
		end

		if not isRaceActive then
			continue
		end

		if a.markTimer > 0 then
			a.markTimer = math.max(0, a.markTimer - dt)
		end
		if a.catchCooldown > 0 then
			a.catchCooldown = math.max(0, a.catchCooldown - dt)
		end
		if a.clipboardTimer > 0 then
			a.clipboardTimer = math.max(0, a.clipboardTimer - dt)
			a.moving = false
			continue
		end
		if a.chatCooldown > 0 then
			a.chatCooldown = math.max(0, a.chatCooldown - dt)
		end
		if a.alertCooldown > 0 then
			a.alertCooldown = math.max(0, a.alertCooldown - dt)
		end
		if a.slipTalkCd > 0 then
			a.slipTalkCd = math.max(0, a.slipTalkCd - dt)
		end
		if a.targetStickiness > 0 then
			a.targetStickiness = math.max(0, a.targetStickiness - dt)
		end
		if a.syncDecoyTimer > 0 then
			a.syncDecoyTimer = math.max(0, a.syncDecoyTimer - dt)
			a.moving = false
			continue
		end

		-- Prune finished Social Holds
		if #a.holdingUserIds > 0 then
			for i = #a.holdingUserIds, 1, -1 do
				local uid = a.holdingUserIds[i]
				local hr = ObjectiveService.getRacerByUserId(uid)
				if not hr or hr.socialHoldLeft <= 0 then
					table.remove(a.holdingUserIds, i)
				end
			end
			if #a.holdingUserIds > 0 then
				a.moving = false
				local primary = ObjectiveService.getRacerByUserId(a.holdingUserIds[1])
				if primary then
					a.angle = VisionMath.turnToward(a.angle, math.atan2(primary.x - a.x, primary.z - a.z), dt, 5.0)
				end
				continue
			else
				a.chatCooldown = GameConfig.NpcChatCooldownSec
				a.state = "patrol"
				a.pause = 1.1
			end
		end

		-- Multi-Target Vision Scan with 0.22s Spotted Grace Buffer (Audit Fix B3)
		local bestCandidate: ObjectiveService.RacerEntry? = nil
		local bestScore = -math.huge
		local seenAnyThisTick: { [number]: boolean } = {}

		for _, r in pairs(racers) do
			local dist = canActorSeeRacer(a, r)
			if dist ~= nil then
				seenAnyThisTick[r.userId] = true
				local grace = (a.spotGraceByUser[r.userId] or 0) + dt
				a.spotGraceByUser[r.userId] = grace

				if grace >= GameConfig.SpottedGraceSec then
					-- Priority: Upright standing (+100) > Crouched (0) + proximity + current target hysteresis
					local score = (if not r.isCrouched then 100 else 0)
						- dist
						+ (if (a.targetUserId == r.userId and a.targetStickiness > 0) then 12 else 0)
					-- Boss Anti-Kite Immediate Swap if another upright runner sprints within 10 studs!
					if (a.role == "boss" or a.role == "hr") and not r.isCrouched and dist <= GameConfig.BossAntiKiteSwapDist then
						score += 40
					end
					if score > bestScore then
						bestScore = score
						bestCandidate = r
					end
				end
			end
		end

		for uid, prevG in pairs(a.spotGraceByUser) do
			if not seenAnyThisTick[uid] then
				local decayed = prevG - dt * 2.5
				a.spotGraceByUser[uid] = if decayed > 0 then decayed else nil
			end
		end

		-- Ada (Receptionist Witness)
		if a.role == "witness" then
			if bestCandidate and not bestCandidate.isCrouched and a.alertCooldown <= 0 then
				a.alertCooldown = GameConfig.AdaAlertCooldownSec
				a.markTimer = 2.2
				bestCandidate.timesSpotted += 1
				emitSpeech("ada", "adaAlert", 2.2)
				AIService.alertBossTo(bestCandidate.x, bestCandidate.z, "bossSpot")

				local loc = Localization.getTable("en")
				local locZh = Localization.getTable("zh-HK")
				Remotes.Reliable("SabotageFeed"):FireAllClients({
					message = Localization.format(loc.toasts.adaExposed, bestCandidate.displayName),
					messageZh = Localization.format(locZh.toasts.adaExposed, bestCandidate.displayName),
					actorUserId = 0,
					victimUserId = bestCandidate.userId,
					bucksAwarded = 0,
				})
			end
			continue
		end

		-- Chase Lock / Target Update
		if bestCandidate and a.chatCooldown <= 0 and a.catchCooldown <= 0 then
			local wasChasingTarget = (a.state == "chase" and a.targetUserId == bestCandidate.userId)
			a.state = "chase"
			a.targetUserId = bestCandidate.userId
			a.targetStickiness = GameConfig.TargetStickinessSec
			a.tx = bestCandidate.x
			a.tz = bestCandidate.z
			a.timer = 3.4
			a.markTimer = 1.6

			if not wasChasingTarget then
				bestCandidate.timesSpotted += 1
				if a.role == "boss" then
					emitSpeech(a.id, "bossSpot", 1.6)
					SabotageService.checkBlindsidedCredit(bestCandidate)
				elseif a.role == "hr" then
					emitSpeech(a.id, "hrCatch", 1.6)
				else
					emitSpeech(a.id, "otherSpot", 1.3)
				end
			end

			if radioEnabled then
				radioLeft = 6.0
				radioX = bestCandidate.x
				radioZ = bestCandidate.z
			end
		elseif a.state == "chase" and a.targetUserId then
			local tracked = ObjectiveService.getRacerByUserId(a.targetUserId)
			if not tracked or (tracked.isCrouched and not seenAnyThisTick[tracked.userId]) then
				a.timer = math.min(a.timer, 1.4)
			end
		end

		-- State Machine Movement
		if a.state == "chase" then
			a.timer -= dt
			local rem = moveActorToward(a, a.tx, a.tz, a.spec.speedChase, dt)
			if a.timer <= 0 or (bestCandidate == nil and rem < 1.5) or a.stuckTimer > 1.5 then
				a.state = "search"
				a.timer = 2.0
				a.moving = false
				a.stuckTimer = 0
				a.targetUserId = nil
				emitSpeech(a.id, "lost", 1.5)
			end
		elseif a.state == "investigate" or a.state == "distract" then
			a.timer -= dt
			local rem = moveActorToward(a, a.tx, a.tz, a.spec.speedPatrol * 1.08, dt)
			if rem < 2.2 then
				a.moving = false
				a.stuckTimer = 0
				if a.fixingPower and SabotageService.isLightsOut() then
					a.fixingPower = false
					SabotageService.clearManualBlackout()
					a.timer = math.min(a.timer, 0.8)
					emitSpeech(a.id, "lightsBack", 1.6)
				else
					a.angle += math.sin(elapsedSec * 2.5) * dt * 1.4
				end
			end
			if a.timer <= 0 or a.stuckTimer > 1.7 then
				a.state = "patrol"
				a.navAge = 99
				a.stuckTimer = 0
			end
		elseif a.state == "search" then
			a.timer -= dt
			a.moving = false
			a.angle += math.sin(a.timer * 3.2) * dt * 2.1
			if a.timer <= 0 then
				a.state = "patrol"
				a.navAge = 99
				a.stuckTimer = 0
			end
		elseif a.state == "patrol" and #a.waypoints > 0 then
			if radioLeft > 0 and a.role == "searcher" and math.hypot(a.x - radioX, a.z - radioZ) < 46.0 then
				local rx, rz = VisionMath.nearestFreePoint(
					currentSolids,
					radioX,
					radioZ,
					GameConfig.NavClearance,
					GameConfig.FloorWidth,
					GameConfig.FloorHeight,
					OfficeLayoutConfig.ExitZone
				)
				a.state = "investigate"
				a.tx = rx
				a.tz = rz
				a.timer = 5.0
				a.navAge = 99
				a.stuckTimer = 0
				continue
			end

			local wp = a.waypoints[((a.wi - 1) % #a.waypoints) + 1]
			if a.pause > 0 then
				a.pause -= dt
				a.moving = false
				if wp.face ~= nil then
					a.angle = VisionMath.turnToward(a.angle, wp.face, dt, 2.5)
				end
			else
				local rem = moveActorToward(a, wp.x, wp.z, a.spec.speedPatrol, dt)
				if rem < 1.5 or a.stuckTimer > 1.8 then
					a.pause = if a.stuckTimer > 1.8 then 0.2 else wp.pause
					a.wi = (a.wi % #a.waypoints) + 1
					a.nav = {}
					a.navAge = 99
					a.stuckTimer = 0
				end
			end
		end

		-- Contact / Detention / Social Hold Checks
		if a.catchCooldown <= 0 then
			for _, r in pairs(racers) do
				if
					r.escaped
					or r.isAFK
					or r.seatedIntroLeft > 0
					or r.detentionLeft > 0
					or r.socialHoldLeft > 0
					or r.stealthShieldLeft > 0
				then
					continue
				end

				local dist = math.hypot(a.x - r.x, a.z - r.z)
				if (a.role == "boss" or a.role == "hr") and dist <= a.spec.catchRadius then
					local los = VisionMath.castVisionRay(
						a.x,
						a.z,
						math.atan2(r.x - a.x, r.z - a.z),
						dist + 0.5,
						r.isCrouched,
						SabotageService.isBlindsDown(),
						currentSolids
					)
					if los + 0.5 >= dist then
						-- CUBICLE-TELEPORT QUICK SYNC DETENTION! (Locked Pillar #3 & Audit Fixes A4, C4)
						local isHr = (a.role == "hr")
						local lectureSec = if isHr
							then GameConfig.HrDetentionLectureSec
							else GameConfig.DetentionLectureSec
						local totalLock = GameConfig.DetentionCatchBeatSec + lectureSec

						r.detentionLeft = totalLock
						r.detentionPhase = "catchBeat"
						r.detentionByHr = isHr
						r.detentionsCount += 1
						r.angle = math.atan2(a.x - r.x, a.z - r.z)
						ObjectiveService.recomputeMobility(r)

						a.angle = math.atan2(r.x - a.x, r.z - a.z)
						a.moving = false
						a.state = "patrol"
						a.targetUserId = nil
						a.clipboardTimer = GameConfig.BossClipboardAnimSec
						a.catchCooldown = GameConfig.BossPostCatchCooldownSec

						emitSpeech(a.id, if isHr then "hrCatch" else "bossCatch", 2.0)
						task.delay(GameConfig.BossClipboardAnimSec, function()
							if a.present and isRaceActive then
								emitSpeech(a.id, "bossClipboard", 1.5)
							end
						end)

						checkLureSabotageCredit(a, r)
						Remotes.Reliable("PlayerStatusSync"):FireAllClients(
							r.userId,
							"Detained",
							totalLock,
							{ seatId = r.seatId, byHr = isHr }
						)
						break
					end
				elseif
					(a.role == "chatty" or a.role == "searcher")
					and a.chatCooldown <= 0
					and dist <= a.spec.catchRadius
					and (a.state == "chase" or seenAnyThisTick[r.userId])
				then
					-- INTERACTIVE SOCIAL HOLD + GROUP HUDDLE (catches clustered runners within 5.5 studs!)
					local holdSec = a.spec.chatSec or GameConfig.SocialHoldDefaultSec
					local huddled: { ObjectiveService.RacerEntry } = { r }
					for _, other in pairs(racers) do
						if
							other ~= r
							and not other.escaped
							and not other.isAFK
							and other.detentionLeft <= 0
							and other.socialHoldLeft <= 0
							and other.stealthShieldLeft <= 0
						then
							if math.hypot(other.x - r.x, other.z - r.z) <= GameConfig.GroupHuddleRadius then
								table.insert(huddled, other)
							end
						end
					end

					for _, victim in ipairs(huddled) do
						victim.socialHoldLeft = holdSec
						victim.socialHoldNpcId = a.id
						victim.socialMashSaved = 0
						ObjectiveService.recomputeMobility(victim)
						table.insert(a.holdingUserIds, victim.userId)
						Remotes.Reliable("PlayerStatusSync"):FireAllClients(victim.userId, "SocialHold", holdSec, a.id)
						checkLureSabotageCredit(a, victim)
					end

					emitSpeech(a.id, "otherSpot", holdSec)
					AIService.alertBossTo(r.x, r.z, "bossSpot")
					break
				end
			end
		end
	end

	-- 3. Broadcast Compact 10-Byte Binary Buffer Snapshot via UnreliableRemoteEvent
	local wireList: { Remotes.NpcWireRecord } = table.create(#actors + #colleagues)

	for _, a in ipairs(actors) do
		if not a.present then
			continue
		end
		local hasPartialSpot = false
		for _, g in pairs(a.spotGraceByUser) do
			if g > 0.04 then
				hasPartialSpot = true
				break
			end
		end

		local isAlert = (a.state == "chase") or (a.markTimer > 0) or (#a.holdingUserIds > 0)
		local isSusp = (not isAlert) and (a.state == "investigate" or a.state == "distract" or a.state == "search" or hasPartialSpot)
		local coneHidden = (a.role == "witness" and a.alertCooldown > 0)
			or (a.syncDecoyTimer > 0)
			or (a.clipboardTimer > 0)

		local stateCode = 1
		if a.clipboardTimer > 0 or a.syncDecoyTimer > 0 then
			stateCode = 7
		elseif a.id == "ada" then
			stateCode = 5 -- seated typing at Reception
		elseif a.state == "chase" then
			stateCode = 4
		elseif a.state == "search" then
			stateCode = 3
		elseif a.state == "investigate" or a.state == "distract" then
			stateCode = 2
		end

		local flags = 0
		if a.moving then
			flags += 1
		end
		if isAlert then
			flags += 2
		end
		if isSusp then
			flags += 4
		end
		if coneHidden then
			flags += 8
		end

		table.insert(wireList, {
			numId = a.numId,
			x = a.x,
			z = a.z,
			angle = a.angle,
			stateCode = stateCode,
			flags = flags,
		})
	end

	for _, c in ipairs(colleagues) do
		if c.status == "gone" then
			continue
		end
		local stateCode = if (c.status == "seated" or c.standTimer > 0) then 5 else 6
		local flags = 0
		if c.moving then
			flags += 1
		end
		flags += 8 -- Colleagues don't cast threat cones
		if c.status == "leaving" then
			flags += 16 -- Briefcase visible
		end
		table.insert(wireList, {
			numId = c.numId,
			x = c.x,
			z = c.z,
			angle = c.angle,
			stateCode = stateCode,
			flags = flags,
		})
	end

	local buf = Remotes.encodeNpcSnapshots(wireList)
	Remotes.Unreliable("NpcSnapshot"):FireAllClients(buf)
end

return table.freeze(AIService)
