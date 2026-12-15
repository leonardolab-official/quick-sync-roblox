--!strict
--[[
	NavGrid.luau
	Server-side binary min-heap 2D A* pathfinder with corner-clip prevention,
	wall-centering cost penalty, and string-pull line-of-sight smoothing.
	Ported from quick-sync.html to give deterministic <1ms/tick cubicle navigation
	for 10+ Bear NPCs and Ambient Colleague Leavers.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared.Config.GameConfig)
local OfficeLayoutConfig = require(Shared.Config.OfficeLayoutConfig)
local VisionMath = require(Shared.Core.VisionMath)

export type PathPoint = { x: number, z: number }

type CachedGrid = {
	cols: number,
	rows: number,
	step: number,
	blocked: { boolean },
}

local DIRS = {
	{ 1, 0, 1.0 },
	{ -1, 0, 1.0 },
	{ 0, 1, 1.0 },
	{ 0, -1, 1.0 },
	{ 1, 1, 1.4142 },
	{ -1, 1, 1.4142 },
	{ 1, -1, 1.4142 },
	{ -1, -1, 1.4142 },
}

local NavGrid = {}
local gridCache: { [string]: CachedGrid } = {}

function NavGrid.clearCache()
	table.clear(gridCache)
end

function NavGrid.getGrid(cacheKey: string, solids: { VisionMath.SolidBox }, clearance: number?): CachedGrid
	local r = clearance or GameConfig.NavClearance
	local fullKey = `{cacheKey}@{string.format("%.2f", r)}`
	local hit = gridCache[fullKey]
	if hit then
		return hit
	end

	local step = GameConfig.NavStep
	local cols = math.ceil(GameConfig.FloorWidth / step)
	local rows = math.ceil(GameConfig.FloorHeight / step)
	local total = cols * rows
	local blocked = table.create(total, false)

	for row = 0, rows - 1 do
		local z = (row + 0.5) * step
		for col = 0, cols - 1 do
			local x = (col + 0.5) * step
			local idx = row * cols + col + 1
			blocked[idx] = VisionMath.isBlocked(
				x,
				z,
				r,
				solids,
				GameConfig.FloorWidth,
				GameConfig.FloorHeight,
				OfficeLayoutConfig.ExitZone
			)
		end
	end

	local grid: CachedGrid = {
		cols = cols,
		rows = rows,
		step = step,
		blocked = blocked,
	}
	gridCache[fullKey] = grid
	return grid
end

local function nearestFreeCell(grid: CachedGrid, x: number, z: number): number
	local cols = grid.cols
	local rows = grid.rows
	local step = grid.step
	local blocked = grid.blocked

	local c0 = math.clamp(math.floor(x / step), 0, cols - 1)
	local r0 = math.clamp(math.floor(z / step), 0, rows - 1)
	local startIdx = r0 * cols + c0 + 1
	if not blocked[startIdx] then
		return startIdx
	end

	local bestIdx = -1
	local bestD = math.huge
	for dr = -8, 8 do
		local rr = r0 + dr
		if rr >= 0 and rr < rows then
			for dc = -8, 8 do
				local cc = c0 + dc
				if cc >= 0 and cc < cols then
					local idx = rr * cols + cc + 1
					if not blocked[idx] then
						local d = dr * dr + dc * dc
						if d < bestD then
							bestD = d
							bestIdx = idx
						end
					end
				end
			end
		end
	end
	return bestIdx
end

--[[
	Computes a smoothed waypoint list AND total path distance in studs from (sx, sz) to (tx, tz).
]]
function NavGrid.findPath(
	cacheKey: string,
	solids: { VisionMath.SolidBox },
	sx: number,
	sz: number,
	tx: number,
	tz: number,
	clearance: number?
): ({ PathPoint }, number)
	local r = clearance or GameConfig.NavClearance
	local gxTarget, gzTarget = VisionMath.nearestFreePoint(
		solids,
		tx,
		tz,
		r,
		GameConfig.FloorWidth,
		GameConfig.FloorHeight,
		OfficeLayoutConfig.ExitZone
	)

	if
		VisionMath.hasWalkLine(
			sx,
			sz,
			gxTarget,
			gzTarget,
			solids,
			r,
			GameConfig.FloorWidth,
			GameConfig.FloorHeight,
			OfficeLayoutConfig.ExitZone
		)
	then
		return { { x = gxTarget, z = gzTarget } }, math.hypot(gxTarget - sx, gzTarget - sz)
	end

	local grid = NavGrid.getGrid(cacheKey, solids, r)
	local start = nearestFreeCell(grid, sx, sz)
	local goal = nearestFreeCell(grid, gxTarget, gzTarget)
	if start < 1 or goal < 1 or start == goal then
		return { { x = gxTarget, z = gzTarget } }, math.hypot(gxTarget - sx, gzTarget - sz)
	end

	local cols = grid.cols
	local rows = grid.rows
	local step = grid.step
	local blocked = grid.blocked
	local total = cols * rows

	local gScore = table.create(total, math.huge)
	local cameFrom = table.create(total, 0)
	local closed = table.create(total, false)

	local goalZero = goal - 1
	local gx = goalZero % cols
	local gz = math.floor(goalZero / cols)

	-- Binary min-heap (1-indexed)
	local heapIds = { start }
	local startZero = start - 1
	local heapF = { math.abs((startZero % cols) - gx) + math.abs(math.floor(startZero / cols) - gz) }
	gScore[start] = 0.0

	local function heapPush(id: number, f: number)
		table.insert(heapIds, id)
		table.insert(heapF, f)
		local i = #heapIds
		while i > 1 do
			local p = math.floor(i * 0.5)
			if heapF[p] <= f then
				break
			end
			heapIds[i] = heapIds[p]
			heapF[i] = heapF[p]
			i = p
		end
		heapIds[i] = id
		heapF[i] = f
	end

	local function heapPop(): number
		local top = heapIds[1]
		local lastId = table.remove(heapIds) :: number
		local lastF = table.remove(heapF) :: number
		local n = #heapIds
		if n > 0 then
			local i = 1
			while true do
				local l = i * 2
				local rIdx = l + 1
				local smallest = i
				local sVal = lastF
				if l <= n and heapF[l] < sVal then
					smallest = l
					sVal = heapF[l]
				end
				if rIdx <= n and heapF[rIdx] < sVal then
					smallest = rIdx
				end
				if smallest == i then
					break
				end
				heapIds[i] = heapIds[smallest]
				heapF[i] = heapF[smallest]
				i = smallest
			end
			heapIds[i] = lastId
			heapF[i] = lastF
		end
		return top
	end

	local found = false
	while #heapIds > 0 do
		local curr = heapPop()
		if closed[curr] then
			continue
		end
		closed[curr] = true
		if curr == goal then
			found = true
			break
		end

		local currZero = curr - 1
		local cx = currZero % cols
		local cz = math.floor(currZero / cols)

		for dIdx = 1, #DIRS do
			local dir = DIRS[dIdx]
			local dx, dz, cost = dir[1], dir[2], dir[3]
			local nx = cx + dx
			local nz = cz + dz
			if nx >= 0 and nz >= 0 and nx < cols and nz < rows then
				local nid = nz * cols + nx + 1
				if not blocked[nid] and not closed[nid] then
					-- Prevent diagonal corner clipping
					if dx ~= 0 and dz ~= 0 then
						local adj1 = cz * cols + nx + 1
						local adj2 = nz * cols + cx + 1
						if blocked[adj1] or blocked[adj2] then
							continue
						end
					end

					-- Gentle wall-hugging penalty keeps Bears centered in doorways & aisles
					local wallNear = 0
					if nx > 0 and blocked[nid - 1] then
						wallNear += 1
					end
					if nx + 1 < cols and blocked[nid + 1] then
						wallNear += 1
					end
					if nz > 0 and blocked[nid - cols] then
						wallNear += 1
					end
					if nz + 1 < rows and blocked[nid + cols] then
						wallNear += 1
					end

					local ng = gScore[curr] + cost + wallNear * 0.12
					if ng < gScore[nid] then
						gScore[nid] = ng
						cameFrom[nid] = curr
						heapPush(nid, ng + math.hypot(nx - gx, nz - gz))
					end
				end
			end
		end
	end

	if not found then
		return { { x = gxTarget, z = gzTarget } }, math.hypot(gxTarget - sx, gzTarget - sz)
	end

	local raw: { PathPoint } = {}
	local cur = goal
	while cur ~= 0 and cur ~= start do
		local czero = cur - 1
		table.insert(raw, {
			x = ((czero % cols) + 0.5) * step,
			z = (math.floor(czero / cols) + 0.5) * step,
		})
		cur = cameFrom[cur]
	end

	-- Reverse raw path
	local nRaw = #raw
	for i = 1, math.floor(nRaw * 0.5) do
		raw[i], raw[nRaw - i + 1] = raw[nRaw - i + 1], raw[i]
	end
	if
		not VisionMath.isBlocked(
			gxTarget,
			gzTarget,
			r,
			solids,
			GameConfig.FloorWidth,
			GameConfig.FloorHeight,
			OfficeLayoutConfig.ExitZone
		)
	then
		table.insert(raw, { x = gxTarget, z = gzTarget })
	end

	-- String-pull line-of-sight smoothing
	local smooth: { PathPoint } = {}
	local anchorX, anchorZ = sx, sz
	local idx = 1
	local totalDist = 0.0

	while idx <= #raw do
		local far = #raw
		while
			far > idx
			and not VisionMath.hasWalkLine(
				anchorX,
				anchorZ,
				raw[far].x,
				raw[far].z,
				solids,
				r,
				GameConfig.FloorWidth,
				GameConfig.FloorHeight,
				OfficeLayoutConfig.ExitZone
			)
		do
			far -= 1
		end
		local pt = raw[far]
		totalDist += math.hypot(pt.x - anchorX, pt.z - anchorZ)
		table.insert(smooth, pt)
		anchorX, anchorZ = pt.x, pt.z
		idx = far + 1
	end

	if #smooth == 0 then
		return { { x = gxTarget, z = gzTarget } }, math.hypot(gxTarget - sx, gzTarget - sz)
	end
	return smooth, totalDist
end

return table.freeze(NavGrid)
