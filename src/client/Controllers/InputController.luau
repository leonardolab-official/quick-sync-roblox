--!strict
--[[
	InputController.luau
	Implements Audit Fixes A1 & A2:
	- Hides mobile TouchGui JumpButton so players never accidentally tap a dead Jump icon
	- Evaluates 4-tier InteractPriority locally at 30Hz for instant context HUD feedback
	- Decouples Interact (`E` / Gamepad `X` / Mobile Use) from Throw (`LMB` or `F` / Gamepad `RT` / Mobile Throw)
	- Binds `LeftShift` / `C` / Gamepad `B` (`EnableMouseLockOption = false`) to Crouch Toggle
	- Binds `Space` / Gamepad `A` to Social Hold "Nod Politely!" mashing
]]

local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local InteractPriority = require(Shared.Core.InteractPriority)
local Localization = require(Shared.Core.Localization)
local Remotes = require(Shared.Core.Remotes)

local AimPreviewController = require(script.Parent.AimPreviewController)
local AudioLightingController = require(script.Parent.AudioLightingController)
local ClientState = require(script.Parent.ClientState)

local LocalPlayer = Players.LocalPlayer

local InputController = {}

local function suppressMobileJumpButton()
	local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
	if not playerGui then
		return
	end
	local touchGui = playerGui:FindFirstChild("TouchGui")
	local controlFrame = if touchGui then touchGui:FindFirstChild("TouchControlFrame") else nil
	local jumpBtn = if controlFrame then controlFrame:FindFirstChild("JumpButton") else nil
	if jumpBtn and jumpBtn:IsA("GuiObject") then
		jumpBtn.Visible = false
	end
end

local function isPointerOverGuiButton(): boolean
	local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
	if not playerGui then
		return false
	end
	local mLoc = UserInputService:GetMouseLocation()
	local inset = GuiService:GetGuiInset()
	for _, pt in ipairs({ Vector2.new(mLoc.X, mLoc.Y), Vector2.new(mLoc.X - inset.X, mLoc.Y - inset.Y) }) do
		local ok, objs = pcall(function()
			return playerGui:GetGuiObjectsAtPosition(pt.X, pt.Y)
		end)
		if ok and objs then
			for _, obj in ipairs(objs) do
				if obj:IsA("GuiButton") and obj.Visible then
					return true
				end
			end
		end
	end
	return false
end

function InputController.triggerCrouchToggle()
	if ClientState.isActiveRacer and ClientState.isEscaped then
		return
	end
	if ClientState.detentionLeft > 0 or ClientState.socialHoldLeft > 0 or ClientState.stunLeft > 0 then
		return
	end
	local nextState = not ClientState.isCrouched
	ClientState.isCrouched = nextState
	AudioLightingController.playUiSfx("crouch")
	-- Always sync to server so Break Room Intern Bob practice crouch gets real 10 studs/s speed & cover detection!
	Remotes.Reliable("RequestCrouch"):FireServer(nextState)
end

function InputController.triggerInteract()
	if not ClientState.isActiveRacer or ClientState.isEscaped then
		return
	end
	if ClientState.detentionLeft > 0 or ClientState.socialHoldLeft > 0 or ClientState.stunLeft > 0 then
		return
	end
	local prompt = ClientState.currentPrompt
	if not prompt then
		return
	end
	Remotes.Reliable("RequestInteract"):FireServer(prompt.kind, prompt.targetId)
end

function InputController.triggerDropItem()
	if not ClientState.isActiveRacer or ClientState.isEscaped or not ClientState.heldItemId then
		return
	end
	if ClientState.detentionLeft > 0 or ClientState.socialHoldLeft > 0 or ClientState.stunLeft > 0 then
		return
	end
	AudioLightingController.playUiSfx("uiClick")
	local loc = Localization.getTable(ClientState.locale)
	ClientState.pushToast(loc.ui.itemDropped, 2.0)
	Remotes.Reliable("RequestInteract"):FireServer("drop", "held")
end

function InputController.triggerThrow()
	if not ClientState.isActiveRacer or ClientState.isEscaped or not ClientState.heldItemId then
		return
	end
	if ClientState.detentionLeft > 0 or ClientState.socialHoldLeft > 0 or ClientState.stunLeft > 0 then
		return
	end
	local dirX, dirZ = AimPreviewController.getCurrentAimDir()
	Remotes.Reliable("RequestThrow"):FireServer(dirX, dirZ)
end

function InputController.triggerSocialMash()
	if ClientState.socialHoldLeft <= 0 then
		return
	end
	Remotes.Reliable("SocialMashReq"):FireServer()
end

function InputController.init()
	UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
		-- Allow LeftShift even if Roblox tries to process it, and Space during Social Hold
		local kc = input.KeyCode
		local uit = input.UserInputType

		if ClientState.socialHoldLeft > 0 and (kc == Enum.KeyCode.Space or kc == Enum.KeyCode.ButtonA) then
			InputController.triggerSocialMash()
			return
		end

		if kc == Enum.KeyCode.LeftShift or kc == Enum.KeyCode.RightShift or kc == Enum.KeyCode.C or kc == Enum.KeyCode.ButtonB or kc == Enum.KeyCode.ButtonL2 then
			if not UserInputService:GetFocusedTextBox() and not ClientState.shopWindowOpen and not ClientState.howToOpen then
				InputController.triggerCrouchToggle()
			end
			return
		end

		if gameProcessed then
			return
		end

		if kc == Enum.KeyCode.E or kc == Enum.KeyCode.ButtonX then
			InputController.triggerInteract()
		elseif
			(kc == Enum.KeyCode.Q or uit == Enum.UserInputType.MouseButton2)
			and not ClientState.shopWindowOpen
			and not ClientState.howToOpen
			and ClientState.phase ~= "Podium"
			and ClientState.heldItemId ~= nil
		then
			InputController.triggerDropItem()
		elseif kc == Enum.KeyCode.F or kc == Enum.KeyCode.ButtonR2 or uit == Enum.UserInputType.MouseButton1 then
			if
				ClientState.heldItemId ~= nil
				and not GuiService.MenuIsOpen
				and not ClientState.shopWindowOpen
				and not ClientState.howToOpen
				and (uit ~= Enum.UserInputType.MouseButton1 or not isPointerOverGuiButton())
			then
				InputController.triggerThrow()
			end
		end
	end)

	-- 30Hz Local Context Prompt Evaluator & Mobile Jump Button Suppression
	local evalAccum = 0.0
	RunService.Heartbeat:Connect(function(dt: number)
		evalAccum += dt
		if evalAccum < 0.033 then
			return
		end
		evalAccum = 0.0

		if UserInputService.TouchEnabled then
			suppressMobileJumpButton()
		end

		if
			not ClientState.isActiveRacer
			or ClientState.isEscaped
			or (ClientState.phase ~= "Racing" and ClientState.phase ~= "SoloTrial")
			or ClientState.detentionLeft > 0
			or ClientState.socialHoldLeft > 0
			or ClientState.stunLeft > 0
		then
			ClientState.currentPrompt = nil
			return
		end

		local char = LocalPlayer.Character
		local hrp = if char then char:FindFirstChild("HumanoidRootPart") else nil
		if not (hrp and hrp:IsA("BasePart")) then
			ClientState.currentPrompt = nil
			return
		end

		ClientState.currentPrompt = InteractPriority.findBestPrompt({
			playerX = hrp.Position.X,
			playerZ = hrp.Position.Z,
			assignedStation = ClientState.assignedStation,
			objectiveDone = ClientState.objectiveDone,
			heldItemId = ClientState.heldItemId,
			propCooldowns = ClientState.propCooldowns,
			availablePickups = ClientState.availablePickups,
			blindsLeft = ClientState.blindsLeft,
			blindsLockedLeft = ClientState.blindsLockedLeft,
			permanentBlackout = ClientState.permanentBlackout,
		})
	end)
end

return table.freeze(InputController)
