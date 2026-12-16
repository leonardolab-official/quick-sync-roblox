--!strict
--[[
	OfficeMapGenerator.luau
	Builds the complete 132 x 88 stud Workspace.OfficeMap and 132 x 38 stud
	Workspace.BreakRoomLobby directly from OfficeLayoutConfig, PropsConfig, and LevelsConfig.
	Tags all parts with CollectionService tags & Attributes so Studio level artists
	can freely inspect, move, and decorate the graybox!
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared.Config.GameConfig)
local LevelsConfig = require(Shared.Config.LevelsConfig)
local OfficeLayoutConfig = require(Shared.Config.OfficeLayoutConfig)
local OfficePropFactory = require(Shared.Core.OfficePropFactory)
local PropsConfig = require(Shared.Config.PropsConfig)

local OfficeMapGenerator = {
	MAP_SCHEMA_VERSION = 5,
}

local function makePart(parent: Instance, props: { [string]: any }): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	if props.Shape then
		p.Shape = props.Shape
	end
	p.Material = props.Material or Enum.Material.SmoothPlastic
	p.Name = props.Name or "Part"
	p.Size = props.Size or Vector3.new(4, 1, 4)
	p.CFrame = props.CFrame or CFrame.new(props.Position or Vector3.zero)
	p.Color = props.Color or Color3.fromRGB(200, 200, 200)
	p.Transparency = props.Transparency or 0
	p.CanCollide = if props.CanCollide ~= nil then props.CanCollide else true
	p.CanQuery = if props.CanQuery ~= nil then props.CanQuery else true
	p.CanTouch = if props.CanTouch ~= nil then props.CanTouch else false
	p.CastShadow = if props.CastShadow ~= nil then props.CastShadow else true
	if props.CollisionGroup then
		p.CollisionGroup = props.CollisionGroup
	end
	p.Parent = parent
	return p
end

local function makeSurfaceSign(parent: Instance, name: string, text: string, pos: Vector3, size: Vector3, bgHex: string, fgHex: string)
	local board = makePart(parent, {
		Name = name,
		Size = size,
		Position = pos,
		Color = Color3.fromHex(bgHex),
		CanCollide = false,
		CanQuery = false,
		CastShadow = false,
	})
	for _, face in ipairs({ Enum.NormalId.Front, Enum.NormalId.Back }) do
		local sg = Instance.new("SurfaceGui")
		sg.Face = face
		sg.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		sg.PixelsPerStud = 36
		sg.Parent = board

		local lbl = Instance.new("TextLabel")
		lbl.Size = UDim2.fromScale(1, 1)
		lbl.BackgroundTransparency = 1
		lbl.Text = text
		lbl.Font = Enum.Font.GothamBlack
		lbl.TextScaled = true
		lbl.TextColor3 = Color3.fromHex(fgHex)
		lbl.Parent = sg
	end
	return board
end

local function buildPickupMesh(parent: Instance, node: PropsConfig.PickupNodeSpec): Model
	local m = Instance.new("Model")
	m.Name = `Pickup_{node.id}`
	m:SetAttribute("PickupId", node.id)
	m:SetAttribute("ItemType", node.itemType)

	local basePos = Vector3.new(node.x, node.y, node.z)
	local primary: Part
	if node.itemType == "cup" then
		primary = makePart(m, {
			Name = "MugBody",
			Size = Vector3.new(0.75, 0.9, 0.75),
			Position = basePos + Vector3.new(0, 0.45, 0),
			Color = Color3.fromHex("#F7F5EE"),
			CanCollide = false,
			CanQuery = false,
		})
		makePart(m, {
			Name = "CoffeeTop",
			Size = Vector3.new(0.58, 0.12, 0.58),
			Position = basePos + Vector3.new(0, 0.88, 0),
			Color = Color3.fromHex("#4B2E1E"),
			CanCollide = false,
			CanQuery = false,
			CastShadow = false,
		})
	elseif node.itemType == "can" then
		primary = makePart(m, {
			Name = "CanBody",
			Size = Vector3.new(0.62, 0.95, 0.62),
			Position = basePos + Vector3.new(0, 0.48, 0),
			Color = Color3.fromHex("#E53935"),
			CanCollide = false,
			CanQuery = false,
		})
		makePart(m, {
			Name = "CanLid",
			Size = Vector3.new(0.56, 0.08, 0.56),
			Position = basePos + Vector3.new(0, 0.95, 0),
			Color = Color3.fromHex("#C5CBD6"),
			Material = Enum.Material.Metal,
			CanCollide = false,
			CanQuery = false,
			CastShadow = false,
		})
	else
		primary = makePart(m, {
			Name = "StaplerBase",
			Size = Vector3.new(0.95, 0.25, 0.38),
			Position = basePos + Vector3.new(0, 0.14, 0),
			Color = Color3.fromHex("#2A2E33"),
			CanCollide = false,
			CanQuery = false,
		})
		makePart(m, {
			Name = "StaplerTop",
			Size = Vector3.new(0.9, 0.28, 0.35),
			CFrame = CFrame.new(basePos + Vector3.new(0, 0.38, 0)) * CFrame.Angles(0, 0, 0.08),
			Color = Color3.fromHex("#3B6EE8"),
			CanCollide = false,
			CanQuery = false,
		})
	end

	local beacon = makePart(m, {
		Name = "Beacon",
		Size = Vector3.new(0.75, 0.75, 0.75),
		CFrame = CFrame.new(basePos + Vector3.new(0, 2.5, 0)) * CFrame.Angles(math.rad(45), math.rad(45), 0),
		Color = Color3.fromHex(node.beaconHex),
		Material = Enum.Material.Neon,
		CanCollide = false,
		CanQuery = false,
		CastShadow = false,
	})
	beacon:SetAttribute("BaseY", basePos.Y + 2.5)

	m.PrimaryPart = primary
	CollectionService:AddTag(m, GameConfig.Tags.PickupNode)
	m.Parent = parent
	return m
end

function OfficeMapGenerator.build(targetWorkspace: Workspace, grayboxOnly: boolean?): (Folder, Folder)
	local defaultBaseplate = targetWorkspace:FindFirstChild("Baseplate")
	if defaultBaseplate and defaultBaseplate:IsA("BasePart") then
		defaultBaseplate:Destroy()
	end
	local defaultSpawn = targetWorkspace:FindFirstChild("SpawnLocation")
	if defaultSpawn and defaultSpawn:IsA("SpawnLocation") then
		defaultSpawn:Destroy()
	end

	local existingMap = targetWorkspace:FindFirstChild("OfficeMap")
	if existingMap then
		existingMap:Destroy()
	end
	local existingLobby = targetWorkspace:FindFirstChild("BreakRoomLobby")
	if existingLobby then
		existingLobby:Destroy()
	end

	local mapRoot = Instance.new("Folder")
	mapRoot.Name = "OfficeMap"
	mapRoot:SetAttribute("MapSchemaVersion", OfficeMapGenerator.MAP_SCHEMA_VERSION)
	CollectionService:AddTag(mapRoot, GameConfig.Tags.MapRoot)

	local floorsFolder = Instance.new("Folder")
	floorsFolder.Name = "Floors"
	floorsFolder.Parent = mapRoot

	local solidsFolder = Instance.new("Folder")
	solidsFolder.Name = "Solids"
	solidsFolder.Parent = mapRoot

	local cartsFolder = Instance.new("Folder")
	cartsFolder.Name = "DynamicCarts"
	cartsFolder.Parent = mapRoot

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

	local decorFolder = Instance.new("Folder")
	decorFolder.Name = "DecorAndLights"
	decorFolder.Parent = mapRoot

	-- 1. Main Carpet Floor, Under-Map Safety Catch Slab & Zone Rugs
	local W = GameConfig.FloorWidth
	local H = GameConfig.FloorHeight
	makePart(floorsFolder, {
		Name = "SafetyCatchFloor",
		Size = Vector3.new(320.0, 4.0, 260.0),
		Position = Vector3.new(W * 0.5, -2.5, 25.0),
		Transparency = 1,
		CanCollide = true,
		CanQuery = false,
		CastShadow = false,
	})
	makePart(floorsFolder, {
		Name = "OfficeCarpet",
		Size = Vector3.new(W + 4, 1.0, H + 4),
		Position = Vector3.new(W * 0.5, -0.5, H * 0.5),
		Color = Color3.fromHex("#B3AA9E"),
		Material = Enum.Material.Fabric,
		CastShadow = false,
	})

	local zones = {
		{ "CorridorRunner", 65.8, 30.5, 118.0, 6.2, "#A89F93", Enum.Material.Fabric },
		{ "LobbyWoodFloor", 22.0, 13.4, 41.0, 24.5, "#D9C3A2", Enum.Material.WoodPlanks },
		{ "ExitRunner", 22.5, 15.0, 8.2, 23.0, "#B7D4D4", Enum.Material.Fabric },
		{ "BossCarpet", 113.8, 74.2, 31.0, 22.0, "#D7DED8", Enum.Material.Fabric },
		{ "MeetingCarpet", 18.0, 49.0, 31.0, 23.0, "#D4CCB3", Enum.Material.Fabric },
		{ "LoungeRug", 46.5, 45.2, 15.5, 14.2, "#C9B69A", Enum.Material.Fabric },
		{ "PantryTile", 91.5, 13.5, 18.5, 23.5, "#D9D3C6", Enum.Material.SmoothPlastic },
		{ "WcTile", 116.2, 13.5, 28.5, 24.0, "#E6EAE9", Enum.Material.Marble },
	}
	for _, z in ipairs(zones) do
		makePart(floorsFolder, {
			Name = z[1] :: string,
			Size = Vector3.new(z[4] :: number, 0.06, z[5] :: number),
			Position = Vector3.new(z[2] :: number, 0.02, z[3] :: number),
			Color = Color3.fromHex(z[6] :: string),
			Material = z[7] :: Enum.Material,
			CanCollide = false,
			CanQuery = false,
			CastShadow = false,
		})
	end

	-- South Glass EXIT Glowing Mat + Vestibule Grace Zone Marker
	local ez = OfficeLayoutConfig.ExitZone
	makePart(floorsFolder, {
		Name = "ExitVestibuleStrip",
		Size = Vector3.new(14.0, 0.05, GameConfig.ExitVestibuleGraceDepth),
		Position = Vector3.new(ez.x, 0.025, ez.maxZ + GameConfig.ExitVestibuleGraceDepth * 0.5),
		Color = Color3.fromHex("#88D49E"),
		Transparency = 0.65,
		CanCollide = false,
		CanQuery = false,
		CastShadow = false,
	})

	local exitMat = makePart(floorsFolder, {
		Name = "SouthGlassExitMat",
		Size = Vector3.new(ez.maxX - ez.minX, 0.14, ez.maxZ - ez.minZ),
		Position = Vector3.new(ez.x, 0.07, ez.z),
		Color = Color3.fromHex("#3DBA6A"),
		Material = Enum.Material.Neon,
		CanCollide = false,
		CanQuery = false,
		CastShadow = false,
	})
	exitMat:SetAttribute("IsExitMat", true)
	makeSurfaceSign(decorFolder, "ExitOverheadSign", "EXIT / 出口", Vector3.new(ez.x, 7.6, 1.1), Vector3.new(5.8, 1.8, 0.35), "#147A45", "#F3FFF6")

	-- 2. Base Solids, Interior Cutaway Walls, Boss Glass & Cover Chairs
	local function buildLayoutSpec(parent: Instance, spec: OfficeLayoutConfig.LayoutPartSpec)
		local yaw = spec.yaw or 0
		local isCover = (spec.kind == "cover")
		local isGlass = (spec.kind == "glass")
		local isInterior = (spec.kind == "interior")

		local p = makePart(parent, {
			Name = spec.id,
			Size = Vector3.new(spec.w, spec.h, spec.d),
			CFrame = CFrame.new(spec.x, spec.h * 0.5, spec.z) * CFrame.Angles(0, yaw, 0),
			Color = Color3.fromHex(spec.colorHex),
			Material = if isGlass
				then Enum.Material.Glass
				elseif spec.deskId ~= nil then Enum.Material.Wood
				else Enum.Material.SmoothPlastic,
			Transparency = if isGlass then 0.62 else 0,
			CanCollide = not isCover,
			CanQuery = isInterior or isGlass or spec.kind == "tall", -- Needed for camera wall-cutaway raycasts
			CollisionGroup = if isCover then GameConfig.CollisionGroups.ChairCover else nil,
		})

		p:SetAttribute("SolidKind", spec.kind)
		if spec.cartGroup then
			p:SetAttribute("CartGroup", spec.cartGroup)
		end
		if spec.deskId then
			p:SetAttribute("DeskId", spec.deskId)
			-- Add small desktop CRT monitor prop for 90s visual flavor
			local southFacing = string.sub(spec.deskId, 1, 2) == "s-" or string.sub(spec.deskId, 1, 4) == "e-s-"
			local monYaw = if southFacing then 0 else math.pi
			makePart(decorFolder, {
				Name = `Monitor_{spec.deskId}`,
				Size = Vector3.new(2.1, 1.3, 0.45),
				CFrame = CFrame.new(spec.x, spec.h + 0.72, spec.z) * CFrame.Angles(0, monYaw, 0),
				Color = Color3.fromHex("#2B3038"),
				CanCollide = false,
				CanQuery = false,
			})
			makePart(decorFolder, {
				Name = `Screen_{spec.deskId}`,
				Size = Vector3.new(1.75, 0.98, 0.08),
				CFrame = CFrame.new(spec.x, spec.h + 0.74, spec.z + (if southFacing then -0.22 else 0.22)),
				Color = Color3.fromHex("#3B6E8C"),
				Material = Enum.Material.Neon,
				CanCollide = false,
				CanQuery = false,
				CastShadow = false,
			})
		end

		if string.sub(spec.id, 1, 8) == "planter-" then
			-- Low foliage top inside 3.4-stud cover envelope
			for i = -1, 1 do
				makePart(decorFolder, {
					Name = `{spec.id}_Bush_{i}`,
					Size = Vector3.new(1.7, 1.1, 1.5),
					Position = Vector3.new(spec.x + i * (spec.w * 0.28), spec.h - 0.15, spec.z),
					Color = Color3.fromHex(if i == 0 then "#3D7D42" else "#2F6B35"),
					Material = Enum.Material.Grass,
					CanCollide = false,
					CanQuery = false,
				})
			end
		end

		CollectionService:AddTag(p, GameConfig.Tags.Solid)
		if isInterior then
			CollectionService:AddTag(p, GameConfig.Tags.InteriorCutaway)
		end
		if isGlass then
			CollectionService:AddTag(p, GameConfig.Tags.GlassPane)
		end
		return p
	end

	for _, spec in ipairs(OfficeLayoutConfig.BaseParts) do
		buildLayoutSpec(solidsFolder, spec)
	end

	-- 3. Dynamic Carts + Anti-Jump Invisible Air Caps (Audit Fix A1)
	for cartGroup, list in pairs(OfficeLayoutConfig.CartZones) do
		local groupModel = Instance.new("Model")
		groupModel.Name = `CartGroup_{cartGroup}`
		groupModel:SetAttribute("CartGroup", cartGroup)
		groupModel.Parent = cartsFolder

		for _, spec in ipairs(list) do
			buildLayoutSpec(groupModel, spec)
			-- Belt-and-suspenders invisible blocker so carts can never be vaulted
			makePart(groupModel, {
				Name = `{spec.id}_AntiJumpCap`,
				Size = Vector3.new(spec.w, GameConfig.CartBlockerHeight, spec.d),
				Position = Vector3.new(spec.x, GameConfig.CartBlockerHeight * 0.5, spec.z),
				Transparency = 1,
				CanCollide = true,
				CanQuery = false,
				CastShadow = false,
				CollisionGroup = GameConfig.CollisionGroups.CartBlocker,
			})
		end
	end

	-- 4. Door Frames (Lintels + Side Jambs), Room Signs & Conical Pendant Ceiling Lamps (ShadowMap friendly, Audit Fix A5)
	for _, df in ipairs(OfficeLayoutConfig.DoorFrames) do
		makePart(decorFolder, {
			Name = `{df.id}_Lintel`,
			Size = Vector3.new(df.w + 0.8, 0.45, 0.95),
			Position = Vector3.new(df.x, 7.0, df.z),
			Color = Color3.fromHex("#C8C3B8"),
			CanCollide = false,
			CanQuery = false,
			CastShadow = false,
		})
		for _, sx in ipairs({ -1, 1 }) do
			makePart(decorFolder, {
				Name = `{df.id}_Jamb_{if sx < 0 then "L" else "R"}`,
				Size = Vector3.new(0.36, 6.8, 0.95),
				Position = Vector3.new(df.x + sx * (df.w * 0.5 + 0.18), 3.4, df.z),
				Color = Color3.fromHex("#C8C3B8"),
				CanCollide = false,
				CanQuery = false,
				CastShadow = false,
			})
		end
	end
	for idx, rs in ipairs(OfficeLayoutConfig.RoomSigns) do
		makeSurfaceSign(decorFolder, `RoomSign_{idx}`, rs.text, Vector3.new(rs.x, rs.y, rs.z), Vector3.new(4.8, 1.1, 0.25), "#F4F1EB", "#1C1915")
	end

	local lampCoords = {
		{ 28, 74 },
		{ 64, 74 },
		{ 55, 51 },
		{ 98, 44 },
		{ 17, 49 },
		{ 22, 15 },
		{ 116, 74 },
	}
	for idx, lc in ipairs(lampCoords) do
		OfficePropFactory.buildPendantLamp(decorFolder, idx, lc[1], lc[2])
	end

	-- 5. 8 Balanced North Bullpen Player Seat Anchors
	for _, seat in ipairs(OfficeLayoutConfig.PlayerSeats) do
		local marker = makePart(seatsFolder, {
			Name = `PlayerSeat_{seat.seatId}`,
			Size = Vector3.new(2.0, 0.2, 2.0),
			CFrame = CFrame.new(seat.x, 0.1, seat.z) * CFrame.Angles(0, seat.yaw, 0),
			Color = GameConfig.RacerColors[seat.seatId],
			Transparency = 0.55,
			CanCollide = false,
			CanQuery = false,
			CastShadow = false,
		})
		marker:SetAttribute("SeatId", seat.seatId)
		marker:SetAttribute("DeskId", seat.deskId)
		marker:SetAttribute("Yaw", seat.yaw)
		CollectionService:AddTag(marker, GameConfig.Tags.PlayerSeat)
	end

	-- 6. Fixed Interactable Prop Beacons + Blinds/Power Switch Wall Boxes
	makePart(decorFolder, {
		Name = "BlindsWallSwitch",
		Size = Vector3.new(0.6, 1.1, 0.35),
		Position = Vector3.new(96.1, 4.6, 65.8),
		Color = Color3.fromHex("#FFE14A"),
		Material = Enum.Material.Neon,
		CanCollide = false,
		CanQuery = false,
		CastShadow = false,
	})
	makePart(decorFolder, {
		Name = "MainPowerBreakerBox",
		Size = Vector3.new(1.2, 1.6, 0.4),
		Position = Vector3.new(83.4, 4.8, 26.8),
		Color = Color3.fromHex("#4B535C"),
		CanCollide = false,
		CanQuery = false,
		CastShadow = false,
	})

	for _, prop in ipairs(PropsConfig.FixedProps) do
		local beacon = makePart(propsFolder, {
			Name = `PropBeacon_{prop.id}`,
			Size = Vector3.new(0.85, 0.85, 0.85),
			CFrame = CFrame.new(prop.x, 5.6, prop.z) * CFrame.Angles(math.rad(45), math.rad(45), 0),
			Color = Color3.fromHex(prop.beaconHex),
			Material = Enum.Material.Neon,
			CanCollide = false,
			CanQuery = false,
			CastShadow = false,
		})
		beacon:SetAttribute("PropId", prop.id)
		beacon:SetAttribute("PropKind", prop.kind)
		beacon:SetAttribute("BaseY", 5.6)
		CollectionService:AddTag(beacon, GameConfig.Tags.Interactable)
	end

	-- 7. 8 Respawning Throwable Pickup Visual Models
	for _, node in ipairs(PropsConfig.PickupNodes) do
		buildPickupMesh(pickupsFolder, node)
	end

	-- 8. All Personal Objective Station Pads (Mon-Fri)
	for _, lvl in ipairs(LevelsConfig.List) do
		for _, st in ipairs(lvl.stations) do
			local ring = makePart(stationsFolder, {
				Name = st.id,
				Shape = Enum.PartType.Cylinder,
				Size = Vector3.new(0.16, 4.4, 4.4),
				CFrame = CFrame.new(st.x, 0.08, st.z) * CFrame.Angles(0, 0, math.rad(90)),
				Color = Color3.fromHex(st.colorHex),
				Material = Enum.Material.Neon,
				Transparency = 1, -- Only illuminated locally for the player assigned to this station!
				CanCollide = false,
				CanQuery = false,
				CastShadow = false,
			})
			ring:SetAttribute("StationId", st.id)
			ring:SetAttribute("DayId", lvl.id)
			CollectionService:AddTag(ring, GameConfig.Tags.ObjectiveStation)
		end
	end

	mapRoot.Parent = targetWorkspace

	-- =========================================================================
	-- BREAK ROOM / ELEVATOR LOBBY HUB (Z: -38 .. +0.7, sealed flush to South Exit)
	-- =========================================================================
	local lobbyRoot = Instance.new("Folder")
	lobbyRoot.Name = "BreakRoomLobby"
	lobbyRoot:SetAttribute("MapSchemaVersion", OfficeMapGenerator.MAP_SCHEMA_VERSION)

	local lb = OfficeLayoutConfig.Lobby.bounds
	makePart(lobbyRoot, {
		Name = "LobbyFloor",
		Size = Vector3.new(W + 8.0, 1.0, 46.0),
		Position = Vector3.new(W * 0.5, -0.5, -19.0),
		Color = Color3.fromHex("#C8BFA8"),
		Material = Enum.Material.Marble,
		CastShadow = false,
	})

	-- Hermetically sealed 9.5-stud perimeter walls around Break Room Lobby (zero void gaps!)
	local wallSpanX = (lb.maxX - lb.minX) + 1.6
	local wallSpanZ = (0.9 - lb.minZ) + 0.8
	makePart(lobbyRoot, {
		Name = "LobbyBackWall",
		Size = Vector3.new(wallSpanX, 9.5, 1.2),
		Position = Vector3.new((lb.minX + lb.maxX) * 0.5, 4.75, lb.minZ),
		Color = Color3.fromHex("#E4D5BC"),
	})
	makePart(lobbyRoot, {
		Name = "LobbyWestWall",
		Size = Vector3.new(1.2, 9.5, wallSpanZ),
		Position = Vector3.new(lb.minX, 4.75, (lb.minZ + 0.9) * 0.5),
		Color = Color3.fromHex("#E4D5BC"),
	})
	makePart(lobbyRoot, {
		Name = "LobbyEastWall",
		Size = Vector3.new(1.2, 9.5, wallSpanZ),
		Position = Vector3.new(lb.maxX, 4.75, (lb.minZ + 0.9) * 0.5),
		Color = Color3.fromHex("#E4D5BC"),
	})

	-- Translucent Glass Entrance Doors sealing Break Room from Office Floor (X: 16.5 .. 28.5, Z = 0.0)
	makePart(lobbyRoot, {
		Name = "LobbyExitGlassDoors",
		Size = Vector3.new(12.2, 9.5, 0.6),
		Position = Vector3.new(ez.x, 4.75, 0.0),
		Color = Color3.fromHex("#9EC8DC"),
		Material = Enum.Material.Glass,
		Transparency = 0.55,
		CanCollide = true,
		CanQuery = false,
		CastShadow = false,
	})
	makeSurfaceSign(
		lobbyRoot,
		"LobbyEntranceSign",
		"18:00 OFFICE DOORS — STEP ON A SHIFT PAD OR CLICK [▶ START SHIFT]\n辦公室大門 — 企上投票格或按左上角 [▶ 立即開波]",
		Vector3.new(ez.x, 6.2, -0.45),
		Vector3.new(11.4, 1.8, 0.18),
		"#000080",
		"#FFE14A"
	)

	-- Default Roblox SpawnLocation in Break Room Lobby
	local spawnLoc = Instance.new("SpawnLocation")
	spawnLoc.Name = "LobbySpawn"
	spawnLoc.Anchored = true
	spawnLoc.Neutral = true
	spawnLoc.Duration = 0
	spawnLoc.Size = Vector3.new(10, 0.5, 10)
	spawnLoc.Position = Vector3.new(OfficeLayoutConfig.Lobby.spawnPoint.x, 0.05, OfficeLayoutConfig.Lobby.spawnPoint.z)
	spawnLoc.Transparency = 1
	spawnLoc.CanCollide = false
	spawnLoc.Parent = lobbyRoot

	-- 3 Physical Floor Vote / Quick-Start Pads (Audit Fix C3)
	for _, vp in ipairs(OfficeLayoutConfig.Lobby.votePads) do
		local pad = makePart(lobbyRoot, {
			Name = `VotePad_{vp.padId}`,
			Size = Vector3.new(vp.w, 0.35, vp.d),
			Position = Vector3.new(vp.x, 0.18, vp.z),
			Color = Color3.fromHex(vp.colorHex),
			Material = Enum.Material.SmoothPlastic,
			CanTouch = true,
		})
		pad:SetAttribute("PadId", vp.padId)
		CollectionService:AddTag(pad, GameConfig.Tags.VotePad)

		local sg = Instance.new("SurfaceGui")
		sg.Name = "PadDisplay"
		sg.Face = Enum.NormalId.Top
		sg.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		sg.PixelsPerStud = 28
		sg.Parent = pad

		local title = Instance.new("TextLabel")
		title.Name = "VoteLabel"
		title.Size = UDim2.fromScale(1, 1)
		title.BackgroundTransparency = 1
		title.Font = Enum.Font.GothamBlack
		title.TextScaled = true
		title.TextColor3 = Color3.new(1, 1, 1)
		title.TextStrokeTransparency = 0.2
		title.Text = `STEP TO START SHIFT #{vp.padId}`
		title.Parent = sg
	end

	-- 3D Elevator Victory Podium (1st / 2nd / 3rd pedestals)
	local pod = OfficeLayoutConfig.Lobby.podium
	for label, spec in pairs({ ["1ST"] = pod.first, ["2ND"] = pod.second, ["3RD"] = pod.third }) do
		local ped = makePart(lobbyRoot, {
			Name = `Podium_{label}`,
			Size = Vector3.new(5.5, spec.y, 5.5),
			Position = Vector3.new(spec.x, spec.y * 0.5, spec.z),
			Color = if label == "1ST"
				then Color3.fromHex("#FFE14A")
				elseif label == "2ND" then Color3.fromHex("#D5DCE2")
				else Color3.fromHex("#D48C54"),
		})
		makeSurfaceSign(lobbyRoot, `PodiumSign_{label}`, label, Vector3.new(spec.x, spec.y * 0.5, spec.z + 2.85), Vector3.new(4.2, 1.0, 0.12), "#1A1A1A", "#FFFFFF")
		ped:SetAttribute("PodiumRank", label)
	end

	-- FTUE Stealth Practice Corner (3.4-stud sofa for Training Bear, Audit Fix C2)
	buildLayoutSpec(lobbyRoot, OfficeLayoutConfig.Lobby.practiceSofa)
	makeSurfaceSign(
		lobbyRoot,
		"PracticeCornerSign",
		"PRACTICE STEALTH: CROUCH BEHIND SOFA!\n練習潛行：踎低匿喺梳化後面！",
		Vector3.new(104.0, 5.2, -37.2),
		Vector3.new(18.0, 2.4, 0.3),
		"#000080",
		"#FFFFE1"
	)

	-- Global Fastest-Time CRT Wall Leaderboard + Live Terminal Screen
	makeSurfaceSign(
		lobbyRoot,
		"CrtLeaderboardHeader",
		"FASTEST CLOCK-OUTS (18:00 RECORD BOARD)",
		Vector3.new(46.0, 5.8, -37.2),
		Vector3.new(26.0, 1.5, 0.3),
		"#121820",
		"#7ED321"
	)
	makePart(lobbyRoot, {
		Name = "CrtLeaderboardScreen",
		Size = Vector3.new(26.0, 4.4, 0.35),
		Position = Vector3.new(46.0, 2.55, -37.15),
		Color = Color3.fromHex("#0B1114"),
		CanCollide = false,
		CanQuery = false,
		CastShadow = false,
	})

	-- Physical Win95 Paycheck Supply & Cubicle Shop Kiosk in Break Room (opens via intentional ProximityPrompt, never forced!)
	local shopKiosk = makePart(lobbyRoot, {
		Name = "PaycheckShopKiosk",
		Size = Vector3.new(5.5, 4.6, 3.5),
		Position = Vector3.new(18.5, 2.3, -24.0),
		Color = Color3.fromHex("#C0C0C0"),
		CanTouch = false,
	})
	shopKiosk:SetAttribute("IsShopKiosk", true)

	local shopPrompt = Instance.new("ProximityPrompt")
	shopPrompt.Name = "ShopKioskPrompt"
	shopPrompt.ObjectText = "PAYCHECK.EXE"
	shopPrompt.ActionText = "Open Shop & Cosmetics"
	shopPrompt.HoldDuration = 0
	shopPrompt.KeyboardKeyCode = Enum.KeyCode.E
	shopPrompt.GamepadKeyCode = Enum.KeyCode.ButtonX
	shopPrompt.ClickablePrompt = true
	shopPrompt.RequiresLineOfSight = false
	shopPrompt.MaxActivationDistance = 9.5
	shopPrompt.Parent = shopKiosk

	-- Live 3D Desk Decor Preview Pedestal next to Shop Kiosk
	makePart(lobbyRoot, {
		Name = "ShopDecorPreviewPedestal",
		Size = Vector3.new(2.8, 2.8, 2.4),
		Position = Vector3.new(23.2, 1.4, -24.0),
		Color = Color3.fromHex("#C4A16A"),
		Material = Enum.Material.Wood,
	})

	makeSurfaceSign(
		lobbyRoot,
		"PaycheckShopSign",
		"PAYCHECK SHOP $ [PRESS E]\n領呔 · 暗器 · 辦公枱佈置",
		Vector3.new(18.5, 5.5, -24.0),
		Vector3.new(6.8, 1.8, 0.3),
		"#000080",
		"#FFE14A"
	)

	lobbyRoot.Parent = targetWorkspace

	if not grayboxOnly then
		OfficePropFactory.convertGrayboxWorkspace(mapRoot, lobbyRoot)
	end

	return mapRoot, lobbyRoot
end

return table.freeze(OfficeMapGenerator)
