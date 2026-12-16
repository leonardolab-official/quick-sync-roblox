--!strict
--[[
	AimPreviewController.luau
	Computes live throw aim direction (PC Mouse-on-floor raycast; Mobile/Gamepad facing
	with magnetic forward rival soft-lock) and renders a 12-dot parabolic trajectory arc +
	3.8-stud (2.8 Stapler) landing splash ring whenever holding a Mug, Can, or Stapler!
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared.Config.GameConfig)
local InteractPriority = require(Shared.Core.InteractPriority)
local LevelsConfig = require(Shared.Config.LevelsConfig)
local MapSolids = require(Shared.Core.MapSolids)
local PropsConfig = require(Shared.Config.PropsConfig)

local ClientState = require(script.Parent.ClientState)

local LocalPlayer = Players.LocalPlayer
local ARC_DOTS = 12
local PARKED_POS = Vector3.new(0, -500, 0)

local AimPreviewController = {}

local currentAimDirX = 0.0
local currentAimDirZ = -1.0

local previewFolder: Folder
local dotParts: { Part } = {}
local landingRing: Part
local aimHintGui: BillboardGui
local aimHintLabel: TextLabel

local function forEachRivalRoot(callback: (hrp: BasePart) -> boolean)
	for _, other in ipairs(Players:GetPlayers()) do
		if other ~= LocalPlayer and other.Character then
			local oHrp = other.Character:FindFirstChild("HumanoidRootPart")
			if oHrp and oHrp:IsA("BasePart") and oHrp.Position.Z > 1.0 then
				if callback(oHrp) then
					return
				end
			end
		end
	end
	local botFolder = workspace:FindFirstChild("QS_BotRacers")
	if botFolder then
		for _, botModel in ipairs(botFolder:GetChildren()) do
			local bHrp = botModel:FindFirstChild("HumanoidRootPart")
			if bHrp and bHrp:IsA("BasePart") and bHrp.Position.Z > 1.0 then
				if callback(bHrp) then
					return
				end
			end
		end
	end
end

local function initVisuals()
	previewFolder = Instance.new("Folder")
	previewFolder.Name = "QS_ThrowAimPreview"
	previewFolder.Parent = workspace

	for i = 1, ARC_DOTS do
		local dot = Instance.new("Part")
		dot.Name = `ArcDot_{i}`
		dot.Shape = Enum.PartType.Ball
		dot.Size = Vector3.new(0.34, 0.34, 0.34)
		dot.Anchored = true
		dot.CanCollide = false
		dot.CanQuery = false
		dot.CanTouch = false
		dot.CastShadow = false
		dot.Material = Enum.Material.Neon
		dot.Color = Color3.fromHex("#FFE14A")
		dot.Transparency = 1
		dot.Position = PARKED_POS
		dot.Parent = previewFolder
		table.insert(dotParts, dot)
	end

	landingRing = Instance.new("Part")
	landingRing.Name = "SplashLandingRing"
	landingRing.Shape = Enum.PartType.Cylinder
	landingRing.Anchored = true
	landingRing.CanCollide = false
	landingRing.CanQuery = false
	landingRing.CanTouch = false
	landingRing.CastShadow = false
	landingRing.Material = Enum.Material.Neon
	landingRing.Color = Color3.fromHex("#FFE14A")
	landingRing.Transparency = 1
	landingRing.Size = Vector3.new(0.08, 7.6, 7.6)
	landingRing.Position = PARKED_POS
	landingRing.Parent = previewFolder

	aimHintGui = Instance.new("BillboardGui")
	aimHintGui.Name = "ThrowAimHint"
	aimHintGui.Size = UDim2.fromOffset(118, 22)
	aimHintGui.StudsOffset = Vector3.new(0, 1.35, 0)
	aimHintGui.AlwaysOnTop = true
	aimHintGui.MaxDistance = 85
	aimHintGui.Enabled = false
	aimHintGui.Parent = landingRing

	aimHintLabel = Instance.new("TextLabel")
	aimHintLabel.Size = UDim2.fromScale(1, 1)
	aimHintLabel.BackgroundColor3 = Color3.fromHex("#12161C")
	aimHintLabel.BackgroundTransparency = 0.2
	aimHintLabel.BorderSizePixel = 0
	aimHintLabel.Font = Enum.Font.GothamBlack
	aimHintLabel.TextSize = 10
	aimHintLabel.TextColor3 = Color3.fromHex("#FFE14A")
	aimHintLabel.Text = "[CLICK / F] THROW"
	aimHintLabel.Parent = aimHintGui
	Instance.new("UICorner", aimHintLabel).CornerRadius = UDim.new(0, 5)
end

local function hidePreview()
	for _, dot in ipairs(dotParts) do
		if dot.Transparency < 1 then
			dot.Transparency = 1
			dot.Position = PARKED_POS
		end
	end
	if landingRing.Transparency < 1 then
		landingRing.Transparency = 1
		landingRing.Position = PARKED_POS
	end
	if aimHintGui.Enabled then
		aimHintGui.Enabled = false
	end
end

function AimPreviewController.getCurrentAimDir(): (number, number)
	return currentAimDirX, currentAimDirZ
end

local function computeDesiredAim(myX: number, myZ: number, hrpLook: Vector3, maxThrowDist: number): (number, number)
	local preferMouse = UserInputService.KeyboardEnabled
		and UserInputService.MouseEnabled
		and (UserInputService:GetLastInputType() ~= Enum.UserInputType.Touch)
		and (UserInputService:GetLastInputType() ~= Enum.UserInputType.Gamepad1)

	if preferMouse then
		local cam = workspace.CurrentCamera
		if cam then
			local mLoc = UserInputService:GetMouseLocation()
			local ray = cam:ViewportPointToRay(mLoc.X, mLoc.Y)
			if math.abs(ray.Direction.Y) > 1e-4 then
				local t = (1.5 - ray.Origin.Y) / ray.Direction.Y
				if t > 0 then
					local hitPt = ray.Origin + ray.Direction * t
					local dx = hitPt.X - myX
					local dz = hitPt.Z - myZ
					local mag = math.hypot(dx, dz)
					if mag > 0.25 then
						return dx / mag, dz / mag
					end
				end
			end
		end
	end

	-- Touch / Gamepad: default to character look direction + soft magnetic lock onto forward rivals (humans + AI bots)!
	local fwdX = hrpLook.X
	local fwdZ = hrpLook.Z
	local fMag = math.hypot(fwdX, fwdZ)
	if fMag > 1e-3 then
		fwdX /= fMag
		fwdZ /= fMag
	else
		fwdX, fwdZ = 0, -1
	end

	local bestLockX, bestLockZ = fwdX, fwdZ
	local bestDot = math.cos(math.rad(30)) -- 30° magnetic soft-lock cone
	forEachRivalRoot(function(oHrp: BasePart): boolean
		local dx = oHrp.Position.X - myX
		local dz = oHrp.Position.Z - myZ
		local d = math.hypot(dx, dz)
		if d > 1.5 and d <= maxThrowDist + 2.5 then
			local nx, nz = dx / d, dz / d
			local dot = nx * fwdX + nz * fwdZ
			if dot > bestDot then
				bestDot = dot
				bestLockX, bestLockZ = nx, nz
			end
		end
		return false
	end)

	return bestLockX, bestLockZ
end

function AimPreviewController.init()
	initVisuals()

	RunService.RenderStepped:Connect(function()
		local heldId = ClientState.heldItemId
		if
			not heldId
			or not ClientState.isActiveRacer
			or ClientState.isEscaped
			or ClientState.detentionLeft > 0
			or ClientState.socialHoldLeft > 0
		then
			hidePreview()
			return
		end

		local spec = PropsConfig.PickupById[heldId]
		local char = LocalPlayer.Character
		local hrp = if char then char:FindFirstChild("HumanoidRootPart") else nil
		if not spec or not (hrp and hrp:IsA("BasePart")) then
			hidePreview()
			return
		end

		local myX, myZ = hrp.Position.X, hrp.Position.Z
		local dirX, dirZ = computeDesiredAim(myX, myZ, hrp.CFrame.LookVector, spec.throwDist)
		currentAimDirX, currentAimDirZ = dirX, dirZ

		local lvl = LevelsConfig.ById[ClientState.dayId]
		local solids = MapSolids.getSolids(if lvl then lvl.carts else nil)
		local tx, tz = InteractPriority.computeThrowTarget(myX, myZ, dirX, dirZ, spec.throwDist, solids)

		-- Highlight splash ring red/gold if any rival racer (human or AI bot) is inside the splash forgiveness zone!
		local rivalInSplash = false
		forEachRivalRoot(function(oHrp: BasePart): boolean
			if math.hypot(oHrp.Position.X - tx, oHrp.Position.Z - tz) <= spec.splashRadius then
				rivalInSplash = true
				return true
			end
			return false
		end)

		local arcColor = if rivalInSplash then Color3.fromHex("#FF5A4A") else Color3.fromHex("#FFE14A")
		for i = 1, ARC_DOTS do
			local t = i / (ARC_DOTS + 1)
			local px = myX + (tx - myX) * t
			local pz = myZ + (tz - myZ) * t
			local py = 2.8 * (1 - t) + 0.25 * t + 4.0 * t * (1 - t) * GameConfig.ThrowArcPeakStuds
			local dot = dotParts[i]
			dot.Color = arcColor
			dot.Transparency = 0.25
			dot.Position = Vector3.new(px, py, pz)
		end

		local diam = spec.splashRadius * 2
		landingRing.Color = arcColor
		landingRing.Transparency = if rivalInSplash then 0.38 else 0.62
		landingRing.Size = Vector3.new(0.08, diam, diam)
		landingRing.CFrame = CFrame.new(tx, 0.08, tz) * CFrame.Angles(0, 0, math.rad(90))

		local isZh = (ClientState.locale == "zh-HK")
		if UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled then
			aimHintLabel.Text = if isZh then "撳 [掟出]" else "TAP [THROW]"
		else
			aimHintLabel.Text = if isZh then "[左鍵 / F] 掟出" else "[CLICK / F] THROW"
		end
		aimHintLabel.TextColor3 = arcColor
		aimHintGui.Enabled = true
	end)
end

return table.freeze(AimPreviewController)
