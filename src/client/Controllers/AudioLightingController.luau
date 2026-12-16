--!strict
--[[
	AudioLightingController.luau
	Curated Roblox SoundService Spatial Audio, Dynamic SoundGroup Mixer & ShadowMap Lighting Controller.
	- Replaces procedural WebAudio tones with native Roblox SoundService spatial emitters:
	  * 4 dedicated SoundGroup buses (`QS_MasterSFX`, `QS_Foley`, `QS_Ambience`, `QS_UI`)
	  * Dynamic EqualizerSoundEffect & Reverb shifts during Lights Out Blackout & Stealth Crouch
	  * 24-slot zero-GC pooled 3D `Attachment` emitters on `workspace.Terrain` (`RollOffMode.InverseTapered`)
	  * Multi-second spatial prop loops (ringing Desk Phones, chugging Copier, humming Microwave + DING,
	    gurgling WC Flood Puddle, and Thu/Fri Walkie-Talkie Radio Dispatch)
	  * Doppler 3D flight `Whoosh` attached directly to thrown projectiles
	  * Local R15 walk vs. crouch sneak footsteps, cubicle typing foley, tension heartbeat & 10s clock ticks
	- Preserves `ShadowMap`-friendly Warm 90s Office <-> Stylized Midnight Blue Blackout lighting
	  + 18-stud non-shadow-casting local phone glow (`Shadows = false`, Audit Fixes A5 & B5).
]]

local ContentProvider = game:GetService("ContentProvider")
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local AudioConfig = require(Shared.Config.AudioConfig)
local Remotes = require(Shared.Core.Remotes)

local ClientState = require(script.Parent.ClientState)

local LocalPlayer = Players.LocalPlayer

type PooledEmitter = {
	attachment: Attachment,
	sound: Sound,
	eq: EqualizerSoundEffect,
	busyUntil: number,
}

type ActivePropLoop = {
	id: string,
	kind: string,
	x: number,
	y: number,
	z: number,
	nextPulseAt: number,
	endsAt: number,
	dingPlayed: boolean,
}

local WARM_AMBIENT = Color3.fromRGB(108, 102, 95)
local WARM_OUTDOOR = Color3.fromRGB(122, 117, 108)
local WARM_BRIGHTNESS = 2.1

local BLACKOUT_AMBIENT = Color3.fromRGB(40, 52, 80) -- High-contrast Stylized Midnight Blue (Audit Fix B5)
local BLACKOUT_OUTDOOR = Color3.fromRGB(28, 36, 58)
local BLACKOUT_BRIGHTNESS = 0.52

local AudioLightingController = {}

local buses: { [AudioConfig.AudioBus]: SoundGroup } = {} :: any
local busDefaultVolumes: { [AudioConfig.AudioBus]: number } = {
	SFX = 1.0,
	Foley = 0.92,
	Ambience = 0.85,
	UI = 0.95,
	Music = 0.78,
}
local masterSfxEq: EqualizerSoundEffect? = nil
local masterSfxReverb: ReverbSoundEffect? = nil
local roomToneSound: Sound? = nil
local musicTrackSound: Sound? = nil
local currentMusicTrackId = ""

local spatialPool: { PooledEmitter } = {}
local uiPool: { { sound: Sound, eq: EqualizerSoundEffect, busyUntil: number } } = {}
local poolCursor = 1
local uiCursor = 1

local activePropLoops: { ActivePropLoop } = {}
local phoneLight: PointLight? = nil
local lastLampDarkState: boolean? = nil
local prevLightsOut = false

local footstepAccum = 0.0
local typingAccum = 0.0
local heartbeatAccum = 0.0
local puddleAudioAccum = 0.0
local radioAudioAccum = 0.0
local grooveNoteAccum = 0.0
local grooveNoteIdx = 1
local GROOVE_NOTES = { 0.84, 1.00, 1.12, 1.00, 1.26, 1.12, 0.94, 1.00 }
local lastCountdownWholeSec: number? = nil
local mutedDefaultRunningForChar: Model? = nil

local function getOrCreateSoundGroup(name: string, defaultVol: number): SoundGroup
	local existing = SoundService:FindFirstChild(name)
	if existing and existing:IsA("SoundGroup") then
		return existing
	end
	local sg = Instance.new("SoundGroup")
	sg.Name = name
	sg.Volume = defaultVol
	sg.Parent = SoundService
	return sg
end

function AudioLightingController.setMuted(muted: boolean)
	ClientState.audioMuted = muted
	for busKey, sg in pairs(buses) do
		sg.Volume = if muted then 0.0 else (busDefaultVolumes[busKey] or 0.9)
	end
end

function AudioLightingController.toggleMute(): boolean
	local nextMuted = not ClientState.audioMuted
	AudioLightingController.setMuted(nextMuted)
	if not nextMuted then
		AudioLightingController.playUiSfx("uiClick")
	end
	return nextMuted
end

local function setupSoundServiceAndBuses()
	pcall(function()
		SoundService.DistanceFactor = AudioConfig.DistanceFactor
		SoundService.DopplerScale = AudioConfig.DopplerScale
		SoundService.AmbientReverb = AudioConfig.DefaultReverb
		SoundService.RespectFilteringEnabled = true
	end)

	local sfxGroup = getOrCreateSoundGroup("QS_MasterSFX", busDefaultVolumes.SFX)
	local foleyGroup = getOrCreateSoundGroup("QS_Foley", busDefaultVolumes.Foley)
	local ambGroup = getOrCreateSoundGroup("QS_Ambience", busDefaultVolumes.Ambience)
	local uiGroup = getOrCreateSoundGroup("QS_UI", busDefaultVolumes.UI)
	local musicGroup = getOrCreateSoundGroup("QS_Music", busDefaultVolumes.Music)

	buses.SFX = sfxGroup
	buses.Foley = foleyGroup
	buses.Ambience = ambGroup
	buses.UI = uiGroup
	buses.Music = musicGroup

	local eq = sfxGroup:FindFirstChild("QS_DynamicMixEQ")
	if not (eq and eq:IsA("EqualizerSoundEffect")) then
		local newEq = Instance.new("EqualizerSoundEffect")
		newEq.Name = "QS_DynamicMixEQ"
		newEq.LowGain = 0
		newEq.MidGain = 0
		newEq.HighGain = 0
		newEq.Parent = sfxGroup
		masterSfxEq = newEq
	else
		masterSfxEq = eq
	end

	local rev = sfxGroup:FindFirstChild("QS_OfficeRoomReverb")
	if not (rev and rev:IsA("ReverbSoundEffect")) then
		local newRev = Instance.new("ReverbSoundEffect")
		newRev.Name = "QS_OfficeRoomReverb"
		newRev.DecayTime = 0.85
		newRev.Density = 0.65
		newRev.Diffusion = 0.80
		newRev.DryLevel = 0
		newRev.WetLevel = -16
		newRev.Parent = sfxGroup
		masterSfxReverb = newRev
	else
		masterSfxReverb = rev
	end

	-- Pre-allocate 24 zero-GC 3D Spatial Emitters on workspace.Terrain
	local terrain = workspace.Terrain
	for i = 1, AudioConfig.SpatialEmitterPoolSize do
		local att = Instance.new("Attachment")
		att.Name = `QS_AudioEmitter_{i}`
		att.Parent = terrain

		local snd = Instance.new("Sound")
		snd.Name = "SpatialSound"
		snd.RollOffMode = Enum.RollOffMode.InverseTapered
		snd.RollOffMinDistance = 10
		snd.RollOffMaxDistance = 70
		snd.SoundGroup = sfxGroup
		snd.Parent = att

		local cueEq = Instance.new("EqualizerSoundEffect")
		cueEq.Enabled = false
		cueEq.Parent = snd

		table.insert(spatialPool, {
			attachment = att,
			sound = snd,
			eq = cueEq,
			busyUntil = 0,
		})
	end

	-- Pre-allocate 10 2D UI / Ambience / Music Sound slots
	for i = 1, 10 do
		local snd = Instance.new("Sound")
		snd.Name = `QS_2DSound_{i}`
		snd.SoundGroup = uiGroup
		snd.Parent = SoundService

		local cueEq = Instance.new("EqualizerSoundEffect")
		cueEq.Enabled = false
		cueEq.Parent = snd

		table.insert(uiPool, {
			sound = snd,
			eq = cueEq,
			busyUntil = 0,
		})
	end

	-- 90s HVAC / Fluorescent Room-Tone Loop (sculpted low hum out-of-the-box + optional rbxassetid override)
	local rtSpec = AudioConfig.Cues.officeRoomTone
	local rtAsset = AudioConfig.resolveAssetId(rtSpec)
	if rtAsset ~= "" then
		local rt = Instance.new("Sound")
		rt.Name = "QS_OfficeRoomTone"
		rt.SoundId = rtAsset
		rt.Volume = rtSpec.volume
		rt.PlaybackSpeed = rtSpec.pitch
		rt.Looped = true
		rt.SoundGroup = ambGroup
		if rtSpec.eq then
			local rtEq = Instance.new("EqualizerSoundEffect")
			rtEq.LowGain = rtSpec.eq.lowGain
			rtEq.MidGain = rtSpec.eq.midGain
			rtEq.HighGain = rtSpec.eq.highGain
			rtEq.Parent = rt
		end
		rt.Parent = SoundService
		rt:Play()
		roomToneSound = rt
	end

	local mt = Instance.new("Sound")
	mt.Name = "QS_BackgroundMusic"
	mt.Looped = true
	mt.Volume = 0.28
	mt.SoundGroup = musicGroup
	mt.Parent = SoundService
	musicTrackSound = mt

	-- Async warm-up preload so first mug shatter / victory fanfare has zero disk hitch
	task.spawn(function()
		local preloadSounds: { Instance } = {}
		local seen: { [string]: boolean } = {}
		for _, spec in pairs(AudioConfig.Cues) do
			local id = AudioConfig.resolveAssetId(spec)
			if id ~= "" and not seen[id] then
				seen[id] = true
				local tmp = Instance.new("Sound")
				tmp.SoundId = id
				table.insert(preloadSounds, tmp)
			end
		end
		pcall(function()
			ContentProvider:PreloadAsync(preloadSounds)
		end)
		for _, inst in ipairs(preloadSounds) do
			inst:Destroy()
		end
	end)
end

local function applyCueEq(eqInst: EqualizerSoundEffect, profile: AudioConfig.EqProfile?)
	if profile then
		eqInst.LowGain = profile.lowGain
		eqInst.MidGain = profile.midGain
		eqInst.HighGain = profile.highGain
		eqInst.Enabled = true
	else
		eqInst.Enabled = false
	end
end

local function computeJitteredPitch(basePitch: number, jitter: number, mul: number): number
	local offset = if jitter > 0 then (math.random() * 2.0 - 1.0) * jitter else 0.0
	return math.clamp((basePitch + offset) * mul, 0.25, 3.5)
end

local function playSingle2DPulse(spec: AudioConfig.AudioCueSpec, pitchMul: number, volMul: number)
	local assetId = AudioConfig.resolveAssetId(spec)
	if assetId == "" then
		return
	end
	local now = os.clock()
	local picked = nil
	for i = 1, #uiPool do
		local idx = ((uiCursor + i - 2) % #uiPool) + 1
		if now >= uiPool[idx].busyUntil or not uiPool[idx].sound.IsPlaying then
			picked = uiPool[idx]
			uiCursor = (idx % #uiPool) + 1
			break
		end
	end
	if not picked then
		picked = uiPool[uiCursor]
		uiCursor = (uiCursor % #uiPool) + 1
	end

	local snd = picked.sound
	snd:Stop()
	snd.SoundId = assetId
	snd.SoundGroup = buses[spec.bus] or buses.UI
	snd.PlaybackSpeed = computeJitteredPitch(spec.pitch, spec.pitchJitter, pitchMul)
	snd.Volume = math.clamp(spec.volume * volMul, 0, 2)
	applyCueEq(picked.eq, spec.eq)
	picked.busyUntil = now + 0.45
	snd:Play()
end

local function playSingle3DPulse(
	spec: AudioConfig.AudioCueSpec,
	worldPos: Vector3,
	pitchMul: number,
	volMul: number
)
	local assetId = AudioConfig.resolveAssetId(spec)
	if assetId == "" then
		return
	end
	local now = os.clock()
	local picked: PooledEmitter? = nil
	for i = 1, #spatialPool do
		local idx = ((poolCursor + i - 2) % #spatialPool) + 1
		if now >= spatialPool[idx].busyUntil or not spatialPool[idx].sound.IsPlaying then
			picked = spatialPool[idx]
			poolCursor = (idx % #spatialPool) + 1
			break
		end
	end
	if not picked then
		picked = spatialPool[poolCursor]
		poolCursor = (poolCursor % #spatialPool) + 1
	end
	if not picked then
		return
	end

	picked.attachment.WorldPosition = worldPos
	local snd = picked.sound
	snd:Stop()
	snd.SoundId = assetId
	snd.SoundGroup = buses[spec.bus] or buses.SFX
	snd.RollOffMode = Enum.RollOffMode.InverseTapered
	snd.RollOffMinDistance = spec.rollOffMin
	snd.RollOffMaxDistance = spec.rollOffMax
	snd.PlaybackSpeed = computeJitteredPitch(spec.pitch, spec.pitchJitter, pitchMul)
	snd.Volume = math.clamp(spec.volume * volMul, 0, 2)
	applyCueEq(picked.eq, spec.eq)
	picked.busyUntil = now + 0.65
	snd:Play()
end

function AudioLightingController.playUiSfx(key: string)
	local spec = AudioConfig.Cues[key]
	if not spec then
		return
	end
	-- If crouch or foley cue was called via playUiSfx, spatialize on LocalPlayer when available!
	if spec.bus == "Foley" then
		local char = LocalPlayer.Character
		local hrp = if char then char:FindFirstChild("HumanoidRootPart") else nil
		if hrp and hrp:IsA("BasePart") then
			AudioLightingController.playSpatialSfx(key, hrp.Position.X, hrp.Position.Z, hrp.Position.Y)
			return
		end
	end

	if spec.pulses and #spec.pulses > 0 then
		for _, p in ipairs(spec.pulses) do
			if p.delay <= 0.001 then
				playSingle2DPulse(spec, p.pitchMul, p.volMul)
			else
				task.delay(p.delay, function()
					playSingle2DPulse(spec, p.pitchMul, p.volMul)
				end)
			end
		end
	else
		playSingle2DPulse(spec, 1.0, 1.0)
	end
end

function AudioLightingController.playSpatialSfx(key: string, worldX: number, worldZ: number, worldY: number?)
	local spec = AudioConfig.Cues[key]
	if not spec then
		return
	end
	local pos = Vector3.new(worldX, worldY or 3.2, worldZ)
	if spec.pulses and #spec.pulses > 0 then
		for _, p in ipairs(spec.pulses) do
			if p.delay <= 0.001 then
				playSingle3DPulse(spec, pos, p.pitchMul, p.volMul)
			else
				task.delay(p.delay, function()
					playSingle3DPulse(spec, pos, p.pitchMul, p.volMul)
				end)
			end
		end
	else
		playSingle3DPulse(spec, pos, 1.0, 1.0)
	end
end

--[[
	Attaches a looping 3D Doppler flight whoosh Sound directly onto a thrown projectile Part.
	Automatically cleaned up when the projectile Part is destroyed on impact!
]]
function AudioLightingController.attachProjectileWhoosh(projectilePart: BasePart): Sound?
	local spec = AudioConfig.Cues.throwWhoosh
	local assetId = if spec then AudioConfig.resolveAssetId(spec) else ""
	if not spec or assetId == "" then
		return nil
	end
	local snd = Instance.new("Sound")
	snd.Name = "FlightWhoosh"
	snd.SoundId = assetId
	snd.SoundGroup = buses.Foley
	snd.Volume = spec.volume
	snd.PlaybackSpeed = computeJitteredPitch(spec.pitch, spec.pitchJitter, 1.0)
	snd.Looped = true
	snd.RollOffMode = Enum.RollOffMode.InverseTapered
	snd.RollOffMinDistance = spec.rollOffMin
	snd.RollOffMaxDistance = spec.rollOffMax
	if spec.eq then
		local eq = Instance.new("EqualizerSoundEffect")
		eq.LowGain = spec.eq.lowGain
		eq.MidGain = spec.eq.midGain
		eq.HighGain = spec.eq.highGain
		eq.Parent = snd
	end
	snd.Parent = projectilePart
	snd:Play()
	return snd
end

local function scheduleSpatialPropSoundscape(kind: string, x: number, z: number)
	local now = os.clock()
	local loopKey = `{kind}_{math.round(x)}_{math.round(z)}`
	for i = #activePropLoops, 1, -1 do
		if activePropLoops[i].id == loopKey then
			table.remove(activePropLoops, i)
		end
	end

	if kind == "phone" then
		-- Immediate first dual-trill ring + repeated rings over the 6.0s lure duration
		AudioLightingController.playSpatialSfx("phone", x, z, 3.7)
		table.insert(activePropLoops, {
			id = loopKey,
			kind = "phone",
			x = x,
			y = 3.7,
			z = z,
			nextPulseAt = now + 1.45,
			endsAt = now + 5.7,
			dingPlayed = false,
		})
	elseif kind == "copier" then
		-- Immediate carriage startup + rhythmic chugging over the 7.5s print run
		AudioLightingController.playSpatialSfx("copier", x, z, 3.1)
		table.insert(activePropLoops, {
			id = loopKey,
			kind = "copier",
			x = x,
			y = 3.1,
			z = z,
			nextPulseAt = now + 0.95,
			endsAt = now + 7.1,
			dingPlayed = false,
		})
	elseif kind == "microwave" then
		-- Immediate keypad beep + warm cavity hum + crisp double DING! bell
		AudioLightingController.playSpatialSfx("uiClick", x, z, 3.9)
		AudioLightingController.playSpatialSfx("microwaveHumStep", x, z, 3.9)
		AudioLightingController.playSpatialSfx("microwave", x, z, 3.9)
		table.insert(activePropLoops, {
			id = loopKey,
			kind = "microwave",
			x = x,
			y = 3.9,
			z = z,
			nextPulseAt = now + 0.72,
			endsAt = now + 7.1,
			dingPlayed = false,
		})
	else
		AudioLightingController.playSpatialSfx(kind, x, z, 3.2)
	end
end

local function suppressDefaultRobloxFootsteps(character: Model)
	if mutedDefaultRunningForChar == character then
		return
	end
	local hrp = character:FindFirstChild("HumanoidRootPart")
	local runningSnd = if hrp then hrp:FindFirstChild("Running") else nil
	if runningSnd and runningSnd:IsA("Sound") then
		runningSnd.Volume = 0 -- Replaced by our stance-aware 3D walk vs. crouch sneak foley!
		mutedDefaultRunningForChar = character
	end
end

local function ensurePhonePointLight(): PointLight?
	local char = LocalPlayer.Character
	local hrp = if char then char:FindFirstChild("HumanoidRootPart") else nil
	if not (hrp and hrp:IsA("BasePart")) then
		return nil
	end
	if phoneLight and phoneLight.Parent == hrp then
		return phoneLight
	end
	if phoneLight then
		phoneLight:Destroy()
	end
	local pl = Instance.new("PointLight")
	pl.Name = "QS_PhoneScreenGlow"
	pl.Color = Color3.fromRGB(180, 215, 255)
	pl.Range = 18.0
	pl.Brightness = 0.0
	pl.Shadows = false -- Mandatory for mobile GPU fill-rate safety (Audit Fix A5)
	pl.Enabled = false
	pl.Parent = hrp
	phoneLight = pl
	return pl
end

local function updateCeilingLampMaterials(isDark: boolean)
	if lastLampDarkState == isDark then
		return
	end
	lastLampDarkState = isDark
	local mapRoot = workspace:FindFirstChild("OfficeMap")
	local decor = if mapRoot then mapRoot:FindFirstChild("DecorAndLights") else nil
	if not decor then
		return
	end
	for _, child in ipairs(decor:GetDescendants()) do
		if child:IsA("BasePart") and child:GetAttribute("IsOfficeLamp") == true then
			child.Material = if isDark then Enum.Material.SmoothPlastic else Enum.Material.Neon
			child.Color = if isDark then Color3.fromHex("#3A404D") else Color3.fromHex("#FFF192")
		end
	end
end

function AudioLightingController.init()
	setupSoundServiceAndBuses()

	Remotes.Unreliable("SoundRipple").OnClientEvent:Connect(
		function(x: number, z: number, _radius: number, _colorHex: string, sfxName: string)
			if typeof(sfxName) == "string" then
				scheduleSpatialPropSoundscape(sfxName, x, z)
			end
		end
	)

	RunService.Heartbeat:Connect(function(dt: number)
		local now = os.clock()
		local inRace = (ClientState.phase == "Racing" or ClientState.phase == "SoloTrial")
		local wantDark = ClientState.lightsOut and inRace
		local alpha = math.clamp(dt * 5.0, 0, 1)

		-- 1. Lighting & Power-Restored Audio Transition
		if prevLightsOut and not wantDark and inRace then
			AudioLightingController.playUiSfx("powerRestored")
		end
		prevLightsOut = wantDark

		local targetAmb = if wantDark then BLACKOUT_AMBIENT else WARM_AMBIENT
		local targetOut = if wantDark then BLACKOUT_OUTDOOR else WARM_OUTDOOR
		local targetBri = if wantDark then BLACKOUT_BRIGHTNESS else WARM_BRIGHTNESS

		Lighting.Ambient = Lighting.Ambient:Lerp(targetAmb, alpha)
		Lighting.OutdoorAmbient = Lighting.OutdoorAmbient:Lerp(targetOut, alpha)
		Lighting.Brightness += (targetBri - Lighting.Brightness) * alpha

		updateCeilingLampMaterials(wantDark)

		local pl = ensurePhonePointLight()
		if pl then
			pl.Enabled = wantDark
			local wantPlBri = if wantDark then 1.15 else 0.0
			pl.Brightness += (wantPlBri - pl.Brightness) * alpha
		end

		-- 2. Dynamic SoundGroup Acoustic EQ & Reverb Sculpting (Blackout + Crouch Stealth Filter)
		if masterSfxEq then
			local targetHigh = if wantDark
				then -5.5
				elseif ClientState.isCrouched then -3.0
				else 0.0
			local targetLow = if wantDark then 2.5 else 0.0
			masterSfxEq.HighGain += (targetHigh - masterSfxEq.HighGain) * alpha
			masterSfxEq.LowGain += (targetLow - masterSfxEq.LowGain) * alpha
		end
		if masterSfxReverb then
			local targetWet = if wantDark then -11.0 else -16.0
			masterSfxReverb.WetLevel += (targetWet - masterSfxReverb.WetLevel) * alpha
		end
		if roomToneSound then
			local targetRtVol = if wantDark then 0.03 else AudioConfig.Cues.officeRoomTone.volume
			roomToneSound.Volume += (targetRtVol - roomToneSound.Volume) * alpha
		end

		-- 3. Step Active 3D Spatial Prop Soundscapes (Phone rings, Copier chugs, Microwave hum + end DING!)
		for i = #activePropLoops, 1, -1 do
			local lp = activePropLoops[i]
			if now >= lp.endsAt then
				if lp.kind == "microwave" and not lp.dingPlayed then
					AudioLightingController.playSpatialSfx("microwave", lp.x, lp.z, lp.y)
				end
				table.remove(activePropLoops, i)
			elseif now >= lp.nextPulseAt then
				if lp.kind == "phone" then
					AudioLightingController.playSpatialSfx("phone", lp.x, lp.z, lp.y)
					lp.nextPulseAt = now + 1.45
				elseif lp.kind == "copier" then
					AudioLightingController.playSpatialSfx("copier", lp.x, lp.z, lp.y)
					lp.nextPulseAt = now + 0.95
				elseif lp.kind == "microwave" then
					AudioLightingController.playSpatialSfx("microwaveHumStep", lp.x, lp.z, lp.y)
					lp.nextPulseAt = now + 0.72
				end
			end
		end

		-- 4. Continuous Spatial WC Overflow Water Slosh & Thu/Fri Walkie-Talkie Radio Dispatch
		local puddle = ClientState.waterPuddle
		if puddle and typeof(puddle.left) == "number" and puddle.left > 0 then
			puddleAudioAccum += dt
			if puddleAudioAccum >= 1.45 then
				puddleAudioAccum = 0
				AudioLightingController.playSpatialSfx("water", puddle.x, puddle.z, 0.4)
			end
		else
			puddleAudioAccum = 1.45
		end

		if inRace and ClientState.radioLeft > 0 then
			radioAudioAccum += dt
			if radioAudioAccum >= 2.2 then
				radioAudioAccum = 0
				AudioLightingController.playSpatialSfx("radioDispatch", ClientState.radioX, ClientState.radioZ, 3.5)
			end
		else
			radioAudioAccum = 2.2
		end

		-- 5. Dynamic Pursuit Tension Heartbeat & Final 10s Flip-Clock Countdown Ticks
		if inRace and ClientState.isActiveRacer and not ClientState.isEscaped and ClientState.spotTension > 0.24 then
			heartbeatAccum += dt
			local interval = math.clamp(0.95 - ClientState.spotTension * 0.45, 0.42, 0.95)
			if heartbeatAccum >= interval then
				heartbeatAccum = 0
				AudioLightingController.playUiSfx("tensionHeartbeat")
			end
		else
			heartbeatAccum = 0.5
		end

		if inRace and not ClientState.isEscaped then
			local rem = if ClientState.lastElevatorLeft ~= nil
				then ClientState.lastElevatorLeft
				else (ClientState.hardCapSec - ClientState.clockSec)
			if rem > 0 and rem <= 10.0 then
				local whole = math.ceil(rem)
				if lastCountdownWholeSec ~= whole then
					lastCountdownWholeSec = whole
					AudioLightingController.playUiSfx("countdownTick")
				end
			else
				lastCountdownWholeSec = nil
			end
		else
			lastCountdownWholeSec = nil
		end

		-- 6. Local Character Stance-Aware 3D Footsteps & Cubicle Desk Typing Foley
		local char = LocalPlayer.Character
		local hrp = if char then char:FindFirstChild("HumanoidRootPart") else nil
		if char and hrp and hrp:IsA("BasePart") then
			suppressDefaultRobloxFootsteps(char)
			local vel = hrp.AssemblyLinearVelocity
			local speed = math.hypot(vel.X, vel.Z)

			local isTyping = ClientState.inDeskLecture
				or (ClientState.phase == "SeatedIntro" and ClientState.isActiveRacer)
			if isTyping then
				typingAccum += dt
				if typingAccum >= 0.14 then
					typingAccum = 0
					AudioLightingController.playSpatialSfx("deskTyping", hrp.Position.X, hrp.Position.Z, hrp.Position.Y)
				end
			elseif speed > 1.5 and ClientState.detentionLeft <= 0 and ClientState.stunLeft <= 0 then
				footstepAccum += dt
				local stepInterval = if ClientState.isCrouched then 0.44 else 0.31
				if footstepAccum >= stepInterval then
					footstepAccum = 0
					local cue = if ClientState.isCrouched then "footstepSneak" else "footstepWalk"
					AudioLightingController.playSpatialSfx(cue, hrp.Position.X, hrp.Position.Z, 0.4)
				end
			else
				footstepAccum = 0.22
			end
		end

		-- 7. Dynamic Background Music & Procedural 18:00 Stealth Bassline Groove (QS_Music Bus)
		local tracks = AudioConfig.MusicTracks
		local desiredTrack = ""
		if inRace then
			if ClientState.lastElevatorLeft ~= nil and tracks.lastElevatorPanic ~= "" then
				desiredTrack = tracks.lastElevatorPanic
			elseif tracks.raceSneakGroove ~= "" then
				desiredTrack = tracks.raceSneakGroove
			end
		elseif tracks.lobbyElevatorJazz ~= "" then
			desiredTrack = tracks.lobbyElevatorJazz
		end

		if musicTrackSound then
			if desiredTrack ~= currentMusicTrackId then
				currentMusicTrackId = desiredTrack
				musicTrackSound:Stop()
				if desiredTrack ~= "" then
					musicTrackSound.SoundId = desiredTrack
					musicTrackSound:Play()
				end
			end
		end

		-- Zero-asset procedural stealth bassline fallback during active shifts when no rbxassetid track is set!
		if inRace and desiredTrack == "" then
			local beatInterval = if ClientState.lastElevatorLeft ~= nil then 0.38 else 0.56
			grooveNoteAccum += dt
			if grooveNoteAccum >= beatInterval then
				grooveNoteAccum = 0.0
				local noteSpec = AudioConfig.Cues.sneakGrooveNote
				if noteSpec then
					local pitchMul = GROOVE_NOTES[grooveNoteIdx] or 1.0
					grooveNoteIdx = (grooveNoteIdx % #GROOVE_NOTES) + 1
					local volMul = if ClientState.isCrouched then 0.72 else 1.0
					playSingle2DPulse(noteSpec, pitchMul, volMul)
				end
			end
		else
			grooveNoteAccum = 0.25
		end
	end)
end

return table.freeze(AudioLightingController)
