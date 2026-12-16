--!strict
--[[
	VerifyPublishReadiness.commandbar.luau
	Paste into the Roblox Studio Command Bar before flipping your Place from Private -> Public!
	Audits:
	  1.StarterPlayer & SoundService production properties (Rojo sync check)
	  2. Workspace map schema version (`OfficeMap` & `BreakRoomLobby` >= v5)
	  3. Live Robux Gamepass IDs in `ShopConfig.Gamepasses` (warns if `gamePassId == 0`)
	  4. Live Roblox BadgeService IDs in `ChallengesConfig.Badges` (warns if `badgeId == 0`)
	  5. Optional Custom Audio (`AudioConfig.MusicTracks` / `Cues`) & R15 Keyframe Animations (`AnimationConfig.Specs`)
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")
local StarterPlayer = game:GetService("StarterPlayer")

local Shared = ReplicatedStorage:FindFirstChild("Shared")
if not Shared then
	warn("[PublishReadiness] FAIL: ReplicatedStorage.Shared not found! Connect Rojo 7.7.1 before publishing.")
	return
end

local AnimationConfig = require(Shared.Config.AnimationConfig)
local AudioConfig = require(Shared.Config.AudioConfig)
local ChallengesConfig = require(Shared.Config.ChallengesConfig)
local ShopConfig = require(Shared.Config.ShopConfig)

local passCount = 0
local todoCount = 0

local function reportPass(msg: string)
	passCount += 1
	print(string.format("  [PASS] %s", msg))
end

local function reportTodo(msg: string)
	todoCount += 1
	warn(string.format("  [TODO] %s", msg))
end

print("=================================================================")
print(" QUICK SYNC? (18:00 OFFICE RACE) — PUBLIC LAUNCH READINESS AUDIT")
print("=================================================================")

-- 1. Place & StarterPlayer Core Settings
if game.PlaceId ~= 0 then
	reportPass(string.format("Published to Roblox Cloud (PlaceId = %d)", game.PlaceId))
else
	reportTodo("Place is unpublished (PlaceId == 0). Run File -> Publish to Roblox to enable DataStoreService & OrderedDataStore!")
end

if Players.MaxPlayers == 10 then
	reportPass("Players.MaxPlayers == 10 (8 active racers + 2 priority-rotating spectators)")
else
	reportTodo(string.format("Set Place MaxPlayers to 10 in Game Settings -> Places (currently %d)", Players.MaxPlayers))
end

if StarterPlayer.EnableMouseLockOption == false and StarterPlayer.CharacterJumpPower == 0 then
	reportPass("StarterPlayer anti-vault JumpPower=0 & Shift-Lock disabled (LeftShift reserved for Crouch)")
else
	reportTodo("StarterPlayer properties mismatch default.project.json — re-sync Rojo!")
end

if SoundService.AmbientReverb == Enum.ReverbType.CarpettedHallway then
	reportPass("SoundService.AmbientReverb == CarpettedHallway")
else
	reportTodo(string.format("SoundService.AmbientReverb is %s (expected CarpettedHallway)", tostring(SoundService.AmbientReverb)))
end

-- 2. Baked Workspace Geometry Check (Optional pre-bake vs runtime auto-build)
local officeMap = workspace:FindFirstChild("OfficeMap")
local lobbyMap = workspace:FindFirstChild("BreakRoomLobby")
if officeMap and lobbyMap then
	local v1 = tonumber(officeMap:GetAttribute("MapSchemaVersion")) or 0
	local v2 = tonumber(lobbyMap:GetAttribute("MapSchemaVersion")) or 0
	if v1 >= 5 and v2 >= 5 then
		reportPass(string.format("Pre-baked Workspace OfficeMap & BreakRoomLobby up-to-date (Schema v%d)", v1))
	else
		reportTodo("Workspace has an older pre-baked map schema (ServerMain will auto-rebuild v5 at boot, or run tools/BuildOfficeGraybox.commandbar.luau).")
	end
else
	reportPass("No pre-baked map in Edit Mode (ServerMain will auto-generate sealed Schema v5 OfficeMap & BreakRoomLobby at server boot).")
end

-- 3. Monetization: Robux Gamepass IDs
local livePasses = 0
for _, gp in ipairs(ShopConfig.Gamepasses) do
	if gp.gamePassId > 0 then
		livePasses += 1
	else
		reportTodo(string.format("ShopConfig.Gamepasses['%s'] (%s) still has gamePassId = 0 — create Pass in Creator Dashboard & paste ID!", gp.id, gp.nameEn))
	end
end
if livePasses == #ShopConfig.Gamepasses then
	reportPass(string.format("All %d Robux Gamepasses configured with live IDs!", livePasses))
end

-- 4. Retention: Roblox BadgeService IDs
local liveBadges = 0
for _, b in ipairs(ChallengesConfig.Badges) do
	if b.badgeId > 0 then
		liveBadges += 1
	else
		reportTodo(string.format("ChallengesConfig.Badges['%s'] (%s) has badgeId = 0 (in-game +$%d reward works, but platform badge needs real ID).", b.id, b.nameEn, b.bonusBucks))
	end
end
if liveBadges == #ChallengesConfig.Badges then
	reportPass(string.format("All %d Roblox Platform Badges configured with live IDs!", liveBadges))
end

-- 5. Optional Custom Creator Store Music & Uploaded R15 Animations
local customTracks = 0
for _, trackId in pairs(AudioConfig.MusicTracks) do
	if trackId ~= "" then
		customTracks += 1
	end
end
if customTracks > 0 then
	reportPass(string.format("%d/3 custom background music tracks configured in AudioConfig.MusicTracks.", customTracks))
else
	print("  [INFO] AudioConfig.MusicTracks using built-in procedural 18:00 stealth bassline + 90s HVAC room tone (paste rbxassetid:// anytime for full studio tracks).")
end

local customAnims = 0
local totalAnims = 0
for _, spec in pairs(AnimationConfig.Specs) do
	totalAnims += 1
	if spec.rbxassetid ~= "" then
		customAnims += 1
	end
end
print(string.format("  [INFO] %d/%d R15 animation specs using uploaded rbxassetid:// overrides (remaining %d use zero-error procedural Motor6D poses).", customAnims, totalAnims, totalAnims - customAnims))

print("-----------------------------------------------------------------")
print(string.format(" SUMMARY: %d PASSED  |  %d PRE-PUBLIC TODOS", passCount, todoCount))
print("=================================================================")
