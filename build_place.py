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


def strip_neon(node: ET.Element, replacement_material: int = 256) -> None:
    """Replace any Neon Material (288) on descendant BaseParts with replacement_material."""
    for props in node.iter("Properties"):
        for prop in props:
            if prop.tag == "token" and prop.attrib.get("name") == "Material" and prop.text == "288":
                prop.text = str(replacement_material)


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


def add_int(props: ET.Element, name: str, val: int):
    el = ET.SubElement(props, "int", {"name": name})
    el.text = str(val)


def add_vec2(props: ET.Element, name: str, x: float, y: float):
    el = ET.SubElement(props, "Vector2", {"name": name})
    ET.SubElement(el, "X").text = f"{x:g}"
    ET.SubElement(el, "Y").text = f"{y:g}"


def add_vec3(props: ET.Element, name: str, x: float, y: float, z: float):
    el = ET.SubElement(props, "Vector3", {"name": name})
    ET.SubElement(el, "X").text = f"{x:.4f}"
    ET.SubElement(el, "Y").text = f"{y:.4f}"
    ET.SubElement(el, "Z").text = f"{z:.4f}"


def add_udim(props: ET.Element, name: str, scale: float, offset: int):
    el = ET.SubElement(props, "UDim", {"name": name})
    ET.SubElement(el, "S").text = str(scale)
    ET.SubElement(el, "O").text = str(offset)


def add_content(props: ET.Element, name: str, url: str):
    el = ET.SubElement(props, "Content", {"name": name})
    ET.SubElement(el, "url").text = url


def add_udim2(props: ET.Element, name: str, xs: float, xo: int, ys: float, yo: int):
    el = ET.SubElement(props, "UDim2", {"name": name})
    ET.SubElement(el, "XS").text = str(xs)
    ET.SubElement(el, "XO").text = str(xo)
    ET.SubElement(el, "YS").text = str(ys)
    ET.SubElement(el, "YO").text = str(yo)


def add_cframe(
    props: ET.Element,
    name: str,
    x: float,
    y: float,
    z: float,
    pitch_rad: float = 0.0,
    yaw_rad: float = 0.0,
    pitch_first: bool = False,
):
    el = ET.SubElement(props, "CoordinateFrame", {"name": name})
    ET.SubElement(el, "X").text = f"{x:.4f}"
    ET.SubElement(el, "Y").text = f"{y:.4f}"
    ET.SubElement(el, "Z").text = f"{z:.4f}"
    cy, sy = math.cos(yaw_rad), math.sin(yaw_rad)
    cp, sp = math.cos(pitch_rad), math.sin(pitch_rad)
    if pitch_first:
        # R = Rx(pitch) * Ry(yaw) so sloped east/west walls stay parallel to the mountain slope
        r00, r01, r02 = cy, 0.0, sy
        r10, r11, r12 = sp * sy, cp, -sp * cy
        r20, r21, r22 = -cp * sy, sp, cp * cy
    else:
        # R = Ry(yaw) * Rx(pitch)
        r00, r01, r02 = cy, sy * sp, sy * cp
        r10, r11, r12 = 0.0, cp, -sp
        r20, r21, r22 = -sy, cy * sp, cy * cp
    ET.SubElement(el, "R00").text = f"{r00:.6f}"
    ET.SubElement(el, "R01").text = f"{r01:.6f}"
    ET.SubElement(el, "R02").text = f"{r02:.6f}"
    ET.SubElement(el, "R10").text = f"{r10:.6f}"
    ET.SubElement(el, "R11").text = f"{r11:.6f}"
    ET.SubElement(el, "R12").text = f"{r12:.6f}"
    ET.SubElement(el, "R20").text = f"{r20:.6f}"
    ET.SubElement(el, "R21").text = f"{r21:.6f}"
    ET.SubElement(el, "R22").text = f"{r22:.6f}"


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
    top_surface: int = 0,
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
    add_token(props, "TopSurface", top_surface)
    add_token(props, "BottomSurface", 0)
    return part


def make_spawn_location(
    name: str,
    size: tuple[float, float, float],
    pos: tuple[float, float, float],
    color: tuple[int, int, int],
    transparency: float = 0.0,
    can_collide: bool = True,
) -> ET.Element:
    spawn = make_part(
        name,
        size,
        pos,
        color,
        transparency=transparency,
        can_collide=can_collide,
        cls="SpawnLocation",
    )
    props = spawn.find("Properties")
    assert props is not None
    add_bool(props, "Neutral", True)
    return spawn


def add_font_face(props: ET.Element, family_url: str, weight: int = 400, style: str = "Normal"):
    el = ET.SubElement(props, "Font", {"name": "FontFace"})
    fam = ET.SubElement(el, "Family")
    ET.SubElement(fam, "url").text = family_url
    ET.SubElement(el, "Weight").text = str(weight)
    ET.SubElement(el, "Style").text = style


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


def make_stall_billboard(
    text: str,
    color: tuple[int, int, int],
    offset_y: float = 3.5,
) -> ET.Element:
    bb, props = make_item("BillboardGui", "Label")
    add_bool(props, "Active", True)
    add_bool(props, "ClipsDescendants", True)
    add_udim2(props, "Size", 12, 0, 5, 0)
    add_vec3(props, "StudsOffset", 0, offset_y, 0)
    add_float(props, "MaxDistance", 4500.0)
    add_bool(props, "AlwaysOnTop", False)
    add_token(props, "ZIndexBehavior", 1)
    lbl, lprops = make_item("TextLabel", "Text")
    add_vec2(lprops, "AnchorPoint", 0.5, 0.5)
    add_udim2(lprops, "Position", 0.5, 0, 0.5, 0)
    add_udim2(lprops, "Size", 1, 0, 0.7, 0)
    add_float(lprops, "BackgroundTransparency", 1.0)
    add_int(lprops, "BorderSizePixel", 0)
    add_bool(lprops, "TextScaled", True)
    add_bool(lprops, "TextWrapped", True)
    add_str(lprops, "Text", text)
    add_color3(lprops, "TextColor3", *color)
    add_font_face(lprops, "rbxasset://fonts/families/LuckiestGuy.json", 400, "Normal")
    lbl.append(make_ui_stroke(0.12, (0, 0, 0), stroke_sizing_mode=1))
    bb.append(lbl)
    return bb


def make_prompt(name: str, action: str, obj: str, dist: float = 12.0) -> ET.Element:
    pp, props = make_item("ProximityPrompt", name)
    add_str(props, "ActionText", action)
    add_str(props, "ObjectText", obj)
    add_float(props, "MaxActivationDistance", dist)
    add_bool(props, "RequiresLineOfSight", False)
    return pp


def make_ui_stroke(
    thickness: float = 3.0,
    color: tuple[int, int, int] = (20, 20, 28),
    stroke_sizing_mode: int | None = None,
) -> ET.Element:
    stroke, props = make_item("UIStroke", "UIStroke")
    add_color3(props, "Color", *color)
    add_float(props, "Thickness", thickness)
    if stroke_sizing_mode is not None:
        add_token(props, "StrokeSizingMode", stroke_sizing_mode)
    return stroke


def make_ui_corner(scale: float = 0.0, offset: int = 8) -> ET.Element:
    corner, props = make_item("UICorner", "UICorner")
    add_udim(props, "CornerRadius", scale, offset)
    return corner


def make_fredoka_label(
    name: str,
    text: str,
    color: tuple[int, int, int],
    pos: tuple[float, int, float, int],
    size: tuple[float, int, float, int],
    stroke_thickness: float = 3.0,
    anchor: tuple[float, float] | None = None,
    align_x: int | None = None,
    z_index: int | None = None,
    visible: bool | None = None,
    stroke_sizing_mode: int | None = None,
) -> ET.Element:
    lbl, props = make_item("TextLabel", name)
    if anchor is not None:
        add_vec2(props, "AnchorPoint", *anchor)
    add_udim2(props, "Position", *pos)
    add_udim2(props, "Size", *size)
    add_float(props, "BackgroundTransparency", 1.0)
    add_int(props, "BorderSizePixel", 0)
    add_bool(props, "TextScaled", True)
    add_bool(props, "TextWrapped", True)
    add_str(props, "Text", text)
    add_color3(props, "TextColor3", *color)
    add_font_face(props, "rbxasset://fonts/families/FredokaOne.json", 400, "Normal")
    if align_x is not None:
        add_token(props, "TextXAlignment", align_x)
    if z_index is not None:
        add_int(props, "ZIndex", z_index)
    if visible is not None:
        add_bool(props, "Visible", visible)
    lbl.append(make_ui_stroke(stroke_thickness, (0, 0, 0), stroke_sizing_mode=stroke_sizing_mode))
    return lbl


def make_plot_owner_billboard(px: float, py: float, pz: float) -> ET.Element:
    anchor = make_part(
        "OwnerBillboardAnchor",
        (1.0, 1.0, 1.0),
        (px, py + 14.0, pz),
        (255, 255, 255),
        transparency=1.0,
        can_collide=False,
    )
    bb, props = make_item("BillboardGui", "PlotOwnerBillboard")
    add_bool(props, "Enabled", False)
    add_bool(props, "AlwaysOnTop", False)
    add_bool(props, "ResetOnSpawn", False)
    add_float(props, "MaxDistance", 160.0)
    add_udim2(props, "Size", 16.2, 0, 12.6, 0)
    add_token(props, "ZIndexBehavior", 1)  # Sibling

    avatar_frame, af_props = make_item("Frame", "AvatarFrame")
    add_vec2(af_props, "AnchorPoint", 0.5, 0.0)
    add_udim2(af_props, "Position", 0.5, 0, 0.03, 0)
    add_udim2(af_props, "Size", 0.52, 0, 0.52, 0)
    add_color3(af_props, "BackgroundColor3", 16, 18, 24)
    add_int(af_props, "BorderSizePixel", 0)
    aspect, ar_props = make_item("UIAspectRatioConstraint", "UIAspectRatioConstraint")
    add_float(ar_props, "AspectRatio", 1.0)
    avatar_frame.append(aspect)
    avatar_frame.append(make_ui_corner(0.5, 0))
    avatar_frame.append(make_ui_stroke(0.06, (255, 255, 255), stroke_sizing_mode=1))

    avatar_img, ai_props = make_item("ImageLabel", "AvatarImage")
    add_udim2(ai_props, "Size", 1, 0, 1, 0)
    add_float(ai_props, "BackgroundTransparency", 1.0)
    add_int(ai_props, "BorderSizePixel", 0)
    add_content(ai_props, "Image", "")
    avatar_img.append(make_ui_corner(0.5, 0))
    avatar_frame.append(avatar_img)
    bb.append(avatar_frame)

    bb.append(
        make_fredoka_label(
            "OwnerName",
            "",
            (255, 255, 255),
            (0, 0, 0.57, 0),
            (1, 0, 0.20, 0),
            stroke_thickness=0.12,
            stroke_sizing_mode=1,
        )
    )
    bb.append(
        make_fredoka_label(
            "PlotIncome",
            "$0/s",
            (120, 230, 90),
            (0, 0, 0.78, 0),
            (1, 0, 0.19, 0),
            stroke_thickness=0.12,
            stroke_sizing_mode=1,
        )
    )

    anchor.append(bb)
    return anchor


def make_stud_part(
    name: str,
    size: tuple[float, float, float],
    pos: tuple[float, float, float],
    color: tuple[int, int, int],
) -> ET.Element:
    """Create a Plastic part with Universal (5) studs on all six faces."""
    part = make_part(name, size, pos, color, material=272, top_surface=5)
    for surf in ("BottomSurface", "FrontSurface", "BackSurface", "LeftSurface", "RightSurface"):
        set_prop(part, "token", surf, "5")
    return part


def build_leaderboards_model() -> ET.Element:
    leaderboards, _ = make_item("Model", "Leaderboards")
    board_specs = (
        ("Leaderboard_TopMoney", "TOP MONEY", -46.0, (60, 205, 95)),
        ("Leaderboard_LuckiestRoll", "LUCKIEST ROLL", -24.0, (175, 85, 255)),
        ("Leaderboard_MostEggs", "MOST EGGS ROLLED", -2.0, (255, 165, 40)),
    )
    top_rank_colors = {
        1: (255, 215, 55),
        2: (210, 220, 235),
        3: (220, 140, 70),
    }

    for model_name, title, bz, accent_col in board_specs:
        bm, _ = make_item("Model", model_name)
        bm.append(make_stud_part("BasePlinth", (2.2, 1.0, 20.4), (118.9, 1450.5, bz), (52, 56, 70)))
        bm.append(make_stud_part("FrameBack", (1.0, 13.8, 19.8), (119.5, 1457.9, bz), (38, 42, 54)))
        bm.append(make_stud_part("AccentTrim", (1.6, 1.0, 20.2), (118.6, 1464.4, bz), accent_col))
        bm.append(make_stud_part("BottomBeam", (1.6, 0.8, 20.2), (118.6, 1451.4, bz), accent_col))
        bm.append(make_stud_part("LeftPillar", (1.6, 12.1, 1.0), (118.6, 1457.85, bz - 9.5), accent_col))
        bm.append(make_stud_part("RightPillar", (1.6, 12.1, 1.0), (118.6, 1457.85, bz + 9.5), accent_col))
        screen = make_stud_part("BoardScreen", (1.0, 12.1, 18.0), (118.5, 1457.85, bz), (30, 34, 46))

        gui, gprops = make_item("SurfaceGui", "BoardGui")
        ET.SubElement(gprops, "Ref", {"name": "Adornee"}).text = screen.attrib["referent"]
        add_token(gprops, "Face", 3)  # Enum.NormalId.Left -> -X into Summit Plaza
        add_token(gprops, "SizingMode", 0)  # FixedSize
        add_vec2(gprops, "CanvasSize", 600, 480)
        add_float(gprops, "LightInfluence", 0.2)
        add_bool(gprops, "AlwaysOnTop", False)
        add_bool(gprops, "ResetOnSpawn", False)
        add_bool(gprops, "ClipsDescendants", True)
        add_float(gprops, "MaxDistance", 250.0)
        add_token(gprops, "ZIndexBehavior", 1)  # Sibling

        bg, bg_props = make_item("Frame", "Background")
        add_udim2(bg_props, "Size", 1, 0, 1, 0)
        add_color3(bg_props, "BackgroundColor3", 28, 32, 44)
        add_int(bg_props, "BorderSizePixel", 0)
        add_int(bg_props, "ZIndex", 1)
        gui.append(bg)

        header, h_props = make_item("Frame", "HeaderBanner")
        add_udim2(h_props, "Size", 1, -16, 0, 68)
        add_udim2(h_props, "Position", 0, 8, 0, 8)
        add_color3(h_props, "BackgroundColor3", *accent_col)
        add_int(h_props, "BorderSizePixel", 0)
        add_int(h_props, "ZIndex", 2)
        header.append(make_ui_corner(0.0, 12))
        header.append(make_ui_stroke(3.0, (20, 20, 28)))
        header.append(
            make_fredoka_label(
                "TitleLabel",
                title,
                (255, 255, 255),
                (0, 8, 0, 4),
                (1, -16, 1, -8),
                stroke_thickness=3.5,
                z_index=3,
            )
        )
        gui.append(header)

        gui.append(
            make_fredoka_label(
                "StatusLabel",
                "Loading...",
                (255, 255, 255),
                (0.5, 0, 0.55, 0),
                (1, -32, 0, 60),
                stroke_thickness=3.0,
                anchor=(0.5, 0.5),
                z_index=5,
                visible=False,
            )
        )

        rows_container, rc_props = make_item("Frame", "RowsContainer")
        add_udim2(rc_props, "Size", 1, -20, 1, -88)
        add_udim2(rc_props, "Position", 0, 10, 0, 82)
        add_float(rc_props, "BackgroundTransparency", 1.0)
        add_int(rc_props, "BorderSizePixel", 0)
        add_int(rc_props, "ZIndex", 2)

        list_layout, ll_props = make_item("UIListLayout", "UIListLayout")
        add_udim(ll_props, "Padding", 0.0, 4)
        add_token(ll_props, "SortOrder", 2)  # LayoutOrder
        rows_container.append(list_layout)

        for rank in range(1, 11):
            row, r_props = make_item("Frame", f"Row_{rank}")
            add_udim2(r_props, "Size", 1, 0, 0, 35)
            add_bool(r_props, "Visible", False)
            add_int(r_props, "LayoutOrder", rank)
            add_color3(r_props, "BackgroundColor3", 44, 48, 64)
            add_int(r_props, "BorderSizePixel", 0)
            row.append(make_ui_corner(0.0, 8))

            rank_col = top_rank_colors.get(rank, (230, 235, 248))
            if rank in top_rank_colors:
                row.append(make_ui_stroke(2.0, rank_col))

            row.append(
                make_fredoka_label(
                    "RankLabel",
                    f"#{rank}",
                    rank_col,
                    (0, 6, 0, 0),
                    (0, 56, 1, 0),
                    stroke_thickness=2.0,
                )
            )

            av, av_props = make_item("ImageLabel", "AvatarImage")
            add_vec2(av_props, "AnchorPoint", 0.0, 0.5)
            add_udim2(av_props, "Position", 0, 66, 0.5, 0)
            add_udim2(av_props, "Size", 0, 28, 0, 28)
            add_color3(av_props, "BackgroundColor3", 24, 26, 36)
            add_int(av_props, "BorderSizePixel", 0)
            add_content(av_props, "Image", "")
            av.append(make_ui_corner(0.5, 0))
            row.append(av)

            row.append(
                make_fredoka_label(
                    "PlayerName",
                    "",
                    (255, 255, 255),
                    (0, 102, 0, 0),
                    (1, -240, 1, 0),
                    stroke_thickness=2.0,
                    align_x=0,  # Left
                )
            )
            row.append(
                make_fredoka_label(
                    "ValueLabel",
                    "",
                    (120, 235, 110),
                    (1, -8, 0, 0),
                    (0, 128, 1, 0),
                    stroke_thickness=2.0,
                    anchor=(1.0, 0.0),
                    align_x=1,  # Right
                )
            )
            rows_container.append(row)

        gui.append(rows_container)
        screen.append(gui)
        bm.append(screen)
        leaderboards.append(bm)

    return leaderboards


def make_gui_label(
    name: str,
    text: str,
    color: tuple[int, int, int],
    pos: tuple[float, int, float, int],
    size: tuple[float, int, float, int],
    stroke_thickness: float = 3.5,
) -> ET.Element:
    lbl, props = make_item("TextLabel", name)
    add_udim2(props, "Position", *pos)
    add_udim2(props, "Size", *size)
    add_float(props, "BackgroundTransparency", 1.0)
    add_int(props, "BorderSizePixel", 0)
    add_bool(props, "TextScaled", True)
    add_bool(props, "TextWrapped", True)
    add_str(props, "Text", text)
    add_color3(props, "TextColor3", *color)
    add_token(props, "Font", 18)
    lbl.append(make_ui_stroke(stroke_thickness))
    return lbl


def make_plot_upgrade_gui() -> ET.Element:
    gui, props = make_item("SurfaceGui", "PlotUpgradeGui")
    add_token(props, "Face", 5)  # Enum.NormalId.Front
    add_token(props, "SizingMode", 0)  # FixedSize
    add_vec2(props, "CanvasSize", 360, 165)
    add_float(props, "LightInfluence", 0.0)
    add_bool(props, "AlwaysOnTop", False)
    add_bool(props, "ResetOnSpawn", False)
    add_bool(props, "ClipsDescendants", True)
    add_float(props, "MaxDistance", 120.0)
    add_token(props, "ZIndexBehavior", 1)

    bg, bg_props = make_item("Frame", "Container")
    add_udim2(bg_props, "Size", 1, 0, 1, 0)
    add_float(bg_props, "BackgroundTransparency", 1.0)
    add_int(bg_props, "BorderSizePixel", 0)

    top_row, top_props = make_item("Frame", "TopRow")
    add_udim2(top_props, "Position", 0, 0, 0, 0)
    add_udim2(top_props, "Size", 1, 0, 0.52, 0)
    add_float(top_props, "BackgroundTransparency", 1.0)
    add_int(top_props, "BorderSizePixel", 0)

    paw, paw_props = make_item("ImageLabel", "PawIcon")
    add_content(paw_props, "Image", "rbxassetid://115461476503374")
    add_udim2(paw_props, "Position", 0.04, 0, 0.05, 0)
    add_udim2(paw_props, "Size", 0.22, 0, 0.9, 0)
    add_token(paw_props, "ScaleType", 3)  # Fit
    add_float(paw_props, "BackgroundTransparency", 1.0)
    add_int(paw_props, "BorderSizePixel", 0)
    top_row.append(paw)

    top_row.append(make_gui_label("CurSlots", "8", (255, 255, 255), (0.28, 0, 0.05, 0), (0.22, 0, 0.9, 0)))
    top_row.append(make_gui_label("ArrowLabel", ">", (255, 190, 45), (0.50, 0, 0.05, 0), (0.14, 0, 0.9, 0)))
    top_row.append(make_gui_label("NextSlots", "10", (255, 225, 75), (0.64, 0, 0.05, 0), (0.30, 0, 0.9, 0)))
    bg.append(top_row)

    action_box, box_props = make_item("Frame", "ActionBox")
    add_udim2(box_props, "Position", 0.08, 0, 0.56, 0)
    add_udim2(box_props, "Size", 0.84, 0, 0.38, 0)
    add_color3(box_props, "BackgroundColor3", 65, 215, 75)
    add_int(box_props, "BorderSizePixel", 0)
    corner, c_props = make_item("UICorner", "UICorner")
    add_udim(c_props, "CornerRadius", 0.25, 0)
    action_box.append(corner)
    action_box.append(make_ui_stroke(3.0))
    action_box.append(make_gui_label("PriceText", "▲ $5K", (255, 255, 255), (0, 0, 0, 0), (1, 0, 1, 0)))
    bg.append(action_box)

    gui.append(bg)
    return gui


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


def get_world_bounds(node: ET.Element) -> tuple[float, float, float, float, float, float] | None:
    xs, ys, zs = [], [], []
    for it in node.iter("Item"):
        if it.attrib.get("class") in ("Part", "WedgePart", "MeshPart", "UnionOperation"):
            cf = read_cf(it)
            sz = read_vec3(it, "size")
            if cf and sz:
                hx, hy, hz = sz[0] * 0.5, sz[1] * 0.5, sz[2] * 0.5
                for sx in (-hx, hx):
                    for sy in (-hy, hy):
                        for szz in (-hz, hz):
                            xs.append(cf[0] + cf[3] * sx + cf[4] * sy + cf[5] * szz)
                            ys.append(cf[1] + cf[6] * sx + cf[7] * sy + cf[8] * szz)
                            zs.append(cf[2] + cf[9] * sx + cf[10] * sy + cf[11] * szz)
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
            px = side * (46 + (i % 2) * 12)
            prop_m, _ = make_item("Model", f"{key}_Prop_{i}_{'L' if side < 0 else 'R'}")
            if key == "HarvestFields":
                prop_m.append(make_part("Post", (2.4, 14, 2.4), (px, py + 5.5, pz), (95, 62, 35), material=512, can_collide=False))
                prop_m.append(make_part("Pumpkin", (6.0, 5.2, 6.0), (px, py + 14.0, pz), (255, 140, 30), material=256, can_collide=False, shape=0))
            elif key == "PhantomHarbor":
                prop_m.append(make_part("Piling", (2.6, 16, 2.6), (px, py + 6.5, pz), (55, 68, 78), material=512, can_collide=False))
                prop_m.append(make_part("Lantern", (3.6, 4.4, 3.6), (px, py + 16.0, pz), (80, 245, 225), material=256, can_collide=False))
            elif key == "NuclearWasteland":
                prop_m.append(make_part("Barrel", (5.5, 9.0, 5.5), (px, py + 3.5, pz), (45, 52, 48), material=1088, can_collide=False, shape=2))
                prop_m.append(make_part("CoreGlow", (4.0, 2.5, 4.0), (px, py + 9.0, pz), (140, 255, 55), material=256, can_collide=False))
            elif key == "CursedCarnival":
                prop_m.append(make_part("StripePost", (3.0, 18, 3.0), (px, py + 7.5, pz), (170, 35, 130), material=256, can_collide=False))
                prop_m.append(make_part("Spire", (5.5, 5.5, 5.5), (px, py + 18.0, pz), (255, 210, 75), material=256, can_collide=False))
            else:  # EclipseKingdom
                prop_m.append(make_part("Obelisk", (4.5, 24, 4.5), (px, py + 10.5, pz), (35, 32, 48), material=800, can_collide=False))
                prop_m.append(make_part("SunOrb", (6.5, 6.5, 6.5), (px, py + 25.5, pz), col, material=256, can_collide=False, shape=0))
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
            dst_x = side * (38.0 + (abs(cx) / 54.0) * 26.0)
        else:
            side = -1 if cx < 0 else 1
            dst_x = side * min(68.0, max(38.0, abs(cx) * 0.72))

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


LATE_ZONE_WALL_COLORS: dict[str, tuple[tuple[int, int, int], tuple[int, int, int]]] = {
    "HarvestFields": ((105, 72, 42), (235, 145, 40)),
    "PhantomHarbor": ((62, 74, 86), (70, 225, 210)),
    "NuclearWasteland": ((72, 78, 68), (145, 255, 55)),
    "CursedCarnival": ((92, 54, 78), (220, 60, 175)),
    "EclipseKingdom": ((42, 36, 58), (255, 215, 70)),
}


def find_biome_wall_template(ref: ReferencePlace, biome_key: str) -> ET.Element | None:
    """Return a West-side Wall (+ GrassTop child) template from a reference biome's WallSegments."""
    biomes = find_child(ref.ws, "Biomes")
    if biomes is None:
        return None
    biome = find_child(biomes, biome_key)
    if biome is None:
        return None
    wsegs = find_child(biome, "WallSegments")
    if wsegs is None:
        return None
    for seg in wsegs:
        if seg.tag != "Item":
            continue
        for ch in seg:
            if ch.tag == "Item" and get_name(ch) == "Wall":
                cf = read_cf(ch)
                sz = read_vec3(ch, "size")
                gt = next((c for c in ch if c.tag == "Item" and c.attrib.get("class") == "UnionOperation"), None)
                if cf and sz and gt is not None and sz[0] < 40.0 and cf[3] > 0.9 and cf[11] > 0.9:
                    return ch
    return None


def make_wall_block(
    ref: ReferencePlace,
    used_md5: set[str],
    template_wall: ET.Element,
    name: str,
    center_pos: tuple[float, float, float],
    wall_size: tuple[float, float, float],
    pitch_rad: float = 0.0,
    yaw_rad: float = 0.0,
    grass_overhang: float = 1.0,
    grass_height: float = 12.0,
    wall_color: tuple[int, int, int] | None = None,
    grass_color: tuple[int, int, int] | None = None,
    can_collide: bool = True,
) -> ET.Element:
    """Clone a reference Wall + GrassTop pair, resize it, orient with Rx(pitch)*Ry(yaw), and optionally tint."""
    wall = ref.clone(template_wall, used_md5)
    set_prop(wall, "string", "Name", name)
    set_prop(wall, "bool", "Anchored", "true")
    set_prop(wall, "bool", "CanCollide", "true" if can_collide else "false")
    write_vec3(wall, "size", wall_size)
    if wall_color is not None:
        set_prop(wall, "Color3uint8", "Color3uint8", color3uint8_val(*wall_color))

    cp, sp = math.cos(pitch_rad), math.sin(pitch_rad)
    cy, sy = math.cos(yaw_rad), math.sin(yaw_rad)
    # R = Rx(pitch) * Ry(yaw)
    r00, r01, r02 = cy, 0.0, sy
    r10, r11, r12 = sp * sy, cp, -sp * cy
    r20, r21, r22 = -cp * sy, sp, cp * cy
    write_cf(wall, [center_pos[0], center_pos[1], center_pos[2], r00, r01, r02, r10, r11, r12, r20, r21, r22])

    tx, hy, lz = wall_size
    gt = next((c for c in wall if c.tag == "Item" and c.attrib.get("class") == "UnionOperation"), None)
    if gt is not None:
        set_prop(gt, "bool", "Anchored", "true")
        set_prop(gt, "bool", "CanCollide", "true" if can_collide else "false")
        write_vec3(gt, "size", (tx + grass_overhang, grass_height, lz))
        if grass_color is not None:
            set_prop(gt, "bool", "UsePartColor", "true")
            set_prop(gt, "Color3uint8", "Color3uint8", color3uint8_val(*grass_color))
        lx, ly, lz_off = grass_overhang * 0.5, hy * 0.5 - 2.0, 0.0
        gx = center_pos[0] + r00 * lx + r01 * ly + r02 * lz_off
        gy = center_pos[1] + r10 * lx + r11 * ly + r12 * lz_off
        gz = center_pos[2] + r20 * lx + r21 * ly + r22 * lz_off
        write_cf(gt, [gx, gy, gz, r00, r01, r02, r10, r11, r12, r20, r21, r22])
    return wall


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

    forest_wall_tpl = find_biome_wall_template(ref, "Forest")
    desert_wall_tpl = find_biome_wall_template(ref, "Desert")
    recolor_wall_tpl = desert_wall_tpl if desert_wall_tpl is not None else forest_wall_tpl

    # Summit Plaza (Y = 1450, Z = -75..85)
    summit, _ = make_item("Model", "SummitPlaza")
    summit_deck = make_part("SummitDeck", (240, 12, 160), (0, 1444, 5), (58, 217, 0), material=256, top_surface=3)
    ref_lobby = find_child(ref.ws, "Lobby")
    ref_grass = find_child(ref_lobby, "Grass") if ref_lobby is not None else None
    ref_checker_tex = None
    if ref_grass is not None:
        for ch in ref_grass:
            if ch.tag == "Item" and ch.attrib.get("class") == "Texture":
                if ref_checker_tex is None:
                    ref_checker_tex = ch
                summit_deck.append(ref.clone(ch, used_md5))
    summit.append(summit_deck)
    summit.append(make_part("MountainCore", (260, 1438, 260), (0, 719, 55), (85, 85, 95), material=800))

    if forest_wall_tpl is not None:
        summit_walls, _ = make_item("Folder", "SummitWalls")
        # West & East perimeter walls (X = -170..-120 and +120..+170, Z = -75..+135)
        for side, yaw in ((-1, 0.0), (1, math.pi)):
            seg_len = 30.0
            for i in range(7):
                zc = -75.0 + (i + 0.5) * seg_len
                summit_walls.append(
                    make_wall_block(
                        ref, used_md5, forest_wall_tpl,
                        f"Wall_{'W' if side < 0 else 'E'}_{i + 1}",
                        (side * 145.0, 1459.5, zc), (50.0, 27.0, seg_len),
                        yaw_rad=yaw,
                    )
                )
        # Back perimeter wall (X = -120..+120, Z = +85..+135)
        for i in range(8):
            xc = -120.0 + (i + 0.5) * 30.0
            summit_walls.append(
                make_wall_block(
                    ref, used_md5, forest_wall_tpl,
                    f"Wall_Back_{i + 1}",
                    (xc, 1459.5, 110.0), (50.0, 27.0, 30.0),
                    yaw_rad=math.pi * 0.5,
                )
            )
        # Front wing walls framing the 140-stud mountain canyon opening (X = -120..-70 and +70..+120, Z = -75..-59)
        for side in (-1, 1):
            summit_walls.append(
                make_wall_block(
                    ref, used_md5, forest_wall_tpl,
                    f"Wall_Front_{'W' if side < 0 else 'E'}",
                    (side * 95.0, 1459.5, -67.0), (16.0, 27.0, 50.0),
                    yaw_rad=-math.pi * 0.5,
                )
            )
        summit.append(summit_walls)
    ws.append(summit)

    spawn = make_spawn_location("SummitSpawn", (12, 1, 12), (0, 1450.5, -25), (120, 220, 255), transparency=1.0, can_collide=False)
    ws.append(spawn)

    # Walk-on Roll Strip spanning the 140-stud canyon rim at Z = -75..-65 (matching StarterArea)
    ramp, _ = make_item("Model", "LaunchRamp")
    strip = make_part("RollStrip", (140, 1.0, 10), (0, 1449.6, -70), (255, 106, 0), material=256, top_surface=5)
    if ref_checker_tex is not None:
        strip_tex = ref.clone(ref_checker_tex, used_md5)
        set_prop(strip_tex, "token", "Face", "1")
        set_prop(strip_tex, "float", "Transparency", "0.8")
        c3_el = get_prop(strip_tex, "Color3")
        if c3_el is not None:
            c3_el.find("R").text = "1.0"  # type: ignore[union-attr]
            c3_el.find("G").text = "0.91765"  # type: ignore[union-attr]
            c3_el.find("B").text = "0.0"  # type: ignore[union-attr]
        strip.append(strip_tex)
    ramp.append(strip)

    # Inner-edge CrossLine (Z = -65, grass-to-strip boundary) matching reference StarterArea.CrossLine:
    # crisp white Neon dashes + vertical glowing BeamVisual fading upward along the full 140-stud width.
    cross_line = make_part("CrossLine", (140, 0.25, 0.5), (0, 1450.225, -65.0), (248, 248, 248), material=288, transparency=1.0, can_collide=False)
    cl_props = cross_line.find("Properties")
    assert cl_props is not None
    add_bool(cl_props, "CanTouch", False)

    def make_beam_attachment(att_name: str, local_y: float) -> ET.Element:
        att, ap = make_item("Attachment", att_name)
        cf_el = ET.SubElement(ap, "CoordinateFrame", {"name": "CFrame"})
        for k, v in (("X", 0.0), ("Y", local_y), ("Z", 0.0),
                     ("R00", 0.0), ("R01", 1.0), ("R02", 0.0),
                     ("R10", -1.0), ("R11", 0.0), ("R12", 0.0),
                     ("R20", 0.0), ("R21", 0.0), ("R22", 1.0)):
            ET.SubElement(cf_el, k).text = f"{v:g}"
        return att

    att1 = make_beam_attachment("1", -0.25)
    att2 = make_beam_attachment("2", 2.0)
    cross_line.append(att1)
    cross_line.append(att2)

    beam, bp = make_item("Beam", "BeamVisual")
    ET.SubElement(bp, "Ref", {"name": "Attachment0"}).text = att1.attrib["referent"]
    ET.SubElement(bp, "Ref", {"name": "Attachment1"}).text = att2.attrib["referent"]
    add_float(bp, "LightEmission", 0.35)
    add_float(bp, "TextureSpeed", 0.0)
    ET.SubElement(bp, "NumberSequence", {"name": "Transparency"}).text = "0 0.28 0 1 1 0 "
    add_float(bp, "Width0", 140.0)
    add_float(bp, "Width1", 140.0)
    cross_line.append(beam)

    visual_folder, _ = make_item("Folder", "Visual")
    for dx in range(-69, 70, 2):
        visual_folder.append(make_part("Visual", (1.25, 0.25, 0.5), (float(dx), 1450.05, -65.0), (255, 255, 255), material=288, can_collide=False))
    cross_line.append(visual_folder)
    ramp.append(cross_line)
    ramp.append(make_part("RimBarrier", (140, 30, 2), (0, 1465, -75), (255, 255, 255), transparency=1.0, can_collide=True))
    ws.append(ramp)

    # Trail Shop stall on west summit flank (compact scale matching reference stall + chunky TRAILS text)
    shop, _ = make_item("Model", "Shop")
    pt_folder = find_child(ref.rep, "PlotTemplates")
    if pt_folder is not None:
        food_shop_src = find_child(pt_folder, "FoodShop")
        if food_shop_src is not None:
            food_shop = ref.clone(food_shop_src, used_md5)
            wood_el = find_child(food_shop, "Wood")
            wb = get_world_bounds(wood_el) if wood_el is not None else get_world_bounds(food_shop)
            if wb is not None:
                fcx = 0.5 * (wb[0] + wb[1])
                fcz = 0.5 * (wb[4] + wb[5])
                transform_subtree(
                    food_shop,
                    src_origin=(fcx, wb[2], fcz),
                    dst_origin=(-101.0, 1450.0, -46.0),
                    yaw_rad=math.pi * 0.5,
                    scale_xyz=(1.0, 1.0, 1.0),
                    force_anchored=True,
                )
            for zone_name in ("ZonePad", "ActivationCircle"):
                z_node = find_child(food_shop, zone_name)
                if z_node is not None:
                    for part in z_node.iter("Item"):
                        if part.attrib.get("class") in ("Part", "UnionOperation", "MeshPart", "WedgePart"):
                            set_prop(part, "bool", "CanCollide", "false")
                            set_prop(part, "bool", "Anchored", "true")
                    if zone_name == "ZonePad":
                        set_prop(z_node, "float", "Transparency", "1")
                        z_node.append(make_prompt("ShopPrompt", "Open Shop", "Trails Shop", 12.0))
            shop.append(food_shop)
    shop_sign = make_part("SignAnchor", (1.0, 1.0, 1.0), (-101.0, 1461.0, -46.0), (255, 255, 255), transparency=1.0, can_collide=False)
    shop_sign.append(make_stall_billboard("TRAILS", (90, 200, 255), 3.5))
    shop.append(shop_sign)
    ws.append(shop)

    # Sell stall right next to the Trail stall on the west summit flank (inside SummitPlaza so live Rojo sync updates it automatically)
    sell_place_src = find_child(ref.ws, "SellPlace")
    if sell_place_src is not None:
        sell_place = ref.clone(sell_place_src, used_md5)
        for ch in list(sell_place):
            if ch.tag == "Item" and ch.attrib.get("class") in ("BillboardGui", "ProximityPrompt", "Script", "LocalScript", "ModuleScript"):
                sell_place.remove(ch)
        wood_el = find_child(sell_place, "Wood")
        sb = get_world_bounds(wood_el) if wood_el is not None else get_world_bounds(sell_place)
        if sb is not None:
            scx = 0.5 * (sb[0] + sb[1])
            scz = 0.5 * (sb[4] + sb[5])
            # NPC feet sit 0.1 stud below Wood bottom in reference SellPlace (2.5 vs 2.6)
            transform_subtree(
                sell_place,
                src_origin=(scx, sb[2] - 0.1, scz),
                dst_origin=(-85.0, 1450.0, -46.0),
                yaw_rad=0.0,
                scale_xyz=(1.0, 1.0, 1.0),
                force_anchored=True,
            )
        for zone_name in ("ZonePad", "ActivationCircle"):
            z_node = find_child(sell_place, zone_name)
            if z_node is not None:
                for part in z_node.iter("Item"):
                    if part.attrib.get("class") in ("Part", "UnionOperation", "MeshPart", "WedgePart"):
                        set_prop(part, "bool", "CanCollide", "false")
                        set_prop(part, "bool", "Anchored", "true")
                if zone_name == "ZonePad":
                    set_prop(z_node, "float", "Transparency", "1")
                    z_node.append(make_prompt("SellPrompt", "Sell Backpack", "Sell Stall", 12.0))
        sell_sign = make_part("SignAnchor", (1.0, 1.0, 1.0), (-85.0, 1461.0, -46.0), (255, 255, 255), transparency=1.0, can_collide=False)
        sell_sign.append(make_stall_billboard("SELL", (255, 97, 100), 3.5))
        sell_place.append(sell_sign)
        summit.append(sell_place)

    # 5 Summit Plots arranged along the rim facing -Z (clean grass interior with no square pads)
    plots, _ = make_item("Folder", "Plots")
    ref_plots = find_child(ref.ws, "Plots")
    ref_p1 = ref_plots.findall("Item")[0] if ref_plots is not None else None
    ref_p1_cf = read_cf(ref_p1) if ref_p1 is not None else None
    ref_fence = find_child(ref_p1, "Fence") if ref_p1 is not None else None
    ref_lpp = find_child(ref.ws, "LocalPlotProps")
    ref_sign = find_child(ref_lpp, "PlotUpgradeSign") if ref_lpp is not None else None
    ref_training_area = find_child(ref_lpp, "TrainingArea") if ref_lpp is not None else None
    stands_folder = find_child(ref.rep, "PullUpStands")
    stand1_src = find_child(stands_folder, "1") if stands_folder is not None else None

    plot_positions = [(-96, 1450, 36), (-48, 1450, 36), (0, 1450, 36), (48, 1450, 36), (96, 1450, 36)]
    for p_idx, (px, py, pz) in enumerate(plot_positions, start=1):
        pm, _ = make_item("Model", f"Plot_{p_idx}")
        pm.append(make_part("Floor", (38, 1, 44), (px, py + 0.5, pz), (105, 150, 95), material=1280, transparency=1.0, can_collide=False))
        sp = make_part("SpawnPoint", (6, 0.5, 6), (px, py + 1.0, pz - 16), (120, 255, 160), transparency=1.0, can_collide=False)
        pm.append(sp)

        if ref_sign is not None:
            sign = ref.clone(ref_sign, used_md5)
            sb = get_bounds(sign)
            if sb is not None:
                sign_cx = 0.5 * (sb[0] + sb[1])
                sign_min_y = sb[2]
                sign_cz = 0.5 * (sb[4] + sb[5])
                transform_subtree(
                    sign,
                    src_origin=(sign_cx, sign_min_y, sign_cz),
                    dst_origin=(px + 10.5, float(py), pz - 26.5),
                    force_anchored=True,
                )
            face = find_child(sign, "Face")
            if face is not None:
                for ch in list(face):
                    if ch.tag == "Item" and ch.attrib.get("class") in ("ProximityPrompt", "Attachment"):
                        face.remove(ch)
                    elif ch.tag == "Item":
                        for sub in list(ch):
                            if sub.tag == "Item" and sub.attrib.get("class") in ("ProximityPrompt", "Attachment"):
                                ch.remove(sub)
                face.append(make_prompt("FencePrompt", "Upgrade Slots", "Plot Upgrade", 12.0))
                face.append(make_plot_upgrade_gui())
            pm.append(sign)

        if ref_training_area is not None:
            training_area = ref.clone(ref_training_area, used_md5)
            training_spot = find_child(training_area, "TrainingSpot")
            if training_spot is not None:
                upgrade_btn = find_child(training_spot, "UpgradeButton")
                if upgrade_btn is not None:
                    training_spot.remove(upgrade_btn)
                    training_area.append(upgrade_btn)

                ts_cf = read_cf(training_spot)
                if ts_cf is not None:
                    transform_subtree(
                        training_spot,
                        src_origin=(ts_cf[0], ts_cf[1], ts_cf[2]),
                        dst_origin=(px - 10.5, py + 0.15, pz - 29.0),
                        force_anchored=True,
                        force_can_collide=False,
                    )
                for parent_el in list(training_spot.iter("Item")):
                    for ch in list(parent_el):
                        if ch.tag == "Item" and ch.attrib.get("class") in (
                            "ProximityPrompt", "Script", "LocalScript", "ModuleScript"
                        ):
                            parent_el.remove(ch)

                if upgrade_btn is not None:
                    ub_cf = read_cf(upgrade_btn)
                    if ub_cf is not None:
                        transform_subtree(
                            upgrade_btn,
                            src_origin=(ub_cf[0], ub_cf[1], ub_cf[2]),
                            dst_origin=(px - 10.5, py + 0.2, pz - 36.5),
                            force_anchored=True,
                        )
                    for ch in list(upgrade_btn):
                        if ch.tag == "Item" and ch.attrib.get("class") == "ProximityPrompt":
                            upgrade_btn.remove(ch)
                    upgrade_btn.append(make_prompt("UpgradeStandPrompt", "Upgrade Stand", "Training Stand", 10.0))

                    price_anchor = find_child(upgrade_btn, "PriceAnchor")
                    price_bb = find_child(price_anchor, "PriceBillboard") if price_anchor is not None else None
                    holder = find_child(price_bb, "Holder") if price_bb is not None else None
                    if holder is not None:
                        price_holder = find_child(holder, "PriceHolder")
                        price_lbl = find_child(price_holder, "Price") if price_holder is not None else None
                        if price_lbl is not None:
                            set_prop(price_lbl, "string", "Text", "$50")
                        xp_lbl = find_child(holder, "Xp")
                        if xp_lbl is not None:
                            set_prop(xp_lbl, "string", "Text", "+2 XP / rep")
                    if price_bb is not None:
                        for st in price_bb.iter("Item"):
                            if st.attrib.get("class") == "UIStroke":
                                set_prop(st, "float", "Thickness", "0.12")
                                set_prop(st, "token", "StrokeSizingMode", "1")

            stand_model, _ = make_item("Model", "StandModel")
            if stand1_src is not None:
                stand_clone = ref.clone(stand1_src, used_md5)
                strip_neon(stand_clone)
                for parent_el in list(stand_clone.iter("Item")):
                    for ch in list(parent_el):
                        if ch.tag == "Item" and ch.attrib.get("class") in (
                            "ProximityPrompt", "Script", "LocalScript", "ModuleScript"
                        ):
                            parent_el.remove(ch)
                st_b = get_bounds(stand_clone)
                if st_b is not None:
                    scx = 0.5 * (st_b[0] + st_b[1])
                    scz = 0.5 * (st_b[4] + st_b[5])
                    transform_subtree(
                        stand_clone,
                        src_origin=(scx, st_b[2], scz),
                        dst_origin=(px - 10.5, py + 0.3, pz - 29.0),
                        scale_xyz=(1.2, 1.2, 1.2),
                        force_anchored=True,
                    )
                bar_folder = find_child(stand_clone, "Bar")
                if bar_folder is not None:
                    for part in bar_folder.iter("Item"):
                        if part.attrib.get("class") in ("Part", "WedgePart", "MeshPart", "UnionOperation"):
                            set_prop(part, "bool", "CanCollide", "false")
                stand_model.append(stand_clone)
            for ch in list(training_area):
                if ch.tag == "Item" and ch.attrib.get("class") == "Model" and get_name(ch) == "StandModel":
                    training_area.remove(ch)
            training_area.append(stand_model)
            pm.append(training_area)

        if ref_fence is not None and ref_p1_cf is not None:
            fence_model = ref.clone(ref_fence, used_md5)
            fb = get_bounds(fence_model)
            min_fy = fb[2] if fb is not None else ref_p1_cf[1] + 0.5
            transform_subtree(
                fence_model,
                src_origin=(ref_p1_cf[0], min_fy, ref_p1_cf[2]),
                dst_origin=(float(px), float(py), float(pz)),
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
                (px - 11.25 + col * 7.5, py - 0.4, pz - 6 + row * 7.5),
                (170, 180, 200),
                transparency=1.0,
                can_collide=False,
            )
            pads.append(pad)
        pm.append(pads)
        pm.append(make_plot_owner_billboard(float(px), float(py), float(pz)))
        plots.append(pm)
    ws.append(plots)
    ws.append(build_leaderboards_model())

    # 19-Zone Mountain Slope + Terraced Canyon Walls + Extracted Biome Props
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

        zm.append(make_part("SlopeFloor", (140, 8, length + 2), (0, cy - 4, cz), a["color"], pitch_rad=pitch))

        # Two-tiered terraced walls matching reference WallSegments (inner edge X = +/-70)
        zone_wall_tpl = find_biome_wall_template(ref, a["key"])
        late_cols = LATE_ZONE_WALL_COLORS.get(a["key"])
        if zone_wall_tpl is not None:
            tpl, w_col, g_col = zone_wall_tpl, None, None
        else:
            tpl = recolor_wall_tpl
            w_col, g_col = late_cols if late_cols is not None else ((80, 72, 66), a["color"])

        if tpl is not None:
            wall_segs, _ = make_item("Folder", "WallSegments")
            span = length + 2.0
            n_segs = max(2, round(span / 32.0))
            seg_len = span / n_segs
            cp, sp = math.cos(pitch), math.sin(pitch)
            for s_idx in range(n_segs):
                lz = 0.5 * span - (s_idx + 0.5) * seg_len
                seg_folder, _ = make_item("Folder", f"Segment_{s_idx + 1}")
                for side, yaw in ((-1, 0.0), (1, math.pi)):
                    # Tier 1: lower inner terrace (X = +/-70..100, top +30 above SlopeFloor)
                    wy1 = 8.0
                    pos1 = (side * 85.0, cy + wy1 * cp - lz * sp, cz + wy1 * sp + lz * cp)
                    seg_folder.append(
                        make_wall_block(
                            ref, used_md5, tpl, "Wall", pos1, (30.0, 36.0, seg_len),
                            pitch_rad=pitch, yaw_rad=yaw, wall_color=w_col, grass_color=g_col,
                        )
                    )
                    # Tier 2: tall outer canyon wall (X = +/-100..170, top +62 above SlopeFloor)
                    wy2 = 24.0
                    pos2 = (side * 135.0, cy + wy2 * cp - lz * sp, cz + wy2 * sp + lz * cp)
                    seg_folder.append(
                        make_wall_block(
                            ref, used_md5, tpl, "Wall", pos2, (70.0, 68.0, seg_len),
                            pitch_rad=pitch, yaw_rad=yaw, wall_color=w_col, grass_color=g_col,
                        )
                    )
                wall_segs.append(seg_folder)
            zm.append(wall_segs)

        zprops = extract_biome_props(ref, a, used_md5)
        if zprops is None or len(zprops.findall("Item")) == 0:
            zprops = build_late_zone_props(a)
        zm.append(zprops)
        zones_folder.append(zm)
    ws.append(zones_folder)

    # Lighting (reference Ambient/Diffuse ratio keeps studs soft/shallow while ExposureCompensation prevents glare)
    lighting, l_props = make_item("Lighting", "Lighting")
    add_float(l_props, "FogEnd", 100000.0)
    add_float(l_props, "Brightness", 2.6)
    add_color3(l_props, "Ambient", 185, 185, 185)
    add_color3(l_props, "OutdoorAmbient", 70, 70, 70)
    add_float(l_props, "EnvironmentDiffuseScale", 1.0)
    add_float(l_props, "EnvironmentSpecularScale", 0.3)
    add_float(l_props, "ExposureCompensation", -0.35)
    add_bool(l_props, "GlobalShadows", False)
    add_str(l_props, "TimeOfDay", "12:00:00")
    add_float(l_props, "GeographicLatitude", 0.0)
    add_float(l_props, "ShadowSoftness", 0.2)
    add_bool(l_props, "PrioritizeLightingQuality", True)
    add_token(l_props, "Technology", 3)
    add_token(l_props, "LightingStyle", 1)
    atmo, a_props = make_item("Atmosphere", "Atmosphere")
    add_float(a_props, "Density", 0.11)
    add_float(a_props, "Offset", 1.0)
    add_color3(a_props, "Color", 0, 235, 255)
    add_color3(a_props, "Decay", 0, 220, 255)
    lighting.append(atmo)
    for l_cls in ("Sky", "SunRaysEffect", "BloomEffect", "ColorCorrectionEffect"):
        for ch in ref.lighting:
            if ch.tag == "Item" and ch.attrib.get("class") == l_cls and get_name(ch) not in ("AreaGrade", "UIBackdropTint"):
                cloned_fx = ref.clone(ch, used_md5)
                if not get_name(cloned_fx):
                    set_prop(cloned_fx, "string", "Name", l_cls)
                if l_cls == "ColorCorrectionEffect":
                    set_prop(cloned_fx, "float", "Contrast", "0.0")
                    set_prop(cloned_fx, "float", "Saturation", "0.05")
                    set_prop(cloned_fx, "float", "Brightness", "0.0")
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
    for ev in ("Data_Sync", "Notify", "Train_SetState", "Training_Bonus", "Rewards_Sync"):
        el, _ = make_item("RemoteEvent", ev)
        rem_folder.append(el)
    for fn in (
        "Train_Rep", "Training_TapBonus", "Roll_Start", "Roll_Finish",
        "Shop_BuyEgg", "Shop_BuyTrail", "Shop_EquipTrail", "Shop_BuyStand", "Player_SetThrowPower",
        "Plot_PlacePet", "Plot_PickUpPet", "Plot_SellPet", "Plot_SellAll",
        "Plot_EquipBest", "Plot_UpgradeFence", "Plot_UpgradeStand",
        "Rewards_GetState", "Rewards_ClaimGift", "Rewards_ClaimDaily",
        "Settings_Update", "Settings_RedeemCode",
    ):
        el, _ = make_item("RemoteFunction", fn)
        rem_folder.append(el)
    rep.append(rem_folder)

    # Extract asset folders from reference ReplicatedStorage
    for folder_name in ("Animals", "PullUpStands", "PlotTemplates", "MutationTextures", "Music"):
        src_folder = find_child(ref.rep, folder_name)
        assert src_folder is not None, f"Missing {folder_name} in reference ReplicatedStorage"
        cloned_folder = ref.clone(src_folder, used_md5)
        if folder_name == "PullUpStands":
            strip_neon(cloned_folder)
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

    # Export individual Workspace subtrees as .rbxmx for Rojo live sync
    build_dir = ROOT / "build"
    build_dir.mkdir(exist_ok=True)
    for model_name in ("SummitPlaza", "SummitSpawn", "LaunchRamp", "Shop", "Plots", "MountainZones", "Leaderboards"):
        node = find_child(ws, model_name)
        if node is None:
            continue
        m_root = ET.Element("roblox", {"version": "4"})
        m_root.append(copy.deepcopy(node))
        sub_md5 = {
            (el.text or "").strip()
            for el in node.iter("SharedString")
            if (el.text or "").strip()
        }
        m_ss = ET.SubElement(m_root, "SharedStrings")
        for md5 in sorted(sub_md5):
            ss_el = ref.shared_strings.get(md5)
            if ss_el is not None:
                m_ss.append(copy.deepcopy(ss_el))
        m_tree = ET.ElementTree(m_root)
        ET.indent(m_tree, space="  ")
        m_tree.write(build_dir / f"{model_name}.rbxmx", encoding="utf-8", xml_declaration=False)
    print(f"Exported Rojo Workspace models to {build_dir}")


if __name__ == "__main__":
    build()
