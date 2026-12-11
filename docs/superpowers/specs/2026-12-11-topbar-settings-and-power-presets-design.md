# Topbar CLAIM! & Settings Gear, Full Settings Modal & PowerCog Presets Design Specification

**Date:** 2026-12-11  
**Project Root:** `/Users/macbookairm2/codebase/roll-an-egg-down-a-mountain`  
**Build Script:** `build_place.py`  
**Build Output:** `RollAnEggDownAMountain.rbxlx`

---

## 1. Overview
This specification upgrades the topbar `CLAIM!` button, adds a full Settings system modeled after the reference UI, and streamlines the bottom-left `PowerCog` popover:

1. **Roblox-Style Topbar `CLAIM!` Pill & Settings Gear (`RewardsController.luau`, `ClientMain.client.luau`):**
   - Restyle `ClaimHudButton` in `RollAnEggClaimTopbar` as a dark translucent Roblox-topbar-style capsule (`CLAIM!` + colorful gift icon + light circular claim-count badge on the top-right corner).
   - Add a circular dark `SettingsHudButton` with a white gear icon directly to the right of `CLAIM!`, shifting `ActiveBoostStrip` right so boost pills sit cleanly beside it.
2. **Bottom-Left `PowerCog` Popover + Presets (`HUDController.luau`):**
   - Keep `PowerCog` beside the bottom-left Roll Power readout for quick Level/XP and Roll Power control.
   - Remove the Plot Income readout and duplicate `MUSIC: ON/OFF` button from `SettingsPopover`.
   - Add `25%`, `50%`, `75%`, and `100%` power preset buttons underneath the Roll Power slider and `"Lands in: <Zone>"` label.
3. **Full Settings Modal (`SettingsController.luau`, `ClientAudio.luau`, `CodesConfig.luau`, `SettingsService.luau`, `RollController.luau`):**
   - Scrollable modal matching the reference visual style (blue-gray gradient header with gear icon + `"Settings"` + red `[X]` close button; dark bordered cards).
   - 9 settings rows: **Music**, **Sounds**, **Walk Speed** (`16`–`30`, default `24`), **Graphics** (`HIGH` / `LOW`), **Other Animals** (`SHOW` / `HIDE`), **Your Animals** (`SHOW` / `HIDE`), **Cutscenes** (`FULL` / `SHORT`), **Auto Sell** (all 13 rarities in `RarityConfig.List` + `ALL OFF`), and **Codes** (`Enter code` + `REDEEM`).
4. **Persistence, Server Validation & Place Build (`PlayerDataService.luau`, `RollService.luau`, `ServerMain.server.luau`, `build_place.py`):**
   - Persist `Settings` and `RedeemedCodes` in `PlayerDataService`.
   - Add `Settings_Update` and `Settings_RedeemCode` `RemoteFunction`s.
   - Enforce Walk Speed (`16`–`30`), Code redemption, and Auto Sell (skipping newly discovered and mutated animals) authoritatively on the server.

---

## 2. Topbar Layout (`RewardsController.luau` & `ClientMain.client.luau`)

### 2.1 `CLAIM!` Pill (`ClaimHudButton`)
- Mounted in `RollAnEggClaimTopbar` (`IgnoreGuiInset = true`) inside `RewardsHUDRoot` (respecting `ClientState.OnHudVisibilityChanged`).
- Positioned in the topbar row (`UDim2.fromOffset(172, 12)` or aligned cleanly after Roblox's topbar controls at `44px` height, e.g. `122x44` capsule):
  - `BackgroundColor3 = Color3.fromRGB(18, 19, 22)`, `BackgroundTransparency = 0.14`
  - `UIStyle.Corner(claimBtn, 0, 0.5)` (full pill capsule)
  - Subtle `UIStroke` (`Thickness = 1.5`, `Color = Color3.fromRGB(255, 255, 255)`, `Transparency = 0.88`) or clean dark edge matching Roblox topbar chrome
  - Left `GiftIcon` (`IconImages.Gift`, `26x26`)
  - Bold white `"CLAIM!"` `TextLabel`
  - `ClaimBadge`: circular `24x24` frame overlapping the top-right corner (`Position = UDim2.new(1, 6, 0, -4)`, `AnchorPoint = Vector2.new(1, 0)`), light off-white fill (`Color3.fromRGB(244, 250, 244)`), dark `UIStroke` (`Thickness = 2`, `Color = UIStyle.Colors.StrokeDark`), dark text (`Color3.fromRGB(18, 22, 26)`), visible when `liveClaimable > 0`.

### 2.2 Topbar Settings Gear Button (`SettingsHudButton`)
- Placed immediately to the right of `ClaimHudButton` (`44x44` circle, `UDim2.fromOffset(302, 12)`):
  - Same dark translucent topbar fill (`Color3.fromRGB(18, 19, 22)`, `BackgroundTransparency = 0.14`, `CornerRadius = 0.5`).
  - Centered white gear `ImageLabel` (`IconImages.Settings`, `ImageColor3 = Color3.new(1, 1, 1)`, `26x26`) with subtle hover bounce/rotation via `UIStyle.AddBounce`.
  - Clicking toggles the Settings modal via an `openSettingsFn` callback passed into `RewardsController.Init(rootGui, claimTopbarGui, toggleSettings)`.
- `ActiveBoostStrip` shifts right to `UDim2.fromOffset(356, 22)` so boost pills never overlap the Settings button.

---

## 3. Bottom-Left `PowerCog` Popover (`HUDController.luau`)

- Keep `PowerCog` right beside the bottom-left Roll Power stat (`statsRoot`).
- `SettingsPopover` (renamed/kept as `SettingsPopover` or `PowerPopover`, height ~`184px`) contains:
  1. `Lv.X  •  <Zone>` label (`popLevelLbl`)
  2. XP progress bar (`xpBg` / `xpFill` / `xpText`)
  3. `"Roll Power: ..."` header (`sliderHeaderLbl`), interactive track (`PowerSliderTrack` / `sliderFill`), and `"Lands in: <Zone>"` label (`sliderTargetLbl`)
  4. **Preset row (`25%`, `50%`, `75%`, `100%`):** 4 compact `UIStyle.GlossButton` buttons arranged horizontally (`UIListLayout`):
     - `25%` (`frac = 0.25`), `50%` (`frac = 0.50`), `75%` (`frac = 0.75`), `100%` (`frac = 1.00`, sends `0` to `Player_SetThrowPower` to select MAX power for current level).
     - Fractional presets compute `chosenPower = math.floor(minP + frac * (maxP - minP) + 0.5)` (clamped `[minP, maxP]`), update `sliderFill`, `sliderHeaderLbl`, and `sliderTargetLbl` immediately, and invoke `Player_SetThrowPower`.
     - Highlight the matching preset button (blue/green gradient when active, dark slate when inactive).
- Remove `popPlotLbl` ("Plot Income: $X/s") and `muteBtn` ("MUSIC: ON/OFF") from this popover.

---

## 4. Persistence, Configs & Server Validation

### 4.1 Profile Schema (`PlayerDataService.luau`)
Extend `makeDefaultProfile()` and `reconcile(saved)` with:
```lua
Settings = {
	MusicEnabled = true,
	MusicVolume = 100, -- 0..100
	SoundsEnabled = true,
	SoundsVolume = 100, -- 0..100
	WalkSpeed = 24, -- 16..30 (matches GameConfig.WalkSpeed)
	Graphics = "High", -- "High" | "Low"
	OtherAnimals = "Show", -- "Show" | "Hide"
	YourAnimals = "Show", -- "Show" | "Hide"
	Cutscenes = "Full", -- "Full" | "Short"
	AutoSell = {}, -- { [rarityName]: true }
},
RedeemedCodes = {}, -- { [UPPER_CODE]: true }
```
- `reconcile(saved)` ensures nested `Settings` keys exist with valid types/bounds (`WalkSpeed` clamped `16..30`, volumes `0..100`, valid `"High"/"Low"`, `"Show"/"Hide"`, `"Full"/"Short"`, `AutoSell` table of booleans) and preserves existing `Settings` on load.

### 4.2 `CodesConfig.luau` (`src/ReplicatedStorage/Config/CodesConfig.luau`)
Defines starter server-redeemable promo codes (normalized uppercase, trimmed):
- `RELEASE`: Cash reward (`Cash = 500`, `Label = "$500 Cash"`)
- `LUCK`: Boost reward (`Boost = { Kind = "Luck", Mult = 2, DurationSeconds = 300 }`, `Label = "2x Luck (5m)"`)
- `SPEEDY`: Boost reward (`Boost = { Kind = "Xp", Mult = 2, DurationSeconds = 300 }`, `Label = "2x XP (5m)"`)

Each entry supports `{ Code: string, Active: boolean, Cash: number?, Boost: { Kind: "Luck" | "Money" | "Xp", Mult: number, DurationSeconds: number }?, Label: string }`.

### 4.3 `SettingsService.luau` (`src/ServerScriptService/SettingsService.luau`)
- `SettingsService.Init(dataService)`: stores `PlayerDataService` reference.
- `SettingsService.ApplyWalkSpeed(player)`: reads `data.Settings.WalkSpeed` (clamped `16..30`, fallback `GameConfig.WalkSpeed`), sets `humanoid.WalkSpeed` on the player's active character if present (unless currently locked at `0` by training/rolling; `RollController`/`TrainingController` already restore `prevWalkSpeed`, and on `CharacterAdded` `ServerMain` applies `SettingsService.GetWalkSpeed(player)`).
- `SettingsService.UpdateSettings(player, patch)`:
  - Validates `patch` table against allowed keys:
    - `MusicEnabled`, `SoundsEnabled`: boolean
    - `MusicVolume`, `SoundsVolume`: finite number, rounded & clamped `0..100`
    - `WalkSpeed`: finite number, rounded & clamped `16..30`; reapplies to `Humanoid.WalkSpeed`
    - `Graphics`: `"High"` or `"Low"`
    - `OtherAnimals`, `YourAnimals`: `"Show"` or `"Hide"`
    - `Cutscenes`: `"Full"` or `"Short"`
    - `AutoSellRarity`: `{ rarity: string, enabled: boolean }` (validated against `RarityConfig.ByName`) OR `AutoSellAllOff = true` (clears `AutoSell`)
  - Calls `playerData.SyncPlayer(player)` and returns `{ ok = true, settings = data.Settings }`.
- `SettingsService.RedeemCode(player, rawCode)`:
  - Validates non-empty string (`<= 32` chars), trims & uppercases.
  - Looks up `CodesConfig.Get(code)`; rejects unknown/inactive codes (`"Invalid or expired code"`).
  - Checks `data.RedeemedCodes[code]`; rejects duplicates (`"Code already redeemed!"`).
  - Marks `data.RedeemedCodes[code] = true`, grants Cash and/or timed Boost (via shared `Boosts.ApplyTimedBoost`, which `RewardService` also uses), syncs player (`SyncPlayer` + rewards sync callback), and returns `{ ok = true, summary = entry.Label }`.

### 4.4 Auto Sell in `RollService.luau`
In `finalizeRoll(player, rollId)`:
- Determine whether the rolled pet is **new** (`alreadyDiscovered = data.DiscoveredPets[pet.petId] == true`) and **unmutated** (`pet.mutation == nil or pet.mutation == "None"`).
- Always update `DiscoveredPets[pet.petId] = true`, `TotalEggsRolled += 1`, and `BestLuckOneIn` / `BestLuckPetName`.
- Check `data.Settings and data.Settings.AutoSell and data.Settings.AutoSell[pet.rarity] == true`:
  - If `autoSellEnabled and alreadyDiscovered and isUnmutated`:
    - Do **not** add `pet` to `data.PetInventory`.
    - Compute sell payout using the same formula as `PlotService`:
      `sellMult = (GameConfig.Economy and GameConfig.Economy.SellMultiplier) or 20`
      `baseVal = math.max(5, math.floor((pet.finalIncome or 0) * sellMult))`
      `cashMult = Boosts.GetPlayerCashMultiplier(player, data)`
      `value = math.floor(baseVal * cashMult)`
    - Credit `data.Money += value`, attach `pet.autoSold = true` and `pet.autoSellValue = value` on the returned `pet` result (for client toast/banner), sync player, and return `pet`.
  - Otherwise add `pet` to `data.PetInventory[pet.uid]` as before.

### 4.5 Remotes (`ServerMain.server.luau` & `build_place.py`)
- Register `Settings_Update` and `Settings_RedeemCode` `RemoteFunction`s in `ServerMain.server.luau` (`bindRF`, cooldown `0.15s`) and in `build_place.py` (`Remotes` folder).
- In `ServerMain.server.luau` `CharacterAdded`, apply `SettingsService.GetWalkSpeed(player)` instead of hardcoded `GameConfig.WalkSpeed`.

---

## 5. Full Settings Modal & Client Wiring

### 5.1 `ClientAudio.luau` (`src/StarterPlayer/StarterPlayerScripts/Client/ClientAudio.luau`)
- Centralized audio helper reading `ClientState.Data.Settings` (`MusicEnabled`, `MusicVolume`, `SoundsEnabled`, `SoundsVolume`):
  - `ClientAudio.GetMusicVolume()`: returns `0` if `MusicEnabled == false`, else `0.22 * (MusicVolume / 100)` (where `0.22` is the existing BGM baseline volume).
  - `ClientAudio.GetSoundsMultiplier()`: returns `0` if `SoundsEnabled == false`, else `SoundsVolume / 100`.
  - `ClientAudio.ApplyMusicVolume()`: updates `ReplicatedStorage.Music.Music.Volume` live whenever Settings change or on startup.
  - `ClientAudio.PlaySound(name, volumeOverride, pitchOverride)`: plays a `SoundsConfig` entry through `SoundService` scaled by `GetSoundsMultiplier()` (skips creating sound if multiplier is `0`).
  - Update `RollController`, `TrainingController`, and `ClientMain` to use `ClientAudio` (and scale `RollController`'s `Throw` SFX by `GetSoundsMultiplier()`).

### 5.2 `SettingsController.luau` (`src/StarterPlayer/StarterPlayerScripts/Client/SettingsController.luau`)
Builds a `580x440` modal (`SettingsModal`) matching the reference screenshots:
- **Header (`58px`):** Blue-gray gradient (`Color3.fromRGB(145, 166, 206)` -> `Color3.fromRGB(108, 128, 172)`), `IconImages.Settings` gear on the left overlapping slightly, `"Settings"` `UIStyle.Text` title, and glossy red `[X]` button (`UIStyle.Colors.RedA`/`RedB`) on the right.
- **Body:** Dark panel (`UIStyle.Colors.PanelA`/`PanelB`) containing a `ScrollingFrame` (`AutomaticCanvasSize = Y`, `UIListLayout` with `8px` padding). Each setting row is a dark bordered card (`Color3.fromRGB(32, 38, 46)` -> `Color3.fromRGB(22, 26, 32)`, `UIStyle.Corner(10)`, `UIStyle.Stroke(2.5)`):
  1. **Music:** Pink vector music-note icon, `"Music"`, yellow `%` label, green `ON` / gray `OFF` toggle button, `[-]` green-filled slider `[+]` (`0–100%`, `5%` step on `-/+`).
  2. **Sounds:** Blue/yellow speaker vector icon, `"Sounds"`, yellow `%` label, green `ON` / gray `OFF` toggle button, `[-]` green-filled slider `[+]` (`0–100%`, `5%` step on `-/+`).
  3. **Walk Speed:** Red/white sneaker vector icon, `"Walk Speed"`, yellow integer label (`16–30`), `[-]` green-filled slider `[+]` (`1` step on `-/+`).
  4. **Graphics:** Orange lightning vector icon, `"Graphics"` + `"Pick LOW if the game lags: no shadows or particles."`, `[HIGH]` `[LOW]` buttons (active button green, inactive light gray).
  5. **Other Animals:** Green leaf/animal vector icon, `"Other Animals"` + `"Hide other players' animals if the game lags."`, `[SHOW]` `[HIDE]` buttons.
  6. **Your Animals:** Green leaf/animal vector icon, `"Your Animals"` + `"Hide the animals in your own plot. They still earn money."`, `[SHOW]` `[HIDE]` buttons.
  7. **Cutscenes:** White fast-forward vector icon, `"Cutscenes"` + `"SHORT: no 1 in X count, your animal shows right away."`, `[FULL]` `[SHORT]` buttons.
  8. **Auto Sell:** `IconImages.Cash` icon, `"Auto Sell"` + `"Rolls of the rarities you pick sell straight away. New and mutated animals are kept."`, `5`-column `UIGridLayout` containing all **13 rarities** from `RarityConfig.List` (`Common`..`Sovereign`) plus the red `[ALL OFF]` button (14 cells = 3 rows). Enabled rarities show a vibrant green/rarity highlight; disabled rarities show slate gray.
  9. **Codes:** Golden ticket vector icon, `"Codes"`, rounded dark `TextBox` (`PlaceholderText = "Enter code"`), green `[REDEEM]` button. Shows toast feedback via `ClientState.Notify`.
-Note: No external `rbxassetid://` strings are hardcoded inside `SettingsController.luau` (reuse `IconImages` and vector/Frame art to satisfy `tests/test_client_compile.luau`).

### 5.3 Live Client Effects
- **Graphics (`High` vs `Low`):**
  - `Lighting.GlobalShadows = (graphics == "High")`.
  - When `"Low"`, disable existing and newly added `ParticleEmitter`s / `Trail`s in `Workspace` (excluding `RollAnEgg` gameplay essentials if needed, or tracking original `Enabled` state in a weak table so switching back to `"High"` restores them cleanly!).
- **Other Animals & Your Animals (`Show` vs `Hide`):**
  - Scan `Workspace.Plots` (`Plot_1`..`Plot_5`, checking each plot's `OwnerUserId` attribute against `Players.LocalPlayer.UserId`):
    - Each `Stand` pad's `PetVisual` (and any `BillboardGui` / `Highlight` inside the pad/pet) is hidden on the local client (`LocalTransparencyModifier = 1` on `BasePart`s, `Enabled = false` on `Highlight`s / pad `BillboardGui`s) when its category (`YourAnimals` for local player's plot, `OtherAnimals` for other plots) is `"Hide"`, and restored when `"Show"`.
  - Listen to `Workspace.Plots.DescendantAdded` while a hide setting is active so newly placed or synced pets stay hidden automatically.
- **Cutscenes (`Full` vs `Short` in `RollController.luau`):**
  - When `Settings.Cutscenes == "Short"`, `RollController` skips the egg wobble/crack loop (`Phase 2`) and the 1.1s mystery letter-by-letter reveal countdown (`Phase 3`), immediately bursting the egg, spawning the hatched animal at full pop-out scale, showing the reveal card (with an `"AUTO-SOLD (+$X)"` notice read from `finishRes.pet` if `autoSold == true`), and allowing immediate click-to-continue (or short showcase).
  - Even in `"Full"` mode, `RollController` merges `finishRes.pet.autoSold` / `autoSellValue` onto `res.pet` so the reveal card and toast clearly indicate when an animal was auto-sold.

---

## 6. Testing & Verification Plan
- **Config tests (`tests/test_configs.luau`):** Validate `CodesConfig` structure, non-empty uppercase codes, and valid rewards.
- **Client compile tests (`tests/test_client_compile.luau`):** Add `ClientAudio.luau` and `SettingsController.luau` to `CLIENT_FILES` so Luau compilation and zero-inline-`rbxassetid://` rules are verified.
- **Server & integration tests (`tests/test_settings.luau` or `tests/test_server_core.luau`):**
  - `PlayerDataService` defaults & `reconcile` for `Settings` and `RedeemedCodes`.
  - `SettingsService.UpdateSettings` clamping (`WalkSpeed` 16–30, volumes 0–100), enum validation, AutoSell toggling & `AutoSellAllOff`.
  - `SettingsService.RedeemCode` valid redemption, duplicate rejection, unknown code rejection.
  - `RollService` Auto Sell behavior: auto-sells already-discovered unmutated pets of toggled rarities; **keeps** newly discovered pets and mutated pets even when their rarity is toggled ON.
- **Place rebuild & verification:** Run `python3 build_place.py` and `python3 tests/verify_place.py` plus all Lune tests (`lune run tests/...`).
