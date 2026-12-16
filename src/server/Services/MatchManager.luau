--!strict
--[[
	MatchManager.luau
	Authoritative Shift Lifecycle State Machine (Audit Fixes A6, C1, C3, C4):
	- Supports Place.MaxPlayers = 10 (8 active cubicle race seats + 2 priority-rotating spectators)
	- Seamless Solo Time Trial fallback when 1 player is in server + 20s Solo->MP handoff
	- Physical 3-Pad Floor Voting in Break Room Lobby
	- 17:59:57 Seated Intro -> 18:00:00 Race -> 25s Last Elevator Cutoff + 90s/120s Hard Overtime Cap
	- Mid-round joiner spectator sync, clean PlayerRemoving item/hold release, and AFK benching
	- 3D Elevator Victory Podium + Comedic Superlatives & Paycheck Bucks distribution
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared.Config.GameConfig)
local LevelsConfig = require(Shared.Config.LevelsConfig)
local Localization = require(Shared.Core.Localization)
local OfficeLayoutConfig = require(Shared.Config.OfficeLayoutConfig)
local Remotes = require(Shared.Core.Remotes)

local AIService = require(script.Parent.AIService)
local AvatarDressService = require(script.Parent.AvatarDressService)
local BotRunnerService = require(script.Parent.BotRunnerService)
local DataService = require(script.Parent.DataService)
local ObjectiveService = require(script.Parent.ObjectiveService)
local SabotageService = require(script.Parent.SabotageService)
local ShopService = require(script.Parent.ShopService)
local TelemetryService = require(script.Parent.TelemetryService)

export type MatchPhase = "Intermission" | "Voting" | "SeatedIntro" | "Racing" | "SoloTrial" | "Podium"

export type RacerShiftSummary = {
	dayId: string,
	mutatorId: string,
	lightsOut: boolean,
	escaped: boolean,
	rank: number,
	timeSec: number?,
	goldSec: number,
	hardCapSec: number,
	timesSpotted: number,
	creditedSabotages: number,
	detentionsCount: number,
	totalRacersCount: number,
}

type VoteChoice = {
	padId: number,
	dayId: string,
	mutatorId: string,
	titleEn: string,
}

local MatchManager = {}

local phase: MatchPhase = "Intermission"
local phaseTimer = GameConfig.IntermissionSec
local matchClockSec = 0.0
local lastElevatorLeft: number? = nil
local overtimeWarnTriggered = false
local soloHandoffLeft: number? = nil
local currentMatchSessionId = "boot"
local shiftCompletedHook: ((player: Player, summary: RacerShiftSummary) -> ())? = nil

function MatchManager.setShiftCompletedHook(cb: (player: Player, summary: RacerShiftSummary) -> ())
	shiftCompletedHook = cb
end

local currentDayIndex = 1
local currentLevel: LevelsConfig.LevelDef = LevelsConfig.List[1]
local currentMutator: LevelsConfig.MutatorDef = LevelsConfig.Mutators.standard

local voteChoices: { VoteChoice } = {}
local playerVotes: { [number]: number } = {} -- userId -> padId (1..3)
local prioritySpectatorQueue: { [number]: boolean } = {} -- overflow players guaranteed a seat next shift
local afkBenchedUsers: { [number]: boolean } = {}
local playersShopping: { [number]: boolean } = {}
local podiumReadyUsers: { [number]: boolean } = {}

local function isSoloPlayerShopping(): boolean
	local all = Players:GetPlayers()
	if #all ~= 1 then
		return false
	end
	return playersShopping[all[1].UserId] == true
end

local function countPodiumReady(): (number, number)
	local all = Players:GetPlayers()
	local ready = 0
	for _, p in ipairs(all) do
		if podiumReadyUsers[p.UserId] then
			ready += 1
		end
	end
	return ready, #all
end

local function broadcastMatchState()
	local rLeft, rX, rZ = AIService.getRadioState()
	local escCount, totRacers = ObjectiveService.getRaceCounts()
	local podReady, podTotal = countPodiumReady()
	Remotes.Reliable("MatchState"):FireAllClients({
		phase = phase,
		dayId = currentLevel.id,
		dayNameEn = currentLevel.dayEn,
		dayNameZh = currentLevel.dayZh,
		headlineEn = currentLevel.headlineEn,
		headlineZh = currentLevel.headlineZh,
		mutatorId = currentMutator.id,
		mutatorNameEn = currentMutator.nameEn,
		mutatorNameZh = currentMutator.nameZh,
		clockSec = matchClockSec,
		phaseTimer = phaseTimer,
		hardCapSec = currentLevel.hardCapSec,
		goldSec = currentLevel.goldSec,
		lastElevatorLeft = lastElevatorLeft,
		lightsOut = SabotageService.isLightsOut(),
		blindsDown = SabotageService.isBlindsDown(),
		radioLeft = rLeft,
		radioX = rX,
		radioZ = rZ,
		escapedCount = escCount,
		totalRacers = totRacers,
		podiumReadyCount = podReady,
		podiumTotalHumans = podTotal,
		shoppingPaused = (phase == "Intermission" and isSoloPlayerShopping()),
		afkUsers = afkBenchedUsers,
	})
end

local function teleportPlayerToLobby(player: Player, offsetIdx: number)
	local character = player.Character
	if not character then
		return
	end
	character:SetAttribute("QS_LobbyCrouch", false)
	local tieHex = DataService.getEquippedTieHex(player)
	AvatarDressService.restoreLobbyAppearance(player, tieHex)
	local sp = OfficeLayoutConfig.Lobby.spawnPoint
	local col = (offsetIdx - 1) % 5
	local row = math.floor((offsetIdx - 1) / 5)
	character:PivotTo(CFrame.new(sp.x + (col - 2) * 3.8, 3.2, sp.z + row * 3.8))
end

local function updateVotePadDisplays()
	local counts = { 0, 0, 0 }
	for _, padId in pairs(playerVotes) do
		if counts[padId] ~= nil then
			counts[padId] += 1
		end
	end

	local isSolo = (#Players:GetPlayers() <= 1)
	for _, inst in ipairs(CollectionService:GetTagged(GameConfig.Tags.VotePad)) do
		local pid = inst:GetAttribute("PadId")
		if typeof(pid) == "number" and voteChoices[pid] then
			local choice = voteChoices[pid]
			local sg = inst:FindFirstChild("PadDisplay")
			local lbl = if sg then sg:FindFirstChild("VoteLabel") else nil
			if lbl and lbl:IsA("TextLabel") then
				local footer = if isSolo
					then (if counts[pid] > 0 then "STARTING..." else "STEP TO START!")
					else `({counts[pid] or 0} Votes)`
				lbl.Text = `{choice.titleEn}\n{footer}`
			end
		end
	end
end

local function applyWinningVoteOrCurrent()
	if #voteChoices == 0 then
		currentLevel = LevelsConfig.List[currentDayIndex]
		currentMutator = LevelsConfig.Mutators.standard
		return
	end
	local tallies = { 0, 0, 0 }
	local anyVote = false
	for _, pid in pairs(playerVotes) do
		if tallies[pid] ~= nil then
			tallies[pid] += 1
			anyVote = true
		end
	end
	if not anyVote then
		currentLevel = LevelsConfig.List[currentDayIndex]
		currentMutator = LevelsConfig.Mutators.standard
		return
	end
	local winPad = 1
	if tallies[2] > tallies[winPad] then
		winPad = 2
	end
	if tallies[3] > tallies[winPad] then
		winPad = 3
	end
	local winner = voteChoices[winPad] or voteChoices[1]
	currentLevel = LevelsConfig.ById[winner.dayId] or LevelsConfig.List[1]
	currentMutator = LevelsConfig.Mutators[winner.mutatorId] or LevelsConfig.Mutators.standard
	currentDayIndex = currentLevel.index
end

local function bindPhysicalVotePads()
	for _, inst in ipairs(CollectionService:GetTagged(GameConfig.Tags.VotePad)) do
		if inst:IsA("BasePart") then
			local pid = inst:GetAttribute("PadId")
			if typeof(pid) == "number" then
				inst.Touched:Connect(function(hit)
					if phase ~= "Voting" and phase ~= "Intermission" then
						return
					end
					local character = hit:FindFirstAncestorOfClass("Model")
					local player = if character then Players:GetPlayerFromCharacter(character) else nil
					if player then
						afkBenchedUsers[player.UserId] = nil -- Moving onto a vote pad clears AFK!
						if playerVotes[player.UserId] ~= pid then
							playerVotes[player.UserId] = pid
							updateVotePadDisplays()
						end
						-- In 1-player mode, stepping onto any Shift Pad starts that shift right away!
						if #Players:GetPlayers() <= 1 and phaseTimer > 0.8 then
							phaseTimer = 0.8
							broadcastMatchState()
						end
					end
				end)
			end
		end
	end
end

local function rollVoteOptions()
	table.clear(voteChoices)
	table.clear(playerVotes)

	local nextIdx = ((currentDayIndex - 1) % #LevelsConfig.List) + 1
	local altIdx = (currentDayIndex % #LevelsConfig.List) + 1
	local chaosIdx = math.random(1, #LevelsConfig.List)

	local mutKeys = { "mugMayhem", "nightShift", "crunchTime" }
	local pickedMutId = mutKeys[math.random(1, #mutKeys)]
	local pickedMut = LevelsConfig.Mutators[pickedMutId]

	local d1 = LevelsConfig.List[nextIdx]
	local d2 = LevelsConfig.List[altIdx]
	local d3 = LevelsConfig.List[chaosIdx]

	voteChoices = {
		{ padId = 1, dayId = d1.id, mutatorId = "standard", titleEn = `{d1.dayEn}: {d1.headlineEn}\n[Standard]` },
		{ padId = 2, dayId = d2.id, mutatorId = "standard", titleEn = `{d2.dayEn}: {d2.headlineEn}\n[Standard]` },
		{ padId = 3, dayId = d3.id, mutatorId = pickedMut.id, titleEn = `{d3.dayEn}: {d3.headlineEn}\n[{pickedMut.nameEn}]` },
	}
	updateVotePadDisplays()
end

local function isCharacterReady(player: Player): boolean
	local char = player.Character
	if not char or not char.Parent then
		return false
	end
	local hrp = char:FindFirstChild("HumanoidRootPart")
	local hum = char:FindFirstChildOfClass("Humanoid")
	return (hrp ~= nil and hrp:IsA("BasePart") and hum ~= nil and hum.Health > 0)
end

local function selectActiveRacers(): { Player }
	local allPlayers = Players:GetPlayers()
	local readyPlayers: { Player } = {}
	local priority: { Player } = {}
	local regular: { Player } = {}

	for _, p in ipairs(allPlayers) do
		if not isCharacterReady(p) then
			continue
		end
		table.insert(readyPlayers, p)

		-- Check if AFK benched player moved recently
		if afkBenchedUsers[p.UserId] then
			local hrp = if p.Character then p.Character:FindFirstChild("HumanoidRootPart") else nil
			if hrp and hrp:IsA("BasePart") and hrp.AssemblyLinearVelocity.Magnitude > 1.0 then
				afkBenchedUsers[p.UserId] = nil
			end
		end

		if not afkBenchedUsers[p.UserId] then
			if prioritySpectatorQueue[p.UserId] then
				table.insert(priority, p)
			else
				table.insert(regular, p)
			end
		end
	end

	-- Shuffle regular pool fairly
	for i = #regular, 2, -1 do
		local j = math.random(1, i)
		regular[i], regular[j] = regular[j], regular[i]
	end

	local chosen: { Player } = {}
	local chosenSet: { [number]: boolean } = {}
	for _, p in ipairs(priority) do
		if #chosen < GameConfig.MaxActiveRacers then
			table.insert(chosen, p)
			chosenSet[p.UserId] = true
		end
	end
	for _, p in ipairs(regular) do
		if #chosen < GameConfig.MaxActiveRacers then
			table.insert(chosen, p)
			chosenSet[p.UserId] = true
		end
	end

	-- Fallback if everyone ready was flagged AFK
	if #chosen == 0 and #readyPlayers > 0 then
		table.insert(chosen, readyPlayers[1])
		chosenSet[readyPlayers[1].UserId] = true
	end

	-- Anyone online who didn't get one of the 8 seats gets priority for the very next shift!
	table.clear(prioritySpectatorQueue)
	for _, p in ipairs(allPlayers) do
		if not chosenSet[p.UserId] then
			prioritySpectatorQueue[p.UserId] = true
		end
	end

	return chosen
end

local function startShift(_isSoloTrial: boolean)
	local racersToSeat = selectActiveRacers()
	local botSeeds = BotRunnerService.prepareShiftBotSeeds(#racersToSeat, currentLevel)
	local totalRacers = #racersToSeat + #botSeeds
	if totalRacers == 0 then
		-- Wait briefly if a human player is connected in Studio/Server whose Character is still spawning!
		phase = "Intermission"
		phaseTimer = if #Players:GetPlayers() > 0 then 0.5 else 5.0
		return
	end

	-- Apply Private Server / Chaos Host queued mutator override if present!
	local hostMutId = ShopService.consumeQueuedChaosMutator()
	if hostMutId and LevelsConfig.Mutators[hostMutId] then
		currentMutator = LevelsConfig.Mutators[hostMutId]
	end

	currentMatchSessionId = TelemetryService.newMatchSessionId()
	table.clear(playersShopping)
	table.clear(podiumReadyUsers)
	matchClockSec = 0.0
	lastElevatorLeft = nil
	overtimeWarnTriggered = false
	soloHandoffLeft = nil
	-- Always run the 3s 17:59:57 SeatedIntro so SoloTrial & Multiplayer both get the desk zoom-in & 18:00 whistle!
	phase = "SeatedIntro"
	phaseTimer = GameConfig.SeatedIntroSec

	SabotageService.resetForShift(currentLevel, currentMutator, totalRacers)
	AIService.configureForShift(currentLevel, currentMutator, totalRacers)

	local entries = ObjectiveService.setupShiftRacers(racersToSeat, currentLevel, botSeeds)
	ShopService.spawnCubicleDecorForRacers(entries)

	for _, entry in pairs(entries) do
		if entry.player then
			local p = entry.player
			local tieHex = DataService.getEquippedTieHex(p)
			AvatarDressService.applyRaceDressCode(p, entry.seatId, tieHex, function()
				local liveEntry = ObjectiveService.getRacer(p)
				if liveEntry and not liveEntry.escaped then
					if liveEntry.seatedIntroLeft > 0 or liveEntry.detentionPhase == "deskLecture" then
						ObjectiveService.teleportRacer(liveEntry, liveEntry.seatX, 3.0, liveEntry.seatZ, liveEntry.seatYaw)
					end
					ObjectiveService.recomputeMobility(liveEntry)
				end
			end)
			DataService.advanceOnboarding(p, 2, "StartedFirstShift")
			TelemetryService.logShiftFunnelStep(p, currentMatchSessionId, 1, "ShiftStarted", {
				[Enum.AnalyticsCustomFieldKeys.CustomField01] = currentLevel.id,
				[Enum.AnalyticsCustomFieldKeys.CustomField02] = currentMutator.id,
			})
		end
	end

	broadcastMatchState()
end

local function finishShiftAndShowPodium()
	local wasLightsOut = SabotageService.isLightsOut()
	phase = "Podium"
	phaseTimer = if BotRunnerService.isFastIntermission() then 3.0 else GameConfig.PodiumDurationSec
	lastElevatorLeft = nil
	AIService.setLobbyIdleMode()
	ShopService.clearCubicleDecor()

	local racers = ObjectiveService.getRacers()
	local placements: { any } = {}
	local topMenace: { name: string, count: number }? = nil
	local topSynced: { name: string, count: number }? = nil
	local ghostWinner: string? = nil
	local photoFinishWinner: string? = nil
	local totalRacersCount = 0
	local escapedCount = 0
	local samplePlayer: Player? = nil

	for _, _ in pairs(racers) do
		totalRacersCount += 1
	end

	for _, r in pairs(racers) do
		if r.player then
			samplePlayer = r.player
			if r.isAFK and not r.escaped then
				afkBenchedUsers[r.userId] = true
			end
		end

		local rank = r.escapeRank or 99
		local medal = if r.escaped and r.escapeTimeSec
			then LevelsConfig.getMedal(currentLevel, r.escapeTimeSec)
			else "OT"

		-- Award Paycheck Bucks
		local rawBucks = GameConfig.BaseParticipationBucks
		if r.escaped then
			escapedCount += 1
			rawBucks += GameConfig.EscapedBonusBucks
			if rank == 1 then
				rawBucks += GameConfig.FirstPlaceBucks
			elseif rank == 2 then
				rawBucks += GameConfig.SecondPlaceBucks
			elseif rank == 3 then
				rawBucks += GameConfig.ThirdPlaceBucks
			end
			if r.timesSpotted == 0 then
				rawBucks += GameConfig.ZeroSpottedBonusBucks
				if not ghostWinner then
					ghostWinner = r.displayName
				end
			end
		elseif r.player then
			TelemetryService.logShiftFunnelStep(r.player, currentMatchSessionId, 4, "OvertimeDNF")
		end

		local earnedBucks = rawBucks
		local dailyFirstBonus = 0
		local shownName = r.displayName
		local victoryId = "vic_wave"

		if r.player then
			earnedBucks = DataService.awardPaycheck(r.player, rawBucks, "ShiftPayout", currentLevel.id)
			if r.escaped then
				dailyFirstBonus = DataService.tryClaimDailyFirstEscapeBonus(r.player)
				earnedBucks += dailyFirstBonus
			end
			DataService.recordMatchResult(r.player, currentLevel.id, r.escaped, r.escapeTimeSec, rank == 1)
			DataService.advanceOnboarding(r.player, 5, "FinishedFirstPodium")
			if shiftCompletedHook then
				shiftCompletedHook(r.player, {
					dayId = currentLevel.id,
					mutatorId = currentMutator.id,
					lightsOut = wasLightsOut,
					escaped = r.escaped,
					rank = rank,
					timeSec = r.escapeTimeSec,
					goldSec = currentLevel.goldSec,
					hardCapSec = currentLevel.hardCapSec,
					timesSpotted = r.timesSpotted,
					creditedSabotages = r.creditedSabotages,
					detentionsCount = r.detentionsCount,
					totalRacersCount = totalRacersCount,
				})
			end
			ShopService.syncToClient(r.player)

			local prof = DataService.getProfile(r.player)
			local isVip = prof.ownedPasses["vip_executive"] == true
			shownName = if isVip then `[VIP] {r.displayName}` else r.displayName
			victoryId = prof.equipped.victoryId
		end

		if r.creditedSabotages > 0 and (not topMenace or r.creditedSabotages > topMenace.count) then
			topMenace = { name = r.displayName, count = r.creditedSabotages }
		end
		if r.detentionsCount > 0 and (not topSynced or r.detentionsCount > topSynced.count) then
			topSynced = { name = r.displayName, count = r.detentionsCount }
		end

		table.insert(placements, {
			userId = r.userId,
			isBot = r.isBot,
			displayName = shownName,
			escaped = r.escaped,
			rank = rank,
			timeSec = r.escapeTimeSec,
			medal = medal,
			timesSpotted = r.timesSpotted,
			sabotages = r.creditedSabotages,
			detentions = r.detentionsCount,
			bucksEarned = earnedBucks,
			dailyFirstBonus = dailyFirstBonus,
			victoryId = victoryId,
		})
	end

	-- Record per-shift balance & stress soak metrics
	BotRunnerService.recordShiftSummary(currentLevel, currentMutator.id, racers)

	if samplePlayer and totalRacersCount > 0 then
		local escapeRatePct = math.round((escapedCount / totalRacersCount) * 100)
		TelemetryService.logCustomBalanceEvent(
			samplePlayer,
			"ShiftEscapeRatePct",
			escapeRatePct,
			currentLevel.id,
			currentMutator.id,
			`racers_{totalRacersCount}`
		)
	end

	table.sort(placements, function(a, b)
		if a.rank ~= b.rank then
			return a.rank < b.rank
		end
		return a.displayName < b.displayName
	end)

	-- Check Photo Finish (<2.0s before cutoff)
	if #placements >= 2 then
		local lastEscaped = nil
		for _, pl in ipairs(placements) do
			if pl.escaped then
				lastEscaped = pl
			end
		end
		if lastEscaped and lastEscaped.timeSec and (currentLevel.hardCapSec - lastEscaped.timeSec <= 2.0) then
			photoFinishWinner = lastEscaped.displayName
		end
	end

	-- Park bots in Break Room Lobby first, then place Top 3 (human or bot!) onto 3D Elevator Victory Podium pedestals!
	BotRunnerService.parkOrClearBots(false)
	local pod = OfficeLayoutConfig.Lobby.podium
	local pedestals = { pod.first, pod.second, pod.third }

	for pRank = 1, math.min(3, #placements) do
		local pl = placements[pRank]
		if pl.escaped and pl.isBot then
			local ped = pedestals[pRank]
			BotRunnerService.placeBotOnPodium(pl.userId, ped.x, ped.y, ped.z)
		end
	end

	for idx, p in ipairs(Players:GetPlayers()) do
		AvatarDressService.restoreLobbyAppearance(p, DataService.getEquippedTieHex(p))
		local placedOnPodium = false
		for pRank = 1, math.min(3, #placements) do
			if placements[pRank].escaped and placements[pRank].userId == p.UserId then
				local ped = pedestals[pRank]
				if p.Character then
					local pedPos = Vector3.new(ped.x, ped.y + 3.0, ped.z)
					p.Character:PivotTo(CFrame.lookAt(pedPos, pedPos + Vector3.new(0, 0, 1)))
				end
				local vicAnim = tostring(placements[pRank].victoryId or "vic_wave")
				Remotes.Reliable("PlayerAnimEvent"):FireAllClients(p.UserId, vicAnim, phaseTimer - 0.5)
				placedOnPodium = true
				break
			end
		end
		if not placedOnPodium then
			teleportPlayerToLobby(p, idx)
		end
	end

	local superlatives = {}
	local loc = Localization.getTable("en")
	local locZh = Localization.getTable("zh-HK")
	if ghostWinner then
		table.insert(superlatives, { title = loc.superlatives.ghost, titleZh = locZh.superlatives.ghost, winner = ghostWinner })
	end
	if topMenace then
		table.insert(superlatives, {
			title = loc.superlatives.menace,
			titleZh = locZh.superlatives.menace,
			winner = `{topMenace.name} ({topMenace.count})`,
		})
	end
	if topSynced then
		table.insert(superlatives, {
			title = loc.superlatives.bestFriend,
			titleZh = locZh.superlatives.bestFriend,
			winner = `{topSynced.name} ({topSynced.count})`,
		})
	end
	if photoFinishWinner then
		table.insert(superlatives, {
			title = loc.superlatives.photoFinish,
			titleZh = locZh.superlatives.photoFinish,
			winner = photoFinishWinner,
		})
	end

	table.clear(podiumReadyUsers)
	ObjectiveService.clearRacers()
	currentDayIndex = (currentDayIndex % #LevelsConfig.List) + 1

	Remotes.Reliable("PodiumResults"):FireAllClients({
		dayNameEn = currentLevel.dayEn,
		dayNameZh = currentLevel.dayZh,
		placements = placements,
		superlatives = superlatives,
		durationSec = phaseTimer,
	})
	broadcastMatchState()
end

local function checkAllActiveEscaped(): boolean
	local racers = ObjectiveService.getRacers()
	local activeNonAfk = 0
	local unescapedNonAfk = 0
	for _, r in pairs(racers) do
		if not r.isAFK then
			activeNonAfk += 1
			if not r.escaped then
				unescapedNonAfk += 1
			end
		end
	end
	return activeNonAfk > 0 and unescapedNonAfk == 0
end

function MatchManager.onClientReady(player: Player)
	if not player.Parent then
		return
	end
	broadcastMatchState()
	local activeEntry = ObjectiveService.getRacer(player)
	if activeEntry then
		ObjectiveService.syncAssignmentToClient(activeEntry)
		if activeEntry.escaped and activeEntry.escapeRank then
			Remotes.Reliable("PlayerStatusSync"):FireClient(
				player,
				player.UserId,
				"Escaped",
				activeEntry.escapeTimeSec or matchClockSec,
				activeEntry.escapeRank
			)
		end
	end
end

function MatchManager.handleMatchControl(player: Player, command: string, arg: string?)
	if not player.Parent then
		return
	end

	if command == "StartNow" then
		playersShopping[player.UserId] = nil
		if phase == "Intermission" or phase == "Voting" or phase == "Podium" then
			afkBenchedUsers[player.UserId] = nil
			applyWinningVoteOrCurrent()
			local total = #Players:GetPlayers() + BotRunnerService.getDesiredBotCount(#Players:GetPlayers())
			startShift(total <= 1)
		end
	elseif command == "StartSolo" then
		if not ShopService.canManageBots(player) then
			return
		end
		playersShopping[player.UserId] = nil
		afkBenchedUsers[player.UserId] = nil
		BotRunnerService.setBotFillEnabled(false)
		for _, p in ipairs(Players:GetPlayers()) do
			ShopService.syncToClient(
				p,
				"✓ Starting Solo Time Trial (0 Bots)!",
				"✓ 開始單人計時練習（0 AI 同事）！"
			)
		end
		if
			phase == "Intermission"
			or phase == "Voting"
			or phase == "Podium"
			or ((phase == "Racing" or phase == "SoloTrial") and #Players:GetPlayers() <= 1)
		then
			ObjectiveService.clearRacers()
			BotRunnerService.parkOrClearBots(false)
			applyWinningVoteOrCurrent()
			startShift(true)
		end
	elseif command == "StartWithBots" then
		if not ShopService.canManageBots(player) then
			return
		end
		playersShopping[player.UserId] = nil
		afkBenchedUsers[player.UserId] = nil
		BotRunnerService.setBotFillEnabled(true, 8)
		for _, p in ipairs(Players:GetPlayers()) do
			ShopService.syncToClient(
				p,
				"✓ Starting 8-Bot Office Race!",
				"✓ 立即開始 8 人 AI 同事競賽！"
			)
		end
		if
			phase == "Intermission"
			or phase == "Voting"
			or phase == "Podium"
			or ((phase == "SoloTrial" or phase == "Racing") and #Players:GetPlayers() <= 1)
		then
			ObjectiveService.clearRacers()
			applyWinningVoteOrCurrent()
			startShift(false)
		end
	elseif command == "ReturnToLobby" then
		-- Allows a solo player (in SoloTrial or solo-vs-bots Racing!) to pop back to Break Room / PAYCHECK.EXE anytime!
		if #Players:GetPlayers() <= 1 and (phase == "SoloTrial" or phase == "Racing" or phase == "SeatedIntro") then
			ObjectiveService.clearRacers()
			ShopService.clearCubicleDecor()
			AIService.setLobbyIdleMode()
			BotRunnerService.parkOrClearBots(false)
			phase = "Intermission"
			phaseTimer = 25.0
			rollVoteOptions()
			for idx, p in ipairs(Players:GetPlayers()) do
				teleportPlayerToLobby(p, idx)
			end
			broadcastMatchState()
		end
	elseif command == "SetShopping" then
		local isOpen = (arg == "open")
		if isOpen then
			playersShopping[player.UserId] = true
		else
			playersShopping[player.UserId] = nil
		end
		if phase == "Intermission" and #Players:GetPlayers() <= 1 then
			broadcastMatchState()
		end
	elseif command == "ToggleAFK" then
		local nextAfk = not (afkBenchedUsers[player.UserId] == true)
		afkBenchedUsers[player.UserId] = if nextAfk then true else nil
		broadcastMatchState()
	elseif command == "ReadyNextShift" then
		if phase ~= "Podium" then
			return
		end
		podiumReadyUsers[player.UserId] = true
		local readyCount, totalHumans = countPodiumReady()
		if totalHumans <= 1 then
			applyWinningVoteOrCurrent()
			local total = #Players:GetPlayers() + BotRunnerService.getDesiredBotCount(#Players:GetPlayers())
			startShift(total <= 1)
		elseif readyCount >= math.ceil(totalHumans * 0.5) then
			phase = "Intermission"
			phaseTimer = 3.0
			rollVoteOptions()
			broadcastMatchState()
		else
			broadcastMatchState()
		end
	end
end

function MatchManager.init()
	bindPhysicalVotePads()
	rollVoteOptions()
	AIService.setLobbyIdleMode()

	ShopService.bindBotFillCallbacks(BotRunnerService.isBotFillEnabled, function(enabled: boolean)
		BotRunnerService.setBotFillEnabled(enabled, 8)
	end)

	ObjectiveService.setOnRacerEscaped(function(racer, rank)
		if racer.player then
			DataService.advanceOnboarding(racer.player, 4, "CompletedFirstEscape")
			TelemetryService.logShiftFunnelStep(racer.player, currentMatchSessionId, 3, "EscapedOffice")

			local prof = DataService.getProfile(racer.player)
			Remotes.Reliable("PlayerAnimEvent"):FireAllClients(racer.userId, prof.equipped.victoryId, 2.5)
		end

		if phase == "SoloTrial" then
			finishShiftAndShowPodium()
			return
		end

		-- 1st Place crossing triggers the 25s "Last Elevator Closing!" countdown!
		if rank == 1 and lastElevatorLeft == nil then
			lastElevatorLeft = GameConfig.LastElevatorCutoffSec
			local loc = Localization.getTable("en")
			local locZh = Localization.getTable("zh-HK")
			Remotes.Reliable("SabotageFeed"):FireAllClients({
				message = Localization.format(loc.toasts.lastElevator, racer.displayName),
				messageZh = Localization.format(locZh.toasts.lastElevator, racer.displayName),
				actorUserId = racer.userId,
				bucksAwarded = 0,
			})
		end

		if lastElevatorLeft and lastElevatorLeft <= 2.0 then
			-- Mark eligible for Photo Finish superlative
			racer.escapeTimeSec = currentLevel.hardCapSec - 1.0
		end

		broadcastMatchState()
		if checkAllActiveEscaped() then
			finishShiftAndShowPodium()
		end
	end)

	-- Startup & Mid-Round Joiner Handling (covers Studio Play F5 pre-existing LocalPlayer + live joiners!)
	local function handleCharacterSpawned(player: Player)
		task.wait(0.15)
		if not player.Parent then
			return
		end
		local activeEntry = ObjectiveService.getRacer(player)
		if activeEntry and not activeEntry.escaped then
			local scootZ = if activeEntry.seatedIntroLeft > 0 or activeEntry.detentionPhase == "deskLecture"
				then activeEntry.seatZ
				else (if activeEntry.seatYaw == math.pi then activeEntry.seatZ - 1.2 else activeEntry.seatZ + 1.2)
			ObjectiveService.teleportRacer(activeEntry, activeEntry.seatX, 3.0, scootZ, activeEntry.seatYaw)
			ObjectiveService.recomputeMobility(activeEntry)
			ObjectiveService.syncAssignmentToClient(activeEntry)
			local tieHex = DataService.getEquippedTieHex(player)
			AvatarDressService.applyRaceDressCode(player, activeEntry.seatId, tieHex, function()
				local liveEntry = ObjectiveService.getRacer(player)
				if liveEntry and not liveEntry.escaped then
					ObjectiveService.recomputeMobility(liveEntry)
					ObjectiveService.syncAssignmentToClient(liveEntry)
				end
			end)
		else
			local idx = table.find(Players:GetPlayers(), player) or #Players:GetPlayers()
			teleportPlayerToLobby(player, math.max(1, idx))
		end
	end

	local function setupPlayer(player: Player)
		player.CharacterAdded:Connect(function()
			handleCharacterSpawned(player)
		end)
		if player.Character then
			task.spawn(handleCharacterSpawned, player)
		end

		task.delay(0.5, function()
			if not player.Parent then
				return
			end
			broadcastMatchState()
			SabotageService.syncWorldProps()
			ShopService.syncToClient(player)

			-- Seamless Solo -> Multiplayer 20s Handoff when Player 2 joins!
			if (phase == "SoloTrial" or (phase == "Racing" and #Players:GetPlayers() == 2 and soloHandoffLeft == nil)) then
				local humanRacers = 0
				for _, r in pairs(ObjectiveService.getRacers()) do
					if not r.isBot then
						humanRacers += 1
					end
				end
				if humanRacers <= 1 and #Players:GetPlayers() >= 2 and soloHandoffLeft == nil then
					soloHandoffLeft = GameConfig.SoloHandoffGraceSec
					local loc = Localization.getTable("en")
					local locZh = Localization.getTable("zh-HK")
					Remotes.Reliable("SabotageFeed"):FireAllClients({
						message = loc.toasts.soloJoiner,
						messageZh = locZh.toasts.soloJoiner,
						actorUserId = 0,
						bucksAwarded = 0,
					})
				end
			elseif (phase == "Racing" or phase == "SeatedIntro") and ObjectiveService.getRacer(player) == nil then
				prioritySpectatorQueue[player.UserId] = true
			end
		end)
	end

	Players.PlayerAdded:Connect(setupPlayer)
	for _, existingPlayer in ipairs(Players:GetPlayers()) do
		setupPlayer(existingPlayer)
	end

	-- Clean Mid-Round Disconnect Handling + Detention-Quit KPI Telemetry (Audit Fix C1)
	Players.PlayerRemoving:Connect(function(player)
		playerVotes[player.UserId] = nil
		prioritySpectatorQueue[player.UserId] = nil
		afkBenchedUsers[player.UserId] = nil
		playersShopping[player.UserId] = nil
		podiumReadyUsers[player.UserId] = nil

		local activeRacer = ObjectiveService.getRacer(player)
		if activeRacer and not activeRacer.escaped and (phase == "Racing" or phase == "SeatedIntro") then
			if activeRacer.detentionLeft > 0 or activeRacer.socialHoldLeft > 0 then
				TelemetryService.logShiftFunnelStep(player, currentMatchSessionId, 6, "MidRoundQuit_DuringDetention")
			else
				TelemetryService.logShiftFunnelStep(player, currentMatchSessionId, 5, "MidRoundQuit_Normal")
			end
		end

		local droppedPickupId = ObjectiveService.removeRacerOnDisconnect(player)
		SabotageService.returnDroppedItem(droppedPickupId)
		AIService.releaseDisconnectedPlayer(player.UserId)

		if (phase == "Racing" or phase == "SoloTrial") and checkAllActiveEscaped() then
			finishShiftAndShowPodium()
		end
	end)

	-- Fixed 15Hz AI Tick + 60Hz Bot Locomotion + Heartbeat Match Loop
	local aiAccum = 0.0
	local stateBroadcastAccum = 0.0

	RunService.Heartbeat:Connect(function(rawDt)
		local dt = math.min(0.08, rawDt)

		aiAccum += dt
		local aiStepDt = 1.0 / GameConfig.AiTickHz
		if aiAccum >= aiStepDt then
			AIService.step(aiAccum, matchClockSec)
			aiAccum = 0.0
		end

		BotRunnerService.step(dt, phase)

		stateBroadcastAccum += dt
		local shouldSyncClock = stateBroadcastAccum >= 0.5
		if shouldSyncClock then
			stateBroadcastAccum = 0.0
			-- Safety net: rescue any Lobby/Spectator player if they ever dip below floor Y = -2.0
			for idx, p in ipairs(Players:GetPlayers()) do
				local char = p.Character
				local hrp = if char then char:FindFirstChild("HumanoidRootPart") else nil
				if hrp and hrp:IsA("BasePart") and hrp.Position.Y < -2.0 then
					local activeRacer = ObjectiveService.getRacer(p)
					if activeRacer and not activeRacer.escaped then
						ObjectiveService.teleportRacer(activeRacer, activeRacer.seatX, 3.0, activeRacer.seatZ, activeRacer.seatYaw)
					else
						teleportPlayerToLobby(p, idx)
					end
				end
			end
		end

		local playerCount = #Players:GetPlayers()
		local desiredBots = BotRunnerService.getDesiredBotCount(playerCount)
		local totalParticipants = playerCount + desiredBots
		if totalParticipants == 0 then
			return
		end

		local fastSoak = BotRunnerService.isFastIntermission()

		if phase == "Intermission" then
			-- 12s comfortable Break Room window for solo players (auto-paused while shopping in PAYCHECK.EXE!)
			local capWait = if fastSoak then 1.5 elseif playerCount <= 1 then 12.0 else phaseTimer
			if phaseTimer > capWait then
				phaseTimer = capWait
			end
			if isSoloPlayerShopping() then
				phaseTimer = math.max(phaseTimer, 6.0)
			else
				phaseTimer -= dt
			end
			if phaseTimer <= 0 then
				if playerCount <= 1 then
					if playerCount == 0 then
						-- Headless 8-bot soak cycles Mon->Fri deterministically (with occasional chaos mutators!)
						currentLevel = LevelsConfig.List[currentDayIndex]
						if currentDayIndex == 4 or math.random() < 0.30 then
							local mutPool = { "standard", "mugMayhem", "nightShift", "crunchTime", "overtimePanic" }
							currentMutator = LevelsConfig.Mutators[mutPool[math.random(1, #mutPool)]]
						else
							currentMutator = LevelsConfig.Mutators.standard
						end
					else
						applyWinningVoteOrCurrent()
					end
					startShift(totalParticipants == 1)
				else
					phase = "Voting"
					phaseTimer = if fastSoak then 2.0 else GameConfig.VotingSec
					rollVoteOptions()
					broadcastMatchState()
				end
			elseif shouldSyncClock then
				broadcastMatchState()
			end
		elseif phase == "Voting" then
			phaseTimer -= dt
			if phaseTimer <= 0 then
				applyWinningVoteOrCurrent()
				startShift(totalParticipants == 1)
			elseif shouldSyncClock then
				broadcastMatchState()
			end
		elseif phase == "SeatedIntro" then
			phaseTimer -= dt
			ObjectiveService.stepRacers(dt, 0)
			if phaseTimer <= 0 then
				local activeCount = 0
				for _, _ in pairs(ObjectiveService.getRacers()) do
					activeCount += 1
				end
				phase = if activeCount <= 1 then "SoloTrial" else "Racing"
				ObjectiveService.syncAllAssignments()
				broadcastMatchState()
			end
		elseif phase == "Racing" or phase == "SoloTrial" then
			matchClockSec += dt
			ObjectiveService.stepRacers(dt, matchClockSec)
			SabotageService.step(dt)

			-- Friday 8s scheduled Blackout
			if currentLevel.blackoutAt and matchClockSec >= currentLevel.blackoutAt then
				SabotageService.triggerPermanentBlackout()
			end

			-- Solo -> Multiplayer Handoff countdown
			if soloHandoffLeft ~= nil then
				soloHandoffLeft -= dt
				if soloHandoffLeft <= 0 then
					soloHandoffLeft = nil
					ObjectiveService.clearRacers()
					AIService.setLobbyIdleMode()
					phase = "Voting"
					phaseTimer = GameConfig.VotingSec
					for idx, p in ipairs(Players:GetPlayers()) do
						teleportPlayerToLobby(p, idx)
					end
					rollVoteOptions()
					broadcastMatchState()
					return
				end
			end

			-- 25s Last Elevator Cutoff
			if lastElevatorLeft ~= nil then
				lastElevatorLeft -= dt
				if lastElevatorLeft <= 0 then
					finishShiftAndShowPodium()
					return
				end
			end

			-- Hard Overtime Cutoff (90s Mon-Tue / 120s Wed-Fri, Audit Fix A6)
			local remHard = currentLevel.hardCapSec - matchClockSec
			if not overtimeWarnTriggered and remHard <= GameConfig.OvertimeWarningSec then
				overtimeWarnTriggered = true
				local loc = Localization.getTable("en")
				local locZh = Localization.getTable("zh-HK")
				Remotes.Reliable("SabotageFeed"):FireAllClients({
					message = loc.toasts.overtimeWarn,
					messageZh = locZh.toasts.overtimeWarn,
					actorUserId = 0,
					bucksAwarded = 0,
				})
			end
			if remHard <= 0 then
				finishShiftAndShowPodium()
				return
			end

			if shouldSyncClock then
				broadcastMatchState()
			end
		elseif phase == "Podium" then
			phaseTimer -= dt
			if phaseTimer <= 0 then
				phase = "Intermission"
				phaseTimer = if fastSoak then 1.5 else GameConfig.IntermissionSec
				rollVoteOptions()
				broadcastMatchState()
			elseif shouldSyncClock then
				broadcastMatchState()
			end
		end
	end)
end

return table.freeze(MatchManager)
