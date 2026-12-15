--!strict
--[[
	VisionConeRenderer.luau
	Implements Audit Fix A5 (Mobile-Proof 60 FPS Per-Player Stance Vision Cones):
	- Server never builds or replicates cone geometry.
	- At 20 Hz, raycasts a 22-segment 2D fan per visible Bear NPC against cached MapSolids
	  using **the local player's own crouch state** (`ClientState.isCrouched`), `blindsDown`, and `lightsOut`.
	- Renders using a pre-allocated pool of exact triangle-decomposed `WedgePart` pairs
	  updated in ONE single C++-accelerated `workspace:BulkMoveTo(partList, cfList)` call per tick!
	  Zero allocations, zero EditableMesh memory limits, crisp Neon floor silhouettes even in Blackout.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local CastConfig = require(Shared.Config.CastConfig)
local GameConfig = require(Shared.Config.GameConfig)
local LevelsConfig = require(Shared.Config.LevelsConfig)
local MapSolids = require(Shared.Core.MapSolids)
local VisionMath = require(Shared.Core.VisionMath)

local ClientState = require(script.Parent.ClientState)

type ConePoolEntry = {
	wedgesA: { WedgePart },
	wedgesB: { WedgePart },
	lastColor: Color3,
	lastTransparency: number,
}

local PARKED_CF = CFrame.new(0, -500, 0)
local CONE_Y = 0.11
local CONE_THICKNESS = 0.06

local VisionConeRenderer = {}

local coneFolder: Folder
local poolsByNumId: { [number]: ConePoolEntry } = {}

local function makeWedge(parent: Instance, name: string): WedgePart
	local w = Instance.new("WedgePart")
	w.Name = name
	w.Anchored = true
	w.CanCollide = false
	w.CanQuery = false
	w.CanTouch = false
	w.CastShadow = false
	w.Material = Enum.Material.Neon
	w.Transparency = 0.74
	w.Size = Vector3.new(CONE_THICKNESS, 1, 1)
	w.CFrame = PARKED_CF
	w.Parent = parent
	return w
end

--[[
	Decomposes arbitrary 3D floor triangle (A, B, C) into two exact right-angled WedgeParts!
	Lets our 2D ray-clipped vision fan hug desk corners & walls with pixel-sharp accuracy.
]]
local function writeTriangleWedges(
	a: Vector3,
	b: Vector3,
	c: Vector3,
	w1: WedgePart,
	w2: WedgePart,
	outParts: { BasePart },
	outCFs: { CFrame }
)
	local ab, ac, bc = b - a, c - a, c - b
	local abd, acd, bcd = ab:Dot(ab), ac:Dot(ac), bc:Dot(bc)

	if abd > acd and abd > bcd then
		c, a = a, c
	elseif acd > bcd and acd > abd then
		a, b = b, a
	end

	ab, ac, bc = b - a, c - a, c - b
	local bcLen = bc.Magnitude
	if bcLen < 0.05 then
		table.insert(outParts, w1)
		table.insert(outCFs, PARKED_CF)
		table.insert(outParts, w2)
		table.insert(outCFs, PARKED_CF)
		return
	end

	local right = ac:Cross(ab)
	local rightMag = right.Magnitude
	if rightMag < 1e-4 then
		table.insert(outParts, w1)
		table.insert(outCFs, PARKED_CF)
		table.insert(outParts, w2)
		table.insert(outCFs, PARKED_CF)
		return
	end
	right = right / rightMag

	local up = bc:Cross(right).Unit
	local back = bc.Unit

	local height = math.abs(ab:Dot(up))
	local len1 = math.abs(ab:Dot(back))
	local len2 = math.abs(ac:Dot(back))

	w1.Size = Vector3.new(CONE_THICKNESS, math.max(0.05, height), math.max(0.05, len1))
	w2.Size = Vector3.new(CONE_THICKNESS, math.max(0.05, height), math.max(0.05, len2))

	local cf1 = CFrame.fromMatrix((a + b) * 0.5, right, up, back)
	local cf2 = CFrame.fromMatrix((a + c) * 0.5, -right, up, -back)

	table.insert(outParts, w1)
	table.insert(outCFs, cf1)
	table.insert(outParts, w2)
	table.insert(outCFs, cf2)
end

local function initPool()
	coneFolder = Instance.new("Folder")
	coneFolder.Name = "QS_VisionCones"
	coneFolder.Parent = workspace

	local segs = GameConfig.ConeSegments
	for _, spec in ipairs(CastConfig.List) do
		local wA = table.create(segs)
		local wB = table.create(segs)
		local baseColor = Color3.fromHex(spec.coneHex)
		for i = 1, segs do
			local p1 = makeWedge(coneFolder, `{spec.id}_A_{i}`)
			local p2 = makeWedge(coneFolder, `{spec.id}_B_{i}`)
			p1.Color = baseColor
			p2.Color = baseColor
			wA[i] = p1
			wB[i] = p2
		end
		poolsByNumId[spec.numId] = {
			wedgesA = wA,
			wedgesB = wB,
			lastColor = baseColor,
			lastTransparency = 0.74,
		}
	end
end

function VisionConeRenderer.init()
	initPool()

	local accum = 0.0
	local stepInterval = 1.0 / GameConfig.ClientConeHz
	local segs = GameConfig.ConeSegments

	local bulkParts: { BasePart } = table.create(#CastConfig.List * segs * 2)
	local bulkCFs: { CFrame } = table.create(#CastConfig.List * segs * 2)

	RunService.Heartbeat:Connect(function(dt: number)
		accum += dt
		if accum < stepInterval then
			return
		end
		accum = 0.0

		table.clear(bulkParts)
		table.clear(bulkCFs)

		local now = os.clock()
		local lvl = LevelsConfig.ById[ClientState.dayId]
		local solids = MapSolids.getSolids(if lvl then lvl.carts else nil)
		local localCrouch = ClientState.isCrouched
		local blindsDown = ClientState.blindsDown
		local blackoutMul = if ClientState.lightsOut then GameConfig.BlackoutVisionMultiplier else 1.0

		for _, spec in ipairs(CastConfig.List) do
			local pool = poolsByNumId[spec.numId]
			local snap = ClientState.npcs[spec.numId]

			local coneHidden = (snap == nil)
				or ((now - snap.lastSeenAt) > 0.65)
				or (snap.stateCode == 0)
				or (bit32.band(snap.flags, 8) ~= 0)

			if coneHidden or not snap then
				for i = 1, segs do
					table.insert(bulkParts, pool.wedgesA[i])
					table.insert(bulkCFs, PARKED_CF)
					table.insert(bulkParts, pool.wedgesB[i])
					table.insert(bulkCFs, PARKED_CF)
				end
				continue
			end

			-- Determine cone color & urgency opacity
			local isChase = (snap.stateCode == 4)
			local isSusp = (snap.stateCode == 2 or snap.stateCode == 3)
			local targetColor = if spec.role == "boss"
				then Color3.fromHex("#FF3B30")
				elseif isChase then Color3.fromHex("#FF5A4A")
				elseif isSusp then Color3.fromHex("#FF9F1A")
				else Color3.fromHex(spec.coneHex)

			local targetTrans = if spec.role == "boss"
				then (if isChase then 0.56 else 0.68)
				elseif isChase then 0.62
				else 0.76

			if pool.lastColor ~= targetColor or math.abs(pool.lastTransparency - targetTrans) > 0.01 then
				pool.lastColor = targetColor
				pool.lastTransparency = targetTrans
				for i = 1, segs do
					pool.wedgesA[i].Color = targetColor
					pool.wedgesB[i].Color = targetColor
					pool.wedgesA[i].Transparency = targetTrans
					pool.wedgesB[i].Transparency = targetTrans
				end
			end

			local range = spec.visionRange * blackoutMul
			local fov = spec.fov
			local origin = Vector3.new(snap.x, CONE_Y, snap.z)

			local prevAngle = snap.angle - fov
			local prevDist = VisionMath.castVisionRay(snap.x, snap.z, prevAngle, range, localCrouch, blindsDown, solids)
			local prevPt = Vector3.new(snap.x + math.sin(prevAngle) * prevDist, CONE_Y, snap.z + math.cos(prevAngle) * prevDist)

			for i = 1, segs do
				local nextAngle = snap.angle - fov + (2.0 * fov * i) / segs
				local nextDist = VisionMath.castVisionRay(snap.x, snap.z, nextAngle, range, localCrouch, blindsDown, solids)
				local nextPt = Vector3.new(snap.x + math.sin(nextAngle) * nextDist, CONE_Y, snap.z + math.cos(nextAngle) * nextDist)

				writeTriangleWedges(origin, prevPt, nextPt, pool.wedgesA[i], pool.wedgesB[i], bulkParts, bulkCFs)
				prevPt = nextPt
			end
		end

		if #bulkParts > 0 then
			workspace:BulkMoveTo(bulkParts, bulkCFs, Enum.BulkMoveMode.FireCFrameChanged)
		end
	end)
end

return table.freeze(VisionConeRenderer)
