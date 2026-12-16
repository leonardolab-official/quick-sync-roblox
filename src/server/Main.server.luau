--!strict
--[[
	Main.server.luau
	Server bootstrapper for Quick Sync? (Roblox v2 Production Architecture).
	- Initializes Reliable & Unreliable RemoteEvents
	- Auto-generates Workspace.OfficeMap & BreakRoomLobby if not already built in Studio
	- Boots DataService, AvatarDressService, SabotageService, AIService, and MatchManager
	- Connects rate-limited & type-checked client action remotes
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local MapSolids = require(Shared.Core.MapSolids)
local OfficeLayoutConfig = require(Shared.Config.OfficeLayoutConfig)
local Remotes = require(Shared.Core.Remotes)

local Services = script.Parent:WaitForChild("Services")
local AIService = require(Services.AIService)
local AvatarDressService = require(Services.AvatarDressService)
local ChallengeBadgeService = require(Services.ChallengeBadgeService)
local DataService = require(Services.DataService)
local LeaderboardService = require(Services.LeaderboardService)
local MatchManager = require(Services.MatchManager)
local ObjectiveService = require(Services.ObjectiveService)
local OfficeMapGenerator = require(Services.OfficeMapGenerator)
local SabotageService = require(Services.SabotageService)
local ShopService = require(Services.ShopService)

-- 1. Bootstrap RemoteEvents & CollisionGroups first
Remotes.initServer()
AvatarDressService.init()

-- 2. Ensure Workspace.OfficeMap & BreakRoomLobby match current schema (rebuilds stale/partial Studio maps!)
local existingMap = workspace:FindFirstChild("OfficeMap")
local existingLobby = workspace:FindFirstChild("BreakRoomLobby")
local stationsFolder = if existingMap then existingMap:FindFirstChild("ObjectiveStations") else nil
local mapIsCurrent = existingMap ~= nil
	and existingLobby ~= nil
	and existingMap:GetAttribute("MapSchemaVersion") == OfficeMapGenerator.MAP_SCHEMA_VERSION
	and existingLobby:GetAttribute("MapSchemaVersion") == OfficeMapGenerator.MAP_SCHEMA_VERSION
	and stationsFolder ~= nil
	and #stationsFolder:GetChildren() > 0

if not mapIsCurrent then
	print(`[QuickSync] Building/upgrading Workspace.OfficeMap & BreakRoomLobby (Schema v{OfficeMapGenerator.MAP_SCHEMA_VERSION})...`)
	OfficeMapGenerator.build(workspace)
end
MapSolids.invalidateCache()

-- 3. Initialize Core Services
DataService.init()
LeaderboardService.init()
ShopService.init()
ChallengeBadgeService.init()
AIService.init()

SabotageService.setGameplayStatHook(ChallengeBadgeService.recordStat)
MatchManager.setShiftCompletedHook(ChallengeBadgeService.onShiftCompleted)

-- 4. Bind Client -> Server Action Remotes (with strict type & sanity guards)
Remotes.Reliable("RequestCrouch").OnServerEvent:Connect(function(player: Player, wantCrouch: any)
	if typeof(wantCrouch) ~= "boolean" then
		return
	end
	ObjectiveService.setCrouch(player, wantCrouch)
end)

Remotes.Reliable("RequestInteract").OnServerEvent:Connect(function(player: Player, kind: any, targetId: any)
	if typeof(kind) ~= "string" or typeof(targetId) ~= "string" then
		return
	end
	if #kind > 24 or #targetId > 48 then
		return
	end
	SabotageService.handleInteract(player, kind, targetId)
end)

Remotes.Reliable("RequestThrow").OnServerEvent:Connect(function(player: Player, aimDirX: any, aimDirZ: any)
	if typeof(aimDirX) ~= "number" or typeof(aimDirZ) ~= "number" then
		return
	end
	if aimDirX ~= aimDirX or aimDirZ ~= aimDirZ then -- NaN guard
		return
	end
	SabotageService.handleThrow(player, aimDirX, aimDirZ)
end)

Remotes.Reliable("SocialMashReq").OnServerEvent:Connect(function(player: Player)
	AIService.handleSocialMash(player)
end)

Remotes.Reliable("SpectateReq").OnServerEvent:Connect(function(player: Player, gotoPractice: any)
	-- Allows spectators in Break Room Lobby to teleport straight to the Stealth Practice Corner!
	if ObjectiveService.getRacer(player) ~= nil then
		return
	end
	local character = player.Character
	if character and gotoPractice == true then
		character:PivotTo(CFrame.new(104.0, 3.2, -25.5))
	end
end)

Remotes.Reliable("ShopActionReq").OnServerEvent:Connect(function(player: Player, actionType: any, targetId: any)
	if typeof(actionType) ~= "string" or typeof(targetId) ~= "string" then
		return
	end
	if #actionType > 24 or #targetId > 48 then
		return
	end
	ShopService.handleAction(player, actionType, targetId)
end)

Remotes.Reliable("ChallengeActionReq").OnServerEvent:Connect(function(player: Player, actionType: any, challengeId: any)
	if typeof(actionType) ~= "string" or typeof(challengeId) ~= "string" then
		return
	end
	if #actionType > 24 or #challengeId > 48 then
		return
	end
	ChallengeBadgeService.handleAction(player, actionType, challengeId)
end)

Remotes.Reliable("ClientReadyReq").OnServerEvent:Connect(function(player: Player)
	MatchManager.onClientReady(player)
	SabotageService.syncWorldProps()
	ShopService.syncToClient(player)
	ChallengeBadgeService.syncToClient(player)
end)

Remotes.Reliable("MatchControlReq").OnServerEvent:Connect(function(player: Player, command: any, arg: any)
	if typeof(command) ~= "string" or #command > 24 then
		return
	end
	local cleanArg = if typeof(arg) == "string" and #arg <= 48 then arg else nil
	MatchManager.handleMatchControl(player, command, cleanArg)
end)

-- 5. Start Continuous Shift Loop
MatchManager.init()
print("[QuickSync] Server booted successfully (v5 Sealed Map Bounds, Live Handshake & Responsive Shop).")
