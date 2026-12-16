--!strict
--[[
	SabotageService.luau
	Implements Locked Pillar #4 (Full Party Chaos) + Audit Fixes B3 & C4:
	- 9 Fixed Office Props (Copier, Microwave, 4 Desk Phones, Weaponized Boss Blinds with 2.5s lock
	  & "Blindsided!" credit, WC Overflowing Slippery Puddle, Main Power Switch 10s Blackout)
	- 8 Dynamic-Scaled Respawning Throwables (Coffee Mug, Soda Can, Stapler)
	- Server-Authoritative 0.42s Parabolic Throw Arcs + 3.8-stud Splash Impact Checks
	- Anti-Grief & Anti-Exploit Guardrails:
	  1. 4.0s Post-Hit Stun Immunity i-frames
	  2. 3.0s Round-Start & 2.5s Post-Detention Shields
	  3. 6.0-stud Exit Vestibule Grace Zone (splash VFX only, no stun if checklist done)
	  4. Max 3 Credited Sabotage Paycheck Bonuses per round & zero consecutive same-victim farming
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared.Config.GameConfig)
local InteractPriority = require(Shared.Core.InteractPriority)
local LevelsConfig = require(Shared.Config.LevelsConfig)
local Localization = require(Shared.Core.Localization)
local MapSolids = require(Shared.Core.MapSolids)
local OfficeLayoutConfig = require(Shared.Config.OfficeLayoutConfig)
local PropsConfig = require(Shared.Config.PropsConfig)
local Remotes = require(Shared.Core.Remotes)

local DataService = require(script.Parent.DataService)
local ObjectiveService = require(script.Parent.ObjectiveService)
local ShopService = require(script.Parent.ShopService)
local TelemetryService = require(script.Parent.TelemetryService)

export type ActiveProjectile = {
	pickupId: string,
	itemType: PropsConfig.ThrowableType,
	spec: PropsConfig.PickupNodeSpec,
	throwerUserId: number,
	throwerName: string,
	sx: number,
	sz: number,
	tx: number,
	tz: number,
	elapsed: number,
	duration: number,
}

export type WaterPuddleState = {
	ownerUserId: number,
	ownerName: string,
	x: number,
	z: number,
	radius: number,
	maxRadius: number,
	left: number,
}

export type CoffeeSpillState = {
	ownerUserId: number,
	ownerName: string,
	x: number,
	z: number,
	radius: number,
	left: number,
}

type NoiseBroadcaster = (
	x: number,
	z: number,
	radius: number,
	isDistraction: boolean,
	durSec: number,
	opts: { forceBoss: boolean?, colorHex: string?, speechKey: string?, instigatorUserId: number? }?
) -> number

type PowerFixerDispatcher = (switchX: number, switchZ: number, blackoutDur: number) -> ()

local SabotageService = {}

local propCooldowns: { [string]: number } = {}
local pickupAvailable: { [string]: boolean } = {}
local pickupRespawnTimers: { [string]: number } = {}
local activeProjectiles: { ActiveProjectile } = {}
local coffeeSpills: { CoffeeSpillState } = {}
local waterPuddle: WaterPuddleState? = nil

local blindsLeft = 0.0
local blindsLockedLeft = 0.0
local blindsReopenSaboteur: { userId: number, displayName: string, expiresAt: number }? = nil

local manualBlackoutLeft = 0.0
local permanentBlackout = false
local fastRespawnThrowables = false
local activeRacerCount = 2
local currentCarts: { string } = {}

local soakStats = {
	projectileThrows = 0,
	projectileHits = 0,
	vestibuleSaves = 0,
	puddleSlips = 0,
	blindsFlips = 0,
	luresUsed = 0,
}

local broadcastSoundFn: NoiseBroadcaster? = nil
local dispatchPowerFixerFn: PowerFixerDispatcher? = nil
local gameplayStatHook: ((player: Player, statKey: string, amount: number) -> ())? = nil

local function emitPlayerStat(player: Player?, statKey: string, amount: number)
	if player and gameplayStatHook then
		gameplayStatHook(player, statKey, amount)
	end
end

function SabotageService.setGameplayStatHook(cb: (player: Player, statKey: string, amount: number) -> ())
	gameplayStatHook = cb
end

function SabotageService.getAndResetShiftSoakStats()
	local snap = table.clone(soakStats)
	soakStats.projectileThrows = 0
	soakStats.projectileHits = 0
	soakStats.vestibuleSaves = 0
	soakStats.puddleSlips = 0
	soakStats.blindsFlips = 0
	soakStats.luresUsed = 0
	return snap
end

function SabotageService.getBotWorldState()
	return {
		propCooldowns = propCooldowns,
		pickupAvailable = pickupAvailable,
		blindsLeft = blindsLeft,
		blindsLockedLeft = blindsLockedLeft,
		lightsOut = SabotageService.isLightsOut(),
		permanentBlackout = permanentBlackout,
		waterPuddle = waterPuddle,
		carts = currentCarts,
	}
end

function SabotageService.bindAiCallbacks(onNoise: NoiseBroadcaster, onPowerCut: PowerFixerDispatcher)
	broadcastSoundFn = onNoise
	dispatchPowerFixerFn = onPowerCut
end

function SabotageService.isLightsOut(): boolean
	return permanentBlackout or manualBlackoutLeft > 0
end

function SabotageService.isBlindsDown(): boolean
	return blindsLeft > 0
end

function SabotageService.clearManualBlackout()
	if manualBlackoutLeft > 0 then
		manualBlackoutLeft = 0
		SabotageService.syncWorldProps()
	end
end

function SabotageService.triggerPermanentBlackout()
	if not permanentBlackout then
		permanentBlackout = true
		blindsLeft = 999
		Remotes.Unreliable("SoundRipple"):FireAllClients(73.2, 12.0, 45.0, "#FF5A4A", "blackout")
		SabotageService.syncWorldProps()
	end
end

function SabotageService.getWaterPuddle(): WaterPuddleState?
	return waterPuddle
end

--[[
	Awards comedic Sabotage Killfeed + capped Paycheck Bucks (Audit Fix C4: max 3/round, no repeat victim).
]]
function SabotageService.creditSabotage(
	actorUserId: number,
	actorName: string,
	victimUserId: number?,
	victimName: string?,
	feedMessage: string,
	feedMessageZh: string?
)
	local bucks = 0
	local actorRacer = ObjectiveService.getRacerByUserId(actorUserId)
	if actorRacer and victimUserId ~= actorUserId then
		local isRepeatSameVictim = (victimUserId ~= nil and actorRacer.lastSabotageVictimId == victimUserId)
		if actorRacer.creditedSabotages < GameConfig.MaxCreditedSabotagesPerRound and not isRepeatSameVictim then
			actorRacer.creditedSabotages += 1
			actorRacer.lastSabotageVictimId = victimUserId
			if actorRacer.player then
				bucks = DataService.awardPaycheck(actorRacer.player, GameConfig.SabotageBonusBucks, "SabotageBonus", "RivalSabotage")
				ShopService.syncToClient(actorRacer.player)
				emitPlayerStat(actorRacer.player, "credited_sabotages", 1)
			end
		end
	end

	Remotes.Reliable("SabotageFeed"):FireAllClients({
		message = feedMessage,
		messageZh = feedMessageZh,
		actorUserId = actorUserId,
		actorName = actorName,
		victimUserId = victimUserId,
		victimName = victimName,
		bucksAwarded = bucks,
	})
end

function SabotageService.checkBlindsidedCredit(spottedRacer: ObjectiveService.RacerEntry)
	if not blindsReopenSaboteur then
		return
	end
	if os.clock() > blindsReopenSaboteur.expiresAt then
		blindsReopenSaboteur = nil
		return
	end
	if blindsReopenSaboteur.userId == spottedRacer.userId then
		return
	end
	-- Only trigger if victim was in the East flank / outside Boss's glass office
	if spottedRacer.x >= 72.0 and spottedRacer.z >= 36.0 then
		local sab = blindsReopenSaboteur
		blindsReopenSaboteur = nil
		local sabRacer = ObjectiveService.getRacerByUserId(sab.userId)
		if sabRacer and sabRacer.player then
			emitPlayerStat(sabRacer.player, "blindsided_rivals", 1)
		end
		local locEn = Localization.getTable("en")
		local locZh = Localization.getTable("zh-HK")
		local msgEn = Localization.format(locEn.sabotage.blindsided, sab.displayName, spottedRacer.displayName)
		local msgZh = Localization.format(locZh.sabotage.blindsided, sab.displayName, spottedRacer.displayName)
		SabotageService.creditSabotage(sab.userId, sab.displayName, spottedRacer.userId, spottedRacer.displayName, msgEn, msgZh)
	end
end

local function updateWorkspacePickupVisuals()
	for _, inst in ipairs(CollectionService:GetTagged(GameConfig.Tags.PickupNode)) do
		if inst:IsA("Model") then
			local pid = inst:GetAttribute("PickupId")
			if typeof(pid) == "string" then
				local avail = pickupAvailable[pid] == true
				for _, desc in ipairs(inst:GetDescendants()) do
					if desc:IsA("BasePart") then
						local baseT = desc:GetAttribute("BaseTransparency")
						local visibleTrans = if typeof(baseT) == "number" then baseT else 0
						desc.Transparency = if avail then visibleTrans else 1
					end
				end
			end
		end
	end

	-- Update Boss Glass opacity & 3D Venetian Blind Slats for Blinds state
	local closed = blindsLeft > 0
	for _, pane in ipairs(CollectionService:GetTagged(GameConfig.Tags.GlassPane)) do
		if pane:IsA("BasePart") then
			pane.Transparency = if closed then 0.08 else 0.62
			pane.Color = if closed then Color3.fromHex("#2C2620") else Color3.fromHex("#9EC8DC")
		end
	end
	for _, slat in ipairs(CollectionService:GetTagged("QS_BossBlindSlat")) do
		if slat:IsA("BasePart") then
			slat.Transparency = if closed then 0 else 1
		end
	end
end

function SabotageService.syncWorldProps()
	updateWorkspacePickupVisuals()
	Remotes.Reliable("WorldPropsSync"):FireAllClients({
		propCooldowns = propCooldowns,
		availablePickups = pickupAvailable,
		blindsLeft = blindsLeft,
		blindsLockedLeft = blindsLockedLeft,
		lightsOut = SabotageService.isLightsOut(),
		permanentBlackout = permanentBlackout,
		waterPuddle = waterPuddle,
		coffeeSpills = coffeeSpills,
	})
end

function SabotageService.resetForShift(
	level: LevelsConfig.LevelDef,
	mutator: LevelsConfig.MutatorDef,
	racerCount: number
)
	table.clear(propCooldowns)
	table.clear(pickupAvailable)
	table.clear(pickupRespawnTimers)
	table.clear(activeProjectiles)
	table.clear(coffeeSpills)
	waterPuddle = nil

	blindsLeft = 0
	blindsLockedLeft = 0
	blindsReopenSaboteur = nil
	manualBlackoutLeft = 0
	permanentBlackout = mutator.permanentBlackout == true
	fastRespawnThrowables = mutator.fastRespawnThrowables == true
	activeRacerCount = math.max(1, racerCount)
	currentCarts = level.carts

	-- Toggle dynamic carts (exact AABB colliders + 3D rolling cart meshes) in Workspace.OfficeMap
	local mapRoot = workspace:FindFirstChild("OfficeMap")
	local cartsFolder = if mapRoot then mapRoot:FindFirstChild("DynamicCarts") else nil
	if cartsFolder then
		local activeSet: { [string]: boolean } = {}
		for _, k in ipairs(level.carts) do
			activeSet[k] = true
		end
		for _, groupModel in ipairs(cartsFolder:GetChildren()) do
			local cg = groupModel:GetAttribute("CartGroup")
			local on = (typeof(cg) == "string" and activeSet[cg] == true)
			for _, part in ipairs(groupModel:GetDescendants()) do
				if part:IsA("BasePart") then
					local isAirCap = string.find(part.Name, "AntiJumpCap") ~= nil
					local isCollider = (part:GetAttribute("IsCollider") == true)
						or CollectionService:HasTag(part, GameConfig.Tags.Solid)
					if isAirCap or isCollider then
						part.CanCollide = on
						local converted = part:GetAttribute("MeshConverted") == true
						part.Transparency = if (on and not isAirCap and not converted) then 0 else 1
					else
						part.CanCollide = false
						local baseT = part:GetAttribute("BaseTransparency")
						local visT = if typeof(baseT) == "number" then baseT else 0
						part.Transparency = if on then visT else 1
					end
				end
			end
		end
	end

	-- Enable throwable pickup nodes scaled to active racer count (4 / 6 / 8)
	for _, node in ipairs(PropsConfig.PickupNodes) do
		local enabledForLobby = (activeRacerCount >= node.minRacers) or fastRespawnThrowables
		pickupAvailable[node.id] = enabledForLobby
	end

	SabotageService.syncWorldProps()
end

function SabotageService.returnDroppedItem(pickupId: string?)
	if not pickupId then
		return
	end
	local spec = PropsConfig.PickupById[pickupId]
	if spec then
		pickupRespawnTimers[pickupId] = 2.0
	end
end

local BOT_THROW_SKINS = {
	"skin_default",
	"skin_golden_mug",
	"skin_energy_can",
	"skin_red_stapler",
	"skin_rubber_chicken",
}

function SabotageService.tryInteractByRacer(racer: ObjectiveService.RacerEntry, kind: string, targetId: string)
	if racer.escaped then
		return
	end
	if racer.seatedIntroLeft > 0 or racer.detentionLeft > 0 or racer.socialHoldLeft > 0 or racer.stunLeft > 0 then
		return
	end

	-- 1. Personal Objective Station
	if kind == "objective" then
		if ObjectiveService.tryCompleteObjective(racer) then
			if racer.player then
				DataService.advanceOnboarding(racer.player, 3, "CompletedFirstObjective")
			end
			local hear = if SabotageService.isLightsOut() then 28.0 else 18.0
			if broadcastSoundFn then
				broadcastSoundFn(racer.assignedStation.x, racer.assignedStation.z, hear, false, 4.5, {
					colorHex = racer.assignedStation.colorHex,
					instigatorUserId = racer.userId,
				})
			end
			-- Friday Store Cage triggers Lights Out immediately if not already dark!
			local mapLevel = LevelsConfig.ById["fri"]
			if string.sub(targetId, 1, 4) == "fri-" and mapLevel then
				SabotageService.triggerPermanentBlackout()
			end
		end
		return
	end

	-- 1b. Silent Drop Held Throwable ([Q] / Drop Button)
	if kind == "drop" then
		if racer.heldItemId ~= nil then
			SabotageService.returnDroppedItem(racer.heldItemId)
			racer.heldItemId = nil
			ObjectiveService.syncAssignmentToClient(racer)
			SabotageService.syncWorldProps()
		end
		return
	end

	-- 2. Pick Up or Swap Portable Throwable
	if kind == "pickup" then
		local node = PropsConfig.PickupById[targetId]
		if not node or not pickupAvailable[node.id] or racer.heldItemId == node.id then
			return
		end
		if math.hypot(racer.x - node.x, racer.z - node.z) > node.interactRadius + 3.0 then
			return
		end

		if racer.heldItemId ~= nil then
			SabotageService.returnDroppedItem(racer.heldItemId)
		end

		pickupAvailable[node.id] = false
		local cd = if fastRespawnThrowables then node.respawnSec * 0.5 else node.respawnSec
		pickupRespawnTimers[node.id] = cd
		racer.heldItemId = node.id
		racer.idleSec = 0

		ObjectiveService.syncAssignmentToClient(racer)
		SabotageService.syncWorldProps()
		return
	end

	-- 3. Fixed Office Props
	if kind == "fixed" then
		local prop = PropsConfig.FixedById[targetId]
		if not prop then
			return
		end
		if math.hypot(racer.x - prop.x, racer.z - prop.z) > prop.interactRadius + 3.0 then
			return
		end
		local loc = Localization.getTable("en")
		local locZh = Localization.getTable("zh-HK")

		-- Weaponized Boss Blinds (Close to hide OR Sabotage Re-Open after 2.5s lock!)
		if prop.kind == "blinds" then
			if blindsLeft > 0 then
				if blindsLockedLeft > 0 then
					return
				end
				-- SABOTAGE RE-OPEN!
				blindsLeft = 0
				blindsLockedLeft = 0
				propCooldowns[prop.id] = GameConfig.BlindsRecloseCooldownSec
				blindsReopenSaboteur = {
					userId = racer.userId,
					displayName = racer.displayName,
					expiresAt = os.clock() + GameConfig.BlindsidedCreditWindowSec,
				}
				soakStats.blindsFlips += 1
				if racer.player then
					TelemetryService.logCustomBalanceEvent(racer.player, "SabotagePropUsed", 1, "blinds_reopen")
					emitPlayerStat(racer.player, "blinds_toggled", 1)
				end
				Remotes.Unreliable("SoundRipple"):FireAllClients(prop.x, prop.z, 14.0, "#FF5A4A", "blinds")
				Remotes.Reliable("SabotageFeed"):FireAllClients({
					message = Localization.format(loc.toasts.blindsOpened, racer.displayName),
					messageZh = Localization.format(locZh.toasts.blindsOpened, racer.displayName),
					actorUserId = racer.userId,
					actorName = racer.displayName,
					bucksAwarded = 0,
				})
				SabotageService.syncWorldProps()
				return
			else
				if (propCooldowns[prop.id] or 0) > 0 then
					return
				end
				blindsLeft = GameConfig.BlindsDurationSec
				blindsLockedLeft = GameConfig.BlindsMinClosedLockSec
				propCooldowns[prop.id] = GameConfig.BlindsRecloseCooldownSec
				soakStats.blindsFlips += 1
				if racer.player then
					TelemetryService.logCustomBalanceEvent(racer.player, "SabotagePropUsed", 1, "blinds_close")
					emitPlayerStat(racer.player, "blinds_toggled", 1)
				end
				Remotes.Unreliable("SoundRipple"):FireAllClients(prop.x, prop.z, 12.0, "#FFE14A", "blinds")
				SabotageService.syncWorldProps()
				return
			end
		end

		if (propCooldowns[prop.id] or 0) > 0 then
			return
		end
		if prop.kind == "power" and permanentBlackout then
			return
		end

		propCooldowns[prop.id] = prop.cooldownSec
		racer.idleSec = 0
		if racer.player then
			TelemetryService.logCustomBalanceEvent(racer.player, "SabotagePropUsed", 1, prop.id)
		end

		if prop.kind == "copier" or prop.kind == "microwave" or prop.kind == "phone" then
			soakStats.luresUsed += 1
			emitPlayerStat(racer.player, "lures_triggered", 1)
			local speechKey = if prop.kind == "copier"
				then "copier"
				elseif prop.kind == "microwave" then "microwave"
				else "phone"
			Remotes.Unreliable("SoundRipple"):FireAllClients(prop.x, prop.z, prop.hearRadius, prop.beaconHex, prop.kind)
			if broadcastSoundFn then
				broadcastSoundFn(prop.x, prop.z, prop.hearRadius, true, prop.durationSec, {
					colorHex = prop.beaconHex,
					speechKey = speechKey,
					instigatorUserId = racer.userId,
				})
			end
		elseif prop.kind == "toilet" then
			waterPuddle = {
				ownerUserId = racer.userId,
				ownerName = racer.displayName,
				x = 108.5,
				z = 22.8,
				radius = 2.2,
				maxRadius = GameConfig.ToiletFloodMaxRadius,
				left = GameConfig.ToiletFloodDurationSec,
			}
			Remotes.Unreliable("SoundRipple"):FireAllClients(108.5, 22.8, prop.hearRadius, "#5EC8FF", "water")
			if broadcastSoundFn then
				broadcastSoundFn(108.5, 22.8, prop.hearRadius, true, 8.0, {
					colorHex = "#5EC8FF",
					speechKey = "toilet",
					instigatorUserId = racer.userId,
				})
			end
		elseif prop.kind == "power" then
			manualBlackoutLeft = GameConfig.PowerCutDurationSec
			Remotes.Unreliable("SoundRipple"):FireAllClients(prop.x, prop.z, prop.hearRadius, "#FF5A4A", "powerOff")
			if dispatchPowerFixerFn then
				dispatchPowerFixerFn(prop.x, prop.z + 1.4, GameConfig.PowerCutDurationSec)
			end
		end

		SabotageService.syncWorldProps()
	end
end

function SabotageService.handleInteract(player: Player, kind: string, targetId: string)
	local racer = ObjectiveService.getRacer(player)
	if racer then
		SabotageService.tryInteractByRacer(racer, kind, targetId)
	end
end

function SabotageService.tryThrowByRacer(racer: ObjectiveService.RacerEntry, aimDirX: number, aimDirZ: number)
	if racer.escaped or not racer.heldItemId then
		return
	end
	if racer.seatedIntroLeft > 0 or racer.detentionLeft > 0 or racer.socialHoldLeft > 0 or racer.stunLeft > 0 then
		return
	end
	if typeof(aimDirX) ~= "number" or typeof(aimDirZ) ~= "number" then
		return
	end

	local spec = PropsConfig.PickupById[racer.heldItemId]
	if not spec then
		racer.heldItemId = nil
		ObjectiveService.syncAssignmentToClient(racer)
		return
	end

	local solids = MapSolids.getSolids(currentCarts)
	local tx, tz = InteractPriority.computeThrowTarget(racer.x, racer.z, aimDirX, aimDirZ, spec.throwDist, solids)

	racer.heldItemId = nil
	racer.idleSec = 0
	ObjectiveService.syncAssignmentToClient(racer)

	local proj: ActiveProjectile = {
		pickupId = spec.id,
		itemType = spec.itemType,
		spec = spec,
		throwerUserId = racer.userId,
		throwerName = racer.displayName,
		sx = racer.x,
		sz = racer.z,
		tx = tx,
		tz = tz,
		elapsed = 0.0,
		duration = GameConfig.ThrowFlightSec,
	}
	table.insert(activeProjectiles, proj)
	soakStats.projectileThrows += 1

	local skinId = "skin_default"
	if racer.player then
		local prof = DataService.getProfile(racer.player)
		skinId = prof.equipped.throwableSkinId
		TelemetryService.logCustomBalanceEvent(racer.player, "ThrowableLaunched", 1, spec.itemType, skinId)
	else
		skinId = BOT_THROW_SKINS[(math.abs(racer.userId) % #BOT_THROW_SKINS) + 1]
	end

	Remotes.Unreliable("ProjectileArc"):FireAllClients(
		spec.itemType,
		racer.x,
		racer.z,
		tx,
		tz,
		GameConfig.ThrowFlightSec,
		skinId
	)
end

function SabotageService.handleThrow(player: Player, aimDirX: number, aimDirZ: number)
	local racer = ObjectiveService.getRacer(player)
	if racer then
		SabotageService.tryThrowByRacer(racer, aimDirX, aimDirZ)
	end
end

local function isInsideVestibuleGrace(x: number, z: number): boolean
	local vg = OfficeLayoutConfig.VestibuleGraceZone
	return x >= vg.minX and x <= vg.maxX and z >= vg.minZ and z <= vg.maxZ
end

local function resolveProjectileImpact(proj: ActiveProjectile)
	local spec = proj.spec
	local sfxName = if spec.itemType == "cup" then "shatter" else "clatter"
	Remotes.Unreliable("SoundRipple"):FireAllClients(proj.tx, proj.tz, spec.hearRadius, spec.beaconHex, sfxName)

	-- 1. Alert / Lure AI Coworkers & Boss
	if broadcastSoundFn then
		broadcastSoundFn(proj.tx, proj.tz, spec.hearRadius, true, spec.lureDurationSec, {
			forceBoss = spec.forceBoss,
			colorHex = spec.beaconHex,
			speechKey = if spec.itemType == "cup" then "shatter" else "noise",
			instigatorUserId = proj.throwerUserId,
		})
	end

	-- 2. Coffee Mug leaves a 3s slippery spill disc
	if spec.itemType == "cup" then
		table.insert(coffeeSpills, {
			ownerUserId = proj.throwerUserId,
			ownerName = proj.throwerName,
			x = proj.tx,
			z = proj.tz,
			radius = GameConfig.MugSpillRadius,
			left = GameConfig.MugSpillDurationSec,
		})
	end

	-- 3. Direct / Splash PvP Rival Checks (3.8-stud splash forgiveness for mobile ping, Audit Fix B3)
	local loc = Localization.getTable("en")
	local throwerRacer = ObjectiveService.getRacerByUserId(proj.throwerUserId)

	for _, victim in pairs(ObjectiveService.getRacers()) do
		if victim.userId == proj.throwerUserId or victim.escaped or victim.isAFK then
			continue
		end
		if victim.detentionLeft > 0 or victim.seatedIntroLeft > 0 then
			continue
		end
		if victim.pvpImmunityLeft > 0 then
			continue
		end

		local dist = math.hypot(victim.x - proj.tx, victim.z - proj.tz)
		if dist <= spec.splashRadius then
			-- Audit Fix C4: Exit Vestibule Grace Zone blocks exit-door mug camping stuns!
			if victim.objectiveDone and isInsideVestibuleGrace(victim.x, victim.z) then
				soakStats.vestibuleSaves += 1
				if victim.player then
					Remotes.Reliable("PlayerStatusSync"):FireClient(
						victim.player,
						victim.userId,
						"VestibuleSaved",
						0,
						loc.toasts.vestibuleSaved
					)
				end
				continue
			end

			-- Apply 4.0s post-hit stun immunity i-frames immediately
			victim.pvpImmunityLeft = GameConfig.PostHitImmunitySec
			soakStats.projectileHits += 1
			if throwerRacer and throwerRacer.player then
				emitPlayerStat(throwerRacer.player, "throw_hits", 1)
			end

			if spec.itemType == "cup" then
				-- Coffee Mug: 1.6s Coffee Splash Stumble + Drops Held Item!
				victim.stunLeft = math.max(victim.stunLeft, GameConfig.MugStumbleSec)
				if victim.heldItemId then
					SabotageService.returnDroppedItem(victim.heldItemId)
					victim.heldItemId = nil
					ObjectiveService.syncAssignmentToClient(victim)
				end
				ObjectiveService.recomputeMobility(victim)
				Remotes.Reliable("PlayerStatusSync"):FireAllClients(victim.userId, "Stunned", GameConfig.MugStumbleSec, "cup")

				local locZh = Localization.getTable("zh-HK")
				local msg = Localization.format(loc.sabotage.mugHit, proj.throwerName, victim.displayName)
				local msgZh = Localization.format(locZh.sabotage.mugHit, proj.throwerName, victim.displayName)
				SabotageService.creditSabotage(proj.throwerUserId, proj.throwerName, victim.userId, victim.displayName, msg, msgZh)
			elseif spec.itemType == "can" then
				-- Soda Can: 0.4s Flinch + 3.5s Sticky Shoes Slow (65% speed)
				victim.stunLeft = math.max(victim.stunLeft, GameConfig.CanFlinchSec)
				victim.stickySlowLeft = math.max(victim.stickySlowLeft, GameConfig.CanSlowDurationSec)
				ObjectiveService.recomputeMobility(victim)
				Remotes.Reliable("PlayerStatusSync"):FireAllClients(
					victim.userId,
					"StickySlow",
					GameConfig.CanSlowDurationSec,
					"can"
				)

				local locZh = Localization.getTable("zh-HK")
				local msg = Localization.format(loc.sabotage.canHit, proj.throwerName, victim.displayName)
				local msgZh = Localization.format(locZh.sabotage.canHit, proj.throwerName, victim.displayName)
				SabotageService.creditSabotage(proj.throwerUserId, proj.throwerName, victim.userId, victim.displayName, msg, msgZh)
			else
				-- Stapler: 1.1s Head-Bonk Stun
				victim.stunLeft = math.max(victim.stunLeft, GameConfig.StaplerStunSec)
				ObjectiveService.recomputeMobility(victim)
				Remotes.Reliable("PlayerStatusSync"):FireAllClients(
					victim.userId,
					"Stunned",
					GameConfig.StaplerStunSec,
					"stapler"
				)

				local locZh = Localization.getTable("zh-HK")
				local msg = Localization.format(loc.sabotage.staplerHit, proj.throwerName, victim.displayName)
				local msgZh = Localization.format(locZh.sabotage.staplerHit, proj.throwerName, victim.displayName)
				SabotageService.creditSabotage(proj.throwerUserId, proj.throwerName, victim.userId, victim.displayName, msg, msgZh)
			end
		end
	end

	SabotageService.syncWorldProps()
end

function SabotageService.step(dt: number)
	local dirtySync = false

	-- 1. Fixed prop cooldowns
	for k, cd in pairs(propCooldowns) do
		local nextCd = math.max(0, cd - dt)
		if nextCd == 0 then
			propCooldowns[k] = nil
			dirtySync = true
		else
			propCooldowns[k] = nextCd
		end
	end

	-- 2. Pickup respawn timers
	for pid, left in pairs(pickupRespawnTimers) do
		local nextLeft = math.max(0, left - dt)
		if nextLeft == 0 then
			pickupRespawnTimers[pid] = nil
			pickupAvailable[pid] = true
			dirtySync = true
		else
			pickupRespawnTimers[pid] = nextLeft
		end
	end

	-- 3. Blinds & Manual Blackout timers
	if blindsLockedLeft > 0 then
		blindsLockedLeft = math.max(0, blindsLockedLeft - dt)
	end
	if blindsLeft > 0 and not permanentBlackout then
		blindsLeft = math.max(0, blindsLeft - dt)
		if blindsLeft == 0 then
			dirtySync = true
		end
	end
	if manualBlackoutLeft > 0 then
		manualBlackoutLeft = math.max(0, manualBlackoutLeft - dt)
		if manualBlackoutLeft == 0 then
			dirtySync = true
		end
	end

	-- 4. Expanding WC Water Puddle & Coffee Spills (player slip checks)
	if waterPuddle then
		waterPuddle.left -= dt
		waterPuddle.radius = math.min(waterPuddle.maxRadius, waterPuddle.radius + dt * 3.2)
		if waterPuddle.left <= 0 then
			waterPuddle = nil
			dirtySync = true
		end
	end

	for i = #coffeeSpills, 1, -1 do
		coffeeSpills[i].left -= dt
		if coffeeSpills[i].left <= 0 then
			table.remove(coffeeSpills, i)
			dirtySync = true
		end
	end

	local loc = Localization.getTable("en")
	for _, r in pairs(ObjectiveService.getRacers()) do
		if r.escaped or r.detentionLeft > 0 or r.seatedIntroLeft > 0 then
			continue
		end

		local inHazard = false
		local hazardOwnerId: number? = nil
		local hazardOwnerName: string? = nil

		if waterPuddle and math.hypot(r.x - waterPuddle.x, r.z - waterPuddle.z) <= waterPuddle.radius then
			inHazard = true
			hazardOwnerId = waterPuddle.ownerUserId
			hazardOwnerName = waterPuddle.ownerName
		else
			for _, sp in ipairs(coffeeSpills) do
				if math.hypot(r.x - sp.x, r.z - sp.z) <= sp.radius then
					inHazard = true
					hazardOwnerId = sp.ownerUserId
					hazardOwnerName = sp.ownerName
					break
				end
			end
		end

		if inHazard ~= r.inWaterPuddle then
			r.inWaterPuddle = inHazard
			ObjectiveService.recomputeMobility(r)
		end

		-- Upright sprinting rivals hit a 1.0s banana-peel wipeout; crouched players creep safely!
		if
			inHazard
			and not r.isCrouched
			and r.isMoving
			and r.puddleSlipCooldown <= 0
			and r.pvpImmunityLeft <= 0
			and not (r.objectiveDone and isInsideVestibuleGrace(r.x, r.z))
		then
			r.puddleSlipCooldown = 5.0
			r.pvpImmunityLeft = GameConfig.PostHitImmunitySec
			r.stunLeft = math.max(r.stunLeft, GameConfig.PuddleSlipStunSec)
			soakStats.puddleSlips += 1
			ObjectiveService.recomputeMobility(r)
			Remotes.Reliable("PlayerStatusSync"):FireAllClients(r.userId, "PuddleSlip", GameConfig.PuddleSlipStunSec, nil)

			if hazardOwnerId and hazardOwnerName and hazardOwnerId ~= r.userId then
				local locZh = Localization.getTable("zh-HK")
				local msg = Localization.format(loc.sabotage.puddleSlip, r.displayName, hazardOwnerName)
				local msgZh = Localization.format(locZh.sabotage.puddleSlip, r.displayName, hazardOwnerName)
				SabotageService.creditSabotage(hazardOwnerId, hazardOwnerName, r.userId, r.displayName, msg, msgZh)
			end
		end
	end

	-- 5. Active Thrown Projectiles
	for i = #activeProjectiles, 1, -1 do
		local proj = activeProjectiles[i]
		proj.elapsed += dt
		if proj.elapsed >= proj.duration then
			table.remove(activeProjectiles, i)
			resolveProjectileImpact(proj)
		end
	end

	if dirtySync then
		SabotageService.syncWorldProps()
	end
end

return table.freeze(SabotageService)
