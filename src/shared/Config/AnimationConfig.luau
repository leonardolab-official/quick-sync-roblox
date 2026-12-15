--!strict
--[[
	AnimationConfig.luau
	Central registry of R15 player animation states, victory poses, and lobby office emotes.
	- Leave `rbxassetid` empty ("") to use the built-in zero-error procedural R15 Motor6D
	  pose solver in PlayerAnimationController.luau (works out-of-the-box in any Studio place!).
	- Paste your Group/Creator-owned `rbxassetid://123456789` IDs here whenever ready to override
	  any state with custom keyframe animations!
]]

export type AnimPoseKey =
	"CrouchIdle"
	| "CrouchWalk"
	| "SeatedTyping"
	| "Stumble"
	| "SocialNod"
	| "vic_wave"
	| "vic_briefcase_spin"
	| "vic_moonwalk"
	| "vic_disco_dance"
	| "emote_fake_typing"
	| "emote_check_watch"
	| "emote_coffee_sip"
	| "emote_panic_sweat"

export type AnimSpec = {
	id: AnimPoseKey,
	rbxassetid: string, -- Optional Group/Creator-owned rbxassetid:// override
	looped: boolean,
	priority: Enum.AnimationPriority,
	defaultDurationSec: number,
}

local SPECS: { [AnimPoseKey]: AnimSpec } = {
	CrouchIdle = {
		id = "CrouchIdle",
		rbxassetid = "",
		looped = true,
		priority = Enum.AnimationPriority.Movement,
		defaultDurationSec = 0,
	},
	CrouchWalk = {
		id = "CrouchWalk",
		rbxassetid = "",
		looped = true,
		priority = Enum.AnimationPriority.Movement,
		defaultDurationSec = 0,
	},
	SeatedTyping = {
		id = "SeatedTyping",
		rbxassetid = "",
		looped = true,
		priority = Enum.AnimationPriority.Action,
		defaultDurationSec = 3.5,
	},
	Stumble = {
		id = "Stumble",
		rbxassetid = "",
		looped = true,
		priority = Enum.AnimationPriority.Action2,
		defaultDurationSec = 1.4,
	},
	SocialNod = {
		id = "SocialNod",
		rbxassetid = "",
		looped = true,
		priority = Enum.AnimationPriority.Action,
		defaultDurationSec = 2.5,
	},

	-- Podium & Exit Victory Animations
	vic_wave = {
		id = "vic_wave",
		rbxassetid = "http://www.roblox.com/asset/?id=507770239", -- Official Roblox R15 Wave
		looped = true,
		priority = Enum.AnimationPriority.Action,
		defaultDurationSec = 8.0,
	},
	vic_briefcase_spin = {
		id = "vic_briefcase_spin",
		rbxassetid = "",
		looped = true,
		priority = Enum.AnimationPriority.Action,
		defaultDurationSec = 8.0,
	},
	vic_moonwalk = {
		id = "vic_moonwalk",
		rbxassetid = "",
		looped = true,
		priority = Enum.AnimationPriority.Action,
		defaultDurationSec = 8.0,
	},
	vic_disco_dance = {
		id = "vic_disco_dance",
		rbxassetid = "http://www.roblox.com/asset/?id=507771019", -- Official Roblox R15 Dance
		looped = true,
		priority = Enum.AnimationPriority.Action,
		defaultDurationSec = 8.0,
	},

	-- Lobby / Podium Office Emote Wheel
	emote_fake_typing = {
		id = "emote_fake_typing",
		rbxassetid = "",
		looped = true,
		priority = Enum.AnimationPriority.Action,
		defaultDurationSec = 3.5,
	},
	emote_check_watch = {
		id = "emote_check_watch",
		rbxassetid = "",
		looped = false,
		priority = Enum.AnimationPriority.Action,
		defaultDurationSec = 2.6,
	},
	emote_coffee_sip = {
		id = "emote_coffee_sip",
		rbxassetid = "",
		looped = false,
		priority = Enum.AnimationPriority.Action,
		defaultDurationSec = 2.8,
	},
	emote_panic_sweat = {
		id = "emote_panic_sweat",
		rbxassetid = "",
		looped = true,
		priority = Enum.AnimationPriority.Action,
		defaultDurationSec = 3.0,
	},
}

local AnimationConfig = {
	Specs = SPECS,
}

return table.freeze(AnimationConfig)
