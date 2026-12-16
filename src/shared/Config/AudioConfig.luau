--!strict
--[[
	AudioConfig.luau
	Curated Roblox SoundService Spatial Audio & Dynamic Mix Registry for Quick Sync?.
	- Replaces all WebAudio oscillator tones from quick-sync.html with native Roblox
	  SoundService spatial emitters, SoundGroup buses, EqualizerSoundEffect sculpting,
	  and multi-pulse prop cadences (ringing phones, chugging copier, humming microwave + DING,
	  overflowing WC water loop, Thu/Fri radio dispatch, Doppler projectile whoosh, & footsteps).
	- Zero-Error Guarantee: Every cue ships with a guaranteed built-in `builtinId` (`rbxasset://sounds/...`)
	  sculpted via Pitch + 3-band EQ, AND an optional `rbxassetid` slot (`"rbxassetid://..."`) so
	  you can drop in Creator Store or Group-uploaded studio recordings without touching code!
]]

export type AudioBus = "SFX" | "Foley" | "Ambience" | "UI" | "Music"

export type EqProfile = {
	lowGain: number, -- -80 .. +10 dB
	midGain: number,
	highGain: number,
}

export type CuePulse = {
	delay: number,
	pitchMul: number,
	volMul: number,
}

export type AudioCueSpec = {
	id: string,
	rbxassetid: string, -- Paste licensed Creator Store / Group rbxassetid:// here to override builtinId
	builtinId: string, -- Built-in Roblox client sound guaranteed to exist in every Studio & Player install
	bus: AudioBus,
	volume: number,
	pitch: number,
	pitchJitter: number,
	looped: boolean,
	rollOffMin: number,
	rollOffMax: number,
	eq: EqProfile?,
	pulses: { CuePulse }?,
}

local CUES: { [string]: AudioCueSpec } = {
	-- =========================================================================
	-- 1. 2D UI, CLOCK, OBJECTIVE & MATCH FLOW STINGERS (QS_UI Bus)
	-- =========================================================================
	start = {
		id = "start",
		rbxassetid = "",
		builtinId = "rbxasset://sounds/electronicpingshort.wav",
		bus = "UI",
		volume = 0.46,
		pitch = 1.05,
		pitchJitter = 0.0,
		looped = false,
		rollOffMin = 10,
		rollOffMax = 60,
		pulses = {
			{ delay = 0.00, pitchMul = 1.00, volMul = 0.90 },
			{ delay = 0.08, pitchMul = 1.33, volMul = 1.00 },
		},
	},
	objective = {
		id = "objective",
		rbxassetid = "",
		builtinId = "rbxasset://sounds/electronicpingshort.wav",
		bus = "UI",
		volume = 0.52,
		pitch = 1.18,
		pitchJitter = 0.0,
		looped = false,
		rollOffMin = 10,
		rollOffMax = 60,
		pulses = {
			{ delay = 0.00, pitchMul = 1.00, volMul = 0.85 },
			{ delay = 0.08, pitchMul = 1.25, volMul = 0.95 },
			{ delay = 0.16, pitchMul = 1.50, volMul = 1.05 },
		},
	},
	win = {
		id = "win",
		rbxassetid = "",
		builtinId = "rbxasset://sounds/victory.wav",
		bus = "UI",
		volume = 0.62,
		pitch = 1.02,
		pitchJitter = 0.0,
		looped = false,
		rollOffMin = 10,
		rollOffMax = 80,
	},
	caught = {
		id = "caught",
		rbxassetid = "",
		builtinId = "rbxasset://sounds/uuhhh.mp3",
		bus = "UI",
		volume = 0.56,
		pitch = 0.96,
		pitchJitter = 0.04,
		looped = false,
		rollOffMin = 10,
		rollOffMax = 70,
		eq = { lowGain = 3, midGain = 0, highGain = -4 },
	},
	uiClick = {
		id = "uiClick",
		rbxassetid = "",
		builtinId = "rbxasset://sounds/clickfast.wav",
		bus = "UI",
		volume = 0.38,
		pitch = 1.12,
		pitchJitter = 0.04,
		looped = false,
		rollOffMin = 10,
		rollOffMax = 40,
	},
	uiError = {
		id = "uiError",
		rbxassetid = "",
		builtinId = "rbxasset://sounds/button.wav",
		bus = "UI",
		volume = 0.44,
		pitch = 0.68,
		pitchJitter = 0.0,
		looped = false,
		rollOffMin = 10,
		rollOffMax = 40,
	},
	countdownTick = {
		id = "countdownTick",
		rbxassetid = "",
		builtinId = "rbxasset://sounds/clickfast.wav",
		bus = "UI",
		volume = 0.42,
		pitch = 1.45,
		pitchJitter = 0.02,
		looped = false,
		rollOffMin = 10,
		rollOffMax = 40,
	},
	powerRestored = {
		id = "powerRestored",
		rbxassetid = "",
		builtinId = "rbxasset://sounds/switch3.wav",
		bus = "UI",
		volume = 0.52,
		pitch = 1.28,
		pitchJitter = 0.0,
		looped = false,
		rollOffMin = 14,
		rollOffMax = 95,
		pulses = {
			{ delay = 0.00, pitchMul = 1.00, volMul = 0.95 },
			{ delay = 0.09, pitchMul = 1.32, volMul = 0.85 },
		},
	},

	-- =========================================================================
	-- 2. 3D SPATIAL CHARACTER FOLEY & PROJECTILE DOPPLER (QS_Foley Bus)
	-- =========================================================================
	crouch = {
		id = "crouch",
		rbxassetid = "",
		builtinId = "rbxasset://sounds/action_get_up.mp3",
		bus = "Foley",
		volume = 0.34,
		pitch = 1.18,
		pitchJitter = 0.06,
		looped = false,
		rollOffMin = 6,
		rollOffMax = 30,
		eq = { lowGain = -2, midGain = 1, highGain = -3 },
	},
	pickup = {
		id = "pickup",
		rbxassetid = "",
		builtinId = "rbxasset://sounds/clickfast.wav",
		bus = "Foley",
		volume = 0.45,
		pitch = 1.25,
		pitchJitter = 0.05,
		looped = false,
		rollOffMin = 6,
		rollOffMax = 32,
		pulses = {
			{ delay = 0.00, pitchMul = 0.95, volMul = 0.85 },
			{ delay = 0.05, pitchMul = 1.35, volMul = 1.00 },
		},
	},
	footstepWalk = {
		id = "footstepWalk",
		rbxassetid = "",
		builtinId = "rbxasset://sounds/action_footsteps_plastic.mp3",
		bus = "Foley",
		volume = 0.22,
		pitch = 1.02,
		pitchJitter = 0.08,
		looped = false,
		rollOffMin = 5,
		rollOffMax = 34,
		eq = { lowGain = 2, midGain = 0, highGain = -5 },
	},
	footstepSneak = {
		id = "footstepSneak",
		rbxassetid = "",
		builtinId = "rbxasset://sounds/action_footsteps_plastic.mp3",
		bus = "Foley",
		volume = 0.11,
		pitch = 0.78,
		pitchJitter = 0.06,
		looped = false,
		rollOffMin = 4,
		rollOffMax = 18,
		eq = { lowGain = 0, midGain = -3, highGain = -10 },
	},
	deskTyping = {
		id = "deskTyping",
		rbxassetid = "",
		builtinId = "rbxasset://sounds/clickfast.wav",
		bus = "Foley",
		volume = 0.20,
		pitch = 1.55,
		pitchJitter = 0.16,
		looped = false,
		rollOffMin = 5,
		rollOffMax = 26,
	},
	throwWhoosh = {
		id = "throwWhoosh",
		rbxassetid = "",
		builtinId = "rbxasset://sounds/action_falling.mp3",
		bus = "Foley",
		volume = 0.36,
		pitch = 1.48,
		pitchJitter = 0.08,
		looped = true,
		rollOffMin = 6,
		rollOffMax = 48,
		eq = { lowGain = -6, midGain = 2, highGain = 1 },
	},

	-- =========================================================================
	-- 3. 3D SPATIAL SABOTAGE PROPS, LURES & THROW IMPACTS (QS_MasterSFX Bus)
	--    RollOffMaxDistance calibrated to PropsConfig.hearRadius * 1.9!
	-- =========================================================================
	shatter = {
		id = "shatter",
		rbxassetid = "",
		builtinId = "rbxasset://sounds/glassbreak.wav",
		bus = "SFX",
		volume = 0.74,
		pitch = 1.06,
		pitchJitter = 0.06,
		looped = false,
		rollOffMin = 12,
		rollOffMax = 84,
		eq = { lowGain = 1, midGain = 2, highGain = 3 },
	},
	clatter = {
		id = "clatter",
		rbxassetid = "",
		builtinId = "rbxasset://sounds/collide.wav",
		bus = "SFX",
		volume = 0.60,
		pitch = 1.32,
		pitchJitter = 0.08,
		looped = false,
		rollOffMin = 10,
		rollOffMax = 72,
		pulses = {
			{ delay = 0.00, pitchMul = 1.00, volMul = 1.00 },
			{ delay = 0.07, pitchMul = 0.86, volMul = 0.62 },
			{ delay = 0.14, pitchMul = 1.12, volMul = 0.38 },
		},
	},
	puddleSlip = {
		id = "puddleSlip",
		rbxassetid = "",
		builtinId = "rbxasset://sounds/impact_water.mp3",
		bus = "SFX",
		volume = 0.64,
		pitch = 1.15,
		pitchJitter = 0.07,
		looped = false,
		rollOffMin = 10,
		rollOffMax = 68,
	},
	blinds = {
		id = "blinds",
		rbxassetid = "",
		builtinId = "rbxasset://sounds/switch3.wav",
		bus = "SFX",
		volume = 0.56,
		pitch = 1.08,
		pitchJitter = 0.04,
		looped = false,
		rollOffMin = 10,
		rollOffMax = 58,
		pulses = {
			{ delay = 0.00, pitchMul = 1.05, volMul = 1.00 },
			{ delay = 0.06, pitchMul = 0.82, volMul = 0.85 },
		},
	},
	copier = {
		id = "copier",
		rbxassetid = "",
		builtinId = "rbxasset://sounds/button.wav",
		bus = "SFX",
		volume = 0.52,
		pitch = 0.78,
		pitchJitter = 0.03,
		looped = false,
		rollOffMin = 10,
		rollOffMax = 68,
		eq = { lowGain = 3, midGain = 2, highGain = -3 },
		pulses = {
			{ delay = 0.00, pitchMul = 0.92, volMul = 1.00 },
			{ delay = 0.14, pitchMul = 1.15, volMul = 0.85 },
			{ delay = 0.32, pitchMul = 0.95, volMul = 0.90 },
		},
	},
	microwave = {
		id = "microwave",
		rbxassetid = "",
		builtinId = "rbxasset://sounds/electronicpingshort.wav",
		bus = "SFX",
		volume = 0.62,
		pitch = 1.72,
		pitchJitter = 0.02,
		looped = false,
		rollOffMin = 10,
		rollOffMax = 68,
		eq = { lowGain = -6, midGain = 1, highGain = 4 },
		pulses = {
			{ delay = 0.00, pitchMul = 1.00, volMul = 1.00 },
			{ delay = 0.34, pitchMul = 1.00, volMul = 0.85 },
		},
	},
	microwaveHumStep = {
		id = "microwaveHumStep",
		rbxassetid = "",
		builtinId = "rbxasset://sounds/bass.wav",
		bus = "SFX",
		volume = 0.34,
		pitch = 1.65,
		pitchJitter = 0.01,
		looped = false,
		rollOffMin = 8,
		rollOffMax = 46,
		eq = { lowGain = 4, midGain = 0, highGain = -12 },
	},
	phone = {
		id = "phone",
		rbxassetid = "",
		builtinId = "rbxasset://sounds/electronicpingshort.wav",
		bus = "SFX",
		volume = 0.50,
		pitch = 1.38,
		pitchJitter = 0.02,
		looped = false,
		rollOffMin = 9,
		rollOffMax = 64,
		eq = { lowGain = -8, midGain = 4, highGain = 2 },
		pulses = {
			{ delay = 0.00, pitchMul = 1.00, volMul = 1.00 },
			{ delay = 0.08, pitchMul = 1.18, volMul = 0.95 },
			{ delay = 0.16, pitchMul = 1.00, volMul = 1.00 },
			{ delay = 0.24, pitchMul = 1.18, volMul = 0.95 },
		},
	},
	water = {
		id = "water",
		rbxassetid = "",
		builtinId = "rbxasset://sounds/action_swim.mp3",
		bus = "SFX",
		volume = 0.60,
		pitch = 1.08,
		pitchJitter = 0.06,
		looped = false,
		rollOffMin = 10,
		rollOffMax = 72,
		eq = { lowGain = 2, midGain = 2, highGain = 0 },
	},
	powerOff = {
		id = "powerOff",
		rbxassetid = "",
		builtinId = "rbxasset://sounds/switch3.wav",
		bus = "SFX",
		volume = 0.72,
		pitch = 0.64,
		pitchJitter = 0.02,
		looped = false,
		rollOffMin = 14,
		rollOffMax = 88,
		eq = { lowGain = 6, midGain = 1, highGain = -4 },
		pulses = {
			{ delay = 0.00, pitchMul = 1.00, volMul = 1.00 },
			{ delay = 0.08, pitchMul = 0.68, volMul = 0.95 },
		},
	},
	blackout = {
		id = "blackout",
		rbxassetid = "",
		builtinId = "rbxasset://sounds/switch3.wav",
		bus = "SFX",
		volume = 0.78,
		pitch = 0.54,
		pitchJitter = 0.0,
		looped = false,
		rollOffMin = 18,
		rollOffMax = 110,
		eq = { lowGain = 8, midGain = 0, highGain = -6 },
		pulses = {
			{ delay = 0.00, pitchMul = 1.05, volMul = 1.00 },
			{ delay = 0.11, pitchMul = 0.62, volMul = 1.00 },
		},
	},
	npcAlertSpot = {
		id = "npcAlertSpot",
		rbxassetid = "",
		builtinId = "rbxasset://sounds/electronicpingshort.wav",
		bus = "SFX",
		volume = 0.54,
		pitch = 1.44,
		pitchJitter = 0.03,
		looped = false,
		rollOffMin = 10,
		rollOffMax = 62,
		pulses = {
			{ delay = 0.00, pitchMul = 0.92, volMul = 0.90 },
			{ delay = 0.06, pitchMul = 1.24, volMul = 1.05 },
		},
	},
	npcSuspicious = {
		id = "npcSuspicious",
		rbxassetid = "",
		builtinId = "rbxasset://sounds/electronicpingshort.wav",
		bus = "SFX",
		volume = 0.36,
		pitch = 0.94,
		pitchJitter = 0.03,
		looped = false,
		rollOffMin = 8,
		rollOffMax = 48,
		eq = { lowGain = 0, midGain = 1, highGain = -5 },
	},
	radioDispatch = {
		id = "radioDispatch",
		rbxassetid = "",
		builtinId = "rbxasset://sounds/button.wav",
		bus = "SFX",
		volume = 0.46,
		pitch = 1.55,
		pitchJitter = 0.04,
		looped = false,
		rollOffMin = 10,
		rollOffMax = 66,
		eq = { lowGain = -12, midGain = 6, highGain = 2 }, -- Classic walkie-talkie band-pass!
		pulses = {
			{ delay = 0.00, pitchMul = 1.00, volMul = 0.85 },
			{ delay = 0.09, pitchMul = 1.22, volMul = 1.00 },
		},
	},

	-- =========================================================================
	-- 4. AMBIENCE & STEALTH PURSUIT HEARTBEAT (QS_Ambience Bus)
	-- =========================================================================
	tensionHeartbeat = {
		id = "tensionHeartbeat",
		rbxassetid = "",
		builtinId = "rbxasset://sounds/bass.wav",
		bus = "Ambience",
		volume = 0.42,
		pitch = 0.72,
		pitchJitter = 0.0,
		looped = false,
		rollOffMin = 10,
		rollOffMax = 40,
		eq = { lowGain = 8, midGain = -4, highGain = -18 },
		pulses = {
			{ delay = 0.00, pitchMul = 1.00, volMul = 1.00 },
			{ delay = 0.19, pitchMul = 0.86, volMul = 0.72 },
		},
	},
	officeRoomTone = {
		id = "officeRoomTone",
		rbxassetid = "", -- Optional looping 90s HVAC / fluorescent room-tone rbxassetid://
		builtinId = "rbxasset://sounds/bass.wav",
		bus = "Ambience",
		volume = 0.08,
		pitch = 0.44,
		pitchJitter = 0.0,
		looped = true,
		rollOffMin = 20,
		rollOffMax = 160,
		eq = { lowGain = 4, midGain = -10, highGain = -32 },
	},
	sneakGrooveNote = {
		id = "sneakGrooveNote",
		rbxassetid = "",
		builtinId = "rbxasset://sounds/bass.wav",
		bus = "Music",
		volume = 0.17,
		pitch = 1.00,
		pitchJitter = 0.0,
		looped = false,
		rollOffMin = 10,
		rollOffMax = 60,
		eq = { lowGain = 5, midGain = 1, highGain = -16 },
	},
}

-- Optional full-track Creator Store / Group music overrides (plays automatically when non-empty; otherwise uses procedural bassline groove!)
local MUSIC_TRACKS = {
	lobbyElevatorJazz = "", -- e.g. "rbxassetid://..."
	raceSneakGroove = "", -- e.g. "rbxassetid://..."
	lastElevatorPanic = "", -- e.g. "rbxassetid://..."
}

local AudioConfig = {
	DistanceFactor = 3.33, -- 1 meter ≈ 3.33 studs (matches 132x88 office scale)
	DopplerScale = 1.0,
	DefaultReverb = Enum.ReverbType.CarpettedHallway,
	BlackoutReverb = Enum.ReverbType.Hallway,
	SpatialEmitterPoolSize = 24,
	Cues = CUES,
	MusicTracks = MUSIC_TRACKS,
}

function AudioConfig.resolveAssetId(spec: AudioCueSpec): string
	if spec.rbxassetid ~= "" then
		return spec.rbxassetid
	end
	return spec.builtinId
end

return table.freeze(AudioConfig)
