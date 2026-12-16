--!strict
--[[
	Remotes.luau
	Typed RemoteEvent & UnreliableRemoteEvent registry + compact binary `buffer`
	codec for 15Hz NPC snapshots (~10 bytes per actor, zero string overhead).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

export type NpcWireRecord = {
	numId: number, -- 1..32 index into ordered actor/colleague table
	x: number,
	z: number,
	angle: number,
	stateCode: number, -- 0=hidden, 1=patrol/post, 2=investigate/distract, 3=search, 4=chase, 5=seated, 6=leaving, 7=clipboard/decoy
	flags: number, -- bit0: moving, bit1: alertBang, bit2: suspQmark, bit3: coneHidden, bit4: hasBriefcase
}

local RELIABLE_NAMES = {
	"MatchState", -- Server -> All: phase, dayId, mutatorId, clockSec, cutoffLeft, isOvertime, blindsLeft, lightsOut, waterPuddle, radioPing
	"PersonalAssignment", -- Server -> Client: seatId, stationId, objectiveDone, heldItemId, ftueGuided
	"RequestCrouch", -- Client -> Server: isCrouching: boolean
	"RequestInteract", -- Client -> Server: kind: string, targetId: string
	"RequestThrow", -- Client -> Server: aimX: number, aimZ: number
	"SocialMashReq", -- Client -> Server: (empty pulse, rate-limited 6Hz)
	"SpectateReq", -- Client -> Server: togglePractice: boolean
	"PlayerStatusSync", -- Server -> All: userId, statusType, duration, extraData
	"WorldPropsSync", -- Server -> All: propCooldowns, activePickups, blindsLeft, lightsOut, waterPuddle, coffeeSpills
	"NpcSpeech", -- Server -> All: actorId, textKeyOrLiteral, duration
	"SabotageFeed", -- Server -> All: message, actorUserId, victimUserId, bucksAwarded
	"PodiumResults", -- Server -> All: placements, superlatives, nextIntermissionSec
	"ShopStateSync", -- Server -> Client: paycheckBucks, ownedItems, equipped, ownedPasses, canHostChaos, queuedMutatorId
	"ShopActionReq", -- Client -> Server: actionType, itemId
	"PlayerAnimEvent", -- Server -> All: userId, animKey, durationSec
	"ChallengeStateSync", -- Server -> Client: dayBucket, weekBucket, dailyProgress, dailyClaimed, weeklyProgress, weeklyClaimed, earnedBadges, eventBanner
	"ChallengeActionReq", -- Client -> Server: actionType ("ClaimDaily" | "ClaimWeekly"), challengeId
	"ClientReadyReq", -- Client -> Server: fired after all client controllers & remote listeners finish booting
	"MatchControlReq", -- Client -> Server: command ("StartNow" | "StartWithBots" | "ReturnToLobby"), arg
}

local UNRELIABLE_NAMES = {
	"NpcSnapshot", -- Server -> All (15Hz packed buffer)
	"ProjectileArc", -- Server -> All: itemType, sx, sz, tx, tz, flightSec
	"SoundRipple", -- Server -> All: x, z, radius, colorHex, sfxName
}

local RECORD_BYTES = 10

local Remotes = {}
local cachedFolder: Folder? = nil

function Remotes.initServer(): Folder
	local existing = ReplicatedStorage:FindFirstChild("Remotes")
	if existing and existing:IsA("Folder") then
		cachedFolder = existing
		return existing
	end

	local root = Instance.new("Folder")
	root.Name = "Remotes"

	local reliable = Instance.new("Folder")
	reliable.Name = "Reliable"
	reliable.Parent = root

	local unreliable = Instance.new("Folder")
	unreliable.Name = "Unreliable"
	unreliable.Parent = root

	for _, name in ipairs(RELIABLE_NAMES) do
		local ev = Instance.new("RemoteEvent")
		ev.Name = name
		ev.Parent = reliable
	end

	for _, name in ipairs(UNRELIABLE_NAMES) do
		local uev = Instance.new("UnreliableRemoteEvent")
		uev.Name = name
		uev.Parent = unreliable
	end

	root.Parent = ReplicatedStorage
	cachedFolder = root
	return root
end

local function getRoot(): Folder
	if cachedFolder then
		return cachedFolder
	end
	if RunService:IsServer() then
		return Remotes.initServer()
	end
	local folder = ReplicatedStorage:WaitForChild("Remotes", 15)
	assert(folder and folder:IsA("Folder"), "ReplicatedStorage.Remotes missing!")
	cachedFolder = folder
	return folder
end

function Remotes.Reliable(name: string): RemoteEvent
	local root = getRoot()
	local rel = root:WaitForChild("Reliable")
	local ev = rel:WaitForChild(name)
	assert(ev and ev:IsA("RemoteEvent"), `Reliable RemoteEvent '{name}' not found`)
	return ev
end

function Remotes.Unreliable(name: string): UnreliableRemoteEvent
	local root = getRoot()
	local unrel = root:WaitForChild("Unreliable")
	local uev = unrel:WaitForChild(name)
	assert(uev and uev:IsA("UnreliableRemoteEvent"), `UnreliableRemoteEvent '{name}' not found`)
	return uev
end

--[[
	Packs an array of NpcWireRecord into a compact Luau `buffer` (1 byte count + 10 bytes * N).
	Quantization:
	- x, z: i16 in 1/32 stud increments (covers -1024..+1023 studs at 0.03125 stud precision)
	- angle: i16 mapped across [-pi, pi] -> [-32767, 32767]
]]
function Remotes.encodeNpcSnapshots(records: { NpcWireRecord }): buffer
	local count = math.min(#records, 64)
	local buf = buffer.create(1 + count * RECORD_BYTES)
	buffer.writeu8(buf, 0, count)

	for i = 1, count do
		local rec = records[i]
		local offset = 1 + (i - 1) * RECORD_BYTES
		local qx = math.clamp(math.round(rec.x * 32), -32767, 32767)
		local qz = math.clamp(math.round(rec.z * 32), -32767, 32767)
		local qa = math.clamp(math.round((rec.angle / math.pi) * 32767), -32767, 32767)

		buffer.writeu8(buf, offset, rec.numId)
		buffer.writei16(buf, offset + 1, qx)
		buffer.writei16(buf, offset + 3, qz)
		buffer.writei16(buf, offset + 5, qa)
		buffer.writeu8(buf, offset + 7, rec.stateCode)
		buffer.writeu16(buf, offset + 8, rec.flags)
	end

	return buf
end

function Remotes.decodeNpcSnapshots(buf: buffer): { NpcWireRecord }
	local len = buffer.len(buf)
	if len < 1 then
		return {}
	end
	local count = buffer.readu8(buf, 0)
	local out = table.create(count)

	for i = 1, count do
		local offset = 1 + (i - 1) * RECORD_BYTES
		if offset + RECORD_BYTES > len then
			break
		end
		out[i] = {
			numId = buffer.readu8(buf, offset),
			x = buffer.readi16(buf, offset + 1) / 32,
			z = buffer.readi16(buf, offset + 3) / 32,
			angle = (buffer.readi16(buf, offset + 5) / 32767) * math.pi,
			stateCode = buffer.readu8(buf, offset + 7),
			flags = buffer.readu16(buf, offset + 8),
		}
	end

	return out
end

return table.freeze(Remotes)
