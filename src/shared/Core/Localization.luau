--!strict
--[[
	Localization.luau
	Bilingual EN + HK Cantonese (zh-HK) localization table for Quick Sync? (Roblox).
	Preserves the exact comedic voice of quick-sync.html while adding multiplayer
	race, Cubicle Detention, and Full Party Chaos callouts (DisplayName-safe).
]]

local LocalizationService = game:GetService("LocalizationService")

export type LocaleCode = "en" | "zh-HK"

local STRINGS = {
	["en"] = {
		gameTitle = "Quick Sync?",
		reachExit = "Escape via South Glass Exit",
		holdingPrefix = "Holding: ",
		actUse = "USE",
		actPickUp = "PICK UP",
		actThrow = "THROW",
		actMash = "NOD POLITELY!",

		stealth = {
			normal = "SAFE",
			searching = "SEARCHING",
			spotted = "SPOTTED!",
			caught = "QUICK SYNCED!",
			shielded = "GRACE SHIELD",
		},

		phase = {
			Intermission = "BREAK ROOM — STEP ON A PAD OR CLICK [▶ START]",
			Voting = "STEP ON A PAD TO PICK NEXT SHIFT!",
			SeatedIntro = "17:59 — GET READY TO CLOCK OUT...",
			Racing = "18:00 — SLIP OUT OF THE OFFICE!",
			Podium = "SHIFT COMPLETE — ELEVATOR RESULTS",
			SoloTrial = "18:00 — SOLO SHIFT LIVE! DO TASK & EXIT TOP!",
		},

		ftue = {
			crouchHint = "SHIFT / TAP: CROUCH TO HIDE",
			taskDoneHint = "TASK DONE! SPRINT TO TOP EXIT!",
			throwHint = "CLICK / THROW TO STUN RIVALS!",
		},

		toasts = {
			shiftStart = "%s 18:00 — Finish your task & reach the top exit!",
			needTask = "Finish '%s' before leaving!",
			taskDone = "Task complete! Head for the South Glass Exit!",
			blindsClosed = "Blinds dropped! Boss glass blocked (12s).",
			blindsOpened = "%s yanked the Boss Blinds back OPEN!",
			copierLured = "Copier jammed — coworkers lured!",
			microLured = "Microwave DING — Pantry lured!",
			phoneLured = "Desk phone ringing — lure active!",
			toiletFlood = "WC overflowing! Slippery puddle expanding!",
			powerCut = "Breaker flipped! 10s Midnight Blackout!",
			powerRestored = "Lights restored!",
			detained = "CAUGHT! Back to your desk for a Quick Sync!",
			hrDetained = "HR caught you! Back to your desk for Policy Review!",
			adaExposed = "Ada announced %s! Boss incoming!",
			lastElevator = "%s ESCAPED 1ST! LAST ELEVATOR IN 25s!",
			overtimeWarn = "OVERTIME CUTOFF IN 15s — RUN!",
			soloJoiner = "New coworker joined! Multiplayer shift starts in 20s.",
			vestibuleSaved = "Exit Vestibule saved you from a stun!",
		},

		sabotage = {
			mugHit = "%s mugged %s — Boss alerted!",
			canHit = "%s splashed %s with sticky soda!",
			staplerHit = "%s bonked %s with a stapler!",
			blindsided = "%s BLINDSIDED %s in front of the Boss!",
			puddleSlip = "%s wiped out in %s's WC flood!",
			luredOnto = "%s lured %s onto %s!",
		},

		speech = {
			bossSpot = "Hey! Got a minute for a quick sync?",
			bossCatch = "Quick sync! Back to your desk!",
			bossClipboard = "Sent you a calendar invite!",
			hrCatch = "Quick policy refresher at your desk!",
			otherSpot = "Oh, hey! Perfect timing!",
			lost = "Swore they were right here...",
			noise = "What was that noise?!",
			shatter = "Who just broke a mug?!",
			copier = "Paper jam again?",
			microwave = "Something's burning in the Pantry...",
			phone = "Whose desk phone is ringing?",
			toilet = "Is the WC flooding?!",
			wetFloor = "Whoa—wet floor!",
			breaker = "Did the main breaker trip?",
			lightsBack = "Got the lights back on!",
			adaBye = "Good night! See you tomorrow!",
			adaAlert = "Heading out early today?!",
			trainerSpot = "Spotted! Press [SHIFT / CROUCH] behind the sofa!",
			trainerHide = "Nice crouch! Behind 3.4-stud cover = INVISIBLE!",
		},

		superlatives = {
			ghost = "Ghost of 18:00 (0 Sightings)",
			menace = "Office Menace (Top Saboteur)",
			bestFriend = "Boss's Best Friend (Most Synced)",
			photoFinish = "Photo Finish (<2s Left!)",
		},

		statusBars = {
			detention = "QUICK SYNC DETENTION — %.1fs (Task Progress Saved!)",
			socialHold = "COWORKER SMALL TALK — %.1fs (MASH SPACE / TAP!)",
			stunned = "DIZZY STUN — %.1fs",
			stickySlow = "STICKY SODA SHOES (65%% SPEED) — %.1fs",
			graceShield = "GRACE SHIELD (INVISIBLE & IMMUNE) — %.1fs",
		},

		ui = {
			crouch = "CROUCH",
			crouched = "CROUCHED",
			dropItem = "DROP [Q]",
			topView = "TOP VIEW",
			nextRacer = "NEXT RACER",
			practiceBear = "PRACTICE BEAR",
			lastElevatorClosing = "LAST ELEVATOR CLOSING: %.1fs!",
			podiumHeader = "%s — ELEVATOR RESULTS",
			nextShiftBtn = "▶ READY NEXT SHIFT (%d/%d)",
			nextShiftSolo = "▶ NEXT SHIFT NOW",
			escapedCounter = "OUT: %d/%d",
			shoppingPaused = "BREAK ROOM — SHOPPING (TIMER PAUSED)",
			afkOn = "AFK: ON",
			afkOff = "AFK: OFF",
			exitOpenBeacon = "▲ EXIT OPEN! CLOCK OUT HERE!",
			pcKeybinds = "[Shift/C] Crouch · [E] Use/Swap · [F/Click] Throw · [Q] Drop",
			dailyFirstBonus = "★ DAILY 1ST ESCAPE BONUS: +$%d!",
			itemDropped = "Dropped held item quietly.",
			howToTitle = "HOW TO PLAY — QUICK SYNC? (18:00 RACE)",
			howToBody = "1. COMPLETE YOUR TASK:\n   Follow the yellow arrow / minimap dot to your glowing desk task and press [E] or click the 3D prompt.\n\n2. HIDE & SABOTAGE RIVALS:\n   • [Shift / C] or [CROUCH]: Hide behind desks, sofas & planters (vision cones stop at cover!).\n   • [E / USE]: Trigger Copier, Microwave, Phones, WC Flood, 10s Blackout, or yank Boss Blinds!\n   • [Click / F / THROW]: Lob Coffee Mugs (summons Boss!), Soda Cans (sticky slow), or Staplers! Press [Q] to drop.\n\n3. ESCAPE AT THE TOP EXIT:\n   Sprint through the green South Glass Exit at the TOP of your screen before the 25s Last Elevator closes!",
		},
	},

	["zh-HK"] = {
		gameTitle = "好快，傾兩句?",
		reachExit = "衝出南面玻璃門收工",
		holdingPrefix = "拎住：",
		actUse = "互動",
		actPickUp = "執起",
		actThrow = "掟出",
		actMash = "瘋狂點頭敷衍！",

		stealth = {
			normal = "安全",
			searching = "起疑",
			spotted = "畀人見到！",
			caught = "中伏傾偈！",
			shielded = "無敵保護",
		},

		phase = {
			Intermission = "茶水間休息 — 企上投票格或按 [▶ 開波]",
			Voting = "企上投票格揀下一日！",
			SeatedIntro = "17:59 — 扮工倒數準備閃人...",
			Racing = "18:00 — 準時執嘢閃人！",
			Podium = "收工結算 — 電梯大堂榜",
			SoloTrial = "18:00 — 單人收工計時賽：做埋手尾衝出南門！",
		},

		ftue = {
			crouchHint = "按 SHIFT / 踎低匿喺枱後",
			taskDoneHint = "搞掂！快啲衝去上面出口！",
			throwHint = "撳掣掟嘢整暈對手！",
		},

		toasts = {
			shiftStart = "%s 18:00 — 做埋手尾即刻閃人！",
			needTask = "要完成「%s」先走得！",
			taskDone = "做晒手尾！快啲衝去南面玻璃門！",
			blindsClosed = "拉低百葉簾！老細睇唔到 12 秒。",
			blindsOpened = "%s 陰濕拉開返老細百葉簾！",
			copierLured = "影印機開咗 — 成功引開同事！",
			microLured = "微波爐叮一聲 — 引開茶水間同事！",
			phoneLured = "座枱電話響緊 — 引開人成功！",
			toiletFlood = "廁所水浸呀！地下滑到攤攤腰！",
			powerCut = "熄咗總掣！全層摸黑 10 秒！",
			powerRestored = "電力恢復！著返燈啦！",
			detained = "中伏！畀老細捉返位「傾兩句」！",
			hrDetained = "畀 HR 捉住重溫員工守則！",
			adaExposed = "前台 Ada 大聲叫住 %s！老細行緊過嚟！",
			lastElevator = "%s 頭位閃人！尾班𨋢仲有 25 秒關門！",
			overtimeWarn = "仲有 15 秒強制 OT 截龍 — 快跑！",
			soloJoiner = "有新同事入場！20 秒後開波多人競賽！",
			vestibuleSaved = "出口緩衝區幫你擋咗一下暗算！",
		},

		sabotage = {
			mugHit = "%s 一隻咖啡杯掟暈 %s — 老細殺到！",
			canHit = "%s 用汽水罐整到 %s 黐立立慢晒！",
			staplerHit = "%s 一部釘書機掟暈 %s！",
			blindsided = "%s 突然拉簾出賣 %s 畀老細睇住！",
			puddleSlip = "%s 喺 %s 整爆嘅廁所水度跣低！",
			luredOnto = "%s 成功引咗 %s 去捉 %s！",
		},

		speech = {
			bossSpot = "喂！好快，傾兩句？",
			bossCatch = "好快傾兩句！返埋位先！",
			bossClipboard = "Send 咗 Calendar Invite 畀你！",
			hrCatch = "返埋位睇睇份新通告先！",
			otherSpot = "呀，咁啱撞到你！",
			lost = "頭先明明見到佢喺度...",
			noise = "咩聲嚟㗎？！",
			shatter = "邊個打爛隻咖啡杯呀？！",
			copier = "部影印機又塞紙？",
			microwave = "茶水間好似燶燶哋喎...",
			phone = "邊個張枱電話響緊？",
			toilet = "洗手間係咪爆水喉呀？！",
			wetFloor = "喂呀，地下濕晒好滑！",
			breaker = "係咪跳咗總掣呀？",
			lightsBack = "開返盞大燈啦！",
			adaBye = "拜拜，聽日見！",
			adaAlert = "咦，今日咁早收工呀？！",
			trainerSpot = "見到你啦！按 [SHIFT / 踎低] 匿喺梳化後面！",
			trainerHide = "踎得好！匿喺矮掩體後面就完全睇你唔到！",
		},

		superlatives = {
			ghost = "隱形收工王 (零被發現)",
			menace = "辦公室二五仔 (陷害最多人)",
			bestFriend = "老細愛將 (被捉傾偈最多)",
			photoFinish = "壓線入𨋢 (<2秒極限逃脫)",
		},

		statusBars = {
			detention = "老細捉住傾偈 — %.1f秒（任務進度已保留！）",
			socialHold = "同事捉住吹水 — %.1f秒（狂撳空白鍵／點頭！）",
			stunned = "頭暈失平衡 — %.1f秒",
			stickySlow = "汽水黐腳減速 (65%% 速度) — %.1f秒",
			graceShield = "無敵保護罩（隱形免暈）— %.1f秒",
		},

		ui = {
			crouch = "踎低",
			crouched = "已踎低",
			dropItem = "放低 [Q]",
			topView = "全層俯視",
			nextRacer = "切換對手",
			practiceBear = "潛行練習",
			lastElevatorClosing = "尾班𨋢關門倒數：%.1f秒！",
			podiumHeader = "%s — 電梯大堂結算榜",
			nextShiftBtn = "▶ 準備下一場 (%d/%d)",
			nextShiftSolo = "▶ 立即下一場",
			escapedCounter = "已閃: %d/%d",
			shoppingPaused = "茶水間 — 選購裝備中（倒數暫停）",
			afkOn = "暫離: 開",
			afkOff = "暫離: 關",
			exitOpenBeacon = "▲ 出口已開！快衝出玻璃門！",
			pcKeybinds = "[Shift/C] 踎低 · [E] 互動/換物 · [F/左鍵] 掟出 · [Q] 放低",
			dailyFirstBonus = "★ 今日首場準時收工獎金：+$%d！",
			itemDropped = "已靜靜放低手上物品。",
			howToTitle = "玩法指南 — 好快，傾兩句？ (18:00 閃人競賽)",
			howToBody = "1. 完成收工手尾：\n   跟住黃色箭嘴／小地圖橙點去發光任務位，按 [E] 或直接點擊 3D 提示完成手尾。\n\n2. 潛行匿藏＋整蠱對手：\n   • [Shift / C] 或 [踎低]：匿喺辦公枱、梳化及花槽後面（視線扇形會被矮掩體擋住！）。\n   • [E / 互動]：開影印機、微波爐、電話引開人，整爆廁所水、熄總掣停電 10 秒，或拉開老細百葉簾出賣對手！\n   • [左鍵 / F / 掟出]：飛出熱咖啡杯（引老細殺到！）、汽水罐（黐腳減速）或釘書機！按 [Q] 可靜靜放低。\n\n3. 衝出畫面頂部玻璃門：\n   完成手尾後即衝去上方綠色南面玻璃門，頭位出門後尾班𨋢 25 秒關門！",
		},
	},
}

local Localization = {}

function Localization.detectLocale(localeId: string?): LocaleCode
	local raw = string.lower(localeId or LocalizationService.RobloxLocaleId or "en")
	if string.sub(raw, 1, 2) == "zh" then
		return "zh-HK"
	end
	return "en"
end

function Localization.getTable(locale: LocaleCode?)
	local code: LocaleCode = locale or Localization.detectLocale(nil)
	return STRINGS[code] or STRINGS["en"]
end

function Localization.format(template: string, ...: any): string
	local ok, formatted = pcall(string.format, template, ...)
	if ok then
		return formatted
	end
	return template
end

return table.freeze(Localization)
