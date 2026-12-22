#!/usr/bin/env python3
"""Compare the bundled freeway directions with Caltrans's own (#280 PR 0).

    python3 scripts/check-freeway-directions.py

`scripts/freeway_directions.py` derives direction from geometry alone (its
few `STATED` chains aside). This reads the bundled street files and their
sidecars and holds them against an independent source: the State Highway
Network's tenth-of-a-mile postmiles, one point per carriageway with its signed
direction (NB, SB, EB, WB), downloaded once into build/region-streets-cache/.

A postmile is compared with the nearest block of its route, when that is
within 15 m and at least 6 m nearer than any block of the other direction;
the rest are counted as not comparable. Prints agreement per route, and the
blocks most of whose postmiles disagree. Not a test: it needs the network
once, and Caltrans's points are off the carriageway in places.
"""

import collections
import json
import math
import os
import struct
import sys
import urllib.parse
import urllib.request

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import freeway_directions as fd  # noqa: E402  (beside this file)

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
RESOURCES = os.path.join(ROOT, "BodegasNYC", "Resources")
CACHE = os.path.join(ROOT, "build", "region-streets-cache", "caltrans-postmiles.json")
QUERY = ("https://caltrans-gis.dot.ca.gov/arcgis/rest/services/CHhighway/"
         "SHN_Postmiles_Tenth/FeatureServer/0/query?")
REGIONS = {"la-county": ("LA",), "bay-area": ("SF", "SM", "SCL", "ALA", "CC")}
SIGNED = {"NB": fd.NORTH, "EB": fd.EAST, "SB": fd.SOUTH, "WB": fd.WEST}
NEAR, APART, CELL = 15.0, 6.0, 100.0


def postmiles():
    if not os.path.exists(CACHE):
        found = []
        while True:
            page = json.load(urllib.request.urlopen(QUERY + urllib.parse.urlencode({
                "where": "County IN ('LA','SF','SM','SCL','ALA','CC')", "outFields": "Route,County,Direction",
                "outSR": 4269, "f": "json", "orderByFields": "OBJECTID",
                "resultOffset": len(found), "resultRecordCount": 2000,
            }), timeout=120))
            if "error" in page:
                sys.exit(f"error: {page['error']}")
            if not page["features"]:
                break
            found += [{**f["attributes"], **f["geometry"]} for f in page["features"]]
        os.makedirs(os.path.dirname(CACHE), exist_ok=True)
        with open(CACHE, "w", encoding="utf-8") as handle:
            json.dump(found, handle)
    with open(CACHE, encoding="utf-8") as handle:
        return json.load(handle)


def read_streets(data):
    """(stamp, freeway block vertices by id, [(route id, name, block ids)])."""
    stamp, count = struct.unpack_from("<I", data, 6)[0], struct.unpack_from("<I", data, 12)[0]
    offset = 17 + data[16] * 5
    blocks = {}
    for _ in range(count):
        block, _, road, vertices = struct.unpack_from("<IBBH", data, offset)
        offset += 8
        if road == 1:
            flat = struct.unpack_from(f"<{2 * vertices}f", data, offset)
            blocks[block] = list(zip(flat[::2], flat[1::2]))
        offset += vertices * 8
    routes = []
    route_count = struct.unpack_from("<H", data, offset)[0]
    offset += 2
    for _ in range(route_count):
        route, length = struct.unpack_from("<HB", data, offset)
        name = data[offset + 3:offset + 3 + length].decode()
        offset += 3 + length
        members = struct.unpack_from("<I", data, offset)[0]
        routes.append((route, name, struct.unpack_from(f"<{members}I", data, offset + 4)))
        offset += 4 + members * 4
    return stamp, blocks, routes


def compare(points, members, blocks, compass):
    """(agree, disagree, not comparable) and per block [agree, disagree]."""
    scale_x = math.cos(math.radians(blocks[members[0]][0][1])) * 111_320.0
    cells = collections.defaultdict(list)
    for block in members:
        line = [(lon * scale_x, lat * 110_540.0) for lon, lat in blocks[block]]
        for p, q in zip(line, line[1:]):
            for x in range(int(min(p[0], q[0]) // CELL), int(max(p[0], q[0]) // CELL) + 1):
                for y in range(int(min(p[1], q[1]) // CELL), int(max(p[1], q[1]) // CELL) + 1):
                    cells[x, y].append((block, p, q))
    per_block = collections.defaultdict(lambda: [0, 0])
    skipped = 0
    for point in points:
        x, y = point["x"] * scale_x, point["y"] * 110_540.0
        nearest = {}
        for cell_x in (-1, 0, 1):
            for cell_y in (-1, 0, 1):
                for block, p, q in cells.get((int(x // CELL) + cell_x, int(y // CELL) + cell_y), ()):
                    dx, dy = q[0] - p[0], q[1] - p[1]
                    t = ((x - p[0]) * dx + (y - p[1]) * dy) / ((dx * dx + dy * dy) or 1)
                    t = max(0, min(1, t))
                    distance = math.dist((x, y), (p[0] + dx * t, p[1] + dy * t))
                    nearest[block] = min(distance, nearest.get(block, math.inf))
        ranked = sorted((distance, block) for block, distance in nearest.items())
        if not ranked or ranked[0][0] > NEAR or ranked[0][1] not in compass:
            skipped += 1
            continue
        distance, block = ranked[0]
        others = [d for d, b in ranked if compass.get(b, compass[block]) != compass[block]]
        if others and others[0] - distance < APART:
            skipped += 1
            continue
        per_block[block][compass[block] != SIGNED[point["Direction"]]] += 1
    return sum(a for a, _ in per_block.values()), sum(d for _, d in per_block.values()), skipped, per_block


def read_sidecar(data):
    """(stamp, {route id: {block id: compass code}})."""
    stamp, _, count = struct.unpack_from("<IHH", data, 6)
    offset = 14
    routes = {}
    for _ in range(count):
        route, directions = struct.unpack_from("<HB", data, offset)
        offset += 3
        routes[route] = {}
        for _ in range(directions):
            code, blocks = struct.unpack_from("<BI", data, offset)
            routes[route].update(dict.fromkeys(struct.unpack_from(f"<{blocks}I", data, offset + 5), code))
            offset += 5 + blocks * 4
        offset += 4 + struct.unpack_from("<I", data, offset)[0] * 4  # its side roadways
    return stamp, routes


def main():
    points = postmiles()
    for region, counties in REGIONS.items():
        with open(os.path.join(RESOURCES, f"{region}-streets.bin"), "rb") as handle:
            stamp, blocks, routes = read_streets(handle.read())
        with open(os.path.join(RESOURCES, f"{region}-directions.bin"), "rb") as handle:
            made_with, directions = read_sidecar(handle.read())
        if stamp != made_with:
            sys.exit(f"error: {region}'s sidecar was made with stamp {made_with}, its street file has {stamp}")
        print(f"{region} (agree, disagree, not comparable):")
        totals = [0, 0]
        for route, name, members in routes:
            if not directions[route]:
                continue
            here = [p for p in points if p["Route"] == route and p["County"] in counties]
            agree, disagree, skipped, per_block = compare(here, members, blocks, directions[route])
            totals[0] += agree
            totals[1] += disagree
            wrong = sorted(block for block, (a, d) in per_block.items() if d > a)
            print(f"  {name}: {agree}, {disagree}, {skipped}" + (f"; mostly disagreeing blocks {wrong}" if wrong else ""))
        print(f"  all: {totals[0]} agree, {totals[1]} disagree ({100 * totals[1] / sum(totals):.2f}%)")


if __name__ == "__main__":
    main()
