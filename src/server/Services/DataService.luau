--!strict
--[[
	DataService.luau
	Resilient player profile, wardrobe/cubicle inventory, Gamepass cache,
	OrderedDataStore record saver, +15% Friend Bonus & 2x VIP Executive multiplier,
	and AnalyticsService Economy/Onboarding hooks.
]]

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local ChallengesConfig = require(Shared.Config.ChallengesConfig)
local GameConfig = require(Shared.Config.GameConfig)
local ShopConfig = require(Shared.Config.ShopConfig)

local LeaderboardService = require(script.Parent.LeaderboardService)
local TelemetryService = require(script.Parent.TelemetryService)

export type EquippedCosmetics = {
	tieId: string,
	throwableSkinId: string,
	cubicleDecorId: string,
	victoryId: string,
}

export type ChallengeProfileData = {
	dayBucket: number,
	weekBucket: number,
	dailyProgress: { [string]: number },
	dailyClaimed: { [string]: boolean },
	weeklyProgress: { [string]: number },
	weeklyClaimed: { [string]: boolean },
}

export type PlayerProfile = {
	schemaVersion: number,
	paycheckBucks: number,
	matchesPlayed: number,
	wins: number,
	onboardingStep: number,
	lastFirstEscapeDayBucket: number,
	bestTimes: { [string]: number }, -- dayId -> fastest seconds
	ownedItems: { [string]: boolean },
	equipped: EquippedCosmetics,
	ownedPasses: { [string]: boolean },
	earnedBadges: { [string]: boolean },
	challenges: ChallengeProfileData,
}

local PROFILE_STORE_NAME = "QuickSync_Profiles_v3"
local RECORD_BOARD_PREFIX = "QuickSync_FastestTenths_"
local DAILY_FIRST_ESCAPE_BONUS = 150

local DataService = {}
local profiles: { [number]: PlayerProfile } = {}
local profileStore: DataStore? = nil

local function makeDefaultOwned(): { [string]: boolean }
	local owned: { [string]: boolean } = {}
	for _, item in ipairs(ShopConfig.Items) do
		if item.priceBucks == 0 and item.requiresPassId == nil then
			owned[item.id] = true
		end
	end
	return owned
end

local function makeDefaultProfile(): PlayerProfile
	return {
		schemaVersion = 5,
		paycheckBucks = 450, -- Starter Paycheck so new hires can test Ties, Skins, Desk Decor & Victory Poses right away!
		matchesPlayed = 0,
		wins = 0,
		onboardingStep = 0,
		lastFirstEscapeDayBucket = 0,
		bestTimes = {},
		ownedItems = makeDefaultOwned(),
		equipped = {
			tieId = ShopConfig.Defaults.tieId,
			throwableSkinId = ShopConfig.Defaults.throwableSkinId,
			cubicleDecorId = ShopConfig.Defaults.cubicleDecorId,
			victoryId = ShopConfig.Defaults.victoryId,
		},
		ownedPasses = {},
		earnedBadges = {},
		challenges = {
			dayBucket = ChallengesConfig.getDayBucket(),
			weekBucket = ChallengesConfig.getWeekBucket(),
			dailyProgress = {},
			dailyClaimed = {},
			weeklyProgress = {},
			weeklyClaimed = {},
		},
	}
end

function DataService.init()
	local ok, store = pcall(function()
		return DataStoreService:GetDataStore(PROFILE_STORE_NAME)
	end)
	if ok then
		profileStore = store
	end

	Players.PlayerAdded:Connect(function(player)
		local prof = DataService.loadProfile(player)
		prof.onboardingStep = TelemetryService.logOnboardingStep(player, 1, "JoinedBreakRoom", prof.onboardingStep)
	end)
	Players.PlayerRemoving:Connect(function(player)
		DataService.saveAndRelease(player)
		TelemetryService.cleanupPlayer(player.UserId)
	end)
	for _, p in ipairs(Players:GetPlayers()) do
		task.spawn(function()
			local prof = DataService.loadProfile(p)
			prof.onboardingStep = TelemetryService.logOnboardingStep(p, 1, "JoinedBreakRoom", prof.onboardingStep)
		end)
	end

	game:BindToClose(function()
		if RunService:IsStudio() then
			return
		end
		for _, p in ipairs(Players:GetPlayers()) do
			DataService.saveAndRelease(p)
		end
	end)
end

function DataService.loadProfile(player: Player): PlayerProfile
	if profiles[player.UserId] then
		return profiles[player.UserId]
	end

	local data = makeDefaultProfile()
	if profileStore then
		local ok, loaded = pcall(function()
			return profileStore:GetAsync(`u_{player.UserId}`)
		end)
		if ok and typeof(loaded) == "table" then
			local loadedSchema = tonumber(loaded.schemaVersion) or 1
			data.paycheckBucks = tonumber(loaded.paycheckBucks) or data.paycheckBucks
			data.matchesPlayed = tonumber(loaded.matchesPlayed) or 0
			data.wins = tonumber(loaded.wins) or 0
			data.onboardingStep = tonumber(loaded.onboardingStep) or 0
			data.lastFirstEscapeDayBucket = tonumber(loaded.lastFirstEscapeDayBucket) or 0
			if loadedSchema < 5 and data.matchesPlayed == 0 and data.paycheckBucks < 450 then
				data.paycheckBucks = 450
			end

			if typeof(loaded.bestTimes) == "table" then
				for k, v in pairs(loaded.bestTimes) do
					if typeof(k) == "string" and typeof(v) == "number" then
						data.bestTimes[k] = v
					end
				end
			end
			if typeof(loaded.ownedItems) == "table" then
				for k, v in pairs(loaded.ownedItems) do
					if typeof(k) == "string" and v == true then
						data.ownedItems[k] = true
					end
				end
			end
			if typeof(loaded.equipped) == "table" then
				local eq = loaded.equipped
				if typeof(eq.tieId) == "string" and ShopConfig.ItemById[eq.tieId] then
					data.equipped.tieId = eq.tieId
				end
				if typeof(eq.throwableSkinId) == "string" and ShopConfig.ItemById[eq.throwableSkinId] then
					data.equipped.throwableSkinId = eq.throwableSkinId
				end
				if typeof(eq.cubicleDecorId) == "string" and ShopConfig.ItemById[eq.cubicleDecorId] then
					data.equipped.cubicleDecorId = eq.cubicleDecorId
				end
				if typeof(eq.victoryId) == "string" and ShopConfig.ItemById[eq.victoryId] then
					data.equipped.victoryId = eq.victoryId
				end
			end
			if typeof(loaded.ownedPasses) == "table" then
				for k, v in pairs(loaded.ownedPasses) do
					if typeof(k) == "string" and v == true then
						data.ownedPasses[k] = true
					end
				end
			end
			if typeof(loaded.earnedBadges) == "table" then
				for k, v in pairs(loaded.earnedBadges) do
					if typeof(k) == "string" and v == true then
						data.earnedBadges[k] = true
					end
				end
			end
			if typeof(loaded.challenges) == "table" then
				local ch = loaded.challenges
				local nowDay = ChallengesConfig.getDayBucket()
				local nowWeek = ChallengesConfig.getWeekBucket()
				if tonumber(ch.dayBucket) == nowDay then
					if typeof(ch.dailyProgress) == "table" then
						for k, v in pairs(ch.dailyProgress) do
							if typeof(k) == "string" and typeof(v) == "number" then
								data.challenges.dailyProgress[k] = v
							end
						end
					end
					if typeof(ch.dailyClaimed) == "table" then
						for k, v in pairs(ch.dailyClaimed) do
							if typeof(k) == "string" and v == true then
								data.challenges.dailyClaimed[k] = true
							end
						end
					end
				end
				if tonumber(ch.weekBucket) == nowWeek then
					if typeof(ch.weeklyProgress) == "table" then
						for k, v in pairs(ch.weeklyProgress) do
							if typeof(k) == "string" and typeof(v) == "number" then
								data.challenges.weeklyProgress[k] = v
							end
						end
					end
					if typeof(ch.weeklyClaimed) == "table" then
						for k, v in pairs(ch.weeklyClaimed) do
							if typeof(k) == "string" and v == true then
								data.challenges.weeklyClaimed[k] = true
							end
						end
					end
				end
			end
		end
	end

	profiles[player.UserId] = data
	DataService.syncLeaderstats(player, data)
	return data
end

function DataService.getProfile(player: Player): PlayerProfile
	return profiles[player.UserId] or DataService.loadProfile(player)
end

function DataService.getEquippedTieHex(player: Player): string
	local prof = DataService.getProfile(player)
	local item = ShopConfig.ItemById[prof.equipped.tieId]
	return if item then item.previewHex else "#1A3A6B"
end

function DataService.getEquippedThrowableSkinHex(player: Player): string
	local prof = DataService.getProfile(player)
	local item = ShopConfig.ItemById[prof.equipped.throwableSkinId]
	return if item then item.previewHex else "#F7F5EE"
end

function DataService.isFtueGuided(player: Player): boolean
	local prof = DataService.getProfile(player)
	return prof.matchesPlayed < GameConfig.FtueGuidedMatchesCount
end

function DataService.advanceOnboarding(player: Player, stepNumber: number, stepName: string)
	local prof = DataService.getProfile(player)
	prof.onboardingStep = TelemetryService.logOnboardingStep(player, stepNumber, stepName, prof.onboardingStep)
end

function DataService.hasFriendInServer(player: Player): boolean
	for _, other in ipairs(Players:GetPlayers()) do
		if other ~= player then
			local ok, isFriend = pcall(function()
				return player:IsFriendsWith(other.UserId)
			end)
			if ok and isFriend then
				return true
			end
		end
	end
	return false
end

--[[
	Awards Paycheck Bucks applying BOTH:
	- +15% "Play With Coworkers" Friend Bonus
	- 2.0x VIP Executive Gamepass Multiplier
	Logs AnalyticsService Economy Source automatically.
]]
function DataService.awardPaycheck(player: Player, rawAmount: number, transactionType: string?, sku: string?): number
	local prof = DataService.getProfile(player)
	local mul = if DataService.hasFriendInServer(player) then GameConfig.FriendCoworkerMultiplier else 1.0
	if prof.ownedPasses["vip_executive"] == true then
		mul *= 2.0
	end

	local finalAmount = math.max(0, math.round(rawAmount * mul))
	prof.paycheckBucks += finalAmount
	DataService.syncLeaderstats(player, prof)

	TelemetryService.logEconomySource(
		player,
		finalAmount,
		prof.paycheckBucks,
		transactionType or "ShiftPayout",
		sku or "StandardShift"
	)
	return finalAmount
end

function DataService.tryClaimDailyFirstEscapeBonus(player: Player): number
	local prof = DataService.getProfile(player)
	local today = ChallengesConfig.getDayBucket()
	if prof.lastFirstEscapeDayBucket == today then
		return 0
	end
	prof.lastFirstEscapeDayBucket = today
	return DataService.awardPaycheck(player, DAILY_FIRST_ESCAPE_BONUS, "DailyFirstEscape", `day_{today}`)
end

function DataService.trySpendPaycheck(player: Player, cost: number, itemSku: string): boolean
	local prof = DataService.getProfile(player)
	if cost < 0 or prof.paycheckBucks < cost then
		return false
	end
	prof.paycheckBucks -= cost
	DataService.syncLeaderstats(player, prof)
	TelemetryService.logEconomySink(player, cost, prof.paycheckBucks, "CosmeticPurchase", itemSku)
	return true
end

function DataService.recordMatchResult(
	player: Player,
	dayId: string,
	escaped: boolean,
	elapsedSec: number?,
	isFirstPlace: boolean
)
	local prof = DataService.getProfile(player)
	prof.matchesPlayed += 1
	if isFirstPlace then
		prof.wins += 1
	end

	if escaped and elapsedSec and elapsedSec > 0 then
		-- Immediately update the Break Room CRT Leaderboard screen!
		LeaderboardService.recordLiveEscape(player, dayId, elapsedSec)

		local prev = prof.bestTimes[dayId]
		if prev == nil or elapsedSec < prev then
			prof.bestTimes[dayId] = elapsedSec
			task.spawn(function()
				local tenths = math.max(1, math.round(elapsedSec * 10))
				pcall(function()
					local ods = DataStoreService:GetOrderedDataStore(`{RECORD_BOARD_PREFIX}{dayId}`)
					ods:UpdateAsync(`u_{player.UserId}`, function(oldVal)
						if oldVal == nil or tenths < oldVal then
							return tenths
						end
						return nil
					end)
				end)
			end)
		end
	end

	DataService.syncLeaderstats(player, prof)
end

function DataService.syncLeaderstats(player: Player, prof: PlayerProfile)
	local ls = player:FindFirstChild("leaderstats")
	if not ls then
		local folder = Instance.new("Folder")
		folder.Name = "leaderstats"

		local bucks = Instance.new("IntValue")
		bucks.Name = "Paycheck $"
		bucks.Parent = folder

		local wins = Instance.new("IntValue")
		wins.Name = "1st Escapes"
		wins.Parent = folder

		folder.Parent = player
		ls = folder
	end

	local bucksVal = ls:FindFirstChild("Paycheck $")
	if bucksVal and bucksVal:IsA("IntValue") then
		bucksVal.Value = prof.paycheckBucks
	end
	local winsVal = ls:FindFirstChild("1st Escapes")
	if winsVal and winsVal:IsA("IntValue") then
		winsVal.Value = prof.wins
	end
end

function DataService.saveAndRelease(player: Player)
	local prof = profiles[player.UserId]
	if not prof then
		return
	end
	profiles[player.UserId] = nil

	if profileStore then
		pcall(function()
			profileStore:SetAsync(`u_{player.UserId}`, prof)
		end)
	end
end

return table.freeze(DataService)
