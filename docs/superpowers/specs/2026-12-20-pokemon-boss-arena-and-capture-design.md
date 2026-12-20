# Pokémon-Style Guardian Battle Arena & Capture Cutscene Design

**Date:** 2026-12-20  
**Status:** Approved for implementation planning

## Overview

Guardian boss fights currently take place directly on the tilted mountain slope with a neon cylinder beam-clash and minimal victory feedback (`"Surf Buddy Unlocked!"` subtext while the boss dissolves). Because the map is sloped and densely decorated, bosses appear to float awkwardly against diagonal trees and the framing feels crooked.

This design overhauls the Guardian boss fight into a **Pokémon-style battle experience**:
1. **Off-Map Client-Side Pocket Battle Arena (`BattleArenaStage.luau`)** — A flat, biome-themed 3D battle stage spawned far above the mountain (`Y = 4000`) with opposing circular battle pads and classic over-the-shoulder diagonal Pokémon camera framing, entered/exited via a snappy white-flash + shutter-wipe transition.
2. **Pokémon Battle HUD & Attack Exchanges (`GuardianClashUI.luau`, `GuardianFightDirector.luau`)** — Replaces the green/red neon cylinder beam and tug-of-war bar with top-left Boss HP/Nameplate card, bottom-right Player HP/Nameplate card, a bottom Pokémon dialogue & `ATTACK!` action box, snappy player lunge/energy-projectile attacks, Surf Buddy assist attacks, and periodic boss counter-attacks.
3. **First-Defeat Capture Cutscene & Auto-Equip (`GuardianService.luau`, `RollService.luau`, `GuardianFightDirector.luau`)** — On first defeat of a Guardian, plays a Pokémon-style capture sequence (Golden Capture Egg throw → boss pull-in → 3 dramatic wobbles → `"GOTCHA!"` reveal with miniature buddy hop + buff card) and automatically equips the new Surf Buddy if a slot is open.

---

## Architecture & Module Boundaries

| Module | Layer | Responsibility |
| --- | --- | --- |
| `src/StarterPlayer/StarterPlayerScripts/Client/BattleArenaStage.luau` *(new)* | Client | Builds and destroys the flat off-map 3D Pocket Arena for a given `areaKey` & `zoneColor`, exposing exact `playerPadPos`, `bossPadPos`, `cameraCFrame`, and `introCameraCFrame`. |
| `src/ReplicatedStorage/Shared/GuardianFightMath.luau` *(updated)* | Shared (Pure Math) | Adds pure math helpers for arena layout coordinates, HP-bar fractions from clash ratio, capture egg arc/wobble curves, and player/boss attack projectile trajectories. No Instance dependencies so all curves are unit-testable. |
| `src/StarterPlayer/StarterPlayerScripts/Client/GuardianClashUI.luau` *(updated)* | Client | Pokémon-style battle HUD: shutter transition overlay, top-left Boss stat/HP card, bottom-right Player stat/HP card, bottom dialogue & `ATTACK!` action box, floating damage/crit popups, and `"GOTCHA!"` capture reward card. |
| `src/StarterPlayer/StarterPlayerScripts/Client/GuardianFightDirector.luau` *(updated)* | Client | Orchestrates encounter wipe → arena spawn → intro reveal → Pokémon attack exchanges (player + buddy assists + boss counters) → win capture cutscene (or rematch faint / defeat knockback) → wipe back to `gatePos` and cleanup. |
| `src/ServerScriptService/GuardianService.luau` *(updated)* | Server | `MarkBeaten(player, areaKey)` returns `{ newlyDefeated: boolean, autoEquipped: boolean }` and auto-equips the defeated Guardian when `newlyDefeated` and `#EquippedSurfBuddies < MaxSurfBuddies`. |
| `src/ServerScriptService/RollService.luau` *(updated)* | Server | Returns `newlyDefeated`, `autoEquipped`, and `guardianBuff` in `ResolveGuardianClash` win payload, and passes `areaKey` + `playerPower` cleanly in `pendingClash`. |

---

## Section 1: Pocket Battle Arena & Pokémon Camera Framing

### Arena Location & Lifecycle
- `BattleArenaStage.Spawn(areaKey: string, zoneColor: Color3, isLowGraphics: boolean?)` creates a client-only `Model` named `GuardianBattleArena` parented to `Workspace` centered at `ARENA_ORIGIN = Vector3.new(0, 4000, 0)`.
- All parts are `Anchored = true`, `CanCollide = false`, `CanQuery = false`, `CanTouch = false`, and `CastShadow = true` (floor/pads/props) so the battle gets full Roblox lighting without affecting server physics or other players.
- `stage:Destroy()` tears down the entire model and is guaranteed to run inside `GuardianFightDirector`'s `cleanup()` block.

### Classic Pokémon Positioning
All coordinates are computed relative to `ARENA_ORIGIN` via `GuardianFightMath.ArenaLayout(origin)`:
- **Ground Disk:** Flat circular floor (radius `85` studs, height `4` studs, top surface at `origin.Y`) plus a subtle surrounding biome-tinted horizon ring (radius `105` studs) so the tilted mountain slope below is completely hidden.
- **Player Pad (foreground-left):** Circular elevated battle pad at `origin + Vector3.new(-10, 0.2, 12)` (radius `7.5` studs) with a glowing biome-accent outer ring. The player's egg + character mount stand level (`pitch = 0`) facing the Boss Pad. Equipped Surf Buddies flank cleanly to the left and right of the player pad.
- **Boss Pad (background-right):** Circular elevated battle pad at `origin + Vector3.new(10, 0.2, -12)` (radius `10` studs, ~31 studs diagonally across from the Player Pad). Grounded bosses stand squarely on the pad facing the Player Pad; flyers hover `4.5` studs above it with a soft ground shadow ring on the pad.
- **Camera Shots:**
  - **Encounter Transition (`0.25s`):** Classic Pokémon white double-flash followed by top/bottom dark shutter bars closing, snapping camera & actors into the Pocket Arena, then opening smoothly.
  - **Intro Cut (`1.4s` first encounter / `0.8s` rematch, skippable):** Low-angle hero shot framing the Boss Pad as the boss drops in and plays its `Roar` gesture.
  - **Battle Over-the-Shoulder Camera:** Positioned behind and slightly right of the Player Pad (`origin + Vector3.new(-17, 7.5, 25)` looking toward `origin + Vector3.new(4, 5.5, -6)`, `FOV = 50`), placing **You + Surf Buddies in the bottom-left foreground** and the **Boss in the upper-right**, completely level.
  - **Capture Focus Camera:** Smoothly shifts closer to the Boss Pad (`origin + Vector3.new(-3, 6.5, 6)` looking at `bossPadPos + Vector3.new(0, 3.5, 0)`, `FOV = 46`) during the Capture Egg throw and wobble sequence.

### Biome-Themed Backdrops (All 19 Biomes)
`BattleArenaStage` maps each `areaKey` to a visual theme preset (falling back to `AreasConfig.ByKey[areaKey].Color`):
- **Lush (`Forest`, `Jungle`, `HarvestFields`):** Grass ground, stylized blocky trees/bushes/hay mounds behind the Boss Pad.
- **Arid (`Savana`, `Desert`, `AncientRuins`):** Sand/sandstone ground, stepped dunes, sandstone pillars, and mini pyramid silhouettes.
- **Aquatic (`Ocean`, `DeepWaters`, `PhantomHarbor`):** Smooth water/reef floor, coral clusters, sea rocks, and glowing kelp/lantern arches.
- **Frozen (`Taiga`, `Winter`, `Mountains`):** Snow/ice floor, jagged ice spires and snowy boulders.
- **Volcanic & Dark (`Hell`, `ShadowRealm`, `NuclearWasteland`, `CursedCarnival`):** Basalt/slate floor, glowing magma/crystal/neon pillars.
- **Celestial (`PrehistoricForest`, `MythicalParadise`, `EclipseKingdom`):** Marble/stone floor, floating glowing rings and crystal obelisks.

Props are placed in a semi-circular arc behind the Boss Pad (distance `28–48` studs from `origin`) so they frame the boss cleanly without ever obstructing the camera. Low-graphics mode halves the prop count.

---

## Section 2: Pokémon Battle HUD, Pacing & Attack Exchanges

### Pokémon-Style Battle HUD (`GuardianClashUI.luau`)
- **Shutter Transition Overlay:** Full-screen white flash frame + top/bottom black shutter bars for `PlayTransitionIn()` and `PlayTransitionOut()`.
- **Boss Stat Card (top-left):** Rounded Pokémon-style card displaying:
  - Boss Name in bold uppercase (e.g. `SAND SPHINX`)
  - Power badge (`PWR 450`)
  - Smooth HP bar (`HP` label + animated fill that shifts green `> 50%` → yellow `20–50%` → red `< 20%`).
- **Player Stat Card (bottom-right, just above the dialogue box):** Displays:
  - `YOU` + your Power badge (`PWR 520`)
  - Smooth Player HP bar
  - Small buddy indicator dots/names when Surf Buddies are active.
- **Bottom Pokémon Dialogue & Action Box:**
  - **Left (~70% width):** Classic framed battle text box displaying live battle status (`"Wild SAND SPHINX appeared!"`, `"You used EGG SLAM! x12 COMBO!"`, `"GIANT BEE jumped in to assist!"`, `"SAND SPHINX used COUNTER STRIKE!"`).
  - **Right (~30% width):** Crisp **`ATTACK!`** button with live combo badge (`x12`), while clicking/tapping anywhere on screen or pressing `Space` also triggers attacks for effortless PC and mobile play.
- **Floating Hit Callouts:** Stylized popups (`CRIT!`, `SUPER!`, or damage burst numbers) rendered briefly over the Boss Pad on combo milestones (every 5 taps) without cluttering the screen.

### Attack Exchanges (Replacing the Neon Cylinder Beam)
All neon cylinder beam parts (`playerBeam`, `bossBeam`, `clashCore`) are removed.
- **Player Attacks (on tap):**
  - Egg/mount performs a snappy `Strike` lunge toward the Boss Pad.
  - Fires a fast biome-colored energy orb/slash (small glowing neon sphere/ring travelling from Player Pad to Boss Pad over `0.14s`) that bursts on impact with `RollVFX.SpawnShockwave` + sparks, triggering `boss:FlashHit(...)` and periodic `Recoil` gestures.
  - Camera adds capped micro-shake + FOV punch via `GuardianFightMath.TapPunch`.
- **Surf Buddy Assists:**
  - Every `1.2s` during the clash, if the player has equipped Surf Buddies, the active buddy hops forward with a quick energy burst toward the Boss Pad and updates the dialogue box (`"<BuddyName> assisted!"`).
- **Boss Counter-Attacks:**
  - Triggered by `GuardianFightMath.BossAttackPulse(elapsed)`.
  - Boss plays its `Attack` gesture, flashes fiery orange, and fires a shockwave/slash toward the Player Pad, triggering danger vignette + camera jolt + brief Player HP dip.
- **Server-Authoritative HP Mapping:**
  - `GuardianClashMath.EvaluateClash` remains the single source of truth on both client preview and server `ResolveGuardianClash`.
  - Pure helper `GuardianFightMath.BattleHpFractions(finalRatio, elapsedFrac)` maps the live clash ratio and elapsed battle progress into `(playerHpFrac, bossHpFrac)` so:
    - When you are winning (`finalRatio >= 1.0`), Boss HP drains steadily toward near-zero by the end of the clash while Player HP stays healthy (`45%–85%`).
    - When you are losing (`finalRatio < 1.0`), Player HP drains steadily toward near-zero while Boss HP remains above `20%`.
- **Defeat Sequence:**
  - Boss plays `Stomp` + heavy shockwave, Player HP drops to `0`, dialogue displays `"<BossName> was too strong! (Need ~<RequiredPower> Power)"`, egg plays knockback arc on the arena, then shutter-wipes back to `gatePos` on the mountain where the egg cracks 3x as before.

---

## Section 3: First-Defeat Capture Cutscene, Auto-Equip & Data Flow

### Server Data Flow (`GuardianService.luau` & `RollService.luau`)
- `GuardianService.MarkBeaten(player, areaKey)` changes its return value to:
  ```luau
  { newlyDefeated: boolean, autoEquipped: boolean }
  ```
  - Checks `local wasBeaten = data.BeatenGuardians[areaKey] == true`.
  - Marks `data.BeatenGuardians[areaKey] = true` and `data.SeenGuardians[areaKey] = true`.
  - If `not wasBeaten` and `#data.EquippedSurfBuddies < (GuardiansConfig.MaxSurfBuddies or 2)` (and `areaKey` is not already in `EquippedSurfBuddies`), appends `areaKey` to `data.EquippedSurfBuddies` and sets `autoEquipped = true`.
  - Calls `playerData.SyncPlayer(player)`.
- `RollService.ResolveGuardianClash(player, rollId, tapCount)` captures the result of `GuardianService.MarkBeaten` and includes in its win return payload:
  - `newlyDefeated: boolean`
  - `autoEquipped: boolean`
  - `guardianBuff: { SpeedMult: number, ClashMult: number, LuckBonus: number }`

### First-Defeat Capture Cutscene (`~3.0s`, skippable)
Triggered when `finalRes.won == true` and `finalRes.newlyDefeated == true`:
1. **Finishing Blow (`~0.35s`):** `0.12s` hit-stop + final amplified attack orb slams into the Boss Pad → Boss HP hits `0`, shockwave + rays, Boss staggers back.
2. **Capture Egg Throw (`~0.45s`):** Camera smoothly moves to the Capture Focus angle. A procedural **Golden Capture Egg** (smooth egg mesh/part with a glowing equator band and center button) arcs along `GuardianFightMath.CaptureEggArc(alpha, playerPadPos, bossPadPos)` from the Player Pad to the Boss.
3. **Boss Pull-In (`~0.35s`):** Bright flash + swirl particle burst shrinks the Boss model (`scale: 1 -> 0.05`) into the Capture Egg as the egg drops cleanly onto the center of the Boss Pad.
4. **3 Dramatic Wobbles (`~1.0s`):** Dialogue displays `"Capturing <BossName>..."` while the Capture Egg rocks left → right → left using `GuardianFightMath.CaptureWobbleAngle(alpha)` with `EggWobble` SFX and small spark bursts on each tilt. A subtle `SKIP >>` button in the top-right allows skipping straight to the reward reveal.
5. **"Gotcha!" Showcase (`~1.1s`):** Golden starburst + `RollVFX.SpawnRays` + triumphant chime! A miniature Surf-Buddy-scaled version of the boss pops out beside the egg with a cheerful bounce while the reward card displays:
   - **`"GOTCHA! <BossName> joined your team!"`**
   - Buff line: `"+X% Speed • +Y% Clash • +Z Luck"`
   - Status pill: **`"AUTO-EQUIPPED!"`** (green) if `autoEquipped == true`, or **`"EQUIP IN GUARDIANS MENU"`** (gold) if both slots were already full.
6. **Exit Wipe (`~0.25s`):** Shutter transition wipes back to `gatePos` on the mountain, `cleanup()` destroys the Pocket Arena and Capture Egg and restores camera FOV, and the egg continues rolling into the unlocked biome.

### Rematch Win Fallback
If `finalRes.won == true` and `finalRes.newlyDefeated == false`, skip the Capture Egg sequence and play a brisk `0.8s` victory stagger + `"<BossName> fainted!"` + exit wipe.

---

## Error Handling & Safety
- Arena creation, Capture Egg, attack projectiles, and camera overrides are all wrapped inside `GuardianFightDirector.Run`'s `pcall` and torn down in `cleanup()`.
- `BattleArenaStage.Destroy()` and `ui:Destroy()` are idempotent so double-cleanup or early skip cannot throw.
- `RollController` continues to receive the exact same `resolveRes` contract (`ok`, `won`, `trajectory`, `nextClash`, `finalDistance`, `pet`), with `newlyDefeated`, `autoEquipped`, and `guardianBuff` as additive fields.

## Testing & Verification Plan
1. **Unit Tests (`tests/test_guardian_fight_math.luau`):**
   - Test `ArenaLayout` positions (level Y, diagonal separation, facing vectors).
   - Test `BattleHpFractions` bounds (`[0, 1]`), winning vs. losing trends, and edge ratios.
   - Test `CaptureEggArc` endpoints and peak height, plus `CaptureWobbleAngle` 3-wobble zero-crossings.
2. **Unit Tests (`tests/test_guardian_service.luau` & `tests/test_guardian_roll.luau`):**
   - Verify `MarkBeaten` returns `newlyDefeated = true` on first clear and `false` on repeat clear.
   - Verify `autoEquipped = true` when `< MaxSurfBuddies` equipped, and `autoEquipped = false` when slots are full (without overwriting existing buddies).
   - Verify `ResolveGuardianClash` returns `newlyDefeated`, `autoEquipped`, and `guardianBuff` on win.
3. **Compile & Integration Check (`tests/test_client_compile.luau`):**
   - Add `BattleArenaStage` to client syntax/require checks and run the full Luau test suite.
4. **In-Game Visual Verification (Roblox Studio):**
   - Verify encounter wipe → flat Pokémon Pocket Arena → biome backdrop → HP cards & dialogue box → attack exchanges → Capture Egg 3-wobble `"GOTCHA!"` cutscene → auto-equip → clean return to mountain roll.
