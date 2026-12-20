# Boss Fight Redesign — Turn-Based Timing Combat & Split Intro

**Date:** 2026-12-20  
**Status:** Approved Design Spec  
**Scope:** Guardian Boss Fight UI, Turn-Based Timing Loop, Procedural Placeholder Animations, Defeat & Reward Cutscenes, and Server-Verified Turn Replay

---

## 1. Goals & Motivation

The current Guardian boss fight uses a spam-tap clash with Pokémon-style nameplate cards (the top-left boss bar clips under the Roblox topbar/chat) and a bottom dialogue box that crowds the 3D arena.

This redesign replaces it with a crisp, readable, turn-based timing fight:
1. **Blue/Red Diagonal Split Intro** that opens like a curtain to reveal the 3D fight.
2. **Clean Top VS HP Bar HUD** safely below the Roblox topbar inset, keeping the arena unobstructed.
3. **Player-First Turn-Based Timing Combat:**
   - **Step 1 (Vertical Power Bar):** Click/tap to stop a moving horizontal bar on a red-to-green gradient meter.
   - **Step 2 (Circular Bonus Indicator):** During the player's attack windup, click when the spinning needle aligns with the target zone for bonus damage.
   - **Step 3 (Opponent Turn):** If the boss survives, the boss attacks back and damages the player's HP.
4. **Skill Bridge (~20–25%):** Strong timing on the vertical bar + circular bonus ring allows players who are up to ~20–25% below `RequiredPower` to win in 3 turns, while sloppy timing can lose close fights, and severely under-powered players (>35% below) still cannot cheese the gate.
5. **Procedural Placeholder Animations** for player attack, boss attack, and boss defeat cutscene — zero external animation assets required, compatible with R6/R15 avatars and both Bone MeshPart and JointPart Weld boss rigs, and structured so custom KeyframeAnimations can drop in later.
6. **Defeat Cutscene → Reward Cutscene:** Dedicated KO stagger + spiral-pop defeat cutscene followed by a clean Surf Buddy unlock showcase (first defeat) or quick gate-cleared banner (rematch).

---

## 2. User Flow & Visual Design

### 2.1 Blue & Red Split Intro ("Curtain Reveal")
- When a roll hits a blocking Guardian gate, `BattleArenaStage` spawns at `Y = 4000` behind the full-screen split intro overlay.
- **Left Half (Blue `#2A75E8`):** Diagonal-clipped left curtain panel containing:
  - `ViewportFrame` showing the player's Roblox avatar clone (front-facing idle).
  - Player `DisplayName` in bold white outlined text at bottom-left.
- **Right Half (Red `#D93838`):** Diagonal-clipped right curtain panel containing:
  - `ViewportFrame` showing the Boss model clone (`ReplicatedStorage.ZoneBosses` or `Animals`).
  - Boss Name and gold `Recommended <RequiredPower>` badge at bottom-right.
- **Center Divider:** Angled white slash bar (`Rotation = 12°`) with a pulsing gold `VS` emblem.
- **Timing & Curtain Open:**
  - Holds for `1.1s` on first encounter (`0.7s` on rematch), skippable on click/Space.
  - Left blue panel tweens to `X = -1.05`, right red panel tweens to `X = +1.05` over `0.45s` (`Enum.EasingStyle.Quint`, `Enum.EasingDirection.Out`), opening like a curtain to reveal the live 3D arena.

### 2.2 Arena Staging & Camera
- **Player Side:** The player's actual Roblox character (`LocalPlayer.Character`) is positioned on `layout.playerPadPos` facing the boss (`HumanoidRootPart` anchored during the fight, restored cleanly on exit). The rolling egg and `SurfMount` are hidden during the arena fight and restored at `gatePos` upon returning to the mountain.
- **Surf Buddies:** Equipped Surf Buddies remain visible flanking the left/right edges of the player pad and hop in sync during player attacks.
- **Camera:** Over-the-shoulder 3/4 view behind and slightly left of the player's avatar looking toward the boss (`FOV = 54`), with subtle idle sway and combat punch shakes/FOV kicks.

### 2.3 Top VS HP Bar HUD
- Anchored at `Y = 64px` (below Roblox's topbar inset so it never overlaps chat or topbar buttons).
- **Left Bar (Player):** Bold `PlayerName` above a green fill bar (`100 / 100` centered text) with a delayed white damage-trail bar.
- **Center:** Gold outlined `VS` emblem.
- **Right Bar (Boss):** Bold `BossName` above a red fill bar (`<HP> / <MaxHP>` centered text) with a delayed white damage-trail bar.
- **No Bottom Dialogue Box:** Turn prompts (`YOUR TURN!`, `BOSS ATTACKS!`), bonus ratings (`GREAT! +25%`, `PERFECT! +50%`), and damage popups (`-163`, `-245 CRIT!`) appear as crisp, transient floating popups.

---

## 3. Turn-Based Combat Mechanics & Math

### 3.1 Turn Sequence
The player always acts first. Each round executes:
1. **Player Turn — Moving Vertical Power Bar:**
   - Displayed on the right side of the screen: vertical segmented gradient bar from **Red** (bottom, `0.0`) → **Orange** → **Yellow** → **Light Green** → **Bright Green** (top, `1.0`).
   - A bright white horizontal cursor oscillates smoothly up and down (triangle/sine wave, `0.95s` full cycle).
   - Live damage preview (`+<dmg>`) floats beside the cursor and updates every frame.
   - Prompt below: `TAP TO ATTACK!` (accepts mouse click, touch tap, or `Space`).
   - Input locks `barPos ∈ [0, 1]`. Safety timeout: auto-locks at `barPos = 0.25` after `5.0s`.
   - **Bar Multiplier (`GuardianClashMath.BarMultiplier(barPos)`):**
     - `barPos >= 0.85` → `1.00` (top green grace band)
     - `barPos < 0.85` → `0.45 + 0.55 * (barPos / 0.85)` (linear from `0.45` at bottom to `1.00` at `0.85`).
2. **Bonus Damage — Circular Timing Indicator (during Player Attack Windup):**
   - Immediately after the bar locks, the player enters attack windup and the vertical bar swaps to the **Circular Bonus Ring** on the right side plus a bottom green **`STRIKE!`** button (anywhere-click / `Space` also triggers it).
   - Visuals: dark circular track, randomized target arc (**white outer zone ±28°** with **gold center line ±12°**), bright white rotating needle (`1.15` rotations/sec), and a **`1.6s`** countdown bar underneath.
   - Input evaluates angular distance `deltaDeg` between needle and target center:
     - `deltaDeg <= 12°` → `"perfect"` → `bonusMult = 1.50` (`PERFECT! +50%`)
     - `deltaDeg <= 28°` → `"great"` → `bonusMult = 1.25` (`GREAT! +25%`)
     - Otherwise or timeout (`1.6s`) → `"none"` → `bonusMult = 1.00` (`+0%`)
   - Player's strike immediately connects for:
     ```
     damage = math.max(1, math.floor(baseAttack * barMult * bonusMult + 0.5))
     ```
   - Boss HP decreases by `damage`.
3. **Win Check:**
   - If `bossHp <= 0`, the fight ends immediately (no boss counterattack) → **Defeat Cutscene → Reward Cutscene**.
4. **Opponent Turn:**
   - After a `0.4s` beat, the boss telegraphs and executes its attack, dealing `bossDamage` to `playerHp`.
   - If `playerHp <= 0`, the fight ends → **Lose Sequence** (knockback + roll ends at gate).
   - Otherwise, loop returns to Step 1.

### 3.2 Deterministic Combat Balance Formulas
Shared in `src/ReplicatedStorage/Shared/GuardianClashMath.luau` and used identically by client and server:
- `playerMaxHp = 100`
- `bossMaxHp = math.max(50, math.floor(requiredPower * 2.2 + 0.5))`
- `effectivePower = math.max(0, playerPower) * (1 + math.max(0, clashMult))`
- `baseAttack = math.max(1, effectivePower * 0.72)`
- `bossDamage = 34` (3 boss attacks = 102 damage → player has 3 turns before KO)
- `MAX_TURNS = 6` (hard cap for server replay validation)

**Resulting Balance Verification (3-turn window):**
| Power Ratio (`effectivePower / requiredPower`) | Perfect (`1.50x` avg) | Good (`1.15x` avg) | Sloppy (`0.70x` avg) |
|---|---|---|---|
| `1.50` (Over-powered) | Win Turn 2 (or 1) | Win Turn 2 | Win Turn 3 |
| `1.00` (At `RequiredPower`) | Win Turn 2 | Win Turn 3 | Lose |
| `0.78` (22% under-powered) | Win Turn 3 | Lose | Lose |
| `0.65` (35% under-powered) | Lose | Lose | Lose |

### 3.3 Server-Authoritative Turn Replay
- Client records each completed turn as `{ bar: number, bonus: "none" | "great" | "perfect" }`.
- When either HP reaches `0`, the client invokes `Roll_ResolveGuardianClash(rollId, turns)`.
- `RollService.ResolveClash` calls `GuardianClashMath.SimulateTurnBattle(pc.playerPower, g.RequiredPower, pc.clashMult, turns)`:
  - Clamps `bar` to `[0, 1]`, validates `bonus` enum, caps turn count to `MAX_TURNS`.
  - Simulates Player Turn → Win Check → Boss Turn → Lose Check deterministically.
  - Awards `MarkBeaten` / Surf Buddy and continues the roll **only if** the server replay confirms `won == true` (`bossHp <= 0` and `playerHp > 0`).
  - Malformed or non-table `turns` payloads are safely rejected with `won = false`.

---

## 4. Procedural Placeholder Animations & Cutscenes

All placeholder animations are procedural CFrame + `BossRigAnimator` + `RollVFX` sequences isolated in helper functions inside `GuardianFightDirector.luau` so custom `AnimationTrack` assets can replace them later without touching UI or combat logic.

### 4.1 Player Attack ("Charge → Dash Strike")
- **Windup (during Circular Bonus Ring):** Player avatar leans back (`-12°` pitch) on its pad while a neon charge ring/aura pulses at its feet (tinted red/yellow/green based on `barPos`).
- **Strike (`0.16s` dash + `0.22s` return):**
  - Avatar lunges forward to `bossPadPos - lungeDir * 6` with a `+25°` forward tilt.
  - On arrival: shockwave + spark burst at boss; on `great`/`perfect`, add `0.07s` hit-stop, golden star-rays, and stronger camera shake + FOV kick.
  - Equipped Surf Buddies perform a synchronized celebratory hop.
  - Boss reacts with `FlashHit(white/gold, 0.14s)`, `TriggerGesture("Recoil", 0.35s)`, and a `2.5`-stud knockback hop.
  - Avatar glides back to `playerPadPos`.

### 4.2 Boss Attack ("Red Telegraph → Lunge Slam")
- **Telegraph (`0.35s`):** Boss triggers `Attack` gesture, flashes red (`FlashHit(red, 0.2s)`), and expands a red ground warning ring.
- **Strike (`0.20s` lunge + `0.25s` return):** Boss lunges forward and triggers a red ground-slam shockwave toward the player → impact burst + camera shake + brief red danger vignette → player avatar recoils backward (`2` studs) with a brief red highlight → boss returns to `bossPadPos`.

### 4.3 Boss Defeat Cutscene ("KO Stagger → Spiral Pop", ~1.6s, skippable)
- **Hit-Stop (`0.12s`):** Camera zooms slightly toward the boss (`FOV 54 → 46`) as Boss HP hits `0`.
- **Stagger (`0.55s`):** Boss shakes horizontally, pitches backward (`-25°`), flashes white twice with smoke puffs, and a bold **`KO!`** banner punches in.
- **Spiral Pop (`0.95s`):** Boss rises (`+14` studs), spins rapidly (`+720°` yaw), and shrinks to `0.05` scale, ending in a bright starburst shockwave + celebratory particle burst.

### 4.4 Reward Cutscene (After Defeat Cutscene, skippable)
- **First-Time Defeat ("New Surf Buddy"):**
  - Camera frames a mini-scaled version (`5` studs tall) of the defeated boss hopping at center stage with golden radial light rays behind it.
  - Clean Reward Card slides in showing: **`NEW SURF BUDDY!`**, Boss Name, buff pills (`+X% Speed`, `+Y% Clash`, `+Z Luck`), an **`AUTO-EQUIPPED!`** badge if a slot was open, and a **`CONTINUE`** button (auto-advances after `2.4s`).
- **Rematch Defeat:**
  - Brief `0.9s` **`GATE CLEARED!`** banner + burst VFX, then returns to the mountain slope to finish the roll.

### 4.5 Player Defeat Sequence (Player HP = 0)
- Boss performs a heavy slam + Roar; player avatar tumbles backward (`GuardianFightMath.Knockback`), **`DEFEATED!`** banner displays with a helpful hint (`"Train Power or hit Perfect timing!"`), and the roll ends at `gatePos`.

---

## 5. Module Boundaries & File Changes

| File | Responsibility |
|---|---|
| `src/ReplicatedStorage/Shared/GuardianClashMath.luau` | Pure combat math: `ComputeBattleStats`, `BarMultiplier`, `BonusMultiplier`, `SimulateTurnBattle` (shared by client & server). Keeps `FindBlockingBiome`. |
| `src/ReplicatedStorage/Shared/GuardianFightMath.luau` | Pure timing & animation math: `TimingBarPosition`, `BonusRingAngle`, `EvaluateBonusHit`, `DefeatSpiralSample`. |
| `src/ServerScriptService/RollService.luau` | Updates `ResolveClash` to validate & replay `turns` via `GuardianClashMath.SimulateTurnBattle`. |
| `src/StarterPlayer/StarterPlayerScripts/Client/GuardianClashUI.luau` | Rebuilt UI controller: Blue/Red split intro + curtain open, Top VS HP bars (below topbar), Vertical timing bar + live damage preview, Circular bonus ring + countdown + `STRIKE!` button, floating damage popups, KO banner, Reward Card. |
| `src/StarterPlayer/StarterPlayerScripts/Client/GuardianFightDirector.luau` | Orchestrates intro curtain, player avatar staging (hide/restore egg & character root), turn-based loop, procedural placeholder animations, defeat cutscene, reward cutscene, and clean exit back to slope. |
| `tests/` | Headless unit tests verifying `GuardianClashMath.SimulateTurnBattle` (skill bridge, anti-cheat clamping, turn pacing) and `GuardianFightMath` (bar oscillation, bonus ring angular wrap-around, defeat spiral curve). |

---

## 6. Verification Plan
1. **Headless Unit Tests:** Run Luau tests covering:
   - `BarMultiplier` & `BonusMultiplier` boundary values and clamping.
   - `SimulateTurnBattle` across power ratios (`1.5`, `1.0`, `0.78`, `0.65`) and invalid/spoofed inputs.
   - `EvaluateBonusHit` angle wrap-around (`355°` vs `5°` = `10°` → Perfect).
   - `DefeatSpiralSample` endpoints (`alpha = 0` and `alpha = 1`).
2. **Roblox Studio Playtest:**
   - Trigger a Guardian encounter on a fresh roll and verify:
     - Blue/Red split intro displays player avatar + boss model and opens like a curtain.
     - Top VS HP bars sit cleanly below the Roblox topbar without clipping.
     - Vertical moving bar stops on click/Space and shows live damage preview.
     - Circular bonus ring appears during windup, awards `+25%`/`+50%` on hit, and deals damage.
     - Boss counterattacks when surviving; defeat cutscene + reward cutscene play when Boss HP hits `0`.
     - Player character, egg, and camera restore cleanly to the mountain slope after win or loss.
