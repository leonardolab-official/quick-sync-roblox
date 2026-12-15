--!strict
--[[
	ChallengeBadgeService.luau
	Server-authoritative UTC Daily Shift Challenges, Weekly Overtime Contracts,
	and Roblox BadgeService Milestone Awards (with 1-time Paycheck $ bonuses).
	- Automatically rolls over Daily/Weekly buckets at UTC boundaries.
	- Guarded with pcall around BadgeService:UserHasBadgeAsync / AwardBadge so
	  unpublished Roblox Studio playtests work with zero console errors!
]]

local BadgeService = game:GetService("BadgeService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local ChallengesConfig = require(Shared.Config.ChallengesConfig)
local LevelsConfig = require(Shared.Config.LevelsConfig)
local Remotes = require(Shared.Core.Remotes)

local DataService = require(script.Parent.DataService)
local ShopService = require(script.Parent.ShopService)
local TelemetryService = require(script.Parent.TelemetryService)

export type ShiftResultPayload = {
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

export type BannerPayload = {
	kind: "badge" | "challengeReady" | "claimed",
	id: string,
	bucks: number,
}

local ChallengeBadgeService = {}

local function ensureCurrentBuckets(prof: DataService.PlayerProfile): (number, number)
	local nowDay = ChallengesConfig.getDayBucket()
	local nowWeek = ChallengesConfig.getWeekBucket()
	local ch = prof.challenges

	if ch.dayBucket ~= nowDay then
		ch.dayBucket = nowDay
		table.clear(ch.dailyProgress)
		table.clear(ch.dailyClaimed)
	end
	if ch.weekBucket ~= nowWeek then
		ch.weekBucket = nowWeek
		table.clear(ch.weeklyProgress)
		table.clear(ch.weeklyClaimed)
	end

	return nowDay, nowWeek
end

function ChallengeBadgeService.syncToClient(player: Player, banner: BannerPayload?)
	if not player.Parent then
		return
	end
	local prof = DataService.getProfile(player)
	local dayB, weekB = ensureCurrentBuckets(prof)

	Remotes.Reliable("ChallengeStateSync"):FireClient(player, {
		dayBucket = dayB,
		weekBucket = weekB,
		dailyProgress = prof.challenges.dailyProgress,
		dailyClaimed = prof.challenges.dailyClaimed,
		weeklyProgress = prof.challenges.weeklyProgress,
		weeklyClaimed = prof.challenges.weeklyClaimed,
		earnedBadges = prof.earnedBadges,
		banner = banner,
	})
end

function ChallengeBadgeService.unlockBadge(player: Player, badgeKey: string)
	local def = ChallengesConfig.BadgeById[badgeKey]
	if not def then
		return
	end
	local prof = DataService.getProfile(player)
	if prof.earnedBadges[def.id] == true then
		return
	end

	prof.earnedBadges[def.id] = true

	-- Award official Roblox Badge when published badgeId > 0 and real UserId > 0
	if def.badgeId > 0 and player.UserId > 0 then
		task.spawn(function()
			pcall(function()
				BadgeService:AwardBadge(player.UserId, def.badgeId)
			end)
		end)
	end

	local earned = DataService.awardPaycheck(player, def.bonusBucks, "BadgeMilestone", def.id)
	TelemetryService.logCustomBalanceEvent(player, "BadgeUnlocked", 1, def.id)
	ShopService.syncToClient(player)
	ChallengeBadgeService.syncToClient(player, {
		kind = "badge",
		id = def.id,
		bucks = earned,
	})
end

function ChallengeBadgeService.recordStat(player: Player, statKey: string, amount: number)
	if amount <= 0 then
		return
	end
	local prof = DataService.getProfile(player)
	local dayB, weekB = ensureCurrentBuckets(prof)

	if statKey == "blindsided_rivals" then
		ChallengeBadgeService.unlockBadge(player, "badge_blindsided")
	end

	local newlyReadyBanner: BannerPayload? = nil
	local dirty = false

	for _, ch in ipairs(ChallengesConfig.getActiveDailyChallenges(dayB)) do
		if ch.statKey == statKey and not prof.challenges.dailyClaimed[ch.id] then
			local prev = prof.challenges.dailyProgress[ch.id] or 0
			if prev < ch.target then
				local nextVal = math.min(ch.target, prev + amount)
				prof.challenges.dailyProgress[ch.id] = nextVal
				dirty = true
				if nextVal >= ch.target then
					newlyReadyBanner = { kind = "challengeReady", id = ch.id, bucks = ch.rewardBucks }
				end
			end
		end
	end

	for _, ch in ipairs(ChallengesConfig.getActiveWeeklyChallenges(weekB)) do
		if ch.statKey == statKey and not prof.challenges.weeklyClaimed[ch.id] then
			local prev = prof.challenges.weeklyProgress[ch.id] or 0
			if prev < ch.target then
				local nextVal = math.min(ch.target, prev + amount)
				prof.challenges.weeklyProgress[ch.id] = nextVal
				dirty = true
				if nextVal >= ch.target and not newlyReadyBanner then
					newlyReadyBanner = { kind = "challengeReady", id = ch.id, bucks = ch.rewardBucks }
				end
			end
		end
	end

	if dirty then
		ChallengeBadgeService.syncToClient(player, newlyReadyBanner)
	end
end

function ChallengeBadgeService.onShiftCompleted(player: Player, summary: ShiftResultPayload)
	local prof = DataService.getProfile(player)
	ensureCurrentBuckets(prof)

	if summary.creditedSabotages >= 2 then
		ChallengeBadgeService.unlockBadge(player, "badge_blindsided")
	end

	if summary.escaped then
		ChallengeBadgeService.recordStat(player, "escape_shifts", 1)
		ChallengeBadgeService.unlockBadge(player, "badge_first_clockout")

		if summary.timesSpotted == 0 then
			ChallengeBadgeService.recordStat(player, "ghost_escapes", 1)
			ChallengeBadgeService.unlockBadge(player, "badge_ghost_shift")
		end

		if summary.lightsOut or summary.dayId == "fri" then
			ChallengeBadgeService.recordStat(player, "blackout_escapes", 1)
		end

		if summary.dayId == "fri" then
			ChallengeBadgeService.unlockBadge(player, "badge_friday_survivor")
		end

		if summary.rank == 1 and summary.totalRacersCount >= 2 then
			ChallengeBadgeService.recordStat(player, "first_place", 1)
			ChallengeBadgeService.unlockBadge(player, "badge_first_win")
		end

		if summary.timeSec and summary.timeSec <= summary.goldSec then
			ChallengeBadgeService.recordStat(player, "gold_medals", 1)
			ChallengeBadgeService.unlockBadge(player, "badge_gold_rush")
		end

		if summary.timeSec and (summary.hardCapSec - summary.timeSec <= 3.0) then
			ChallengeBadgeService.unlockBadge(player, "badge_photo_finish")
		end

		-- Check 5-Day Workweek Master (recorded escape on all 5 days Mon..Fri!)
		local allFiveDays = true
		for _, lvl in ipairs(LevelsConfig.List) do
			if prof.bestTimes[lvl.id] == nil then
				allFiveDays = false
				break
			end
		end
		if allFiveDays then
			ChallengeBadgeService.unlockBadge(player, "badge_week_master")
		end
	end

	ChallengeBadgeService.syncToClient(player, nil)
end

function ChallengeBadgeService.handleAction(player: Player, actionType: string, challengeId: string)
	local prof = DataService.getProfile(player)
	local dayB, weekB = ensureCurrentBuckets(prof)

	if actionType == "ClaimDaily" then
		local activeSet: { [string]: ChallengesConfig.ChallengeDef } = {}
		for _, c in ipairs(ChallengesConfig.getActiveDailyChallenges(dayB)) do
			activeSet[c.id] = c
		end
		local def = activeSet[challengeId]
		if not def or prof.challenges.dailyClaimed[def.id] then
			return
		end
		if (prof.challenges.dailyProgress[def.id] or 0) < def.target then
			return
		end

		prof.challenges.dailyClaimed[def.id] = true
		local earned = DataService.awardPaycheck(player, def.rewardBucks, "DailyChallenge", def.id)
		TelemetryService.logCustomBalanceEvent(player, "ChallengeClaimed", 1, "daily", def.id)
		ShopService.syncToClient(player)
		ChallengeBadgeService.syncToClient(player, { kind = "claimed", id = def.id, bucks = earned })
	elseif actionType == "ClaimWeekly" then
		local activeSet: { [string]: ChallengesConfig.ChallengeDef } = {}
		for _, c in ipairs(ChallengesConfig.getActiveWeeklyChallenges(weekB)) do
			activeSet[c.id] = c
		end
		local def = activeSet[challengeId]
		if not def or prof.challenges.weeklyClaimed[def.id] then
			return
		end
		if (prof.challenges.weeklyProgress[def.id] or 0) < def.target then
			return
		end

		prof.challenges.weeklyClaimed[def.id] = true
		local earned = DataService.awardPaycheck(player, def.rewardBucks, "WeeklyChallenge", def.id)
		TelemetryService.logCustomBalanceEvent(player, "ChallengeClaimed", 1, "weekly", def.id)
		ShopService.syncToClient(player)
		ChallengeBadgeService.syncToClient(player, { kind = "claimed", id = def.id, bucks = earned })
	end
end

local function syncCloudBadgesOnJoinAsync(player: Player)
	local prof = DataService.getProfile(player)
	if player.UserId > 0 then
		for _, b in ipairs(ChallengesConfig.Badges) do
			if b.badgeId > 0 and not prof.earnedBadges[b.id] then
				local ok, has = pcall(function()
					return BadgeService:UserHasBadgeAsync(player.UserId, b.badgeId)
				end)
				if ok and has then
					prof.earnedBadges[b.id] = true
				end
			end
		end
	end
	if player.Parent then
		ChallengeBadgeService.syncToClient(player, nil)
	end
end

function ChallengeBadgeService.init()
	Players.PlayerAdded:Connect(function(player)
		task.delay(0.9, function()
			if player.Parent then
				syncCloudBadgesOnJoinAsync(player)
			end
		end)
	end)

	for _, p in ipairs(Players:GetPlayers()) do
		task.spawn(syncCloudBadgesOnJoinAsync, p)
	end
end

return table.freeze(ChallengeBadgeService)
