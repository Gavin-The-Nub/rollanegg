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

print("ALL test_guardian_fight_math PASS")
