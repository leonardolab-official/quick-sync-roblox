--[[
	Run8BotSoakTest.commandbar.luau
	===========================================================================
	PASTE-AND-RUN ROBLOX STUDIO 8-BOT STRESS, BALANCE & SABOTAGE SOAK RUNNER
	===========================================================================
	How to run:
	1. Sync Rojo (`rojo serve default.project.json`).
	2. Press **Run (F8)** (headless server-only mode!) OR **Play (F5)** in Roblox Studio.
	3. Make sure your Command Bar context is set to **Server** (or Run F8 mode),
	   paste this script into the **Command Bar**, and press `Enter`!

	- Spawns up to 8 autonomous bots (`Speedrunner`, `Ghost`, `Saboteur`, `Panicker`)
	  filling all remaining North Bullpen race seats.
	- Cycles Monday -> Friday (+ Chaos Mutators) with fast 1.5s intermissions.
	- Prints per-shift Escape %, Gold vs. Median clock-out times, Detentions,
	  Thrown Mug/Can/Stapler hits, Exit Vestibule saves, 10Hz Anti-Teleport false-positive
	  strike count (`target = 0`), and average Bot CPU `ms/frame`!
	- Paste & run a SECOND time while active to print the cumulative table & stop soak mode!
]]

local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")

if not RunService:IsRunning() then
	warn("[QuickSync SoakTest] Please start Studio in Run (F8) or Play (F5) mode before running the 8-Bot Soak Test!")
	return
end

if not RunService:IsServer() then
	warn("[QuickSync SoakTest] Switch Studio's Client/Server toggle to SERVER before running this Command Bar script!")
	return
end

local serverRoot = ServerScriptService:FindFirstChild("Server")
local services = if serverRoot then serverRoot:FindFirstChild("Services") else nil
local botMod = if services then services:FindFirstChild("BotRunnerService") else nil

if not (botMod and botMod:IsA("ModuleScript")) then
	warn("[QuickSync SoakTest] ServerScriptService.Server.Services.BotRunnerService not found — make sure Rojo is connected!")
	return
end

local BotRunnerService = require(botMod)

if BotRunnerService.isSoakModeActive() then
	BotRunnerService.printSoakReport()
	BotRunnerService.stopSoakTest()
else
	BotRunnerService.startSoakTest({
		targetTotal = 8,
		fastIntermission = true,
		printEveryShift = true,
	})
end
