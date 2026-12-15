--!strict
--[[
	TacticalCameraController.luau
	Implements Locked Pillar #1 & Audit Fix A3:
	- Locked `CameraType.Scriptable` Elevated Tactical 3rd-Person camera
	- Oriented with **South Glass Exit = TOP of Screen** (camera sits at +Z looking toward -Z),
	  so Roblox's built-in `W` / Mobile Thumbstick UP moves straight toward the Exit!
	- Adaptive Portrait vs. Landscape FOV + smooth Seated Intro / Cubicle Detention zoom
	- Blackout claustrophobia pull-in & Alert Trauma Shake
	- Camera-to-Head Interior Wall Cutaway (`LocalTransparencyModifier = 0.65`) + occluded player Highlight
	- Top-Down Full-Office Spectator Overview (`height = 116 studs`) with 1-click racer follow
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared.Config.GameConfig)

local ClientState = require(script.Parent.ClientState)

local LocalPlayer = Players.LocalPlayer

local TacticalCameraController = {}

local seatZoomBlend = 0.0
local smoothedFocus = Vector3.new(66.0, 2.5, 44.0)
local fadedWalls: { [BasePart]: number } = {}
local occlusionHighlight: Highlight? = nil

local function computeAdaptiveFov(aspect: number): number
	if aspect < 0.85 then
		return 45 + aspect * 5
	elseif aspect > 1.65 then
		return 50 - math.min(1, (aspect - 1.65) / 1.2) * 8
	end
	return 50
end

local function ensurePlayerHighlight(character: Model): Highlight
	if occlusionHighlight and occlusionHighlight.Parent == character then
		return occlusionHighlight
	end
	if occlusionHighlight then
		occlusionHighlight:Destroy()
	end
	local hl = Instance.new("Highlight")
	hl.Name = "QS_WallCutawayOutline"
	hl.DepthMode = Enum.HighlightDepthMode.Occluded
	hl.FillTransparency = 0.82
	hl.FillColor = Color3.fromHex("#5EC8FF")
	hl.OutlineColor = Color3.fromHex("#FFFFFF")
	hl.OutlineTransparency = 0.15
	hl.Enabled = false
	hl.Parent = character
	occlusionHighlight = hl
	return hl
end

local function updateWallCutaway(camPos: Vector3, character: Model?, dt: number)
	local hitInteriorSet: { [BasePart]: boolean } = {}
	local isOccluded = false

	if character then
		local head = (character:FindFirstChild("Head") or character:FindFirstChild("HumanoidRootPart")) :: BasePart?
		if head then
			local rayParams = RaycastParams.new()
			rayParams.FilterType = Enum.RaycastFilterType.Include
			rayParams.FilterDescendantsInstances = CollectionService:GetTagged(GameConfig.Tags.InteriorCutaway)

			local dir = head.Position - camPos
			local result = workspace:Raycast(camPos, dir, rayParams)
			if result and result.Instance and result.Instance:IsA("BasePart") then
				hitInteriorSet[result.Instance] = true
				isOccluded = true
			end

			local hl = ensurePlayerHighlight(character)
			hl.Enabled = isOccluded
		end
	end

	-- Smoothly fade obstructing 7.2-stud interior walls to 0.65 transparency, and restore cleared walls
	for part, _ in pairs(hitInteriorSet) do
		local curr = fadedWalls[part] or 0.0
		local nextVal = math.min(0.68, curr + dt * 5.5)
		fadedWalls[part] = nextVal
		part.LocalTransparencyModifier = nextVal
	end

	for part, curr in pairs(fadedWalls) do
		if not hitInteriorSet[part] then
			if not part.Parent then
				fadedWalls[part] = nil
			else
				local nextVal = math.max(0.0, curr - dt * 5.0)
				if nextVal <= 0.01 then
					part.LocalTransparencyModifier = 0.0
					fadedWalls[part] = nil
				else
					part.LocalTransparencyModifier = nextVal
					fadedWalls[part] = nextVal
				end
			end
		end
	end
end

local function getFollowTargetPosition(): (Vector3, Model?)
	-- If spectating another racer in "follow" mode during an active race
	local inRacePhase = (ClientState.phase == "Racing" or ClientState.phase == "SoloTrial" or ClientState.phase == "SeatedIntro")
	if inRacePhase and (not ClientState.isActiveRacer or ClientState.isEscaped) then
		if ClientState.spectateMode == "overview" then
			return Vector3.new(GameConfig.FloorWidth * 0.5, 1.0, GameConfig.FloorHeight * 0.5), nil
		elseif ClientState.spectateMode == "follow" then
			local candidates: { Model } = {}
			for _, p in ipairs(Players:GetPlayers()) do
				if p.Character then
					table.insert(candidates, p.Character)
				end
			end
			local botFolder = workspace:FindFirstChild("QS_BotRacers")
			if botFolder then
				for _, m in ipairs(botFolder:GetChildren()) do
					if m:IsA("Model") then
						table.insert(candidates, m)
					end
				end
			end
			if #candidates > 0 then
				for offset = 0, #candidates - 1 do
					local idx = ((ClientState.spectateTargetIndex + offset - 1) % #candidates) + 1
					local tChar = candidates[idx]
					local tHrp = tChar:FindFirstChild("HumanoidRootPart")
					if tHrp and tHrp:IsA("BasePart") and tHrp.Position.Z > 0 then
						return tHrp.Position, tChar
					end
				end
			end
		end
	end

	local char = LocalPlayer.Character
	local hrp = if char then char:FindFirstChild("HumanoidRootPart") else nil
	if hrp and hrp:IsA("BasePart") then
		return hrp.Position, char
	end
	return Vector3.new(66.0, 2.5, -18.0), nil
end

function TacticalCameraController.init()
	RunService:BindToRenderStep("QS_TacticalCamera", Enum.RenderPriority.Camera.Value + 5, function(rawDt: number)
		local cam = workspace.CurrentCamera
		if not cam then
			return
		end
		local dt = math.clamp(rawDt, 0.001, 0.08)
		cam.CameraType = Enum.CameraType.Scriptable

		local vp = cam.ViewportSize
		local aspect = if vp.Y > 0 then vp.X / vp.Y else 1.5
		local baseFov = computeAdaptiveFov(aspect)

		local inRacePhase = (ClientState.phase == "Racing" or ClientState.phase == "SoloTrial" or ClientState.phase == "SeatedIntro")
		local isOverviewSpectator = inRacePhase
			and (not ClientState.isActiveRacer or ClientState.isEscaped)
			and ClientState.spectateMode == "overview"

		if isOverviewSpectator then
			-- Full-floor top-down overview of the 132x88 office chaos!
			cam.FieldOfView = baseFov
			local vHalf = math.tan(math.rad(baseFov * 0.5))
			local hHalf = vHalf * math.max(0.5, aspect)
			local topY = math.clamp(
				math.max((GameConfig.FloorWidth * 0.54) / hHalf, (GameConfig.FloorHeight * 0.54) / vHalf),
				75.0,
				145.0
			)
			local cx = GameConfig.FloorWidth * 0.5
			local cz = GameConfig.FloorHeight * 0.5
			local desiredPos = Vector3.new(cx, topY, cz + 4.0)
			cam.CFrame = CFrame.lookAt(desiredPos, Vector3.new(cx, 0, cz))
			updateWallCutaway(desiredPos, nil, dt)
			return
		end

		local targetPos, targetChar = getFollowTargetPosition()
		local lerpAlpha = 1.0 - math.pow(0.0015, dt)
		smoothedFocus = smoothedFocus:Lerp(Vector3.new(targetPos.X, 2.4, targetPos.Z), lerpAlpha)

		-- Seated Intro / Cubicle Detention close-up blend
		local wantSeatZoom = if (ClientState.phase == "SeatedIntro" and ClientState.isActiveRacer)
				or ClientState.inDeskLecture
			then 1.0
			else 0.0
		seatZoomBlend += (wantSeatZoom - seatZoomBlend) * (1.0 - math.pow(0.025, dt))

		local isPortrait = aspect < 0.95
		local dark = ClientState.lightsOut and inRacePhase

		-- Camera sits at +Z looking toward -Z (so South Glass Exit at Z=3.7 is at the TOP of screen!)
		local yStand = if isPortrait then (if dark then 31.0 else 36.0) else (if dark then 26.5 else 30.5)
		local zStand = if isPortrait then 20.5 else 23.0 -- ~52-54° downward pitch
		local ySeat = 13.5
		local zSeat = 9.5

		local camY = yStand + (ySeat - yStand) * seatZoomBlend
		local camZOffset = zStand + (zSeat - zStand) * seatZoomBlend
		cam.FieldOfView = baseFov + (36.0 - baseFov) * seatZoomBlend

		-- Subtle Alert Trauma Shake
		local shakeMag = ClientState.spotTension * 0.42
		local sx = (math.random() - 0.5) * shakeMag
		local sz = (math.random() - 0.5) * shakeMag

		local focus = smoothedFocus + Vector3.new(sx, 0, sz)
		local camPos = Vector3.new(focus.X, camY, focus.Z + camZOffset)
		cam.CFrame = CFrame.lookAt(camPos, focus)

		updateWallCutaway(camPos, targetChar, dt)
	end)
end

return table.freeze(TacticalCameraController)
