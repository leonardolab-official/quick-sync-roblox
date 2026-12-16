--!strict
--[[
	ClientState.luau
	Reactive client-side state store shared cleanly across all 7 client controllers.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local InteractPriority = require(Shared.Core.InteractPriority)
local LevelsConfig = require(Shared.Config.LevelsConfig)
local Localization = require(Shared.Core.Localization)

export type InterpolatedNpc = {
	numId: number,
	x: number,
	z: number,
	angle: number,
	targetX: number,
	targetZ: number,
	targetAngle: number,
	stateCode: number,
	flags: number,
	walkPhase: number,
	lastSeenAt: number,
}

local ClientState = {
	locale = Localization.detectLocale(nil),

	phase = "Intermission",
	dayId = "mon",
	dayNameEn = "Monday",
	dayNameZh = "星期一",
	headlineEn = "Clean Break",
	headlineZh = "打卡閃人",
	mutatorId = "standard",
	mutatorNameEn = "Standard Shift",
	mutatorNameZh = "正常收工",

	clockSec = 0.0,
	phaseTimer = 15.0,
	hardCapSec = 90.0,
	goldSec = 16.0,
	lastElevatorLeft = nil :: number?,

	lightsOut = false,
	permanentBlackout = false,
	blindsDown = false,
	blindsLeft = 0.0,
	blindsLockedLeft = 0.0,

	radioLeft = 0.0,
	radioX = 0.0,
	radioZ = 0.0,

	-- Local Racer State
	isActiveRacer = false,
	isEscaped = false,
	escapeRank = nil :: number?,
	seatId = nil :: number?,
	seatX = 39.0,
	seatZ = 69.2,
	assignedStation = nil :: LevelsConfig.ObjectiveStation?,
	objectiveDone = false,
	heldItemId = nil :: string?,
	ftueGuided = true,

	isCrouched = false,
	detentionLeft = 0.0,
	detentionTotal = 4.3,
	inDeskLecture = false,
	socialHoldLeft = 0.0,
	socialHoldTotal = 2.5,
	stunLeft = 0.0,
	stunTotal = 1.6,
	stickySlowLeft = 0.0,
	stickySlowTotal = 3.5,
	shieldLeft = 0.0,
	shieldTotal = 2.5,

	-- Live Match & Lobby UX Counters
	escapedCount = 0,
	totalRacers = 0,
	podiumReadyCount = 0,
	podiumTotalHumans = 1,
	shoppingPaused = false,
	isAfkBenched = false,

	-- Local Preferences & Modal Flags
	audioMuted = false,
	howToOpen = false,
	minimapCollapsed = false,

	-- Replicated World Sandbox
	propCooldowns = {} :: { [string]: number },
	availablePickups = {} :: { [string]: boolean },
	waterPuddle = nil :: any,
	coffeeSpills = {} :: { any },

	-- Live Interpolated NPC Map (keyed by wire numId)
	npcs = {} :: { [number]: InterpolatedNpc },

	-- Local UI & Input Derived State
	currentPrompt = nil :: InteractPriority.PromptCandidate?,
	spotTension = 0.0, -- 0..1 tension for camera trauma shake & red vignette
	spectateMode = "overview" :: "overview" | "follow" | "practice",
	spectateTargetIndex = 1,

	-- Win95 Paycheck Shop, Cubicle Decor, VIP Passes & Chaos Host State
	shop = {
		paycheckBucks = 450,
		ownedItems = {
			tie_classic_navy = true,
			skin_default = true,
			decor_none = true,
			vic_wave = true,
		} :: { [string]: boolean },
		equipped = {
			tieId = "tie_classic_navy",
			throwableSkinId = "skin_default",
			cubicleDecorId = "decor_none",
			victoryId = "vic_wave",
		},
		ownedPasses = {} :: { [string]: boolean },
		canHostChaos = false,
		canManageBots = false,
		botFillEnabled = false,
		queuedMutatorId = nil :: string?,
	},
	shopWindowOpen = false,
	shopStatusMessage = "" :: string,
	podiumDismissed = false,

	-- Daily/Weekly Shift Challenges & Roblox BadgeService Milestones
	challenges = {
		dayBucket = math.floor(os.time() / 86400),
		weekBucket = math.floor(os.time() / 604800),
		dailyProgress = {} :: { [string]: number },
		dailyClaimed = {} :: { [string]: boolean },
		weeklyProgress = {} :: { [string]: number },
		weeklyClaimed = {} :: { [string]: boolean },
		earnedBadges = {} :: { [string]: boolean },
	},

	-- Active Toast / Feed Queue
	latestToast = "" :: string,
	latestToastExpiresAt = 0.0,
}

function ClientState.pushToast(msg: string, durSec: number?)
	ClientState.latestToast = msg
	ClientState.latestToastExpiresAt = os.clock() + (durSec or 3.0)
end

return ClientState
