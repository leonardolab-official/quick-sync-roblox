--!strict
--[[
	TelemetryService.luau
	Production Roblox AnalyticsService instrumentation covering our Phase 4 KPIs:
	1. FTUE Onboarding Funnel (Steps 1..5 via LogOnboardingFunnelStepEvent)
	2. Per-Match Core Loop & Mid-Round Detention Quit Funnel (LogFunnelStepEvent)
	3. Paycheck Bucks Economy Sources & Sinks (LogEconomyEvent)
	4. Custom Balance Events: Escape Rate by Day, Prop/Throwable Usage, Detention Frequency
	All calls are pcall-guarded so unpublished Roblox Studio local playtests never error.
]]

local AnalyticsService = game:GetService("AnalyticsService")
local HttpService = game:GetService("HttpService")
local RunService = game:GetService("RunService")

local STUDIO_TRACE = false -- Set true in Studio to print analytics events to Output

local TelemetryService = {}

local CURRENCY_NAME = "PaycheckBucks"
local MATCH_FUNNEL_NAME = "QuickSyncShiftLoop"

local onboardingHighestStep: { [number]: number } = {}

local function trace(msg: string)
	if STUDIO_TRACE and RunService:IsStudio() then
		print(`[Telemetry] {msg}`)
	end
end

function TelemetryService.newMatchSessionId(): string
	local ok, guid = pcall(function()
		return HttpService:GenerateGUID(false)
	end)
	return if ok then guid else `shift_{math.floor(os.clock() * 1000)}`
end

--[[
	FTUE Onboarding Steps:
	1 = "JoinedBreakRoom"
	2 = "StartedFirstShift"
	3 = "CompletedFirstObjective"
	4 = "CompletedFirstEscape"
	5 = "FinishedFirstPodium"
]]
function TelemetryService.logOnboardingStep(player: Player, stepNumber: number, stepName: string, savedHighest: number?): number
	local prev = math.max(onboardingHighestStep[player.UserId] or 0, savedHighest or 0)
	if stepNumber <= prev then
		return prev
	end
	onboardingHighestStep[player.UserId] = stepNumber
	trace(`Onboarding {player.Name} -> Step {stepNumber}: {stepName}`)

	pcall(function()
		AnalyticsService:LogOnboardingFunnelStepEvent(player, stepNumber, stepName)
	end)
	return stepNumber
end

--[[
	Core Shift Progression & Quit-on-Detention Funnel:
	1 = "ShiftStarted"
	2 = "ObjectiveCompleted"
	3 = "EscapedOffice"
	4 = "OvertimeDNF"
	5 = "MidRoundQuit_Normal"
	6 = "MidRoundQuit_DuringDetention" (Tracks <10% quit-on-detention KPI!)
]]
function TelemetryService.logShiftFunnelStep(
	player: Player,
	matchSessionId: string,
	stepNumber: number,
	stepName: string,
	customFields: { [Enum.AnalyticsCustomFieldKeys]: string }?
)
	trace(`Funnel [{matchSessionId}] {player.Name} -> {stepNumber}:{stepName}`)
	pcall(function()
		AnalyticsService:LogFunnelStepEvent(player, MATCH_FUNNEL_NAME, matchSessionId, stepNumber, stepName, customFields)
	end)
end

function TelemetryService.logEconomySource(
	player: Player,
	amountEarned: number,
	endingBalance: number,
	transactionType: string,
	itemSku: string
)
	if amountEarned <= 0 then
		return
	end
	trace(`Economy SOURCE {player.Name} +${amountEarned} (bal=${endingBalance}) [{transactionType}:{itemSku}]`)
	pcall(function()
		AnalyticsService:LogEconomyEvent(
			player,
			Enum.AnalyticsEconomyFlowType.Source,
			CURRENCY_NAME,
			amountEarned,
			endingBalance,
			transactionType,
			itemSku
		)
	end)
end

function TelemetryService.logEconomySink(
	player: Player,
	amountSpent: number,
	endingBalance: number,
	transactionType: string,
	itemSku: string
)
	if amountSpent <= 0 then
		return
	end
	trace(`Economy SINK {player.Name} -${amountSpent} (bal=${endingBalance}) [{transactionType}:{itemSku}]`)
	pcall(function()
		AnalyticsService:LogEconomyEvent(
			player,
			Enum.AnalyticsEconomyFlowType.Sink,
			CURRENCY_NAME,
			amountSpent,
			endingBalance,
			transactionType,
			itemSku
		)
	end)
end

function TelemetryService.logCustomBalanceEvent(
	player: Player,
	eventName: string,
	value: number,
	field1: string?,
	field2: string?,
	field3: string?
)
	trace(`Custom {eventName}={value} ({field1 or ""}, {field2 or ""}, {field3 or ""})`)
	pcall(function()
		local fields: { [Enum.AnalyticsCustomFieldKeys]: string } = {}
		if field1 then
			fields[Enum.AnalyticsCustomFieldKeys.CustomField01] = field1
		end
		if field2 then
			fields[Enum.AnalyticsCustomFieldKeys.CustomField02] = field2
		end
		if field3 then
			fields[Enum.AnalyticsCustomFieldKeys.CustomField03] = field3
		end
		AnalyticsService:LogCustomEvent(player, eventName, value, fields)
	end)
end

function TelemetryService.cleanupPlayer(userId: number)
	onboardingHighestStep[userId] = nil
end

return table.freeze(TelemetryService)
