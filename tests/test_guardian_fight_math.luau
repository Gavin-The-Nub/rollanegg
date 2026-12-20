--!strict
local Runner = require("./luau_test_runner")
Runner.installShims()

local GuardianFightMath = Runner.loadLuau("src/ReplicatedStorage/Shared/GuardianFightMath.luau", {
	script = { Name = "GuardianFightMath", Parent = {} },
})

-- Phases (first encounter vs rematch)
local pFirst = GuardianFightMath.Phases(true, 4.0)
Runner.assertEq(#pFirst, 5, "First encounter has 5 phases")
Runner.assertEq(pFirst[1].name, "Approach", "Phase 1 is Approach")
Runner.assertEq(pFirst[2].name, "Reveal", "Phase 2 is Reveal")
Runner.assertEq(pFirst[3].name, "FaceOff", "Phase 3 is FaceOff")
Runner.assertEq(pFirst[4].name, "Clash", "Phase 4 is Clash")
Runner.assertEq(pFirst[5].name, "Resolve", "Phase 5 is Resolve")

local cursor = 0
for _, ph in ipairs(pFirst) do
	Runner.assertNear(ph.start, cursor, 1e-4, "Phases are contiguous")
	Runner.assertTrue(ph.duration > 0, "Phase duration > 0")
	cursor += ph.duration
end
Runner.assertNear(cursor, 0.6 + 1.6 + 0.8 + 4.0 + 1.8, 1e-4, "Total first-encounter duration matches budget")

local pRematch = GuardianFightMath.Phases(false, 4.0)
Runner.assertEq(#pRematch, 4, "Rematch omits Reveal (4 phases)")
for _, ph in ipairs(pRematch) do
	Runner.assertTrue(ph.name ~= "Reveal", "Rematch has no Reveal phase")
end

-- TimeScale
Runner.assertNear(GuardianFightMath.TimeScale("Approach", 0), 1.0, 1e-4, "Approach starts at 1.0")
Runner.assertTrue(GuardianFightMath.TimeScale("Approach", 1) < 0.25, "Approach slows below 0.25")
Runner.assertNear(GuardianFightMath.TimeScale("HitStop", 0.5), 0.05, 1e-4, "HitStop is 0.05")

-- TapPunch caps & comboFlash
local tp5 = GuardianFightMath.TapPunch(5, 1.0)
local tp6 = GuardianFightMath.TapPunch(6, 1.0)
Runner.assertTrue(tp5.comboFlash == true, "Every 5th tap triggers comboFlash")
Runner.assertTrue(tp6.comboFlash == false, "Non-5th tap does not trigger comboFlash")

local tpHuge = GuardianFightMath.TapPunch(1000000, 100.0)
Runner.assertTrue(tpHuge.shake <= 1.0, "TapPunch shake is capped")
Runner.assertTrue(tpHuge.fovPunch <= 6.0, "TapPunch fovPunch is capped")
Runner.assertTrue(tpHuge.shockwaveRadius <= 18.0, "TapPunch shockwaveRadius is capped")

-- NeedleFraction
Runner.assertNear(GuardianFightMath.NeedleFraction(0), 0.06, 1e-4, "NeedleFraction low clamp")
Runner.assertNear(GuardianFightMath.NeedleFraction(10), 0.94, 1e-4, "NeedleFraction high clamp")
Runner.assertNear(GuardianFightMath.NeedleFraction(1.0), 0.5, 1e-4, "NeedleFraction(1.0) == 0.5")

-- Knockback
local kbOff0, kbSpin0 = GuardianFightMath.Knockback(0, 18, 8)
local kbOffMid, _ = GuardianFightMath.Knockback(0.5, 18, 8)
local kbOff1, kbSpin1 = GuardianFightMath.Knockback(1, 18, 8)
Runner.assertNear(kbOff0.Y, 0, 1e-4, "Knockback starts on ground")
Runner.assertTrue(kbOffMid.Y > 4, "Knockback arcs into the air")
Runner.assertNear(kbOff1.Y, 0, 1e-4, "Knockback returns to ground")
Runner.assertNear(math.abs(kbOff1.Z), 18, 1e-4, "Knockback travels full distance")
Runner.assertTrue(kbSpin1 > kbSpin0, "Knockback spin increases")

-- BossStagger
local bs0 = GuardianFightMath.BossStagger(0)
local bs1 = GuardianFightMath.BossStagger(1)
Runner.assertNear(bs0.dissolve, 0, 1e-4, "BossStagger starts undissolved")
Runner.assertNear(bs1.dissolve, 1, 1e-4, "BossStagger(1).dissolve == 1")
Runner.assertTrue(bs1.pushBack > 0 and bs1.scale < 0.25, "BossStagger pushes back and shrinks")

-- IntroDuration (always > 0 so rematches still get a brisk cutscene)
Runner.assertNear(GuardianFightMath.IntroDuration(true), 2.0, 1e-4, "First encounter intro is 2.0s")
Runner.assertNear(GuardianFightMath.IntroDuration(false), 1.1, 1e-4, "Rematch intro is 1.1s")

-- ClashBeamGeometry
local pOrig = Vector3.new(0, 10, 0)
local bOrig = Vector3.new(0, 10, -20)
local geoMid = GuardianFightMath.ClashBeamGeometry(pOrig, bOrig, 0.5)
Runner.assertNear(geoMid.corePos.Z, -10, 1e-4, "0.5 fraction places core at midpoint")
Runner.assertNear(geoMid.playerLen, 10, 1e-4, "playerLen == 10 at midpoint")
Runner.assertNear(geoMid.bossLen, 10, 1e-4, "bossLen == 10 at midpoint")

local geoClamped = GuardianFightMath.ClashBeamGeometry(pOrig, bOrig, 5.0)
Runner.assertTrue(geoClamped.corePos.Z <= -1.0 and geoClamped.corePos.Z >= -19.0, "corePos stays clamped inside [0.06, 0.94]")

-- PlayerAttackPose
local atk1 = GuardianFightMath.PlayerAttackPose(1, 0.05)
local atk2 = GuardianFightMath.PlayerAttackPose(2, 0.05)
local atkLate = GuardianFightMath.PlayerAttackPose(1, 1.0)
Runner.assertEq(atk1.side, 1, "Odd tap strikes with right side (1)")
Runner.assertEq(atk2.side, -1, "Even tap strikes with left side (-1)")
Runner.assertTrue(atk1.weight > 0.5, "Attack pose active right after tap")
Runner.assertNear(atkLate.weight, 0, 1e-4, "Attack pose decays to 0 after 0.22s")

-- BossAttackPulse
local pulseWindup = GuardianFightMath.BossAttackPulse(0.85, 0.85)
local pulseIdle = GuardianFightMath.BossAttackPulse(0.1, 0.85)
Runner.assertTrue(pulseWindup.active, "Boss attack active at interval boundary")
Runner.assertTrue(not pulseIdle.active, "Boss attack inactive at start of cycle")

local function vecMag(v: Vector3): number
	return math.sqrt(v.X * v.X + v.Y * v.Y + v.Z * v.Z)
end

-- ArenaLayout
local layout = GuardianFightMath.ArenaLayout()
Runner.assertNear(layout.origin.Y, 4000, 1e-4, "Default arena origin is at Y=4000")
Runner.assertNear(layout.playerPadPos.Y, layout.bossPadPos.Y, 1e-4, "Player and boss pads are level")
Runner.assertTrue(vecMag(layout.bossPadPos - layout.playerPadPos) > 20, "Pads have clear diagonal separation")
Runner.assertTrue(layout.battleCamPos.Y > layout.playerPadPos.Y, "Battle camera sits above pad level")

-- BattleHpFractions
local pWinStart, bWinStart = GuardianFightMath.BattleHpFractions(1.25, 0.0)
local pWinEnd, bWinEnd = GuardianFightMath.BattleHpFractions(1.25, 1.0)
Runner.assertNear(pWinStart, 1.0, 1e-4, "Player starts at full HP")
Runner.assertNear(bWinStart, 1.0, 1e-4, "Boss starts at full HP")
Runner.assertTrue(bWinEnd < 0.18, "Winning ratio drains Boss HP near zero by end")
Runner.assertTrue(pWinEnd > 0.45, "Winning ratio keeps Player HP healthy")

local _, bLoseEnd = GuardianFightMath.BattleHpFractions(0.6, 1.0)
local pLoseEnd, _ = GuardianFightMath.BattleHpFractions(0.6, 1.0)
Runner.assertTrue(pLoseEnd < 0.18, "Losing ratio drains Player HP near zero by end")
Runner.assertTrue(bLoseEnd > 0.25, "Losing ratio leaves Boss HP healthy")

-- ProjectilePosition & CaptureEggArc
local pFrom = Vector3.new(-10, 4000, 12)
local pTo = Vector3.new(10, 4000, -12)
local proj0 = GuardianFightMath.ProjectilePosition(0, pFrom, pTo, 3)
local projMid = GuardianFightMath.ProjectilePosition(0.5, pFrom, pTo, 3)
local proj1 = GuardianFightMath.ProjectilePosition(1, pFrom, pTo, 3)
Runner.assertNear(vecMag(proj0 - pFrom), 0, 1e-4, "Projectile starts at fromPos")
Runner.assertNear(projMid.Y, 4003, 1e-4, "Projectile peaks at +arcHeight")
Runner.assertNear(vecMag(proj1 - pTo), 0, 1e-4, "Projectile ends at toPos")

local capMid = GuardianFightMath.CaptureEggArc(0.5, pFrom, pTo)
Runner.assertTrue(capMid.Y > pFrom.Y + 8, "CaptureEggArc has high Pokeball-style lob")

-- CaptureWobbleAngle (3 wobbles, settles to 0 at start and end)
Runner.assertNear(GuardianFightMath.CaptureWobbleAngle(0), 0, 1e-4, "Wobble starts at 0")
Runner.assertNear(GuardianFightMath.CaptureWobbleAngle(1), 0, 1e-4, "Wobble ends at 0")
Runner.assertTrue(math.abs(GuardianFightMath.CaptureWobbleAngle(0.16)) > 0.15, "Wobble 1 tilts noticeably")
Runner.assertTrue(math.abs(GuardianFightMath.CaptureWobbleAngle(0.50)) > 0.15, "Wobble 2 tilts noticeably")
Runner.assertTrue(math.abs(GuardianFightMath.CaptureWobbleAngle(0.83)) > 0.10, "Wobble 3 tilts noticeably")

-- TimingBarPosition
Runner.assertNear(GuardianFightMath.TimingBarPosition(0, 1.0), 0, 1e-4, "TimingBar starts at 0")
Runner.assertNear(GuardianFightMath.TimingBarPosition(0.5, 1.0), 1.0, 1e-4, "TimingBar peaks at 1.0 at half period")
Runner.assertNear(GuardianFightMath.TimingBarPosition(1.0, 1.0), 0, 1e-4, "TimingBar returns to 0 at full period")

-- BonusRingAngle & EvaluateBonusHit (including 360/0 wrap-around)
Runner.assertNear(GuardianFightMath.BonusRingAngle(0, 45, 1.0), 45, 1e-4, "BonusRingAngle starts at startAngle")
Runner.assertNear(GuardianFightMath.BonusRingAngle(0.5, 0, 1.0), 180, 1e-4, "Half rotation == 180 deg")
Runner.assertEq(GuardianFightMath.EvaluateBonusHit(180, 180), "perfect", "Exact match is perfect")
Runner.assertEq(GuardianFightMath.EvaluateBonusHit(355, 5), "perfect", "Wrap-around 10 deg diff is perfect")
Runner.assertEq(GuardianFightMath.EvaluateBonusHit(20, 0), "great", "20 deg diff is great")
Runner.assertEq(GuardianFightMath.EvaluateBonusHit(340, 0), "great", "Wrap-around 20 deg diff is great")
Runner.assertEq(GuardianFightMath.EvaluateBonusHit(90, 0), "none", "90 deg diff is none")

-- DefeatSpiralSample
local sp0 = GuardianFightMath.DefeatSpiralSample(0)
local sp1 = GuardianFightMath.DefeatSpiralSample(1)
Runner.assertNear(sp0.heightOffset, 0, 1e-4, "Spiral starts at 0 height")
Runner.assertNear(sp0.scale, 1.0, 1e-4, "Spiral starts at 1.0 scale")
Runner.assertTrue(sp1.heightOffset >= 12, "Spiral rises upward")
Runner.assertTrue(sp1.yawRad >= math.pi * 3.5, "Spiral spins rapidly")
Runner.assertTrue(sp1.scale <= 0.1, "Spiral shrinks near zero")
Runner.assertNear(sp1.fade, 1.0, 1e-4, "Spiral fades to 1.0")

print("ALL test_guardian_fight_math PASS")
