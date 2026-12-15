--!strict
--[[
	AvatarDressService.luau
	Implements Locked Pillar #2 & Audit Fixes A1 + B2:
	- Disables Roblox Jumping (JumpPower = 0, HumanoidStateType.Jumping = false)
	- Assigns QS_Players CollisionGroup (no doorway body-blocking)
	- On active race start: normalizes R15 scale to 1.0, forces standard Blocky R15 limb meshes (0)
	  while keeping the player's Head, Face, Hair, Hats, and Skin Colors, hides oversized (>4.5 stud)
	  back/wing accessories so vision cones & cover heights stay 100% fair, and equips the
	  Color-Coded Employee Lanyard + Photo ID Badge & Clip-On Tie!
	- Restores hidden accessories when returning to the Break Room Lobby / Podium.
]]

local PhysicsService = game:GetService("PhysicsService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared.Config.GameConfig)

local MAX_RACE_ACCESSORY_DIAG = 4.5
local ALLOWED_ACCESSORY_TYPES = {
	[Enum.AccessoryType.Hat] = true,
	[Enum.AccessoryType.Hair] = true,
	[Enum.AccessoryType.Face] = true,
	[Enum.AccessoryType.Eyebrow] = true,
	[Enum.AccessoryType.Eyelash] = true,
	[Enum.AccessoryType.Neck] = true,
}

local AvatarDressService = {}
local hiddenAccessoryHandles: { [Player]: { BasePart } } = {}

function AvatarDressService.setupCollisionGroups()
	local groups = GameConfig.CollisionGroups
	for _, gName in pairs(groups) do
		pcall(function()
			PhysicsService:RegisterCollisionGroup(gName)
		end)
	end

	-- Players pass cleanly through each other, NPCs, and office chair cover volumes
	PhysicsService:CollisionGroupSetCollidable(groups.Players, groups.Players, false)
	PhysicsService:CollisionGroupSetCollidable(groups.Players, groups.Npcs, false)
	PhysicsService:CollisionGroupSetCollidable(groups.Players, groups.ChairCover, false)
	PhysicsService:CollisionGroupSetCollidable(groups.Players, groups.CartBlocker, true)
	PhysicsService:CollisionGroupSetCollidable(groups.Npcs, groups.ChairCover, false)
end

local function applyPlayerCollisionAndNoJump(character: Model)
	for _, desc in ipairs(character:GetDescendants()) do
		if desc:IsA("BasePart") then
			desc.CollisionGroup = GameConfig.CollisionGroups.Players
		end
	end
	character.DescendantAdded:Connect(function(desc)
		if desc:IsA("BasePart") then
			desc.CollisionGroup = GameConfig.CollisionGroups.Players
		end
	end)

	local hum = character:FindFirstChildOfClass("Humanoid")
	if hum then
		hum.UseJumpPower = true
		hum.JumpPower = 0
		hum.AutoJumpEnabled = false
		hum:SetStateEnabled(Enum.HumanoidStateType.Jumping, false)
		hum:SetStateEnabled(Enum.HumanoidStateType.Climbing, false)
	end
end

local function attachOfficeLanyardAndTie(character: Model, badgeColor: Color3, tieColor: Color3)
	local existing = character:FindFirstChild("QS_DressCodeOverlay")
	if existing then
		existing:Destroy()
	end

	local upperTorso = (character:FindFirstChild("UpperTorso") or character:FindFirstChild("Torso")) :: BasePart?
	if not upperTorso then
		return
	end

	local folder = Instance.new("Folder")
	folder.Name = "QS_DressCodeOverlay"
	folder.Parent = character

	local function weldOverlayPart(name: string, size: Vector3, color: Color3, offset: CFrame): Part
		local p = Instance.new("Part")
		p.Name = name
		p.Size = size
		p.Color = color
		p.Material = Enum.Material.SmoothPlastic
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.Massless = true
		p.CollisionGroup = GameConfig.CollisionGroups.Players
		p.CFrame = upperTorso.CFrame * offset
		p.Parent = folder

		local weld = Instance.new("WeldConstraint")
		weld.Part0 = upperTorso
		weld.Part1 = p
		weld.Parent = p
		return p
	end

	-- Lanyard Straps (left & right V-straps on chest, local -Z is front of torso)
	weldOverlayPart("LanyardStrapL", Vector3.new(0.11, 0.95, 0.06), badgeColor, CFrame.new(-0.24, 0.24, -0.53) * CFrame.Angles(0, 0, math.rad(-14)))
	weldOverlayPart("LanyardStrapR", Vector3.new(0.11, 0.95, 0.06), badgeColor, CFrame.new(0.24, 0.24, -0.53) * CFrame.Angles(0, 0, math.rad(14)))

	-- Clip-On Office Tie
	weldOverlayPart("ClipOnTie", Vector3.new(0.22, 0.92, 0.05), tieColor, CFrame.new(0, 0.14, -0.54))

	-- Employee ID Badge Card
	local badge = weldOverlayPart("EmployeeBadge", Vector3.new(0.42, 0.54, 0.06), Color3.fromHex("#F7F5EE"), CFrame.new(0.32, -0.22, -0.55))
	weldOverlayPart("BadgeHeader", Vector3.new(0.42, 0.14, 0.07), badgeColor, CFrame.new(0.32, -0.02, -0.55))
	badge:SetAttribute("RacerColor", badgeColor)
end

function AvatarDressService.init()
	AvatarDressService.setupCollisionGroups()

	local function onPlayer(player: Player)
		player.CharacterAdded:Connect(function(character)
			task.defer(function()
				applyPlayerCollisionAndNoJump(character)
			end)
		end)
		if player.Character then
			applyPlayerCollisionAndNoJump(player.Character)
		end
	end

	Players.PlayerAdded:Connect(onPlayer)
	Players.PlayerRemoving:Connect(function(player)
		hiddenAccessoryHandles[player] = nil
	end)
	for _, p in ipairs(Players:GetPlayers()) do
		onPlayer(p)
	end
end

--[[
	Normalizes proportions & limb meshes for fair 3.4-stud desk stealth, filters oversized wings/back items,
	and equips the color-coded Office Lanyard + Tie for the active shift.
]]
function AvatarDressService.applyRaceDressCode(
	player: Player,
	seatSlot: number,
	tieHex: string?,
	onRigRebuilt: (() -> ())?
)
	local character = player.Character
	if not character then
		return
	end
	local hum = character:FindFirstChildOfClass("Humanoid")
	if not hum then
		return
	end

	local racerColor = GameConfig.RacerColors[((seatSlot - 1) % #GameConfig.RacerColors) + 1]
	local tieColor = Color3.fromHex(tieHex or "#1A3A6B")

	local function dressCurrentRig(targetChar: Model)
		applyPlayerCollisionAndNoJump(targetChar)

		-- Hide oversized back/wing/aura accessories during the race (Audit Fix B2)
		local hidden: { BasePart } = {}
		for _, child in ipairs(targetChar:GetChildren()) do
			if child:IsA("Accessory") then
				local handle = child:FindFirstChild("Handle")
				if handle and handle:IsA("BasePart") then
					local tooBig = handle.Size.Magnitude > MAX_RACE_ACCESSORY_DIAG
					local disallowedType = not ALLOWED_ACCESSORY_TYPES[child.AccessoryType]
					if (tooBig or disallowedType) and handle.Transparency < 1 then
						handle:SetAttribute("QS_OrigTransparency", handle.Transparency)
						handle.Transparency = 1
						table.insert(hidden, handle)
					end
				end
			end
		end
		hiddenAccessoryHandles[player] = hidden

		-- Attach Color-Coded Employee Lanyard + Tie
		attachOfficeLanyardAndTie(targetChar, racerColor, tieColor)
	end

	-- Apply immediately with zero yield so Heartbeat & SeatedIntro anchoring never stall
	dressCurrentRig(character)

	-- Normalize non-standard R15 scales/meshes asynchronously for real accounts (UserId > 0)
	if player.UserId > 0 then
		task.spawn(function()
			if player.Character ~= character or not character.Parent or not hum.Parent then
				return
			end
			local okDesc, desc = pcall(function()
				return hum:GetAppliedDescription()
			end)
			if not okDesc or not desc then
				return
			end
			local needsReset = desc.BodyTypeScale ~= 0
				or desc.ProportionScale ~= 0
				or math.abs(desc.HeightScale - 1.0) > 0.01
				or math.abs(desc.WidthScale - 1.0) > 0.01
				or math.abs(desc.DepthScale - 1.0) > 0.01
				or math.abs(desc.HeadScale - 1.0) > 0.01
				or desc.Torso ~= 0
				or desc.LeftArm ~= 0
				or desc.RightArm ~= 0
				or desc.LeftLeg ~= 0
				or desc.RightLeg ~= 0

			if not needsReset then
				return
			end

			pcall(function()
				desc.BodyTypeScale = 0
				desc.ProportionScale = 0
				desc.HeightScale = 1.0
				desc.WidthScale = 1.0
				desc.DepthScale = 1.0
				desc.HeadScale = 1.0
				desc.Torso = 0
				desc.LeftArm = 0
				desc.RightArm = 0
				desc.LeftLeg = 0
				desc.RightLeg = 0
				hum:ApplyDescriptionReset(desc)
			end)

			if player.Character == character and character.Parent then
				dressCurrentRig(character)
				if onRigRebuilt then
					onRigRebuilt()
				end
			end
		end)
	end
end

function AvatarDressService.restoreLobbyAppearance(player: Player)
	local list = hiddenAccessoryHandles[player]
	if list then
		for _, handle in ipairs(list) do
			if handle and handle.Parent then
				local orig = handle:GetAttribute("QS_OrigTransparency")
				handle.Transparency = if typeof(orig) == "number" then orig else 0
			end
		end
	end
	hiddenAccessoryHandles[player] = nil

	local character = player.Character
	if character then
		local hum = character:FindFirstChildOfClass("Humanoid")
		if hum then
			hum.WalkSpeed = GameConfig.WalkSpeed
			hum.HipHeight = 2.0
		end
		local hrp = character:FindFirstChild("HumanoidRootPart")
		if hrp and hrp:IsA("BasePart") then
			hrp.Anchored = false
		end
	end
end

return table.freeze(AvatarDressService)
