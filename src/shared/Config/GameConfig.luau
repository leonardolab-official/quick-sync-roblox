--!strict
--[[
	GameConfig.luau
	Centralized v2 Production balance constants, physics/collision tags,
	Full Party Chaos guardrails, and network rates for Quick Sync? (Roblox).
]]

local GameConfig = {
	-- World & Floorplan Dimensions (1m ≈ 4.57 studs, including +30% doorway/aisle clearance)
	FloorWidth = 132.0,
	FloorHeight = 88.0,
	LobbyDepth = 38.0, -- Located immediately south/top of the Glass Exit (Z: -38 .. 0)

	-- Wall & Cover Heights (Audit Fixes A1 & A3)
	PerimeterWallHeight = 9.5,
	InteriorWallHeight = 7.2, -- Prevents hiding crouched players under 52° tactical camera
	LowCoverHeight = 3.4, -- Standing R15 (~5.2) visible over top; Crouched R15 (~2.9) concealed
	CartBlockerHeight = 10.0, -- Invisible CanCollide=true, CanQuery=false anti-jump cap

	-- Radii & Navigation
	PlayerRadius = 1.35,
	NpcRadius = 1.40,
	NavStep = 1.0,
	NavClearance = 1.55,

	-- Character Movement Speeds (Studs / sec)
	WalkSpeed = 16.0,
	CrouchSpeed = 10.0,
	StickySlowSpeed = 10.4, -- 65% speed from Soda Can splash
	PuddleSlowSpeed = 9.6, -- 60% speed for upright runners in WC overflow puddle
	CrouchHipHeightOffset = -1.35,

	-- Match Capacity & Lifecycle Timings (Audit Fixes A6, C1, C3)
	MaxActiveRacers = 8,
	RecommendedMaxPlayers = 10, -- 8 active cubicle seats + 2 priority-rotating spectator slots
	IntermissionSec = 15.0,
	VotingSec = 10.0,
	SeatedIntroSec = 3.0, -- 17:59:57 -> 18:00:00 desk typing countdown
	LastElevatorCutoffSec = 25.0, -- Triggered when 1st place crosses South Glass Exit
	OvertimeWarningSec = 15.0, -- Flashing red alarm before hard round cap
	PodiumDurationSec = 12.0,
	AFKThresholdSec = 15.0, -- Idle players flagged AFK so Boss never camps an empty desk
	SoloHandoffGraceSec = 20.0, -- Finish window when Player 2 joins mid-Solo Time Trial

	-- Stealth, Vision & Hearing (Audit Fix B3)
	SpottedGraceSec = 0.22, -- Ping-fairness buffer ("?" -> "!") before locking chase
	TargetStickinessSec = 1.5, -- Hysteresis before swapping equal-priority targets
	BossAntiKiteSwapDist = 10.0, -- Boss swaps immediately if another upright runner sprints within 10 studs
	FootstepHearNormal = 10.0, -- Upright footsteps radius (studs)
	FootstepHearBlackout = 20.0, -- Doubled hearing during Blackout
	WallMuffleFactor = 0.5, -- Halved footstep hearing through tall/interior walls
	BlackoutVisionMultiplier = 0.55,

	-- Cubicle-Teleport "Quick Sync Detention" (Locked Pillar #3 & Audit Fix A4)
	DetentionCatchBeatSec = 0.8, -- Boss turns & pops "Got a minute for a quick sync?!"
	DetentionLectureSec = 3.5, -- Anchored in starting cubicle chair (total 4.3s lock)
	HrDetentionLectureSec = 2.4, -- HR Manager "Policy Review" reset (total 3.2s lock)
	PostDetentionShieldSec = 2.5, -- Translucent stealth + PvP immunity on release
	BossClipboardAnimSec = 1.0, -- "Sent you a calendar invite!" clipboard scribble
	BossPostCatchCooldownSec = 2.5, -- Total catch cooldown after teleporting a victim

	-- Interactive Social Hold (Chatty & Searcher Coworkers)
	SocialHoldDefaultSec = 2.5,
	SocialMashReductionSec = 0.16,
	SocialMashMaxSaveSec = 0.80,
	SocialMashMaxRateHz = 6.0,
	GroupHuddleRadius = 5.5, -- Catches clustered runners within 5.5 studs together
	NpcChatCooldownSec = 7.5,
	AdaAlertCooldownSec = 8.0,
	AdaHighlightSec = 4.0,

	-- Full Party Chaos: Direct-Hit Sabotage & Anti-Grief Guardrails (Locked Pillar #4 & Audit Fixes B3, C4)
	ThrowFlightSec = 0.42, -- Ping-friendly parabolic flight duration
	ThrowArcPeakStuds = 4.8,
	DefaultSplashRadius = 3.8, -- Mug & Soda Can impact splash forgiveness
	StaplerSplashRadius = 2.8, -- Precision head-bonk capsule
	PostHitImmunitySec = 4.0, -- Shimmer i-frames preventing chain-stunlocks
	RoundStartPvpShieldSec = 3.0, -- No PvP hits during opening 3s desk dash
	ExitVestibuleGraceDepth = 6.0, -- Final 6 studs before Exit: splash VFX only, no stun if task done

	MugStumbleSec = 1.6,
	MugSpillDurationSec = 3.0,
	MugSpillRadius = 3.6,
	CanFlinchSec = 0.4,
	CanSlowDurationSec = 3.5,
	StaplerStunSec = 1.1,
	PuddleSlipStunSec = 1.0,

	BlindsDurationSec = 12.0,
	BlindsMinClosedLockSec = 2.5, -- Minimum closed window before a rival can sabotage-open them
	BlindsRecloseCooldownSec = 14.0,
	BlindsidedCreditWindowSec = 4.0,

	PowerCutDurationSec = 10.0,
	PowerSwitchCooldownSec = 25.0,
	ToiletFloodDurationSec = 14.0,
	ToiletFloodMaxRadius = 10.5,
	ToiletCooldownSec = 20.0,
	FixedPropCooldownSec = 12.0,

	-- Economy, FTUE & Social Bonuses (Audit Fixes C2, C4, C5)
	MaxCreditedSabotagesPerRound = 3,
	SabotageBonusBucks = 25,
	BaseParticipationBucks = 40,
	FirstPlaceBucks = 120,
	SecondPlaceBucks = 85,
	ThirdPlaceBucks = 65,
	EscapedBonusBucks = 30,
	ZeroSpottedBonusBucks = 25,
	FriendCoworkerMultiplier = 1.15, -- +15% Paycheck Bucks when playing with a Roblox Friend
	FtueGuidedMatchesCount = 3, -- Show dotted Floor GPS Beam during player's first 3 shifts

	-- Server Replication & Anti-Cheat Audit Rates
	AiTickHz = 15,
	ClientConeHz = 20,
	ConeSegments = 22,
	AntiCheatAuditHz = 10,
	AntiCheatSpeedTolerance = 1.45,
	AntiCheatFlatBufferStuds = 3.5,
	AntiCheatStrikesToRubberBand = 2,

	-- PhysicsService CollisionGroup Names
	CollisionGroups = {
		Players = "QS_Players",
		Npcs = "QS_NPCs",
		ChairCover = "QS_ChairCover",
		CartBlocker = "QS_CartBlocker",
	},

	-- CollectionService Tags for Studio Level Artists
	Tags = {
		MapRoot = "QS_OfficeMap",
		Solid = "QS_Solid",
		InteriorCutaway = "QS_InteriorCutaway",
		GlassPane = "QS_BossGlass",
		Interactable = "QS_Interactable",
		PickupNode = "QS_PickupNode",
		ObjectiveStation = "QS_ObjectiveStation",
		PlayerSeat = "QS_PlayerSeat",
		VotePad = "QS_VotePad",
	},

	-- Employee Lanyard / Minimap Identity Palette (8 Racer Slots)
	RacerColors = {
		Color3.fromHex("#E07A3D"), -- 1: Amber Orange
		Color3.fromHex("#5B8DEF"), -- 2: Workstation Blue
		Color3.fromHex("#2FA044"), -- 3: Emerald Green
		Color3.fromHex("#C45B8A"), -- 4: Berry Magenta
		Color3.fromHex("#F0B429"), -- 5: Post-It Gold
		Color3.fromHex("#2F8F9D"), -- 6: Win95 Teal
		Color3.fromHex("#9B5DE5"), -- 7: Violet
		Color3.fromHex("#FF5A4A"), -- 8: Coral Red
	},
}

return table.freeze(GameConfig)
