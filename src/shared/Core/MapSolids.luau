--!strict
--[[
	MapSolids.luau
	Extracts and caches 2D XZ AABB solids & cover volumes from Workspace.OfficeMap
	(via CollectionService tags & Attributes so Studio level artists can freely adjust parts),
	falling back to OfficeLayoutConfig if no tagged parts exist.
]]

local CollectionService = game:GetService("CollectionService")

local GameConfig = require(script.Parent.Parent.Config.GameConfig)
local OfficeLayoutConfig = require(script.Parent.Parent.Config.OfficeLayoutConfig)
local VisionMath = require(script.Parent.VisionMath)

local MapSolids = {}

local cacheByKey: { [string]: { VisionMath.SolidBox } } = {}

local function cartKeySet(activeCarts: { string }?): ({ [string]: boolean }, string)
	local set: { [string]: boolean } = {}
	if not activeCarts or #activeCarts == 0 then
		return set, "none"
	end
	local copy = table.clone(activeCarts)
	table.sort(copy)
	for _, k in ipairs(copy) do
		set[k] = true
	end
	return set, table.concat(copy, "+")
end

function MapSolids.invalidateCache()
	table.clear(cacheByKey)
end

function MapSolids.getSolids(activeCarts: { string }?): { VisionMath.SolidBox }
	local cartSet, keySuffix = cartKeySet(activeCarts)
	local cacheKey = `solids@{keySuffix}`
	local hit = cacheByKey[cacheKey]
	if hit then
		return hit
	end

	local taggedParts = CollectionService:GetTagged(GameConfig.Tags.Solid)
	if #taggedParts == 0 then
		local fallback = OfficeLayoutConfig.getFallbackSolids(activeCarts)
		cacheByKey[cacheKey] = fallback
		return fallback
	end

	local list: { VisionMath.SolidBox } = table.create(#taggedParts)
	for _, inst in ipairs(taggedParts) do
		if inst:IsA("BasePart") then
			local cartGroup = inst:GetAttribute("CartGroup")
			if typeof(cartGroup) == "string" and cartGroup ~= "" then
				if not cartSet[cartGroup] then
					continue
				end
			end

			local rawKind = inst:GetAttribute("SolidKind")
			local kind: VisionMath.SolidKind = "low"
			if
				rawKind == "tall"
				or rawKind == "interior"
				or rawKind == "glass"
				or rawKind == "low"
				or rawKind == "cover"
			then
				kind = rawKind :: VisionMath.SolidKind
			end

			local cf = inst.CFrame
			local size = inst.Size
			-- Axis-aligned XZ bounding box supporting 0/90/arbitrary yaw rotations cleanly
			local rightX = math.abs(cf.RightVector.X) * size.X * 0.5
			local lookX = math.abs(cf.LookVector.X) * size.Z * 0.5
			local halfW = rightX + lookX

			local rightZ = math.abs(cf.RightVector.Z) * size.X * 0.5
			local lookZ = math.abs(cf.LookVector.Z) * size.Z * 0.5
			local halfD = rightZ + lookZ

			local pos = cf.Position
			table.insert(list, {
				id = inst.Name,
				minX = pos.X - halfW,
				maxX = pos.X + halfW,
				minZ = pos.Z - halfD,
				maxZ = pos.Z + halfD,
				kind = kind,
				h = size.Y,
				isCart = (typeof(cartGroup) == "string" and cartGroup ~= ""),
			})
		end
	end

	cacheByKey[cacheKey] = list
	return list
end

return table.freeze(MapSolids)
