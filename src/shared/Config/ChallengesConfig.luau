--!strict
--[[
	ChallengesConfig.luau
	Deterministic UTC Daily Shift Challenges, Weekly Overtime Contracts, and
	Roblox BadgeService Achievement Milestones (with 1-time Paycheck $ grants).
	- Replace `badgeId = 0` with published Roblox Badge IDs before public launch;
	  ChallengeBadgeService automatically calls `BadgeService:AwardBadge` whenever `badgeId > 0`!
]]

export type StatKey =
	"escape_shifts"
	| "ghost_escapes"
	| "gold_medals"
	| "first_place"
	| "blackout_escapes"
	| "throw_hits"
	| "lures_triggered"
	| "blinds_toggled"
	| "credited_sabotages"
	| "blindsided_rivals"

export type ChallengeDef = {
	id: string,
	cadence: "daily" | "weekly",
	statKey: StatKey,
	target: number,
	rewardBucks: number,
	previewHex: string,
	nameEn: string,
	nameZh: string,
	descEn: string,
	descZh: string,
}

export type BadgeDef = {
	id: string,
	badgeId: number, -- Set published Roblox Badge ID here (0 = Studio/In-Game Milestone mode)
	bonusBucks: number,
	previewHex: string,
	nameEn: string,
	nameZh: string,
	descEn: string,
	descZh: string,
}

local DAILY_POOL: { ChallengeDef } = {
	{
		id = "d_punctual_2",
		cadence = "daily",
		statKey = "escape_shifts",
		target = 2,
		rewardBucks = 120,
		previewHex = "#3DBA6A",
		nameEn = "Punctual Clock-Out",
		nameZh = "準時收工達人",
		descEn = "Escape the office 2 times before overtime cutoff.",
		descZh = "喺截龍前成功逃出辦公室 2 次。",
	},
	{
		id = "d_ghost_1",
		cadence = "daily",
		statKey = "ghost_escapes",
		target = 1,
		rewardBucks = 160,
		previewHex = "#5EC8FF",
		nameEn = "Invisible Intern",
		nameZh = "隱形實習生",
		descEn = "Escape a shift with 0 NPC sightings.",
		descZh = "零被發現之下完美逃出 1 場。",
	},
	{
		id = "d_throw_2",
		cadence = "daily",
		statKey = "throw_hits",
		target = 2,
		rewardBucks = 140,
		previewHex = "#FF9F1A",
		nameEn = "Pantry Projectile",
		nameZh = "茶水間神射手",
		descEn = "Hit rival coworkers 2 times with Mugs, Cans, or Staplers.",
		descZh = "用咖啡杯、汽水罐或釘書機擊中對手 2 次。",
	},
	{
		id = "d_lures_3",
		cadence = "daily",
		statKey = "lures_triggered",
		target = 3,
		rewardBucks = 115,
		previewHex = "#FFE14A",
		nameEn = "False Alarm",
		nameZh = "聲東擊西",
		descEn = "Trigger 3 office distractions (Copier, Microwave, or Phones).",
		descZh = "觸發 3 次辦公室聲響陷阱（影印機、微波爐或電話）。",
	},
	{
		id = "d_gold_1",
		cadence = "daily",
		statKey = "gold_medals",
		target = 1,
		rewardBucks = 180,
		previewHex = "#FFD700",
		nameEn = "Gold Timecard",
		nameZh = "金牌打卡速度",
		descEn = "Beat the Gold Medal par time on any shift.",
		descZh = "喺任何一日拎到金牌收工時間。",
	},
	{
		id = "d_blackout_1",
		cadence = "daily",
		statKey = "blackout_escapes",
		target = 1,
		rewardBucks = 150,
		previewHex = "#3B5BDB",
		nameEn = "Night-Vision Runner",
		nameZh = "摸黑閃人",
		descEn = "Escape during Friday Lights Out or an active Blackout.",
		descZh = "喺星期五停電或熄總掣期間成功收工。",
	},
	{
		id = "d_first_1",
		cadence = "daily",
		statKey = "first_place",
		target = 1,
		rewardBucks = 200,
		previewHex = "#FF5A4A",
		nameEn = "First in the Elevator",
		nameZh = "頭位搶入𨋢",
		descEn = "Finish 1st Place against rival coworkers.",
		descZh = "喺多人或 AI 同事競賽入面攞第 1 名。",
	},
	{
		id = "d_blinds_2",
		cadence = "daily",
		statKey = "blinds_toggled",
		target = 2,
		rewardBucks = 125,
		previewHex = "#9B5DE5",
		nameEn = "Venetian Tactician",
		nameZh = "百葉簾操盤手",
		descEn = "Close or sabotage-reopen the Boss's Blinds 2 times.",
		descZh = "拉低或陰濕拉開老細百葉簾 2 次。",
	},
}

local WEEKLY_POOL: { ChallengeDef } = {
	{
		id = "w_escapes_10",
		cadence = "weekly",
		statKey = "escape_shifts",
		target = 10,
		rewardBucks = 500,
		previewHex = "#2FA044",
		nameEn = "Workweek Survivor (Weekly)",
		nameZh = "每週收工王（週任）",
		descEn = "Escape 10 shifts across the week.",
		descZh = "本週累積成功收工逃出 10 場。",
	},
	{
		id = "w_sabotages_8",
		cadence = "weekly",
		statKey = "credited_sabotages",
		target = 8,
		rewardBucks = 550,
		previewHex = "#E07A3D",
		nameEn = "Chief Chaos Officer (Weekly)",
		nameZh = "首席整蠱總監（週任）",
		descEn = "Earn 8 credited rival sabotages across the week.",
		descZh = "本週累積成功陷害或擊中對手 8 次。",
	},
	{
		id = "w_ghosts_4",
		cadence = "weekly",
		statKey = "ghost_escapes",
		target = 4,
		rewardBucks = 600,
		previewHex = "#00B4D8",
		nameEn = "Phantom Consultant (Weekly)",
		nameZh = "神出鬼沒顧問（週任）",
		descEn = "Complete 4 shifts with 0 NPC sightings.",
		descZh = "本週累積完成 4 場零被發現完美潛行。",
	},
	{
		id = "w_wins_4",
		cadence = "weekly",
		statKey = "first_place",
		target = 4,
		rewardBucks = 650,
		previewHex = "#FFD700",
		nameEn = "Executive Elevator VIP (Weekly)",
		nameZh = "電梯頭等常客（週任）",
		descEn = "Win 1st Place in 4 shifts across the week.",
		descZh = "本週累積奪得 4 場第 1 名頭位收工。",
	},
}

local BADGES: { BadgeDef } = {
	{
		id = "badge_first_clockout",
		badgeId = 0,
		bonusBucks = 100,
		previewHex = "#3DBA6A",
		nameEn = "18:00 Sharp!",
		nameZh = "準時六點收工！",
		descEn = "Escaped your very first shift before overtime.",
		descZh = "完成人生第一次準時六點閃人。",
	},
	{
		id = "badge_ghost_shift",
		badgeId = 0,
		bonusBucks = 150,
		previewHex = "#5EC8FF",
		nameEn = "Ghost of 18:00",
		nameZh = "隱形收工王",
		descEn = "Escaped a shift with 0 sightings by the Boss or coworkers.",
		descZh = "全場零被發現之下瀟灑離開辦公室。",
	},
	{
		id = "badge_friday_survivor",
		badgeId = 0,
		bonusBucks = 175,
		previewHex = "#3B5BDB",
		nameEn = "TGIF: Lights Out",
		nameZh = "捱過星期五停電",
		descEn = "Escaped Friday's sudden office blackout!",
		descZh = "喺星期五全層停電之下成功鎖櫃閃人！",
	},
	{
		id = "badge_first_win",
		badgeId = 0,
		bonusBucks = 200,
		previewHex = "#FFD700",
		nameEn = "First in the Elevator",
		nameZh = "頭位入𨋢",
		descEn = "Won 1st Place in a competitive office race!",
		descZh = "喺辦公室收工大戰勇奪第 1 名！",
	},
	{
		id = "badge_blindsided",
		badgeId = 0,
		bonusBucks = 150,
		previewHex = "#FF5A4A",
		nameEn = "Office Menace",
		nameZh = "辦公室二五仔",
		descEn = "Blindsided a rival in front of the Boss or landed 2+ sabotages in one shift!",
		descZh = "拉開百葉簾出賣同事，或單場成功整蠱對手 2 次以上！",
	},
	{
		id = "badge_gold_rush",
		badgeId = 0,
		bonusBucks = 175,
		previewHex = "#F0B429",
		nameEn = "Gold Timecard",
		nameZh = "金牌打卡王",
		descEn = "Clocked out faster than the Gold Medal par time!",
		descZh = "以超越金牌標準嘅極速打卡閃人！",
	},
	{
		id = "badge_photo_finish",
		badgeId = 0,
		bonusBucks = 150,
		previewHex = "#9B5DE5",
		nameEn = "Hold the Door!",
		nameZh = "夾硬衝入尾班𨋢！",
		descEn = "Escaped within 3.0 seconds of the final cutoff!",
		descZh = "喺最後 3 秒極限壓線衝入電梯！",
	},
	{
		id = "badge_week_master",
		badgeId = 0,
		bonusBucks = 400,
		previewHex = "#FF4D8D",
		nameEn = "5-Day Workweek Master",
		nameZh = "五天工作制大師",
		descEn = "Recorded an official clock-out escape on Monday, Tuesday, Wednesday, Thursday, AND Friday!",
		descZh = "星期一至星期五全部五日都有成功收工紀錄！",
	},
}

local CHALLENGE_BY_ID: { [string]: ChallengeDef } = {}
for _, c in ipairs(DAILY_POOL) do
	CHALLENGE_BY_ID[c.id] = c
end
for _, c in ipairs(WEEKLY_POOL) do
	CHALLENGE_BY_ID[c.id] = c
end

local BADGE_BY_ID: { [string]: BadgeDef } = {}
for _, b in ipairs(BADGES) do
	BADGE_BY_ID[b.id] = b
end

local ChallengesConfig = {
	DailyCount = 3,
	WeeklyCount = 2,
	DailyPool = DAILY_POOL,
	WeeklyPool = WEEKLY_POOL,
	ChallengeById = CHALLENGE_BY_ID,
	Badges = BADGES,
	BadgeById = BADGE_BY_ID,
}

function ChallengesConfig.getDayBucket(unixSec: number?): number
	return math.floor((unixSec or os.time()) / 86400)
end

function ChallengesConfig.getWeekBucket(unixSec: number?): number
	return math.floor((unixSec or os.time()) / 604800)
end

function ChallengesConfig.getActiveDailyChallenges(dayBucket: number): { ChallengeDef }
	local poolSize = #DAILY_POOL
	local out: { ChallengeDef } = {}
	-- Deterministic coprime step (3) guarantees 3 distinct challenges every UTC day!
	local startIdx = (dayBucket * 3) % poolSize
	for i = 0, ChallengesConfig.DailyCount - 1 do
		local idx = ((startIdx + i * 3) % poolSize) + 1
		table.insert(out, DAILY_POOL[idx])
	end
	return out
end

function ChallengesConfig.getActiveWeeklyChallenges(weekBucket: number): { ChallengeDef }
	local poolSize = #WEEKLY_POOL
	local out: { ChallengeDef } = {}
	local startIdx = (weekBucket * 2) % poolSize
	for i = 0, ChallengesConfig.WeeklyCount - 1 do
		local idx = ((startIdx + i) % poolSize) + 1
		table.insert(out, WEEKLY_POOL[idx])
	end
	return out
end

return table.freeze(ChallengesConfig)
