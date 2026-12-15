--!strict
--[[
	BearModelFactory.luau
	Procedural Roblox 3D Blocky Office Bear Model constructor & zero-Humanoid animator.
	Ported faithfully from createBearMesh / animateWalk / animateSeatedTyping in quick-sync.html
	at Roblox stud scale (~4.5x), complete with Nameplate, `!` / `?` alert badges,
	and Win95 Clippy Speech Balloon BillboardGui!
]]

export type BearRig = {
	model: Model,
	root: Part,
	shirtColor: Color3,
	scale: number,
	parts: { BasePart },
	origOffsets: { CFrame },
	partRoles: { string },
	briefcase: BasePart?,
	clipboard: BasePart?,
	bangGui: BillboardGui,
	qmarkGui: BillboardGui,
	speechGui: BillboardGui,
	speechText: TextLabel,
	speechFill: Frame,
}

local FUR_PALETTES = {
	[0] = { fur = "#4E342E", light = "#8D6E63", inner = "#EFEBE9" }, -- Boss Fur
	[1] = { fur = "#6D4C41", light = "#BCAA94", inner = "#FFCCBC" },
	[2] = { fur = "#5D4037", light = "#A1887F", inner = "#DCEDC8" },
	[3] = { fur = "#8D6E63", light = "#BCAA94", inner = "#FFCCBC" },
	[4] = { fur = "#455A64", light = "#90A4AE", inner = "#ECEFF1" },
}

local UNIT_SCALE = 4.2 -- Matches ~5.2 stud R15 proportion (Boss at 1.28x ≈ 6.3 studs)

local BearModelFactory = {}

local function darken(c: Color3, factor: number): Color3
	return Color3.new(c.R * factor, c.G * factor, c.B * factor)
end

local function makeAlertBillboard(parent: Instance, symbol: string, hexColor: string): BillboardGui
	local bb = Instance.new("BillboardGui")
	bb.Name = `Badge_{symbol}`
	bb.Size = UDim2.fromOffset(44, 44)
	bb.StudsOffset = Vector3.new(0, 7.2, 0)
	bb.AlwaysOnTop = true
	bb.MaxDistance = 160
	bb.Enabled = false

	local lbl = Instance.new("TextLabel")
	lbl.Size = UDim2.fromScale(1, 1)
	lbl.BackgroundTransparency = 1
	lbl.Text = symbol
	lbl.Font = Enum.Font.FredokaOne
	lbl.TextScaled = true
	lbl.TextColor3 = Color3.fromHex(hexColor)
	lbl.TextStrokeColor3 = Color3.fromHex("#12100E")
	lbl.TextStrokeTransparency = 0.0
	lbl.Parent = bb

	bb.Parent = parent
	return bb
end

local function makeNameplate(parent: Instance, displayName: string, isBoss: boolean): BillboardGui
	local bb = Instance.new("BillboardGui")
	bb.Name = "Nameplate"
	bb.Size = UDim2.fromOffset(116, 26)
	bb.StudsOffset = Vector3.new(0, 5.9, 0)
	bb.AlwaysOnTop = false
	bb.MaxDistance = 135

	local frame = Instance.new("Frame")
	frame.Size = UDim2.fromScale(1, 1)
	frame.BackgroundColor3 = Color3.fromHex("#1A1208")
	frame.BackgroundTransparency = 0.22
	frame.BorderSizePixel = 1
	frame.BorderColor3 = Color3.fromHex("#0A0A0A")
	frame.Parent = bb

	local lbl = Instance.new("TextLabel")
	lbl.Size = UDim2.fromScale(1, 1)
	lbl.BackgroundTransparency = 1
	lbl.Text = displayName
	lbl.Font = Enum.Font.GothamBold
	lbl.TextSize = 13
	lbl.TextColor3 = if isBoss then Color3.fromHex("#FFB4A2") else Color3.fromHex("#FFF8EA")
	lbl.Parent = frame

	bb.Parent = parent
	return bb
end

local function makeClippySpeechGui(parent: Instance): (BillboardGui, TextLabel, Frame)
	local bb = Instance.new("BillboardGui")
	bb.Name = "ClippySpeech"
	bb.Size = UDim2.fromOffset(220, 62)
	bb.StudsOffset = Vector3.new(0, 8.6, 0)
	bb.AlwaysOnTop = true
	bb.MaxDistance = 160
	bb.Enabled = false

	local card = Instance.new("Frame")
	card.Size = UDim2.fromScale(1, 1)
	card.BackgroundColor3 = Color3.fromHex("#FFFFE1") -- Classic Win95 Tooltip Note yellow
	card.BorderSizePixel = 2
	card.BorderColor3 = Color3.fromHex("#0A0A0A")
	card.Parent = bb

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 5)
	corner.Parent = card

	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromHex("#0A0A0A")
	stroke.Thickness = 2
	stroke.Parent = card

	local txt = Instance.new("TextLabel")
	txt.Name = "Line"
	txt.Position = UDim2.fromOffset(8, 4)
	txt.Size = UDim2.new(1, -16, 1, -20)
	txt.BackgroundTransparency = 1
	txt.Font = Enum.Font.GothamBold
	txt.TextSize = 13
	txt.TextWrapped = true
	txt.TextColor3 = Color3.fromHex("#0A0A0A")
	txt.Text = ""
	txt.Parent = card

	local track = Instance.new("Frame")
	track.Name = "Track"
	track.Position = UDim2.new(0, 8, 1, -12)
	track.Size = UDim2.new(1, -16, 0, 7)
	track.BackgroundColor3 = Color3.fromHex("#C0C0C0")
	track.BorderSizePixel = 1
	track.BorderColor3 = Color3.fromHex("#808080")
	track.Parent = card

	local fill = Instance.new("Frame")
	fill.Name = "Fill"
	fill.Size = UDim2.fromScale(1, 1)
	fill.BackgroundColor3 = Color3.fromHex("#000080")
	fill.BorderSizePixel = 0
	fill.Parent = track

	bb.Parent = parent
	return bb, txt, fill
end

function BearModelFactory.createBear(opts: {
	name: string,
	shirtHex: string,
	furIndex: number?,
	scale: number?,
	isBoss: boolean?,
	showNameplate: boolean?,
	withBriefcase: boolean?,
}): BearRig
	local scale = (opts.scale or 1.12) * UNIT_SCALE
	local palette = FUR_PALETTES[opts.furIndex or 1] or FUR_PALETTES[1]
	local furColor = Color3.fromHex(palette.fur)
	local lightColor = Color3.fromHex(palette.light)
	local innerColor = Color3.fromHex(palette.inner)
	local shirtColor = Color3.fromHex(opts.shirtHex)
	local lapelColor = darken(shirtColor, 0.72)
	local collarColor = Color3.fromHex("#F7F5EE")
	local shoeColor = Color3.fromHex("#161616")
	local tieColor = if opts.isBoss then Color3.fromHex("#C0392B") else Color3.fromHex("#1A3A6B")
	local eyeWhite = Color3.fromHex("#FFF5E8")
	local darkInk = Color3.fromHex("#1A1208")

	local model = Instance.new("Model")
	model.Name = opts.name

	local root = Instance.new("Part")
	root.Name = "Root"
	root.Size = Vector3.new(1.5, 4.0, 1.5)
	root.Transparency = 1
	root.Anchored = true
	root.CanCollide = false
	root.CanQuery = false
	root.CanTouch = false
	root.Parent = model
	model.PrimaryPart = root

	local parts: { BasePart } = {}
	local origOffsets: { CFrame } = {}
	local partRoles: { string } = {}

	local function addBox(
		partName: string,
		color: Color3,
		w: number,
		h: number,
		d: number,
		x: number,
		y: number,
		z: number,
		role: string
	): Part
		local p = Instance.new("Part")
		p.Name = partName
		p.Size = Vector3.new(w * scale, h * scale, d * scale)
		p.Color = color
		p.Material = Enum.Material.SmoothPlastic
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		p.Anchored = true
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.CastShadow = math.max(w, h, d) >= 0.16

		local offset = CFrame.new(x * scale, y * scale, z * scale)
		p.CFrame = root.CFrame * offset
		p.Parent = model

		table.insert(parts, p)
		table.insert(origOffsets, offset)
		table.insert(partRoles, role)
		return p
	end

	-- Legs & Shoes (roles: legL, legR)
	addBox("ShoeL", shoeColor, 0.20, 0.08, 0.28, -0.16, 0.04, -0.02, "legL")
	addBox("ShoeR", shoeColor, 0.20, 0.08, 0.28, 0.16, 0.04, -0.02, "legR")
	addBox("ShinL", shirtColor, 0.16, 0.24, 0.16, -0.16, 0.20, 0.0, "legL")
	addBox("ShinR", shirtColor, 0.16, 0.24, 0.16, 0.16, 0.20, 0.0, "legR")
	addBox("ThighL", shirtColor, 0.18, 0.20, 0.18, -0.16, 0.40, 0.0, "legL")
	addBox("ThighR", shirtColor, 0.18, 0.20, 0.18, 0.16, 0.40, 0.0, "legR")

	-- Torso, Shirt, Collar, Lapels & Tie (forward is -Z in Roblox CFrame)
	addBox("TorsoFur", furColor, 0.48, 0.40, 0.36, 0.0, 0.58, 0.0, "torso")
	addBox("ShirtFront", collarColor, 0.28, 0.26, 0.10, 0.0, 0.66, -0.18, "torso")
	addBox("JacketBody", shirtColor, 0.52, 0.32, 0.34, 0.0, 0.66, 0.04, "torso")
	addBox("CollarTop", collarColor, 0.22, 0.08, 0.05, 0.0, 0.84, -0.20, "torso")
	addBox("LapelL", lapelColor, 0.10, 0.18, 0.05, -0.12, 0.72, -0.22, "torso")
	addBox("LapelR", lapelColor, 0.10, 0.18, 0.05, 0.12, 0.72, -0.22, "torso")
	addBox("TieKnot", tieColor, 0.08, 0.06, 0.05, 0.0, 0.80, -0.25, "torso")
	addBox("TieBlade", tieColor, 0.06, 0.24, 0.04, 0.0, 0.62, -0.27, "torso")
	addBox("Hem", shirtColor, 0.36, 0.05, 0.28, 0.0, 0.46, 0.0, "torso")

	-- Arms & Paws (roles: armL, armR)
	addBox("ArmL", shirtColor, 0.14, 0.26, 0.14, -0.30, 0.58, 0.0, "armL")
	addBox("ArmR", shirtColor, 0.14, 0.26, 0.14, 0.30, 0.58, 0.0, "armR")
	addBox("PawL", furColor, 0.12, 0.12, 0.12, -0.30, 0.40, 0.0, "armL")
	addBox("PawR", furColor, 0.12, 0.12, 0.12, 0.30, 0.40, 0.0, "armR")

	-- Bear Head, Snout, Nose, Ears & Eyes
	addBox("Head", furColor, 0.42, 0.36, 0.38, 0.0, 0.98, 0.02, "head")
	addBox("Snout", lightColor, 0.24, 0.16, 0.22, 0.0, 0.92, -0.22, "head")
	addBox("Nose", darkInk, 0.08, 0.07, 0.08, 0.0, 0.94, -0.34, "head")
	addBox("EarL", furColor, 0.14, 0.14, 0.10, -0.18, 1.18, 0.04, "head")
	addBox("EarInnerL", innerColor, 0.08, 0.08, 0.08, -0.18, 1.18, -0.01, "head")
	addBox("EarR", furColor, 0.14, 0.14, 0.10, 0.18, 1.18, 0.04, "head")
	addBox("EarInnerR", innerColor, 0.08, 0.08, 0.08, 0.18, 1.18, -0.01, "head")
	addBox("EyeWhiteL", eyeWhite, 0.10, 0.10, 0.06, -0.10, 1.02, -0.18, "head")
	addBox("EyeWhiteR", eyeWhite, 0.10, 0.10, 0.06, 0.10, 1.02, -0.18, "head")
	addBox("PupilL", darkInk, 0.05, 0.05, 0.04, -0.10, 1.02, -0.20, "head")
	addBox("PupilR", darkInk, 0.05, 0.05, 0.04, 0.10, 1.02, -0.20, "head")

	local briefcase: BasePart? = nil
	if opts.withBriefcase then
		local bag = addBox("Briefcase", Color3.fromHex("#5A3E28"), 0.08, 0.20, 0.26, 0.36, 0.34, -0.02, "armR")
		bag.Transparency = 1 -- Hidden until leaving
		briefcase = bag
	end

	local clipboard: BasePart? = nil
	if opts.isBoss then
		local board = addBox("Clipboard", Color3.fromHex("#D4B483"), 0.18, 0.24, 0.03, -0.32, 0.56, -0.22, "armL")
		board.Transparency = 1
		clipboard = board
	end

	if opts.showNameplate ~= false then
		makeNameplate(root, opts.name, opts.isBoss == true)
	end
	local bangGui = makeAlertBillboard(root, "!", "#FFE14A")
	local qmarkGui = makeAlertBillboard(root, "?", "#FF9F1A")
	local speechGui, speechText, speechFill = makeClippySpeechGui(root)

	return {
		model = model,
		root = root,
		shirtColor = shirtColor,
		scale = scale,
		parts = parts,
		origOffsets = origOffsets,
		partRoles = partRoles,
		briefcase = briefcase,
		clipboard = clipboard,
		bangGui = bangGui,
		qmarkGui = qmarkGui,
		speechGui = speechGui,
		speechText = speechText,
		speechFill = speechFill,
	}
end

local function pivotAroundX(orig: CFrame, pivotY: number, pitchRad: number): CFrame
	local pivot = CFrame.new(0, pivotY, 0)
	return pivot * CFrame.Angles(pitchRad, 0, 0) * pivot:Inverse() * orig
end

function BearModelFactory.applyPose(
	rig: BearRig,
	worldX: number,
	worldZ: number,
	angleRad: number,
	mode: "walk" | "seated" | "clipboard",
	walkPhase: number,
	isMoving: boolean,
	nowSec: number
)
	-- Forward direction in our 2D simulation is (sin(angle), 0, cos(angle)).
	-- Roblox CFrame.lookAt orients local -Z toward target!
	local fwd = Vector3.new(math.sin(angleRad), 0, math.cos(angleRad))
	local bobY = 0
	local rollZ = 0

	if mode == "walk" and isMoving then
		bobY = (1 - math.cos(walkPhase * 2)) * 0.11
		rollZ = -math.sin(walkPhase) * 0.03
	elseif mode == "seated" then
		bobY = -0.92 + math.sin(nowSec * 1.8) * 0.04
	end

	local basePos = Vector3.new(worldX, bobY, worldZ)
	local rootCF = CFrame.lookAt(basePos, basePos + fwd) * CFrame.Angles(0, 0, rollZ)
	rig.root.CFrame = rootCF

	if rig.clipboard then
		rig.clipboard.Transparency = if mode == "clipboard" then 0 else 1
	end

	local s = rig.scale
	local legSwing = if (mode == "walk" and isMoving) then math.sin(walkPhase) * 0.55 else 0
	local armSwing = if (mode == "walk" and isMoving) then math.sin(walkPhase) * 0.40 else 0
	local headYaw = if not isMoving then math.sin(nowSec * 0.8) * 0.09 else 0

	for i = 1, #rig.parts do
		local part = rig.parts[i]
		local orig = rig.origOffsets[i]
		local role = rig.partRoles[i]
		local localCF = orig

		if mode == "seated" then
			if role == "legL" or role == "legR" then
				localCF = pivotAroundX(orig, 0.48 * s, 1.32)
			elseif role == "armL" then
				local tap = math.max(0, math.sin(nowSec * 7.0)) * 0.09
				localCF = pivotAroundX(orig, 0.70 * s, 0.95 + tap)
			elseif role == "armR" then
				local tap = math.max(0, math.sin(nowSec * 7.0 + 2.1)) * 0.09
				localCF = pivotAroundX(orig, 0.70 * s, 0.95 + tap)
			elseif role == "torso" then
				localCF = pivotAroundX(orig, 0.48 * s, -0.14)
			elseif role == "head" then
				localCF = pivotAroundX(orig, 0.88 * s, -0.18) * CFrame.Angles(0, headYaw, 0)
			end
		elseif mode == "clipboard" then
			if role == "armL" then
				localCF = pivotAroundX(orig, 0.68 * s, 0.85)
			elseif role == "armR" then
				local scribble = math.sin(nowSec * 14.0) * 0.14
				localCF = pivotAroundX(orig, 0.68 * s, 0.92 + scribble)
			elseif role == "head" then
				localCF = pivotAroundX(orig, 0.88 * s, -0.25)
			end
		else
			-- Standing / Walking
			if role == "legL" then
				localCF = pivotAroundX(orig, 0.45 * s, legSwing)
			elseif role == "legR" then
				localCF = pivotAroundX(orig, 0.45 * s, -legSwing)
			elseif role == "armL" then
				localCF = pivotAroundX(orig, 0.65 * s, -armSwing)
			elseif role == "armR" then
				localCF = pivotAroundX(orig, 0.65 * s, armSwing)
			elseif role == "head" and not isMoving then
				localCF = orig * CFrame.Angles(0, headYaw, 0)
			end
		end

		part.CFrame = rootCF * localCF
	end
end

return table.freeze(BearModelFactory)
