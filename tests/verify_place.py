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


def verify_basepart_xml(item: ET.Element):
    cls = item.attrib.get("class")
    name_el = get_prop(item, "Name")
    name = name_el.text if name_el is not None else cls
    assert get_prop(item, "Color") is None, f"{name}: must use Color3uint8, not Color3 Color"
    c3 = get_prop(item, "Color3uint8")
    assert c3 is not None and c3.tag == "Color3uint8", f"{name}: missing Color3uint8"
    assert get_prop(item, "size") is not None and get_prop(item, "size").tag == "Vector3", f"{name}: missing Vector3 size"
    for surf in ("TopSurface", "BottomSurface"):
        s = get_prop(item, surf)
        assert s is not None and s.tag == "token", f"{name}: {surf} must be <token>"
    mat = get_prop(item, "Material")
    assert mat is not None and mat.tag == "token", f"{name}: Material must be <token>"


def main():
    assert PLACE_PATH.exists(), f"{PLACE_PATH.name} missing"
    raw_xml = PLACE_PATH.read_text(encoding="utf-8")
    assert "rbxassetid://" not in raw_xml, "Found forbidden rbxassetid:// reference in place file"

    root = ET.fromstring(raw_xml)
    assert root.tag == "roblox", f"Unexpected root tag: {root.tag}"

    # Verify all Part / SpawnLocation XML serialization details
    for item in root.iter("Item"):
        if item.attrib.get("class") in ("Part", "SpawnLocation"):
            verify_basepart_xml(item)

    ws = find_child(root, "Workspace")
    assert ws is not None, "Workspace missing"
    se = get_prop(ws, "StreamingEnabled")
    assert se is not None and se.text == "false", "StreamingEnabled must be false"

    summit_spawn = find_child(ws, "SummitSpawn")
    assert summit_spawn is not None, "SummitSpawn missing"
    assert summit_spawn.attrib.get("class") == "SpawnLocation", "SummitSpawn must be SpawnLocation"
    neutral = get_prop(summit_spawn, "Neutral")
    assert neutral is not None and neutral.text == "true", "SummitSpawn.Neutral must be true"
    assert abs(get_cframe_y(summit_spawn) - 1450.5) < 0.1, "SummitSpawn must be at Y=1450.5"

    plots = find_child(ws, "Plots")
    assert plots is not None, "Plots folder missing"
    plot_items = [c for c in plots if c.tag == "Item"]
    assert len(plot_items) == 5, f"Expected 5 plots, got {len(plot_items)}"
    for i in range(1, 6):
        plot = find_child(plots, f"Plot_{i}")
        assert plot is not None, f"Plot_{i} missing"
        floor = find_child(plot, "Floor")
        assert floor is not None, f"Plot_{i}.Floor missing"
        assert abs(get_cframe_y(floor) - 1450.5) < 0.1, f"Plot_{i} must be at Y=1450"
        assert find_child(plot, "SpawnPoint") is not None, f"Plot_{i}.SpawnPoint missing"
        assert find_descendant(plot, "ClaimPrompt") is not None, f"Plot_{i}.ClaimPrompt missing"
        assert find_descendant(plot, "FencePrompt") is not None, f"Plot_{i}.FencePrompt missing"
        assert find_descendant(plot, "CashSign") is not None, f"Plot_{i}.CashSign missing"
        assert find_descendant(plot, "OwnerSign") is not None, f"Plot_{i}.OwnerSign missing"
        pads = find_child(plot, "Pads")
        assert pads is not None, f"Plot_{i}.Pads missing"
        for pad_i in range(1, 17):
            assert find_child(pads, f"Pad_{pad_i}") is not None, f"Plot_{i}.Pads.Pad_{pad_i} missing"

    shop = find_child(ws, "Shop")
    assert shop is not None, "Shop missing"
    assert find_descendant(shop, "ShopPrompt") is not None, "ShopPrompt missing"

    train = find_child(ws, "TrainingStations")
    assert train is not None, "TrainingStations missing"
    assert find_descendant(train, "TrainPrompt") is not None, "TrainPrompt missing"

    ramp = find_child(ws, "LaunchRamp")
    assert ramp is not None, "LaunchRamp missing"
    assert find_descendant(ramp, "RollPrompt") is not None, "RollPrompt missing"

    zones = find_child(ws, "MountainZones")
    assert zones is not None, "MountainZones missing"
    zone_items = [c for c in zones if c.tag == "Item"]
    assert len(zone_items) == 19, f"Expected 19 MountainZones, got {len(zone_items)}"
    first_name = get_prop(zone_items[0], "Name").text
    last_name = get_prop(zone_items[-1], "Name").text
    assert first_name == "Forest", f"Expected first zone Forest, got {first_name}"
    assert last_name == "EclipseKingdom", f"Expected last zone EclipseKingdom, got {last_name}"

    lighting = find_child(root, "Lighting")
    assert lighting is not None, "Lighting missing"
    fog_end = get_prop(lighting, "FogEnd")
    assert fog_end is not None and float(fog_end.text) == 100000.0, "Lighting.FogEnd must be 100000"
    atmo = find_child(lighting, "Atmosphere")
    assert atmo is not None, "Atmosphere missing"
    density = get_prop(atmo, "Density")
    assert density is not None and float(density.text) <= 0.12, "Atmosphere.Density must be <= 0.12"

    rep = find_child(root, "ReplicatedStorage")
    assert rep is not None, "ReplicatedStorage missing"
    cfg = find_child(rep, "Config")
    shared = find_child(rep, "Shared")
    rem = find_child(rep, "Remotes")
    assert cfg is not None and shared is not None and rem is not None

    for p in sorted((SRC / "ReplicatedStorage/Config").glob("*.luau")):
        mod = find_child(cfg, p.stem)
        assert mod is not None and mod.attrib.get("class") == "ModuleScript", f"Missing Config.{p.stem}"
        src = get_prop(mod, "Source")
        assert src is not None and src.text and len(src.text.strip()) > 0, f"Empty Config.{p.stem}"

    for p in sorted((SRC / "ReplicatedStorage/Shared").glob("*.luau")):
        mod = find_child(shared, p.stem)
        assert mod is not None and mod.attrib.get("class") == "ModuleScript", f"Missing Shared.{p.stem}"
        src = get_prop(mod, "Source")
        assert src is not None and src.text and len(src.text.strip()) > 0, f"Empty Shared.{p.stem}"

    for ev in ("Data_Sync", "Notify"):
        el = find_child(rem, ev)
        assert el is not None and el.attrib.get("class") == "RemoteEvent", f"Missing RemoteEvent {ev}"

    for fn in (
        "Train_Rep", "Roll_Start", "Roll_Finish",
        "Shop_BuyEgg", "Shop_BuyStand",
        "Plot_PlacePet", "Plot_PickUpPet", "Plot_SellPet",
        "Plot_EquipBest", "Plot_UpgradeFence", "Plot_ClaimIncome",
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
        scr = find_child(sss, exp_name)
        assert scr is not None and scr.attrib.get("class") == exp_cls, f"Missing ServerScriptService.{exp_name}"
        src = get_prop(scr, "Source")
        assert src is not None and src.text and len(src.text.strip()) > 0, f"Empty ServerScriptService.{exp_name}"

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
        scr = find_child(client_folder, exp_name)
        assert scr is not None and scr.attrib.get("class") == exp_cls, f"Missing Client.{exp_name}"
        src = get_prop(scr, "Source")
        assert src is not None and src.text and len(src.text.strip()) > 0, f"Empty Client.{exp_name}"

    print("PLACE VERIFICATION PASSED")


if __name__ == "__main__":
    main()
