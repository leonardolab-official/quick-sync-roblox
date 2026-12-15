--!strict
--[[
	VisionMath.luau
	Shared 2D XZ collision, segment-AABB intersection, and stance-aware vision raycasting.
	Used identically by Server AIService (for multi-player detection & muffled hearing)
	and Client VisionConeRenderer (for local-crouch-clipped BulkMoveTo floor cones).
]]

export type SolidKind = "tall" | "interior" | "glass" | "low" | "cover"

export type SolidBox = {
	id: string?,
	minX: number,
	maxX: number,
	minZ: number,
	maxZ: number,
	kind: SolidKind,
	h: number,
	isCart: boolean?,
}

export type ExitBounds = {
	minX: number,
	maxX: number,
	minZ: number,
	maxZ: number,
	x: number,
	z: number,
}

local VisionMath = {}

function VisionMath.wrapAngle(a: number): number
	while a > math.pi do
		a -= math.pi * 2
	end
	while a < -math.pi do
		a += math.pi * 2
	end
	return a
end

function VisionMath.turnToward(curr: number, target: number, dt: number, rate: number): number
	local diff = VisionMath.wrapAngle(target - curr)
	local maxStep = rate * dt
	local step = math.clamp(diff, -maxStep, maxStep)
	return curr + step
end

function VisionMath.isBlocked(
	x: number,
	z: number,
	r: number,
	solids: { SolidBox },
	floorW: number,
	floorH: number,
	exitZone: ExitBounds
): boolean
	if x - r < 1.2 or x + r > floorW - 1.2 then
		return true
	end
	local inExit = (x > exitZone.minX + 0.6 and x < exitZone.maxX - 0.6)
	if (z - r < 1.2 and not (inExit and z > 0.3)) or z + r > floorH - 1.2 then
		return true
	end
	for i = 1, #solids do
		local s = solids[i]
		if s.kind ~= "cover" then
			if x + r > s.minX and x - r < s.maxX and z + r > s.minZ and z - r < s.maxZ then
				return true
			end
		end
	end
	return false
end

function VisionMath.segHitsBox(
	x1: number,
	z1: number,
	x2: number,
	z2: number,
	minX: number,
	maxX: number,
	minZ: number,
	maxZ: number
): boolean
	if math.max(x1, x2) < minX or math.min(x1, x2) > maxX or math.max(z1, z2) < minZ or math.min(z1, z2) > maxZ then
		return false
	end

	local t0 = 0.0
	local t1 = 1.0
	local dx = x2 - x1
	local dz = z2 - z1

	-- X slab
	if math.abs(dx) < 1e-8 then
		if x1 < minX or x1 > maxX then
			return false
		end
	else
		local a = (minX - x1) / dx
		local b = (maxX - x1) / dx
		if a > b then
			a, b = b, a
		end
		t0 = math.max(t0, a)
		t1 = math.min(t1, b)
		if t0 > t1 then
			return false
		end
	end

	-- Z slab
	if math.abs(dz) < 1e-8 then
		if z1 < minZ or z1 > maxZ then
			return false
		end
	else
		local a = (minZ - z1) / dz
		local b = (maxZ - z1) / dz
		if a > b then
			a, b = b, a
		end
		t0 = math.max(t0, a)
		t1 = math.min(t1, b)
		if t0 > t1 then
			return false
		end
	end

	return true
end

function VisionMath.hasWalkLine(
	x1: number,
	z1: number,
	x2: number,
	z2: number,
	solids: { SolidBox },
	r: number,
	floorW: number,
	floorH: number,
	exitZone: ExitBounds
): boolean
	local dist = math.sqrt((x2 - x1) * (x2 - x1) + (z2 - z1) * (z2 - z1))
	local steps = math.max(1, math.ceil(dist / 1.0))
	for i = 0, steps do
		local t = i / steps
		local px = x1 + (x2 - x1) * t
		local pz = z1 + (z2 - z1) * t
		local inExit = (px > exitZone.minX + 0.6 and px < exitZone.maxX - 0.6)
		if px - r < 1.2 or px + r > floorW - 1.2 or pz + r > floorH - 1.2 or (pz - r < 1.2 and not inExit) then
			return false
		end
	end

	for i = 1, #solids do
		local s = solids[i]
		if s.kind ~= "cover" then
			if VisionMath.segHitsBox(x1, z1, x2, z2, s.minX - r, s.maxX + r, s.minZ - r, s.maxZ + r) then
				return false
			end
		end
	end
	return true
end

function VisionMath.rayHitsBox(ox: number, oz: number, dx: number, dz: number, maxDist: number, b: SolidBox): number?
	local t0 = 0.0
	local t1 = maxDist

	-- X axis
	if math.abs(dx) < 1e-8 then
		if ox <= b.minX or ox >= b.maxX then
			return nil
		end
	else
		local a = (b.minX - ox) / dx
		local c = (b.maxX - ox) / dx
		if a > c then
			a, c = c, a
		end
		if a > t0 then
			t0 = a
		end
		if c < t1 then
			t1 = c
		end
		if t0 > t1 then
			return nil
		end
	end

	-- Z axis
	if math.abs(dz) < 1e-8 then
		if oz <= b.minZ or oz >= b.maxZ then
			return nil
		end
	else
		local a = (b.minZ - oz) / dz
		local c = (b.maxZ - oz) / dz
		if a > c then
			a, c = c, a
		end
		if a > t0 then
			t0 = a
		end
		if c < t1 then
			t1 = c
		end
		if t0 > t1 then
			return nil
		end
	end

	if t0 > 0.01 then
		return t0
	end
	return nil
end

--[[
	Casts a 2D vision ray from (ox, oz) along `angle` (where dx = sin(angle), dz = cos(angle)).
	- `isCrouched = true`: low cover (desks/planters/sofas) AND chair cover volumes block vision.
	- `isCrouched = false`: low cover & chairs are seen over; only tall/interior walls (and closed Boss glass) block vision.
]]
function VisionMath.castVisionRay(
	ox: number,
	oz: number,
	angle: number,
	maxDist: number,
	isCrouched: boolean,
	blindsDown: boolean,
	solids: { SolidBox }
): number
	local dx = math.sin(angle)
	local dz = math.cos(angle)
	local best = maxDist

	for i = 1, #solids do
		local s = solids[i]
		if (s.kind == "cover" or s.kind == "low") and not isCrouched then
			continue
		end
		if s.kind == "glass" and not blindsDown then
			continue
		end
		local hit = VisionMath.rayHitsBox(ox, oz, dx, dz, best, s)
		if hit ~= nil and hit < best then
			best = hit
		end
	end

	return best
end

function VisionMath.nearestFreePoint(
	solids: { SolidBox },
	x: number,
	z: number,
	r: number,
	floorW: number,
	floorH: number,
	exitZone: ExitBounds
): (number, number)
	if not VisionMath.isBlocked(x, z, r, solids, floorW, floorH, exitZone) then
		return x, z
	end
	for ring = 1, 16 do
		local dist = ring * 0.65
		for i = 0, 15 do
			local a = (i / 16) * math.pi * 2
			local px = x + math.cos(a) * dist
			local pz = z + math.sin(a) * dist
			if not VisionMath.isBlocked(px, pz, r, solids, floorW, floorH, exitZone) then
				return px, pz
			end
		end
	end
	return x, z
end

return table.freeze(VisionMath)
