"""FigCraft screens of the app, built from JSON specs, the app's own map and the shared tokens.

  python3 design/figcraft/build.py check     are all specs valid?
  python3 design/figcraft/build.py all       rebuild shadowmaster.figcraft and render/
  python3 design/figcraft/build.py audit     was the saved file built from the current sources?
  python3 design/figcraft/build.py pull      copy token values changed in FigCraft into tokens.json

One spec makes two frames, Light and Dark. The format is in SPEC.md. Runs FigCraft without a window through
figcraft-cli (set FIGCRAFT_CLI if it is not in /Applications); it never touches a document you have open.
"""
import atexit
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
DESIGN = HERE.parent
CLI = os.environ.get("FIGCRAFT_CLI", "/Applications/FigCraft.app/Contents/MacOS/figcraft-cli")
TARGET = HERE / "shadowmaster.figcraft"
STAMP = HERE / "built.json"
BACKUP = DESIGN / "backup" / "shadowmaster.figcraft"
RENDER = DESIGN / "render"
TOKENS = DESIGN / "tokens" / "tokens.json"
WIDTH, HEIGHT = 390, 844
SCREENS, FOUNDATIONS = "Screens", "Foundations"
MODES = ("Light", "Dark")
COLLECTION = "ShadowMaster"
SCALES = ("spacing", "radius", "icon", "size", "elevation")

TOK = json.loads(TOKENS.read_text())
MAPS = json.loads((HERE / "maps.json").read_text())
ICONS = {name: int(code, 16) for name, code in (line.split() for line in (HERE / "icons.txt").read_text().splitlines())}
PALETTE = TOK["palette"] | TOK["extended"]
SPACING, RADII, ICON, SIZE = TOK["spacing"], TOK["radius"] | {"full": 999}, TOK["icon"], TOK["size"]
WEIGHT = {400: "Regular", 500: "Medium"}


# ---------------------------------------------------------------- FigCraft
_cli = None


@atexit.register
def close():
    global _cli
    if _cli:
        _cli.terminate()
        _cli.wait()
        _cli = None


def _request(method, params):
    _cli.stdin.write(json.dumps({"jsonrpc": "2.0", "id": 1, "method": method, "params": params}) + "\n")
    _cli.stdin.flush()
    line = _cli.stdout.readline()
    if not line:
        raise RuntimeError("figcraft-cli closed its output")
    reply = json.loads(line)
    if "error" in reply:
        raise RuntimeError(f"{method}: {reply['error']}")
    return reply["result"]


def ex(command, **params):
    """Runs one FigCraft command and returns its answer."""
    global _cli
    if _cli is None:
        _cli = subprocess.Popen(
            [CLI, "mcp", "--headless", "--automation-read-root", str(DESIGN), "--automation-write-root", str(DESIGN)],
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
        _request("initialize", {"protocolVersion": "2024-11-05", "capabilities": {},
                                "clientInfo": {"name": "shadowmaster-design", "version": "1"}})
    result = _request("tools/call", {"name": "run_command", "arguments": {"command": command, "params": params}})
    if result.get("isError"):
        raise RuntimeError(f"{command}: {result['content']}")
    return json.loads(result["content"][0]["text"])


# ---------------------------------------------------------------- values: token names only
def pick(table, name, what):
    if name == 0:
        return 0
    if name not in table:
        raise ValueError(f"{name!r} is not a {what} token")
    return table[name]


def colour(name):
    if name == "none":
        return "none"
    pick(PALETTE, name, "colour")
    return {"$var": f"{COLLECTION}/{name}"}


# ---------------------------------------------------------------- nodes -> FigCraft commands
class Emit:
    def __init__(self):
        self.commands = []
        self.links = []  # (layer, the frame it leads to)

    def create(self, kind, parent, name, props, **extra):
        ref = f"n{len(self.commands)}"
        params = {"type": kind, "name": name, "props": props, "select": False, **extra}
        if parent is not None:
            params["parent"] = {"$ref": parent}
        self.commands.append({"command": "node.create", "params": params, "as": ref})
        return ref

    def bind(self, ref, field, variable):
        self.commands.append({"command": "variable.bind",
                              "params": {"ids": [{"$ref": ref}], "field": field, "variable": variable}})


def sizing(node, direction, h="hug"):
    """w and h: pixels, "fill" or "hug". Children fill a column and hug a row."""
    out = {}
    for key, axis, default in (("w", "H", "fill" if direction == "v" else "hug"), ("h", "V", h)):
        value = node.get(key, default)
        if isinstance(value, (int, float)):
            out |= {"width" if key == "w" else "height": value, f"sizing{axis}": "fixed"}
        else:
            out[f"sizing{axis}"] = value
    return out


def box(e, n, parent, direction, layout):
    pads = n.get("pad", [0, 0, 0, 0])  # top, right, bottom, left
    radii = n.get("radius", 0)
    radii = radii if isinstance(radii, list) else [radii] * 4
    p = {"fill": colour(n.get("bg", "none")), "layout": "horizontal" if layout == "h" else "vertical",
         "gap": pick(SPACING, n.get("gap", 0), "spacing"), "padding": [pick(SPACING, s, "spacing") for s in pads],
         "mainAlign": n.get("main", "min"), "crossAlign": n.get("cross", "min"),
         "cornerRadius": [pick(RADII, r, "radius") for r in radii], "clip": bool(n.get("clip")), **sizing(n, direction)}
    if "border" in n:
        p |= {"stroke": colour(n["border"]), "strokeWeight": 1, "strokeAlign": "inside"}
    ref = e.create("frame", parent, n.get("name", "Row" if layout == "h" else "Column"), p)
    if n.get("gap"):
        e.bind(ref, "gap", f"spacing/{n['gap']}")
    for side, token in zip(("paddingTop", "paddingRight", "paddingBottom", "paddingLeft"), pads):
        if token:
            e.bind(ref, side, f"spacing/{token}")
    if len(set(radii)) == 1 and radii[0] in TOK["radius"]:
        e.bind(ref, "cornerRadius", f"radius/{radii[0]}")
    if "to" in n:
        e.links.append((ref, n["to"]))
    for child in n.get("c", []):
        if child:
            emit(e, child, ref, layout)
    return ref


def text(e, n, parent, direction):
    pick(TOK["type"], n["style"], "type")
    p = {"textStyle": f"Type/{n['style']}", "fill": colour(n["color"]), "textAlign": n.get("align", "left")}
    width = n.get("w", "fill" if direction == "v" else "hug")
    if width == "hug":
        p["textAutoResize"] = "widthAndHeight"
    else:
        p |= {"textAutoResize": "height", "sizingH": width}
    return e.create("text", parent, n["v"][:40], p, text=n["v"])


def icon(e, n, parent, direction):
    size = pick(ICON, n.get("size", "base"), "icon size")
    return e.create("text", parent, f"icon/{n['v']}", {
        "fontFamily": "Material Icons", "fontStyle": "Regular", "fontSize": size, "lineHeight": size,
        "fill": colour(n["color"]), "textAutoResize": "widthAndHeight"}, text=chr(pick(ICONS, n["v"], "icon")))


def rect(e, n, parent, direction):
    p = {"fill": colour(n["bg"]), "cornerRadius": pick(RADII, n.get("radius", 0), "radius"), **sizing(n, direction, h=1)}
    return e.create("rectangle", parent, n.get("name", "Box"), p)


def absolute(e, n, parent, direction):
    """Children at fixed places, for the map and the slider."""
    w, h = n["size"]
    ref = e.create("frame", parent, n["name"], {
        "fill": colour(n.get("bg", "none")), "layout": "none", "clip": bool(n.get("clip")), "width": w, "height": h,
        "sizingH": "fixed", "sizingV": "fixed"})
    for kind, name, x, y, cw, ch, bg in n["c"]:
        p = {"fill": colour(bg)}
        if kind == "bar":
            kind, p["cornerRadius"] = "rectangle", min(cw, ch) / 2
        e.create(kind, ref, name, p, x=x, y=y, width=cw, height=ch)
    return ref


# ---- the map: the app's own streets, houses and routes, see maps.json
def moved(path, dx, dy):
    numbers = iter((dx, dy) * path.count(" "))
    return re.sub(r"-?[\d.]+", lambda m: f"{float(m[0]) + next(numbers):.1f}", path)


def map_(e, n, parent, direction):
    m = MAPS["maps"][n["state"]]
    layers = MAPS["layers"]
    w, h = m["size"]
    ref = e.create("frame", parent, "Map", {"fill": colour("mapGround"), "layout": "none", "clip": True,
                                            "width": w, "height": h, "sizingH": "fixed", "sizingV": "fixed"})
    if "to" in n:
        e.links.append((ref, n["to"]))

    def draw(name, path, **props):
        if path:
            e.create("vector", ref, name, {"fill": "none", **props}, path=moved(path, w / 2, h / 2))

    def lines(name, by_light, width, **props):
        for light, path in by_light.items():
            draw(f"{name}/{light}", layers[path] if isinstance(path, int) else path,
                 stroke=colour(f"light{light.capitalize()}"), strokeWeight=width, strokeCap="round", **props)

    def disc(name, at, size, fill):
        e.create("ellipse", ref, name, {"fill": colour(fill)}, x=at[0] + w / 2 - size / 2, y=at[1] + h / 2 - size / 2,
                 width=size, height=size)

    draw("Houses", layers[m["houses"]], fill=colour("mapHouse"), stroke=colour("mapHouseEdge"),
         strokeWeight=m["street"] / 4)
    draw("Trees", layers[m["trees"]], fill=colour("mapTree"))
    routed = "shady" in m
    lines("Street", m["streets"], m["street"], opacity=TOK["opacity"]["streetBehindRoute"] if routed else 1)
    for name, width in (("short", SIZE["lineShort"]), ("shady", SIZE["lineShady"])):
        if name in m:
            draw(f"{name}/halo", "".join(m[name].values()), stroke=colour("routeHalo"),
                 strokeWeight=width + 2 * SIZE["lineHalo"], strokeCap="round")
            lines(name, m[name], width)
    def glyph(name, at, size, ink="pin"):
        e.create("text", ref, f"icon/{name}", {
            "fontFamily": "Material Icons", "fontStyle": "Regular", "fontSize": size, "lineHeight": size,
            "fill": colour(ink), "textAutoResize": "widthAndHeight"}, text=chr(pick(ICONS, name, "icon")),
            x=at[0] + w / 2 - size / 2, y=at[1] + h / 2 - size / 2)

    for at in m["saved"]:
        if at != m["picked"]:
            disc("Saved", at, SIZE["pin"], "routeHalo")
            glyph("bookmark", at, ICON["small"])
    for letter, at in (("A", m["from"]), ("B", m["to"])):
        if at:
            disc(f"Pin {letter}/halo", at, SIZE["pin"] + 2 * SIZE["mapHalo"], "routeHalo")
            disc(f"Pin {letter}", at, SIZE["pin"], "pin")
            e.create("text", ref, f"Pin {letter}/letter", {
                "textStyle": "Type/titleSmall", "fill": colour("onPin"), "textAlign": "center",
                "textAutoResize": "none"}, text=letter,
                x=at[0] + w / 2 - SIZE["pin"] / 2, y=at[1] + h / 2 - 10, width=SIZE["pin"], height=20)
    if m["picked"]:
        glyph("place", [m["picked"][0], m["picked"][1] - ICON["large"] * 0.42], ICON["large"])
    if m["button"]:
        size, edge = SIZE["button"], SPACING["s16"] + 4  # 48 to touch, 40 to see
        e.create("rectangle", ref, "Button", {"fill": colour("primaryContainer"), "cornerRadius": RADII["medium"]},
                 x=w - edge - size, y=h - edge - size, width=size, height=size)
        glyph(m["button"], [w / 2 - edge - size / 2, h / 2 - edge - size / 2], ICON["base"], "onPrimaryContainer")
    if m["here"]:
        disc("Here/halo", m["here"], SIZE["here"] + 2 * SIZE["mapHalo"], "routeHalo")
        disc("Here", m["here"], SIZE["here"], "here")
    return ref


# ---- parts of the app, by the names used in the specs
def T(v, style, color, **more):
    return {"t": "text", "v": v, "style": style, "color": color, **more}


def I(v, color, size="base"):
    return {"t": "icon", "v": v, "color": color, "size": size}


def link(n, key="to"):
    """Makes a layer lead to the frame that `key` of the spec names."""
    return {"to": n[key]} if key in n else {}


def chip(label, icon_=None, **more):
    return {"t": "row", "name": f"Chip/{label}", "h": SIZE["chip"], "border": "outlineVariant", "radius": "small",
            "gap": "s8", "pad": [0, "s16", 0, "s8" if icon_ else "s16"], "cross": "center",
            "c": [icon_ and I(icon_, "primary", "small"), T(label, "labelLarge", "onSurface")], **more}


def when(n):
    """The day and time of the walk. `now`: a time was chosen, so there is a way back to the present."""
    return {"t": "row", "name": "When", "h": SIZE["minTapTarget"], "w": "fill", "gap": "s8", "cross": "center", "c": [
        chip(n["day"], "calendar_today"), chip(n["time"], "schedule", **link(n, "timeTo")),
        chip(n["now"], **link(n, "nowTo")) if "now" in n else None]}


def iconbutton(v, color="onSurfaceVariant", **more):
    return {"t": "row", "name": f"IconButton/{v}", "w": SIZE["minTapTarget"], "h": SIZE["minTapTarget"],
            "main": "center", "cross": "center", "c": [I(v, color)], **more}


def bar(name, c):
    return {"t": "col", "name": f"{name}Place", "pad": ["s8", "s16", "s8", "s16"], "c": [
        {"t": "row", "name": name, "w": "fill", "bg": "surfaceContainerHigh", "radius": "extraLarge", "cross": "center",
         "pad": [0, "s4", 0, "s16"], "c": c}]}


def searchbar(n):
    return bar("SearchBar", [
        {"t": "row", "name": "Field", "w": "fill", "h": SIZE["searchBar"], "gap": "s12", "cross": "center", **link(n),
         "c": [I("search", "onSurface"), T(n["v"], "bodyLarge", "onSurfaceVariant", w="fill")]},
        iconbutton("bookmarks", **link(n, "favouritesTo")), iconbutton("settings", **link(n, "settingsTo"))])


def ends(n):
    """A and B of the route. An end without a name shows its hint."""
    def end(letter, name, hint, **more):
        return {"t": "row", "name": f"End/{letter}", "w": "fill", "h": SIZE["minTapTarget"], "gap": "s12",
                "cross": "center", **more, "c": [
                    {"t": "row", "name": "Letter", "w": SIZE["pin"], "h": SIZE["pin"], "radius": "full", "bg": "pin",
                     "main": "center", "cross": "center", "c": [T(letter, "titleSmall", "onPin")]},
                    T(name or hint, "bodyLarge", "onSurface" if name else "onSurfaceVariant", w="fill")]}
    return bar("Ends", [{"t": "col", "name": "Fields", "w": "fill", "c": [
        end("A", n.get("from"), "Откуда", **link(n, "fromTo")), end("B", n.get("goal"), "Куда")]},
        iconbutton("close", **link(n, "closeTo"))])


def card(n):
    return {"t": "row", "name": "Place", "w": "fill", "pad": [0, 0, "s8", 0], "c": [
        {"t": "col", "name": "Words", "w": "fill", "c": [T(n["v"], "titleLarge", "onSurface"),
                                                         T(n["second"], "bodyMedium", "onSurfaceVariant")]},
        iconbutton("bookmark" if n.get("saved") else "bookmark_border", **link(n, "saveTo")),
        iconbutton("close", **link(n, "closeTo"))]}


def appbar(n):
    """`field`: a text field instead of a title, with `v` typed in or `hint` shown."""
    field = "field" in n
    title = T(n["v"], "bodyLarge" if field else "titleLarge", "onSurface", w="fill") if "v" in n else T(
        n["hint"], "bodyLarge", "onSurfaceVariant", w="fill")
    end = {"t": "row", "name": f"Button/{n['action']}", "h": SIZE["minTapTarget"], "cross": "center",
           "pad": [0, "s8", 0, 0], "c": [T(n["action"], "labelLarge", "primary")],
           **link(n, "actionTo")} if "action" in n else iconbutton(n["end"], **link(n, "endTo")) if "end" in n else None
    return {"t": "col", "name": "AppBar", "c": [
        {"t": "row", "name": "Bar", "w": "fill", "h": SIZE["searchBar"], "cross": "center", "gap": 0 if field else "s16",
         "pad": [0, "s8", 0, "s4"], "c": [iconbutton(n.get("start", "arrow_back"), "onSurface", **link(n, "backTo")),
                                         title, end]},
        divider(n) if field else None]}


def divider(n):
    return {"t": "box", "name": "Divider", "bg": "outlineVariant", "h": 1}


def item(n):
    return {"t": "row", "name": f"Item/{n['v']}", "w": "fill", "cross": "center", "gap": "s16", **link(n),
            "pad": ["s8", "s24" if "end" in n else "s16", "s8", "s16"], "h": n.get("h", 72 if "second" in n else 56), "c": [
                I(n["icon"], "onSurfaceVariant") if "icon" in n else None,
                {"t": "col", "name": "Words", "w": "fill", "c": [
                    T(n["v"], "bodyLarge", "onSurface"),
                    T(n["second"], "bodyMedium", "onSurfaceVariant") if "second" in n else None]},
                iconbutton(n["end"], **link(n, "endTo")) if "end" in n else None]}


def heading(n):
    return {"t": "col", "name": "Heading", "pad": ["s16", "s16", "s8", "s16"], "c": [T(n["v"], "titleSmall", "primary")]}


def segmented(n):
    return {"t": "col", "name": "SegmentedPlace", "pad": [0, "s16", 0, "s16"], "c": [
        {"t": "row", "name": "Segmented", "w": "fill", "radius": "full", "border": "outline", "clip": True, "c": [
            {"t": "row", "name": f"Segment/{label}", "w": "fill", "h": SIZE["button"], "main": "center",
             "cross": "center", "bg": "secondaryContainer" if i == n["on"] else "none", "border": "outline",
             "c": [T(label, "labelLarge", "onSecondaryContainer" if i == n["on"] else "onSurface")]}
            for i, label in enumerate(n["options"])]}]}


def field(n):
    return {"t": "col", "name": f"Field/{n['label']}", "pad": ["s8", 0, "s8", 0], "c": [
        T(n["label"], "bodySmall", "onSurfaceVariant"),
        {"t": "col", "name": "Box", "border": "outline", "radius": "extraSmall", "h": n["h"], "pad": ["s16"] * 4,
         "c": [T(n["v"], "bodyLarge", "onSurface")]}]}


def textbutton(n):
    return {"t": "row", "name": f"Button/{n['v']}", "w": n.get("w", "hug"), "h": SIZE["minTapTarget"], "main": "center",
            "cross": "center", "pad": [0, "s12", 0, "s12"], **link(n),
            "c": [T(n["v"], "labelLarge", n.get("color", "primary"))]}


def menu(n):
    return {"t": "col", "name": "Menu", "bg": "surfaceContainer", "radius": "extraSmall", "w": "hug",
            "pad": ["s8", 0, "s8", 0], "c": [
                {"t": "row", "name": f"MenuItem/{v}", "w": "hug", "h": SIZE["minTapTarget"], "cross": "center",
                 "pad": [0, "s24", 0, "s12"], "c": [T(v, "labelLarge", "onSurface")]} for v in n["c"]]}


def walkbar(n):
    return {"t": "row", "name": "WalkBar", "h": 56, "w": "fill", "gap": "s8", "pad": [0, "s16", 0, "s16"],
            "cross": "center", "c": [I("schedule", "onSurface"), T(n["time"], "titleMedium", "onSurface"),
                                     T(n["note"], "bodySmall", "onSurfaceVariant", w="fill") if "note" in n else None]}


def panel(n):
    return {"t": "row", "name": "PanelBack", "bg": "mapGround", "w": "fill", "h": "fill", "c": [
        {"t": "col", "name": "Panel", "bg": "surfaceContainerLow", "radius": ["extraLarge", "extraLarge", 0, 0],
         "w": "fill", "h": "fill", "pad": ["s16", "s16", "s12", "s16"], "c": n["c"]}]}


def route(n):
    """`parts`: metres in the shade of houses, of trees, and in the sun."""
    strong = n.get("strong")
    style = "titleSmall" if strong else "bodyMedium"
    height = SIZE["routeBarStrong" if strong else "routeBar"]
    whole, room, x, bars = sum(n["parts"]), WIDTH - 2 * SPACING["s16"], 0, []
    for name, metres in zip(("lightBuilding", "lightTree", "lightSun"), n["parts"]):
        if metres:
            width = room * metres / whole
            bars.append(("rectangle", name, x, 0, width, height, name))
            x += width
    return {"t": "col", "name": f"Route/{n['v']}", "gap": "s4", "pad": ["s4", 0, "s4", 0], "c": [
        {"t": "row", "name": "Words", "w": "fill", "main": "spaceBetween", "c": [
            T(n["v"], style, "onSurface"), T(n["sum"], style, "onSurface")]},
        {"t": "col", "name": "Bar", "radius": "extraSmall", "clip": True, "h": height, "c": [
            {"t": "absolute", "name": "Light", "size": [room, height], "c": bars}]}]}


def slider(n):
    """The current Material 3 slider: thick track, upright handle, 21 stops."""
    left, right = 24, WIDTH - 2 * SPACING["s16"] - 24
    at = left + (right - left) * n["value"]
    c = []
    if at - 8 > left:
        c.append(("bar", "Active", left - 0, 16, at - 8 - left, 16, "primary"))
    if at + 8 < right:
        c.append(("bar", "Inactive", at + 8, 16, right - at - 8, 16, "secondaryContainer"))
    for i in range(21):
        x = left + 8 + (right - left - 16) * i / 20
        if abs(x - at) > 9:
            c.append(("ellipse", "Stop", x - 2, 22, 4, 4, "onPrimary" if x < at else "onSecondaryContainer"))
    c.append(("bar", "Handle", at - 2, 2, 4, 44, "primary"))
    return {"t": "col", "name": "ShadeSlider", **link(n), "c": [
        {"t": "absolute", "name": "Slider", "size": [WIDTH - 2 * SPACING["s16"], 48], "c": c},
        {"t": "row", "name": "Ends", "w": "fill", "main": "spaceBetween", "c": [
            T(n["min"], "bodySmall", "onSurfaceVariant"), T(n["max"], "bodySmall", "onSurfaceVariant")]}]}


def live(n):
    on = n.get("on", True)
    return {"t": "row", "name": "LiveShade", "w": "fill", "pad": ["s8", 0, "s8", 0], "gap": "s16", "cross": "center", "c": [
        {"t": "row", "name": "Checkbox", "w": SIZE["button"], "h": SIZE["button"], "main": "center", "cross": "center",
         "c": [I("check_box" if on else "check_box_outline_blank", "primary" if on else "onSurfaceVariant")]},
        {"t": "col", "name": "Words", "w": "fill", "c": [T(n["v"], "bodyLarge", "onSurface"),
                                                         T(n["hint"], "bodySmall", "onSurfaceVariant")]}]}


def button(n):
    filled = n.get("kind", "filled") == "filled"
    return {"t": "row", "name": f"Button/{n['v']}", "w": "fill", "h": SIZE["button"], "radius": "full",
            "bg": "primary" if filled else "none", **({} if filled else {"border": "outline"}), "main": "center",
            "cross": "center", "c": [T(n["v"], "labelLarge", "onPrimary" if filled else "primary")], **link(n)}


def buttons(n):
    return {"t": "row", "name": "Buttons", "w": "fill", "h": SIZE["minTapTarget"], "gap": "s8", "cross": "center",
            "c": [{"t": "button", **b} for b in n["c"]]}


def credits(n):
    return {"t": "col", "name": "Credits", "pad": ["s8", 0, 0, 0], "c": [T(n["v"], "labelSmall", "onSurfaceVariant")]}


def gap(n):
    return {"t": "box", "name": "Gap", "bg": "none", "h": pick(SPACING, n["h"], "spacing")}


def snackbar(n):
    return {"t": "row", "name": "Snackbar", "bg": "inverseSurface", "radius": "extraSmall", "w": "fill",
            "pad": ["s12", "s16", "s12", "s16"], "cross": "center",
            "c": [T(n["v"], "bodyMedium", "onInverseSurface", w="fill")]}


PARTS = {f.__name__: f for f in (when, searchbar, ends, card, appbar, divider, item, heading, segmented, field,
                                 textbutton, menu, walkbar, panel, route, slider, live, button, buttons, credits, gap,
                                 snackbar)}
BASE = {"text": text, "icon": icon, "box": rect, "absolute": absolute, "map": map_,
        "col": lambda e, n, p, d: box(e, n, p, d, "v"), "row": lambda e, n, p, d: box(e, n, p, d, "h")}


def emit(e, node, parent, direction):
    kind = node["t"]
    if kind in BASE:
        return BASE[kind](e, node, parent, direction)
    if kind not in PARTS:
        raise ValueError(f"unknown node type {kind!r}")
    return emit(e, PARTS[kind](node), parent, direction)


# ---------------------------------------------------------------- frames
def specs():
    found = {p.stem: json.loads(p.read_text()) for p in (HERE / "specs").glob("*.json")}
    return dict(sorted(found.items(), key=lambda item: item[1]["order"]))


def screen(key, spec, mode, x, y):
    e = Emit()
    root = e.create("frame", None, f"{spec['name']} · {mode}", {
        "fill": colour("surface"), "layout": "vertical", "clip": True, "sizingH": "fixed", "sizingV": "fixed"},
        x=x, y=y, width=WIDTH, height=HEIGHT)
    for node in spec["c"]:
        emit(e, {**node, "state": key} if node["t"] == "map" else node, root, "v")
    if "snackbar" in spec:
        holder = e.create("frame", root, "SnackbarPlace", {
            "fill": "none", "layout": "vertical", "absolute": True, "x": 0, "y": 0, "width": WIDTH, "height": HEIGHT,
            "sizingH": "fixed", "sizingV": "fixed", "mainAlign": "max",
            "padding": [0, SPACING["s16"], SPACING["s12"], SPACING["s16"]]})
        emit(e, {"t": "snackbar", "v": spec["snackbar"]}, holder, "v")
    if "menu" in spec:
        holder = e.create("frame", root, "MenuPlace", {
            "fill": "none", "layout": "vertical", "absolute": True, "x": 0, "y": 0, "width": WIDTH, "height": HEIGHT,
            "sizingH": "fixed", "sizingV": "fixed", "crossAlign": "max",
            "padding": [SPACING["s4"], SPACING["s4"], 0, 0]})
        e.links += [(holder, spec["menuTo"])]
        emit(e, {"t": "menu", "c": spec["menu"]}, holder, "v")
    return e


def push_tokens():
    cmds = [{"command": "variable.createCollection", "params": {"name": COLLECTION, "modes": list(MODES)}}]
    for name, v in PALETTE.items():
        code = f"colorScheme.{name}" if name in TOK["palette"] else f"context.mapColors.{name}"
        cmds.append({"command": "variable.create", "params": {
            "collection": COLLECTION, "name": name, "type": "color", "description": code,
            "values": {"Light": v["light"], "Dark": v["dark"]}}})
    for scale in SCALES:
        cmds.append({"command": "variable.createCollection", "params": {"name": scale}})
        cmds += [{"command": "variable.create", "params": {"collection": scale, "name": k, "type": "number", "value": v}}
                 for k, v in TOK[scale].items()]
    for name, t in TOK["type"].items():
        cmds.append({"command": "style.create", "params": {
            "type": "text", "name": f"Type/{name}", "description": f"textTheme.{name}", "value": {
                "fontFamily": "Roboto", "fontStyle": WEIGHT[t["weight"]], "fontSize": t["size"],
                "lineHeight": {"unit": "percent", "value": round(t["height"] * 100, 2)},
                "letterSpacing": {"unit": "pixels", "value": t["letterSpacing"]}}}})
    ex("command.batch", label="Tokens", commands=cmds)


def foundations(mode):
    def group(title, rows, w=300):
        return {"t": "col", "name": title, "gap": "s8", "w": w, "c": [T(title, "titleLarge", "onSurface"), *rows]}

    def line(*c):
        return {"t": "row", "gap": "s12", "cross": "center", "w": "fill", "c": list(c)}

    def swatches(names):
        return [line({"t": "row", "name": f"swatch/{k}", "w": 32, "h": 32, "radius": "small", "bg": k,
                      "border": "outlineVariant"},
                     T(f"{k}  {PALETTE[k][mode.lower()]}", "bodySmall", "onSurface", w="fill")) for k in names]
    roles = list(TOK["palette"])
    half = (len(roles) + 1) // 2
    return {"t": "row", "name": f"Foundations · {mode}", "bg": "surface", "pad": ["s32"] * 4, "gap": "s32", "w": "hug", "c": [
        group("Material 3 colours", swatches(roles[:half])), group("Continued", swatches(roles[half:])),
        group("Map and light", swatches(TOK["extended"])),
        group("Type", [T(f"{k} {t['size']}", k, "onSurface", w="hug") for k, t in TOK["type"].items()], 480),
        group("Spacing", [line(T(f"{k}  {v}", "bodySmall", "onSurface"), {"t": "box", "bg": "primary", "w": v, "h": 16})
                          for k, v in SPACING.items()], 160),
        group("Shape", [line({"t": "row", "w": 64, "h": 64, "radius": k, "bg": "primaryContainer"},
                             T(f"{k}  {v}", "bodySmall", "onSurface")) for k, v in TOK["radius"].items()], 200)]}


def links(e):
    known = specs()
    for _, goal in e.links:
        if goal not in known:
            raise ValueError(f"no frame {goal!r} to go to")
    return e.links


def check():
    bad, all_specs = 0, specs()
    for key, spec in all_specs.items():
        try:
            links(screen(key, spec, "Light", 0, 0))
        except (KeyError, ValueError) as error:
            bad += 1
            print(f"FAIL {key}: {error!r}")
    print(f"check: {len(all_specs)} specs, {bad} problem(s)")
    return bad


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()[:16]


def sources():
    """A fingerprint of everything the FigCraft file is made from."""
    parts = [Path(__file__), TOKENS, HERE / "maps.json", HERE / "icons.txt", *sorted((HERE / "specs").glob("*.json"))]
    return {str(p.relative_to(DESIGN)): digest(p) for p in map(Path.resolve, parts)}


def build_all():
    if check():
        return 1
    if TARGET.exists() and STAMP.exists() and changed_by_hand():
        if changes := token_changes():
            print("Run `pull` first, these tokens were changed in FigCraft:", *changes, sep="\n  ")
            return 1
        close()  # FigCraft does not save over a file it has open
        BACKUP.parent.mkdir(exist_ok=True)
        shutil.copyfile(TARGET, BACKUP)
        print(f"The file was changed in FigCraft. A copy of it is in {BACKUP.relative_to(DESIGN)}")
    RENDER.mkdir(exist_ok=True)
    ex("file.new", name="ShadowMaster3000")
    ex("page.rename", id=ex("page.list")[0]["id"], name=SCREENS)
    ex("page.add", name=FOUNDATIONS)
    pages = {p["name"]: p["id"] for p in ex("page.list")}
    push_tokens()

    def draw(e, mode, png):
        made = ex("command.batch", label=png, commands=e.commands, onError="abort")
        ids = {c["as"]: r["id"] for c, r in zip(e.commands, made) if "as" in c}
        ex("variable.setMode", ids=[ids["n0"]], collection=COLLECTION, mode=mode)
        ex("file.export", ids=[ids["n0"]], format="png", scale=2, path=str(RENDER / f"{png}_{mode.lower()}.png"))
        return ids

    ex("page.select", id=pages[SCREENS])
    roots, wires = {}, []
    for column, (key, spec) in enumerate(specs().items()):
        for row, mode in enumerate(MODES):
            e = screen(key, spec, mode, column * (WIDTH + 80), row * (HEIGHT + 80))
            ids = draw(e, mode, key)
            roots[key, mode] = ids["n0"]
            wires += [(ids[ref], goal, mode) for ref, goal in links(e)]
            if "after" in spec:
                wires.append((ids["n0"], spec["after"], mode, 3000))
        print(f"built {key}", flush=True)
    first = next(iter(specs()))
    for mode in MODES:
        ex("proto.flow.add", start=roots[first, mode], name=f"Walk in the shade · {mode}")
    for source, goal, mode, *delay in wires:
        trigger = {"type": "afterDelay", "ms": delay[0]} if delay else {"type": "onClick"}
        ex("proto.interaction.add", id=source, trigger=trigger, action={"type": "navigate", "dest": roots[goal, mode]},
           transition={"type": "dissolve"}, durationMs=TOK["motion"]["medium2"])

    ex("page.select", id=pages[FOUNDATIONS])
    for row, mode in enumerate(MODES):
        e = Emit()
        emit(e, foundations(mode), None, "h")
        ids = draw(e, mode, "foundations")
        ex("node.set", ids=[ids["n0"]], props={"x": 0, "y": row * 1300})
    ex("page.select", id=pages[SCREENS])
    ex("file.saveAs", path=str(TARGET))
    STAMP.write_text(json.dumps({"file": digest(TARGET), "sources": sources(), "tokens": flat_tokens()}, indent=1) + "\n")
    print(f"saved {TARGET.name}")
    return 0


def changed_by_hand():
    return digest(TARGET) != json.loads(STAMP.read_text())["file"]


def audit():
    built, now = json.loads(STAMP.read_text())["sources"], sources()
    stale = sorted(k for k in built.keys() | now.keys() if built.get(k) != now.get(k))
    if stale:
        print(f"changed since the last build: {', '.join(stale)}. Run `build.py all`")
    if changed_by_hand():
        print("the file was changed in FigCraft. Run `build.py pull`, then `build.py all`")
        stale.append(TARGET.name)
    if not stale:
        print("the FigCraft file is up to date")
    return bool(stale)


# ---------------------------------------------------------------- FigCraft -> tokens.json
def flat_tokens():
    """Every token FigCraft holds, by its path in tokens.json."""
    out = {f"{group}/{name}/{mode}": value for group in ("palette", "extended")
           for name, pair in TOK[group].items() for mode, value in pair.items()}
    out |= {f"{scale}/{name}": value for scale in SCALES for name, value in TOK[scale].items()}
    return out | {f"type/{name}/{key}": value for name, t in TOK["type"].items() for key, value in t.items()}


def saved_tokens():
    """The same, as they are in the FigCraft file now."""
    ex("file.open", path=str(TARGET))
    data = json.loads(ex("variable.export")["text"])
    collections, out = data["meta"]["variableCollections"], {}
    for v in data["meta"]["variables"].values():
        collection = collections[v["variableCollectionId"]]
        for mode in collection["modes"]:
            value = v["valuesByMode"].get(mode["modeId"])
            if collection["name"] == COLLECTION and "r" in value:
                group = "palette" if v["name"] in TOK["palette"] else "extended"
                rgb = "".join(f"{round(value[c] * 255):02X}" for c in "rgb")
                out[f"{group}/{v['name']}/{mode['name'].lower()}"] = f"#{rgb}"
            elif collection["name"] in SCALES:
                out[f"{collection['name']}/{v['name']}"] = value
    for style in data["textStyles"]:
        name, t = style["name"].removeprefix("Type/"), style["style"]
        weight = {face: number for number, face in WEIGHT.items()}.get(t["font_style"])
        line, letter = t["line_height"], t["letter_spacing"]
        if line["unit"] == "auto":  # no number to take over, the next build brings the old one back
            height = TOK["type"][name]["height"]
        else:
            height = line["value"] / (100 if line["unit"] == "percent" else t["font_size"])
        spacing = letter["value"] if letter["unit"] == "pixels" else letter["value"] / 100 * t["font_size"]
        out |= {f"type/{name}/{key}": value for key, value in (
            ("size", t["font_size"]), ("weight", weight), ("height", round(height, 4)),
            ("letterSpacing", round(spacing, 4)))}
    return out


def token_changes():
    """Token path -> value, for what was changed in FigCraft and is not in tokens.json yet."""
    built, now = json.loads(STAMP.read_text())["tokens"], flat_tokens()

    def same(a, b):
        return a == b if isinstance(a, str) or isinstance(b, str) or None in (a, b) else abs(a - b) < 1e-3
    saved = {k: v for k, v in saved_tokens().items() if not same(v, built.get(k)) and not same(v, now.get(k))}
    for path, value in saved.items():
        if path not in now:
            raise ValueError(f"{path} is new in FigCraft. Add it to tokens.json by hand")
        if value is None:
            raise ValueError(f"{path}: only Roboto Regular and Medium can be used")
    return saved


def pull():
    changes = token_changes()
    source = TOKENS.read_text()
    for path, value in changes.items():
        *parents, key = path.split("/")
        # Changes the one value in place, so that the file keeps its layout.
        at = source.index(f'"{parents[0]}": {{')
        for parent in parents[1:]:
            at = source.index(f'"{parent}": {{', at)
        number = value if isinstance(value, str) else int(value) if value == int(value) else value
        pattern = re.compile(rf'("{re.escape(key)}": )("[^"]*"|-?[\d.]+)')
        source = source[:at] + pattern.sub(lambda m: m[1] + json.dumps(number), source[at:], count=1)
        print(f"{path} = {number}")
    if changes:
        TOKENS.write_text(source)
        print("Now run: dart run tool/design_tokens_gen.dart, then build.py all")
    else:
        print("no token was changed in FigCraft")
    return 0


if __name__ == "__main__":
    actions = {"check": check, "all": build_all, "audit": audit, "pull": pull}
    if len(sys.argv) != 2 or sys.argv[1] not in actions:
        sys.exit(__doc__)
    sys.exit(1 if actions[sys.argv[1]]() else 0)
