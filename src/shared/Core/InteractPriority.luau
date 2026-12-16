--!strict
--[[
	InteractPriority.luau
	Deterministic context-action priority resolver & throw landing solver.
	Audit Fix A2: Interact (`E` / Mobile Use) NEVER throws a held item!
	Throwing is cleanly decoupled onto `Left Click` / `F` / Mobile Throw button.

	Priority Order:
	1. Assigned Personal Objective Station (never blocked by holding an item)
	2. High-Priority Fixed Props (Blinds, Copier, Microwave, Toilet, Power Switch)
	3. Pick Up Portable Throwable (when hands are empty)
	4. Repeatable Desk Phones
]]

local GameConfig = require(script.Parent.Parent.Config.GameConfig)
local LevelsConfig = require(script.Parent.Parent.Config.LevelsConfig)
local OfficeLayoutConfig = require(script.Parent.Parent.Config.OfficeLayoutConfig)
local PropsConfig = require(script.Parent.Parent.Config.PropsConfig)
local VisionMath = require(script.Parent.VisionMath)

export type PromptCandidate = {
	kind: "objective" | "fixed" | "pickup",
	targetId: string,
	labelEn: string,
	labelZh: string,
	distance: number,
}

export type EvalContext = {
	playerX: number,
	playerZ: number,
	assignedStation: LevelsConfig.ObjectiveStation?,
	objectiveDone: boolean,
	heldItemId: string?,
	propCooldowns: { [string]: number },
	availablePickups: { [string]: boolean },
	blindsLeft: number,
	blindsLockedLeft: number,
	permanentBlackout: boolean,
}

local InteractPriority = {}

function InteractPriority.findBestPrompt(ctx: EvalContext): PromptCandidate?
	-- Priority 1: Assigned Personal Objective
	local st = ctx.assignedStation
	if st and not ctx.objectiveDone then
		local d = math.hypot(ctx.playerX - st.x, ctx.playerZ - st.z)
		if d <= st.radius then
			return {
				kind = "objective",
				targetId = st.id,
				labelEn = st.promptEn,
				labelZh = st.promptZh,
				distance = d,
			}
		end
	end

	-- Priority 2: High-Priority Fixed Props (non-phone)
	local bestFixed: PromptCandidate? = nil
	local bestFixedD = math.huge
	for _, prop in ipairs(PropsConfig.FixedProps) do
		if prop.kind == "phone" then
			continue
		end
		if prop.kind == "power" and ctx.permanentBlackout then
			continue
		end

		-- Special Weaponized Blinds logic:
		-- If blinds are closed (blindsLeft > 0), rivals can re-open them once the 2.5s lock expires!
		local isBlindsReopen = false
		if prop.kind == "blinds" and ctx.blindsLeft > 0 then
			if ctx.blindsLockedLeft > 0 then
				continue
			end
			isBlindsReopen = true
		elseif (ctx.propCooldowns[prop.id] or 0) > 0 then
			continue
		end

		local d = math.hypot(ctx.playerX - prop.x, ctx.playerZ - prop.z)
		if d <= prop.interactRadius and d < bestFixedD then
			bestFixedD = d
			bestFixed = {
				kind = "fixed",
				targetId = prop.id,
				labelEn = if isBlindsReopen then "Yank Blinds OPEN (Expose Rivals!)" else prop.labelEn,
				labelZh = if isBlindsReopen then "陰濕拉開百葉簾 (出賣對手!)" else prop.labelZh,
				distance = d,
			}
		end
	end
	if bestFixed then
		return bestFixed
	end

	-- Priority 3: Pick Up or Swap Portable Throwable
	do
		local bestPick: PromptCandidate? = nil
		local bestPickD = math.huge
		for _, node in ipairs(PropsConfig.PickupNodes) do
			if not ctx.availablePickups[node.id] then
				continue
			end
			if ctx.heldItemId == node.id then
				continue
			end
			local d = math.hypot(ctx.playerX - node.x, ctx.playerZ - node.z)
			if d <= node.interactRadius and d < bestPickD then
				bestPickD = d
				local isSwap = (ctx.heldItemId ~= nil)
				bestPick = {
					kind = "pickup",
					targetId = node.id,
					labelEn = if isSwap then `Swap for {node.nameEn}` else `Pick Up {node.nameEn}`,
					labelZh = if isSwap then `換成{node.nameZh}` else `執起{node.nameZh}`,
					distance = d,
				}
			end
		end
		if bestPick then
			return bestPick
		end
	end

	-- Priority 4: Repeatable Desk Phones
	local bestPhone: PromptCandidate? = nil
	local bestPhoneD = math.huge
	for _, prop in ipairs(PropsConfig.FixedProps) do
		if prop.kind ~= "phone" then
			continue
		end
		if (ctx.propCooldowns[prop.id] or 0) > 0 then
			continue
		end
		local d = math.hypot(ctx.playerX - prop.x, ctx.playerZ - prop.z)
		if d <= prop.interactRadius and d < bestPhoneD then
			bestPhoneD = d
			bestPhone = {
				kind = "fixed",
				targetId = prop.id,
				labelEn = prop.labelEn,
				labelZh = prop.labelZh,
				distance = d,
			}
		end
	end

	return bestPhone
end

--[[
	Computes a wall-clipped, furniture-snapped throw landing point in XZ studs.
	Shared by Client AimPreviewController (dotted trajectory arc) and Server SabotageService.
]]
function InteractPriority.computeThrowTarget(
	originX: number,
	originZ: number,
	dirX: number,
	dirZ: number,
	maxDist: number,
	solids: { VisionMath.SolidBox }
): (number, number)
	local mag = math.hypot(dirX, dirZ)
	local nx = if mag > 1e-4 then dirX / mag else 0
	local nz = if mag > 1e-4 then dirZ / mag else -1

	local best = maxDist
	for i = 1, #solids do
		local s = solids[i]
		if s.kind == "tall" or s.kind == "interior" or s.kind == "glass" then
			local hit = VisionMath.rayHitsBox(originX, originZ, nx, nz, best, s)
			if hit ~= nil and hit < best then
				best = hit
			end
		end
	end

	local travel = math.max(2.0, best - 1.6)
	local rawX = math.clamp(originX + nx * travel, 2.5, GameConfig.FloorWidth - 2.5)
	local rawZ = math.clamp(originZ + nz * travel, 2.5, GameConfig.FloorHeight - 2.5)

	local landX, landZ = VisionMath.nearestFreePoint(
		solids,
		rawX,
		rawZ,
		1.25,
		GameConfig.FloorWidth,
		GameConfig.FloorHeight,
		OfficeLayoutConfig.ExitZone
	)

	return math.clamp(landX, 2.2, GameConfig.FloorWidth - 2.2), math.clamp(landZ, 2.2, GameConfig.FloorHeight - 2.2)
end

return table.freeze(InteractPriority)
