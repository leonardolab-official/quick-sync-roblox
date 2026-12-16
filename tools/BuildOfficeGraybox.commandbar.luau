--[[
	BuildOfficeGraybox.commandbar.luau
	===========================================================================
	PASTE-AND-RUN ROBLOX STUDIO COMMAND BAR GRAYBOX GENERATOR (Quick Sync? v2)
	===========================================================================
	Works in TWO ways:
	1. Standalone on ANY blank Baseplate (even before syncing Rojo!) — builds the
	   entire 132x88 stud OfficeMap + 132x36 BreakRoomLobby, tags every solid/cover/prop,
	   clears the default Baseplate, and configures StarterPlayer + ShadowMap Lighting.
	2. With Rojo synced — delegates directly to ServerScriptService.Server.Services.OfficeMapGenerator
	   so Studio's persisted Workspace geometry matches runtime 1:1.

	Supports Ctrl+Z Undo in Roblox Studio via ChangeHistoryService!
]]

local ChangeHistoryService = game:GetService("ChangeHistoryService")
local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")
local PhysicsService = game:GetService("PhysicsService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Selection = game:GetService("Selection")
local StarterPlayer = game:GetService("StarterPlayer")

-- Set false to generate raw color-coded AABB graybox blocks first (then run ConvertGrayboxTo3DMeshes.commandbar.luau),
-- or leave true to build + convert all 3D Retro-90s Furniture & Prop Meshes in one step!
local CONVERT_TO_3D_MESHES = true

local recording = ChangeHistoryService:TryBeginRecording("BuildQuickSyncOfficeGraybox", "Build Quick Sync Office Map (v3)")

-- 1. Configure StarterPlayer & ShadowMap Lighting (v2 Audit Fixes A1, A2, A5)
StarterPlayer.EnableMouseLockOption = false
StarterPlayer.CharacterUseJumpPower = true
StarterPlayer.CharacterJumpPower = 0
StarterPlayer.AutoJumpEnabled = false

pcall(function()
	Lighting.Technology = Enum.Technology.ShadowMap
end)
Lighting.Brightness = 2.1
Lighting.Ambient = Color3.fromRGB(108, 102, 95)
Lighting.OutdoorAmbient = Color3.fromRGB(122, 117, 108)
Lighting.GlobalShadows = true
Lighting.ClockTime = 17.85

-- Register CollisionGroups in Studio
for _, gName in ipairs({ "QS_Players", "QS_NPCs", "QS_ChairCover", "QS_CartBlocker" }) do
	pcall(function()
		PhysicsService:RegisterCollisionGroup(gName)
	end)
end
pcall(function()
	PhysicsService:CollisionGroupSetCollidable("QS_Players", "QS_Players", false)
	PhysicsService:CollisionGroupSetCollidable("QS_Players", "QS_NPCs", false)
	PhysicsService:CollisionGroupSetCollidable("QS_Players", "QS_ChairCover", false)
	PhysicsService:CollisionGroupSetCollidable("QS_Players", "QS_CartBlocker", true)
	PhysicsService:CollisionGroupSetCollidable("QS_NPCs", "QS_ChairCover", false)
end)

-- Remove default Studio Baseplate / SpawnLocation if present so carpet sits cleanly at Y=0
local defaultBaseplate = workspace:FindFirstChild("Baseplate")
if defaultBaseplate and defaultBaseplate:IsA("BasePart") then
	defaultBaseplate:Destroy()
end
local defaultSpawn = workspace:FindFirstChild("SpawnLocation")
if defaultSpawn and defaultSpawn:IsA("SpawnLocation") then
	defaultSpawn:Destroy()
end

-- 2. If Rojo is already synced, invoke OfficeMapGenerator directly!
local serverRoot = ServerScriptService:FindFirstChild("Server")
local services = if serverRoot then serverRoot:FindFirstChild("Services") else nil
local generatorMod = if services then services:FindFirstChild("OfficeMapGenerator") else nil

local builtOffice: Folder? = nil
local builtLobby: Folder? = nil

if generatorMod and generatorMod:IsA("ModuleScript") and ReplicatedStorage:FindFirstChild("Shared") then
	local OfficeMapGenerator = require(generatorMod)
	builtOffice, builtLobby = OfficeMapGenerator.build(workspace, not CONVERT_TO_3D_MESHES)
else
	-- 3. Self-Contained Standalone Builder (zero external dependencies required!)
	local existingMap = workspace:FindFirstChild("OfficeMap")
	if existingMap then
		existingMap:Destroy()
	end
	local existingLobby = workspace:FindFirstChild("BreakRoomLobby")
	if existingLobby then
		existingLobby:Destroy()
	end

	local mapRoot = Instance.new("Folder")
	mapRoot.Name = "OfficeMap"
	CollectionService:AddTag(mapRoot, "QS_OfficeMap")

	local floors = Instance.new("Folder")
	floors.Name = "Floors"
	floors.Parent = mapRoot

	local solids = Instance.new("Folder")
	solids.Name = "Solids"
	solids.Parent = mapRoot

	local carts = Instance.new("Folder")
	carts.Name = "DynamicCarts"
	carts.Parent = mapRoot

	local propsFolder = Instance.new("Folder")
	propsFolder.Name = "InteractableProps"
	propsFolder.Parent = mapRoot

	local pickupsFolder = Instance.new("Folder")
	pickupsFolder.Name = "Pickups"
	pickupsFolder.Parent = mapRoot

	local stationsFolder = Instance.new("Folder")
	stationsFolder.Name = "ObjectiveStations"
	stationsFolder.Parent = mapRoot

	local seatsFolder = Instance.new("Folder")
	seatsFolder.Name = "PlayerSeats"
	seatsFolder.Parent = mapRoot

	local decor = Instance.new("Folder")
	decor.Name = "DecorAndLights"
	decor.Parent = mapRoot

	local function makePart(parent: Instance, name: string, size: Vector3, cf: CFrame, hex: string, mat: Enum.Material?, trans: number?, collide: boolean?, query: boolean?): Part
		local p = Instance.new("Part")
		p.Name = name
		p.Anchored = true
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		p.Size = size
		p.CFrame = cf
		p.Color = Color3.fromHex(hex)
		p.Material = mat or Enum.Material.SmoothPlastic
		p.Transparency = trans or 0
		p.CanCollide = if collide ~= nil then collide else true
		p.CanQuery = if query ~= nil then query else true
		p.CanTouch = false
		p.Parent = parent
		return p
	end

	local function addSolid(parent: Instance, id: string, x: number, z: number, w: number, d: number, h: number, kind: string, hex: string, yaw: number?): Part
		local isCover = (kind == "cover")
		local isGlass = (kind == "glass")
		local isInterior = (kind == "interior")
		local p = makePart(
			parent,
			id,
			Vector3.new(w, h, d),
			CFrame.new(x, h * 0.5, z) * CFrame.Angles(0, yaw or 0, 0),
			hex,
			if isGlass then Enum.Material.Glass else Enum.Material.SmoothPlastic,
			if isGlass then 0.62 else 0,
			not isCover,
			isInterior or isGlass or kind == "tall"
		)
		p:SetAttribute("SolidKind", kind)
		if isCover then
			p.CollisionGroup = "QS_ChairCover"
		end
		CollectionService:AddTag(p, "QS_Solid")
		if isInterior then
			CollectionService:AddTag(p, "QS_InteriorCutaway")
		end
		if isGlass then
			CollectionService:AddTag(p, "QS_BossGlass")
		end
		return p
	end

	local function wallV(id: string, x: number, z1: number, z2: number, kind: string, h: number, hex: string?, thick: number?)
		return addSolid(solids, id, x, (z1 + z2) * 0.5, thick or 0.8, math.abs(z2 - z1), h, kind, hex or "#F4EEE3", 0)
	end

	local function wallH(id: string, z: number, x1: number, x2: number, kind: string, h: number, hex: string?, thick: number?)
		return addSolid(solids, id, (x1 + x2) * 0.5, z, math.abs(x2 - x1), thick or 0.8, h, kind, hex or "#F4EEE3", 0)
	end

	-- Main Carpet, Safety Floor & Zone Rugs (132 x 88 studs)
	makePart(floors, "SafetyCatchFloor", Vector3.new(320, 4, 260), CFrame.new(66, -2.5, 25), "#8A837C", Enum.Material.SmoothPlastic, 1, true, false)
	makePart(floors, "OfficeCarpet", Vector3.new(136, 1, 92), CFrame.new(66, -0.5, 44), "#B3AA9E", Enum.Material.Fabric, 0, true, true)
	makePart(floors, "CorridorRunner", Vector3.new(118, 0.06, 6.2), CFrame.new(65.8, 0.02, 30.5), "#A89F93", Enum.Material.Fabric, 0, false, false)
	makePart(floors, "LobbyWoodFloor", Vector3.new(41, 0.06, 24.5), CFrame.new(22.0, 0.02, 13.4), "#D9C3A2", Enum.Material.WoodPlanks, 0, false, false)
	makePart(floors, "ExitVestibuleStrip", Vector3.new(14, 0.05, 6.0), CFrame.new(22.5, 0.025, 9.8), "#88D49E", Enum.Material.SmoothPlastic, 0.65, false, false)
	makePart(floors, "SouthGlassExitMat", Vector3.new(11.0, 0.14, 6.2), CFrame.new(22.5, 0.07, 3.7), "#3DBA6A", Enum.Material.Neon, 0, false, false)

	-- Perimeter (9.5 studs) & Boss Glass (9.5 studs)
	wallH("perim-north", 87.2, 0.7, 131.3, "tall", 9.5)
	wallV("perim-west", 0.7, 0.7, 87.2, "tall", 9.5)
	wallV("perim-east", 131.3, 0.7, 87.2, "tall", 9.5)
	wallH("perim-south-w", 0.7, 0.7, 17.0, "tall", 9.5)
	wallH("perim-south-e", 0.7, 28.0, 131.3, "tall", 9.5)

	wallV("boss-glass-w", 96.5, 61.6, 87.2, "glass", 9.5, "#9EC8DC", 0.5)
	wallH("boss-glass-sw", 61.6, 96.5, 98.0, "glass", 9.5, "#9EC8DC", 0.5)
	wallH("boss-glass-se", 61.6, 106.5, 130.9, "glass", 9.5, "#9EC8DC", 0.5)

	-- Interior Cutaway Room Dividers (7.2 studs tall, widened 8.5-10.6 stud doorways!)
	wallV("meet-wall-e", 35.0, 36.2, 62.0, "interior", 7.2)
	wallH("meet-wall-nw", 62.0, 1.1, 12.6, "interior", 7.2)
	wallH("meet-wall-ne", 62.0, 21.2, 35.0, "interior", 7.2)
	wallH("meet-wall-s", 36.2, 1.1, 25.5, "interior", 7.2)

	for idx, x in ipairs({ 43.4, 65.0, 81.5, 101.4 }) do
		wallV("service-div-" .. idx, x, 1.1, 26.4, "interior", 7.2)
	end
	wallH("service-corridor-1", 26.4, 1.1, 17.2, "interior", 7.2)
	wallH("service-corridor-2", 26.4, 27.8, 49.2, "interior", 7.2)
	wallH("service-corridor-3", 26.4, 57.8, 70.0, "interior", 7.2)
	wallH("service-corridor-4", 26.4, 78.6, 89.2, "interior", 7.2)
	wallH("service-corridor-5", 26.4, 97.8, 106.0, "interior", 7.2)
	wallH("service-corridor-6", 26.4, 114.6, 130.9, "interior", 7.2)
	wallV("wc-baffle", 115.0, 20.4, 26.0, "interior", 7.2)
	addSolid(solids, "wc-sink", 103.4, 14.4, 2.5, 7.2, 3.4, "low", "#E4E3D8")
	for idx, sx in ipairs({ 113.0, 119.0, 125.0 }) do
		wallV("wc-stall-" .. idx, sx, 2.0, 14.5, "interior", 7.0, "#D5DDDA", 0.6)
	end

	-- North & East Desk Pods (3.4 studs tall)
	local northCols = { 10.0, 24.5, 39.0, 53.5, 68.0, 82.5 }
	for i, cx in ipairs(northCols) do
		local dn = addSolid(solids, "desk-n-" .. cx, cx, 75.8, 5.8, 2.9, 3.4, "low", "#C4A16A")
		dn:SetAttribute("DeskId", "n-" .. cx)
		local ds = addSolid(solids, "desk-s-" .. cx, cx, 72.4, 5.8, 2.9, 3.4, "low", "#C4A16A")
		ds:SetAttribute("DeskId", "s-" .. cx)
		addSolid(solids, "chair-n-" .. cx, cx, 79.0, 2.1, 2.1, 2.8, "cover", "#2A2E33", 0)
		addSolid(solids, "chair-s-" .. cx, cx, 69.2, 2.1, 2.1, 2.8, "cover", "#2A2E33", math.pi)
		if i < #northCols then
			wallV("north-div-" .. i, (cx + northCols[i + 1]) * 0.5, 70.7, 77.5, "low", 3.6, "#C4A16A", 0.6)
		end
	end

	local eastCols = { 78.0, 91.2, 104.4, 117.6 }
	for i, cx in ipairs(eastCols) do
		local den = addSolid(solids, "desk-e-n-" .. cx, cx, 46.4, 5.8, 2.9, 3.4, "low", "#C4A16A")
		den:SetAttribute("DeskId", "e-n-" .. cx)
		local des = addSolid(solids, "desk-e-s-" .. cx, cx, 43.0, 5.8, 2.9, 3.4, "low", "#C4A16A")
		des:SetAttribute("DeskId", "e-s-" .. cx)
		addSolid(solids, "chair-e-n-" .. cx, cx, 49.6, 2.1, 2.1, 2.8, "cover", "#2A2E33", 0)
		addSolid(solids, "chair-e-s-" .. cx, cx, 39.8, 2.1, 2.1, 2.8, "cover", "#2A2E33", math.pi)
		if i < #eastCols then
			wallV("east-div-" .. i, (cx + eastCols[i + 1]) * 0.5, 41.3, 48.1, "low", 3.6, "#C4A16A", 0.6)
		end
	end

	-- Furniture, Planters & Service Rooms (standardized 3.4-stud cover)
	addSolid(solids, "meeting-table", 17.0, 49.2, 11.2, 4.3, 3.4, "low", "#C4A16A")
	for idx, ox in ipairs({ -3.8, 0.0, 3.8 }) do
		addSolid(solids, "chair-meet-n-" .. idx, 17.0 + ox, 52.3, 2.1, 2.1, 2.8, "cover", "#2A2E33", 0)
		addSolid(solids, "chair-meet-s-" .. idx, 17.0 + ox, 46.1, 2.1, 2.1, 2.8, "cover", "#2A2E33", math.pi)
	end
	addSolid(solids, "lounge-sofa", 46.5, 49.2, 10.6, 2.5, 3.4, "low", "#8D4C3A")
	addSolid(solids, "lounge-coffee", 46.5, 44.5, 7.0, 3.1, 3.0, "low", "#B7C694")
	addSolid(solids, "lounge-chair-w", 44.0, 40.2, 2.4, 2.4, 3.2, "low", "#6E7B86", math.pi)
	addSolid(solids, "lounge-chair-e", 49.0, 40.2, 2.4, 2.4, 3.2, "low", "#6E7B86", math.pi)
	addSolid(solids, "planter-c1", 62.1, 35.0, 7.0, 2.0, 3.4, "low", "#D7C7AD")
	addSolid(solids, "planter-c2", 88.2, 35.0, 7.0, 2.0, 3.4, "low", "#D7C7AD")
	addSolid(solids, "planter-n1", 61.2, 61.5, 6.6, 2.0, 3.4, "low", "#D7C7AD")
	addSolid(solids, "reception-desk", 11.0, 19.1, 7.8, 2.8, 3.5, "low", "#C4A16A")
	addSolid(solids, "chair-reception", 11.0, 22.4, 2.1, 2.1, 2.8, "cover", "#2A2E33", 0)
	addSolid(solids, "lobby-chair-1", 39.8, 15.3, 2.3, 2.3, 3.2, "low", "#6E7B86")
	addSolid(solids, "lobby-chair-2", 39.8, 19.0, 2.3, 2.3, 3.2, "low", "#6E7B86")
	addSolid(solids, "lobby-chair-3", 39.8, 22.7, 2.3, 2.3, 3.2, "low", "#6E7B86")
	addSolid(solids, "lobby-table", 35.6, 19.0, 3.1, 7.6, 3.0, "low", "#B7C694")
	addSolid(solids, "lobby-plant-sw", 15.0, 2.4, 1.9, 1.9, 3.4, "low", "#2F6B35")
	addSolid(solids, "lobby-plant-se", 30.0, 2.4, 1.9, 1.9, 3.4, "low", "#2F6B35")
	addSolid(solids, "copier-machine", 48.0, 18.5, 4.1, 3.2, 3.5, "low", "#D8DCE2")
	addSolid(solids, "print-cabinet", 51.0, 3.0, 7.6, 1.9, 3.4, "low", "#6B5344")
	addSolid(solids, "print-files", 61.5, 9.0, 2.2, 6.2, 3.6, "low", "#6B5344")
	addSolid(solids, "store-shelf-w", 68.2, 11.8, 3.0, 10.0, 3.6, "low", "#6B5344")
	addSolid(solids, "store-shelf-e", 78.2, 11.8, 3.0, 10.0, 3.6, "low", "#6B5344")
	addSolid(solids, "pantry-counter", 88.0, 5.5, 7.0, 2.2, 3.4, "low", "#C4A16A")
	addSolid(solids, "pantry-fridge", 97.0, 5.8, 3.2, 3.2, 4.8, "low", "#E7EBEF")
	addSolid(solids, "pantry-table", 90.5, 18.5, 6.6, 2.9, 3.4, "low", "#C4A16A")
	addSolid(solids, "boss-desk", 116.0, 74.3, 8.6, 3.3, 3.4, "low", "#C4A16A")
	addSolid(solids, "chair-boss", 116.0, 78.2, 2.1, 2.1, 2.8, "cover", "#2A2E33", 0)
	addSolid(solids, "boss-credenza", 124.0, 82.8, 7.3, 2.0, 3.4, "low", "#6B5344")

	-- 8 Balanced North Bullpen Player Seat Markers
	local seatColors = { "#E07A3D", "#5B8DEF", "#2FA044", "#C45B8A", "#F0B429", "#2F8F9D", "#9B5DE5", "#FF5A4A" }
	local seatCoords = {
		{ 1, 24.5, 69.2, math.pi },
		{ 2, 39.0, 69.2, math.pi },
		{ 3, 53.5, 69.2, math.pi },
		{ 4, 68.0, 69.2, math.pi },
		{ 5, 24.5, 79.0, 0 },
		{ 6, 39.0, 79.0, 0 },
		{ 7, 53.5, 79.0, 0 },
		{ 8, 68.0, 79.0, 0 },
	}
	for _, sc in ipairs(seatCoords) do
		local sm = makePart(seatsFolder, "PlayerSeat_" .. sc[1], Vector3.new(2, 0.2, 2), CFrame.new(sc[2], 0.1, sc[3]) * CFrame.Angles(0, sc[4], 0), seatColors[sc[1]], Enum.Material.SmoothPlastic, 0.5, false, false)
		sm:SetAttribute("SeatId", sc[1])
		CollectionService:AddTag(sm, "QS_PlayerSeat")
	end

	-- Break Room / Elevator Lobby Hub (Z: -38 .. +0.7, hermetically sealed!)
	local lobbyRoot = Instance.new("Folder")
	lobbyRoot.Name = "BreakRoomLobby"
	makePart(lobbyRoot, "LobbyFloor", Vector3.new(140, 1, 46), CFrame.new(66, -0.5, -19), "#C8BFA8", Enum.Material.Marble, 0, true, true)
	makePart(lobbyRoot, "LobbyBackWall", Vector3.new(113.6, 9.5, 1.2), CFrame.new(66.0, 4.75, -38.0), "#E4D5BC", Enum.Material.SmoothPlastic, 0, true, true)
	makePart(lobbyRoot, "LobbyWestWall", Vector3.new(1.2, 9.5, 39.7), CFrame.new(10.0, 4.75, -18.55), "#E4D5BC", Enum.Material.SmoothPlastic, 0, true, true)
	makePart(lobbyRoot, "LobbyEastWall", Vector3.new(1.2, 9.5, 39.7), CFrame.new(122.0, 4.75, -18.55), "#E4D5BC", Enum.Material.SmoothPlastic, 0, true, true)
	makePart(lobbyRoot, "LobbyExitGlassDoors", Vector3.new(12.2, 9.5, 0.6), CFrame.new(22.5, 4.75, 0.0), "#9EC8DC", Enum.Material.Glass, 0.55, true, false)

	local sp = Instance.new("SpawnLocation")
	sp.Name = "LobbySpawn"
	sp.Anchored = true
	sp.Neutral = true
	sp.Size = Vector3.new(10, 0.5, 10)
	sp.Position = Vector3.new(44, 0.05, -18)
	sp.Transparency = 1
	sp.CanCollide = false
	sp.Parent = lobbyRoot

	for idx, vx in ipairs({ 32.0, 46.0, 60.0 }) do
		local pad = makePart(lobbyRoot, "VotePad_" .. idx, Vector3.new(10, 0.35, 8), CFrame.new(vx, 0.18, -28), seatColors[idx + 1], Enum.Material.SmoothPlastic, 0, true, true)
		pad.CanTouch = true
		pad:SetAttribute("PadId", idx)
		CollectionService:AddTag(pad, "QS_VotePad")
	end
	makePart(lobbyRoot, "Podium_1ST", Vector3.new(5.5, 2.4, 5.5), CFrame.new(84.0, 1.2, -28), "#FFE14A", Enum.Material.SmoothPlastic, 0, true, true)
	makePart(lobbyRoot, "Podium_2ND", Vector3.new(5.5, 1.7, 5.5), CFrame.new(77.5, 0.85, -28), "#D5DCE2", Enum.Material.SmoothPlastic, 0, true, true)
	makePart(lobbyRoot, "Podium_3RD", Vector3.new(5.5, 1.2, 5.5), CFrame.new(90.5, 0.6, -28), "#D48C54", Enum.Material.SmoothPlastic, 0, true, true)
	addSolid(lobbyRoot, "lobby-practice-sofa", 104.0, -20.0, 11.0, 2.8, 3.4, "low", "#8D4C3A")
	makePart(lobbyRoot, "CrtLeaderboardScreen", Vector3.new(26.0, 4.4, 0.35), CFrame.new(46.0, 2.55, -37.15), "#0B1114", Enum.Material.SmoothPlastic, 0, false, false)
	local kiosk = makePart(lobbyRoot, "PaycheckShopKiosk", Vector3.new(5.5, 4.6, 3.5), CFrame.new(18.5, 2.3, -24.0), "#C0C0C0", Enum.Material.SmoothPlastic, 0, true, true)
	kiosk.CanTouch = false
	kiosk:SetAttribute("IsShopKiosk", true)

	mapRoot.Parent = workspace
	lobbyRoot.Parent = workspace
	builtOffice, builtLobby = mapRoot, lobbyRoot
end

if builtOffice then
	Selection:Set({ builtOffice, builtLobby :: Instance })
end

-- Frame Studio viewport camera onto the generated 132x88 office (Exit at Top!)
local cam = workspace.CurrentCamera
if cam then
	cam.CFrame = CFrame.lookAt(Vector3.new(66, 118, 48), Vector3.new(66, 0, 42))
end

if recording then
	ChangeHistoryService:FinishRecording(recording, Enum.FinishRecordingOperation.Commit)
else
	ChangeHistoryService:SetWaypoint("Built Quick Sync Office Graybox (v2)")
end

print("[QuickSync] Built Workspace.OfficeMap (132x88 studs) + Workspace.BreakRoomLobby successfully! (Ctrl+Z supported)")
