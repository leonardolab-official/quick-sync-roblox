--!strict
--[[
	PlayerAnimationController.luau
	Hybrid R15 Animation & Procedural Motor6D Pose Controller for Quick Sync? (Roblox).
	- Synchronizes crouching, cubicle-chair frantic typing, mug/puddle stumbles, social-hold
	  polite nodding, Podium victory celebrations, and Break Room Office Emotes across ALL
	  visible R15 players in the server (zero console errors out-of-the-box in Studio!).
	- Automatically loads and plays custom `rbxassetid://` AnimationTracks whenever specified
	  in `AnimationConfig.luau`, and seamlessly falls back to smooth 60Hz+ `Motor6D.Transform`
	  procedural poses on `RunService.Stepped` when `rbxassetid == ""`.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local AnimationConfig = require(Shared.Config.AnimationConfig)
local Remotes = require(Shared.Core.Remotes)

local ClientState = require(script.Parent.ClientState)

local LocalPlayer = Players.LocalPlayer

type JointMap = {
	Root: Motor6D?,
	Waist: Motor6D?,
	Neck: Motor6D?,
	LeftShoulder: Motor6D?,
	RightShoulder: Motor6D?,
	LeftElbow: Motor6D?,
	RightElbow: Motor6D?,
	LeftHip: Motor6D?,
	RightHip: Motor6D?,
	LeftKnee: Motor6D?,
	RightKnee: Motor6D?,
}

type PoseTransforms = {
	Root: CFrame?,
	Waist: CFrame?,
	Neck: CFrame?,
	LeftShoulder: CFrame?,
	RightShoulder: CFrame?,
	LeftElbow: CFrame?,
	RightElbow: CFrame?,
	LeftHip: CFrame?,
	RightHip: CFrame?,
	LeftKnee: CFrame?,
	RightKnee: CFrame?,
}

type PlayerAnimRuntime = {
	isCrouched: boolean,
	inDeskLecture: boolean,
	stunUntil: number,
	socialHoldUntil: number,
	timedAnimKey: AnimationConfig.AnimPoseKey?,
	timedAnimUntil: number,
	timedCancelOnMove: boolean,

	cachedCharacter: Model?,
	joints: JointMap,
	blendAlpha: number,
	poseClock: number,
	activeTrackKey: string?,
	activeTrack: AnimationTrack?,
	trackCache: { [string]: AnimationTrack },
}

local JOINT_NAMES = {
	"Root",
	"Waist",
	"Neck",
	"LeftShoulder",
	"RightShoulder",
	"LeftElbow",
	"RightElbow",
	"LeftHip",
	"RightHip",
	"LeftKnee",
	"RightKnee",
}

local PlayerAnimationController = {}

local runtimeByUserId: { [number]: PlayerAnimRuntime } = {}

local function getOrCreateRuntime(userId: number): PlayerAnimRuntime
	local rt = runtimeByUserId[userId]
	if not rt then
		rt = {
			isCrouched = false,
			inDeskLecture = false,
			stunUntil = 0,
			socialHoldUntil = 0,
			timedAnimKey = nil,
			timedAnimUntil = 0,
			timedCancelOnMove = false,

			cachedCharacter = nil,
			joints = {},
			blendAlpha = 0,
			poseClock = 0,
			activeTrackKey = nil,
			activeTrack = nil,
			trackCache = {},
		}
		runtimeByUserId[userId] = rt
	end
	return rt
end

local function refreshCharacterRig(rt: PlayerAnimRuntime, character: Model)
	if rt.cachedCharacter == character then
		return
	end
	if rt.activeTrack then
		pcall(function()
			rt.activeTrack:Stop(0.1)
		end)
	end
	rt.cachedCharacter = character
	rt.activeTrack = nil
	rt.activeTrackKey = nil
	table.clear(rt.trackCache)

	local joints: JointMap = {}
	for _, desc in ipairs(character:GetDescendants()) do
		if desc:IsA("Motor6D") then
			local jName = desc.Name
			if jName == "Root" or jName == "RootJoint" then
				joints.Root = joints.Root or desc
			elseif jName == "Waist" then
				joints.Waist = desc
			elseif jName == "Neck" then
				joints.Neck = desc
			elseif jName == "LeftShoulder" or jName == "Left Shoulder" then
				joints.LeftShoulder = joints.LeftShoulder or desc
			elseif jName == "RightShoulder" or jName == "Right Shoulder" then
				joints.RightShoulder = joints.RightShoulder or desc
			elseif jName == "LeftElbow" then
				joints.LeftElbow = desc
			elseif jName == "RightElbow" then
				joints.RightElbow = desc
			elseif jName == "LeftHip" or jName == "Left Hip" then
				joints.LeftHip = joints.LeftHip or desc
			elseif jName == "RightHip" or jName == "Right Hip" then
				joints.RightHip = joints.RightHip or desc
			elseif jName == "LeftKnee" then
				joints.LeftKnee = desc
			elseif jName == "RightKnee" then
				joints.RightKnee = desc
			end
		end
	end
	rt.joints = joints
end

local function stopCustomTrack(rt: PlayerAnimRuntime)
	if rt.activeTrack then
		local tr = rt.activeTrack
		rt.activeTrack = nil
		rt.activeTrackKey = nil
		pcall(function()
			tr:Stop(0.18)
		end)
	end
end

local function playCustomTrack(rt: PlayerAnimRuntime, character: Model, spec: AnimationConfig.AnimSpec): boolean
	if spec.rbxassetid == "" then
		stopCustomTrack(rt)
		return false
	end
	if rt.activeTrackKey == spec.id and rt.activeTrack and rt.activeTrack.IsPlaying then
		return true
	end

	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local animator = if humanoid then humanoid:FindFirstChildOfClass("Animator") else nil
	if not animator then
		return false
	end

	stopCustomTrack(rt)

	local cached = rt.trackCache[spec.id]
	if not cached then
		local anim = Instance.new("Animation")
		anim.AnimationId = spec.rbxassetid
		local ok, loaded = pcall(function()
			return animator:LoadAnimation(anim)
		end)
		anim:Destroy()
		if not ok or not loaded then
			return false
		end
		loaded.Priority = spec.priority
		loaded.Looped = spec.looped
		rt.trackCache[spec.id] = loaded
		cached = loaded
	end

	local okPlay = pcall(function()
		cached:Play(0.16)
	end)
	if not okPlay then
		return false
	end
	rt.activeTrackKey = spec.id
	rt.activeTrack = cached
	return true
end

--[[
	Computes procedural R15 Motor6D transforms for any pose without an rbxassetid override.
	Note on R15 axes (+X right, +Y up, -Z forward):
	- Downward limbs (Shoulders, Elbows, Hips, Knees): +rx swings FORWARD (-Z), -rx swings BACKWARD (+Z).
	- Upward joints (Waist, Neck): -rx leans/nods FORWARD (-Z), +rx leans BACKWARD (+Z).
]]
local function solveProceduralPose(poseKey: AnimationConfig.AnimPoseKey, t: number): PoseTransforms
	if poseKey == "CrouchIdle" then
		return {
			Root = CFrame.new(0, -1.22, 0),
			Waist = CFrame.Angles(math.rad(-26), 0, 0),
			Neck = CFrame.Angles(math.rad(18), math.sin(t * 1.8) * 0.14, 0),
			LeftHip = CFrame.Angles(math.rad(62), 0, math.rad(-5)),
			RightHip = CFrame.Angles(math.rad(62), 0, math.rad(5)),
			LeftKnee = CFrame.Angles(math.rad(-78), 0, 0),
			RightKnee = CFrame.Angles(math.rad(-78), 0, 0),
			LeftShoulder = CFrame.Angles(math.rad(20), 0, math.rad(-10)),
			RightShoulder = CFrame.Angles(math.rad(20), 0, math.rad(10)),
			LeftElbow = CFrame.Angles(math.rad(52), 0, 0),
			RightElbow = CFrame.Angles(math.rad(52), 0, 0),
		}
	elseif poseKey == "CrouchWalk" then
		local stride = math.sin(t * 9.5) * 0.42
		local bob = math.abs(math.cos(t * 9.5)) * 0.10
		return {
			Root = CFrame.new(0, -1.18 + bob, 0),
			Waist = CFrame.Angles(math.rad(-28), -stride * 0.18, 0),
			Neck = CFrame.Angles(math.rad(20), stride * 0.12, 0),
			LeftHip = CFrame.Angles(math.rad(60) + stride, 0, math.rad(-5)),
			RightHip = CFrame.Angles(math.rad(60) - stride, 0, math.rad(5)),
			LeftKnee = CFrame.Angles(math.rad(-76) - math.max(0, -stride) * 0.35, 0, 0),
			RightKnee = CFrame.Angles(math.rad(-76) - math.max(0, stride) * 0.35, 0, 0),
			LeftShoulder = CFrame.Angles(math.rad(24) - stride * 0.55, 0, math.rad(-12)),
			RightShoulder = CFrame.Angles(math.rad(24) + stride * 0.55, 0, math.rad(12)),
			LeftElbow = CFrame.Angles(math.rad(56), 0, 0),
			RightElbow = CFrame.Angles(math.rad(56), 0, 0),
		}
	elseif poseKey == "SeatedTyping" then
		local typeL = math.sin(t * 22.0) * 0.16
		local typeR = math.cos(t * 23.5) * 0.16
		return {
			Root = CFrame.new(0, -0.82, 0.14),
			Waist = CFrame.Angles(math.rad(-14), 0, 0),
			Neck = CFrame.Angles(math.rad(-12), math.sin(t * 5.5) * 0.08, 0),
			LeftHip = CFrame.Angles(math.rad(82), 0, math.rad(-4)),
			RightHip = CFrame.Angles(math.rad(82), 0, math.rad(4)),
			LeftKnee = CFrame.Angles(math.rad(-84), 0, 0),
			RightKnee = CFrame.Angles(math.rad(-84), 0, 0),
			LeftShoulder = CFrame.Angles(math.rad(52) + typeL, 0, math.rad(8)),
			RightShoulder = CFrame.Angles(math.rad(52) + typeR, 0, math.rad(-8)),
			LeftElbow = CFrame.Angles(math.rad(46) - typeL * 1.1, 0, 0),
			RightElbow = CFrame.Angles(math.rad(46) - typeR * 1.1, 0, 0),
		}
	elseif poseKey == "Stumble" then
		local flail = math.sin(t * 15.0)
		return {
			Root = CFrame.new(0, -0.22, 0) * CFrame.Angles(0, flail * 0.24, math.cos(t * 12.0) * 0.18),
			Waist = CFrame.Angles(math.rad(16) + flail * 0.20, 0, math.sin(t * 11.0) * 0.24),
			Neck = CFrame.Angles(math.rad(14), math.cos(t * 16.0) * 0.32, 0),
			LeftShoulder = CFrame.Angles(math.rad(118) + flail * 0.35, 0, math.rad(-28)),
			RightShoulder = CFrame.Angles(math.rad(118) - flail * 0.35, 0, math.rad(28)),
			LeftElbow = CFrame.Angles(math.rad(34), 0, 0),
			RightElbow = CFrame.Angles(math.rad(34), 0, 0),
			LeftHip = CFrame.Angles(flail * 0.30, 0, 0),
			RightHip = CFrame.Angles(-flail * 0.30, 0, 0),
			LeftKnee = CFrame.Angles(math.rad(-18), 0, 0),
			RightKnee = CFrame.Angles(math.rad(-18), 0, 0),
		}
	elseif poseKey == "SocialNod" then
		local nod = math.sin(t * 16.0) * 0.34
		return {
			Waist = CFrame.Angles(math.rad(-8) + nod * 0.18, 0, 0),
			Neck = CFrame.Angles(nod - 0.10, 0, 0),
			LeftShoulder = CFrame.Angles(math.rad(32), 0, math.rad(14)),
			RightShoulder = CFrame.Angles(math.rad(32), 0, math.rad(-14)),
			LeftElbow = CFrame.Angles(math.rad(66), 0, 0),
			RightElbow = CFrame.Angles(math.rad(66), 0, 0),
		}
	elseif poseKey == "vic_briefcase_spin" then
		local hop = math.abs(math.sin(t * 5.2)) * 0.28
		return {
			Root = CFrame.new(0, hop, 0) * CFrame.Angles(0, t * 4.0, 0),
			Waist = CFrame.Angles(math.rad(8), 0, math.sin(t * 5.2) * 0.10),
			Neck = CFrame.Angles(math.rad(10), 0, 0),
			LeftShoulder = CFrame.Angles(math.rad(152), 0, math.rad(-24)),
			RightShoulder = CFrame.Angles(math.rad(152), 0, math.rad(24)),
			LeftElbow = CFrame.Angles(math.rad(18), 0, 0),
			RightElbow = CFrame.Angles(math.rad(18), 0, 0),
			LeftHip = CFrame.Angles(math.rad(14), 0, math.rad(-8)),
			RightHip = CFrame.Angles(math.rad(-10), 0, math.rad(8)),
		}
	elseif poseKey == "vic_moonwalk" then
		local glide = math.sin(t * 6.5) * 0.52
		return {
			Root = CFrame.new(0, math.abs(math.cos(t * 6.5)) * 0.08, math.sin(t * 3.25) * 0.35),
			Waist = CFrame.Angles(math.rad(-10), 0, 0),
			Neck = CFrame.Angles(math.rad(-22), 0, 0),
			LeftHip = CFrame.Angles(glide, 0, 0),
			RightHip = CFrame.Angles(-glide, 0, 0),
			LeftKnee = CFrame.Angles(math.min(0, -glide * 0.85), 0, 0),
			RightKnee = CFrame.Angles(math.min(0, glide * 0.85), 0, 0),
			LeftShoulder = CFrame.Angles(-glide * 0.45, 0, math.rad(-8)),
			RightShoulder = CFrame.Angles(math.rad(68), 0, math.rad(-14)),
			RightElbow = CFrame.Angles(math.rad(82), 0, 0),
		}
	elseif poseKey == "emote_fake_typing" then
		local typeL = math.sin(t * 22.0) * 0.18
		local typeR = math.cos(t * 23.0) * 0.18
		return {
			Waist = CFrame.Angles(math.rad(-12), 0, 0),
			Neck = CFrame.Angles(math.rad(-14), math.sin(t * 6.0) * 0.12, 0),
			LeftShoulder = CFrame.Angles(math.rad(56) + typeL, 0, math.rad(8)),
			RightShoulder = CFrame.Angles(math.rad(56) + typeR, 0, math.rad(-8)),
			LeftElbow = CFrame.Angles(math.rad(48) - typeL, 0, 0),
			RightElbow = CFrame.Angles(math.rad(48) - typeR, 0, 0),
		}
	elseif poseKey == "emote_check_watch" then
		local tap = math.max(0, math.sin(t * 10.0)) * 0.22
		return {
			Waist = CFrame.Angles(math.rad(-6), math.rad(10), 0),
			Neck = CFrame.Angles(math.rad(-24), math.rad(22), 0),
			LeftShoulder = CFrame.Angles(math.rad(64), math.rad(-18), math.rad(16)),
			LeftElbow = CFrame.Angles(math.rad(88), 0, math.rad(26)),
			RightShoulder = CFrame.Angles(math.rad(-8), 0, math.rad(10)),
			RightHip = CFrame.Angles(tap, 0, 0),
			RightKnee = CFrame.Angles(-tap * 1.1, 0, 0),
		}
	elseif poseKey == "emote_coffee_sip" then
		local sip = math.clamp(0.5 + 0.5 * math.sin(t * 2.6), 0, 1)
		return {
			Waist = CFrame.Angles(math.rad(4 * sip), 0, 0),
			Neck = CFrame.Angles(math.rad(18 * sip), 0, 0),
			RightShoulder = CFrame.Angles(math.rad(52 + 28 * sip), 0, math.rad(-14)),
			RightElbow = CFrame.Angles(math.rad(72 + 28 * sip), 0, math.rad(-18)),
			LeftShoulder = CFrame.Angles(math.rad(10), 0, math.rad(-8)),
		}
	elseif poseKey == "emote_panic_sweat" then
		local shake = math.sin(t * 18.0)
		return {
			Root = CFrame.new(0, -0.14 + math.abs(shake) * 0.06, 0),
			Waist = CFrame.Angles(math.rad(-12), shake * 0.16, shake * 0.08),
			Neck = CFrame.Angles(math.rad(-8), shake * 0.28, 0),
			LeftShoulder = CFrame.Angles(math.rad(126), 0, math.rad(18)),
			RightShoulder = CFrame.Angles(math.rad(126), 0, math.rad(-18)),
			LeftElbow = CFrame.Angles(math.rad(96), 0, 0),
			RightElbow = CFrame.Angles(math.rad(96), 0, 0),
			LeftHip = CFrame.Angles(math.rad(16), 0, math.rad(-6)),
			RightHip = CFrame.Angles(math.rad(16), 0, math.rad(6)),
			LeftKnee = CFrame.Angles(math.rad(-22), 0, 0),
			RightKnee = CFrame.Angles(math.rad(-22), 0, 0),
		}
	else
		-- Fallback cheerful wave (`vic_wave` / `vic_disco_dance` if offline Studio blocks asset fetch)
		local wave = math.sin(t * 10.0) * 0.38
		return {
			RightShoulder = CFrame.Angles(math.rad(145), 0, math.rad(18) + wave),
			RightElbow = CFrame.Angles(math.rad(28) + wave * 0.5, 0, 0),
			Neck = CFrame.Angles(0, 0, wave * 0.18),
		}
	end
end

local function selectDesiredPose(
	player: Player,
	rt: PlayerAnimRuntime,
	horizSpeed: number,
	now: number
): AnimationConfig.AnimPoseKey?
	-- Cancel voluntary Lobby Emotes as soon as the player walks away
	if rt.timedAnimKey and rt.timedCancelOnMove and horizSpeed > 1.8 then
		rt.timedAnimKey = nil
		rt.timedAnimUntil = 0
	end

	-- 1. Mug / Stapler Hit or WC Puddle Slip Stun
	if now < rt.stunUntil then
		return "Stumble"
	end

	-- 2. Seated Intro (17:59:57) or Boss/HR Cubicle-Chair Lecture
	local hrp = if player.Character then player.Character:FindFirstChild("HumanoidRootPart") else nil
	local inNorthBullpen = hrp ~= nil and hrp:IsA("BasePart") and hrp.Position.Z > 64.0
	if rt.inDeskLecture or (ClientState.phase == "SeatedIntro" and inNorthBullpen) then
		return "SeatedTyping"
	end

	-- 3. Coworker "Perfect Timing!" Social Hold
	if now < rt.socialHoldUntil then
		return "SocialNod"
	end

	-- 4. Timed Podium Victory Animation or Office Emote
	if rt.timedAnimKey and now < rt.timedAnimUntil then
		return rt.timedAnimKey
	end

	-- 5. Stealth Crouch (local prediction for LocalPlayer; server-replicated for rivals)
	local crouched = if player == LocalPlayer then ClientState.isCrouched else rt.isCrouched
	if crouched then
		return if horizSpeed > 0.85 then "CrouchWalk" else "CrouchIdle"
	end

	return nil
end

function PlayerAnimationController.init()
	-- Sync match phase resets across all player runtimes
	Remotes.Reliable("MatchState").OnClientEvent:Connect(function(data: any)
		if typeof(data) ~= "table" then
			return
		end
		local nextPhase = tostring(data.phase or "")
		if nextPhase == "Intermission" or nextPhase == "Voting" then
			for _, rt in pairs(runtimeByUserId) do
				rt.isCrouched = false
				rt.inDeskLecture = false
				rt.stunUntil = 0
				rt.socialHoldUntil = 0
				rt.timedAnimKey = nil
				rt.timedAnimUntil = 0
			end
		elseif nextPhase == "SeatedIntro" or nextPhase == "Racing" or nextPhase == "SoloTrial" then
			for _, rt in pairs(runtimeByUserId) do
				rt.timedAnimKey = nil
				rt.timedAnimUntil = 0
			end
		end
	end)

	-- Sync multi-player gameplay animation states for ALL players (not just LocalPlayer!)
	Remotes.Reliable("PlayerStatusSync").OnClientEvent:Connect(
		function(userId: number, statusType: string, dur: number, extra: any)
			if typeof(userId) ~= "number" then
				return
			end
			local rt = getOrCreateRuntime(userId)
			local now = os.clock()
			local d = tonumber(dur) or 0

			if statusType == "Crouch" then
				rt.isCrouched = (extra == true)
			elseif statusType == "Detained" then
				rt.isCrouched = false
				rt.inDeskLecture = false
			elseif statusType == "DeskLecture" then
				rt.isCrouched = false
				rt.inDeskLecture = true
			elseif statusType == "DetentionReleased" then
				rt.inDeskLecture = false
			elseif statusType == "SocialHold" or statusType == "SocialMashPulse" then
				rt.socialHoldUntil = now + d
			elseif statusType == "SocialHoldEnd" then
				rt.socialHoldUntil = 0
			elseif statusType == "Stunned" or statusType == "PuddleSlip" then
				rt.stunUntil = now + d
			elseif statusType == "StunEnd" then
				rt.stunUntil = 0
			elseif statusType == "Escaped" then
				rt.isCrouched = false
				rt.inDeskLecture = false
				rt.stunUntil = 0
				rt.socialHoldUntil = 0
			end
		end
	)

	-- Sync Podium Victory Poses & Break Room Office Emotes
	Remotes.Reliable("PlayerAnimEvent").OnClientEvent:Connect(
		function(userId: number, animKey: string, durationSec: number)
			if typeof(userId) ~= "number" or typeof(animKey) ~= "string" then
				return
			end
			local spec = (AnimationConfig.Specs :: any)[animKey]
			if not spec then
				return
			end
			local rt = getOrCreateRuntime(userId)
			local dur = tonumber(durationSec) or spec.defaultDurationSec or 3.0
			rt.timedAnimKey = spec.id
			rt.timedAnimUntil = os.clock() + dur
			rt.timedCancelOnMove = string.sub(animKey, 1, 6) == "emote_"
		end
	)

	Players.PlayerRemoving:Connect(function(player: Player)
		local rt = runtimeByUserId[player.UserId]
		if rt then
			stopCustomTrack(rt)
			runtimeByUserId[player.UserId] = nil
		end
	end)

	-- Apply hybrid AnimationTrack / Procedural Motor6D transforms right after Roblox's Animator step
	RunService.PreSimulation:Connect(function(rawDt: number)
		local dt = math.min(0.05, rawDt)
		local now = os.clock()

		for _, player in ipairs(Players:GetPlayers()) do
			local character = player.Character
			local hrp = if character then character:FindFirstChild("HumanoidRootPart") else nil
			if not (character and hrp and hrp:IsA("BasePart")) then
				continue
			end

			local rt = getOrCreateRuntime(player.UserId)
			refreshCharacterRig(rt, character)

			local vel = hrp.AssemblyLinearVelocity
			local horizSpeed = math.hypot(vel.X, vel.Z)
			local poseKey = selectDesiredPose(player, rt, horizSpeed, now)

			if poseKey then
				local spec = AnimationConfig.Specs[poseKey]
				if spec and playCustomTrack(rt, character, spec) then
					-- Native rbxassetid AnimationTrack is playing; fade out procedural layer
					rt.blendAlpha = math.max(0, rt.blendAlpha - dt * 8.0)
				else
					-- Procedural Motor6D solver active
					rt.poseClock += dt
					rt.blendAlpha = math.min(1, rt.blendAlpha + dt * 10.0)
					local pose = solveProceduralPose(poseKey, rt.poseClock)
					local a = rt.blendAlpha
					for _, jName in ipairs(JOINT_NAMES) do
						local motor = (rt.joints :: any)[jName] :: Motor6D?
						if motor then
							local targetCf = ((pose :: any)[jName] :: CFrame?) or CFrame.identity
							motor.Transform = motor.Transform:Lerp(targetCf, a)
						end
					end
				end
			else
				stopCustomTrack(rt)
				if rt.blendAlpha > 0 then
					rt.blendAlpha = math.max(0, rt.blendAlpha - dt * 9.0)
					local a = rt.blendAlpha
					if a > 0.01 then
						for _, jName in ipairs(JOINT_NAMES) do
							local motor = (rt.joints :: any)[jName] :: Motor6D?
							if motor then
								motor.Transform = motor.Transform:Lerp(CFrame.identity, 1 - a)
							end
						end
					end
				end
			end
		end
	end)
end

return table.freeze(PlayerAnimationController)
