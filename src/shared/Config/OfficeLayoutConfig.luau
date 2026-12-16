--!strict
--[[
	OfficeLayoutConfig.luau
	Authoritative 132 x 88 stud office geometry + 132 x 38 stud Break Room Lobby
	(Z: -38 .. 0, immediately beyond the South Glass Exit at the TOP of the screen).
	Used by both OfficeMapGenerator / Command-Bar Map Builder AND MapSolids fallback.
]]

local VisionMath = require(script.Parent.Parent.Core.VisionMath)

export type LayoutPartSpec = {
	id: string,
	x: number,
	z: number,
	w: number,
	d: number,
	h: number,
	kind: VisionMath.SolidKind,
	colorHex: string,
	material: string?,
	yaw: number?,
	deskId: string?,
	isCart: boolean?,
	cartGroup: string?,
}

local COLORS = {
	Wall = "#F4EEE3",
	Baseboard = "#8A837C",
	Desk = "#C4A16A",
	Glass = "#9EC8DC",
	Copier = "#D8DCE2",
	Sofa = "#8D4C3A",
	LoungeChair = "#6E7B86",
	TableGlass = "#B7C694",
	Plant = "#2F6B35",
	PlanterBox = "#D7C7AD",
	Cabinet = "#6B5344",
	Fridge = "#E7EBEF",
	Sink = "#E4E3D8",
	Stall = "#D5DDDA",
	Chair = "#2A2E33",
	Cart = "#8D959C",
}

local function box(
	id: string,
	x: number,
	z: number,
	w: number,
	d: number,
	kind: VisionMath.SolidKind,
	h: number,
	colorHex: string,
	extra: { [string]: any }?
): LayoutPartSpec
	local spec: any = {
		id = id,
		x = x,
		z = z,
		w = w,
		d = d,
		h = h,
		kind = kind,
		colorHex = colorHex,
	}
	if extra then
		for k, v in pairs(extra) do
			spec[k] = v
		end
	end
	return spec
end

local function wallV(
	id: string,
	x: number,
	z1: number,
	z2: number,
	kind: VisionMath.SolidKind,
	h: number,
	colorHex: string?,
	thick: number?
): LayoutPartSpec
	return box(id, x, (z1 + z2) * 0.5, thick or 0.8, math.abs(z2 - z1), kind, h, colorHex or COLORS.Wall)
end

local function wallH(
	id: string,
	z: number,
	x1: number,
	x2: number,
	kind: VisionMath.SolidKind,
	h: number,
	colorHex: string?,
	thick: number?
): LayoutPartSpec
	return box(id, (x1 + x2) * 0.5, z, math.abs(x2 - x1), thick or 0.8, kind, h, colorHex or COLORS.Wall)
end

local DESK_COLS = { 10.0, 24.5, 39.0, 53.5, 68.0, 82.5 }
local EAST_COLS = { 78.0, 91.2, 104.4, 117.6 }
local NORTH_Z_N = 75.8
local NORTH_Z_S = 72.4
local EAST_Z_N = 46.4
local EAST_Z_S = 43.0
local DESK_W = 5.8
local DESK_D = 2.9

local EXIT_ZONE: VisionMath.ExitBounds = {
	minX = 17.0,
	maxX = 28.0,
	minZ = 0.6,
	maxZ = 6.8,
	x = 22.5,
	z = 3.7,
}

-- 6-stud Vestibule Grace Zone right before Exit Mat (Audit Fix C4: blocks exit mug-camping stuns)
local VESTIBULE_GRACE_ZONE = {
	minX = 15.5,
	maxX = 29.5,
	minZ = 0.6,
	maxZ = 12.8,
}

-- 8 Balanced North Bullpen Player Cubicle Chairs (Cols 2..5, South & North rows)
local PLAYER_SEATS = {
	{ seatId = 1, deskId = "s-24.5", x = 24.5, z = 69.2, yaw = math.pi },
	{ seatId = 2, deskId = "s-39", x = 39.0, z = 69.2, yaw = math.pi },
	{ seatId = 3, deskId = "s-53.5", x = 53.5, z = 69.2, yaw = math.pi },
	{ seatId = 4, deskId = "s-68", x = 68.0, z = 69.2, yaw = math.pi },
	{ seatId = 5, deskId = "n-24.5", x = 24.5, z = 79.0, yaw = 0 },
	{ seatId = 6, deskId = "n-39", x = 39.0, z = 79.0, yaw = 0 },
	{ seatId = 7, deskId = "n-53.5", x = 53.5, z = 79.0, yaw = 0 },
	{ seatId = 8, deskId = "n-68", x = 68.0, z = 79.0, yaw = 0 },
}

local PLAYER_DESK_SET: { [string]: boolean } = {}
for _, s in ipairs(PLAYER_SEATS) do
	PLAYER_DESK_SET[s.deskId] = true
end

local function buildBaseParts(): ({ LayoutPartSpec }, { { deskId: string, x: number, z: number, yaw: number } })
	local parts: { LayoutPartSpec } = {}
	local colleagueSeats: { { deskId: string, x: number, z: number, yaw: number } } = {}

	-- 1. Perimeter Walls (9.5 studs tall)
	table.insert(parts, wallH("perim-north", 87.2, 0.7, 131.3, "tall", 9.5))
	table.insert(parts, wallV("perim-west", 0.7, 0.7, 87.2, "tall", 9.5))
	table.insert(parts, wallV("perim-east", 131.3, 0.7, 87.2, "tall", 9.5))
	table.insert(parts, wallH("perim-south-w", 0.7, 0.7, 17.0, "tall", 9.5))
	table.insert(parts, wallH("perim-south-e", 0.7, 28.0, 131.3, "tall", 9.5))

	-- 2. Boss Glass Office (NE, 9.5 studs tall, 8.5-stud door at X: 98.0 .. 106.5)
	table.insert(parts, wallV("boss-glass-w", 96.5, 61.6, 87.2, "glass", 9.5, COLORS.Glass, 0.5))
	table.insert(parts, wallH("boss-glass-sw", 61.6, 96.5, 98.0, "glass", 9.5, COLORS.Glass, 0.5))
	table.insert(parts, wallH("boss-glass-se", 61.6, 106.5, 130.9, "glass", 9.5, COLORS.Glass, 0.5))

	-- 3. Meeting Room (West, 7.2-stud interior cutaway walls, 8.6-stud North bypass door & 9.5-stud South door)
	table.insert(parts, wallV("meet-wall-e", 35.0, 36.2, 62.0, "interior", 7.2))
	table.insert(parts, wallH("meet-wall-nw", 62.0, 1.1, 12.6, "interior", 7.2))
	table.insert(parts, wallH("meet-wall-ne", 62.0, 21.2, 35.0, "interior", 7.2))
	table.insert(parts, wallH("meet-wall-s", 36.2, 1.1, 25.5, "interior", 7.2))

	-- 4. South Service Room Dividers (7.2-stud interior walls + 8.6..10.6 stud doorways!)
	local divXs = { 43.4, 65.0, 81.5, 101.4 }
	for idx, x in ipairs(divXs) do
		table.insert(parts, wallV(`service-div-{idx}`, x, 1.1, 26.4, "interior", 7.2))
	end
	table.insert(parts, wallH("service-corridor-1", 26.4, 1.1, 17.2, "interior", 7.2))
	table.insert(parts, wallH("service-corridor-2", 26.4, 27.8, 49.2, "interior", 7.2))
	table.insert(parts, wallH("service-corridor-3", 26.4, 57.8, 70.0, "interior", 7.2))
	table.insert(parts, wallH("service-corridor-4", 26.4, 78.6, 89.2, "interior", 7.2))
	table.insert(parts, wallH("service-corridor-5", 26.4, 97.8, 106.0, "interior", 7.2))
	table.insert(parts, wallH("service-corridor-6", 26.4, 114.6, 130.9, "interior", 7.2))

	-- 5. WC Privacy Baffle, Sink & Stalls
	table.insert(parts, wallV("wc-baffle", 115.0, 20.4, 26.0, "interior", 7.2))
	table.insert(parts, box("wc-sink", 103.4, 14.4, 2.5, 7.2, "low", 3.4, COLORS.Sink))
	for idx, sx in ipairs({ 113.0, 119.0, 125.0 }) do
		table.insert(parts, wallV(`wc-stall-{idx}`, sx, 2.0, 14.5, "interior", 7.0, COLORS.Stall, 0.6))
	end

	-- 6. North Desk Pod (6 cols x 2 rows = 12 desks: 8 Player Seats + 4 Outer Ambient Colleague Seats)
	for _, cx in ipairs(DESK_COLS) do
		local idN = `n-{cx}`
		local idS = `s-{cx}`
		table.insert(parts, box(`desk-{idN}`, cx, NORTH_Z_N, DESK_W, DESK_D, "low", 3.4, COLORS.Desk, { deskId = idN }))
		table.insert(parts, box(`desk-{idS}`, cx, NORTH_Z_S, DESK_W, DESK_D, "low", 3.4, COLORS.Desk, { deskId = idS }))

		local chairZN = NORTH_Z_N + 3.2
		local chairZS = NORTH_Z_S - 3.2
		table.insert(parts, box(`chair-{idN}`, cx, chairZN, 2.1, 2.1, "cover", 2.8, COLORS.Chair, { yaw = 0 }))
		table.insert(parts, box(`chair-{idS}`, cx, chairZS, 2.1, 2.1, "cover", 2.8, COLORS.Chair, { yaw = math.pi }))

		if not PLAYER_DESK_SET[idN] then
			table.insert(colleagueSeats, { deskId = idN, x = cx, z = chairZN, yaw = 0 })
		end
		if not PLAYER_DESK_SET[idS] then
			table.insert(colleagueSeats, { deskId = idS, x = cx, z = chairZS, yaw = math.pi })
		end
	end
	for i = 1, #DESK_COLS - 1 do
		local midX = (DESK_COLS[i] + DESK_COLS[i + 1]) * 0.5
		table.insert(parts, wallV(`north-div-{i}`, midX, NORTH_Z_S - 1.7, NORTH_Z_N + 1.7, "low", 3.6, COLORS.Desk, 0.6))
	end

	-- 7. East Desk Pod (4 cols x 2 rows = 8 Ambient Colleague Seats)
	for _, cx in ipairs(EAST_COLS) do
		local idN = `e-n-{cx}`
		local idS = `e-s-{cx}`
		table.insert(parts, box(`desk-{idN}`, cx, EAST_Z_N, DESK_W, DESK_D, "low", 3.4, COLORS.Desk, { deskId = idN }))
		table.insert(parts, box(`desk-{idS}`, cx, EAST_Z_S, DESK_W, DESK_D, "low", 3.4, COLORS.Desk, { deskId = idS }))

		local chairZN = EAST_Z_N + 3.2
		local chairZS = EAST_Z_S - 3.2
		table.insert(parts, box(`chair-{idN}`, cx, chairZN, 2.1, 2.1, "cover", 2.8, COLORS.Chair, { yaw = 0 }))
		table.insert(parts, box(`chair-{idS}`, cx, chairZS, 2.1, 2.1, "cover", 2.8, COLORS.Chair, { yaw = math.pi }))

		table.insert(colleagueSeats, { deskId = idN, x = cx, z = chairZN, yaw = 0 })
		table.insert(colleagueSeats, { deskId = idS, x = cx, z = chairZS, yaw = math.pi })
	end
	for i = 1, #EAST_COLS - 1 do
		local midX = (EAST_COLS[i] + EAST_COLS[i + 1]) * 0.5
		table.insert(parts, wallV(`east-div-{i}`, midX, EAST_Z_S - 1.7, EAST_Z_N + 1.7, "low", 3.6, COLORS.Desk, 0.6))
	end

	-- 8. Meeting Room Table & 6 Cover Chairs
	table.insert(parts, box("meeting-table", 17.0, 49.2, 11.2, 4.3, "low", 3.4, COLORS.Desk))
	for idx, ox in ipairs({ -3.8, 0.0, 3.8 }) do
		table.insert(parts, box(`chair-meet-n-{idx}`, 17.0 + ox, 52.3, 2.1, 2.1, "cover", 2.8, COLORS.Chair, { yaw = 0 }))
		table.insert(parts, box(`chair-meet-s-{idx}`, 17.0 + ox, 46.1, 2.1, 2.1, "cover", 2.8, COLORS.Chair, { yaw = math.pi }))
	end

	-- 9. Breakout Lounge (Center)
	table.insert(parts, box("lounge-sofa", 46.5, 49.2, 10.6, 2.5, "low", 3.4, COLORS.Sofa))
	table.insert(parts, box("lounge-coffee", 46.5, 44.5, 7.0, 3.1, "low", 3.0, COLORS.TableGlass))
	table.insert(parts, box("lounge-chair-w", 44.0, 40.2, 2.4, 2.4, "low", 3.2, COLORS.LoungeChair, { yaw = math.pi }))
	table.insert(parts, box("lounge-chair-e", 49.0, 40.2, 2.4, 2.4, "low", 3.2, COLORS.LoungeChair, { yaw = math.pi }))

	-- 10. Low Corridor Planter Cover Islands (3.4 studs tall)
	table.insert(parts, box("planter-c1", 62.1, 35.0, 7.0, 2.0, "low", 3.4, COLORS.PlanterBox))
	table.insert(parts, box("planter-c2", 88.2, 35.0, 7.0, 2.0, "low", 3.4, COLORS.PlanterBox))
	table.insert(parts, box("planter-n1", 61.2, 61.5, 6.6, 2.0, "low", 3.4, COLORS.PlanterBox))

	-- 11. Reception & South Lobby Furniture
	table.insert(parts, box("reception-desk", 11.0, 19.1, 7.8, 2.8, "low", 3.5, COLORS.Desk))
	table.insert(parts, box("chair-reception", 11.0, 22.4, 2.1, 2.1, "cover", 2.8, COLORS.Chair, { yaw = 0 }))
	table.insert(parts, box("lobby-chair-1", 39.8, 15.3, 2.3, 2.3, "low", 3.2, COLORS.LoungeChair))
	table.insert(parts, box("lobby-chair-2", 39.8, 19.0, 2.3, 2.3, "low", 3.2, COLORS.LoungeChair))
	table.insert(parts, box("lobby-chair-3", 39.8, 22.7, 2.3, 2.3, "low", 3.2, COLORS.LoungeChair))
	table.insert(parts, box("lobby-table", 35.6, 19.0, 3.1, 7.6, "low", 3.0, COLORS.TableGlass))
	table.insert(parts, box("lobby-plant-sw", 15.0, 2.4, 1.9, 1.9, "low", 3.4, COLORS.Plant))
	table.insert(parts, box("lobby-plant-se", 30.0, 2.4, 1.9, 1.9, "low", 3.4, COLORS.Plant))

	-- 12. Print Room, Store Room, Pantry & Boss Office Furniture
	table.insert(parts, box("copier-machine", 48.0, 18.5, 4.1, 3.2, "low", 3.5, COLORS.Copier))
	table.insert(parts, box("print-cabinet", 51.0, 3.0, 7.6, 1.9, "low", 3.4, COLORS.Cabinet))
	table.insert(parts, box("print-files", 61.5, 9.0, 2.2, 6.2, "low", 3.6, COLORS.Cabinet))

	table.insert(parts, box("store-shelf-w", 68.2, 11.8, 3.0, 10.0, "low", 3.6, COLORS.Cabinet))
	table.insert(parts, box("store-shelf-e", 78.2, 11.8, 3.0, 10.0, "low", 3.6, COLORS.Cabinet))

	table.insert(parts, box("pantry-counter", 88.0, 5.5, 7.0, 2.2, "low", 3.4, COLORS.Desk))
	table.insert(parts, box("pantry-fridge", 97.0, 5.8, 3.2, 3.2, "low", 4.8, COLORS.Fridge))
	table.insert(parts, box("pantry-table", 90.5, 18.5, 6.6, 2.9, "low", 3.4, COLORS.Desk))

	table.insert(parts, box("boss-desk", 116.0, 74.3, 8.6, 3.3, "low", 3.4, COLORS.Desk))
	table.insert(parts, box("chair-boss", 116.0, 78.2, 2.1, 2.1, "cover", 2.8, COLORS.Chair, { yaw = 0 }))
	table.insert(parts, box("boss-credenza", 124.0, 82.8, 7.3, 2.0, "low", 3.4, COLORS.Cabinet))

	return parts, colleagueSeats
end

local BASE_PARTS, COLLEAGUE_SEATS = buildBaseParts()

-- Dynamic Day Carts (with anti-jump blockers built by OfficeMapGenerator)
local CART_ZONES: { [string]: { LayoutPartSpec } } = {
	west = {
		box("cart-west", 4.2, 66.6, 4.4, 6.8, "low", 3.6, COLORS.Cart, { isCart = true, cartGroup = "west" }),
	},
	center = {
		box("cart-center", 38.5, 35.3, 5.2, 2.8, "low", 3.6, COLORS.Cart, { isCart = true, cartGroup = "center" }),
	},
	east = {
		box("cart-east", 71.5, 55.3, 4.8, 3.4, "low", 3.6, COLORS.Cart, { isCart = true, cartGroup = "east" }),
	},
}

-- Door Frames & Room Signs for Architectural Readability
local DOOR_FRAMES = {
	{ id = "door-meet-s", x = 30.25, z = 36.2, w = 9.5 },
	{ id = "door-meet-n", x = 16.9, z = 62.0, w = 8.6 },
	{ id = "door-lobby", x = 22.5, z = 26.4, w = 10.6 },
	{ id = "door-print", x = 53.5, z = 26.4, w = 8.6 },
	{ id = "door-store", x = 74.3, z = 26.4, w = 8.6 },
	{ id = "door-pantry", x = 93.5, z = 26.4, w = 8.6 },
	{ id = "door-wc", x = 110.3, z = 26.4, w = 8.6 },
	{ id = "door-boss", x = 102.25, z = 61.6, w = 8.5 },
	{ id = "door-exit", x = 22.5, z = 0.7, w = 11.0 },
}

local ROOM_SIGNS = {
	{ text = "MEETING / 會議室", x = 21.0, y = 6.2, z = 35.6 },
	{ text = "PRINT / 影印房", x = 46.5, y = 6.2, z = 27.0 },
	{ text = "STORE / 雜物房", x = 67.5, y = 6.2, z = 27.0 },
	{ text = "PANTRY / 茶水間", x = 85.0, y = 6.2, z = 27.0 },
	{ text = "WC / 洗手間", x = 103.8, y = 6.2, z = 27.0 },
	{ text = "BOSS / 老細房", x = 112.0, y = 6.8, z = 61.0 },
}

-- Physical Break Room / Elevator Lobby Hub (Z: -38 .. +0.7, flush with South Exit wall)
local LOBBY_SPEC = {
	center = { x = 66.0, z = -20.0 },
	bounds = { minX = 10.0, maxX = 122.0, minZ = -38.0, maxZ = 0.7 },
	spawnPoint = { x = 44.0, z = -18.0 },
	votePads = {
		{ padId = 1, x = 32.0, z = -28.0, w = 10.0, d = 8.0, colorHex = "#5B8DEF" },
		{ padId = 2, x = 46.0, z = -28.0, w = 10.0, d = 8.0, colorHex = "#2FA044" },
		{ padId = 3, x = 60.0, z = -28.0, w = 10.0, d = 8.0, colorHex = "#F0B429" },
	},
	podium = {
		first = { x = 84.0, y = 2.4, z = -28.0 },
		second = { x = 77.5, y = 1.7, z = -28.0 },
		third = { x = 90.5, y = 1.2, z = -28.0 },
	},
	-- FTUE Stealth Practice Corner with a real 3.4-stud sofa & patrolling Training Bear (Audit Fix C2)
	practiceSofa = box("lobby-practice-sofa", 104.0, -20.0, 11.0, 2.8, "low", 3.4, COLORS.Sofa),
	trainingBearWaypoints = {
		{ x = 98.0, z = -13.0, pause = 1.4, face = math.pi },
		{ x = 110.0, z = -13.0, pause = 1.4, face = math.pi },
	},
}

local OfficeLayoutConfig = {
	Colors = COLORS,
	ExitZone = EXIT_ZONE,
	VestibuleGraceZone = VESTIBULE_GRACE_ZONE,
	PlayerSeats = PLAYER_SEATS,
	ColleagueSeats = COLLEAGUE_SEATS,
	BaseParts = BASE_PARTS,
	CartZones = CART_ZONES,
	DoorFrames = DOOR_FRAMES,
	RoomSigns = ROOM_SIGNS,
	Lobby = LOBBY_SPEC,
}

function OfficeLayoutConfig.toSolidBox(spec: LayoutPartSpec): VisionMath.SolidBox
	return {
		id = spec.id,
		minX = spec.x - spec.w * 0.5,
		maxX = spec.x + spec.w * 0.5,
		minZ = spec.z - spec.d * 0.5,
		maxZ = spec.z + spec.d * 0.5,
		kind = spec.kind,
		h = spec.h,
		isCart = spec.isCart,
	}
end

function OfficeLayoutConfig.getFallbackSolids(activeCarts: { string }?): { VisionMath.SolidBox }
	local list: { VisionMath.SolidBox } = table.create(#BASE_PARTS + 4)
	for _, p in ipairs(BASE_PARTS) do
		table.insert(list, OfficeLayoutConfig.toSolidBox(p))
	end
	if activeCarts then
		for _, cartKey in ipairs(activeCarts) do
			local group = CART_ZONES[cartKey]
			if group then
				for _, c in ipairs(group) do
					table.insert(list, OfficeLayoutConfig.toSolidBox(c))
				end
			end
		end
	end
	table.insert(list, OfficeLayoutConfig.toSolidBox(LOBBY_SPEC.practiceSofa))
	return list
end

return table.freeze(OfficeLayoutConfig)
