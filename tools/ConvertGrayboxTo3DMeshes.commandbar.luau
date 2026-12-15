--[[
	ConvertGrayboxTo3DMeshes.commandbar.luau
	===========================================================================
	PASTE-AND-RUN ROBLOX STUDIO GRAYBOX -> 3D FURNITURE & PROP CONVERTER
	===========================================================================
	Converts any existing `Workspace.OfficeMap` and `Workspace.BreakRoomLobby`
	graybox blocks (including parts manually moved or rotated by a Studio artist!)
	into detailed 3D Retro-90s Corporate Furniture & Prop Assemblies while keeping
	every `QS_Solid` AABB collision/vision hitbox 100% intact!

	- Works seamlessly with Rojo (`ReplicatedStorage.Shared.Core.OfficePropFactory`)
	  AND includes a self-contained standalone 3D mesh converter if run before Rojo sync!
	- Full `Ctrl+Z` Undo support via ChangeHistoryService!
]]

local ChangeHistoryService = game:GetService("ChangeHistoryService")
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Selection = game:GetService("Selection")

local officeMap = workspace:FindFirstChild("OfficeMap")
local breakRoomLobby = workspace:FindFirstChild("BreakRoomLobby")

if not (officeMap and officeMap:IsA("Folder")) then
	warn("[QuickSync] Workspace.OfficeMap not found! Run tools/BuildOfficeGraybox.commandbar.luau first.")
	return
end

local recording = ChangeHistoryService:TryBeginRecording(
	"ConvertQuickSyncGrayboxTo3D",
	"Convert Quick Sync Graybox to 3D Retro-90s Furniture & Props"
)

local convertedCount = 0

-- 1. Prefer authoritative shared OfficePropFactory if Rojo is synced
local sharedFolder = ReplicatedStorage:FindFirstChild("Shared")
local coreFolder = if sharedFolder then sharedFolder:FindFirstChild("Core") else nil
local factoryMod = if coreFolder then coreFolder:FindFirstChild("OfficePropFactory") else nil

if factoryMod and factoryMod:IsA("ModuleScript") then
	local OfficePropFactory = require(factoryMod)
	convertedCount = OfficePropFactory.convertGrayboxWorkspace(
		officeMap,
		if breakRoomLobby and breakRoomLobby:IsA("Folder") then breakRoomLobby else nil
	)
else
	-- 2. Standalone Self-Contained 3D Furniture & Prop Converter (Zero Rojo dependency!)
	local existingMeshes = officeMap:FindFirstChild("FurnitureMeshes")
	if existingMeshes then
		existingMeshes:Destroy()
	end
	local meshesFolder = Instance.new("Folder")
	meshesFolder.Name = "FurnitureMeshes"
	meshesFolder.Parent = officeMap

	local function addDetail(
		parent: Instance,
		rootCf: CFrame,
		offset: CFrame,
		size: Vector3,
		hex: string,
		mat: Enum.Material?,
		shape: Enum.PartType?,
		trans: number?
	): Part
		local p = Instance.new("Part")
		p.Anchored = true
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		if shape then
			p.Shape = shape
		end
		p.Material = mat or Enum.Material.SmoothPlastic
		p.Transparency = trans or 0
		p:SetAttribute("BaseTransparency", p.Transparency)
		p.CastShadow = math.max(size.X, size.Y, size.Z) >= 1.2 and p.Transparency < 0.3
		p.Size = size
		p.CFrame = rootCf * offset
		p.Color = Color3.fromHex(hex)
		p.Parent = parent
		return p
	end

	local function addCylY(parent: Instance, rootCf: CFrame, pos: Vector3, h: number, diam: number, hex: string, mat: Enum.Material?)
		return addDetail(
			parent,
			rootCf,
			CFrame.new(pos) * CFrame.Angles(0, 0, math.rad(90)),
			Vector3.new(h, diam, diam),
			hex,
			mat or Enum.Material.SmoothPlastic,
			Enum.PartType.Cylinder,
			0
		)
	end

	local function convertStandalonePart(part: BasePart, targetFolder: Instance)
		local id = part.Name
		local kind = (part:GetAttribute("SolidKind") :: string?) or "low"
		local w, h, d = part.Size.X, part.Size.Y, part.Size.Z
		local _, yaw, _ = part.CFrame:ToOrientation()
		local floorCf = CFrame.new(part.Position.X, 0, part.Position.Z) * CFrame.Angles(0, yaw, 0)

		if kind == "tall" or kind == "interior" then
			if string.sub(id, 1, 9) ~= "wc-stall-" then
				local bw = if w >= d then w else w + 0.14
				local bd = if w >= d then d + 0.14 else d
				addDetail(targetFolder, floorCf, CFrame.new(0, 0.18, 0), Vector3.new(bw, 0.36, bd), "#8A837C")
			end
			return
		elseif kind == "glass" then
			addDetail(targetFolder, floorCf, CFrame.new(0, h - 0.18, 0), Vector3.new(w + 0.08, 0.36, d + 0.14), "#C5CBD6", Enum.Material.Metal)
			addDetail(targetFolder, floorCf, CFrame.new(0, 0.12, 0), Vector3.new(w + 0.08, 0.24, d + 0.12), "#AEB6BF", Enum.Material.Metal)
			return
		end

		local m = Instance.new("Model")
		m.Name = "Mesh_" .. id

		if string.sub(id, 1, 5) == "desk-" then
			local south = string.find(id, "desk%-s%-") ~= nil or string.find(id, "desk%-es%-") ~= nil or string.find(id, "desk%-e%-s%-") ~= nil
			local sideZ = if south then -1 else 1
			addDetail(m, floorCf, CFrame.new(0, h - 0.11, 0), Vector3.new(w, 0.22, d), "#C4A16A", Enum.Material.Wood)
			for _, lx in ipairs({ -1, 1 }) do
				for _, lz in ipairs({ -1, 1 }) do
					addDetail(m, floorCf, CFrame.new(lx * w * 0.44, (h - 0.22) * 0.5, lz * d * 0.40), Vector3.new(0.20, h - 0.22, 0.20), "#3A4046", Enum.Material.Metal)
				end
			end
			addDetail(m, floorCf, CFrame.new(-sideZ * w * 0.30, (h - 0.38) * 0.5 + 0.1, 0), Vector3.new(1.45, h - 0.42, d * 0.78), "#495057", Enum.Material.Metal)
			local monRot = if sideZ > 0 then CFrame.identity else CFrame.Angles(0, math.pi, 0)
			local rigCf = floorCf * CFrame.new(0, h, -sideZ * 0.36) * monRot
			addDetail(m, rigCf, CFrame.new(0, 0.78, 0.06), Vector3.new(1.98, 1.24, 0.34), "#D8D4C8")
			addDetail(m, rigCf, CFrame.new(0, 0.76, -0.32), Vector3.new(1.55, 0.92, 0.68), "#CFCBC0")
			addDetail(m, rigCf, CFrame.new(0, 0.80, 0.22), Vector3.new(1.66, 0.94, 0.05), "#2A7B88", Enum.Material.Neon)
			addDetail(m, rigCf, CFrame.new(-0.14, 0.04, 0.82), Vector3.new(1.52, 0.08, 0.52), "#DFDCD2")
		elseif kind == "cover" or string.sub(id, 1, 6) == "chair-" then
			for i = 0, 4 do
				local ang = math.rad(i * 72)
				addDetail(m, floorCf, CFrame.Angles(0, ang, 0) * CFrame.new(0, 0.22, 0.46), Vector3.new(0.14, 0.10, 0.88), "#B7BFBA", Enum.Material.Metal)
			end
			addCylY(m, floorCf, Vector3.new(0, 0.78, 0), 1.15, 0.22, "#C5CBD6", Enum.Material.Metal)
			addDetail(m, floorCf, CFrame.new(0, 1.40, -0.04), Vector3.new(1.68, 0.26, 1.65), "#2A2E33", Enum.Material.Fabric)
			addDetail(m, floorCf, CFrame.new(0, 2.22, 0.68), Vector3.new(1.55, 1.05, 0.24), "#2A2E33", Enum.Material.Fabric)
		elseif string.find(id, "sofa") ~= nil then
			addDetail(m, floorCf, CFrame.new(0, 0.78, 0), Vector3.new(w, 0.86, d), "#8D4C3A", Enum.Material.Fabric)
			addDetail(m, floorCf, CFrame.new(0, h * 0.55 + 0.25, d * 0.34), Vector3.new(w, h - 0.55, d * 0.32), "#7D4030", Enum.Material.Fabric)
			addDetail(m, floorCf, CFrame.new(0, 1.34, -d * 0.10), Vector3.new(w * 0.78, 0.32, d * 0.66), "#A86852", Enum.Material.Fabric)
		elseif id == "lounge-coffee" or id == "lobby-table" then
			for _, lx in ipairs({ -1, 1 }) do
				for _, lz in ipairs({ -1, 1 }) do
					addDetail(m, floorCf, CFrame.new(lx * w * 0.44, (h - 0.12) * 0.5, lz * d * 0.42), Vector3.new(0.18, h - 0.12, 0.18), "#C5CBD6", Enum.Material.Metal)
				end
			end
			addDetail(m, floorCf, CFrame.new(0, 0.95, 0), Vector3.new(w * 0.84, 0.12, d * 0.78), "#C4A16A", Enum.Material.Wood)
			addDetail(m, floorCf, CFrame.new(0, h - 0.06, 0), Vector3.new(w, 0.14, d), "#B7D4C8", Enum.Material.Glass, nil, 0.36)
		elseif string.sub(id, 1, 8) == "planter-" then
			addDetail(m, floorCf, CFrame.new(0, 1.05, 0), Vector3.new(w, 2.10, d), "#D7C7AD", Enum.Material.Concrete)
			for i = -1, 1 do
				addDetail(m, floorCf, CFrame.new(i * w * 0.28, 2.72, 0), Vector3.new(1.75, 1.22, d * 0.88), if i == 0 then "#3D7D42" else "#2F6B35", Enum.Material.Grass)
			end
		elseif id == "copier-machine" then
			addDetail(m, floorCf, CFrame.new(0, h * 0.38, 0), Vector3.new(w * 0.86, h * 0.76, d * 0.90), "#D8DCE2")
			addDetail(m, floorCf, CFrame.new(-0.10, h * 0.84, 0), Vector3.new(w * 0.74, 0.34, d * 0.76), "#BFC5CC")
			addDetail(m, floorCf, CFrame.new(w * 0.22, h * 0.80, d * 0.32), Vector3.new(0.46, 0.05, 0.24), "#7ED321", Enum.Material.Neon)
		elseif id == "pantry-counter" then
			addDetail(m, floorCf, CFrame.new(0, (h - 0.22) * 0.5, 0), Vector3.new(w * 0.96, h - 0.22, d * 0.92), "#F4EEE3")
			addDetail(m, floorCf, CFrame.new(0, h - 0.11, 0), Vector3.new(w, 0.22, d), "#C4A16A", Enum.Material.Wood)
			addDetail(m, floorCf, CFrame.new(-0.55, h + 0.56, 0.05), Vector3.new(2.05, 1.12, 1.42), "#E8E4D8")
			addDetail(m, floorCf, CFrame.new(-0.81, h + 0.56, 0.77), Vector3.new(1.22, 0.74, 0.06), "#1C242C", Enum.Material.Glass, nil, 0.2)
		elseif id == "pantry-fridge" then
			addDetail(m, floorCf, CFrame.new(0, h * 0.33, 0), Vector3.new(w, h * 0.65, d), "#E7EBEF")
			addDetail(m, floorCf, CFrame.new(0, h * 0.83, 0), Vector3.new(w, h * 0.32, d), "#EDF1F5")
			addDetail(m, floorCf, CFrame.new(-w * 0.34, h * 0.45, d * 0.53), Vector3.new(0.12, 1.4, 0.14), "#B7BFBA", Enum.Material.Metal)
		else
			addDetail(m, floorCf, CFrame.new(0, h - 0.12, 0), Vector3.new(w, 0.24, d), "#C4A16A", Enum.Material.Wood)
			addDetail(m, floorCf, CFrame.new(0, (h - 0.24) * 0.5, 0), Vector3.new(w * 0.88, h - 0.24, d * 0.84), "#6B5344", Enum.Material.Wood)
		end

		m.Parent = targetFolder
		part.Transparency = 1
		part.CastShadow = false
		part.CanQuery = false
		part:SetAttribute("IsCollider", true)
		part:SetAttribute("BaseTransparency", 1)
		part:SetAttribute("MeshConverted", true)
		convertedCount += 1
	end

	for _, inst in ipairs(CollectionService:GetTagged("QS_Solid")) do
		if inst:IsA("BasePart") and inst:IsDescendantOf(officeMap) then
			convertStandalonePart(inst, meshesFolder)
		end
	end
	if breakRoomLobby then
		local lobbyMeshes = Instance.new("Folder")
		lobbyMeshes.Name = "LobbyMeshes3D"
		lobbyMeshes.Parent = breakRoomLobby
		local sofa = breakRoomLobby:FindFirstChild("lobby-practice-sofa")
		if sofa and sofa:IsA("BasePart") then
			convertStandalonePart(sofa, lobbyMeshes)
		end
	end
end

Selection:Set({ officeMap })

if recording then
	ChangeHistoryService:FinishRecording(recording, Enum.FinishRecordingOperation.Commit)
else
	ChangeHistoryService:SetWaypoint("Converted Quick Sync Graybox to 3D Furniture & Props")
end

print(`[QuickSync] Converted {convertedCount} graybox blocks into custom 3D Retro-90s Furniture & Prop Meshes! (Ctrl+Z supported)`)
