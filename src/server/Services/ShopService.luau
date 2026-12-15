--!strict
--[[
	ShopService.luau
	Server-authoritative Paycheck Bucks Cosmetics Store, MarketplaceService Gamepass
	integration, 3D North Bullpen Cubicle Desk Decor spawner, Lobby Office Emote broadcaster,
	and Private Server / Chaos Host Mutator override queue.
]]

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local AnimationConfig = require(Shared.Config.AnimationConfig)
local LevelsConfig = require(Shared.Config.LevelsConfig)
local OfficeLayoutConfig = require(Shared.Config.OfficeLayoutConfig)
local Remotes = require(Shared.Core.Remotes)
local ShopConfig = require(Shared.Config.ShopConfig)

local DataService = require(script.Parent.DataService)
local ObjectiveService = require(script.Parent.ObjectiveService)

local ShopService = {}

local queuedChaosMutatorId: string? = nil
local lastEmoteTimeByUser: { [number]: number } = {}
local activeCubicleFolder: Folder? = nil

local getBotFillStateFn: (() -> boolean)? = nil
local setBotFillStateFn: ((boolean) -> ())? = nil

function ShopService.bindBotFillCallbacks(getter: () -> boolean, setter: (boolean) -> ())
	getBotFillStateFn = getter
	setBotFillStateFn = setter
end

function ShopService.canHostChaos(player: Player): boolean
	local prof = DataService.getProfile(player)
	if prof.ownedPasses["chaos_menu"] == true then
		return true
	end
	if game.PrivateServerId ~= "" and game.PrivateServerOwnerId == player.UserId then
		return true
	end
	return false
end

function ShopService.canManageBots(player: Player): boolean
	return RunService:IsStudio() or ShopService.canHostChaos(player)
end

function ShopService.consumeQueuedChaosMutator(): string?
	local picked = queuedChaosMutatorId
	queuedChaosMutatorId = nil
	if picked then
		for _, p in ipairs(Players:GetPlayers()) do
			ShopService.syncToClient(p)
		end
	end
	return picked
end

function ShopService.getQueuedChaosMutator(): string?
	return queuedChaosMutatorId
end

local function grantPassPerks(player: Player, passKey: string)
	local prof = DataService.getProfile(player)
	prof.ownedPasses[passKey] = true
	if passKey == "vip_executive" then
		prof.ownedItems["tie_boss_exec"] = true
	end
end

local function checkPlayerPassesAsync(player: Player)
	local prof = DataService.getProfile(player)
	for _, gp in ipairs(ShopConfig.Gamepasses) do
		if gp.gamePassId > 0 and not prof.ownedPasses[gp.id] then
			local ok, owns = pcall(function()
				return MarketplaceService:UserOwnsGamePassAsync(player.UserId, gp.gamePassId)
			end)
			if ok and owns then
				grantPassPerks(player, gp.id)
			end
		elseif gp.id == "vip_executive" and prof.ownedPasses["vip_executive"] then
			prof.ownedItems["tie_boss_exec"] = true
		end
	end
	if player.Parent then
		ShopService.syncToClient(player)
	end
end

function ShopService.syncToClient(player: Player)
	local prof = DataService.getProfile(player)
	Remotes.Reliable("ShopStateSync"):FireClient(player, {
		paycheckBucks = prof.paycheckBucks,
		ownedItems = prof.ownedItems,
		equipped = prof.equipped,
		ownedPasses = prof.ownedPasses,
		canHostChaos = ShopService.canHostChaos(player),
		canManageBots = ShopService.canManageBots(player),
		botFillEnabled = if getBotFillStateFn then getBotFillStateFn() else false,
		queuedMutatorId = queuedChaosMutatorId,
	})
end

local function applyLiveTieColorIfPresent(player: Player)
	local char = player.Character
	local overlay = if char then char:FindFirstChild("QS_DressCodeOverlay") else nil
	local tiePart = if overlay then overlay:FindFirstChild("ClipOnTie") else nil
	if tiePart and tiePart:IsA("BasePart") then
		tiePart.Color = Color3.fromHex(DataService.getEquippedTieHex(player))
	end
end

local function equipItemInProfile(prof: DataService.PlayerProfile, item: ShopConfig.ShopItemDef)
	if item.category == "ties" then
		prof.equipped.tieId = item.id
	elseif item.category == "throwables" then
		prof.equipped.throwableSkinId = item.id
	elseif item.category == "cubicle" then
		prof.equipped.cubicleDecorId = item.id
	elseif item.category == "victory" then
		prof.equipped.victoryId = item.id
	end
end

function ShopService.handleAction(player: Player, actionType: string, targetId: string)
	local prof = DataService.getProfile(player)

	if actionType == "BuyOrEquip" then
		local item = ShopConfig.ItemById[targetId]
		if not item then
			return
		end

		-- If unlocked via VIP Pass automatically
		if item.requiresPassId and prof.ownedPasses[item.requiresPassId] == true then
			prof.ownedItems[item.id] = true
		end

		if not prof.ownedItems[item.id] then
			if not DataService.trySpendPaycheck(player, item.priceBucks, item.id) then
				return
			end
			prof.ownedItems[item.id] = true
		end

		equipItemInProfile(prof, item)
		if item.category == "ties" then
			applyLiveTieColorIfPresent(player)
		end
		ShopService.syncToClient(player)
		return
	end

	if actionType == "PromptPass" then
		local gp = ShopConfig.PassById[targetId]
		if not gp then
			return
		end
		if prof.ownedPasses[gp.id] then
			ShopService.syncToClient(player)
			return
		end

		if gp.gamePassId > 0 then
			pcall(function()
				MarketplaceService:PromptGamePassPurchase(player, gp.gamePassId)
			end)
		elseif RunService:IsStudio() and ShopConfig.AllowStudioFreePassTest then
			-- Seamless 1-click Studio Gamepass testing before publishing real Robux IDs!
			grantPassPerks(player, gp.id)
			for _, p in ipairs(Players:GetPlayers()) do
				ShopService.syncToClient(p)
			end
		end
		return
	end

	if actionType == "QueueChaosMutator" then
		if not ShopService.canHostChaos(player) then
			return
		end
		if targetId == "clear" then
			queuedChaosMutatorId = nil
		elseif LevelsConfig.Mutators[targetId] then
			queuedChaosMutatorId = targetId
		end
		for _, p in ipairs(Players:GetPlayers()) do
			ShopService.syncToClient(p)
		end
		return
	end

	if actionType == "ToggleBotFill" then
		if not ShopService.canManageBots(player) or not setBotFillStateFn or not getBotFillStateFn then
			return
		end
		local nextEnabled = if targetId == "on"
			then true
			elseif targetId == "off" then false
			else (not getBotFillStateFn())
		setBotFillStateFn(nextEnabled)
		for _, p in ipairs(Players:GetPlayers()) do
			ShopService.syncToClient(p)
		end
		return
	end

	if actionType == "PlayEmote" then
		-- Prevent mid-race hitbox abuse: emotes are strictly for Break Room Lobby, Podium, or Escaped spectators!
		local activeRacer = ObjectiveService.getRacer(player)
		if activeRacer and not activeRacer.escaped then
			return
		end

		local emote = ShopConfig.EmoteById[targetId]
		if not emote then
			return
		end
		if emote.requiresPass and not prof.ownedPasses["emote_wheel"] then
			return
		end

		local now = os.clock()
		if now - (lastEmoteTimeByUser[player.UserId] or 0) < 1.2 then
			return
		end
		lastEmoteTimeByUser[player.UserId] = now

		local animSpec = (AnimationConfig.Specs :: any)[emote.animKey]
		local dur = if animSpec then animSpec.defaultDurationSec else 3.0
		Remotes.Reliable("PlayerAnimEvent"):FireAllClients(player.UserId, emote.animKey, dur)
	end
end

--[[
	Builds 3D North Bullpen Cubicle Desk Decor models right onto each active racer's
	assigned desk (visible to everyone during 17:59:57 Seated Intro, Racing & Detention!).
]]
local BOT_DECOR_ROTATION = { "decor_bonsai", "decor_lava_lamp", "decor_gold_trophy", "decor_dual_crt", "decor_none" }

local function makeDecorPart(parent: Instance, size: Vector3, pos: Vector3, hex: string, mat: Enum.Material?): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Size = size
	p.Position = pos
	p.Color = Color3.fromHex(hex)
	p.Material = mat or Enum.Material.SmoothPlastic
	p.Parent = parent
	return p
end

function ShopService.clearCubicleDecor()
	if activeCubicleFolder then
		activeCubicleFolder:Destroy()
		activeCubicleFolder = nil
	end
end

function ShopService.spawnCubicleDecorForRacers(racers: { [number]: ObjectiveService.RacerEntry })
	ShopService.clearCubicleDecor()
	local mapRoot = workspace:FindFirstChild("OfficeMap")
	if not mapRoot then
		return
	end

	local folder = Instance.new("Folder")
	folder.Name = "PlayerCubicleDecor"
	folder.Parent = mapRoot
	activeCubicleFolder = folder

	local seatByNum: { [number]: any } = {}
	for _, s in ipairs(OfficeLayoutConfig.PlayerSeats) do
		seatByNum[s.seatId] = s
	end

	for _, r in pairs(racers) do
		local decorId = "decor_none"
		if r.player then
			local prof = DataService.getProfile(r.player)
			decorId = prof.equipped.cubicleDecorId
		else
			decorId = BOT_DECOR_ROTATION[(math.abs(r.userId) % #BOT_DECOR_ROTATION) + 1]
		end
		if decorId == "decor_none" or decorId == "" then
			continue
		end

		local seatSpec = seatByNum[r.seatId]
		if not seatSpec then
			continue
		end

		-- North row desks sit at Z=75.8 (seat Z=79.0); South row desks sit at Z=69.2)
		local isSouthRow = (seatSpec.yaw == math.pi)
		local deskZ = if isSouthRow then 72.4 else 75.8
		local sideSign = if isSouthRow then -1 else 1
		local propBase = Vector3.new(seatSpec.x + 1.85 * sideSign, 3.4, deskZ)

		local model = Instance.new("Model")
		model.Name = `Decor_{r.seatId}`
		model.Parent = folder

		if decorId == "decor_bonsai" then
			makeDecorPart(model, Vector3.new(0.95, 0.45, 0.75), propBase + Vector3.new(0, 0.22, 0), "#5C4033")
			makeDecorPart(model, Vector3.new(0.22, 0.75, 0.22), propBase + Vector3.new(0, 0.72, 0), "#7F5539")
			makeDecorPart(model, Vector3.new(1.15, 0.65, 1.05), propBase + Vector3.new(0.1, 1.15, 0), "#3D7D42", Enum.Material.Grass)
		elseif decorId == "decor_lava_lamp" then
			makeDecorPart(model, Vector3.new(0.65, 0.35, 0.65), propBase + Vector3.new(0, 0.18, 0), "#2B3038", Enum.Material.Metal)
			local glow = makeDecorPart(model, Vector3.new(0.52, 1.15, 0.52), propBase + Vector3.new(0, 0.92, 0), "#FF4D8D", Enum.Material.Neon)
			local pl = Instance.new("PointLight")
			pl.Color = Color3.fromHex("#FF4D8D")
			pl.Range = 6.5
			pl.Brightness = 0.85
			pl.Shadows = false
			pl.Parent = glow
			makeDecorPart(model, Vector3.new(0.45, 0.25, 0.45), propBase + Vector3.new(0, 1.60, 0), "#2B3038", Enum.Material.Metal)
		elseif decorId == "decor_gold_trophy" then
			makeDecorPart(model, Vector3.new(0.80, 0.30, 0.80), propBase + Vector3.new(0, 0.15, 0), "#1C140E")
			makeDecorPart(model, Vector3.new(0.28, 0.55, 0.28), propBase + Vector3.new(0, 0.55, 0), "#FFD700", Enum.Material.Metal)
			makeDecorPart(model, Vector3.new(0.85, 0.75, 0.85), propBase + Vector3.new(0, 1.15, 0), "#FFE14A", Enum.Material.Neon)
		elseif decorId == "decor_dual_crt" then
			makeDecorPart(model, Vector3.new(1.65, 1.15, 0.42), propBase + Vector3.new(0, 0.62, 0), "#2B3038")
			makeDecorPart(
				model,
				Vector3.new(1.35, 0.85, 0.08),
				propBase + Vector3.new(0, 0.65, if isSouthRow then -0.20 else 0.20),
				"#5EC8FF",
				Enum.Material.Neon
			)
			-- Sticky notes cluster
			makeDecorPart(model, Vector3.new(0.28, 0.28, 0.05), propBase + Vector3.new(0.65, 1.02, if isSouthRow then -0.22 else 0.22), "#FFE14A")
			makeDecorPart(model, Vector3.new(0.28, 0.28, 0.05), propBase + Vector3.new(-0.65, 0.95, if isSouthRow then -0.22 else 0.22), "#FF9F1A")
		end
	end
end

function ShopService.init()
	MarketplaceService.PromptGamePassPurchaseFinished:Connect(
		function(player: Player, purchasedPassId: number, wasPurchased: boolean)
			if not wasPurchased or not player then
				return
			end
			for _, gp in ipairs(ShopConfig.Gamepasses) do
				if gp.gamePassId == purchasedPassId then
					grantPassPerks(player, gp.id)
					ShopService.syncToClient(player)
					break
				end
			end
		end
	)

	Players.PlayerAdded:Connect(function(player)
		task.delay(0.8, function()
			if player.Parent then
				checkPlayerPassesAsync(player)
			end
		end)
	end)
	Players.PlayerRemoving:Connect(function(player)
		lastEmoteTimeByUser[player.UserId] = nil
	end)

	for _, p in ipairs(Players:GetPlayers()) do
		task.spawn(checkPlayerPassesAsync, p)
	end
end

return table.freeze(ShopService)
