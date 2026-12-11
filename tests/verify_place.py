import re
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PLACE_PATH = ROOT / "RollAnEggDownAMountain.rbxlx"
SRC = ROOT / "src"


def get_prop(item: ET.Element, name: str):
    props = item.find("Properties")
    if props is None:
        return None
    for p in props:
        if p.attrib.get("name") == name:
            return p
    return None


def find_child(parent: ET.Element, name: str):
    for child in parent:
        if child.tag == "Item":
            p = get_prop(child, "Name")
            if p is not None and p.text == name:
                return child
    return None


def find_descendant(parent: ET.Element, name: str):
    for child in parent.iter("Item"):
        if child is parent:
            continue
        p = get_prop(child, "Name")
        if p is not None and p.text == name:
            return child
    return None


def get_cframe_y(item: ET.Element) -> float:
    cf = get_prop(item, "CFrame")
    assert cf is not None, "Missing CFrame"
    y_el = cf.find("Y")
    assert y_el is not None and y_el.text is not None, "Missing CFrame.Y"
    return float(y_el.text)


def get_world_bounds(node: ET.Element) -> tuple[float, float, float, float, float, float]:
    xs, ys, zs = [], [], []
    cf_axes = ("X", "Y", "Z", "R00", "R01", "R02", "R10", "R11", "R12", "R20", "R21", "R22")
    for it in node.iter("Item"):
        if it.attrib.get("class") in ("Part", "WedgePart", "MeshPart", "UnionOperation"):
            cf_el = get_prop(it, "CFrame")
            sz_el = get_prop(it, "size")
            if cf_el is not None and sz_el is not None:
                cf = [float(cf_el.find(a).text) for a in cf_axes]
                sz = [float(sz_el.find(a).text) for a in ("X", "Y", "Z")]
                hx, hy, hz = sz[0] * 0.5, sz[1] * 0.5, sz[2] * 0.5
                for sx in (-hx, hx):
                    for sy in (-hy, hy):
                        for szz in (-hz, hz):
                            xs.append(cf[0] + cf[3] * sx + cf[4] * sy + cf[5] * szz)
                            ys.append(cf[1] + cf[6] * sx + cf[7] * sy + cf[8] * szz)
                            zs.append(cf[2] + cf[9] * sx + cf[10] * sy + cf[11] * szz)
    assert xs, f"No geometric bounds found for {get_prop(node, 'Name')}"
    return (min(xs), max(xs), min(ys), max(ys), min(zs), max(zs))


def aabb_intersects(a: tuple[float, float, float, float, float, float], b: tuple[float, float, float, float, float, float]) -> bool:
    return (
        a[0] < b[1] and a[1] > b[0]
        and a[2] < b[3] and a[3] > b[2]
        and a[4] < b[5] and a[5] > b[4]
    )


def verify_script(parent: ET.Element, name: str, cls: str, path: Path, label: str):
    scr = find_child(parent, name)
    assert scr is not None and scr.attrib.get("class") == cls, f"Missing {label}"
    src = get_prop(scr, "Source")
    expected_src = path.read_text(encoding="utf-8")
    assert src is not None and src.text is not None, f"Empty {label}"
    assert src.text == expected_src, f"Source mismatch for {label} ({path})"


def verify_basepart_xml(item: ET.Element):
    cls = item.attrib.get("class")
    name_el = get_prop(item, "Name")
    name = name_el.text if name_el is not None else cls
    assert get_prop(item, "Color") is None, f"{name}: must use Color3uint8, not Color3 Color"
    c3 = get_prop(item, "Color3uint8")
    assert c3 is not None and c3.tag == "Color3uint8", f"{name}: missing Color3uint8"
    assert get_prop(item, "size") is not None and get_prop(item, "size").tag == "Vector3", f"{name}: missing Vector3 size"
    for tok in ("TopSurface", "BottomSurface", "Material"):
        s = get_prop(item, tok)
        if s is not None:
            assert s.tag == "token", f"{name}: {tok} must be <token>"


def parse_expected_pet_models() -> set[str]:
    src = (SRC / "ReplicatedStorage/Config/PetsConfig.luau").read_text(encoding="utf-8")
    return set(re.findall(r'ModelName\s*=\s*"([^"]+)"', src))


def parse_expected_egg_models() -> set[str]:
    src = (SRC / "ReplicatedStorage/Config/EggsConfig.luau").read_text(encoding="utf-8")
    return set(re.findall(r'ModelName\s*=\s*"([^"]+)"', src))


def main():
    assert PLACE_PATH.exists(), f"{PLACE_PATH.name} missing"
    raw_xml = PLACE_PATH.read_text(encoding="utf-8")
    root = ET.fromstring(raw_xml)
    assert root.tag == "roblox", f"Unexpected root tag: {root.tag}"

    # Verify unique referents across the place
    seen_refs: set[str] = set()
    for item in root.iter("Item"):
        ref = item.attrib.get("referent")
        assert ref, f"Missing referent on {item.attrib.get('class')}"
        assert ref not in seen_refs, f"Duplicate referent: {ref}"
        seen_refs.add(ref)
        if item.attrib.get("class") in ("Part", "SpawnLocation"):
            verify_basepart_xml(item)

    # Verify SharedStrings completeness
    ss_elem = root.find("SharedStrings")
    assert ss_elem is not None, "Missing <SharedStrings> block"
    defined_md5 = {el.attrib.get("md5") for el in ss_elem if el.tag == "SharedString"}
    for el in root.iter("SharedString"):
        if el.getparent() if hasattr(el, "getparent") else None is ss_elem:
            continue
        if "md5" in el.attrib:
            continue
        h = (el.text or "").strip()
        if h:
            assert h in defined_md5, f"Missing SharedString definition for md5 {h}"

    ws = find_child(root, "Workspace")
    assert ws is not None, "Workspace missing"
    se = get_prop(ws, "StreamingEnabled")
    assert se is not None and se.text == "false", "StreamingEnabled must be false"

    summit_spawn = find_child(ws, "SummitSpawn")
    assert summit_spawn is not None, "SummitSpawn missing"
    assert summit_spawn.attrib.get("class") == "SpawnLocation", "SummitSpawn must be SpawnLocation"
    neutral = get_prop(summit_spawn, "Neutral")
    assert neutral is not None and neutral.text == "true", "SummitSpawn.Neutral must be true"
    summit_spawn_tr = get_prop(summit_spawn, "Transparency")
    assert summit_spawn_tr is not None and float(summit_spawn_tr.text) == 1.0, "SummitSpawn must be invisible"
    summit_spawn_cc = get_prop(summit_spawn, "CanCollide")
    assert summit_spawn_cc is not None and summit_spawn_cc.text == "false", "SummitSpawn must have CanCollide=false"
    assert abs(get_cframe_y(summit_spawn) - 1450.5) < 0.1, "SummitSpawn must be at Y=1450.5"

    plots = find_child(ws, "Plots")
    assert plots is not None, "Plots folder missing"
    plot_items = [c for c in plots if c.tag == "Item"]
    assert len(plot_items) == 5, f"Expected 5 plots, got {len(plot_items)}"
    expected_floor_size = None
    expected_back_z = None
    for i in range(1, 6):
        plot = find_child(plots, f"Plot_{i}")
        assert plot is not None, f"Plot_{i} missing"
        floor = find_child(plot, "Floor")
        assert floor is not None, f"Plot_{i}.Floor missing"
        assert abs(get_cframe_y(floor) - 1450.5) < 0.1, f"Plot_{i} must be at Y=1450"
        floor_sz = get_prop(floor, "size")
        assert floor_sz is not None, f"Plot_{i}.Floor missing size"
        fsz = tuple(float(floor_sz.find(a).text) for a in "XYZ")
        if expected_floor_size is None:
            expected_floor_size = fsz
        else:
            assert all(abs(a - b) < 1e-4 for a, b in zip(fsz, expected_floor_size)), (
                f"Plot_{i}.Floor size {fsz} differs from Plot_1 {expected_floor_size}"
            )
        floor_tr = get_prop(floor, "Transparency")
        assert floor_tr is not None and float(floor_tr.text) == 1.0, f"Plot_{i}.Floor must be invisible"
        sp = find_child(plot, "SpawnPoint")
        assert sp is not None, f"Plot_{i}.SpawnPoint missing"
        sp_tr = get_prop(sp, "Transparency")
        assert sp_tr is not None and float(sp_tr.text) == 1.0, f"Plot_{i}.SpawnPoint must be invisible"
        assert find_descendant(plot, "ClaimPad") is None, f"Plot_{i}.ClaimPad should be removed"
        assert find_descendant(plot, "ClaimPrompt") is None, f"Plot_{i}.ClaimPrompt should be removed"
        assert find_child(plot, "PlotUpgradeSign") is not None, f"Plot_{i}.PlotUpgradeSign missing"
        sign_face = find_child(find_child(plot, "PlotUpgradeSign"), "Face")
        assert sign_face is not None, f"Plot_{i}.PlotUpgradeSign.Face missing"
        assert not any(el.attrib.get("class") == "Attachment" for el in sign_face.iter("Item")), (
            f"Plot_{i}.PlotUpgradeSign.Face must not contain Attachment (e.g. UpgradePromptSpot)"
        )
        assert find_descendant(plot, "FencePrompt") is not None, f"Plot_{i}.FencePrompt missing"
        plot_gui = find_descendant(plot, "PlotUpgradeGui")
        assert plot_gui is not None, f"Plot_{i}.PlotUpgradeGui missing"
        for gui_lbl in ("CurSlots", "ArrowLabel", "NextSlots", "PawIcon", "ActionBox", "PriceText"):
            assert find_descendant(plot_gui, gui_lbl) is not None, f"Plot_{i}.PlotUpgradeGui.{gui_lbl} missing"
        training_area = find_child(plot, "TrainingArea")
        assert training_area is not None, f"Plot_{i}.TrainingArea missing"
        training_spot = find_descendant(training_area, "TrainingSpot")
        assert training_spot is not None, f"Plot_{i}.TrainingArea.TrainingSpot missing"
        assert find_descendant(training_area, "TrainPrompt") is None, f"Plot_{i}.TrainingArea.TrainPrompt should be removed"
        assert find_descendant(training_area, "StandModel") is not None, f"Plot_{i}.TrainingArea.StandModel missing"
        upgrade_btn = find_child(training_area, "UpgradeButton")
        assert upgrade_btn is not None, f"Plot_{i}.TrainingArea.UpgradeButton missing"
        floor_z = float(get_prop(floor, "CFrame").find("Z").text)
        back_z = floor_z + fsz[2] * 0.5
        if expected_back_z is None:
            expected_back_z = back_z
        else:
            assert abs(back_z - expected_back_z) < 1e-4, (
                f"Plot_{i} back Z={back_z} differs from Plot_1 {expected_back_z}"
            )
        sf_z = float(get_prop(sign_face, "CFrame").find("Z").text)
        ub_z = float(get_prop(upgrade_btn, "CFrame").find("Z").text)
        ts_z = float(get_prop(training_spot, "CFrame").find("Z").text)
        assert sf_z < floor_z - 22.0, f"Plot_{i}.PlotUpgradeSign.Face Z={sf_z} must be outside front fence (< {floor_z - 22.0})"
        assert abs(ub_z - (floor_z - 36.5)) < 0.1, f"Plot_{i}.UpgradeButton Z={ub_z} expected {floor_z - 36.5}"
        assert abs(ts_z - (floor_z - 29.0)) < 0.1, f"Plot_{i}.TrainingSpot Z={ts_z} expected {floor_z - 29.0}"
        assert find_descendant(training_area, "UpgradeStandPrompt") is not None, f"Plot_{i}.TrainingArea.UpgradeStandPrompt missing"
        assert find_descendant(training_area, "PriceBillboard") is not None, f"Plot_{i}.TrainingArea.PriceBillboard missing"
        assert find_descendant(plot, "CashSign") is None, f"Plot_{i}.CashSign should be removed"
        assert find_descendant(plot, "OwnerSign") is None, f"Plot_{i}.OwnerSign should be removed"
        assert find_child(plot, "Fence") is not None, f"Plot_{i}.Fence missing"
        owner_anchor = find_child(plot, "OwnerBillboardAnchor")
        assert owner_anchor is not None, f"Plot_{i}.OwnerBillboardAnchor missing"
        owner_bb = find_child(owner_anchor, "PlotOwnerBillboard")
        assert owner_bb is not None and owner_bb.attrib.get("class") == "BillboardGui", (
            f"Plot_{i}.OwnerBillboardAnchor.PlotOwnerBillboard missing"
        )
        bb_enabled = get_prop(owner_bb, "Enabled")
        assert bb_enabled is not None and bb_enabled.text == "false", f"Plot_{i}.PlotOwnerBillboard.Enabled must be false"
        bb_aot = get_prop(owner_bb, "AlwaysOnTop")
        assert bb_aot is not None and bb_aot.text == "false", f"Plot_{i}.PlotOwnerBillboard.AlwaysOnTop must be false"
        bb_size = get_prop(owner_bb, "Size")
        assert bb_size is not None, f"Plot_{i}.PlotOwnerBillboard.Size missing"
        assert (
            float(bb_size.find("XS").text) > 0
            and int(bb_size.find("XO").text) == 0
            and float(bb_size.find("YS").text) > 0
            and int(bb_size.find("YO").text) == 0
        ), f"Plot_{i}.PlotOwnerBillboard.Size must use stud Scale (XO=0, YO=0)"
        avatar_frame = find_child(owner_bb, "AvatarFrame")
        assert avatar_frame is not None, f"Plot_{i}.PlotOwnerBillboard.AvatarFrame missing"
        assert find_child(avatar_frame, "UIAspectRatioConstraint") is not None, (
            f"Plot_{i}.PlotOwnerBillboard.AvatarFrame.UIAspectRatioConstraint missing"
        )
        assert find_child(avatar_frame, "AvatarImage") is not None, f"Plot_{i}.PlotOwnerBillboard.AvatarFrame.AvatarImage missing"
        owner_name = find_child(owner_bb, "OwnerName")
        assert owner_name is not None, f"Plot_{i}.PlotOwnerBillboard.OwnerName missing"
        plot_income = find_child(owner_bb, "PlotIncome")
        assert plot_income is not None, f"Plot_{i}.PlotOwnerBillboard.PlotIncome missing"
        for child_el in (avatar_frame, owner_name, plot_income):
            for prop_name in ("Position", "Size"):
                udim2 = get_prop(child_el, prop_name)
                assert udim2 is not None and int(udim2.find("XO").text) == 0 and int(udim2.find("YO").text) == 0, (
                    f"Plot_{i}.PlotOwnerBillboard.{get_prop(child_el, 'Name').text}.{prop_name} must use Scale (XO=0, YO=0)"
                )
        pads = find_child(plot, "Pads")
        assert pads is not None, f"Plot_{i}.Pads missing"
        for pad_i in range(1, 17):
            pad_el = find_child(pads, f"Pad_{pad_i}")
            assert pad_el is not None, f"Plot_{i}.Pads.Pad_{pad_i} missing"
            pad_tr = get_prop(pad_el, "Transparency")
            assert pad_tr is not None and float(pad_tr.text) == 1.0, f"Plot_{i}.Pads.Pad_{pad_i} must be invisible"

    shop = find_child(ws, "Shop")
    assert shop is not None, "Shop missing"
    assert find_descendant(shop, "ShopPrompt") is not None, "ShopPrompt missing"
    food_shop = find_child(shop, "FoodShop")
    assert food_shop is not None, "Shop.FoodShop template model missing"
    assert find_child(food_shop, "ZonePad") is not None, "Shop.FoodShop.ZonePad missing"
    assert find_child(food_shop, "ActivationCircle") is not None, "Shop.FoodShop.ActivationCircle missing"
    shop_bb = find_descendant(shop, "Label")
    assert shop_bb is not None and shop_bb.attrib.get("class") == "BillboardGui", "Shop sign BillboardGui missing"
    shop_lbl = find_child(shop_bb, "Text")
    assert shop_lbl is not None and get_prop(shop_lbl, "Text").text == "TRAILS", "Shop sign must say TRAILS"

    summit_plaza = find_child(ws, "SummitPlaza")
    assert summit_plaza is not None, "SummitPlaza missing"
    sell_place = find_child(summit_plaza, "SellPlace") or find_child(ws, "SellPlace")
    assert sell_place is not None, "SellPlace missing"
    assert find_descendant(sell_place, "SellPrompt") is not None, "SellPrompt missing"
    assert find_child(sell_place, "Tent Roof") is not None, "SellPlace.Tent Roof missing"
    assert find_child(sell_place, "Wood") is not None, "SellPlace.Wood missing"
    assert find_child(sell_place, "ZonePad") is not None, "SellPlace.ZonePad missing"
    assert find_child(sell_place, "ActivationCircle") is not None, "SellPlace.ActivationCircle missing"
    sell_bb = find_descendant(sell_place, "Label")
    assert sell_bb is not None and sell_bb.attrib.get("class") == "BillboardGui", "SellPlace sign BillboardGui missing"
    sell_lbl = find_child(sell_bb, "Text")
    assert sell_lbl is not None and get_prop(sell_lbl, "Text").text == "SELL", "SellPlace sign must say SELL"

    assert find_child(ws, "TrainingStations") is None, "TrainingStations should be removed"

    for no_bb_name in ("LaunchRamp", "MountainZones"):
        no_bb_node = find_child(ws, no_bb_name)
        assert no_bb_node is not None, f"{no_bb_name} missing"
        assert not any(el.attrib.get("class") == "BillboardGui" for el in no_bb_node.iter("Item")), (
            f"{no_bb_name} should not contain BillboardGui"
        )

    for el in plots.iter("Item"):
        if el.attrib.get("class") == "BillboardGui":
            bb_name = get_prop(el, "Name")
            assert bb_name is not None and bb_name.text in ("PriceBillboard", "PlotOwnerBillboard"), (
                f"Unexpected BillboardGui in Plots: {bb_name.text if bb_name is not None else None}"
            )

    ramp = find_child(ws, "LaunchRamp")
    assert ramp is not None, "LaunchRamp missing"
    roll_strip = find_child(ramp, "RollStrip")
    assert roll_strip is not None, "RollStrip missing in LaunchRamp"
    rs_sz = get_prop(roll_strip, "size")
    assert rs_sz is not None and abs(float(rs_sz.find("X").text) - 140.0) < 0.1, "RollStrip width must be 140"
    cross_line = find_child(ramp, "CrossLine")
    assert cross_line is not None, "CrossLine missing in LaunchRamp"
    cl_z = float(get_prop(cross_line, "CFrame").find("Z").text)
    assert abs(cl_z - (-65.0)) < 0.1, f"CrossLine must sit on grass-to-strip boundary Z=-65, got {cl_z}"
    beam_vis = find_child(cross_line, "BeamVisual")
    assert beam_vis is not None and beam_vis.attrib.get("class") == "Beam", "CrossLine.BeamVisual missing"
    assert abs(float(get_prop(beam_vis, "Width0").text) - 140.0) < 0.1, "BeamVisual.Width0 must be 140"
    visual_folder = find_child(cross_line, "Visual")
    assert visual_folder is not None and len([c for c in visual_folder if c.tag == "Item"]) == 70, "CrossLine.Visual must have 70 dashes"
    assert find_child(ramp, "RimBarrier") is not None, "RimBarrier missing in LaunchRamp"

    summit_plaza = find_child(ws, "SummitPlaza")
    assert summit_plaza is not None, "SummitPlaza missing"
    summit_walls = find_child(summit_plaza, "SummitWalls")
    assert summit_walls is not None and len([c for c in summit_walls if c.tag == "Item"]) >= 16, "SummitWalls missing"

    leaderboards = find_child(ws, "Leaderboards")
    assert leaderboards is not None, "Workspace.Leaderboards missing"
    wall_front_e = find_child(summit_walls, "Wall_Front_E")
    assert wall_front_e is not None, "Wall_Front_E missing"
    wall_front_e_bounds = get_world_bounds(wall_front_e)
    east_grass_bounds = [
        get_world_bounds(gt)
        for wall in summit_walls
        if wall.tag == "Item" and (get_prop(wall, "Name").text or "").startswith("Wall_E_")
        for gt in wall
        if gt.tag == "Item" and gt.attrib.get("class") == "UnionOperation"
    ]
    assert east_grass_bounds, "Expected Wall_E_* GrassTop geometry"
    for lb_name in ("Leaderboard_TopMoney", "Leaderboard_LuckiestRoll", "Leaderboard_MostEggs"):
        lb_model = find_child(leaderboards, lb_name)
        assert lb_model is not None, f"Workspace.Leaderboards.{lb_name} missing"
        lb_bounds = get_world_bounds(lb_model)
        assert lb_bounds[4] > -58.0, f"{lb_name} min_z {lb_bounds[4]:.2f} overlaps Wall_Front_E (Z <= -58.0)"
        assert lb_bounds[5] < 14.0, f"{lb_name} max_z {lb_bounds[5]:.2f} overlaps Plot_5 (Z >= 14.0)"
        assert lb_bounds[3] < 1465.0, f"{lb_name} max_y {lb_bounds[3]:.2f} overlaps GrassTop (Y >= 1465.0)"
        assert not aabb_intersects(lb_bounds, wall_front_e_bounds), f"{lb_name} AABB intersects Wall_Front_E"
        for gt_bounds in east_grass_bounds:
            assert not aabb_intersects(lb_bounds, gt_bounds), f"{lb_name} AABB intersects Wall_E_* GrassTop"
        assert find_child(lb_model, "FrameBack") is not None, f"{lb_name}.FrameBack missing"
        assert find_child(lb_model, "AccentTrim") is not None, f"{lb_name}.AccentTrim missing"
        board_screen = find_child(lb_model, "BoardScreen")
        assert board_screen is not None, f"{lb_name}.BoardScreen missing"
        board_gui = find_child(board_screen, "BoardGui")
        assert board_gui is not None and board_gui.attrib.get("class") == "SurfaceGui", f"{lb_name}.BoardScreen.BoardGui missing"
        adornee_prop = get_prop(board_gui, "Adornee")
        assert adornee_prop is not None and adornee_prop.text == board_screen.attrib["referent"], f"{lb_name}.BoardGui.Adornee must reference BoardScreen"
        face_prop = get_prop(board_gui, "Face")
        assert face_prop is not None and face_prop.text == "3", f"{lb_name}.BoardGui.Face must be 3 (Left -> -X)"
        assert find_descendant(board_gui, "TitleLabel") is not None, f"{lb_name}.BoardGui TitleLabel missing"
        assert find_child(board_gui, "StatusLabel") is not None, f"{lb_name}.BoardGui.StatusLabel missing"
        rows_container = find_child(board_gui, "RowsContainer")
        assert rows_container is not None, f"{lb_name}.BoardGui.RowsContainer missing"
        assert find_child(rows_container, "UIListLayout") is not None, f"{lb_name}.RowsContainer.UIListLayout missing"
        for rank in range(1, 11):
            row = find_child(rows_container, f"Row_{rank}")
            assert row is not None, f"{lb_name}.RowsContainer.Row_{rank} missing"
            for row_child in ("RankLabel", "AvatarImage", "PlayerName", "ValueLabel"):
                assert find_child(row, row_child) is not None, f"{lb_name}.Row_{rank}.{row_child} missing"

    zones = find_child(ws, "MountainZones")
    assert zones is not None, "MountainZones missing"
    zone_items = [c for c in zones if c.tag == "Item"]
    assert len(zone_items) == 19, f"Expected 19 MountainZones, got {len(zone_items)}"
    first_name = get_prop(zone_items[0], "Name").text
    last_name = get_prop(zone_items[-1], "Name").text
    assert first_name == "Forest", f"Expected first zone Forest, got {first_name}"
    assert last_name == "EclipseKingdom", f"Expected last zone EclipseKingdom, got {last_name}"
    for zm in zone_items:
        zname = get_prop(zm, "Name").text
        sf = find_child(zm, "SlopeFloor")
        assert sf is not None, f"Missing SlopeFloor in {zname}"
        sf_sz = get_prop(sf, "size")
        assert sf_sz is not None and abs(float(sf_sz.find("X").text) - 140.0) < 0.1, f"SlopeFloor width in {zname} must be 140"
        ws_segs = find_child(zm, "WallSegments")
        assert ws_segs is not None and len([c for c in ws_segs if c.tag == "Item"]) >= 2, f"Missing WallSegments in {zname}"
        zp = find_child(zm, "ZoneProps")
        assert zp is not None and len([c for c in zp if c.tag == "Item"]) >= 4, f"Missing ZoneProps in {zname}"

    lighting = find_child(root, "Lighting")
    assert lighting is not None, "Lighting missing"
    fog_end = get_prop(lighting, "FogEnd")
    assert fog_end is not None and float(fog_end.text) == 100000.0, "Lighting.FogEnd must be 100000"
    atmo = find_child(lighting, "Atmosphere")
    assert atmo is not None, "Atmosphere missing"
    density = get_prop(atmo, "Density")
    assert density is not None and float(density.text) <= 0.12, "Atmosphere.Density must be <= 0.12"
    assert find_child(lighting, "Sky") is not None, "Lighting.Sky missing"
    cc = find_child(lighting, "ColorCorrectionEffect")
    assert cc is not None, "Lighting.ColorCorrectionEffect missing"
    cc_sat = get_prop(cc, "Saturation")
    assert cc_sat is not None and 0.0 <= float(cc_sat.text) <= 0.15, "ColorCorrectionEffect.Saturation must be in [0, 0.15]"
    env_diff = get_prop(lighting, "EnvironmentDiffuseScale")
    assert env_diff is not None and float(env_diff.text) >= 0.6, "Lighting.EnvironmentDiffuseScale must be >= 0.6"

    rep = find_child(root, "ReplicatedStorage")
    assert rep is not None, "ReplicatedStorage missing"
    cfg = find_child(rep, "Config")
    shared = find_child(rep, "Shared")
    rem = find_child(rep, "Remotes")
    assert cfg is not None and shared is not None and rem is not None

    # Verify extracted asset folders
    animals = find_child(rep, "Animals")
    assert animals is not None, "ReplicatedStorage.Animals missing"
    animal_names = {get_prop(c, "Name").text for c in animals if c.tag == "Item"}
    assert len(animal_names) >= 178, f"Expected >= 178 Animal models, got {len(animal_names)}"
    for model_name in parse_expected_pet_models():
        assert model_name in animal_names, f"Missing pet model in ReplicatedStorage.Animals: {model_name}"

    eggs = find_child(rep, "Eggs")
    assert eggs is not None, "ReplicatedStorage.Eggs missing"
    egg_names = {get_prop(c, "Name").text for c in eggs if c.tag == "Item"}
    for model_name in parse_expected_egg_models():
        assert model_name in egg_names, f"Missing egg model in ReplicatedStorage.Eggs: {model_name}"

    stands = find_child(rep, "PullUpStands")
    assert stands is not None and len([c for c in stands if c.tag == "Item"]) >= 20, "PullUpStands missing"
    muts = find_child(rep, "MutationTextures")
    assert muts is not None and find_child(muts, "Gold") is not None and find_child(muts, "Diamond") is not None, "MutationTextures missing"
    music = find_child(rep, "Music")
    assert music is not None and find_child(music, "Music") is not None and find_child(music, "ThrowSequence") is not None, "Music missing"

    for p in sorted((SRC / "ReplicatedStorage/Config").glob("*.luau")):
        verify_script(cfg, p.stem, "ModuleScript", p, f"Config.{p.stem}")

    for p in sorted((SRC / "ReplicatedStorage/Shared").glob("*.luau")):
        verify_script(shared, p.stem, "ModuleScript", p, f"Shared.{p.stem}")

    for ev in ("Data_Sync", "Notify", "Train_SetState", "Training_Bonus", "Rewards_Sync"):
        el = find_child(rem, ev)
        assert el is not None and el.attrib.get("class") == "RemoteEvent", f"Missing RemoteEvent {ev}"

    for fn in (
        "Train_Rep", "Training_TapBonus", "Roll_Start", "Roll_Finish",
        "Shop_BuyEgg", "Shop_BuyTrail", "Shop_EquipTrail", "Shop_BuyStand", "Player_SetThrowPower",
        "Plot_PlacePet", "Plot_PickUpPet", "Plot_SellPet", "Plot_SellAll",
        "Plot_EquipBest", "Plot_UpgradeFence", "Plot_UpgradeStand",
        "Rewards_GetState", "Rewards_ClaimGift", "Rewards_ClaimDaily",
        "Settings_Update", "Settings_RedeemCode",
    ):
        el = find_child(rem, fn)
        assert el is not None and el.attrib.get("class") == "RemoteFunction", f"Missing RemoteFunction {fn}"

    sss = find_child(root, "ServerScriptService")
    assert sss is not None, "ServerScriptService missing"
    for p in sorted((SRC / "ServerScriptService").glob("*.luau")):
        if p.name.endswith(".server.luau"):
            exp_name, exp_cls = p.name[:-12], "Script"
        else:
            exp_name, exp_cls = p.stem, "ModuleScript"
        verify_script(sss, exp_name, exp_cls, p, f"ServerScriptService.{exp_name}")

    sp = find_child(root, "StarterPlayer")
    assert sp is not None, "StarterPlayer missing"
    sps = find_child(sp, "StarterPlayerScripts")
    assert sps is not None, "StarterPlayerScripts missing"
    client_folder = find_child(sps, "Client")
    assert client_folder is not None, "StarterPlayerScripts.Client missing"
    for p in sorted((SRC / "StarterPlayer/StarterPlayerScripts/Client").glob("*.luau")):
        if p.name.endswith(".client.luau"):
            exp_name, exp_cls = p.name[:-12], "LocalScript"
        else:
            exp_name, exp_cls = p.stem, "ModuleScript"
        verify_script(client_folder, exp_name, exp_cls, p, f"Client.{exp_name}")

    print("PLACE VERIFICATION PASSED")


if __name__ == "__main__":
    main()
