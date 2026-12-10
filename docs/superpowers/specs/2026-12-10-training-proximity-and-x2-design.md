# Proximity Auto-Train, Training Visuals & `x2` Tap Bonus Design Specification

**Date:** 2026-12-10  
**Project Root:** `/Users/macbookairm2/codebase/roll-an-egg-down-a-mountain`  
**Reference Asset Place:** `place 120219252362013 Throw Food For Animals.rbxlx`  
**Build Output:** `RollAnEggDownAMountain.rbxlx`

---

## 1. Overview
Upgrade on-plot pull-up training in *Roll An Egg Down A Mountain* to match the *Throw Food For Animals* training flow, visuals, and random `x2` click bonus:
- **Proximity Auto-Train (No `E` Prompt):** Remove `TrainPrompt` from `TrainingSpot`. Walking into the white dashed circle on your own plot's `TrainingArea` automatically starts pull-up training. Pressing `STOP` (or Space / Backspace / Esc / Jump) stops training and suppresses auto-retrigger until you walk outside the circle and back in.
- **Training HUD, Camera & 3D Feedback:** Keep side HUD buttons (`Index`, `Shop`, `Animals`, `Trails`) and bottom-left stats (Power + Cash) visible while training; hide only the bottom-center hotbar and show the pink/red `STOP` button above a glossy blue/cyan `Level X` + `XP / MaxXP` progress bar. Use a free-orbit `Custom` camera starting at the front-side angle, floating `+XP` popups on each rep, `LEVEL UP!` + `Throw Power +5` 3D popups + XP-bar confetti on level-up, and the training sound effects from `SoundsConfig`.
- **Smooth Pull-Up Animation & `x2` Speed Burst:** Keep `PullUpAnimMath`'s procedural `Motor6D.Transform` rig animation (R15 + R6 fallback, no external Roblox animation-ownership failures) and drive it with a continuous phase accumulator so claiming `x2` smoothly doubles the pull-up speed for one rep interval without snapping, replicated to other players via `IsTraining` and `DoubleRepAt` player attributes.
- **Random `x2` Click Bonus (`TapBonus`):** Server spawns a bonus window every 4–6 seconds during active training (5-second lifetime) via `Training_Bonus`, and validates clicks via `Training_TapBonus` to award 1 extra rep's worth of XP (`2x` on that rep), set `DoubleRepAt`, and trigger the purple hand-tap burst (expanding ring, sparks, character purple highlight, `x2!` + bonus `+XP` popups).

---

## 2. World & Remotes (`build_place.py`)

### 2.1 Remove `TrainPrompt`
- In `build_place.py`, stop attaching `TrainPrompt` to `Plot_1..5.TrainingArea.TrainingSpot` (still strip any scripts/prompts cloned from the reference `TrainingSpot`).
- In `PlotController.luau`, remove `TrainPrompt` visibility/enable handling since `TrainPrompt` no longer exists.

### 2.2 New Remotes
Add to `ReplicatedStorage.Remotes` in `build_place.py` (and bind in `ServerMain.server.luau`):
- `RemoteEvent` **`Training_Bonus`** — Server -> Client `{ id: number, expiresAt: number }` (using `workspace:GetServerTimeNow()`).
- `RemoteFunction` **`Training_TapBonus`** — Client -> Server `(bonusId: number)` returning `{ ok: boolean, error?: string, extraReps?: number, xpGained?: number, leveledUp?: boolean, newLevel?: number, newXp?: number, start?: number, duration?: number }`.

### 2.3 Config (`GameConfig.luau`)
Add `GameConfig.Training` matching the reference place:
```lua
Training = {
	RepInterval = 0.5,
	KeepHandsOnBar = true,
	TapBonus = {
		Image = "",
		MinDelay = 4,
		MaxDelay = 6,
		Lifetime = 5,
		ExtraReps = 1,
		SpreadX = 0.2,
		SpreadY = 0.16,
		Size = 0.2,
		Color = Color3.fromRGB(196, 72, 255),
	},
}
```
Note: `GameConfig.TrainCooldown = 0.45` stays intact for `TrainingService.TrainRep` cooldown enforcement and existing tests.

---

## 3. Server-Side `x2` Bonus Logic (`TrainingService.luau` & `ServerMain.server.luau`)

### 3.1 Session & Bonus Lifecycle
- Maintain per-player bonus state in `TrainingService`:
  - `activeBonuses[userId] = { id: number, expiresAt: number, claimed: boolean }`
  - `bonusTokens[userId]` (monotonically incremented token to cancel stale scheduled spawns when training stops or player leaves)
- When `TrainingService.SetTrainingState(player, true)` runs:
  - Set `player:SetAttribute("IsTraining", true)`.
  - Increment `bonusTokens[userId]` and schedule the next bonus spawn after `math.random(MinDelay * 10, MaxDelay * 10) / 10` seconds (4.0–6.0s) if `Training_Bonus` remote is bound (or via an injected/bound callback so unit tests remain deterministic).
  - When the spawn timer fires (if token still matches and `IsTraining == true`):
    - Generate `id = nextBonusId`, `expiresAt = now + TapBonus.Lifetime` (using `workspace:GetServerTimeNow()` when available, with injected-clock/`os.clock()` fallback for offline unit tests, so server and client stay synchronized).
    - Store `activeBonuses[userId]` and fire `Training_Bonus:FireClient(player, id, expiresAt)`.
    - After `Lifetime` expires (if still unclaimed), schedule the next bonus spawn in 4–6s.
- When `TrainingService.SetTrainingState(player, false)` or `TrainingService.ClearPlayer(player)` runs:
  - Clear `activeBonuses[userId]`, increment `bonusTokens[userId]`, and reset `IsTraining = false` and `DoubleRepAt = nil`.

### 3.2 `TrainingService.ClaimTapBonus(player, bonusId)`
- Validate:
  - `player` is valid and profile is loaded.
  - `player:GetAttribute("IsTraining") == true` (when `GetAttribute` is present).
  - `activeBonuses[userId]` exists, `not active.claimed`, `active.id == bonusId`, and `now <= active.expiresAt`.
- Mark `active.claimed = true` and schedule the next bonus spawn after 4–6s.
- Compute bonus XP using the same formula as `TrainRep`:
  - `stand = StandsConfig.Get(data.OwnedBar or 1) or StandsConfig.Get(1)`
  - `xpMult = Boosts.GetPlayerXpMultiplier(player, data)`
  - `extraReps = GameConfig.Training.TapBonus.ExtraReps` (`1`)
  - `xpGain = math.max(1, math.floor(stand.XpPerRep * extraReps * xpMult + 0.5))`
  - Add `xpGain` to `data.Xp`, process level-up loop up to `LevelConfig.MaxLevel`, and call `playerData.SyncPlayer(player)`.
- Set `player:SetAttribute("DoubleRepAt", now)` so local and remote clients double the pull-up animation speed for `RepInterval` (`0.5s`).
- Return `{ ok = true, extraReps = extraReps, xpGained = xpGain, leveledUp = leveledUp, newLevel = data.Level, newXp = data.Xp, start = now, duration = GameConfig.Training.RepInterval }`.

---

## 4. Client HUD, Proximity, Camera & Visuals

### 4.1 Hotbar Visibility (`ClientState.luau` & `HUDController.luau`)
- Add `ClientState.HotbarVisible` (default `true`), `ClientState.SetHotbarVisible(visible: boolean)`, and `ClientState.OnHotbarVisibilityChanged(fn)`.
- In `HUDController.luau`, connect `ClientState.OnHotbarVisibilityChanged` to `hotbar.Visible = visible`.
- During training, call `ClientState.SetHotbarVisible(false)` instead of `ClientState.SetHudVisible(false)` so `SideButtons`, `RightSideButtons`, and `StatsContainer` remain visible just like the reference screenshots. Restore `ClientState.SetHotbarVisible(true)` on stop.

### 4.2 Proximity Auto-Train (`TrainingController.luau`)
- On each `Heartbeat`:
  - Resolve `LocalPlayer`'s owned `Plot_N.TrainingArea.TrainingSpot` (`isPlotOwnedBy(plotModel, LocalPlayer)`).
  - Check horizontal cylinder distance: `delta = hrp.Position - spot.Position`, `radius = math.min(spot.Size.Y, spot.Size.Z) / 2 * 0.64`, inside if `Vector3.new(delta.X, 0, delta.Z).Magnitude <= radius and delta.Y > -2 and delta.Y < 8`.
  - Track `insideCircle` and `justExited`:
    - While `justExited` is `true`, do not re-start training until `insideCircle` becomes `false`.
    - When `insideCircle` is `true`, `not justExited`, `not isTraining`, `ClientState.HudVisible` (so active rolls are never interrupted), `humanoid.Health > 0`, and no `*Modal` child of `rootGui` is `Visible`, automatically call `startTrainingSession(spot, trainingArea)`.
  - While training, if the player clicks a side HUD button (`Index`, `Shop`, `Animals`, `Trails`) to open a `*Modal`, temporarily hide the `STOP` button, `XPBar`, and `TapBonusLayer` until the modal closes (matching the reference behavior).
  - When a training session ends (via `STOP` click, `Space`, `Backspace`, `Escape`, or `Humanoid.Died`), set `justExited = isStillInsideSpot()`. Do not teleport the player outside the circle on stop if they stopped manually inside it; simply leave them on `TrainingSpot` (standing upright at `spot.Position + Vector3.new(0, 3.2, 0)`) so `justExited` prevents immediate restart until they walk off the circle.

### 4.3 Training Camera, XP Bar, `STOP` Button & World Popups (`TrainingController.luau`)
- **Free-Orbit Camera:** Create an anchored invisible `TrainingCameraFocus` part at `barPos + PullUpAnimMath.CAMERA_FOCUS_OFFSET` (`barPos - Vector3.new(0, 2.2, 0)`), set `cam.CameraType = Enum.CameraType.Custom`, `cam.CameraSubject = focusPart`, and set initial `cam.CFrame = CFrame.lookAt(focusPart.Position + PullUpAnimMath.CAMERA_VIEW_OFFSET, focusPart.Position)` (with brief min/max zoom 11 snap, then restoring `CameraMinZoomDistance`/`CameraMaxZoomDistance` after 0.15s so the player can orbit/zoom freely). Restore `CameraSubject = humanoid` on stop.
- **Training UI (`TrainingBar` + `StopTrainingBtn`):**
  - Bottom-center `XPBar` matching `TrainingGui` in the reference place: dark-green rounded outer frame (`Position = UDim2.fromScale(0.5, 0.965)`, `AnchorPoint = Vector2.new(0.5, 1)`, `Size = UDim2.fromScale(0.46, 0.075)` with `UIAspectRatioConstraint = 12.3`), inner `Track`, animated blue/cyan `Fill` gradient with white `Shine` highlight, left-aligned `"Level " .. level` label, right-aligned `xp .. "/" .. needed` label formatted with `NumberFormat.Format`.
  - Above it at `UDim2.fromScale(0.5, 0.86)`: pink/red glossy `STOP` button (`UIStyle.Colors.RedA`/`RedB`).
  - Both update reactively via `ClientState.OnChanged` with smooth fill tween and bar punch on every rep tick, plus confetti particles around the XP bar on level-up.
- **3D World Popups & Sounds:**
  - Create an invisible `TrainingPopupAnchor` part at `barPos - Vector3.new(0, 1.6, 0)`.
  - On each successful `Train_Rep`: spawn rising `BillboardGui` popup `"+<xp> XP"` (with `(xN)` gold tag if `xpMultiplier > 1`) in radial camera-plane directions, punch the XP bar, and play `XpTick` (`140323850218372`).
  - On `leveledUp`: flash cyan/blue, punch FOV, play `LevelUp` (`112485797063762`), spawn `"LEVEL UP!"` (yellow gradient) and `"Throw Power +" .. LevelConfig.PowerPerLevel` 3D popups, and burst confetti around the XP bar.

### 4.4 `x2` Tap Bonus Overlay (`TrainingController.luau`)
- Listen to `Training_Bonus.OnClientEvent(bonusId, expiresAt)` during an active session:
  - Spawn the purple circular `TapBonus` button at a random offset within `±SpreadX` (`0.2`), `±SpreadY` (`0.16`) around screen center.
  - Visuals match `TapBonus.Image == ""` in the reference place: purple gradient circle (`Color3.fromRGB(240, 165, 255)` to `165, 40, 225`), dark purple stroke, crisp white pointing hand (`👆` fallback, swappable via `GameConfig.Training.TapBonus.Image` if an icon is uploaded later), and bold `"x2"` corner badge.
  - Pop-in bounce (`Back.Out`), gentle pulse (`math.sin(t * 8) * 0.06 + 1`), blink in the last `1.5s`, and shrink-out on expiry.
  - On click (or gamepad `ButtonX`): play `TapBonusClaim` + `TapBonusBurst`, spawn expanding purple ring + 22 sparks, flash screen purple, punch FOV, highlight character purple (`Highlight`), pop 3D `"x2!"`, and invoke `Training_TapBonus:InvokeServer(bonusId)`. On success, pop the extra `"+<xpGained> XP"` 3D popup and play `TapBonusXp`.

### 4.5 Continuous Phase Pull-Up Animation (`TrainingController.luau`)
- Replace `elapsed * speed` with a per-session `animPhase` accumulator (`animPhase += dt * PullUpAnimMath.ComputeSpeed(repInterval, speedMult)`) for both local player and remote trainers:
  - `speedMult = 2` while `DoubleRepAt` is within `RepInterval` (`0.5s`) of current time, otherwise `1`.
  - Avoids animation phase jumps when transitioning between `1x` and `2x` speed.
- Local player `DoubleRepAt` can be set both locally immediately on valid claim (and cleared/confirmed from server attribute `LocalPlayer:GetAttribute("DoubleRepAt")`) so the `2x` speed burst feels instant.

---

## 5. Verification Plan
1. **Place Rebuild & Static Verification:**
   - Run `python3 build_place.py` and `python3 tests/verify_place.py`.
   - Update `tests/verify_place.py` to assert `TrainPrompt` is absent from `Plots` and `Training_Bonus` + `Training_TapBonus` exist in `ReplicatedStorage.Remotes`.
2. **Luau Unit & Compile Tests (`lune run`):**
   - Update `tests/test_server_core.luau` to test `TrainingService` `x2` bonus spawning, valid `ClaimTapBonus` (XP gain, level-up, `DoubleRepAt`), duplicate claim rejection, expired/invalid ID rejection, and cleanup on `SetTrainingState(false)` / `ClearPlayer`.
   - Run `test_configs`, `test_shared`, `test_server_core`, `test_roll_and_plots`, and `test_client_compile`.
3. **Roblox Studio Verification (if Studio MCP connected, or manual checklist):**
   - Walk onto your plot's dashed circle -> training auto-starts with pull-up animation, side HUD + bottom-left stats remain visible, hotbar swaps for `STOP` + `Level X` XP bar, `+XP` popups appear.
   - Wait 4–6s -> purple `x2` hand button appears randomly; clicking it bursts sparks/ring, doubles animation speed briefly, and awards extra `+XP`.
   - Click `STOP` -> stops cleanly without re-triggering until you step out and walk back onto the circle.
