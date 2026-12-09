from __future__ import annotations
import math
import re
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).parent
SRC = ROOT / "src"
OUT = ROOT / "RollAnEggDownAMountain.rbxlx"

_ref_counter = 0


def next_ref() -> str:
    global _ref_counter
    _ref_counter += 1
    return f"RBX{_ref_counter:08X}"


def make_item(cls: str, name: str) -> tuple[ET.Element, ET.Element]:
    item = ET.Element("Item", {"class": cls, "referent": next_ref()})
    props = ET.SubElement(item, "Properties")
    n = ET.SubElement(props, "string", {"name": "Name"})
    n.text = name
    return item, props


def add_bool(props: ET.Element, name: str, val: bool):
    el = ET.SubElement(props, "bool", {"name": name})
    el.text = "true" if val else "false"


def add_float(props: ET.Element, name: str, val: float):
    el = ET.SubElement(props, "float", {"name": name})
    el.text = f"{val:.6g}"


def add_str(props: ET.Element, name: str, val: str):
    el = ET.SubElement(props, "string", {"name": name})
    el.text = val


def add_token(props: ET.Element, name: str, val: int):
    el = ET.SubElement(props, "token", {"name": name})
    el.text = str(val)


def add_color3(props: ET.Element, name: str, r: int, g: int, b: int):
    el = ET.SubElement(props, "Color3", {"name": name})
    ET.SubElement(el, "R").text = f"{r / 255.0:.5f}"
    ET.SubElement(el, "G").text = f"{g / 255.0:.5f}"
    ET.SubElement(el, "B").text = f"{b / 255.0:.5f}"


def add_color3uint8(props: ET.Element, name: str, r: int, g: int, b: int):
    el = ET.SubElement(props, "Color3uint8", {"name": name})
    el.text = str((0xFF << 24) | ((r & 0xFF) << 16) | ((g & 0xFF) << 8) | (b & 0xFF))


def add_vec3(props: ET.Element, name: str, x: float, y: float, z: float):
    el = ET.SubElement(props, "Vector3", {"name": name})
    ET.SubElement(el, "X").text = f"{x:.4f}"
    ET.SubElement(el, "Y").text = f"{y:.4f}"
    ET.SubElement(el, "Z").text = f"{z:.4f}"


def add_udim2(props: ET.Element, name: str, xs: float, xo: int, ys: float, yo: int):
    el = ET.SubElement(props, "UDim2", {"name": name})
    ET.SubElement(el, "XS").text = str(xs)
    ET.SubElement(el, "XO").text = str(xo)
    ET.SubElement(el, "YS").text = str(ys)
    ET.SubElement(el, "YO").text = str(yo)


def add_cframe(props: ET.Element, name: str, x: float, y: float, z: float, pitch_rad: float = 0.0, yaw_rad: float = 0.0):
    el = ET.SubElement(props, "CoordinateFrame", {"name": name})
    ET.SubElement(el, "X").text = f"{x:.4f}"
    ET.SubElement(el, "Y").text = f"{y:.4f}"
    ET.SubElement(el, "Z").text = f"{z:.4f}"
    cy, sy = math.cos(yaw_rad), math.sin(yaw_rad)
    cp, sp = math.cos(pitch_rad), math.sin(pitch_rad)
    # R = Ry(yaw) * Rx(pitch)
    ET.SubElement(el, "R00").text = f"{cy:.6f}"
    ET.SubElement(el, "R01").text = f"{sy * sp:.6f}"
    ET.SubElement(el, "R02").text = f"{sy * cp:.6f}"
    ET.SubElement(el, "R10").text = "0"
    ET.SubElement(el, "R11").text = f"{cp:.6f}"
    ET.SubElement(el, "R12").text = f"{-sp:.6f}"
    ET.SubElement(el, "R20").text = f"{-sy:.6f}"
    ET.SubElement(el, "R21").text = f"{cy * sp:.6f}"
    ET.SubElement(el, "R22").text = f"{cy * cp:.6f}"


def make_part(
    name: str,
    size: tuple[float, float, float],
    pos: tuple[float, float, float],
    color: tuple[int, int, int],
    material: int = 256,  # SmoothPlastic=256, Neon=288, Slate=800, Grass=1280
    transparency: float = 0.0,
    can_collide: bool = True,
    pitch_rad: float = 0.0,
    yaw_rad: float = 0.0,
    cls: str = "Part",
) -> ET.Element:
    part, props = make_item(cls, name)
    add_bool(props, "Anchored", True)
    add_bool(props, "CanCollide", can_collide)
    add_vec3(props, "size", *size)
    add_cframe(props, "CFrame", *pos, pitch_rad=pitch_rad, yaw_rad=yaw_rad)
    add_color3uint8(props, "Color3uint8", *color)
    add_token(props, "Material", material)
    add_float(props, "Transparency", transparency)
    add_token(props, "TopSurface", 0)
    add_token(props, "BottomSurface", 0)
    return part


def make_spawn_location(
    name: str,
    size: tuple[float, float, float],
    pos: tuple[float, float, float],
    color: tuple[int, int, int],
    transparency: float = 0.0,
) -> ET.Element:
    spawn = make_part(name, size, pos, color, transparency=transparency, cls="SpawnLocation")
    props = spawn.find("Properties")
    assert props is not None
    add_bool(props, "Neutral", True)
    return spawn


def make_billboard(
    text: str,
    color: tuple[int, int, int],
    offset_y: float = 6.0,
    w: int = 220,
    h: int = 70,
    label_name: str = "Text",
) -> ET.Element:
    bb, props = make_item("BillboardGui", "Label")
    add_udim2(props, "Size", 0, w, 0, h)
    add_vec3(props, "StudsOffset", 0, offset_y, 0)
    add_float(props, "MaxDistance", 4500.0)
    add_bool(props, "AlwaysOnTop", False)
    lbl, lprops = make_item("TextLabel", label_name)
    add_udim2(lprops, "Size", 1, 0, 1, 0)
    add_float(lprops, "BackgroundTransparency", 1.0)
    add_bool(lprops, "TextScaled", True)
    add_str(lprops, "Text", text)
    add_color3(lprops, "TextColor3", *color)
    add_float(lprops, "TextStrokeTransparency", 0.2)
    add_token(lprops, "Font", 18)  # GothamBold
    bb.append(lbl)
    return bb


def make_prompt(name: str, action: str, obj: str, dist: float = 12.0) -> ET.Element:
    pp, props = make_item("ProximityPrompt", name)
    add_str(props, "ActionText", action)
    add_str(props, "ObjectText", obj)
    add_float(props, "MaxActivationDistance", dist)
    add_bool(props, "RequiresLineOfSight", False)
    return pp


def make_script(cls: str, name: str, path: Path) -> ET.Element:
    item, props = make_item(cls, name)
    src = path.read_text(encoding="utf-8")
    el = ET.SubElement(props, "ProtectedString", {"name": "Source"})
    el.text = src
    return item


def parse_game_config() -> dict[str, float]:
    src = (SRC / "ReplicatedStorage/Config/GameConfig.luau").read_text(encoding="utf-8")
    keys = ("SlopeStartZ", "SlopeStartY", "SlopeEndZ", "SlopeEndY")
    cfg: dict[str, float] = {}
    for key in keys:
        m = re.search(rf"{key}\s*=\s*(-?\d+(?:\.\d+)?)", src)
        assert m is not None, f"Failed to parse {key} from GameConfig.luau"
        cfg[key] = float(m.group(1))
    return cfg


def parse_areas_from_luau() -> list[dict]:
    src = (SRC / "ReplicatedStorage/Config/AreasConfig.luau").read_text(encoding="utf-8")
    pattern = re.compile(
        r'\{\s*Key\s*=\s*"(\w+)",\s*Name\s*=\s*"([^"]+)",\s*Emoji\s*=\s*"([^"]+)",\s*Segments\s*=\s*(\d+),\s*Color\s*=\s*Color3\.fromRGB\((\d+),\s*(\d+),\s*(\d+)\),\s*BeaconHeight\s*=\s*(\d+)'
    )
    areas = []
    for m in pattern.finditer(src):
        areas.append({
            "key": m.group(1),
            "name": m.group(2),
            "emoji": m.group(3),
            "segments": int(m.group(4)),
            "color": (int(m.group(5)), int(m.group(6)), int(m.group(7))),
            "beacon": int(m.group(8)),
        })
    assert len(areas) == 19, f"Parsed {len(areas)} areas instead of 19"
    gcfg = parse_game_config()
    weights = [math.sqrt(a["segments"]) + 1.5 for a in areas]
    wsum = sum(weights)
    cur_z, cur_y = gcfg["SlopeStartZ"], gcfg["SlopeStartY"]
    total_dz = gcfg["SlopeStartZ"] - gcfg["SlopeEndZ"]
    total_dy = gcfg["SlopeStartY"] - gcfg["SlopeEndY"]
    for a, w in zip(areas, weights):
        frac = w / wsum
        a["sz"], a["sy"] = cur_z, cur_y
        cur_z -= total_dz * frac
        cur_y -= total_dy * frac
        a["ez"], a["ey"] = cur_z, cur_y
    return areas


def build():
    global _ref_counter
    _ref_counter = 0
    root = ET.Element("roblox", {"version": "4"})

    # Workspace
    ws, ws_props = make_item("Workspace", "Workspace")
    add_bool(ws_props, "StreamingEnabled", False)
    root.append(ws)

    # Summit Plaza (Y = 1450, Z = -75..85)
    summit, _ = make_item("Model", "SummitPlaza")
    summit.append(make_part("SummitDeck", (240, 12, 160), (0, 1444, 5), (90, 115, 95), material=1280))
    # Mountain base under summit
    summit.append(make_part("MountainCore", (260, 1450, 260), (0, 725, 55), (85, 85, 95), material=800))
    # Low safety curb along drop-off (height 1.5 so view is completely open!)
    summit.append(make_part("CurbWest", (95, 1.5, 2), (-72, 1450.75, -74), (160, 165, 175)))
    summit.append(make_part("CurbEast", (95, 1.5, 2), (72, 1450.75, -74), (160, 165, 175)))
    ws.append(summit)

    spawn = make_spawn_location("SummitSpawn", (12, 1, 12), (0, 1450.5, -25), (120, 220, 255), transparency=0.4)
    ws.append(spawn)

    # Launch Ramp dead-center at rim facing -Z
    ramp, _ = make_item("Model", "LaunchRamp")
    pad = make_part("LaunchPad", (26, 2, 24), (0, 1450.5, -65), (255, 165, 45), material=288)
    pad.append(make_prompt("RollPrompt", "Roll Egg", "Launch Ramp", 16.0))
    pad.append(make_billboard("ROLL EGG HERE!", (255, 220, 90), 8.0))
    ramp.append(pad)
    ws.append(ramp)

    # Shop on west summit flank facing -Z
    shop, _ = make_item("Model", "Shop")
    shop_base = make_part("ShopCounter", (28, 5, 14), (-78, 1452.5, -45), (50, 155, 95))
    shop_base.append(make_prompt("ShopPrompt", "Open Shop", "Egg & Gear Shop", 16.0))
    shop_base.append(make_billboard("EGG & GEAR SHOP", (120, 255, 145), 9.0))
    shop.append(shop_base)
    ws.append(shop)

    # Training Stations on east summit flank facing -Z
    train, _ = make_item("Model", "TrainingStations")
    for idx, x in enumerate((62, 82, 102), start=1):
        st = make_part(f"Station_{idx}", (12, 4, 10), (x, 1452, -48), (65, 145, 240))
        st.append(make_prompt("TrainPrompt", "Train Push Power", f"Training Bench #{idx}", 14.0))
        if idx == 2:
            st.append(make_billboard("TRAIN POWER", (120, 215, 255), 8.0))
        train.append(st)
    ws.append(train)

    # 5 Summit Plots arranged along the rim facing -Z
    plots, _ = make_item("Folder", "Plots")
    plot_positions = [(-95, 1450, 18), (-48, 1450, 24), (0, 1450, 36), (48, 1450, 24), (95, 1450, 18)]
    for p_idx, (px, py, pz) in enumerate(plot_positions, start=1):
        pm, _ = make_item("Model", f"Plot_{p_idx}")
        pm.append(make_part("Floor", (38, 1, 44), (px, py + 0.5, pz), (105, 115, 130)))
        sp = make_part("SpawnPoint", (6, 0.5, 6), (px, py + 1.0, pz - 16), (120, 255, 160), transparency=0.6, can_collide=False)
        pm.append(sp)

        # Claim cash pad facing the drop-off
        claim = make_part("ClaimPad", (8, 1.2, 8), (px - 12, py + 1.1, pz - 16), (80, 225, 110), material=288)
        claim.append(make_prompt("ClaimPrompt", "Claim Cash", "Plot Income", 12.0))
        claim.append(make_billboard("$0", (130, 255, 150), 5.0, 160, 50, label_name="CashSign"))
        pm.append(claim)

        # Fence upgrade pad
        fence = make_part("FencePad", (8, 1.2, 8), (px + 12, py + 1.1, pz - 16), (255, 195, 60))
        fence.append(make_prompt("FencePrompt", "Upgrade Slots", "Plot Upgrade", 12.0))
        fence.append(make_billboard("Empty Plot", (255, 255, 255), 5.0, 180, 50, label_name="OwnerSign"))
        pm.append(fence)

        # 16 Pet Pads (8 unlocked initially)
        pads, _ = make_item("Folder", "Pads")
        for pad_i in range(16):
            row = pad_i // 4
            col = pad_i % 4
            pad = make_part(
                f"Pad_{pad_i + 1}",
                (6, 0.8, 6),
                (px - 11.25 + col * 7.5, py + 1.1, pz - 6 + row * 7.5),
                (170, 180, 200),
                transparency=0.0 if pad_i < 8 else 0.7,
            )
            pads.append(pad)
        pm.append(pads)
        plots.append(pm)
    ws.append(plots)

    # 19-Zone Mountain Slope
    zones_folder, _ = make_item("Folder", "MountainZones")
    areas = parse_areas_from_luau()
    for a in areas:
        zm, _ = make_item("Model", a["key"])
        dz = a["sz"] - a["ez"]
        dy = a["sy"] - a["ey"]
        length = math.hypot(dz, dy)
        pitch = -math.atan2(dy, dz)
        cz = 0.5 * (a["sz"] + a["ez"])
        cy = 0.5 * (a["sy"] + a["ey"])

        # Main sloped floor
        zm.append(make_part("SlopeFloor", (190, 8, length + 2), (0, cy - 4, cz), a["color"], pitch_rad=pitch))
        # Canyon side cliffs & glowing neon guide rails
        zm.append(make_part("CliffWest", (30, 80, length + 2), (-110, cy + 24, cz), (70, 72, 82), material=800, pitch_rad=pitch))
        zm.append(make_part("CliffEast", (30, 80, length + 2), (110, cy + 24, cz), (70, 72, 82), material=800, pitch_rad=pitch))
        rail_mat = 288 if a["beacon"] > 0 else 256
        zm.append(make_part("RailWest", (4, 6, length + 2), (-93, cy + 3, cz), a["color"], material=rail_mat, pitch_rad=pitch))
        zm.append(make_part("RailEast", (4, 6, length + 2), (93, cy + 3, cz), a["color"], material=rail_mat, pitch_rad=pitch))

        # Zone entry arch & vertical light beacons for Mythic/Divine+ visibility from summit
        arch = make_part("ZoneBanner", (180, 4, 4), (0, a["sy"] + 20, a["sz"]), a["color"], material=288, can_collide=False)
        arch.append(make_billboard(f"{a['emoji']} {a['name']}", a["color"], 14.0, 280, 80))
        zm.append(arch)
        if a["beacon"] > 0:
            bh = a["beacon"]
            zm.append(make_part("BeaconWest", (10, bh, 10), (-92, a["sy"] + bh * 0.5, a["sz"]), a["color"], material=288, transparency=0.35, can_collide=False))
            zm.append(make_part("BeaconEast", (10, bh, 10), (92, a["sy"] + bh * 0.5, a["sz"]), a["color"], material=288, transparency=0.35, can_collide=False))
        zones_folder.append(zm)
    ws.append(zones_folder)

    # Lighting
    lighting, l_props = make_item("Lighting", "Lighting")
    add_float(l_props, "FogEnd", 100000.0)
    add_float(l_props, "Brightness", 2.2)
    atmo, a_props = make_item("Atmosphere", "Atmosphere")
    add_float(a_props, "Density", 0.08)
    lighting.append(atmo)
    root.append(lighting)

    # ReplicatedStorage
    rep, _ = make_item("ReplicatedStorage", "ReplicatedStorage")
    cfg_folder, _ = make_item("Folder", "Config")
    for p in sorted((SRC / "ReplicatedStorage/Config").glob("*.luau")):
        cfg_folder.append(make_script("ModuleScript", p.stem, p))
    rep.append(cfg_folder)

    sh_folder, _ = make_item("Folder", "Shared")
    for p in sorted((SRC / "ReplicatedStorage/Shared").glob("*.luau")):
        sh_folder.append(make_script("ModuleScript", p.stem, p))
    rep.append(sh_folder)

    rem_folder, _ = make_item("Folder", "Remotes")
    for ev in ("Data_Sync", "Notify"):
        el, _ = make_item("RemoteEvent", ev)
        rem_folder.append(el)
    for fn in (
        "Train_Rep", "Roll_Start", "Roll_Finish",
        "Shop_BuyEgg", "Shop_BuyStand",
        "Plot_PlacePet", "Plot_PickUpPet", "Plot_SellPet",
        "Plot_EquipBest", "Plot_UpgradeFence", "Plot_ClaimIncome",
    ):
        el, _ = make_item("RemoteFunction", fn)
        rem_folder.append(el)
    rep.append(rem_folder)
    root.append(rep)

    # ServerScriptService
    sss, _ = make_item("ServerScriptService", "ServerScriptService")
    for p in sorted((SRC / "ServerScriptService").glob("*.luau")):
        if p.name.endswith(".server.luau"):
            sss.append(make_script("Script", p.name[:-12], p))
        else:
            sss.append(make_script("ModuleScript", p.stem, p))
    root.append(sss)

    # StarterPlayer -> StarterPlayerScripts -> Client
    sp, _ = make_item("StarterPlayer", "StarterPlayer")
    sps, _ = make_item("StarterPlayerScripts", "StarterPlayerScripts")
    client_folder, _ = make_item("Folder", "Client")
    for p in sorted((SRC / "StarterPlayer/StarterPlayerScripts/Client").glob("*.luau")):
        if p.name.endswith(".client.luau"):
            client_folder.append(make_script("LocalScript", p.name[:-12], p))
        else:
            client_folder.append(make_script("ModuleScript", p.stem, p))
    sps.append(client_folder)
    sp.append(sps)
    root.append(sp)

    tree = ET.ElementTree(root)
    ET.indent(tree, space="  ")
    tree.write(OUT, encoding="utf-8", xml_declaration=False)
    print(f"Built {OUT} ({OUT.stat().st_size} bytes)")


if __name__ == "__main__":
    build()
