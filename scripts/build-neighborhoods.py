#!/usr/bin/env python3
"""Build BodegasNYC/Resources/nyc-neighborhoods.bin (#297 PR 0).

Puts every block of `nyc-streets.bin` in one of New York City's residential
2020 Neighborhood Tabulation Areas, dataset `9nt8-h7nd`, for `Neighborhoods`
(BodegasNYC/Streets/Neighborhoods.swift). Run it after every run of
scripts/build-street-segments.py: the app refuses a sidecar made with a
street file of another stamp.

Usage (from the repo root; Python 3 standard library only):

    python3 scripts/build-neighborhoods.py [output_path]
        [--geojson PATH]         read this download instead of fetching
        [--allow-count-change]   accept a count other than 197

What is fetched:

    GET https://data.cityofnewyork.us/resource/9nt8-h7nd.geojson?$limit=1000

Rules (spec #297, PR 0):
- Only areas with `ntatype` 0 (residential) are kept: no park, airport,
  cemetery or other special area.
- A block is in the area that holds its midpoint by length in metres, as in
  scripts/build-region-streets.py (outer rings less holes, every part). The
  street file's borough code is not consulted. On an edge counts as inside,
  and a midpoint in two areas goes to the lowest city code, so the order of
  the download never matters.
- A hyphen that joins two place names becomes " · "; one inside a place name
  (KEPT_HYPHENS) stays, and so does everything else.
- Outlines are for drawing only: outer rings simplified to 10 m, holes and
  rings under 3 points dropped.

File layout, little-endian:
    header:       b"MBNH", UInt16 version 1, UInt32 street dataset stamp,
                  UInt16 region id, UInt32 segment count,
                  UInt16 neighborhood count
    neighborhood: (ascending city code; the first is index 1)
                  6 ASCII bytes of `nta2020`, UInt8 borough code,
                  UInt16 name length, UTF-8 name, UInt32 block count,
                  UInt16 ring count, then per ring: UInt16 point count,
                  point count x (Float32 lon, Float32 lat); the first point
                  is not repeated at the end
    then one UInt8 per street segment, in the street file's order: the
    neighborhood's index, 0 for none
"""

import argparse
import importlib.util
import json
import math
import os
import struct
import sys
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
RESOURCES = os.path.join(HERE, "..", "BodegasNYC", "Resources")
STREETS = os.path.join(RESOURCES, "nyc-streets.bin")
DEFAULT_OUTPUT = os.path.join(RESOURCES, "nyc-neighborhoods.bin")
AREAS_URL = "https://data.cityofnewyork.us/resource/9nt8-h7nd.geojson?$limit=1000"

FORMAT_VERSION = 1
REGION_ID = 1
RESIDENTIAL = "0"
EXPECTED_COUNT = 197
MAX_COUNT = 255  # the index is one byte, and 0 is "none"
TOLERANCE_METERS = 10.0
BOROUGH_NAMES = {1: "Manhattan", 2: "Bronx", 3: "Brooklyn", 4: "Queens", 5: "Staten Island"}

# Place names with a hyphen of their own, from reading all 197 names
# (2026-12-26); Ditmars-Steinway is the owner's call. Every other hyphen in
# them joins two places.
KEPT_HYPHENS = ("Bedford-Stuyvesant", "Co-op City", "Ditmars-Steinway")


def load_region_script():
    """scripts/build-region-streets.py, for its midpoint and polygon rules
    (its file name cannot be imported by name)."""
    sys.path.insert(0, HERE)
    spec = importlib.util.spec_from_file_location(
        "build_region_streets", os.path.join(HERE, "build-region-streets.py"))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


REGION_STREETS = load_region_script()


class Neighborhood:
    def __init__(self, code, borough, published_name, polygons):
        self.code = code
        self.borough = borough
        self.published_name = published_name
        self.name = tidy_name(published_name)
        # Even-odd over every ring of every part: outer rings less holes.
        self.boundary = REGION_STREETS.Boundary([ring for polygon in polygons for ring in polygon])
        simplified = (simplify_ring(polygon[0]) for polygon in polygons)
        self.outline = [ring for ring in simplified if len(ring) >= 3]
        self.block_count = 0


# MARK: - Names


def tidy_name(name):
    """`name` with " · " for each hyphen that joins two place names."""
    for kept in KEPT_HYPHENS:
        name = name.replace(kept, kept.replace("-", "\0"))
    return name.replace("-", " \u00b7 ").replace("\0", "-")


# MARK: - Outlines


def simplify_ring(ring, tolerance=TOLERANCE_METERS):
    """Douglas-Peucker on a closed ring; returns it without the repeated
    first point. The ring is cut at its first point and the one farthest from
    it, which both stay."""
    points = ring[:-1] if ring[0] == ring[-1] else list(ring)
    if len(points) < 3:
        return points
    scale_x = math.cos(math.radians(points[0][1])) * 111_320.0
    flat = [(lon * scale_x, lat * 110_540.0) for lon, lat in points]
    far = max(range(len(flat)), key=lambda index: math.dist(flat[0], flat[index]))
    closed = flat + flat[:1]
    kept = kept_indexes(closed, 0, far, tolerance) | kept_indexes(closed, far, len(flat), tolerance)
    return [points[index] for index in sorted(kept) if index < len(points)]


def kept_indexes(points, first, last, tolerance):
    kept = {first, last}
    spans = [(first, last)]
    while spans:
        start, end = spans.pop()
        if end - start < 2:
            continue
        farthest = max(range(start + 1, end),
                       key=lambda index: distance_to_chord(points[index], points[start], points[end]))
        if distance_to_chord(points[farthest], points[start], points[end]) > tolerance:
            kept.add(farthest)
            spans += [(start, farthest), (farthest, end)]
    return kept


def distance_to_chord(point, start, end):
    dx, dy = end[0] - start[0], end[1] - start[1]
    length_squared = dx * dx + dy * dy
    t = 0.0
    if length_squared > 0:
        t = max(0.0, min(1.0, ((point[0] - start[0]) * dx + (point[1] - start[1]) * dy) / length_squared))
    return math.hypot(point[0] - start[0] - t * dx, point[1] - start[1] - t * dy)


# MARK: - Input


def fetch_features():
    request = urllib.request.Request(AREAS_URL, headers={"Accept": "application/json"})
    with urllib.request.urlopen(request, timeout=120) as response:
        return json.load(response)["features"]


def neighborhoods_from(features, allow_count_change=False):
    """The residential areas, by ascending city code."""
    kept = []
    for feature in features:
        properties, geometry = feature["properties"], feature["geometry"]
        if properties["ntatype"] != RESIDENTIAL:
            continue
        polygons = {"Polygon": lambda c: [c], "MultiPolygon": lambda c: c}[geometry["type"]](geometry["coordinates"])
        rings = [[[tuple(point[:2]) for point in ring] for ring in polygon] for polygon in polygons]
        kept.append(Neighborhood(
            properties["nta2020"], int(properties["borocode"]), properties["ntaname"], rings))
    if len(kept) != EXPECTED_COUNT and not allow_count_change:
        sys.exit(f"{len(kept)} residential areas, not {EXPECTED_COUNT}: the city's data changed. "
                 "Read what changed, then pass --allow-count-change.")
    if len(kept) > MAX_COUNT:
        sys.exit(f"{len(kept)} areas do not fit a one-byte index")
    kept.sort(key=lambda area: area.code)
    for area, following in zip(kept, kept[1:] + [None]):
        if len(area.code.encode("ascii")) != 6 or (following and following.code == area.code):
            sys.exit(f"bad or repeated city code {area.code!r}")
        if not area.outline:
            sys.exit(f"{area.code} {area.published_name}: no ring is left to draw")
    return kept


def read_streets(data):
    """(stamp, one vertex list per segment) of a format 1 street file."""
    magic, version, stamp, count = struct.unpack_from("<4sHII", data)
    if magic != b"NYCS" or version != 1:
        sys.exit(f"not a format 1 street file: {magic!r} version {version}")
    offset = struct.calcsize("<4sHII5I")
    segments = []
    for _ in range(count):
        _, _, vertex_count = struct.unpack_from("<IBH", data, offset)
        offset += 7
        segments.append(list(struct.iter_unpack("<ff", data[offset:offset + vertex_count * 8])))
        offset += vertex_count * 8
    if offset != len(data):
        sys.exit(f"the street file has {len(data) - offset} bytes left over")
    return stamp, segments


# MARK: - Build


def assign(segments, neighborhoods):
    """Each segment's index, 1 for the first neighborhood and 0 for none.
    `neighborhoods` is by ascending code, so the first hit is the lowest."""
    indexes = bytearray()
    for vertices in segments:
        middle = REGION_STREETS.midpoint_by_length(vertices)
        indexes.append(next(
            (index for index, area in enumerate(neighborhoods, 1) if area.boundary.contains(middle)), 0))
    return bytes(indexes)


def encode(stamp, neighborhoods, indexes):
    body = bytearray(struct.pack("<4sHIHIH", b"MBNH", FORMAT_VERSION, stamp, REGION_ID,
                                 len(indexes), len(neighborhoods)))
    for area in neighborhoods:
        name = area.name.encode("utf-8")
        body += struct.pack("<6sBH", area.code.encode("ascii"), area.borough, len(name)) + name
        body += struct.pack("<IH", area.block_count, len(area.outline))
        for ring in area.outline:
            body += struct.pack("<H", len(ring))
            for lon, lat in ring:
                body += struct.pack("<ff", lon, lat)
    return bytes(body) + indexes


def build(streets, features, allow_count_change=False):
    """(the sidecar's bytes, its neighborhoods, each segment's index)."""
    neighborhoods = neighborhoods_from(features, allow_count_change)
    stamp, segments = read_streets(streets)
    indexes = assign(segments, neighborhoods)
    for index, area in enumerate(neighborhoods, 1):
        area.block_count = indexes.count(index)
    return encode(stamp, neighborhoods, indexes), neighborhoods, indexes


def print_report(neighborhoods, indexes):
    counts = sorted((area.block_count, area.published_name) for area in neighborhoods)
    print(f"{len(neighborhoods)} neighborhoods, {sum(count for count, _ in counts)} of {len(indexes)} blocks, "
          f"{indexes.count(0)} in none")
    print(f"fewest {counts[0]}, median {counts[len(counts) // 2]}, most {counts[-1]}")
    for code, borough in BOROUGH_NAMES.items():
        areas = [area for area in neighborhoods if area.borough == code]
        print(f"  {borough}: {len(areas)} neighborhoods, {sum(area.block_count for area in areas)} blocks")
    tidied = [area for area in neighborhoods if area.name != area.published_name]
    print(f"names tidied: {len(tidied)}")
    for area in tidied:
        print(f"  {area.code} {area.published_name} -> {area.name}")
    kept = [area for area in neighborhoods if "-" in area.name]
    print(f"names that keep a hyphen: {len(kept)}")
    for area in kept:
        print(f"  {area.code} {area.published_name} -> {area.name}")


def main(argv):
    parser = argparse.ArgumentParser(description="Build New York City's neighborhood sidecar.")
    parser.add_argument("output", nargs="?", default=DEFAULT_OUTPUT, help="where to write the sidecar")
    parser.add_argument("--geojson", help="read the areas from this file instead of fetching them")
    parser.add_argument("--allow-count-change", action="store_true",
                        help=f"accept a number of residential areas other than {EXPECTED_COUNT}")
    options = parser.parse_args(argv)
    if options.geojson:
        with open(options.geojson, encoding="utf-8") as handle:
            features = json.load(handle)["features"]
    else:
        features = fetch_features()
    with open(STREETS, "rb") as handle:
        streets = handle.read()
    data, neighborhoods, indexes = build(streets, features, options.allow_count_change)
    with open(options.output, "wb") as handle:
        handle.write(data)
    print_report(neighborhoods, indexes)
    print(f"wrote {os.path.abspath(options.output)} ({len(data)} bytes)")


if __name__ == "__main__":
    main(sys.argv[1:])
