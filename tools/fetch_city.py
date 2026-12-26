"""Download open data for one area and write the builder's input files.

    python tools/fetch_city.py --name "Lisboa: Baixa e Alfama" \
        --bbox=-9.145,38.705,-9.122,38.719 --out data/lisbon

Writes walkways.geojson, buildings.geojson, trees.geojson and city.json for the
builder, and places.json with the names that the app can search for.
The builder knows nothing about Overture: any source that can produce these
files will do. Streets, buildings and single trees come from Overture Maps
(OpenStreetMap data, ODbL), other tree cover from the Meta / WRI canopy height
map (CC BY 4.0).
"""

import argparse
import json
import math
import os
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

RELEASE = "2026-12-16.0"
CANOPY = (
    "https://dataforgood-fb-data.s3.amazonaws.com/forests/v1/"
    "alsgedi_global_v6_float/chm/{quadkey}.tif"
)
ATTRIBUTION = (
    "© OpenStreetMap contributors, Overture Maps Foundation (ODbL). "
    "Canopy height: Meta and World Resources Institute (CC BY 4.0)."
)
MARGIN_M = 300  # buildings just outside the area still cast shadows into it
TREE_ROW_SPACING_M = 8
CANOPY_CELL_M = 4
MIN_CANOPY_M = 3

ROADS = {
    "residential": "minor_road",
    "living_street": "minor_road",
    "service": "minor_road",
    "unclassified": "medium_road",
    "tertiary": "medium_road",
    "secondary": "major_road",
    "primary": "major_road",
    "pedestrian": "pedestrian",
    "footway": "footway",
    "path": "footway",
    "track": "footway",
    "steps": "steps",
}


def walk_kind(segment):
    """Our street kind, or None where people should not be sent.

    Motorways, trunk roads, cycleways and unknown classes are left out before
    any shade is calculated, so shade can never outweigh the danger.
    """
    if segment["subtype"] != "road" or segment["subclass"] == "cycle_crossing":
        return None
    if segment["subclass"] == "crosswalk":
        return "crosswalk"
    return ROADS.get(segment["class"])


def overlaps_most(between, start, end):
    if not between:
        return True
    shared = min(end, between[1]) - max(start, between[0])
    return shared > (end - start) / 2


def foot_allowed(rules, start, end):
    """Overture access rules for a walker; the last matching rule wins."""
    allowed = True
    for rule in rules or []:
        when = rule.get("when") or {}
        modes = when.get("mode")
        if modes and "foot" not in modes:
            continue
        if any(when.get(k) for k in ("heading", "during", "using", "recognized", "vehicle")):
            continue
        if overlaps_most(rule.get("between"), start, end):
            allowed = rule["access_type"] != "denied"
    return allowed


def has_flag(flags, names, start, end):
    return any(
        names & set(f["values"] or []) and overlaps_most(f.get("between"), start, end)
        for f in flags or []
    )


def is_covered(flags, start, end):
    return has_flag(flags, {"is_tunnel", "is_covered"}, start, end)


def is_station_or_indoors(segment, start, end):
    """Metro corridors and halls: shady, but closed at night or behind gates."""
    flags = segment["road_flags"]
    below = any(
        r["value"] < 0 and overlaps_most(r.get("between"), start, end)
        for r in segment["level_rules"] or []
    )
    return has_flag(flags, {"is_indoor", "is_under_construction"}, start, end) or (
        below and has_flag(flags, {"is_tunnel"}, start, end)
    )


def number(value):
    """First number in an OSM tag value such as "12 m", or None."""
    try:
        result = float(str(value).replace("m", "").strip())
    except ValueError:
        return None
    return result if 0 < result < 500 else None


def grow(bbox, metres):
    lat = metres / 111_195
    lon = lat / math.cos(math.radians((bbox[1] + bbox[3]) / 2))
    return (bbox[0] - lon, bbox[1] - lat, bbox[2] + lon, bbox[3] + lat)


def quadkey(lon, lat, zoom=9):
    n = 2**zoom
    x = int((lon + 180) / 360 * n)
    y = int((1 - math.asinh(math.tan(math.radians(lat))) / math.pi) / 2 * n)
    return "".join(
        str((x >> i & 1) + 2 * (y >> i & 1)) for i in range(zoom - 1, -1, -1)
    )


def overture(theme, kind, bbox, columns):
    import pyarrow.compute as pc
    import pyarrow.dataset as ds
    from pyarrow import fs

    options = {"anonymous": True, "region": "us-west-2"}
    if proxy := os.environ.get("HTTPS_PROXY"):
        options["proxy_options"] = proxy
    data = ds.dataset(
        f"overturemaps-us-west-2/release/{RELEASE}/theme={theme}/type={kind}/",
        filesystem=fs.S3FileSystem(**options),
        format="parquet",
    )
    box = lambda side: pc.field("bbox", side)
    inside = (
        (box("xmin") < bbox[2])
        & (box("xmax") > bbox[0])
        & (box("ymin") < bbox[3])
        & (box("ymax") > bbox[1])
    )
    rows = data.to_table(columns=["id", "geometry", *columns], filter=inside).to_pylist()
    print(f"{theme}/{kind}: {len(rows)}")
    return sorted(rows, key=lambda r: r["id"])


def feature(geometry, **properties):
    from shapely.geometry import mapping

    return {
        "type": "Feature",
        "geometry": mapping(geometry),
        "properties": {k: v for k, v in properties.items() if v is not None},
    }


def walkways(bbox):
    from shapely import wkb
    from shapely.affinity import scale
    from shapely.geometry import box
    from shapely.ops import substring

    area = box(*bbox)
    squash = math.cos(math.radians((bbox[1] + bbox[3]) / 2))
    columns = [
        "subtype", "class", "subclass", "names", "connectors",
        "road_flags", "level_rules", "access_restrictions",
    ]  # fmt: skip
    for s in overture("transportation", "segment", bbox, columns):
        kind = walk_kind(s)
        if not kind:
            continue
        # Fractions along the line are real lengths, so even out the axes.
        line = scale(wkb.loads(s["geometry"]), squash, 1, origin=(0, 0))
        stops = sorted((c["at"], c["connector_id"]) for c in s["connectors"])
        for (start, a), (end, b) in zip(stops, stops[1:]):
            if end <= start or not foot_allowed(s["access_restrictions"], start, end):
                continue
            if is_station_or_indoors(s, start, end):
                continue
            part = scale(
                substring(line, start, end, normalized=True), 1 / squash, 1, origin=(0, 0)
            )
            if part.geom_type != "LineString" or not area.intersects(part):
                continue
            yield feature(
                part,
                **{"from": a, "to": b},
                kind=kind,
                name=(s["names"] or {}).get("primary"),
                covered=is_covered(s["road_flags"], start, end) or None,
            )


def buildings(bbox):
    from shapely import wkb

    columns = ["height", "num_floors", "is_underground"]
    parts = overture("buildings", "building_part", bbox, [*columns, "building_id"])
    # Detailed parts replace the outline they belong to.
    detailed = {p["building_id"] for p in parts if p["height"] or p["num_floors"]}
    whole = [
        b
        for b in overture("buildings", "building", bbox, columns)
        if b["id"] not in detailed
    ]
    for b in whole + [p for p in parts if p["building_id"] in detailed]:
        if not b["is_underground"]:
            yield feature(
                wkb.loads(b["geometry"]),
                id=b["id"],
                height=b["height"],
                floors=b["num_floors"],
            )


def trees(bbox, houses, cells):
    from shapely import STRtree, wkb
    from shapely.affinity import scale
    from shapely.geometry import Point, shape

    lat_m = 111_195
    squash = math.cos(math.radians((bbox[1] + bbox[3]) / 2))
    mapped = []
    for t in overture("base", "land", bbox, ["class", "source_tags"]):
        if t["class"] not in ("tree", "tree_row"):
            continue
        tags = dict(t["source_tags"] or [])
        size = {
            "height": number(tags.get("height")),
            "crown_radius": (number(tags.get("diameter_crown")) or 0) / 2 or None,
        }
        geometry = wkb.loads(t["geometry"])
        if geometry.geom_type == "Point":
            mapped.append((geometry, size))
        elif geometry.geom_type == "LineString":
            row = scale(geometry, squash * lat_m, lat_m, origin=(0, 0))
            count = max(1, round(row.length / TREE_ROW_SPACING_M))
            for i in range(count + 1):
                p = row.interpolate(i / count, normalized=True)
                mapped.append((Point(p.x / squash / lat_m, p.y / lat_m), size))

    near = STRtree([Point(x * squash, y) for x, y, _ in cells])
    for p, size in mapped:
        if size["height"] is None and cells:
            hits = near.query(Point(p.x * squash, p.y), "dwithin", 4 / lat_m)
            size = size | {"height": max((cells[i][2] for i in hits), default=None)}
        yield feature(p, source="osm", **size)

    # Tree cover nobody mapped. Cells on roofs are errors of the canopy map.
    known = STRtree([Point(p.x * squash, p.y) for p, _ in mapped])
    roofs = STRtree([shape(h["geometry"]) for h in houses])
    for x, y, height in cells:
        if known.query(Point(x * squash, y), "dwithin", 5 / lat_m).size:
            continue
        if roofs.query(Point(x, y), "within").size:
            continue
        yield feature(
            Point(x, y), source="canopy", height=height, crown_radius=CANOPY_CELL_M / 2 + 0.3
        )


def canopy(bbox):
    """(lon, lat, height) of every cell with tree cover."""
    # One tile is 0.7° wide, so the corners name every tile a city touches.
    keys = sorted({quadkey(x, y) for x in bbox[::2] for y in bbox[1::2]})
    cells = [cell for key in keys for cell in canopy_tile(key, bbox)]
    print(f"canopy cells: {len(cells)}")
    return cells


def canopy_tile(key, bbox):
    import rasterio
    from rasterio.warp import transform, transform_bounds
    from rasterio.windows import Window, from_bounds

    with rasterio.open(CANOPY.format(quadkey=key)) as tif:
        wanted = from_bounds(*transform_bounds("EPSG:4326", tif.crs, *bbox), tif.transform)
        whole = Window(0, 0, tif.width, tif.height)
        window = wanted.round_offsets().round_lengths().intersection(whole)
        grid = tif.read(1, window=window)
        # Web Mercator pixels shrink on the ground away from the equator.
        ground = tif.res[0] * math.cos(math.radians(bbox[1]))
        n = max(1, round(CANOPY_CELL_M / ground))
        rows, cols = (s // n for s in grid.shape)
        blocks = grid[: rows * n, : cols * n].reshape(rows, n, cols, n)
        tall = blocks.max(axis=(1, 3))
        # At least a third of the cell must be covered.
        filled = (blocks >= MIN_CANOPY_M).mean(axis=(1, 3)) >= 1 / 3
        r, c = filled.nonzero()
        if not len(r):
            return []
        at = tif.window_transform(window)
        xs, ys = zip(*(at * ((j + 0.5) * n, (i + 0.5) * n) for i, j in zip(r, c)))
        lons, lats = transform(tif.crs, "EPSG:4326", xs, ys)
        heights = [round(float(h), 1) for h in tall[r, c]]
    return list(zip(lons, lats, heights))


# Kinds of places the app has an icon for, by Overture class, then subtype.
PLACES = {
    "plaza": "square",
    "park": "park",
    "garden": "park",
    "viewpoint": "viewpoint",
    "fountain": "sight",
    "defensive": "sight",
    "monument": "sight",
    "museum": "sight",
    "castle": "sight",
    "hotel": "hotel",
    "hospital": "health",
    "subway_station": "station",
    "railway_station": "station",
    "railway_halt": "station",
    "train_station": "station",
    "ferry_terminal": "station",
    "religious": "church",
    "entertainment": "sight",
    "education": "school",
    "medical": "health",
}
NAMED_POINTS = {"viewpoint", "fountain", "defensive", "subway_station", "railway_station", "railway_halt", "ferry_terminal", "toilets"}  # fmt: skip
NOT_A_GOAL = {"construction", "military", "residential", "developed", "outbuilding"}
STREET_POINT_M = 40


def place_kind(row, theme):
    """The kind of a named thing, or None if nobody would walk to it."""
    kind, group = row["class"], row["subtype"]
    if theme == "infrastructure" and kind not in NAMED_POINTS:
        return None
    if theme == "land_use" and group in NOT_A_GOAL:
        return None
    return PLACES.get(kind) or PLACES.get(group) or "place"


def merge_places(found, streets):
    """One entry for each name in a neighbourhood: `[kind, name, lat, lon, ...]`.

    The first point is where the search leads to. A street has more of them, to
    tell which street a spot on the map belongs to.
    """
    merged = []
    for kind, name, lat, lon in sorted(found):
        near = 150 / 111_195
        same = (
            m
            for m in merged
            if m[1] == name
            and math.hypot(m[2] - lat, (m[3] - lon) * math.cos(math.radians(lat))) < near
        )
        old = next(same, None)
        if old is None:
            merged.append([kind, name, lat, lon])
        elif old[0] == "place":
            old[0] = kind
    squares = {m[1] for m in merged}
    for name, points in sorted(streets.items()):
        if name in squares:
            continue
        middle = [sum(p[i] for p in points) / len(points) for i in (0, 1)]
        points = sorted(set(points), key=lambda p: math.dist(p, middle))
        merged.append(["street", name, *(v for p in points for v in p)])
    return merged


def places(bbox, ways):
    from shapely import wkb
    from shapely.geometry import box, shape

    area = box(*bbox)
    found = []
    for theme, kind in (
        ("buildings", "building"),
        ("base", "land_use"),
        ("base", "infrastructure"),
    ):
        for row in overture(theme, kind, bbox, ["names", "subtype", "class"]):
            name = (row["names"] or {}).get("primary")
            sort = place_kind(row, kind) if name else None
            if not sort:
                continue
            point = wkb.loads(row["geometry"]).representative_point()
            if area.contains(point):
                found.append((sort, name, round(point.y, 5), round(point.x, 5)))
    streets = {}
    for way in ways:
        if name := way["properties"].get("name"):
            line = shape(way["geometry"])
            count = max(1, round(line.length * 100_000 / STREET_POINT_M))
            for i in range(count):
                p = line.interpolate((i + 0.5) / count, normalized=True)
                if area.contains(p):
                    streets.setdefault(name, []).append((round(p.y, 5), round(p.x, 5)))
    return merge_places(found, streets)


def main():
    args = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    args.add_argument("--name", required=True)
    args.add_argument("--bbox", required=True, help="west,south,east,north")
    args.add_argument("--out", required=True, type=Path)
    args = args.parse_args()
    bbox = tuple(float(v) for v in args.bbox.split(","))
    wide = grow(bbox, MARGIN_M)

    args.out.mkdir(parents=True, exist_ok=True)

    def save(name, features):
        text = json.dumps(
            {"type": "FeatureCollection", "features": features}, ensure_ascii=False
        )
        (args.out / f"{name}.geojson").write_text(text)
        print(f"{name}.geojson: {len(features)}")

    with ThreadPoolExecutor() as pool:
        streets = pool.submit(lambda: list(walkways(bbox)))
        houses = pool.submit(lambda: list(buildings(wide)))
        cells = pool.submit(canopy, wide)
        found = pool.submit(lambda: list(trees(wide, houses.result(), cells.result())))
        names = pool.submit(lambda: places(bbox, streets.result()))
        save("walkways", streets.result())
        save("buildings", houses.result())
        save("trees", found.result())
        rows = ",\n".join(json.dumps(p, ensure_ascii=False) for p in names.result())
        (args.out / "places.json").write_text(f"[\n{rows}\n]\n")
        print(f"places.json: {len(names.result())}")
    city = {"name": args.name, "bbox": bbox, "attribution": ATTRIBUTION}
    (args.out / "city.json").write_text(json.dumps(city, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
