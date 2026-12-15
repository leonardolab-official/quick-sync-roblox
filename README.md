# Quick Sync? — Roblox Multiplayer Starter Repo (v4.0 Complete Studio & Live-Ops Spec)

A **2–8 Active Racer** (`Place.MaxPlayers = 10` with 2 priority-rotating spectator slots) competitive stealth & Full Party Chaos time-race adapted from `quick-sync.html` according to the Production-Ready Blueprint—including **Automated 8-Player Server Bot Runners & Soak Harness**, **Daily/Weekly Shift Challenges & `BadgeService` Achievements**, **Curated `SoundService` 3D Spatial Audio**, **Custom 3D Retro-90s Office Furniture & Prop Assemblies + Studio Graybox Converter**, **Hybrid R15 Animations**, **Win95 Cosmetics/Cubicle/Gamepass Shop**, **Live Break Room CRT Leaderboard**, and **`AnalyticsService` Telemetry**.

---

## Repository Structure

```text
quick-sync-roblox/
├── default.project.json                           # Rojo v7+ project file (maps src/, ShadowMap, No-Jump, No-ShiftLock)
├── rokit.toml / stylua.toml / selene.toml         # Standard Roblox toolchain manifests
├── tools/
│   ├── BuildOfficeGraybox.commandbar.luau         # Paste-and-run Studio map builder (raw graybox OR full 3D, Ctrl+Z undo)
│   ├── ConvertGrayboxTo3DMeshes.commandbar.luau   # Paste-and-run Studio Graybox -> 3D Furniture & Prop Converter (Ctrl+Z undo)
│   └── Run8BotSoakTest.commandbar.luau            # Paste-and-run Studio 8-Bot Stress, Balance & Anti-TP Soak Launcher/Stopper
└── src/
    ├── shared/                                    # -> ReplicatedStorage.Shared
    │   ├── Config/
    │   │   ├── GameConfig.luau                    # Speeds, 4.3s Detention, 0.22s grace, 0.42s throw arcs, 4s i-frames
    │   │   ├── OfficeLayoutConfig.luau            # 132x88 office + widened doors + 8 balanced seats + Break Room Lobby
    │   │   ├── LevelsConfig.luau                  # Mon-Fri days, multi-station personal objectives, 90/120s hard caps, 5 Mutators
    │   │   ├── CastConfig.luau                    # Boss, Coworkers, HR Manager (6-8P), & Lobby Training Bear
    │   │   ├── PropsConfig.luau                   # 9 fixed props & 8 dynamic-scaled respawning throwables
    │   │   ├── AudioConfig.luau                   # Curated SoundService buses, 3D rolloffs, EQ profiles & prop cadences
    │   │   ├── AnimationConfig.luau               # R15 state, Victory & Emote registry (rbxassetid override + procedural default)
    │   │   ├── ShopConfig.luau                    # Direct-purchase Ties, Throw Skins, 3D Cubicle Decor, Victory & 3 Gamepasses
    │   │   └── ChallengesConfig.luau              # UTC rotating Daily Shift Challenges, Weekly Contracts & 8 BadgeService defs
    │   └── Core/
    │       ├── VisionMath.luau                    # Shared 2D AABB raycast & stance-clipped LOS
    │       ├── MapSolids.luau                     # Dynamic AABB extractor from tagged Studio parts (+ fallback)
    │       ├── InteractPriority.luau              # Decoupled 4-tier interact priority & throw landing solver
    │       ├── BearModelFactory.luau              # Procedural 3D Blocky Office Bear builder, animator & Clippy balloons
    │       ├── OfficePropFactory.luau             # 20+ Custom 3D Retro-90s Furniture/Prop builders + Graybox Converter engine
    │       ├── Localization.luau                  # Bilingual EN + zh-HK (Cantonese) strings (DisplayName-safe)
    │       └── Remotes.luau                       # Reliable/Unreliable registry + 10-byte binary `buffer` NPC codec
    ├── server/                                    # -> ServerScriptService.Server
    │   ├── Main.server.luau                       # Server bootstrapper & validated RemoteEvent router
    │   └── Services/
    │       ├── OfficeMapGenerator.luau            # Builds Workspace.OfficeMap & BreakRoomLobby (+ 3D Furniture conversion)
    │       ├── AvatarDressService.luau            # Blocky R15 limb/scale normalization, >4.5-stud wing filter, Lanyard+Tie
    │       ├── NavGrid.luau                       # Binary min-heap 2D A* pathfinder + string-pull smoothing (<1ms/tick)
    │       ├── ObjectiveService.luau              # <= ±4% balanced station solver, unified human+bot mobility, 10Hz Anti-TP, Exit
    │       ├── SabotageService.luau               # Throw arcs + Skins, 3.8-stud splash PvP, 3D Blinds slats, WC flood, Vestibule
    │       ├── AIService.luau                     # 15Hz multi-target AI, 0.22s grace, Cubicle Detention, Social Hold
    │       ├── BotRunnerService.luau              # Up to 8 3D AI Employee Bot Racers (4 archetypes) + Balance/Anti-TP Soak Reporter
    │       ├── TelemetryService.luau              # pcall-safe AnalyticsService FTUE, Detention-Quit, Economy & Balance funnels
    │       ├── LeaderboardService.luau            # OrderedDataStore + instant session Break Room green-phosphor CRT wall board
    │       ├── DataService.luau                   # v4 DataStore profile (cosmetics, VIP/Friend bonuses, Badges & UTC Challenges)
    │       ├── ChallengeBadgeService.luau         # UTC Daily/Weekly challenge tracker, Paycheck claims & BadgeService awards
    │       ├── ShopService.luau                   # Paycheck Store, MarketplaceService Passes (+ Studio test), 3D Cubicle Decor
    │       └── MatchManager.luau                  # MaxPlayers=10 + Bot-Fill loop, Vote Pads, Chaos Host, Hard Cap, 3D Podium
    └── client/                                    # -> StarterPlayer.StarterPlayerScripts.Client
        ├── ClientMain.client.luau                 # CoreGui cleanup, Challenge/Badge toast fanfare & client state sync
        └── Controllers/
            ├── ClientState.luau                   # Shared reactive client state store (+ Shop/Challenges/BotFill/Chaos state)
            ├── TacticalCameraController.luau      # Locked Exit=Up 52° Scriptable camera + 7.2-stud cutaway + human/bot spectating
            ├── NpcClientRenderer.luau             # 60 FPS Bear interpolation, 3D alert stingers, Doppler throw arcs & ripples
            ├── PlayerAnimationController.luau     # Multi-player R15 AnimationTrack + zero-error procedural Motor6D poses
            ├── VisionConeRenderer.luau            # 20Hz local-stance cones via pooled WedgeParts + workspace:BulkMoveTo()
            ├── AimPreviewController.luau          # 12-dot parabolic throw preview + 3.8-stud splash ring + mobile soft-lock
            ├── InputController.luau               # Decoupled Crouch (Shift/C), Use (E), Throw (LMB/F), Mash (Space)
            ├── HudController.luau                 # CoreUISafeInsets Win95 HUD, Flip Clock, Blueprint Minimap, FTUE GPS Beam
            ├── ShopHudController.luau             # Win95 PAYCHECK.EXE Store (8 tabs incl. Tasks, Badges & 8-Bot Fill) + Emote Wheel
            └── AudioLightingController.luau       # SoundService SoundGroups, 24-slot 3D emitter pool, dynamic EQ & Blackout
```

---

## Quick Start in Roblox Studio

### Option A: Rojo Sync (Full Playable Multiplayer Experience)
1. Install [Rojo v7.7.1+](https://rojo.space/) (`rokit install` or `aftman install` — verify `rojo --version` prints `7.7.1` to match the Creator Store Rojo Studio Plugin).
2. Start the Rojo dev server from this folder:
   ```bash
   rojo serve default.project.json
   ```
3. Open a new Baseplate in **Roblox Studio**, connect the **Rojo** plugin (`localhost:34872`), and set **Game Settings → Places → Max Players = `10`**.
4. *(Optional — Persist & Edit 3D Furniture or Graybox in Studio)*:
   - Paste [`tools/BuildOfficeGraybox.commandbar.luau`](./tools/BuildOfficeGraybox.commandbar.luau) into the **Studio Command Bar** (`CONVERT_TO_3D_MESHES = true` builds full 3D furniture immediately; set `false` if you want raw color-coded AABB graybox blocks first to tweak layout).
   - Anytime after adjusting graybox blocks in Studio, paste [`tools/ConvertGrayboxTo3DMeshes.commandbar.luau`](./tools/ConvertGrayboxTo3DMeshes.commandbar.luau) to convert every graybox block into its fitted 3D retro-90s furniture & prop assembly while keeping `QS_Solid` AABB colliders 100% intact (`Ctrl+Z` undoes in one keystroke!).
5. Press **Play (F5)** for instant **Solo Time Trial** (or toggle **`FILL 8 BOTS`** in `PAYCHECK.EXE → Chaos` to race 7 AI coworkers immediately!), or press **Run (F8)** and paste [`tools/Run8BotSoakTest.commandbar.luau`](./tools/Run8BotSoakTest.commandbar.luau) for hands-free 8-bot server stress & balance soak testing.

---

## Local Verification & Feature Notes

1. **Automated 8-Player Server Bot Runners & Soak Harness (`BotRunnerService.luau` + `tools/Run8BotSoakTest.commandbar.luau`):**
   - Spawns up to 8 visible 3D Blocky Office Employee Bot Rigs (`Workspace.QS_BotRacers`, `userId = -9001 .. -9008`) across 4 distinct behavioral archetypes (**Speedrunner**, **Ghost**, **Saboteur**, **Panicker**) that share the exact same `computeBalancedStationMap` objective solver, unified mobility modifiers, Bear vision/detention rules, Full Party Chaos sabotage/throw arcs, 3D Podium victory placement, and 10Hz Anti-Teleport audit as human players.
   - **1-Click In-Game Bot Fill:** Open **`PAYCHECK.EXE → Chaos`** (or the top-left **`CHAOS / AI`** button) in Studio or as a Chaos Host / Private Server Owner and click **`FILL 8 BOTS`** to race against 7 AI coworkers in `Play (F5)`.
   - **Automated Studio Soak Mode:** Press **`Run (F8)`** (0 players) or **`Play (F5)`** and paste [`tools/Run8BotSoakTest.commandbar.luau`](./tools/Run8BotSoakTest.commandbar.luau) into the Command Bar (`fastIntermission = true`) to cycle Mon–Fri shifts automatically and print per-day Escape %, Fastest/Median Finish Times, Detentions, Sabotages/Throws/PvP Stuns, and Anti-Teleport False-Positive Strike counts (`target = 0`) to Studio Output.
2. **Daily/Weekly "Shift Challenges" & `BadgeService` Rewards (`ChallengesConfig.luau` + `ChallengeBadgeService.luau`):**
   - Rotates **3 Daily Shift Challenges** (from 8 templates every UTC midnight) and **2 Weekly Overtime Contracts** (from 4 templates every UTC Monday), persisted in the v4 `DataService` profile and claimable in **`PAYCHECK.EXE → Tasks`** (with a live **`TASKS (N!)`** ready badge on the top-left HUD launcher and bilingual Win95 toast notifications).
   - Tracks and awards **8 `BadgeService` Milestones** (*Clocked Out Early*, *Ghost Employee*, *TGIF Survivor*, *Employee of the Shift*, *Reply-All Chaos*, *Overtime Millionaire*, *Photo Finish*, *Corner Office Legend*), each granting a one-time `$100–$400` Paycheck bonus and calling `pcall`-guarded `BadgeService:AwardBadge` automatically once you paste your published Roblox Badge IDs into `badgeId` in [`src/shared/Config/ChallengesConfig.luau`](./src/shared/Config/ChallengesConfig.luau).
3. **`SoundService` Spatial Audio & Custom 3D Retro-90s Furniture (`AudioConfig.luau` + `OfficePropFactory.luau`):**
   - Routes all audio through 4 `SoundGroup` buses (`QS_MasterSFX`, `QS_Foley`, `QS_Ambience`, `QS_UI`) + a 24-slot 3D `Attachment` emitter pool with dynamic Blackout/Crouch EQ filtering; paste custom `"rbxassetid://..."` overrides into [`src/shared/Config/AudioConfig.luau`](./src/shared/Config/AudioConfig.luau) or custom Blender `.fbx`/`.obj` `meshId`s into `MeshAssetOverrides` in [`src/shared/Core/OfficePropFactory.luau`](./src/shared/Core/OfficePropFactory.luau).
4. **R15 Animations, Win95 `PAYCHECK.EXE` Shop, Live CRT Leaderboard & `AnalyticsService` Telemetry:**
   - Test all 3 Robux Gamepasses for free in Studio via **SHOP → VIP Passes → `TEST FREE`** (`ShopConfig.AllowStudioFreePassTest = true`), check the North wall `CrtLeaderboardScreen` in `BreakRoomLobby`, and inspect `TelemetryService.luau` (`STUDIO_TRACE = true`).
