# Boss Fight UI, Defeat VFX/SFX & Pet Unlock Celebration Design

**Date:** 2026-12-21
**Status:** Draft for user review

## 1. Goal

Upgrade the Guardian Boss Fight presentation so that:
1. All boss fight UI elements (`GuardianClashUI.luau`) fully align with the game's cartoon visual language in `UIStyle.luau` (`FredokaOne`, chunky `StrokeDark` outlines, glossy vertical gradients, studded textures, diagonal comic stripes, animated gloss shines, rotating sunrays, and bouncy buttons).
2. Defeating a boss feels punchy and cinematic via multi-stage procedural 3D VFX (`BossFightVFX.luau`) and layered audio choreography (`BossFightSFX.luau`).
3. Obtaining a new Surf Buddy pet feels genuinely exciting and rewarding: a skippable 4–5s **KO Shatter → Golden Orb Drop → Pedestal Spotlight Hatch → Orbiting 3D Pet Showcase** with a lower-screen glossy reward card that keeps the 3D pet completely unobstructed.

## 2. Architecture & File Boundaries

We keep `RollVFX.luau` and `GuardianFightDirector.luau` clean by isolating boss-specific effects and audio into two focused, self-cleaning client modules:

| File | Role |
|---|---|
| `src/StarterPlayer/StarterPlayerScripts/Client/BossFightVFX.luau` *(new)* | Self-cleaning 3D VFX helper for boss fight moments: KO stagger sparks, implosion core, dual shockwave + radial rays + starburst shatter, golden orb drop & bounce trail, vertical spotlight beam + rotating ground halo, pet hatch confetti/fireworks, and periodic celebration pops. Tracks all created instances under a temporary workspace folder with guaranteed `Cleanup()`. |
| `src/StarterPlayer/StarterPlayerScripts/Client/BossFightSFX.luau` *(new)* | Layered procedural sound choreographer built on `ClientAudio.PlaySound` + `SoundsConfig`. Provides named cues (`PlayKoImpact`, `PlayStaggerTick`, `PlaySpiralRiser`, `PlaySupernovaShatter`, `PlayOrbBounce`, `PlayPetHatchBurst`, `PlayPetUnlockFanfare`, `PlayGateClearedFanfare`, `PlayUiLock`, `PlayUiHitBonus`) with a cancellable session handle (`Cancel()`) so skipping immediately stops any scheduled delayed chimes. |
| `src/StarterPlayer/StarterPlayerScripts/Client/GuardianClashUI.luau` *(updated)* | Re-styled to match `UIStyle` throughout: split intro, top VS HP HUD with portraits & combo badge, vertical timing bar, circular bonus ring, screen impact flash, skip button, outcome banners, and a lower-screen glossy reward card + top celebratory ribbon so the 3D pet showcase remains front and center. |
| `src/StarterPlayer/StarterPlayerScripts/Client/GuardianFightDirector.luau` *(updated)* | Orchestrates `BossFightVFX`, `BossFightSFX`, and the upgraded `GuardianClashUI` callbacks during combat, defeat, orb drop, and pet reveal. Guarantees `vfx:Cleanup()` and `sfx:Cancel()` in `cleanup()`. |
| `src/ReplicatedStorage/Shared/GuardianFightMath.luau` *(updated if needed)* | Pure math helpers for the new orb drop arc, pedestal bounce, and orbiting showcase camera angles so they are deterministic and unit-testable. |
| `tests/test_client_compile.luau` & `tests/test_guardian_clash.luau` *(updated)* | Verify syntax/compile of new client modules and unit-test any added pure math helpers. |

## 3. Boss Fight UI Design (`GuardianClashUI.luau`)

### 3.1 Split VS Intro
- Retains the blue/red diagonal curtain reveal (`ShowSplitIntro` / `OpenCurtain`).
- Adds `UIStyle.AddStuds` (subtle tiling) and `UIStyle.AddStripes` on both diagonal curtains.
- Places a rotating `UIStyle.AddSunrays` behind the pulsing gold `VS` emblem.
- Upgrades the `Recommended <Power>` pill with `UIStyle.AddShine` and matching `UIStyle.Colors.YellowA/B` gradient.

### 3.2 Top VS HP Bar HUD
- Anchored safely below Roblox's topbar inset (`Y = 64px`), max width `720px`.
- **Portrait Medallions:** Circular `54×54` frames flanking the outer left (Player avatar headshot) and outer right (Boss headshot) using `ViewportFrame`, `UIStyle.Corner(0, 1)`, `UIStyle.Stroke(3.5, StrokeDark)`, and a colored inner accent ring (blue for player, zone/red for boss).
- **HP Bars:** Glossy `UIStyle.Gradient` fills (`GreenA/B` for player, `RedA/B` for boss), a subtle top-half white gloss highlight strip (`Transparency = 0.72`), delayed white damage trail, and a reactive scale-pop (`1.0 → 1.06 → 1.0`) + brief flash on damage.
- **Center VS & Combo Pill:** Gold `VS` emblem with `StrokeDark`; below it, a compact **Combo / Streak pill** (`x2 PERFECT!`, `x3 STREAK!`) that pops in when the player chains Great/Perfect hits and hides when broken.

### 3.3 Vertical Timing Bar & Circular Bonus Ring
- **Vertical Timing Bar:**
  - Housed in a glossy dark rounded backing frame (`UIStyle.Colors.TileTop` → `TileBottom`, `StrokeDark`, subtle `AddStuds`) framing the 5-segment meter pill.
  - Pulsing bright-gold sweet-spot cap indicator at the top 15% (`barPos >= 0.85`).
  - On lock-in, plays a brief white flash + scale bounce (`PlayUiLock`) before hiding.
- **Circular Bonus Ring:**
  - Glossy dark bezel with `UIStyle.Stroke`, glowing gold center target zone (`±12°`) and crisp white outer zone (`±28°`), animated rotating needle with bright tip, and glossy orange-to-yellow countdown bar.
  - `STRIKE!` button and `SKIP >>` button upgraded to `UIStyle.GlossButton` with `UIStyle.AddBounce` and `UIStyle.AddShine`.

### 3.4 Screen Impact Flash
- New `FlashScreen(color: Color3, peakAlpha: number, duration: number)` method on `ClashUIHandle` for crisp KO hitstop white flashes and supernova/pet-hatch impact flashes (clamped to tasteful max alpha `0.65` so it never blinds the player).

### 3.5 Lower-Screen Pet Unlock Reward UI (`ShowRewardCard`)
- **Unobstructed 3D Center:** The reward card is anchored in the **lower third** (`Position = UDim2.fromScale(0.5, 0.80)`, `AnchorPoint = Vector2.new(0.5, 0.5)`, max size `520 × 188`) so the 3D Surf Buddy on its spotlight pedestal occupies the clear center of the viewport (`Y = 0.22..0.64`).
- **Top Celebratory Header Ribbon:** Floating near the top (`Y = 0.13`) with rotating golden `UIStyle.AddSunrays` behind it, displaying `"NEW SURF BUDDY!"` in bold gold `FredokaOne` with chunky `StrokeDark` outline and bounce-in scale tween.
- **Glossy Lower Card:** Styled with `UIStyle.Colors.PanelA/B`, gold `UIStyle.Stroke`, `UIStyle.AddStuds`, and `UIStyle.AddShine`. Displays:
  - Boss/Pet name in large white `FredokaOne` with `StrokeDark`.
  - Color-coded stat buff pills (`Speed` in cyan/blue, `Clash` in red/orange, `Luck` in gold/yellow) styled with glossy gradients and `StrokeDark`.
  - Optional glossy green `AUTO-EQUIPPED!` badge pill.
  - Bouncy green `UIStyle.GlossButton` (`AWESOME!`) with `UIStyle.AddShine`.

## 4. Boss Defeat & Pet-Obtain Choreography

Total skippable sequence duration for a **newly defeated boss**: ~4.8s before waiting on `AWESOME!` (or auto-advancing after showcase timeout).

### Phase 1: KO Impact & Supernova Shatter (~1.5s)
1. **Hitstop (0.14s):**
   - `ui:SetBossHp(0, bossMaxHp)`
   - `ui:FlashScreen(Color3.new(1, 1, 1), 0.55, 0.16)`
   - Camera punches in (`FOV 54 → 44`) targeting the boss.
   - `sfx:PlayKoImpact()` — layered `BassHit` (vol 0.9, pitch 0.78) + `LandingHard` (vol 0.75, pitch 0.72).
2. **KO Stagger (0.50s):**
   - `ui:ShowOutcomeBanner("KO!", COLOR_GOLD, nil)`
   - Boss recoils, pitches back, shakes horizontally, flashes white/gold twice.
   - `vfx:SpawnKoStaggerSparks(bossCenter, zoneColor)` emits rising energy crackles and smoke puffs.
   - `sfx:PlayStaggerTick()` fires twice with ascending pitch (`EggCrack` + `EggWobble`).
3. **Spiral Implosion & Supernova Detonation (0.85s):**
   - Boss lifts, spins rapidly, shrinks, and fades while a glowing neon implosion sphere grows and contracts at its center.
   - `sfx:PlaySpiralRiser()` plays `EggRiser` + `SpinWhoosh`.
   - At peak compression:
     - `ui:FlashScreen(COLOR_GOLD, 0.50, 0.28)`
     - `vfx:SpawnSupernovaShatter(burstPos, zoneColor)` — dual expanding shockwaves (gold + zone color), 3D radial god-rays toward camera, neon starburst debris & sparkle burst.
     - `sfx:PlaySupernovaShatter()` — layered `EggBurst` (vol 0.95, pitch 1.05) + `BassHit` (vol 0.8, pitch 0.9) + `CoinBurst` (vol 0.65, pitch 1.1).

### Phase 2: Golden Orb Drop & Pedestal Hatch (~1.25s, newly defeated only)
1. **Orb Arc & Double Bounce (0.75s):**
   - A glowing golden neon orb (`BossFightVFX.CreateRewardOrb`) with a sparkle trail arcs from `burstPos` down onto `bossPadPos`, performing two lively diminishing bounces.
   - Each bounce triggers a small golden ground ring + `sfx:PlayOrbBounce(bounceIndex)` (ascending pitch `LuckTick` + `TapBonusAppear`).
2. **Spotlight Pedestal & Hatch Burst (0.50s):**
   - A vertical translucent golden spotlight column + rotating concentric ground halo rings ignite on `bossPadPos`.
   - The orb swells, pulses white-gold, and detonates into the pet reveal:
     - `ui:FlashScreen(Color3.new(1, 1, 1), 0.45, 0.24)`
     - `vfx:SpawnPetHatchBurst(pedestalPos, zoneColor)` — gold shockwave, radial god-rays, and multi-color cartoon confetti/starburst particles.
     - `sfx:PlayPetHatchBurst()` + `sfx:PlayPetUnlockFanfare()` — layered `LevelUp` (vol 0.9, pitch 1.0) + `RareReveal` (vol 0.85, pitch 1.0) + staggered ascending chimes (`RewardShine` at +0.12s pitch 1.05, `TapBonusClaim` at +0.26s pitch 1.25, `CoinBurst` at +0.42s pitch 1.15, `RewardShine` at +0.58s pitch 1.35).

### Phase 3: 3D Pet Showcase & Orbiting Camera (~2.5s+ until Continue / timeout)
- The mini Surf Buddy spawns on `bossPadPos` with a 0.35s squash-and-stretch spring pop-in (`scale 0.2 → 1.15 → 1.0`), then performs joyful hops and playful twirls inside the rotating golden pedestal aura.
- The camera smoothly orbits `±18°` around the pedestal, framing the pet cleanly in the upper-middle viewport above the lower-screen `NEW SURF BUDDY!` card.
- Every ~0.9s (skipped when `isLowGraphics == true`), `vfx:SpawnCelebrationFirework()` pops a small colorful firework burst behind the pedestal with a soft sparkle chime.

### Repeat Clears (already-owned guardian)
- Plays Phase 1 (KO Impact & Supernova Shatter), followed by a crisp 1.1s green/gold firework burst, `sfx:PlayGateClearedFanfare()`, and the upgraded glossy `GATE CLEARED!` banner.

## 5. Low-Graphics, Skip & Cleanup Guarantees

- **Low Graphics (`isLowGraphics == true`):**
  - Particle burst counts scaled to ~35%.
  - Background celebration fireworks during Phase 3 are disabled.
  - Camera shake scaled by `0.5` (existing behavior).
- **Skip Safety:**
  - `SKIP >>` remains visible during Phases 1 & 2.
  - Clicking `SKIP >>` immediately stops the loop, calls `sfx:Cancel()` (cancelling any pending `task.delay` chimes), destroys transient orb/shatter VFX, hides the boss, and transitions cleanly into Phase 3 (for new pet unlocks) or finishes the fight (for repeat clears).
- **Guaranteed Cleanup:**
  - `BossFightVFX.Create(lowGfx)` parents all temporary 3D parts under a single `Folder` in `Workspace`. `vfx:Cleanup()` destroys the folder and disconnects any heartbeat/tween references.
  - `GuardianFightDirector`'s `cleanup()` always calls `vfx:Cleanup()` and `sfx:Cancel()` even on `pcall` error.

## 6. Verification Plan

1. Run existing Luau test suite (`lune` / tests in `tests/`) including `test_client_compile.luau`, `test_guardian_clash.luau`, `test_guardian_roll.luau`, and `test_guardian_service.luau`.
2. Add unit tests for any new pure math helpers in `GuardianFightMath.luau` (orb bounce trajectory, showcase orbit camera sample).
3. Verify `BossFightVFX.luau`, `BossFightSFX.luau`, `GuardianClashUI.luau`, and `GuardianFightDirector.luau` compile cleanly and contain no missing requires or type issues.
