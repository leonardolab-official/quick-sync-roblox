--!strict
--[[
	ShopConfig.luau
	Direct-purchase Paycheck Bucks Cosmetics Catalog (Zero P2W, Zero Paid Random Lootboxes),
	North Bullpen Cubicle Decor specs, Office Emote Wheel items, and Robux Gamepass definitions.
]]

export type ShopCategory = "ties" | "throwables" | "cubicle" | "victory"

export type ShopItemDef = {
	id: string,
	category: ShopCategory,
	nameEn: string,
	nameZh: string,
	descEn: string,
	descZh: string,
	priceBucks: number,
	previewHex: string,
	requiresPassId: string?,
}

export type GamepassDef = {
	id: string,
	gamePassId: number, -- Replace 0 with published Roblox GamePass ID before public release
	nameEn: string,
	nameZh: string,
	descEn: string,
	descZh: string,
	previewHex: string,
}

export type EmoteDef = {
	id: string,
	animKey: string,
	nameEn: string,
	nameZh: string,
	requiresPass: boolean,
}

local ITEMS: { ShopItemDef } = {
	-- 1. Office Ties & Dress Overlays
	{
		id = "tie_classic_navy",
		category = "ties",
		nameEn = "Classic Navy Tie",
		nameZh = "經典深藍領呔",
		descEn = "Standard-issue 1998 cubicle neckwear.",
		descZh = "90 年代標準返工領呔。",
		priceBucks = 0,
		previewHex = "#1A3A6B",
	},
	{
		id = "tie_crimson_power",
		category = "ties",
		nameEn = "Power Red Tie",
		nameZh = "霸氣紅領呔",
		descEn = "Look busy while sprinting for the elevator.",
		descZh = "衝去搭𨋢都要夠霸氣。",
		priceBucks = 150,
		previewHex = "#C81E1E",
	},
	{
		id = "tie_win95_teal",
		category = "ties",
		nameEn = "Win95 Desktop Teal",
		nameZh = "Win95 桌面青色呔",
		descEn = "Matches your crashed workstation background.",
		descZh = "同你部死機電腦桌面完美襯色。",
		priceBucks = 220,
		previewHex = "#008080",
	},
	{
		id = "tie_postit_gold",
		category = "ties",
		nameEn = "Post-It Gold Tie",
		nameZh = "便利貼金黃呔",
		descEn = "Bright yellow silk for punctual clock-outs.",
		descZh = "準時收工專用金黃領呔。",
		priceBucks = 350,
		previewHex = "#F0B429",
	},
	{
		id = "tie_boss_exec",
		category = "ties",
		nameEn = "Executive Obsidian Tie",
		nameZh = "高層黑金領呔",
		descEn = "Boardroom prestige (Free with VIP Executive Pass!).",
		descZh = "董事局氣派（VIP 高層通行證免費解鎖）。",
		priceBucks = 600,
		previewHex = "#181412",
		requiresPassId = "vip_executive",
	},

	-- 2. Throwable Sabotage Skins
	{
		id = "skin_default",
		category = "throwables",
		nameEn = "Standard Pantry Issue",
		nameZh = "標準茶水間款式",
		descEn = "Classic ceramic mug, red soda, blue stapler.",
		descZh = "經典白瓷杯、紅汽水罐、藍釘書機。",
		priceBucks = 0,
		previewHex = "#F7F5EE",
	},
	{
		id = "skin_golden_mug",
		category = "throwables",
		nameEn = "'#1 BOSS' Golden Mug",
		nameZh = "「世一老細」純金杯",
		descEn = "Turns every thrown item into gleaming 24K gold!",
		descZh = "掟出去嘅暗器變成閃令令純金色！",
		priceBucks = 300,
		previewHex = "#FFD700",
	},
	{
		id = "skin_energy_can",
		category = "throwables",
		nameEn = "Hyper-Fizz Neon Can",
		nameZh = "螢光特飲能量罐",
		descEn = "Electric cyan projectile with high-vis splash.",
		descZh = "超搶眼螢光藍綠色飛罐！",
		priceBucks = 280,
		previewHex = "#00F5D4",
	},
	{
		id = "skin_red_stapler",
		category = "throwables",
		nameEn = "Crimson Swingline Skin",
		nameZh = "傳奇紅色釘書機",
		descEn = "Excuse me, I believe you have my stapler.",
		descZh = "唔好意思，呢部紅色釘書機係我㗎。",
		priceBucks = 320,
		previewHex = "#D62828",
	},
	{
		id = "skin_rubber_chicken",
		category = "throwables",
		nameEn = "Squeaky Rubber Chicken",
		nameZh = "慘叫黃色橡膠雞",
		descEn = "Bright party-yellow projectile of pure disrespect.",
		descZh = "充滿嘲諷感嘅黃色慘叫雞塗裝！",
		priceBucks = 500,
		previewHex = "#FFBE0B",
	},

	-- 3. My Cubicle Desk Decor (spawned on your assigned North Bullpen desk!)
	{
		id = "decor_none",
		category = "cubicle",
		nameEn = "Minimalist Desk",
		nameZh = "乾淨吉枱",
		descEn = "Nothing left behind—ready to leave at 18:00:00.",
		descZh = "枱面清晒，隨時準備六點閃人。",
		priceBucks = 0,
		previewHex = "#C4A16A",
	},
	{
		id = "decor_bonsai",
		category = "cubicle",
		nameEn = "Zen Desk Bonsai",
		nameZh = "佛系辦公盆栽",
		descEn = "Calming green bonsai pot beside your CRT monitor.",
		descZh = "擺喺電腦隔離嘅佛系減壓小盆栽。",
		priceBucks = 200,
		previewHex = "#3D7D42",
	},
	{
		id = "decor_lava_lamp",
		category = "cubicle",
		nameEn = "90s Neon Lava Lamp",
		nameZh = "90年代霓虹熔岩燈",
		descEn = "Glowing retro magenta lava lamp on your desk.",
		descZh = "喺你張辦公枱發光嘅復古霓虹熔岩燈。",
		priceBucks = 350,
		previewHex = "#FF4D8D",
	},
	{
		id = "decor_gold_trophy",
		category = "cubicle",
		nameEn = "Punctuality Trophy",
		nameZh = "準時收工金獎盃",
		descEn = "Gleaming gold cup showing everyone who leaves first.",
		descZh = "閃令令金獎盃，威畀全場同事睇。",
		priceBucks = 500,
		previewHex = "#FFE14A",
	},
	{
		id = "decor_dual_crt",
		category = "cubicle",
		nameEn = "Dual CRT + Sticky Wall",
		nameZh = "雙螢幕＋爆滿便利貼",
		descEn = "Extra CRT monitor plastered in urgent yellow notes.",
		descZh = "雙 CRT 螢幕貼滿黃色催命便利貼。",
		priceBucks = 650,
		previewHex = "#5EC8FF",
	},

	-- 4. Podium & Exit Victory Animations
	{
		id = "vic_wave",
		category = "victory",
		nameEn = "Clock-Out Wave",
		nameZh = "揮手講拜拜",
		descEn = "Cheerful 'See you tomorrow!' wave on the podium.",
		descZh = "企喺頒獎台開心揮手講聽日見！",
		priceBucks = 0,
		previewHex = "#7ED321",
	},
	{
		id = "vic_briefcase_spin",
		category = "victory",
		nameEn = "Executive Power Pose",
		nameZh = "收工勝利姿勢",
		descEn = "Triumphant arms-up victory spin on the pedestal.",
		descZh = "雙手高舉轉圈慶祝準時放工！",
		priceBucks = 250,
		previewHex = "#5B8DEF",
	},
	{
		id = "vic_moonwalk",
		category = "victory",
		nameEn = "18:00 Glide Step",
		nameZh = "六點太空漫步",
		descEn = "Smooth retro footwork while rivals work overtime.",
		descZh = "對手 OT 緊，你喺頒獎台絲滑漫步。",
		priceBucks = 450,
		previewHex = "#9B5DE5",
	},
	{
		id = "vic_disco_dance",
		category = "victory",
		nameEn = "Friday Fever Dance",
		nameZh = "星期五狂熱舞步",
		descEn = "Full R15 party dance on the Elevator Podium!",
		descZh = "電梯大堂頒獎台全場熱舞！",
		priceBucks = 550,
		previewHex = "#FF5A4A",
	},
}

local GAMEPASSES: { GamepassDef } = {
	{
		id = "vip_executive",
		gamePassId = 0, -- Set published Robux GamePass ID here
		nameEn = "VIP Executive Pass",
		nameZh = "VIP 高層通行證",
		descEn = "2x Paycheck Bucks every shift + Obsidian Executive Tie + [VIP] Tag!",
		descZh = "每場雙倍人工 + 免費解鎖黑金高層領呔 + [VIP] 名牌！",
		previewHex = "#FFE14A",
	},
	{
		id = "emote_wheel",
		gamePassId = 0,
		nameEn = "Office Emote Pack",
		nameZh = "扮工表情動作包",
		descEn = "Unlocks all 4 comedy Lobby/Podium Office Emotes ([G] key)!",
		descZh = "解鎖全部 4 款搞笑扮工動作（按 [G] 即時做）！",
		previewHex = "#5EC8FF",
	},
	{
		id = "chaos_menu",
		gamePassId = 0,
		nameEn = "Chaos Mutator Host",
		nameZh = "混亂模式主持證",
		descEn = "Queue custom Chaos Mutators (Triple Boss, Mug Mayhem, Midnight OT)! Free for Private Server Owners.",
		descZh = "自選下一場混亂模式（三老細圍捕、無限飛杯）！私人伺服器房主免費享有。",
		previewHex = "#FF5A4A",
	},
}

local EMOTES: { EmoteDef } = {
	{
		id = "fake_typing",
		animKey = "emote_fake_typing",
		nameEn = "Fake Typing",
		nameZh = "瘋狂扮打字",
		requiresPass = false, -- 1 free starter emote for everyone!
	},
	{
		id = "check_watch",
		animKey = "emote_check_watch",
		nameEn = "Check Watch (17:59!)",
		nameZh = "睇錶等六點",
		requiresPass = true,
	},
	{
		id = "coffee_sip",
		animKey = "emote_coffee_sip",
		nameEn = "Sip Pantry Coffee",
		nameZh = "嘆返杯熱啡",
		requiresPass = true,
	},
	{
		id = "panic_sweat",
		animKey = "emote_panic_sweat",
		nameEn = "Overtime Panic!",
		nameZh = "OT 崩潰抱頭",
		requiresPass = true,
	},
}

local DEFAULTS = {
	tieId = "tie_classic_navy",
	throwableSkinId = "skin_default",
	cubicleDecorId = "decor_none",
	victoryId = "vic_wave",
}

local ITEM_BY_ID: { [string]: ShopItemDef } = {}
for _, item in ipairs(ITEMS) do
	ITEM_BY_ID[item.id] = item
end

local PASS_BY_ID: { [string]: GamepassDef } = {}
for _, gp in ipairs(GAMEPASSES) do
	PASS_BY_ID[gp.id] = gp
end

local EMOTE_BY_ID: { [string]: EmoteDef } = {}
for _, em in ipairs(EMOTES) do
	EMOTE_BY_ID[em.id] = em
end

local ShopConfig = {
	AllowStudioFreePassTest = true, -- Lets developers test Gamepasses with 1 click in Roblox Studio when gamePassId == 0
	Defaults = DEFAULTS,
	Items = ITEMS,
	ItemById = ITEM_BY_ID,
	Gamepasses = GAMEPASSES,
	PassById = PASS_BY_ID,
	Emotes = EMOTES,
	EmoteById = EMOTE_BY_ID,
}

return table.freeze(ShopConfig)
