from __future__ import annotations
import copy
import math
import re
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).parent
SRC = ROOT / "src"
REF_PLACE = ROOT / "place 120219252362013 Throw Food For Animals.rbxlx"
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


def get_prop(item: ET.Element, name: str) -> ET.Element | None:
    props = item.find("Properties")
    if props is None:
        return None
    for p in props:
        if p.attrib.get("name") == name:
            return p
    return None


def get_name(item: ET.Element) -> str:
    p = get_prop(item, "Name")
    return p.text or "" if p is not None else ""


def find_child(parent: ET.Element, name: str) -> ET.Element | None:
    for ch in parent:
        if ch.tag == "Item" and get_name(ch) == name:
            return ch
    return None


def set_prop(item: ET.Element, tag: str, name: str, text: str | None = None) -> ET.Element:
    props = item.find("Properties")
    if props is None:
        props = ET.SubElement(item, "Properties")
    existing = get_prop(item, name)
    if existing is not None:
        props.remove(existing)
    el = ET.SubElement(props, tag, {"name": name})
    if text is not None:
        el.text = text
    return el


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


def color3uint8_val(r: int, g: int, b: int) -> str:
    return str((0xFF << 24) | ((r & 0xFF) << 16) | ((g & 0xFF) << 8) | (b & 0xFF))


def add_color3uint8(props: ET.Element, name: str, r: int, g: int, b: int):
    el = ET.SubElement(props, "Color3uint8", {"name": name})
    el.text = color3uint8_val(r, g, b)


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
    material: int = 256,  # SmoothPlastic=256, Neon=288, Slate=800, Grass=1280, Metal=1088
    transparency: float = 0.0,
    can_collide: bool = True,
    pitch_rad: float = 0.0,
    yaw_rad: float = 0.0,
    cls: str = "Part",
    shape: int | None = None,
    reflectance: float = 0.0,
) -> ET.Element:
    part, props = make_item(cls, name)
    add_bool(props, "Anchored", True)
    add_bool(props, "CanCollide", can_collide)
    add_vec3(props, "size", *size)
    add_cframe(props, "CFrame", *pos, pitch_rad=pitch_rad, yaw_rad=yaw_rad)
    add_color3uint8(props, "Color3uint8", *color)
    add_token(props, "Material", material)
    add_float(props, "Transparency", transparency)
    if reflectance > 0.0:
        add_float(props, "Reflectance", reflectance)
    if shape is not None:
        add_token(props, "shape", shape)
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
    add_token(lprops, "Font", 18)
    bb.append(lbl)
    return bb


def make_prompt(name: str, action: str, obj: str, dist: float = 12.0) -> ET.Element:
    pp, props = make_item("ProximityPrompt", name)
    add_str(props, "ActionText", action)
    add_str(props, "ObjectText", obj)
    add_float(props, "MaxActivationDistance", dist)
    add_bool(props, "RequiresLineOfSight", False)
    return pp


def make_point_light(color: tuple[int, int, int], brightness: float = 1.6, rng: float = 14.0) -> ET.Element:
    pl, props = make_item("PointLight", "Glow")
    add_color3(props, "Color", *color)
    add_float(props, "Brightness", brightness)
    add_float(props, "Range", rng)
    return pl


def make_special_mesh(mesh_type: int, scale: tuple[float, float, float]) -> ET.Element:
    sm, props = make_item("SpecialMesh", "EggMesh")
    add_token(props, "MeshType", mesh_type)  # 3 = Sphere
    add_vec3(props, "Scale", *scale)
    return sm


def make_script(cls: str, name: str, path: Path) -> ET.Element:
    item, props = make_item(cls, name)
    src = path.read_text(encoding="utf-8")
    el = ET.SubElement(props, "ProtectedString", {"name": "Source"})
    el.text = src
    return item


# --- Reference RBXLX extraction & transform helpers ---

class ReferencePlace:
    def __init__(self, path: Path):
        assert path.exists(), f"Missing reference place file: {path}"
        tree = ET.parse(path)
        self.root = tree.getroot()
        self.shared_strings: dict[str, ET.Element] = {}
        ss = self.root.find("SharedStrings")
        if ss is not None:
            for el in ss:
                md5 = el.attrib.get("md5")
                if md5:
                    self.shared_strings[md5] = el
        self.ws = next(c for c in self.root if c.tag == "Item" and c.attrib.get("class") == "Workspace")
        self.rep = next(c for c in self.root if c.tag == "Item" and c.attrib.get("class") == "ReplicatedStorage")
        self.lighting = next(c for c in self.root if c.tag == "Item" and c.attrib.get("class") == "Lighting")

    def clone(self, src_item: ET.Element, used_md5: set[str]) -> ET.Element:
        cloned = copy.deepcopy(src_item)
        ref_map: dict[str, str] = {}
        for item in cloned.iter("Item"):
            old_ref = item.attrib.get("referent")
            new_ref = next_ref()
            if old_ref:
                ref_map[old_ref] = new_ref
            item.set("referent", new_ref)
        for el in cloned.iter():
            if el.tag == "Ref":
                txt = (el.text or "").strip()
                if txt in ref_map:
                    el.text = ref_map[txt]
                elif txt and txt != "null":
                    el.text = "null"
            elif el.tag == "SharedString":
                h = (el.text or "").strip()
                if h:
                    used_md5.add(h)
        # Strip redundant legacy Content tags when modern *Content sibling exists
        redundant_pairs = (("Texture", "TextureContent"), ("MeshId", "MeshContent"), ("SoundId", "AudioContent"))
        for props in cloned.iter("Properties"):
            names = {p.attrib.get("name"): p for p in props}
            for old_k, new_k in redundant_pairs:
                if old_k in names and new_k in names:
                    props.remove(names[old_k])
        return cloned


def read_cf(item: ET.Element, prop_name: str = "CFrame") -> list[float] | None:
    cf = get_prop(item, prop_name)
    if cf is None:
        return None
    keys = ("X", "Y", "Z", "R00", "R01", "R02", "R10", "R11", "R12", "R20", "R21", "R22")
    return [float(cf.find(k).text) for k in keys]  # type: ignore[union-attr]


def write_cf(item: ET.Element, vals: list[float], prop_name: str = "CFrame"):
    cf = get_prop(item, prop_name)
    if cf is None:
        return
    keys = ("X", "Y", "Z", "R00", "R01", "R02", "R10", "R11", "R12", "R20", "R21", "R22")
    for k, v in zip(keys, vals):
        el = cf.find(k)
        if el is not None:
            el.text = f"{v:.6f}"


def read_vec3(item: ET.Element, prop_name: str = "size") -> tuple[float, float, float] | None:
    v = get_prop(item, prop_name)
    if v is None:
        return None
    return (
        float(v.find("X").text),  # type: ignore[union-attr]
        float(v.find("Y").text),  # type: ignore[union-attr]
        float(v.find("Z").text),  # type: ignore[union-attr]
    )


def write_vec3(item: ET.Element, prop_name: str, vals: tuple[float, float, float]):
    v = get_prop(item, prop_name)
    if v is None:
        return
    for k, val in zip(("X", "Y", "Z"), vals):
        el = v.find(k)
        if el is not None:
            el.text = f"{val:.4f}"


def get_bounds(node: ET.Element) -> tuple[float, float, float, float, float, float] | None:
    xs, ys, zs = [], [], []
    for it in node.iter("Item"):
        if it.attrib.get("class") in ("Part", "WedgePart", "MeshPart", "UnionOperation"):
            cf = read_cf(it)
            sz = read_vec3(it, "size")
            if cf and sz:
                xs.extend((cf[0] - sz[0] * 0.5, cf[0] + sz[0] * 0.5))
                ys.extend((cf[1] - sz[1] * 0.5, cf[1] + sz[1] * 0.5))
                zs.extend((cf[2] - sz[2] * 0.5, cf[2] + sz[2] * 0.5))
    if not xs:
        return None
    return (min(xs), max(xs), min(ys), max(ys), min(zs), max(zs))


def transform_subtree(
    node: ET.Element,
    src_origin: tuple[float, float, float],
    dst_origin: tuple[float, float, float],
    yaw_rad: float = 0.0,
    scale_xyz: tuple[float, float, float] = (1.0, 1.0, 1.0),
    force_can_collide: bool | None = None,
    force_anchored: bool | None = None,
):
    cy, sy = math.cos(yaw_rad), math.sin(yaw_rad)
    sx, sy_s, sz_s = scale_xyz
    ox, oy, oz = src_origin
    dx, dy, dz = dst_origin

    def xform_cf(vals: list[float]) -> list[float]:
        px = (vals[0] - ox) * sx
        py = (vals[1] - oy) * sy_s
        pz = (vals[2] - oz) * sz_s
        rx = px * cy + pz * sy
        rz = -px * sy + pz * cy
        r00, r01, r02 = vals[3], vals[4], vals[5]
        r10, r11, r12 = vals[6], vals[7], vals[8]
        r20, r21, r22 = vals[9], vals[10], vals[11]
        nr00 = cy * r00 + sy * r20
        nr01 = cy * r01 + sy * r21
        nr02 = cy * r02 + sy * r22
        nr20 = -sy * r00 + cy * r20
        nr21 = -sy * r01 + cy * r21
        nr22 = -sy * r02 + cy * r22
        return [dx + rx, dy + py, dz + rz, nr00, nr01, nr02, r10, r11, r12, nr20, nr21, nr22]

    for it in node.iter("Item"):
        cf = read_cf(it, "CFrame")
        if cf is not None:
            write_cf(it, xform_cf(cf), "CFrame")
        wp = read_cf(it, "WorldPivot")
        if wp is not None:
            write_cf(it, xform_cf(wp), "WorldPivot")
        if scale_xyz != (1.0, 1.0, 1.0):
            s = read_vec3(it, "size")
            if s is not None:
                write_vec3(it, "size", (s[0] * sx, s[1] * sy_s, s[2] * sz_s))
        if it.attrib.get("class") in ("Part", "WedgePart", "MeshPart", "UnionOperation"):
            if force_can_collide is not None:
                set_prop(it, "bool", "CanCollide", "true" if force_can_collide else "false")
            if force_anchored is not None:
                set_prop(it, "bool", "Anchored", "true" if force_anchored else "false")


def normalize_model_at_origin(model: ET.Element, target_height: float) -> ET.Element:
    b = get_bounds(model)
    if b is None:
        return model
    cx = 0.5 * (b[0] + b[1])
    cy = 0.5 * (b[2] + b[3])
    cz = 0.5 * (b[4] + b[5])
    cur_h = max(0.01, b[3] - b[2])
    s = target_height / cur_h
    transform_subtree(model, (cx, cy, cz), (0.0, 0.0, 0.0), scale_xyz=(s, s, s), force_can_collide=False, force_anchored=True)
    return model


def build_egg_models(ref: ReferencePlace, used_md5: set[str]) -> list[ET.Element]:
    eggs_folder = find_child(ref.rep, "Eggs")
    assert eggs_folder is not None, "Missing Eggs in reference place"
    muts_folder = find_child(ref.rep, "MutationTextures")
    gold_tex = find_child(muts_folder, "Gold") if muts_folder is not None else None
    enchanted_src = find_child(eggs_folder, "EnchantedEgg")
    assert enchanted_src is not None, "Missing EnchantedEgg in reference place"

    out_models: list[ET.Element] = []

    def make_sphere_egg(
        egg_id: str,
        main_col: tuple[int, int, int],
        accent_col: tuple[int, int, int],
        size_xyz: tuple[float, float, float],
        material: int = 256,
        reflectance: float = 0.0,
        spotted: bool = False,
        glow: bool = False,
        band: bool = False,
        add_gold_tex: bool = False,
    ) -> ET.Element:
        m, mprops = make_item("Model", egg_id)
        body = make_part("Body", size_xyz, (0, 0, 0), main_col, material=material, can_collide=False, reflectance=reflectance)
        body.append(make_special_mesh(3, (1.0, 1.3, 1.0)))
        if glow:
            body.append(make_point_light(accent_col, brightness=1.8, rng=16.0))
        if add_gold_tex and gold_tex is not None:
            for face in range(6):
                t = ref.clone(gold_tex, used_md5)
                set_prop(t, "token", "Face", str(face))
                set_prop(t, "float", "Transparency", "0.55")
                body.append(t)
        m.append(body)
        if band:
            ring = make_part("Band", (size_xyz[0] * 1.06, size_xyz[1] * 0.2, size_xyz[2] * 1.06), (0, 0, 0), accent_col, material=288 if glow else 256, can_collide=False)
            ring.append(make_special_mesh(3, (1.0, 0.35, 1.0)))
            m.append(ring)
        if spotted:
            offsets = [(1.4, 0.6, 0.6), (-1.4, -0.4, 0.7), (0.5, 0.9, -1.3), (-0.7, -0.8, -1.1)]
            for idx, (sx, sy, sz) in enumerate(offsets, start=1):
                sp = make_part(f"Spot_{idx}", (0.95, 0.95, 0.95), (sx, sy, sz), accent_col, material=256, can_collide=False, shape=0)
                m.append(sp)
        pp_ref = ET.SubElement(mprops, "Ref", {"name": "PrimaryPart"})
        pp_ref.text = body.attrib["referent"]
        return m

    out_models.append(make_sphere_egg("BasicEgg", (245, 240, 225), (185, 175, 155), (3.8, 3.8, 3.8), band=True))
    out_models.append(make_sphere_egg("SpottedEgg", (180, 235, 165), (55, 165, 70), (3.9, 3.9, 3.9), spotted=True))
    out_models.append(make_sphere_egg("GoldenEgg", (255, 215, 70), (240, 155, 15), (4.0, 4.0, 4.0), material=1088, reflectance=0.28, band=True, glow=True, add_gold_tex=True))

    # CrystalEgg & DivineEgg built from real EnchantedEgg MeshParts
    crystal = ref.clone(enchanted_src, used_md5)
    set_prop(crystal, "string", "Name", "CrystalEgg")
    normalize_model_at_origin(crystal, 5.2)
    crystal_primary = None
    for part in crystal.iter("Item"):
        if part.attrib.get("class") == "MeshPart":
            if crystal_primary is None:
                crystal_primary = part
            set_prop(part, "Color3uint8", "Color3uint8", color3uint8_val(115, 220, 255))
            set_prop(part, "token", "Material", "288" if "Part" in get_name(part) else "256")
    if crystal_primary is not None:
        crystal_primary.append(make_point_light((115, 220, 255), brightness=2.0, rng=18.0))
        set_prop(crystal, "Ref", "PrimaryPart", crystal_primary.attrib["referent"])
    out_models.append(crystal)

    out_models.append(make_sphere_egg("ObsidianEgg", (48, 32, 74), (195, 75, 255), (4.2, 4.2, 4.2), material=800, band=True, glow=True))

    divine = ref.clone(enchanted_src, used_md5)
    set_prop(divine, "string", "Name", "DivineEgg")
    normalize_model_at_origin(divine, 5.6)
    div_primary = None
    for part in divine.iter("Item"):
        if part.attrib.get("class") == "MeshPart":
            if div_primary is None:
                div_primary = part
            is_accent = "Part" in get_name(part)
            col = (255, 210, 60) if is_accent else (255, 248, 200)
            set_prop(part, "Color3uint8", "Color3uint8", color3uint8_val(*col))
            set_prop(part, "token", "Material", "288" if is_accent else "256")
    if div_primary is not None:
        div_primary.append(make_point_light((255, 225, 110), brightness=2.6, rng=22.0))
        set_prop(divine, "Ref", "PrimaryPart", div_primary.attrib["referent"])
    out_models.append(divine)

    # Also keep the original EnchantedEgg alongside for reference completeness
    ench = ref.clone(enchanted_src, used_md5)
    normalize_model_at_origin(ench, 5.2)
    out_models.append(ench)
    return out_models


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
    total_dz = gcfg["SlopeStartZ"] - gcfg["SlopeStartZ" if False else "SlopeEndZ"]
    total_dy = gcfg["SlopeStartY"] - gcfg["SlopeEndY"]
    for a, w in zip(areas, weights):
        frac = w / wsum
        a["sz"], a["sy"] = cur_z, cur_y
        cur_z -= total_dz * frac
        cur_y -= total_dy * frac
        a["ez"], a["ey"] = cur_z, cur_y
    return areas


def build_late_zone_props(area: dict) -> ET.Element:
    """Create stylized flank landmarks for zones 15-19 (which lacked props in the reference place)."""
    folder, _ = make_item("Folder", "ZoneProps")
    key = area["key"]
    col = area["color"]
    sz, sy, ez, ey = area["sz"], area["sy"], area["ez"], area["ey"]
    steps = 8
    for i in range(steps):
        t = (i + 0.5) / steps
        pz = sz - t * (sz - ez)
        py = sy - t * (sy - ey)
        for side in (-1, 1):
            px = side * (64 + (i % 2) * 14)
            prop_m, _ = make_item("Model", f"{key}_Prop_{i}_{'L' if side < 0 else 'R'}")
            if key == "HarvestFields":
                prop_m.append(make_part("Post", (2.4, 14, 2.4), (px, py + 5.5, pz), (95, 62, 35), material=512, can_collide=False))
                prop_m.append(make_part("Pumpkin", (6.0, 5.2, 6.0), (px, py + 14.0, pz), (255, 140, 30), material=288, can_collide=False, shape=0))
            elif key == "PhantomHarbor":
                prop_m.append(make_part("Piling", (2.6, 16, 2.6), (px, py + 6.5, pz), (55, 68, 78), material=512, can_collide=False))
                prop_m.append(make_part("Lantern", (3.6, 4.4, 3.6), (px, py + 16.0, pz), (80, 245, 225), material=288, can_collide=False))
            elif key == "NuclearWasteland":
                prop_m.append(make_part("Barrel", (5.5, 9.0, 5.5), (px, py + 3.5, pz), (45, 52, 48), material=1088, can_collide=False, shape=2))
                prop_m.append(make_part("CoreGlow", (4.0, 2.5, 4.0), (px, py + 9.0, pz), (140, 255, 55), material=288, can_collide=False))
            elif key == "CursedCarnival":
                prop_m.append(make_part("StripePost", (3.0, 18, 3.0), (px, py + 7.5, pz), (170, 35, 130), material=256, can_collide=False))
                prop_m.append(make_part("Spire", (5.5, 5.5, 5.5), (px, py + 18.0, pz), (255, 210, 75), material=288, can_collide=False))
            else:  # EclipseKingdom
                prop_m.append(make_part("Obelisk", (4.5, 24, 4.5), (px, py + 10.5, pz), (35, 32, 48), material=800, can_collide=False))
                prop_m.append(make_part("SunOrb", (6.5, 6.5, 6.5), (px, py + 25.5, pz), col, material=288, can_collide=False, shape=0))
            folder.append(prop_m)
    return folder


def extract_biome_props(ref: ReferencePlace, area: dict, used_md5: set[str]) -> ET.Element | None:
    biomes = find_child(ref.ws, "Biomes")
    if biomes is None:
        return None
    biome = find_child(biomes, area["key"])
    if biome is None:
        return None
    props_folder = None
    for ch in biome:
        if ch.tag == "Item" and "Props" in get_name(ch):
            props_folder = ch
            break
    if props_folder is None:
        return None

    fs = find_child(biome, "FloorSegments")
    floor_zs, floor_ys = [], []
    if fs is not None:
        for seg in fs:
            if seg.tag == "Item":
                cf = read_cf(seg)
                sz = read_vec3(seg, "size")
                if cf and sz:
                    floor_zs.extend((cf[2] - sz[2] * 0.5, cf[2] + sz[2] * 0.5))
                    floor_ys.append(cf[1] + sz[1] * 0.5)
    if not floor_zs:
        return None
    fmin_z, fmax_z = min(floor_zs), max(floor_zs)
    fspan_z = max(1.0, fmax_z - fmin_z)
    ftop_y = max(floor_ys) if floor_ys else 0.0

    sz, sy, ez, ey = area["sz"], area["sy"], area["ez"], area["ey"]
    out_folder, _ = make_item("Folder", "ZoneProps")
    alt_side = 1
    for prop in props_folder:
        if prop.tag != "Item":
            continue
        b = get_bounds(prop)
        if b is None:
            continue
        cx = 0.5 * (b[0] + b[1])
        min_y = b[2]
        cz = 0.5 * (b[4] + b[5])
        if cz < fmin_z - 25.0 or cz > fmax_z + 25.0:
            continue
        t = min(1.0, max(0.0, (fmax_z - cz) / fspan_z))
        dst_z = sz - t * (sz - ez)
        dst_y = sy - t * (sy - ey)

        if abs(cx) < 54.0:
            if abs(cx) < 1.0:
                side = alt_side
                alt_side *= -1
            else:
                side = -1 if cx < 0 else 1
            dst_x = side * (56.0 + (abs(cx) / 54.0) * 34.0)
        else:
            side = -1 if cx < 0 else 1
            dst_x = side * min(94.0, max(56.0, abs(cx)))

        cloned_prop = ref.clone(prop, used_md5)
        transform_subtree(
            cloned_prop,
            src_origin=(cx, min_y, cz),
            dst_origin=(dst_x, dst_y - 1.5, dst_z),
            force_can_collide=False,
            force_anchored=True,
        )
        out_folder.append(cloned_prop)
    return out_folder


def build():
    global _ref_counter
    _ref_counter = 0
    ref = ReferencePlace(REF_PLACE)
    used_md5: set[str] = set()

    root = ET.Element("roblox", {"version": "4"})

    # Workspace
    ws, ws_props = make_item("Workspace", "Workspace")
    add_bool(ws_props, "StreamingEnabled", False)
    root.append(ws)

    # Summit Plaza (Y = 1450, Z = -75..85)
    summit, _ = make_item("Model", "SummitPlaza")
    summit.append(make_part("SummitDeck", (240, 12, 160), (0, 1444, 5), (90, 130, 88), material=1280))
    summit.append(make_part("MountainCore", (260, 1438, 260), (0, 719, 55), (85, 85, 95), material=800))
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
    ramp.append(make_part("RampRailWest", (2.2, 4.5, 24), (-14, 1452.25, -65), (255, 195, 65), material=288))
    ramp.append(make_part("RampRailEast", (2.2, 4.5, 24), (14, 1452.25, -65), (255, 195, 65), material=288))
    ramp.append(make_part("PylonWest", (4, 12, 4), (-14, 1456, -74), (255, 140, 40), material=288))
    ramp.append(make_part("PylonEast", (4, 12, 4), (14, 1456, -74), (255, 140, 40), material=288))
    ws.append(ramp)

    # Shop on west summit flank (upgraded with FoodShop pavilion)
    shop, _ = make_item("Model", "Shop")
    shop_base = make_part("ShopCounter", (16, 0.8, 10), (-78, 1450.4, -45), (50, 155, 95), transparency=0.75)
    shop_base.append(make_prompt("ShopPrompt", "Open Shop", "Egg & Gear Shop", 18.0))
    shop_base.append(make_billboard("EGG & GEAR SHOP", (120, 255, 145), 14.0))
    shop.append(shop_base)

    pt_folder = find_child(ref.rep, "PlotTemplates")
    if pt_folder is not None:
        food_shop_src = find_child(pt_folder, "FoodShop")
        if food_shop_src is not None:
            food_shop = ref.clone(food_shop_src, used_md5)
            # Remove invisible ZonePad & ActivationCircle from template so our prompt drives interaction
            for rm_name in ("ZonePad", "ActivationCircle"):
                rm = find_child(food_shop, rm_name)
                if rm is not None:
                    food_shop.remove(rm)
            fb = get_bounds(food_shop)
            if fb is not None:
                fcx = 0.5 * (fb[0] + fb[1])
                fcz = 0.5 * (fb[4] + fb[5])
                transform_subtree(
                    food_shop,
                    src_origin=(fcx, fb[2], fcz),
                    dst_origin=(-78.0, 1450.0, -45.0),
                    yaw_rad=-math.pi * 0.5,
                    scale_xyz=(1.45, 1.35, 1.45),
                    force_anchored=True,
                )
            shop.append(food_shop)
    ws.append(shop)

    # Training Stations on east summit flank facing -Z (upgraded with PullUpStands models)
    train, _ = make_item("Model", "TrainingStations")
    stands_folder = find_child(ref.rep, "PullUpStands")
    station_specs = ((1, 62, "1"), (2, 82, "10"), (3, 102, "25"))
    for idx, x, stand_name in station_specs:
        st_model, _ = make_item("Model", f"Station_{idx}")
        st_pad = make_part("Pad", (12, 1.2, 10), (x, 1450.6, -48), (65, 145, 240))
        st_pad.append(make_prompt("TrainPrompt", "Train Push Power", f"Training Stand #{idx}", 14.0))
        if idx == 2:
            st_pad.append(make_billboard("TRAIN POWER", (120, 215, 255), 11.0))
        st_model.append(st_pad)
        if stands_folder is not None:
            stand_src = find_child(stands_folder, stand_name)
            if stand_src is not None:
                stand_clone = ref.clone(stand_src, used_md5)
                set_prop(stand_clone, "string", "Name", "StandModel")
                sb = get_bounds(stand_clone)
                if sb is not None:
                    scx = 0.5 * (sb[0] + sb[1])
                    scz = 0.5 * (sb[4] + sb[5])
                    transform_subtree(
                        stand_clone,
                        src_origin=(scx, sb[2], scz),
                        dst_origin=(float(x), 1451.2, -48.0),
                        scale_xyz=(1.2, 1.2, 1.2),
                        force_anchored=True,
                    )
                st_model.append(stand_clone)
        train.append(st_model)
    ws.append(train)

    # 5 Summit Plots arranged along the rim facing -Z (upgraded with reference Fence)
    plots, _ = make_item("Folder", "Plots")
    ref_plots = find_child(ref.ws, "Plots")
    ref_p1 = ref_plots.findall("Item")[0] if ref_plots is not None else None
    ref_p1_cf = read_cf(ref_p1) if ref_p1 is not None else None
    ref_fence = find_child(ref_p1, "Fence") if ref_p1 is not None else None

    plot_positions = [(-95, 1450, 18), (-48, 1450, 24), (0, 1450, 36), (48, 1450, 24), (95, 1450, 18)]
    for p_idx, (px, py, pz) in enumerate(plot_positions, start=1):
        pm, _ = make_item("Model", f"Plot_{p_idx}")
        pm.append(make_part("Floor", (38, 1, 44), (px, py + 0.5, pz), (105, 150, 95), material=1280))
        sp = make_part("SpawnPoint", (6, 0.5, 6), (px, py + 1.0, pz - 16), (120, 255, 160), transparency=0.6, can_collide=False)
        pm.append(sp)

        claim = make_part("ClaimPad", (8, 1.2, 8), (px - 12, py + 1.1, pz - 16), (80, 225, 110), material=288)
        claim.append(make_prompt("ClaimPrompt", "Claim Cash", "Plot Income", 12.0))
        claim.append(make_billboard("$0", (130, 255, 150), 5.0, 160, 50, label_name="CashSign"))
        pm.append(claim)

        fence_pad = make_part("FencePad", (8, 1.2, 8), (px + 12, py + 1.1, pz - 16), (255, 195, 60))
        fence_pad.append(make_prompt("FencePrompt", "Upgrade Slots", "Plot Upgrade", 12.0))
        fence_pad.append(make_billboard("Empty Plot", (255, 255, 255), 5.0, 180, 50, label_name="OwnerSign"))
        pm.append(fence_pad)

        if ref_fence is not None and ref_p1_cf is not None:
            fence_model = ref.clone(ref_fence, used_md5)
            fb = get_bounds(fence_model)
            min_fy = fb[2] if fb is not None else ref_p1_cf[1] + 0.5
            transform_subtree(
                fence_model,
                src_origin=(ref_p1_cf[0], min_fy, ref_p1_cf[2]),
                dst_origin=(float(px), float(py) + 1.0, float(pz)),
                scale_xyz=(38.0 / 44.0, 1.0, 44.0 / 44.0),
                force_anchored=True,
                force_can_collide=False,
            )
            pm.append(fence_model)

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

    # 19-Zone Mountain Slope + Extracted Biome Props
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

        zm.append(make_part("SlopeFloor", (190, 8, length + 2), (0, cy - 4, cz), a["color"], pitch_rad=pitch))
        zm.append(make_part("CliffWest", (30, 80, length + 2), (-110, cy + 24, cz), (70, 72, 82), material=800, pitch_rad=pitch))
        zm.append(make_part("CliffEast", (30, 80, length + 2), (110, cy + 24, cz), (70, 72, 82), material=800, pitch_rad=pitch))
        rail_mat = 288 if a["beacon"] > 0 else 256
        zm.append(make_part("RailWest", (4, 6, length + 2), (-93, cy + 3, cz), a["color"], material=rail_mat, pitch_rad=pitch))
        zm.append(make_part("RailEast", (4, 6, length + 2), (93, cy + 3, cz), a["color"], material=rail_mat, pitch_rad=pitch))

        arch = make_part("ZoneBanner", (180, 2.5, 2.5), (0, a["sy"] + 34, a["sz"]), a["color"], material=288, transparency=0.2, can_collide=False)
        arch.append(make_billboard(f"{a['emoji']} {a['name']}", a["color"], 12.0, 280, 80))
        zm.append(arch)
        if a["beacon"] > 0:
            bh = a["beacon"]
            zm.append(make_part("BeaconWest", (10, bh, 10), (-92, a["sy"] + bh * 0.5, a["sz"]), a["color"], material=288, transparency=0.35, can_collide=False))
            zm.append(make_part("BeaconEast", (10, bh, 10), (92, a["sy"] + bh * 0.5, a["sz"]), a["color"], material=288, transparency=0.35, can_collide=False))

        zprops = extract_biome_props(ref, a, used_md5)
        if zprops is None or len(zprops.findall("Item")) == 0:
            zprops = build_late_zone_props(a)
        zm.append(zprops)
        zones_folder.append(zm)
    ws.append(zones_folder)

    # Lighting (import Sky & post-FX from reference place while keeping clear summit vista)
    lighting, l_props = make_item("Lighting", "Lighting")
    add_float(l_props, "FogEnd", 100000.0)
    add_float(l_props, "Brightness", 2.2)
    atmo, a_props = make_item("Atmosphere", "Atmosphere")
    add_float(a_props, "Density", 0.08)
    lighting.append(atmo)
    for l_cls in ("Sky", "SunRaysEffect", "BloomEffect", "ColorCorrectionEffect"):
        for ch in ref.lighting:
            if ch.tag == "Item" and ch.attrib.get("class") == l_cls and get_name(ch) not in ("AreaGrade", "UIBackdropTint"):
                cloned_fx = ref.clone(ch, used_md5)
                if not get_name(cloned_fx):
                    set_prop(cloned_fx, "string", "Name", l_cls)
                lighting.append(cloned_fx)
                break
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

    # Extract asset folders from reference ReplicatedStorage
    for folder_name in ("Animals", "PullUpStands", "PlotTemplates", "MutationTextures", "Music"):
        src_folder = find_child(ref.rep, folder_name)
        assert src_folder is not None, f"Missing {folder_name} in reference ReplicatedStorage"
        cloned_folder = ref.clone(src_folder, used_md5)
        if folder_name == "Music":
            bad_snd = find_child(cloned_folder, "RingRushMusic")
            if bad_snd is not None:
                cloned_folder.remove(bad_snd)
        rep.append(cloned_folder)

    eggs_out, _ = make_item("Folder", "Eggs")
    for egg_model in build_egg_models(ref, used_md5):
        eggs_out.append(egg_model)
    rep.append(eggs_out)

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

    # SharedStrings
    ss_out = ET.SubElement(root, "SharedStrings")
    for md5 in sorted(used_md5):
        ss_el = ref.shared_strings.get(md5)
        if ss_el is not None:
            ss_out.append(copy.deepcopy(ss_el))

    tree = ET.ElementTree(root)
    ET.indent(tree, space="  ")
    tree.write(OUT, encoding="utf-8", xml_declaration=False)
    print(f"Built {OUT} ({OUT.stat().st_size} bytes, {len(used_md5)} SharedStrings)")


if __name__ == "__main__":
    build()
