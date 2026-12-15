--!strict
--[[
	OfficePropFactory.luau
	Procedural 3D Retro-90s Corporate Furniture & Prop Mesh Library + Graybox Converter.
	- Builds multi-part 3D assemblies for every office furniture item, fixed sabotage prop,
	  respawning throwable pickup, Mon-Fri objective prop, and Break Room Lobby fixture.
	- Preserves 100% exact AABB collision & vision-cone geometry (`QS_Solid` hitboxes stay
	  identical to `OfficeLayoutConfig.luau`), guaranteeing zero pathfinding or cover regressions.
	- Supports 1-line external Blender/FBX `rbxassetid://` MeshId overrides via `MeshAssetOverrides`,
	  AND exposes `convertGrayboxWorkspace()` so Studio level designers can convert raw graybox
	  blocks into full 3D furniture & props at any time.
]]

local CollectionService = game:GetService("CollectionService")

local GameConfig = require(script.Parent.Parent.Config.GameConfig)
local LevelsConfig = require(script.Parent.Parent.Config.LevelsConfig)
local OfficeLayoutConfig = require(script.Parent.Parent.Config.OfficeLayoutConfig)
local PropsConfig = require(script.Parent.Parent.Config.PropsConfig)

export type MeshOverrideSpec = {
	meshId: string,
	textureId: string?,
	scaleMul: Vector3?,
}

-- Optional artist FBX/OBJ SpecialMesh overrides (leave meshId == "" to use built-in 3D assemblies!)
local MESH_OVERRIDES: { [string]: MeshOverrideSpec } = {
	workstation_desk = { meshId = "" },
	swivel_chair = { meshId = "" },
	sofa = { meshId = "" },
	armchair = { meshId = "" },
	copier = { meshId = "" },
	fridge = { meshId = "" },
	rolling_cart = { meshId = "" },
	desk_phone = { meshId = "" },
	pickup_cup = { meshId = "" },
	pickup_can = { meshId = "" },
	pickup_stapler = { meshId = "" },
}

local OfficePropFactory = {
	MeshAssetOverrides = MESH_OVERRIDES,
}

type DetailOpts = {
	name: string?,
	shape: Enum.PartType?,
	material: Enum.Material?,
	transparency: number?,
	castShadow: boolean?,
}

local function addDetail(
	parent: Instance,
	rootCf: CFrame,
	localOffset: CFrame,
	size: Vector3,
	hex: string,
	opts: DetailOpts?
): Part
	local p = Instance.new("Part")
	p.Name = if opts and opts.name then opts.name else "Detail"
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	if opts and opts.shape then
		p.Shape = opts.shape
	end
	p.Material = if opts and opts.material then opts.material else Enum.Material.SmoothPlastic
	local trans = if opts and opts.transparency ~= nil then opts.transparency else 0
	p.Transparency = trans
	p:SetAttribute("BaseTransparency", trans)
	p.CastShadow = if opts and opts.castShadow ~= nil
		then opts.castShadow
		else (math.max(size.X, size.Y, size.Z) >= 1.2 and trans < 0.3)
	p.Size = size
	p.CFrame = rootCf * localOffset
	p.Color = Color3.fromHex(hex)
	p.Parent = parent
	return p
end

local function addCylY(
	parent: Instance,
	rootCf: CFrame,
	localPos: Vector3,
	height: number,
	diameter: number,
	hex: string,
	mat: Enum.Material?,
	name: string?
): Part
	-- Roblox PartType.Cylinder axis is along local X; rotate 90° around Z so cylinder stands vertically along Y
	return addDetail(
		parent,
		rootCf,
		CFrame.new(localPos) * CFrame.Angles(0, 0, math.rad(90)),
		Vector3.new(height, diameter, diameter),
		hex,
		{
			name = name,
			shape = Enum.PartType.Cylinder,
			material = mat or Enum.Material.SmoothPlastic,
			castShadow = height >= 1.2,
		}
	)
end

local function tryBuildOverrideModel(
	parent: Instance,
	category: string,
	modelName: string,
	floorCf: CFrame,
	size: Vector3,
	fallbackHex: string
): Model?
	local ov = MESH_OVERRIDES[category]
	if not ov or ov.meshId == "" then
		return nil
	end
	local m = Instance.new("Model")
	m.Name = modelName
	local p = addDetail(m, floorCf, CFrame.new(0, size.Y * 0.5, 0), size, fallbackHex, { name = "CustomMeshPart" })
	local sm = Instance.new("SpecialMesh")
	sm.MeshType = Enum.MeshType.FileMesh
	sm.MeshId = ov.meshId
	if ov.textureId and ov.textureId ~= "" then
		sm.TextureId = ov.textureId
	end
	sm.Scale = if ov.scaleMul then size * ov.scaleMul else size
	sm.Parent = p
	m.Parent = parent
	return m
end

-- Reusable Desktop CRT Monitor + Keyboard + Mouse sub-assembly (local +Z faces the user!)
local function addDesktopCrtRig(model: Instance, deskFloorCf: CFrame, deskH: number, offsetX: number, faceSignZ: number, screenHex: string?)
	local userRot = if faceSignZ > 0 then CFrame.identity else CFrame.Angles(0, math.pi, 0)
	local rigCf = deskFloorCf * CFrame.new(offsetX, deskH, -faceSignZ * 0.36) * userRot

	-- Swivel base & tilt neck
	addDetail(model, rigCf, CFrame.new(0, 0.05, 0), Vector3.new(0.85, 0.10, 0.75), "#8D959C", { name = "CrtBase" })
	addCylY(model, rigCf, Vector3.new(0, 0.20, -0.05), 0.24, 0.26, "#7A828A", Enum.Material.Metal, "CrtNeck")
	-- Chunky 90s CRT rear shell & front bezel
	addDetail(model, rigCf, CFrame.new(0, 0.76, -0.32), Vector3.new(1.55, 0.92, 0.68), "#CFCBC0", { name = "CrtRearShell" })
	addDetail(model, rigCf, CFrame.new(0, 0.78, 0.06), Vector3.new(1.98, 1.24, 0.34), "#D8D4C8", { name = "CrtBezel" })
	addDetail(
		model,
		rigCf,
		CFrame.new(0, 0.80, 0.22),
		Vector3.new(1.66, 0.94, 0.05),
		screenHex or "#2A7B88",
		{ name = "CrtScreen", material = Enum.Material.Neon, castShadow = false }
	)
	-- Win95 Taskbar strip & green power LED
	addDetail(model, rigCf, CFrame.new(0, 0.37, 0.24), Vector3.new(1.64, 0.09, 0.03), "#C0C0C0", { castShadow = false })
	addDetail(
		model,
		rigCf,
		CFrame.new(0.74, 0.24, 0.23),
		Vector3.new(0.10, 0.06, 0.04),
		"#7ED321",
		{ material = Enum.Material.Neon, castShadow = false }
	)

	-- Beige Mechanical Keyboard & Mousepad + Mouse in front of monitor (+Z toward user)
	addDetail(model, rigCf, CFrame.new(-0.14, 0.04, 0.82), Vector3.new(1.52, 0.08, 0.52), "#DFDCD2", { name = "Keyboard", castShadow = false })
	addDetail(model, rigCf, CFrame.new(-0.14, 0.085, 0.81), Vector3.new(1.36, 0.03, 0.36), "#B8B4A8", { castShadow = false })
	addDetail(model, rigCf, CFrame.new(0.92, 0.015, 0.84), Vector3.new(0.52, 0.03, 0.48), "#1F4E78", { name = "Mousepad", castShadow = false })
	addDetail(model, rigCf, CFrame.new(0.92, 0.055, 0.84), Vector3.new(0.22, 0.07, 0.32), "#DFDCD2", { name = "Mouse", castShadow = false })
end

-- =========================================================================
-- 1. OFFICE FURNITURE 3D ASSEMBLIES (Exact-fitted to LayoutPartSpec bounds)
-- =========================================================================

function OfficePropFactory.buildWorkstationDesk(parent: Instance, floorCf: CFrame, w: number, h: number, d: number, deskId: string): Model
	local ov = tryBuildOverrideModel(parent, "workstation_desk", `Mesh_Desk_{deskId}`, floorCf, Vector3.new(w, h, d), "#C4A16A")
	if ov then
		return ov
	end

	local m = Instance.new("Model")
	m.Name = `Mesh_Desk_{deskId}`
	local southFacing = string.sub(deskId, 1, 2) == "s-" or string.sub(deskId, 1, 4) == "e-s-"
	local userSideZ = if southFacing then -1 else 1

	-- Woodgrain tabletop slab + dark PVC edge band
	addDetail(m, floorCf, CFrame.new(0, h - 0.11, 0), Vector3.new(w, 0.22, d), "#C4A16A", {
		name = "TableTop",
		material = Enum.Material.Wood,
	})
	addDetail(m, floorCf, CFrame.new(0, h - 0.23, 0), Vector3.new(w - 0.08, 0.06, d - 0.08), "#4A3B2C", { castShadow = false })

	-- 4 powder-coated steel legs + leveler glides
	local legH = h - 0.22
	for _, lx in ipairs({ -1, 1 }) do
		for _, lz in ipairs({ -1, 1 }) do
			local px = lx * (w * 0.44)
			local pz = lz * (d * 0.40)
			addDetail(m, floorCf, CFrame.new(px, legH * 0.5, pz), Vector3.new(0.20, legH, 0.20), "#3A4046", {
				name = "SteelLeg",
				material = Enum.Material.Metal,
			})
		end
	end

	-- Modesty privacy panel on back edge (-userSideZ)
	addDetail(
		m,
		floorCf,
		CFrame.new(0, h * 0.56, -userSideZ * (d * 0.39)),
		Vector3.new(w * 0.86, h * 0.58, 0.14),
		"#9A825C",
		{ name = "ModestyPanel", material = Enum.Material.Wood }
	)

	-- Under-desk 2-drawer pedestal cabinet (placed opposite ShopService cubicle decor side!)
	local pedSideX = -userSideZ * (w * 0.30)
	addDetail(m, floorCf, CFrame.new(pedSideX, (h - 0.35) * 0.5 + 0.12, 0), Vector3.new(1.45, h - 0.42, d * 0.78), "#495057", {
		name = "DrawerPedestal",
		material = Enum.Material.Metal,
	})
	for _, dy in ipairs({ 1.05, 2.05 }) do
		addDetail(
			m,
			floorCf,
			CFrame.new(pedSideX, dy, userSideZ * (d * 0.40)),
			Vector3.new(0.55, 0.10, 0.08),
			"#C5CBD6",
			{ material = Enum.Material.Metal, castShadow = false }
		)
	end

	-- Desktop Win95 CRT Monitor, Keyboard & Mouse facing the chair
	addDesktopCrtRig(m, floorCf, h, 0.0, userSideZ, "#2E748A")

	m.Parent = parent
	return m
end

function OfficePropFactory.buildSwivelChair(parent: Instance, floorCf: CFrame, w: number, h: number, d: number, id: string): Model
	local ov = tryBuildOverrideModel(parent, "swivel_chair", `Mesh_{id}`, floorCf, Vector3.new(w, h, d), "#2A2E33")
	if ov then
		return ov
	end

	local m = Instance.new("Model")
	m.Name = `Mesh_{id}`

	-- 5-spoke star base & casters (local -Z faces desk, +Z is backrest)
	for i = 0, 4 do
		local ang = math.rad(i * 72)
		local legCf = CFrame.Angles(0, ang, 0) * CFrame.new(0, 0.22, 0.46)
		addDetail(m, floorCf, legCf, Vector3.new(0.14, 0.10, 0.88), "#B7BFBA", {
			material = Enum.Material.Metal,
			castShadow = false,
		})
		local wheelPos = Vector3.new(math.sin(ang) * 0.82, 0.11, math.cos(ang) * 0.82)
		addCylY(m, floorCf, wheelPos, 0.18, 0.22, "#1A1D20", Enum.Material.SmoothPlastic, "Caster")
	end

	-- Chrome gas-lift cylinder
	addCylY(m, floorCf, Vector3.new(0, 0.78, 0), 1.15, 0.22, "#C5CBD6", Enum.Material.Metal, "GasLift")

	-- Seat cushion & armrests
	local seatW = math.min(1.72, w * 0.84)
	local seatD = math.min(1.68, d * 0.82)
	addDetail(m, floorCf, CFrame.new(0, 1.40, -0.04), Vector3.new(seatW, 0.26, seatD), "#2A2E33", {
		name = "SeatCushion",
		material = Enum.Material.Fabric,
	})
	for _, sx in ipairs({ -1, 1 }) do
		addDetail(m, floorCf, CFrame.new(sx * (seatW * 0.52), 1.74, 0.05), Vector3.new(0.12, 0.56, 0.14), "#1E2226", { castShadow = false })
		addDetail(m, floorCf, CFrame.new(sx * (seatW * 0.52), 2.02, -0.02), Vector3.new(0.20, 0.10, 0.86), "#2A2E33", { castShadow = false })
	end

	-- Lumbar spine & contoured backrest (+Z)
	addDetail(m, floorCf, CFrame.new(0, 1.88, seatD * 0.46), Vector3.new(0.24, 0.95, 0.14), "#1E2226", { castShadow = false })
	addDetail(
		m,
		floorCf,
		CFrame.new(0, math.min(h - 0.54, 2.24), seatD * 0.40) * CFrame.Angles(math.rad(6), 0, 0),
		Vector3.new(seatW * 0.92, 1.06, 0.24),
		"#2A2E33",
		{ name = "Backrest", material = Enum.Material.Fabric }
	)

	m.Parent = parent
	return m
end

function OfficePropFactory.buildCubicleDivider(parent: Instance, floorCf: CFrame, w: number, h: number, d: number, id: string): Model
	local m = Instance.new("Model")
	m.Name = `Mesh_{id}`
	-- Acoustic fabric tackboard core
	addDetail(m, floorCf, CFrame.new(0, h * 0.52, 0), Vector3.new(math.max(0.2, w - 0.14), h - 0.28, math.max(0.2, d - 0.14)), "#8E979E", {
		name = "TackboardFabric",
		material = Enum.Material.Fabric,
	})
	-- Top & side charcoal aluminum trim rails
	addDetail(m, floorCf, CFrame.new(0, h - 0.08, 0), Vector3.new(w, 0.16, d), "#3D434A", {
		name = "TopCap",
		material = Enum.Material.Metal,
	})
	addDetail(m, floorCf, CFrame.new(0, 0.08, 0), Vector3.new(w + 0.35, 0.14, 0.28), "#3D434A", {
		material = Enum.Material.Metal,
		castShadow = false,
	})
	m.Parent = parent
	return m
end

function OfficePropFactory.buildSofa(parent: Instance, floorCf: CFrame, w: number, h: number, d: number, id: string): Model
	local ov = tryBuildOverrideModel(parent, "sofa", `Mesh_{id}`, floorCf, Vector3.new(w, h, d), "#8D4C3A")
	if ov then
		return ov
	end

	local m = Instance.new("Model")
	m.Name = `Mesh_{id}`
	-- Wood feet
	for _, lx in ipairs({ -1, 1 }) do
		for _, lz in ipairs({ -1, 1 }) do
			addDetail(m, floorCf, CFrame.new(lx * (w * 0.44), 0.18, lz * (d * 0.36)), Vector3.new(0.26, 0.36, 0.26), "#3E2723", {
				material = Enum.Material.Wood,
				castShadow = false,
			})
		end
	end
	-- Base deck, high 3.4-stud crouch-cover backrest (+Z), armrests & 3 seat cushions
	addDetail(m, floorCf, CFrame.new(0, 0.78, 0), Vector3.new(w, 0.86, d), "#8D4C3A", {
		name = "SofaBase",
		material = Enum.Material.Fabric,
	})
	addDetail(m, floorCf, CFrame.new(0, h * 0.55 + 0.25, d * 0.34), Vector3.new(w, h - 0.55, d * 0.32), "#7D4030", {
		name = "SofaBackrest",
		material = Enum.Material.Fabric,
	})
	for _, sx in ipairs({ -1, 1 }) do
		addDetail(m, floorCf, CFrame.new(sx * (w * 0.45), 1.48, -0.06), Vector3.new(w * 0.10, 1.12, d * 0.88), "#7D4030", {
			name = "Armrest",
			material = Enum.Material.Fabric,
		})
	end
	local innerW = w * 0.78
	local cushW = (innerW - 0.24) / 3
	for i = -1, 1 do
		addDetail(
			m,
			floorCf,
			CFrame.new(i * (cushW + 0.08), 1.34, -d * 0.10),
			Vector3.new(cushW, 0.34, d * 0.66),
			"#A86852",
			{ name = "SeatCushion", material = Enum.Material.Fabric, castShadow = false }
		)
	end
	m.Parent = parent
	return m
end

function OfficePropFactory.buildLoungeArmchair(parent: Instance, floorCf: CFrame, w: number, h: number, d: number, id: string): Model
	local ov = tryBuildOverrideModel(parent, "armchair", `Mesh_{id}`, floorCf, Vector3.new(w, h, d), "#6E7B86")
	if ov then
		return ov
	end

	local m = Instance.new("Model")
	m.Name = `Mesh_{id}`
	for _, lx in ipairs({ -1, 1 }) do
		for _, lz in ipairs({ -1, 1 }) do
			addDetail(m, floorCf, CFrame.new(lx * (w * 0.38), 0.20, lz * (d * 0.38)), Vector3.new(0.20, 0.40, 0.20), "#3E2723", {
				material = Enum.Material.Wood,
				castShadow = false,
			})
		end
	end
	addDetail(m, floorCf, CFrame.new(0, 0.85, 0), Vector3.new(w, 0.90, d), "#6E7B86", { material = Enum.Material.Fabric })
	addDetail(m, floorCf, CFrame.new(0, 1.40, -0.10), Vector3.new(w * 0.70, 0.28, d * 0.70), "#85939E", {
		material = Enum.Material.Fabric,
		castShadow = false,
	})
	addDetail(m, floorCf, CFrame.new(0, h * 0.62, d * 0.34), Vector3.new(w, h - 0.80, d * 0.30), "#5D6973", {
		material = Enum.Material.Fabric,
	})
	for _, sx in ipairs({ -1, 1 }) do
		addDetail(m, floorCf, CFrame.new(sx * (w * 0.41), 1.55, -0.05), Vector3.new(w * 0.18, 0.90, d * 0.84), "#5D6973", {
			material = Enum.Material.Fabric,
		})
	end
	m.Parent = parent
	return m
end

function OfficePropFactory.buildGlassCoffeeTable(parent: Instance, floorCf: CFrame, w: number, h: number, d: number, id: string): Model
	local m = Instance.new("Model")
	m.Name = `Mesh_{id}`
	-- Chrome frame rails & 4 legs
	for _, lx in ipairs({ -1, 1 }) do
		for _, lz in ipairs({ -1, 1 }) do
			addDetail(m, floorCf, CFrame.new(lx * (w * 0.44), (h - 0.12) * 0.5, lz * (d * 0.42)), Vector3.new(0.18, h - 0.12, 0.18), "#C5CBD6", {
				material = Enum.Material.Metal,
			})
		end
	end
	addDetail(m, floorCf, CFrame.new(0, h - 0.20, 0), Vector3.new(w * 0.92, 0.10, d * 0.88), "#AEB6BF", {
		material = Enum.Material.Metal,
		castShadow = false,
	})
	-- Lower wood magazine shelf + magazines
	addDetail(m, floorCf, CFrame.new(0, 0.95, 0), Vector3.new(w * 0.84, 0.12, d * 0.78), "#C4A16A", {
		material = Enum.Material.Wood,
	})
	addDetail(m, floorCf, CFrame.new(-0.5, 1.05, 0.1), Vector3.new(1.1, 0.08, 0.85), "#3B6EE8", { castShadow = false })
	addDetail(m, floorCf, CFrame.new(0.55, 1.05, -0.15) * CFrame.Angles(0, 0.25, 0), Vector3.new(1.0, 0.08, 0.8), "#E07A3D", { castShadow = false })

	-- Tempered green-tinted glass top
	addDetail(m, floorCf, CFrame.new(0, h - 0.06, 0), Vector3.new(w, 0.14, d), "#B7D4C8", {
		name = "TemperedGlassTop",
		material = Enum.Material.Glass,
		transparency = 0.36,
		castShadow = false,
	})

	if id == "lobby-table" then
		-- Small centerpiece tabletop succulent pot
		addCylY(m, floorCf, Vector3.new(0, h + 0.22, 0), 0.44, 0.58, "#D7C7AD", Enum.Material.SmoothPlastic, "CenterPot")
		addDetail(m, floorCf, CFrame.new(0, h + 0.56, 0), Vector3.new(0.76, 0.52, 0.76), "#3D7D42", {
			shape = Enum.PartType.Ball,
			material = Enum.Material.Grass,
			castShadow = false,
		})
	end

	m.Parent = parent
	return m
end

function OfficePropFactory.buildPlanterIsland(parent: Instance, floorCf: CFrame, w: number, h: number, d: number, id: string): Model
	local m = Instance.new("Model")
	m.Name = `Mesh_{id}`
	-- Architectural stone trough (2.15 studs) + recessed soil + sculpted low hedges capped strictly at h (3.4 studs!)
	local boxH = 2.10
	addDetail(m, floorCf, CFrame.new(0, boxH * 0.5, 0), Vector3.new(w, boxH, d), "#D7C7AD", {
		name = "PlanterTrough",
		material = Enum.Material.Concrete,
	})
	addDetail(m, floorCf, CFrame.new(0, boxH + 0.05, 0), Vector3.new(w - 0.25, 0.12, d - 0.25), "#4B3B2C", {
		name = "SoilBed",
		material = Enum.Material.Ground,
		castShadow = false,
	})
	local count = math.max(3, math.floor(w / 2.1))
	for i = 1, count do
		local frac = if count > 1 then (i - 1) / (count - 1) - 0.5 else 0
		local bx = frac * (w - 1.7)
		local bushH = if i % 2 == 0 then 1.24 else 1.12
		local hex = if i % 2 == 0 then "#3D7D42" else "#2F6B35"
		addDetail(
			m,
			floorCf,
			CFrame.new(bx, math.min(h - bushH * 0.5, boxH + bushH * 0.5), 0),
			Vector3.new(1.75, bushH, d * 0.88),
			hex,
			{ name = `Hedge_{i}`, material = Enum.Material.Grass }
		)
	end
	m.Parent = parent
	return m
end

function OfficePropFactory.buildPottedPlant(parent: Instance, floorCf: CFrame, w: number, h: number, d: number, id: string): Model
	local m = Instance.new("Model")
	m.Name = `Mesh_{id}`
	local diam = math.min(w, d)
	addCylY(m, floorCf, Vector3.new(0, 0.72, 0), 1.44, diam * 0.80, "#C49A76", Enum.Material.Concrete, "TerracottaPot")
	addCylY(m, floorCf, Vector3.new(0, 1.38, 0), 0.18, diam * 0.88, "#B38864", Enum.Material.Concrete, "PotRim")
	addDetail(m, floorCf, CFrame.new(0, 1.95, 0), Vector3.new(0.22, 1.1, 0.22), "#6D4C41", { material = Enum.Material.Wood, castShadow = false })

	local canopies = {
		{ Vector3.new(0, h - 0.62, 0), Vector3.new(diam * 0.94, 1.22, diam * 0.94), "#2F6B35" },
		{ Vector3.new(-0.28, h - 1.05, 0.22), Vector3.new(diam * 0.72, 0.92, diam * 0.72), "#3D7D42" },
		{ Vector3.new(0.30, h - 0.95, -0.20), Vector3.new(diam * 0.70, 0.90, diam * 0.70), "#24552A" },
	}
	for _, c in ipairs(canopies) do
		addDetail(m, floorCf, CFrame.new(c[1]), c[2], c[3], {
			shape = Enum.PartType.Ball,
			material = Enum.Material.Grass,
		})
	end
	m.Parent = parent
	return m
end

function OfficePropFactory.buildMeetingTable(parent: Instance, floorCf: CFrame, w: number, h: number, d: number, id: string): Model
	local m = Instance.new("Model")
	m.Name = `Mesh_{id}`
	addDetail(m, floorCf, CFrame.new(0, h - 0.13, 0), Vector3.new(w, 0.26, d), "#B68D58", {
		name = "ConferenceTop",
		material = Enum.Material.Wood,
	})
	-- Central brushed-steel AV / cable hatch
	addDetail(m, floorCf, CFrame.new(0, h + 0.01, 0), Vector3.new(w * 0.38, 0.04, 0.55), "#495057", {
		material = Enum.Material.Metal,
		castShadow = false,
	})
	-- Twin architectural pedestal legs
	for _, sx in ipairs({ -1, 1 }) do
		addDetail(m, floorCf, CFrame.new(sx * (w * 0.30), (h - 0.26) * 0.5, 0), Vector3.new(0.95, h - 0.26, d * 0.58), "#3A4046", {
			material = Enum.Material.Metal,
		})
	end
	-- Scattered briefing folders
	addDetail(m, floorCf, CFrame.new(-3.2, h + 0.03, -1.1) * CFrame.Angles(0, 0.15, 0), Vector3.new(1.1, 0.05, 1.4), "#F0B429", { castShadow = false })
	addDetail(m, floorCf, CFrame.new(2.8, h + 0.03, 1.0) * CFrame.Angles(0, -0.22, 0), Vector3.new(1.1, 0.05, 1.4), "#5B8DEF", { castShadow = false })
	m.Parent = parent
	return m
end

function OfficePropFactory.buildExecutiveDesk(parent: Instance, floorCf: CFrame, w: number, h: number, d: number, id: string): Model
	local m = Instance.new("Model")
	m.Name = `Mesh_{id}`
	-- Rich mahogany top, front full modesty wall & dual drawer pedestals
	addDetail(m, floorCf, CFrame.new(0, h - 0.14, 0), Vector3.new(w, 0.28, d), "#7F4F24", {
		material = Enum.Material.Wood,
	})
	addDetail(m, floorCf, CFrame.new(0, (h - 0.28) * 0.5, -d * 0.36), Vector3.new(w * 0.90, h - 0.28, 0.24), "#582F0E", {
		material = Enum.Material.Wood,
	})
	for _, sx in ipairs({ -1, 1 }) do
		addDetail(m, floorCf, CFrame.new(sx * (w * 0.34), (h - 0.28) * 0.5, 0.08), Vector3.new(w * 0.24, h - 0.28, d * 0.84), "#582F0E", {
			material = Enum.Material.Wood,
		})
	end
	-- Dark leather blotter, gold "BOSS" nameplate facing visitor (-Z), & Executive CRT facing Boss (+Z)
	addDetail(m, floorCf, CFrame.new(0, h + 0.02, 0.35), Vector3.new(2.8, 0.04, 1.6), "#1C1917", { castShadow = false })
	addDetail(m, floorCf, CFrame.new(-2.4, h + 0.20, -d * 0.34), Vector3.new(1.45, 0.38, 0.26), "#D4AF37", {
		name = "BossNameplate",
		material = Enum.Material.Metal,
		castShadow = false,
	})
	addDesktopCrtRig(m, floorCf, h, 1.35, 1, "#1D3557")
	m.Parent = parent
	return m
end

function OfficePropFactory.buildReceptionDesk(parent: Instance, floorCf: CFrame, w: number, h: number, d: number, id: string): Model
	local m = Instance.new("Model")
	m.Name = `Mesh_{id}`
	local workH = h - 0.45
	-- Main curved/paneled front body + lower work surface + raised front transaction counter (-Z faces lobby!)
	addDetail(m, floorCf, CFrame.new(0, workH * 0.5, 0), Vector3.new(w, workH, d), "#C4A16A", {
		material = Enum.Material.Wood,
	})
	addDetail(m, floorCf, CFrame.new(0, h - 0.22, -d * 0.32), Vector3.new(w, 0.45, d * 0.36), "#8D6E63", {
		name = "TransactionRiser",
		material = Enum.Material.Wood,
	})
	addDetail(m, floorCf, CFrame.new(0, h + 0.03, -d * 0.32), Vector3.new(w + 0.16, 0.10, d * 0.44), "#EFECE4", {
		material = Enum.Material.Marble,
		castShadow = false,
	})
	-- Guest sign-in binder & Ada's CRT monitor facing +Z (receptionist chair is at Z=22.4)
	addDetail(m, floorCf, CFrame.new(-2.1, h + 0.10, -d * 0.30), Vector3.new(1.2, 0.08, 0.9), "#2FA044", { castShadow = false })
	addDesktopCrtRig(m, floorCf, workH, 1.4, 1, "#2A7B88")
	m.Parent = parent
	return m
end

function OfficePropFactory.buildCopierMachine(parent: Instance, floorCf: CFrame, w: number, h: number, d: number, id: string): Model
	local ov = tryBuildOverrideModel(parent, "copier", `Mesh_{id}`, floorCf, Vector3.new(w, h, d), "#D8DCE2")
	if ov then
		return ov
	end

	local m = Instance.new("Model")
	m.Name = `Mesh_{id}`
	local bodyH = h * 0.76
	-- Main Xerox beige/grey chassis + lower paper drawers
	addDetail(m, floorCf, CFrame.new(0, bodyH * 0.5, 0), Vector3.new(w * 0.86, bodyH, d * 0.90), "#D8DCE2", { name = "CopierChassis" })
	for _, dy in ipairs({ 0.65, 1.35 }) do
		addDetail(m, floorCf, CFrame.new(0, dy, d * 0.46), Vector3.new(w * 0.72, 0.52, 0.06), "#C4C9D0", { castShadow = false })
		addDetail(m, floorCf, CFrame.new(0, dy, d * 0.49), Vector3.new(0.75, 0.10, 0.06), "#5C646D", { castShadow = false })
	end
	-- Scanner platen glass + ADF hinged top feeder lid
	addDetail(m, floorCf, CFrame.new(-0.15, bodyH + 0.05, 0), Vector3.new(w * 0.62, 0.08, d * 0.68), "#5EC8FF", {
		material = Enum.Material.Neon,
		transparency = 0.25,
		castShadow = false,
	})
	addDetail(m, floorCf, CFrame.new(-0.10, bodyH + 0.28, 0), Vector3.new(w * 0.74, 0.34, d * 0.76), "#BFC5CC", { name = "DocumentFeeder" })
	-- Side paper output catch tray + fresh printed stack
	addDetail(m, floorCf, CFrame.new(-w * 0.48, bodyH * 0.72, 0) * CFrame.Angles(0, 0, math.rad(14)), Vector3.new(0.65, 0.08, d * 0.56), "#8D959C", { castShadow = false })
	addDetail(m, floorCf, CFrame.new(-w * 0.45, bodyH * 0.76, 0) * CFrame.Angles(0, 0, math.rad(14)), Vector3.new(0.50, 0.08, d * 0.46), "#FFFFFF", { castShadow = false })
	-- Glowing green LCD console & Start button
	addDetail(m, floorCf, CFrame.new(w * 0.26, bodyH + 0.08, d * 0.32), Vector3.new(0.95, 0.12, 0.52), "#3A4046", { castShadow = false })
	addDetail(m, floorCf, CFrame.new(w * 0.22, bodyH + 0.15, d * 0.32), Vector3.new(0.46, 0.04, 0.24), "#7ED321", {
		material = Enum.Material.Neon,
		castShadow = false,
	})
	m.Parent = parent
	return m
end

function OfficePropFactory.buildCabinetOrCredenza(parent: Instance, floorCf: CFrame, w: number, h: number, d: number, id: string): Model
	local m = Instance.new("Model")
	m.Name = `Mesh_{id}`
	local isTallFiles = (d > w)
	addDetail(m, floorCf, CFrame.new(0, h * 0.5, 0), Vector3.new(w, h - 0.14, d), "#6B5344", {
		material = Enum.Material.Wood,
	})
	addDetail(m, floorCf, CFrame.new(0, h - 0.07, 0), Vector3.new(w + 0.08, 0.14, d + 0.08), "#8A6A56", {
		material = Enum.Material.Wood,
	})

	if isTallFiles then
		-- Lateral filing drawers facing West (-X into Print Room)
		for idx = -1, 1 do
			for row = 1, 3 do
				local dz = idx * (d * 0.30)
				local dy = row * (h * 0.27)
				addDetail(m, floorCf, CFrame.new(-w * 0.51, dy, dz), Vector3.new(0.06, h * 0.22, d * 0.26), "#5A4538", { castShadow = false })
				addDetail(m, floorCf, CFrame.new(-w * 0.54, dy + 0.12, dz), Vector3.new(0.05, 0.14, 0.34), "#F4F1EB", { castShadow = false })
				addDetail(m, floorCf, CFrame.new(-w * 0.55, dy - 0.06, dz), Vector3.new(0.06, 0.08, 0.45), "#C5CBD6", {
					material = Enum.Material.Metal,
					castShadow = false,
				})
			end
		end
	else
		-- Horizontal credenza doors + tabletop binders
		local faceZ = if id == "boss-credenza" then -1 else 1
		for idx = -1, 1 do
			local dx = idx * (w * 0.30)
			addDetail(m, floorCf, CFrame.new(dx, h * 0.48, faceZ * (d * 0.51)), Vector3.new(w * 0.27, h * 0.72, 0.06), "#5A4538", { castShadow = false })
			addDetail(m, floorCf, CFrame.new(dx + 0.5, h * 0.52, faceZ * (d * 0.54)), Vector3.new(0.08, 0.38, 0.06), "#C5CBD6", {
				material = Enum.Material.Metal,
				castShadow = false,
			})
		end
		-- Color-coded ring binders on top
		local binderColors = { "#3B6EE8", "#C81E1E", "#2FA044", "#F0B429" }
		for b = 1, 4 do
			addDetail(m, floorCf, CFrame.new(-w * 0.32 + b * 0.32, h + 0.34, 0), Vector3.new(0.24, 0.68, 0.62), binderColors[b], { castShadow = false })
		end
	end
	m.Parent = parent
	return m
end

function OfficePropFactory.buildStoreRoomRack(parent: Instance, floorCf: CFrame, w: number, h: number, d: number, id: string): Model
	local m = Instance.new("Model")
	m.Name = `Mesh_{id}`
	-- 4 industrial steel corner uprights + 3 horizontal shelf decks + archive boxes & paper reams
	for _, lx in ipairs({ -1, 1 }) do
		for _, lz in ipairs({ -1, 0, 1 }) do
			addDetail(m, floorCf, CFrame.new(lx * (w * 0.45), h * 0.5, lz * (d * 0.46)), Vector3.new(0.18, h, 0.18), "#495057", {
				material = Enum.Material.Metal,
			})
		end
	end
	for _, sy in ipairs({ 0.35, 1.85, h - 0.10 }) do
		addDetail(m, floorCf, CFrame.new(0, sy, 0), Vector3.new(w, 0.14, d), "#7F634C", {
			material = Enum.Material.Wood,
		})
	end
	-- Archive banker boxes & white copy paper reams on shelves
	for idx = -2, 2 do
		local bz = idx * (d * 0.18)
		local isBox = (idx % 2 == 0)
		addDetail(
			m,
			floorCf,
			CFrame.new(0, 0.92, bz),
			Vector3.new(w * 0.72, 0.95, 1.35),
			if isBox then "#C49E6C" else "#ECECEC",
			{ castShadow = false }
		)
		addDetail(
			m,
			floorCf,
			CFrame.new(0.08, 2.42, bz),
			Vector3.new(w * 0.68, 0.92, 1.28),
			if isBox then "#F4F1EB" else "#B89160",
			{ castShadow = false }
		)
	end
	m.Parent = parent
	return m
end

function OfficePropFactory.buildPantryCounter(parent: Instance, floorCf: CFrame, w: number, h: number, d: number, id: string): Model
	local m = Instance.new("Model")
	m.Name = `Mesh_{id}`
	-- Shaker lower cabinets + butcher-block counter
	addDetail(m, floorCf, CFrame.new(0, (h - 0.22) * 0.5, 0), Vector3.new(w * 0.96, h - 0.22, d * 0.92), "#F4EEE3", { name = "CabinetBase" })
	addDetail(m, floorCf, CFrame.new(0, h - 0.11, 0), Vector3.new(w, 0.22, d), "#C4A16A", {
		material = Enum.Material.Wood,
	})
	for idx = -1, 1 do
		addDetail(m, floorCf, CFrame.new(idx * (w * 0.30), h * 0.46, d * 0.48), Vector3.new(w * 0.27, h * 0.68, 0.06), "#E4DDD0", { castShadow = false })
	end

	-- 3D 90s Microwave Oven on left-center (aligns with PropsConfig `microwave` at X=87.5, Z=6.4!)
	local mwCf = floorCf * CFrame.new(-0.55, h, 0.05)
	addDetail(m, mwCf, CFrame.new(0, 0.56, 0), Vector3.new(2.05, 1.12, 1.42), "#E8E4D8", { name = "MicrowaveBody" })
	addDetail(m, mwCf, CFrame.new(-0.26, 0.56, 0.72), Vector3.new(1.22, 0.74, 0.06), "#1C242C", {
		name = "MicrowaveWindow",
		material = Enum.Material.Glass,
		transparency = 0.2,
		castShadow = false,
	})
	addDetail(m, mwCf, CFrame.new(0.45, 0.56, 0.75), Vector3.new(0.08, 0.68, 0.10), "#5C646D", { castShadow = false })
	addDetail(m, mwCf, CFrame.new(0.72, 0.82, 0.73), Vector3.new(0.36, 0.16, 0.04), "#7ED321", {
		name = "MicrowaveClock",
		material = Enum.Material.Neon,
		castShadow = false,
	})

	-- Inset stainless sink + gooseneck chrome faucet + office coffee maker on right
	addDetail(m, floorCf, CFrame.new(1.95, h + 0.02, 0), Vector3.new(1.65, 0.06, 1.35), "#B7BFBA", {
		material = Enum.Material.Metal,
		castShadow = false,
	})
	addDetail(m, floorCf, CFrame.new(1.95, h + 0.04, 0), Vector3.new(1.35, 0.05, 1.05), "#495057", { castShadow = false })
	addCylY(m, floorCf, Vector3.new(1.95, h + 0.45, -0.52), 0.85, 0.12, "#D5DCE2", Enum.Material.Metal, "FaucetNeck")
	addDetail(m, floorCf, CFrame.new(1.95, h + 0.84, -0.28), Vector3.new(0.12, 0.12, 0.52), "#D5DCE2", {
		material = Enum.Material.Metal,
		castShadow = false,
	})

	-- Office Drip Coffee Brewer
	addDetail(m, floorCf, CFrame.new(-2.45, h + 0.62, -0.15), Vector3.new(0.95, 1.24, 1.05), "#2A2E33", { name = "CoffeeBrewer" })
	addCylY(m, floorCf, Vector3.new(-2.45, h + 0.36, 0.12), 0.58, 0.66, "#4B2E1E", Enum.Material.Glass, "CoffeeCarafe")

	m.Parent = parent
	return m
end

function OfficePropFactory.buildPantryFridge(parent: Instance, floorCf: CFrame, w: number, h: number, d: number, id: string): Model
	local ov = tryBuildOverrideModel(parent, "fridge", `Mesh_{id}`, floorCf, Vector3.new(w, h, d), "#E7EBEF")
	if ov then
		return ov
	end

	local m = Instance.new("Model")
	m.Name = `Mesh_{id}`
	-- Lower fridge compartment + top freezer door + dark rubber gasket + chrome handles & sticky notes
	local splitY = h * 0.66
	addDetail(m, floorCf, CFrame.new(0, splitY * 0.5, 0), Vector3.new(w, splitY - 0.06, d), "#E7EBEF", { name = "FridgeLower" })
	addDetail(m, floorCf, CFrame.new(0, splitY + (h - splitY) * 0.5, 0), Vector3.new(w, (h - splitY) - 0.06, d), "#EDF1F5", { name = "FreezerUpper" })
	addDetail(m, floorCf, CFrame.new(0, splitY, 0), Vector3.new(w + 0.02, 0.08, d + 0.02), "#5C646D", { castShadow = false })
	-- Handles facing +Z (into Pantry room)
	addDetail(m, floorCf, CFrame.new(-w * 0.34, splitY * 0.62, d * 0.53), Vector3.new(0.12, 1.35, 0.14), "#B7BFBA", {
		material = Enum.Material.Metal,
		castShadow = false,
	})
	addDetail(m, floorCf, CFrame.new(-w * 0.34, splitY + 0.65, d * 0.53), Vector3.new(0.12, 0.85, 0.14), "#B7BFBA", {
		material = Enum.Material.Metal,
		castShadow = false,
	})
	-- Sticky note reminders ("DO NOT STEAL MY LUNCHBOX!")
	addDetail(m, floorCf, CFrame.new(0.42, splitY * 0.75, d * 0.51), Vector3.new(0.42, 0.42, 0.03), "#FFE14A", { castShadow = false })
	addDetail(m, floorCf, CFrame.new(0.15, splitY + 0.72, d * 0.51), Vector3.new(0.38, 0.38, 0.03), "#FF5A4A", { castShadow = false })
	m.Parent = parent
	return m
end

function OfficePropFactory.buildPantryTable(parent: Instance, floorCf: CFrame, w: number, h: number, d: number, id: string): Model
	local m = Instance.new("Model")
	m.Name = `Mesh_{id}`
	addDetail(m, floorCf, CFrame.new(0, h - 0.12, 0), Vector3.new(w, 0.24, d), "#D4B483", {
		material = Enum.Material.Wood,
	})
	for _, lx in ipairs({ -1, 1 }) do
		for _, lz in ipairs({ -1, 1 }) do
			addCylY(m, floorCf, Vector3.new(lx * (w * 0.42), (h - 0.24) * 0.5, lz * (d * 0.38)), h - 0.24, 0.22, "#B7BFBA", Enum.Material.Metal, "TableLeg")
		end
	end
	-- Napkin dispenser
	addDetail(m, floorCf, CFrame.new(-1.4, h + 0.24, 0), Vector3.new(0.45, 0.48, 0.36), "#C5CBD6", {
		material = Enum.Material.Metal,
		castShadow = false,
	})
	m.Parent = parent
	return m
end

function OfficePropFactory.buildWcVanitySink(parent: Instance, floorCf: CFrame, w: number, h: number, d: number, id: string): Model
	local m = Instance.new("Model")
	m.Name = `Mesh_{id}`
	-- Marble vanity counter + under-apron + 2 recessed porcelain basins, chrome taps & wall mirror (West side -X)
	addDetail(m, floorCf, CFrame.new(0, h - 0.25, 0), Vector3.new(w, 0.50, d), "#E4E3D8", {
		material = Enum.Material.Marble,
	})
	addDetail(m, floorCf, CFrame.new(-0.15, (h - 0.50) * 0.5, 0), Vector3.new(w * 0.78, h - 0.50, d * 0.92), "#CFCBC0", {})
	for _, sz in ipairs({ -1.8, 1.8 }) do
		addCylY(m, floorCf, Vector3.new(0.15, h + 0.03, sz), 0.08, 1.45, "#FFFFFF", Enum.Material.SmoothPlastic, "SinkBasin")
		addCylY(m, floorCf, Vector3.new(0.15, h + 0.06, sz), 0.06, 1.15, "#9EC8DC", Enum.Material.Glass, "BasinWater")
		addCylY(m, floorCf, Vector3.new(-0.68, h + 0.30, sz), 0.55, 0.14, "#C5CBD6", Enum.Material.Metal, "Tap")
		addDetail(m, floorCf, CFrame.new(-0.44, h + 0.54, sz), Vector3.new(0.52, 0.10, 0.12), "#C5CBD6", {
			material = Enum.Material.Metal,
			castShadow = false,
		})
	end
	-- Wall mirror mounted on West divider (-X)
	addDetail(m, floorCf, CFrame.new(-w * 0.48, h + 1.65, 0), Vector3.new(0.12, 2.75, d * 0.88), "#B7BFBA", {
		material = Enum.Material.Metal,
		castShadow = false,
	})
	addDetail(m, floorCf, CFrame.new(-w * 0.43, h + 1.65, 0), Vector3.new(0.06, 2.50, d * 0.82), "#D7EBFA", {
		name = "VanityMirror",
		material = Enum.Material.Glass,
		transparency = 0.25,
		castShadow = false,
	})
	m.Parent = parent
	return m
end

function OfficePropFactory.buildWcToilet(parent: Instance, worldPos: Vector3, yaw: number, name: string): Model
	local m = Instance.new("Model")
	m.Name = name
	local cf = CFrame.new(worldPos.X, 0, worldPos.Z) * CFrame.Angles(0, yaw, 0)
	addCylY(m, cf, Vector3.new(0, 0.62, 0.15), 1.24, 1.15, "#F7F7F5", Enum.Material.SmoothPlastic, "Pedestal")
	addCylY(m, cf, Vector3.new(0, 1.32, 0.22), 0.28, 1.55, "#FFFFFF", Enum.Material.SmoothPlastic, "BowlRim")
	addCylY(m, cf, Vector3.new(0, 1.36, 0.22), 0.08, 1.15, "#5EC8FF", Enum.Material.Neon, "ToiletWater")
	addDetail(m, cf, CFrame.new(0, 2.15, -0.58), Vector3.new(1.55, 1.55, 0.72), "#F7F7F5", { name = "CisternTank" })
	addDetail(m, cf, CFrame.new(0, 2.96, -0.58), Vector3.new(1.64, 0.14, 0.80), "#FFFFFF", { castShadow = false })
	addDetail(m, cf, CFrame.new(0.84, 2.65, -0.45), Vector3.new(0.24, 0.10, 0.14), "#C5CBD6", {
		material = Enum.Material.Metal,
		castShadow = false,
	})
	m.Parent = parent
	return m
end

function OfficePropFactory.buildRollingCart(parent: Instance, floorCf: CFrame, w: number, h: number, d: number, id: string): Model
	local ov = tryBuildOverrideModel(parent, "rolling_cart", `Mesh_{id}`, floorCf, Vector3.new(w, h, d), "#8D959C")
	if ov then
		return ov
	end

	local m = Instance.new("Model")
	m.Name = `Mesh_{id}`
	-- 4 caster wheels + 4 chrome corner posts + 2 metal tray shelves + push handle + stacked shipping boxes
	for _, lx in ipairs({ -1, 1 }) do
		for _, lz in ipairs({ -1, 1 }) do
			local wx = lx * (w * 0.40)
			local wz = lz * (d * 0.40)
			addCylY(m, floorCf, Vector3.new(wx, 0.22, wz), 0.36, 0.42, "#212529", Enum.Material.SmoothPlastic, "CartWheel")
			addDetail(m, floorCf, CFrame.new(wx, 1.55, wz), Vector3.new(0.16, 2.40, 0.16), "#AEB6BF", {
				material = Enum.Material.Metal,
			})
		end
	end
	addDetail(m, floorCf, CFrame.new(0, 0.52, 0), Vector3.new(w * 0.92, 0.16, d * 0.92), "#7B848C", { material = Enum.Material.Metal })
	addDetail(m, floorCf, CFrame.new(0, 2.15, 0), Vector3.new(w * 0.94, 0.18, d * 0.94), "#8D959C", { material = Enum.Material.Metal })
	-- Tubular push-bar on +Z end
	addDetail(m, floorCf, CFrame.new(0, 3.05, d * 0.46), Vector3.new(w * 0.84, 0.14, 0.14), "#C5CBD6", { material = Enum.Material.Metal })

	-- Corrugated shipping boxes stacked to h (3.6 studs)
	addDetail(m, floorCf, CFrame.new(-w * 0.18, 2.88, -0.20), Vector3.new(w * 0.48, 1.28, d * 0.52), "#C69C6D", { name = "ShippingBoxA" })
	addDetail(m, floorCf, CFrame.new(w * 0.22, 2.74, 0.25) * CFrame.Angles(0, 0.12, 0), Vector3.new(w * 0.38, 1.02, d * 0.44), "#B6895B", { name = "ShippingBoxB" })
	addDetail(m, floorCf, CFrame.new(0, 1.18, 0), Vector3.new(w * 0.64, 1.12, d * 0.62), "#D9D2C5", { name = "PaperReamCrate" })

	m.Parent = parent
	return m
end

-- =========================================================================
-- 2. ARCHITECTURAL DETAILS, SABOTAGE PROPS, PICKUPS & LOBBY KIOSKS
-- =========================================================================

function OfficePropFactory.buildCordedDeskPhone(parent: Instance, x: number, y: number, z: number, id: string): Model
	local cf = CFrame.new(x + 1.45, y, z)
	local ov = tryBuildOverrideModel(parent, "desk_phone", `PropMesh_{id}`, cf, Vector3.new(0.85, 0.45, 0.95), "#2B3038")
	if ov then
		return ov
	end

	local m = Instance.new("Model")
	m.Name = `PropMesh_{id}`
	addDetail(m, cf, CFrame.new(0, 0.12, 0) * CFrame.Angles(math.rad(10), 0, 0), Vector3.new(0.82, 0.22, 0.88), "#2B3038", {
		name = "PhoneBase",
		castShadow = false,
	})
	-- Keypad grid & message-waiting red LED
	addDetail(m, cf, CFrame.new(0.14, 0.24, 0.08) * CFrame.Angles(math.rad(10), 0, 0), Vector3.new(0.38, 0.04, 0.42), "#C5CBD6", { castShadow = false })
	addDetail(m, cf, CFrame.new(0.28, 0.26, -0.26), Vector3.new(0.10, 0.06, 0.10), "#FF3B30", {
		material = Enum.Material.Neon,
		castShadow = false,
	})
	-- Cradled handset on left
	addDetail(m, cf, CFrame.new(-0.24, 0.28, 0), Vector3.new(0.24, 0.14, 0.96), "#1E2228", {
		name = "Handset",
		castShadow = false,
	})
	m.Parent = parent
	return m
end

function OfficePropFactory.buildWallBreakerBox(parent: Instance, pos: Vector3): Model
	local m = Instance.new("Model")
	m.Name = "MainPowerBreakerBox3D"
	local cf = CFrame.new(pos)
	-- Conduit pipes
	addCylY(m, cf, Vector3.new(-0.35, 1.55, -0.05), 1.5, 0.14, "#7B848C", Enum.Material.Metal, "ConduitL")
	addCylY(m, cf, Vector3.new(0.35, 1.55, -0.05), 1.5, 0.14, "#7B848C", Enum.Material.Metal, "ConduitR")
	-- Steel enclosure + hazard stripe + throw handle + live green LED
	addDetail(m, cf, CFrame.new(0, 0, 0), Vector3.new(1.45, 1.95, 0.46), "#4B535C", { material = Enum.Material.Metal })
	addDetail(m, cf, CFrame.new(0, 0.55, 0.24), Vector3.new(1.05, 0.26, 0.04), "#FFE14A", { castShadow = false })
	addDetail(m, cf, CFrame.new(0, 0.80, 0.25), Vector3.new(0.16, 0.16, 0.06), "#7ED321", {
		material = Enum.Material.Neon,
		castShadow = false,
	})
	addDetail(m, cf, CFrame.new(0.56, -0.10, 0.26) * CFrame.Angles(math.rad(-25), 0, 0), Vector3.new(0.14, 0.68, 0.22), "#D62828", {
		name = "BreakerThrowLever",
		castShadow = false,
	})
	m.Parent = parent
	return m
end

function OfficePropFactory.buildBlindsSwitchBox(parent: Instance, pos: Vector3): Model
	local m = Instance.new("Model")
	m.Name = "BlindsWallSwitch3D"
	local cf = CFrame.new(pos)
	addDetail(m, cf, CFrame.new(0, 0, 0), Vector3.new(0.38, 1.25, 0.72), "#EFECE4", { castShadow = false })
	addDetail(m, cf, CFrame.new(-0.18, 0.05, 0), Vector3.new(0.12, 0.68, 0.36), "#FFE14A", {
		material = Enum.Material.Neon,
		castShadow = false,
	})
	m.Parent = parent
	return m
end

function OfficePropFactory.buildBossGlassFramingAndBlinds(parent: Instance, spec: OfficeLayoutConfig.LayoutPartSpec)
	local cf = CFrame.new(spec.x, 0, spec.z)
	-- Brushed aluminum top valance & bottom track
	addDetail(parent, cf, CFrame.new(0, spec.h - 0.18, 0), Vector3.new(spec.w + 0.08, 0.36, spec.d + 0.14), "#C5CBD6", {
		name = `{spec.id}_TopValance`,
		material = Enum.Material.Metal,
		castShadow = false,
	})
	addDetail(parent, cf, CFrame.new(0, 0.12, 0), Vector3.new(spec.w + 0.08, 0.24, spec.d + 0.12), "#AEB6BF", {
		name = `{spec.id}_BottomTrack`,
		material = Enum.Material.Metal,
		castShadow = false,
	})

	-- Vertical mullions every ~8 studs
	local span = math.max(spec.w, spec.d)
	local alongX = spec.w >= spec.d
	local mullions = math.floor(span / 8.0)
	for i = 1, mullions do
		local offset = -span * 0.5 + (i / (mullions + 1)) * span
		local pos = if alongX then CFrame.new(offset, spec.h * 0.5, 0) else CFrame.new(0, spec.h * 0.5, offset)
		addDetail(parent, cf, pos, Vector3.new(0.16, spec.h - 0.4, 0.56), "#C5CBD6", {
			material = Enum.Material.Metal,
			castShadow = false,
		})
	end

	-- 7 Horizontal 3D Venetian Blind Slats (hidden when open, shown when SabotageService closes blinds!)
	local slatW = if alongX then math.max(0.4, spec.w - 0.2) else 0.62
	local slatD = if alongX then 0.62 else math.max(0.4, spec.d - 0.2)
	for s = 1, 7 do
		local sy = 1.4 + (s - 1) * 1.12
		local slat = addDetail(parent, cf, CFrame.new(0, sy, 0), Vector3.new(slatW, 0.16, slatD), "#D9C3A2", {
			name = `{spec.id}_VenetianSlat_{s}`,
			material = Enum.Material.Wood,
			transparency = 1,
			castShadow = false,
		})
		CollectionService:AddTag(slat, "QS_BossBlindSlat")
	end
end

function OfficePropFactory.buildNorthWindowBays(parent: Instance, floorWidth: number)
	local cf = CFrame.new(floorWidth * 0.5, 0, 86.72)
	-- Continuous wooden interior window sill & glowing twilight panes (X: 4 .. 94, outside Boss office)
	local baySpan = 90.0
	local centerOffset = -((floorWidth * 0.5) - 48.5)
	addDetail(parent, cf, CFrame.new(centerOffset, 3.65, 0), Vector3.new(baySpan, 0.22, 0.42), "#D5DCE2", {
		name = "NorthWindowSill",
		castShadow = false,
	})
	local glass = addDetail(parent, cf, CFrame.new(centerOffset, 6.25, 0.05), Vector3.new(baySpan - 0.8, 4.8, 0.10), "#9EC8DC", {
		name = "NorthTwilightWindowGlass",
		material = Enum.Material.Neon,
		transparency = 0.42,
		castShadow = false,
	})
	glass:SetAttribute("IsOfficeLamp", false)
	for i = 0, 7 do
		local mx = centerOffset - baySpan * 0.5 + 1.5 + i * 12.4
		addDetail(parent, cf, CFrame.new(mx, 6.25, 0), Vector3.new(0.24, 5.0, 0.28), "#C5CBD6", {
			material = Enum.Material.Metal,
			castShadow = false,
		})
	end
end

function OfficePropFactory.buildPendantLamp(parent: Instance, idx: number, x: number, z: number): Part
	local cf = CFrame.new(x, 0, z)
	addCylY(parent, cf, Vector3.new(0, 10.1, 0), 1.4, 0.12, "#2A2E33", Enum.Material.Metal, `LampRod_{idx}`)
	addCylY(parent, cf, Vector3.new(0, 9.48, 0), 0.34, 2.75, "#2A2E33", Enum.Material.Metal, `LampShade_{idx}`)
	local bulb = addCylY(parent, cf, Vector3.new(0, 9.22, 0), 0.22, 2.25, "#FFF192", Enum.Material.Neon, `CeilingLamp_{idx}`)
	bulb.CastShadow = false
	bulb:SetAttribute("IsOfficeLamp", true)
	return bulb
end

function OfficePropFactory.buildPickupModel(parent: Instance, node: PropsConfig.PickupNodeSpec): Model
	local cat = `pickup_{node.itemType}`
	local basePos = Vector3.new(node.x, node.y, node.z)
	local cf = CFrame.new(basePos)

	local m = tryBuildOverrideModel(parent, cat, `Pickup_{node.id}`, cf, Vector3.new(0.85, 0.95, 0.85), node.beaconHex)
	local primary: Part? = nil

	if not m then
		m = Instance.new("Model")
		m.Name = `Pickup_{node.id}`

		if node.itemType == "cup" then
			primary = addCylY(m, cf, Vector3.new(0, 0.46, 0), 0.92, 0.76, "#F7F5EE", Enum.Material.SmoothPlastic, "MugBody")
			addCylY(m, cf, Vector3.new(0, 0.90, 0), 0.08, 0.62, "#4B2E1E", Enum.Material.SmoothPlastic, "CoffeeLiquid")
			-- C-shaped ceramic mug handle
			addDetail(m, cf, CFrame.new(0.44, 0.64, 0), Vector3.new(0.24, 0.10, 0.10), "#F7F5EE", { castShadow = false })
			addDetail(m, cf, CFrame.new(0.44, 0.28, 0), Vector3.new(0.24, 0.10, 0.10), "#F7F5EE", { castShadow = false })
			addDetail(m, cf, CFrame.new(0.52, 0.46, 0), Vector3.new(0.10, 0.42, 0.10), "#F7F5EE", { castShadow = false })
		elseif node.itemType == "can" then
			primary = addCylY(m, cf, Vector3.new(0, 0.48, 0), 0.96, 0.64, "#E53935", Enum.Material.Metal, "CanBody")
			addCylY(m, cf, Vector3.new(0, 0.50, 0), 0.24, 0.66, "#FFFFFF", Enum.Material.SmoothPlastic, "CanStripe")
			addCylY(m, cf, Vector3.new(0, 0.96, 0), 0.06, 0.58, "#C5CBD6", Enum.Material.Metal, "CanLid")
			addDetail(m, cf, CFrame.new(0.06, 1.00, 0), Vector3.new(0.20, 0.03, 0.12), "#AEB6BF", {
				material = Enum.Material.Metal,
				castShadow = false,
			})
		else
			primary = addDetail(m, cf, CFrame.new(0, 0.10, 0), Vector3.new(1.04, 0.16, 0.38), "#2A2E33", {
				name = "StaplerBase",
				material = Enum.Material.Metal,
			})
			addDetail(m, cf, CFrame.new(0.22, 0.19, 0), Vector3.new(0.32, 0.03, 0.22), "#C5CBD6", {
				material = Enum.Material.Metal,
				castShadow = false,
			})
			addDetail(m, cf, CFrame.new(-0.38, 0.22, 0), Vector3.new(0.18, 0.20, 0.34), "#2A2E33", { castShadow = false })
			addDetail(
				m,
				cf,
				CFrame.new(-0.02, 0.34, 0) * CFrame.Angles(0, 0, -0.10),
				Vector3.new(0.98, 0.22, 0.35),
				"#3B6EE8",
				{ name = "StaplerMagazine" }
			)
		end
	end

	local model = m :: Model
	model:SetAttribute("PickupId", node.id)
	model:SetAttribute("ItemType", node.itemType)

	local beacon = addDetail(
		model,
		cf,
		CFrame.new(0, 2.5, 0) * CFrame.Angles(math.rad(45), math.rad(45), 0),
		Vector3.new(0.75, 0.75, 0.75),
		node.beaconHex,
		{ name = "Beacon", material = Enum.Material.Neon, transparency = 0.12, castShadow = false }
	)
	beacon:SetAttribute("BaseY", basePos.Y + 2.5)

	if primary then
		model.PrimaryPart = primary
	end
	CollectionService:AddTag(model, GameConfig.Tags.PickupNode)
	model.Parent = parent
	return model
end

function OfficePropFactory.buildObjectiveStationProp(parent: Instance, dayId: string, st: LevelsConfig.ObjectiveStation): Model
	local m = Instance.new("Model")
	m.Name = `StationProp_{st.id}`

	if dayId == "mon" then
		-- Freestanding 1998 Punch-Card Pedestal Timeclock
		local cf = CFrame.new(st.x, 0, st.z)
		addCylY(m, cf, Vector3.new(0, 0.08, 0), 0.16, 1.35, "#3A4046", Enum.Material.Metal, "PedestalFoot")
		addCylY(m, cf, Vector3.new(0, 1.35, 0), 2.50, 0.22, "#495057", Enum.Material.Metal, "PedestalPole")
		addDetail(m, cf, CFrame.new(0, 2.75, 0), Vector3.new(1.15, 1.05, 0.65), "#DFDCD2", { name = "TimeclockBox" })
		addDetail(m, cf, CFrame.new(0, 2.92, -0.34), Vector3.new(0.82, 0.36, 0.05), "#121820", { castShadow = false })
		addDetail(m, cf, CFrame.new(0, 2.92, -0.36), Vector3.new(0.68, 0.22, 0.04), "#7ED321", {
			material = Enum.Material.Neon,
			castShadow = false,
		})
		addDetail(m, cf, CFrame.new(0, 3.30, 0), Vector3.new(0.72, 0.08, 0.14), "#FFE14A", { castShadow = false })
	elseif dayId == "tue" then
		-- Wire Memo Drop Stand
		local cf = CFrame.new(st.x, 0, st.z)
		addDetail(m, cf, CFrame.new(0, 1.15, 0), Vector3.new(1.4, 2.3, 1.1), "#5C646D", { material = Enum.Material.Metal })
		addDetail(m, cf, CFrame.new(0, 2.40, 0), Vector3.new(1.5, 0.22, 1.2), "#3A4046", { material = Enum.Material.Metal })
		addDetail(m, cf, CFrame.new(0, 2.55, 0) * CFrame.Angles(0, 0.14, 0), Vector3.new(1.05, 0.08, 0.82), "#FFE14A", { castShadow = false })
	elseif dayId == "wed" then
		-- Retro Green Bento Lunchbox on low stool/stand
		local cf = CFrame.new(st.x, 0, st.z)
		addDetail(m, cf, CFrame.new(0, 0.85, 0), Vector3.new(1.25, 1.70, 1.25), "#C4A16A", { material = Enum.Material.Wood })
		addDetail(m, cf, CFrame.new(0, 2.02, 0), Vector3.new(1.12, 0.64, 0.78), "#6BBF3C", { name = "Lunchbox" })
		addDetail(m, cf, CFrame.new(0, 2.42, 0), Vector3.new(0.52, 0.18, 0.10), "#2A2E33", { castShadow = false })
	elseif dayId == "thu" then
		-- Executive Timesheet In-Tray & Clipboard (near East Desks at Z=46.4, so stand at Z=50.5)
		local cf = CFrame.new(st.x, 0, st.z - 1.6)
		addDetail(m, cf, CFrame.new(0, 1.25, 0), Vector3.new(1.2, 2.5, 1.0), "#6B5344", { material = Enum.Material.Wood })
		addDetail(m, cf, CFrame.new(0, 2.56, 0), Vector3.new(1.1, 0.10, 0.9), "#FF9F1A", { castShadow = false })
	else
		-- Friday Store Room Wire Security Latch Bollard
		local cf = CFrame.new(st.x, 0, st.z)
		addDetail(m, cf, CFrame.new(0, 1.55, 0), Vector3.new(0.95, 3.10, 0.95), "#3A4046", { material = Enum.Material.Metal })
		addDetail(m, cf, CFrame.new(0, 2.75, 0), Vector3.new(1.15, 0.55, 1.15), "#FF5A4A", {
			material = Enum.Material.Neon,
			castShadow = false,
		})
	end

	m.Parent = parent
	return m
end

function OfficePropFactory.buildPaycheckKioskMesh(parent: Instance, pos: Vector3): Model
	local m = Instance.new("Model")
	m.Name = "PaycheckShopKiosk3D"
	local cf = CFrame.new(pos.X, 0, pos.Z)
	-- Chunky 90s Win95 ATM / Supply Terminal Cabinet facing +Z & +X toward Lobby spawn
	addDetail(m, cf, CFrame.new(0, 1.35, 0), Vector3.new(4.8, 2.70, 3.1), "#CFCBC0", { name = "KioskLowerCabinet" })
	addDetail(m, cf, CFrame.new(0, 3.55, -0.25), Vector3.new(4.6, 1.85, 2.5), "#DFDCD2", { name = "KioskMonitorHood" })
	addDetail(
		m,
		cf,
		CFrame.new(0, 3.58, 1.02) * CFrame.Angles(math.rad(-10), 0, 0),
		Vector3.new(3.75, 1.38, 0.10),
		"#008080",
		{ name = "KioskWin95Screen", material = Enum.Material.Neon, castShadow = false }
	)
	-- Keyboard ledge & glowing gold paycheck dispenser slot
	addDetail(m, cf, CFrame.new(0, 2.68, 1.42), Vector3.new(4.2, 0.18, 0.95), "#8D959C", { material = Enum.Material.Metal })
	addDetail(m, cf, CFrame.new(-0.4, 2.80, 1.40), Vector3.new(2.4, 0.08, 0.55), "#EFECE4", { castShadow = false })
	addDetail(m, cf, CFrame.new(1.45, 1.95, 1.56), Vector3.new(1.05, 0.22, 0.08), "#FFE14A", {
		material = Enum.Material.Neon,
		castShadow = false,
	})
	m.Parent = parent
	return m
end

function OfficePropFactory.buildElevatorBackdrop(parent: Instance, centerX: number, wallZ: number)
	local m = Instance.new("Model")
	m.Name = "ElevatorBankBackdrop3D"
	local cf = CFrame.new(centerX, 0, wallZ + 0.55)
	for _, ox in ipairs({ -5.8, 5.8 }) do
		-- Brushed chrome architrave frame + split stainless elevator doors + overhead floor indicator
		addDetail(m, cf, CFrame.new(ox, 3.45, 0), Vector3.new(7.4, 6.9, 0.35), "#495057", { material = Enum.Material.Metal })
		addDetail(m, cf, CFrame.new(ox - 1.52, 3.25, 0.16), Vector3.new(2.96, 6.4, 0.14), "#C5CBD6", { material = Enum.Material.Metal })
		addDetail(m, cf, CFrame.new(ox + 1.52, 3.25, 0.16), Vector3.new(2.96, 6.4, 0.14), "#C5CBD6", { material = Enum.Material.Metal })
		addDetail(m, cf, CFrame.new(ox, 6.62, 0.22), Vector3.new(2.2, 0.42, 0.10), "#121820", { castShadow = false })
		addDetail(m, cf, CFrame.new(ox, 6.62, 0.26), Vector3.new(1.7, 0.22, 0.06), "#FF9F1A", {
			material = Enum.Material.Neon,
			castShadow = false,
		})
	end
	-- Central elevator call button plate
	addDetail(m, cf, CFrame.new(0, 3.5, 0.12), Vector3.new(0.75, 1.35, 0.14), "#D4AF37", {
		material = Enum.Material.Metal,
		castShadow = false,
	})
	addDetail(m, cf, CFrame.new(0, 3.65, 0.20), Vector3.new(0.24, 0.24, 0.06), "#7ED321", {
		material = Enum.Material.Neon,
		castShadow = false,
	})
	m.Parent = parent
end

-- =========================================================================
-- 3. UNIFIED DISPATCHER & STUDIO GRAYBOX -> 3D MESH CONVERTER
-- =========================================================================

--[[
	Dispatches the exact 3D furniture assembly for any LayoutPartSpec (or Studio graybox Part).
	Returns true if a custom 3D mesh assembly replaced the flat block's visual appearance
	(meaning the caller should set the AABB hitbox Part to Transparency = 1).
]]
function OfficePropFactory.populateMeshForLayoutSpec(
	meshParent: Instance,
	spec: OfficeLayoutConfig.LayoutPartSpec
): boolean
	local yaw = spec.yaw or 0
	local floorCf = CFrame.new(spec.x, 0, spec.z) * CFrame.Angles(0, yaw, 0)
	local id = spec.id

	if spec.isCart or (spec.cartGroup ~= nil and spec.cartGroup ~= "") or string.sub(id, 1, 5) == "cart-" then
		OfficePropFactory.buildRollingCart(meshParent, floorCf, spec.w, spec.h, spec.d, id)
		return true
	end

	if spec.deskId ~= nil or string.sub(id, 1, 5) == "desk-" then
		local deskId = spec.deskId or string.sub(id, 6)
		OfficePropFactory.buildWorkstationDesk(meshParent, floorCf, spec.w, spec.h, spec.d, deskId)
		return true
	end

	if spec.kind == "cover" or string.sub(id, 1, 6) == "chair-" then
		OfficePropFactory.buildSwivelChair(meshParent, floorCf, spec.w, spec.h, spec.d, id)
		return true
	end

	if string.sub(id, 1, 10) == "north-div-" or string.sub(id, 1, 9) == "east-div-" then
		OfficePropFactory.buildCubicleDivider(meshParent, floorCf, spec.w, spec.h, spec.d, id)
		return true
	end

	if id == "lounge-sofa" or id == "lobby-practice-sofa" or string.find(id, "sofa") ~= nil then
		OfficePropFactory.buildSofa(meshParent, floorCf, spec.w, spec.h, spec.d, id)
		return true
	end

	if string.sub(id, 1, 12) == "lounge-chair" or string.sub(id, 1, 11) == "lobby-chair" then
		OfficePropFactory.buildLoungeArmchair(meshParent, floorCf, spec.w, spec.h, spec.d, id)
		return true
	end

	if id == "lounge-coffee" or id == "lobby-table" then
		OfficePropFactory.buildGlassCoffeeTable(meshParent, floorCf, spec.w, spec.h, spec.d, id)
		return true
	end

	if string.sub(id, 1, 8) == "planter-" then
		OfficePropFactory.buildPlanterIsland(meshParent, floorCf, spec.w, spec.h, spec.d, id)
		return true
	end

	if string.sub(id, 1, 12) == "lobby-plant-" then
		OfficePropFactory.buildPottedPlant(meshParent, floorCf, spec.w, spec.h, spec.d, id)
		return true
	end

	if id == "meeting-table" then
		OfficePropFactory.buildMeetingTable(meshParent, floorCf, spec.w, spec.h, spec.d, id)
		return true
	end

	if id == "boss-desk" then
		OfficePropFactory.buildExecutiveDesk(meshParent, floorCf, spec.w, spec.h, spec.d, id)
		return true
	end

	if id == "reception-desk" then
		OfficePropFactory.buildReceptionDesk(meshParent, floorCf, spec.w, spec.h, spec.d, id)
		return true
	end

	if id == "copier-machine" then
		OfficePropFactory.buildCopierMachine(meshParent, floorCf, spec.w, spec.h, spec.d, id)
		return true
	end

	if id == "print-cabinet" or id == "print-files" or id == "boss-credenza" then
		OfficePropFactory.buildCabinetOrCredenza(meshParent, floorCf, spec.w, spec.h, spec.d, id)
		return true
	end

	if string.sub(id, 1, 12) == "store-shelf-" then
		OfficePropFactory.buildStoreRoomRack(meshParent, floorCf, spec.w, spec.h, spec.d, id)
		return true
	end

	if id == "pantry-counter" then
		OfficePropFactory.buildPantryCounter(meshParent, floorCf, spec.w, spec.h, spec.d, id)
		return true
	end

	if id == "pantry-fridge" then
		OfficePropFactory.buildPantryFridge(meshParent, floorCf, spec.w, spec.h, spec.d, id)
		return true
	end

	if id == "pantry-table" then
		OfficePropFactory.buildPantryTable(meshParent, floorCf, spec.w, spec.h, spec.d, id)
		return true
	end

	if id == "wc-sink" then
		OfficePropFactory.buildWcVanitySink(meshParent, floorCf, spec.w, spec.h, spec.d, id)
		return true
	end

	if spec.kind == "glass" then
		OfficePropFactory.buildBossGlassFramingAndBlinds(meshParent, spec)
		return false -- Keep the tagged glass pane itself visible!
	end

	-- Architectural walls (`tall` / `interior`): add low 0.36-stud baseboard molding along floor!
	if spec.kind == "tall" or spec.kind == "interior" then
		if string.sub(id, 1, 9) ~= "wc-stall-" then
			local bw = if spec.w >= spec.d then spec.w else spec.w + 0.14
			local bd = if spec.w >= spec.d then spec.d + 0.14 else spec.d
			addDetail(meshParent, floorCf, CFrame.new(0, 0.18, 0), Vector3.new(bw, 0.36, bd), "#8A837C", {
				name = `{id}_Baseboard`,
				castShadow = false,
			})
		end
		return false
	end

	return false
end

--[[
	Idempotently converts an existing graybox `Workspace.OfficeMap` & `Workspace.BreakRoomLobby`
	(even one manually tweaked by a level designer in Studio!) into full 3D furniture & props
	while keeping all `QS_Solid` AABB hitboxes intact!
]]
function OfficePropFactory.convertGrayboxWorkspace(officeMap: Folder, breakRoomLobby: Folder?): number
	local existingMeshes = officeMap:FindFirstChild("FurnitureMeshes")
	if existingMeshes then
		existingMeshes:Destroy()
	end

	local meshesFolder = Instance.new("Folder")
	meshesFolder.Name = "FurnitureMeshes"
	meshesFolder.Parent = officeMap

	-- Clear legacy graybox simple CRT boxes if converting an older v2 graybox
	local decor = officeMap:FindFirstChild("DecorAndLights")
	if decor then
		for _, child in ipairs(decor:GetChildren()) do
			if
				string.sub(child.Name, 1, 8) == "Monitor_"
				or string.sub(child.Name, 1, 7) == "Screen_"
				or string.find(child.Name, "_Bush_") ~= nil
				or child.Name == "BlindsWallSwitch"
				or child.Name == "MainPowerBreakerBox"
			then
				child:Destroy()
			end
		end
	end

	local convertedCount = 0

	local function convertSolidPart(part: BasePart, meshTarget: Instance)
		local rawKind = (part:GetAttribute("SolidKind") :: string?) or "low"
		local _, yaw, _ = part.CFrame:ToOrientation()
		local deskAttr = part:GetAttribute("DeskId")
		local cartAttr = part:GetAttribute("CartGroup")

		local spec: OfficeLayoutConfig.LayoutPartSpec = {
			id = part.Name,
			x = part.Position.X,
			z = part.Position.Z,
			w = part.Size.X,
			d = part.Size.Z,
			h = part.Size.Y,
			kind = rawKind :: any,
			colorHex = "#C4A16A",
			yaw = yaw,
			deskId = if typeof(deskAttr) == "string" then deskAttr else nil,
			cartGroup = if typeof(cartAttr) == "string" then cartAttr else nil,
			isCart = typeof(cartAttr) == "string",
		}

		local replacedVisual = OfficePropFactory.populateMeshForLayoutSpec(meshTarget, spec)
		if replacedVisual then
			part.Transparency = 1
			part.CastShadow = false
			part.CanQuery = false
			part:SetAttribute("IsCollider", true)
			part:SetAttribute("BaseTransparency", 1)
			part:SetAttribute("MeshConverted", true)
			convertedCount += 1
		end
	end

	local solidsFolder = officeMap:FindFirstChild("Solids")
	if solidsFolder then
		for _, inst in ipairs(solidsFolder:GetChildren()) do
			if inst:IsA("BasePart") then
				convertSolidPart(inst, meshesFolder)
			end
		end
	end

	local cartsFolder = officeMap:FindFirstChild("DynamicCarts")
	if cartsFolder then
		for _, groupModel in ipairs(cartsFolder:GetChildren()) do
			for _, child in ipairs(groupModel:GetChildren()) do
				if child:IsA("Model") and string.sub(child.Name, 1, 5) == "Mesh_" then
					child:Destroy()
				end
			end
			for _, child in ipairs(groupModel:GetChildren()) do
				if child:IsA("BasePart") and string.find(child.Name, "AntiJumpCap") == nil then
					convertSolidPart(child, groupModel)
				end
			end
		end
	end

	-- Add North Window Bays, 4 Corded Phones, 3D Breaker & Blinds Switch, WC Toilets, and Objective Props
	OfficePropFactory.buildNorthWindowBays(meshesFolder, GameConfig.FloorWidth)
	OfficePropFactory.buildWallBreakerBox(meshesFolder, Vector3.new(83.4, 4.8, 26.85))
	OfficePropFactory.buildBlindsSwitchBox(meshesFolder, Vector3.new(96.1, 4.6, 65.8))

	for _, prop in ipairs(PropsConfig.FixedProps) do
		if prop.kind == "phone" then
			OfficePropFactory.buildCordedDeskPhone(meshesFolder, prop.x, 3.4, prop.z, prop.id)
		end
	end

	for _, tx in ipairs({ 110.0, 116.0, 122.0, 128.0 }) do
		OfficePropFactory.buildWcToilet(meshesFolder, Vector3.new(tx, 0, 5.2), 0, `WcToilet_{math.round(tx)}`)
	end

	for _, lvl in ipairs(LevelsConfig.List) do
		for _, st in ipairs(lvl.stations) do
			OfficePropFactory.buildObjectiveStationProp(meshesFolder, lvl.id, st)
		end
	end

	-- Upgrade Pickups folder to detailed 3D pickups
	local pickupsFolder = officeMap:FindFirstChild("Pickups")
	if pickupsFolder then
		pickupsFolder:ClearAllChildren()
		for _, node in ipairs(PropsConfig.PickupNodes) do
			OfficePropFactory.buildPickupModel(pickupsFolder, node)
		end
	end

	-- Upgrade BreakRoomLobby Sofa, PaycheckShopKiosk & 3D Elevator Doors Backdrop
	if breakRoomLobby then
		local existingLobbyMeshes = breakRoomLobby:FindFirstChild("LobbyMeshes3D")
		if existingLobbyMeshes then
			existingLobbyMeshes:Destroy()
		end
		local lobbyMeshes = Instance.new("Folder")
		lobbyMeshes.Name = "LobbyMeshes3D"
		lobbyMeshes.Parent = breakRoomLobby

		local sofaPart = breakRoomLobby:FindFirstChild("lobby-practice-sofa")
		if sofaPart and sofaPart:IsA("BasePart") then
			convertSolidPart(sofaPart, lobbyMeshes)
		end

		local kioskPart = breakRoomLobby:FindFirstChild("PaycheckShopKiosk")
		if kioskPart and kioskPart:IsA("BasePart") then
			kioskPart.Transparency = 1
			kioskPart.CastShadow = false
			OfficePropFactory.buildPaycheckKioskMesh(lobbyMeshes, kioskPart.Position)
			convertedCount += 1
		end

		OfficePropFactory.buildElevatorBackdrop(lobbyMeshes, 84.0, OfficeLayoutConfig.Lobby.bounds.minZ)
	end

	return convertedCount
end

return table.freeze(OfficePropFactory)
