# Persistence, Plot Owner Card, Free Gifts / Daily Rewards & East-Wall Leaderboards Design Specification

**Date:** 2026-12-11  
**Project Root:** `/Users/macbookairm2/codebase/roll-an-egg-down-a-mountain`  
**Build Script:** `build_place.py`  
**Build Output:** `RollAnEggDownAMountain.rbxlx`

---

## 1. Overview
This specification adds full cross-session persistence, offline earnings, social plot signage, player retention rewards, and global leaderboards to *Roll An Egg Down A Mountain*:

1. **DataStore Hardening & Offline Plot Earnings (`PlayerDataService.luau`, `PlotService.luau`):**
   - Persist all missing player state (`DiscoveredPets`, `TotalEggsRolled`, `BestLuckOneIn`, `BestLuckPetName`, `LastLogoutTime`, `DailyReward`, `ActiveBoosts`, `LuckyThrows`).
   - Switch DataStore writes to `UpdateAsync` with `{ player.UserId }` userIds metadata under `"User_" .. player.UserId` (with automatic one-time migration from legacy `"player_" .. player.UserId` keys).
   - Surface clear DataStore diagnostics in Studio Output and notify the player if DataStore access is unavailable (e.g., unpublished `.rbxlx` or disabled *Studio Access to API Services*), never silently overwriting failed loads.
   - Calculate and credit offline plot income on join for up to 8 hours away (`math.clamp(os.time() - LastLogoutTime, 0, 8 * 3600)`).
2. **Plot Owner Card (`build_place.py`, `PlotService.luau`):**
   - Floating `PlotOwnerBillboard` above each claimed plot (`Plot_1`–`Plot_5`) showing the owner's circular avatar headshot, username, and live `$X/s` green income label.
3. **CLAIM! Button, Free Gifts & Daily Rewards (`RewardsConfig.luau`, `RewardService.luau`, `RewardsController.luau`, `Boosts.luau`):**
   - Top-left HUD `CLAIM!` pill button with gift icon and claimable badge count.
   - `Free Gifts` modal ("Play to unlock free gifts!") with 8 session-timed gift slots (scaled Cash, `2x Luck`, `2x Money`, `2x XP`, `Lucky Throw (10x Luck)`).
   - `Daily Reward` modal (Day 1–Day 7 streak with 24h cooldown, `NEXT IN Xh Ym` countdown, Day 7 boost/Lucky Throw bundle, and `"Your plot keeps earning while you're away (up to 8 hours)."` footer).
   - Server-authoritative timed boost (`ActiveBoosts`) and `LuckyThrows` integration across `Boosts.luau`, `PlotService.luau`, `TrainingService.luau`, and `RollService.luau`.
4. **3 East-Wall Global Leaderboards (`build_place.py`, `LeaderboardService.luau`):**
   - Three physical 3D leaderboard wall boards mounted flush on the East perimeter wall of `SummitPlaza` (`X ≈ 117.5`, facing `-X` toward the plaza across from the Trails & Sell stalls):
     1. **TOP MONEY** (`LB_TopMoney_v1`)
     2. **LUCKIEST ROLL** (`LB_LuckiestRoll_v1`)
     3. **MOST EGGS ROLLED** (`LB_MostEggs_v1`)

---

## 2. Persistence, Offline Earnings & Boost State

### 2.1 Profile Schema (`PlayerDataService.luau`)
Extend `makeDefaultProfile()` and `reconcile(saved)`:
- `DiscoveredPets: { [string]: boolean }` (default `{}`) — populated for all existing pets in `PetInventory` during `reconcile`, and updated whenever a pet is added in `RollService`.
- `TotalEggsRolled: number` (default `0`) — incremented by `1` in `RollService` when a roll finalizes (or starts cleanly without duplicate counting).
- `BestLuckOneIn: number` (default `0`) — integer `math.max(1, math.floor(1 / combinedOdds + 0.5))` recording the player's rarest single roll (`1 in N`).
- `BestLuckPetName: string` (default `""`) — display name of that luckiest catch.
- `LastLogoutTime: number` (default `0`) — `os.time()` updated on `SavePlayer` / `UnloadPlayer`.
- `DailyReward: { StreakDay: number, LastClaimTime: number }` (default `{ StreakDay = 0, LastClaimTime = 0 }`).
- `ActiveBoosts: { LuckMult: number, LuckExpiresAt: number, MoneyMult: number, MoneyExpiresAt: number, XpMult: number, XpExpiresAt: number }` (using server `os.time()` epoch seconds; expired entries reset to `mult = 1, expiresAt = 0`).
- `LuckyThrows: { x10: number, x50: number }` (default `{ x10 = 0, x50 = 0 }`).

### 2.2 DataStore Key Migration & `UpdateAsync`
- Primary key format: `"User_" .. tostring(player.UserId)` (supporting Roblox automated RTBF).
- Legacy fallback key: `"player_" .. tostring(player.UserId)`.
- On `LoadPlayer(player)`:
  1. Call `dataStore:GetAsync("User_" .. uid)` with 3 retries (`0.25s * attempt`).
  2. If `GetAsync` succeeds with `nil`, check `dataStore:GetAsync("player_" .. uid)` so existing test/player saves migrate seamlessly into `"User_" .. uid`.
  3. If `GetAsync` throws (e.g., unpublished place or Studio API access disabled), set `loadSucceeded[uid] = false`, emit a clear `warn(...)` explaining why DataStore failed and how to enable it (publish place + enable *Studio Access to API Services*), and notify the player via `Notify`.
- On `SavePlayer(player)`:
  - Refuse to overwrite DataStore if `loadSucceeded[uid] == false`.
  - Update `profile.LastLogoutTime = os.time()`.
  - Call `dataStore:UpdateAsync("User_" .. uid, function() return deepCopy(profile), { player.UserId } end)` so userIds metadata is preserved on every write.
  - Note: In offline Lune unit tests (where `DataStoreService` is unavailable), `dataStore` is `nil` and in-memory profile operations continue to pass cleanly.

### 2.3 Offline Earnings (`PlotService.luau` + `ServerMain.server.luau`)
- Add `PlotService.ComputePlotIncomePerSec(player, data)` returning the sum of `pet.finalIncome` across valid `PlacedPets` (multiplied by `Boosts.GetPlayerCashMultiplier(player, data)` for live income, or base placed sum * gamepass mult for offline earnings so temporary timed `2x Money` potions do not inflate 8-hour offline payouts).
- On player join (after `LoadPlayer` and before/during `AssignPlot`):
  - If `data.LastLogoutTime > 0`, compute `elapsed = math.clamp(os.time() - data.LastLogoutTime, 0, GameConfig.OfflineEarningsMaxSeconds)` where `GameConfig.OfflineEarningsMaxSeconds = 8 * 3600`.
  - If `elapsed >= 60` and base placed income `perSec > 0`:
    - `earned = math.floor(perSec * gamepassCashMult * elapsed)`
    - If `earned > 0`, credit `data.Money += earned` and record `offlineEarned = earned`, `offlineSeconds = elapsed` in session state for `Rewards_Sync` and show a welcome-back toast: `"Welcome back! Your plot earned $X while away!"`.

### 2.4 Boosts & Lucky Throws (`Boosts.luau`, `TrainingService.luau`, `RollService.luau`, `PlotService.luau`)
- Extend `Boosts.luau` (backward-compatible with existing 1-arg test calls):
  - `Boosts.GetTimedMultiplier(data, kind, nowEpoch)`: returns active multiplier (`1` if expired or absent).
  - `Boosts.GetPlayerXpMultiplier(player, data, nowEpoch)`: `TrailMult * GamepassXpMult * TimedXpMult`.
  - `Boosts.GetPlayerCashMultiplier(player, data, nowEpoch)`: `GamepassCashMult * TimedMoneyMult`.
  - `Boosts.GetLuckRolls(player, data, nowEpoch)`: `(BaseGamepassLuckRolls) * TimedLuckMult`.
- In `PlotService.luau`:
  - `TickIncome(dt)` and `SellPet` / `SellAllBackpack` apply `Boosts.GetPlayerCashMultiplier(player, data)` (Wait: `SellMultiplier` stays `GameConfig.Economy.SellMultiplier`, while active `2x Money` boost doubles passive plot income and/or sell payouts — specifically applying `TimedMoneyMult` to `TickIncome` and `SellPet`/`SellAllBackpack` so `2x Money` feels immediately rewarding!).
- In `TrainingService.luau`:
  - Uses `Boosts.GetPlayerXpMultiplier(player, data)` (automatically picks up `2x XP`).
- In `RollService.luau`:
  - Before rolling in `StartRoll`, check `data.LuckyThrows`:
    - If `data.LuckyThrows.x50 > 0`, consume 1 `x50` charge and apply `luckyThrowMult = 50`.
    - Else if `data.LuckyThrows.x10 > 0`, consume 1 `x10` charge and apply `luckyThrowMult = 10`.
    - Effective `luckRolls = Boosts.GetLuckRolls(player, data) * luckyThrowMult` (capped reasonably, e.g. `math.min(luckRolls, 250)`, so `RollMutation`/`RollSize` stays O(1) fast per throw).
  - Also return `combinedOdds` / `oneIn` from `PetRoll.RollForDistance` for **every** rolled pet (`oneIn = math.max(1, math.floor(1 / combined + 0.5))`):
    - Update `data.TotalEggsRolled += 1` when the roll finishes (or in `finalizeRoll`), update `data.DiscoveredPets[pet.petId] = true`, and if `oneIn > (data.BestLuckOneIn or 0)`, update `data.BestLuckOneIn = oneIn` and `data.BestLuckPetName = pet.name` and notify `LeaderboardService`.

---

## 3. Plot Owner Card (Image 1)

### 3.1 World Anchor (`build_place.py`)
- Inside each `Plot_1`–`Plot_5` in `build_place.py`, create an invisible anchored non-collidable `Part` named `OwnerBillboardAnchor` positioned at the plot center `(px, py + 14.0, pz)` (high enough above fences/pets/stands to be clearly legible from Summit Plaza without blocking camera or walking).
- Attach a `BillboardGui` named `PlotOwnerBillboard`:
  - `Size = UDim2.fromOffset(180, 140)`
  - `StudsOffset = Vector3.new(0, 0, 0)`
  - `AlwaysOnTop = false`
  - `MaxDistance = 160`
  - `Enabled = false` by default when plot is unclaimed.
  - Child UI hierarchy matching Screenshot 1:
    - `AvatarFrame` (`Frame`, `72×72`, white `UIStroke` thickness 3.5, `UICorner` `Scale = 0.5`, dark background `Color3.fromRGB(16, 18, 24)`):
      - `AvatarImage` (`ImageLabel`, `Size = 1, 1`, `UICorner` `Scale = 0.5`)
    - `OwnerName` (`TextLabel`, bold `FredokaOne`, white text, black `UIStroke` thickness 3)
    - `PlotIncome` (`TextLabel`, bold `FredokaOne`, `Color3.fromRGB(120, 230, 90)` green text, black `UIStroke` thickness 3, showing `$X/s`)

### 3.2 Server Updates (`PlotService.luau`)
- Add `refreshOwnerBillboard(plotModel, player, data)`:
  - When `AssignPlot` or `RefreshPlayer` / `PlacePet` / `PickUpPet` / `SellPet` / `EquipBest` / boost change runs:
    - Set `OwnerBillboard.Enabled = true`
    - Set `AvatarImage.Image = ("rbxthumb://type=AvatarHeadShot&id=%d&w=150&h=150"):format(player.UserId)` (wrapped safely, using `DisplayName` / `Name` for `OwnerName`)
    - Compute live `$/s` via `PlotService.ComputePlotIncomePerSec(player, data)` and format `PlotIncome.Text = "$" .. NumberFormat.Format(perSec) .. "/s"`
  - When `ReleasePlot` runs:
    - Set `OwnerBillboard.Enabled = false`, clear `OwnerName.Text = ""`, `PlotIncome.Text = "$0/s"`, `AvatarImage.Image = ""`.
  - During `PlotService.TickIncome` (or boost expiry check), if a timed `2x Money` boost expires while a player owns a plot, refresh their `PlotOwnerBillboard` so `$X/s` immediately drops back to normal.

---

## 4. CLAIM! System: Free Gifts, Daily Rewards & Boost HUD

### 4.1 Config (`src/ReplicatedStorage/Config/RewardsConfig.luau`)
- **Free Gifts (`RewardsConfig.FreeGifts`):** 8 session-timed milestones (matching the reference Free Gifts cadence):
  1. `0s` (Ready on join) — Cash (`baseMin = 1000`, `incomeSeconds = 60`)
  2. `120s` (`2:00`) — `2x Luck` (`3 min`)
  3. `240s` (`4:00`) — Cash (`baseMin = 1600`, `incomeSeconds = 120`)
  4. `420s` (`7:00`) — `2x Money` (`5 min`)
  5. `660s` (`11:00`) — `2x XP` (`5 min`)
  6. `840s` (`14:00`) — Cash (`baseMin = 5000`, `incomeSeconds = 300`)
  7. `1140s` (`19:00`) — `1 Lucky Throw (10x Luck)`
  8. `1740s` (`29:00`) — `2x Money` (`10 min`) + `2 Lucky Throws (10x Luck)`
- **Daily Rewards (`RewardsConfig.DailyRewards`):** 7-day cycle (`Day 1` to `Day 7`):
  - **Day 1:** Cash (`baseMin = 2500`, `incomeSeconds = 180`)
  - **Day 2:** `2x Luck` (`5 min`)
  - **Day 3:** Cash (`baseMin = 6000`, `incomeSeconds = 360`) + `2 Lucky Throws (10x Luck)`
  - **Day 4:** `2x XP` (`10 min`)
  - **Day 5:** `5x Luck` (`5 min`)
  - **Day 6:** Cash (`baseMin = 15000`, `incomeSeconds = 720`) + `2 Lucky Throws (50x Luck)`
  - **Day 7:** Cash (`baseMin = 40000`, `incomeSeconds = 1200`) + `5x Luck` (`15 min`) + `3 Lucky Throws (50x Luck)` + `2x Money` (`15 min`)
- **Cash Scaling Helper:** `RewardsConfig.ComputeCashReward(spec, plotIncomePerSec)`:
  - `math.max(spec.BaseMin, math.floor(plotIncomePerSec * spec.IncomeSeconds))`

### 4.2 Server Logic (`src/ServerScriptService/RewardService.luau`)
- Tracks per-session state in memory:
  - `sessionJoinTime[userId] = os.time()` (injectable clock `SetTimeProvider` for deterministic Lune unit tests)
  - `sessionClaimedGifts[userId] = { [number]: boolean }`
  - `sessionOfflineEarned[userId] = { amount: number, seconds: number }`
- `RewardService.ClaimFreeGift(player, slotIndex)`:
  - Validate `slotIndex` in `1..8`, not already claimed in this session, and `(now - sessionJoinTime[uid]) >= giftCfg.UnlockSeconds`.
  - Apply rewards (cash scaled by current base plot `$/s`, timed boosts stacked/extended cleanly, or Lucky Throws incremented), save/sync via `PlayerDataService.SyncPlayer(player)` + `Rewards_Sync`, and return `{ ok = true, summary = ... }`.
- `RewardService.ClaimDailyReward(player)`:
  - Validate `now >= (LastClaimTime + 86400)` (24h cooldown).
  - Compute next day: if `LastClaimTime == 0` or `(now - LastClaimTime) > 172800` (48h grace window expired), reset to `Day 1`; otherwise `(StreakDay % 7) + 1`.
  - Update `data.DailyReward.StreakDay = nextDay`, `data.DailyReward.LastClaimTime = now`, apply rewards, sync player + `Rewards_Sync`, and return `{ ok = true, day = nextDay, summary = ... }`.
- `RewardService.GetRewardState(player)` returns claimable counts, gift unlock timestamps, daily streak, `nextDailyAt`, active boost expiry timestamps, `luckyThrows`, and `offlineEarned`.
- New Remotes (in `build_place.py` + `ServerMain.server.luau`):
  - `Rewards_Sync` (`RemoteEvent`)
  - `Rewards_GetState` (`RemoteFunction`)
  - `Rewards_ClaimGift` (`RemoteFunction`)
  - `Rewards_ClaimDaily` (`RemoteFunction`)

### 4.3 Client UI (`src/StarterPlayer/StarterPlayerScripts/Client/RewardsController.luau`)
- **Top HUD `CLAIM!` Button:**
  - Compact rounded dark pill near top-left (`UDim2.fromOffset(18, 12)` or right beside Roblox's topbar inset cleanly without overlapping CoreGui) with `IconImages.Gift`, bold `CLAIM!` text, and circular badge showing total ready Free Gifts + Daily Reward (`1`, `2`, etc.; hides badge when `0`).
  - Active boost indicator strip below/beside the button showing live remaining timers for `Luck`, `Money`, `XP`, and `Lucky Throw x10/x50` charges.
- **Free Gifts Modal (`"FREE GIFTS"`):**
  - Green/cartoon modal header matching Screenshot 2, with a `Daily Reward` button (orange with `!` badge when claimable) and red `X` close button.
  - Subtitle `"Play to unlock free gifts!"` above a `4×2` grid of 8 gift tiles:
    - Sunburst radial effect + reward icon + reward label (`$1.07K`, `2x Luck 3 min`, etc.)
    - Top status label showing live countdown `MM:SS` with lock badge when locked, bright green `CLAIM!` border when ready, or `CLAIMED` checkmark once claimed.
- **Daily Reward Modal (`"DAILY REWARD"`):**
  - Orange/gold modal header matching Screenshot 3, 7 vertical Day cards (`Day 1`–`Day 7`) with checkmark on claimed days, highlight on the active/next day, large green `CLAIM!` button when ready or `NEXT IN Xh Ym` countdown when on cooldown, and footer text: `"Come back tomorrow for Day %d! Your plot keeps earning while you're away (up to 8 hours)."`

---

## 5. Three Global East-Wall Leaderboards

### 5.1 3D Boards in `SummitPlaza` (`build_place.py`)
- Create `Workspace.Leaderboards` (exported to `build/Leaderboards.rbxmx` and mapped in `default.project.json` for Rojo sync) containing 3 side-by-side leaderboard assemblies mounted against the **East perimeter wall** of `SummitPlaza`, facing `-X` toward the plaza (`X = 117.5`, `Y = 1450..1468`, centered at `Z = -52`, `Z = -30`, `Z = -8`):
  1. `Leaderboard_TopMoney` — Header `"TOP MONEY"` (green/gold gradient)
  2. `Leaderboard_LuckiestRoll` — Header `"LUCKIEST ROLL"` (purple/cyan gradient)
  3. `Leaderboard_MostEggs` — Header `"MOST EGGS ROLLED"` (orange/yellow gradient)
- Each assembly includes:
  - Chunky dark border frame + glowing accent trim
  - `BoardScreen` (`Part`, `Size = (1.0, 14.0, 18.0)`, `Front` or `-X`-facing `SurfaceGui` on `Face = Enum.NormalId.Left` or rotated `CFrame` with `Face = Front` — specifically rotated `yaw = -pi/2` so `Front` faces `-X` directly into the plaza!)
  - Inside `SurfaceGui` (`CanvasSize = Vector2.new(600, 480)`):
    - Title banner + subtitle (`GLOBAL TOP 10`)
    - `RowsContainer` (`ScrollingFrame` or fixed 10-row `UIListLayout` frame) with clean row template/slots `#1`–`#10` (Rank badge, avatar headshot `ImageLabel`, player name, right-aligned formatted value) + a `StatusLabel` shown only if global DataStore is offline/unpublished (`"Publish place to enable Global Leaderboards"`).

### 5.2 Server Backend (`src/ServerScriptService/LeaderboardService.luau`)
- Uses 3 `OrderedDataStore`s (wrapped in `pcall` for graceful Lune/unpublished fallback):
  - `LB_TopMoney_v1` — integer `math.max(0, math.floor(data.Money or 0))`
  - `LB_LuckiestRoll_v1` — integer `math.max(0, math.floor(data.BestLuckOneIn or 0))`
  - `LB_MostEggs_v1` — integer `math.max(0, math.floor(data.TotalEggsRolled or 0))`
- **Write Throttling:**
  - Push a player's scores via `SetAsync(tostring(player.UserId), score)` on join (initial seed), autosave interval (60s), `PlayerRemoving`, and immediately (with a per-player 5s debounce) when they set a new personal best `BestLuckOneIn`.
  - Skip negative/zero/non-finite scores or `userId <= 0` (Studio local multi-player test IDs like `-1` can still be skipped or handled safely without crashing `OrderedDataStore`).
- **Global Refresh Loop (every 60s):**
  - For each of the 3 boards, call `store:GetSortedAsync(false, 10)` in `pcall`.
  - Resolve userIds to usernames via an in-memory `nameCache[userId]` (`Players:GetNameFromUserIdAsync(userId)` in `pcall`, cached across refreshes) and avatar thumbnails via `rbxthumb://type=AvatarHeadShot&id=<userId>&w=100&h=100`.
  - Format values:
    - `TopMoney`: `"$" .. NumberFormat.Format(val)`
    - `LuckiestRoll`: `"1 in " .. NumberFormat.Format(val)`
    - `MostEggs`: `NumberFormat.Format(val)`
  - Render the 10 rows directly into the corresponding `SurfaceGui` in `Workspace.Leaderboards`.

---

## 6. Verification Plan
- **Lune Unit Tests (`tests/`):**
  - `PlayerDataService`: default fields (`DiscoveredPets`, `TotalEggsRolled`, `BestLuckOneIn`, `DailyReward`, `ActiveBoosts`, `LuckyThrows`), `reconcile` migration from legacy profiles, offline earnings math (capped at 8h).
  - `RewardService`: 8 Free Gift unlock timings, duplicate claim prevention, scaled cash calculation, 7-day Daily Reward streak progression, 24h cooldown, 48h streak reset, timed boost & Lucky Throw application.
  - `Boosts` + `RollService` + `TrainingService` + `PlotService`: `2x Money`, `2x XP`, `2x/5x Luck`, and `10x/50x Lucky Throw` consumption and multiplier math.
  - `LeaderboardService`: score calculation, formatting (`$`, `1 in N`, integer count), and offline DataStore graceful fallback.
  - Client compile checks (`test_client_compile.luau`) including `RewardsController.luau`.
- **Place Verification (`tests/verify_place.py`):**
  - Verify `OwnerBillboardAnchor` + `PlotOwnerBillboard` exist in all 5 `Plots`.
  - Verify `Workspace.Leaderboards` has `Leaderboard_TopMoney`, `Leaderboard_LuckiestRoll`, `Leaderboard_MostEggs` positioned along the East wall facing `-X` with `SurfaceGui` rows.
  - Verify new Remotes (`Rewards_Sync`, `Rewards_GetState`, `Rewards_ClaimGift`, `Rewards_ClaimDaily`) exist in `ReplicatedStorage.Remotes`.
- **Studio Playtest:**
  - Verify in Roblox Studio Play mode: `CLAIM!` button, Free Gifts countdown & claim, Daily Reward modal, Plot Owner Card above claimed plot, and the 3 East-wall leaderboards visible in the plaza (plus clear DataStore status message when unpublished).
