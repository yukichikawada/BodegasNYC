#!/usr/bin/env python3
"""Build BodegasNYC/Resources/place-outlines.bin (#323 PR 0).

The outline of every place that has milestones: each region's total and its
listed areas, eleven in all, for `PlaceOutlines`
(BodegasNYC/Streets/PlaceOutlines.swift). They are for drawing badges only;
which block is in which place stays in the street files.

Usage (from the repo root; Python 3 standard library only):

    python3 scripts/build-place-outlines.py [output_path]

Inputs, Census cartographic boundary files of BOUNDARY_YEAR, 1:500,000 and cut
at the shoreline, downloaded once into build/region-streets-cache/
(gitignored) and read from the zip files as they are:

    https://www2.census.gov/geo/tiger/GENZ2025/shp/cb_2025_us_county_500k.zip
    https://www2.census.gov/geo/tiger/GENZ2025/shp/cb_2025_06_place_500k.zip

The street files were built from 2026 boundaries, and the 2026 cartographic
files were not published on 2026-12-30 (#323 design review), so the year is
2025. A year that is not published stops the build; no other is tried.

Rules (spec #323 PR 0, as amended by its eng and design reviews):
- New York City is its five counties merged and The Bay is the five counties of
  its street file merged; San Francisco is its county.
- Counties are merged by dropping every edge two of them share. Neighbours in
  one of these files have the same vertices along their border, and every ring
  runs with the land on its right, so a shared edge is there once each way.
  What is left is the outside. A border that did not cancel has land on both
  sides, which stops the build.
- Holes are dropped, and so is a separate piece under LEAST_SHARE of the area
  of its place's largest piece (eng E4): Santa Catalina and San Clemente
  Islands, the Farallon Islands.
- Each ring is simplified by TOLERANCE_METERS, by Douglas-Peucker.
- Of a place's street blocks, LEAST_INSIDE must have their midpoint (by length)
  inside its outline grown by GROWN_METERS (eng E3), or the build stops: for a
  listed area the blocks with its area code, for a region's total all of them.
  Freeway blocks are in no place's percent and are not counted. The outline
  here is the rings as written and the pieces left out: with the drawn pieces
  alone Manhattan (Governors Island, 98.9 percent) and the Bronx (City Island
  and Hart Island, 98.6 percent) could never pass. That second share is
  printed too: the rest are blocks a badge must not draw, as
  `NeighborhoodBadgeOutline.leavesOut` does for a neighborhood's.

File layout, little-endian:
    header:  b"MBPO", UInt16 version 1, UInt16 outline count
    outline: (by region id, then area code)
             UInt16 region id, UInt8 area code (0 for the region's total),
             UInt16 ring count, then per ring: UInt16 point count,
             point count x (Float32 lon, Float32 lat); the first point is not
             repeated at the end
"""

import argparse
import importlib.util
import math
import os
import struct
import sys
import urllib.error

HERE = os.path.dirname(os.path.abspath(__file__))
RESOURCES = os.path.join(HERE, "..", "BodegasNYC", "Resources")
DEFAULT_OUTPUT = os.path.join(RESOURCES, "place-outlines.bin")

BOUNDARY_YEAR = 2025
BASE_URL = f"https://www2.census.gov/geo/tiger/GENZ{BOUNDARY_YEAR}/shp"
COUNTIES_NAME = f"cb_{BOUNDARY_YEAR}_us_county_500k"
PLACES_NAME = f"cb_{BOUNDARY_YEAR}_06_place_500k"

FORMAT_VERSION = 1
TOLERANCE_METERS = 50.0
LEAST_SHARE = 0.02
LEAST_INSIDE = 0.99
GROWN_METERS = 300.0
MAX_POINTS = 0xFFFF  # a ring's point count is a UInt16


def load_script(name):
    """A script beside this one, whose file name cannot be imported by name."""
    sys.path.insert(0, HERE)
    spec = importlib.util.spec_from_file_location(name.replace("-", "_"), os.path.join(HERE, f"{name}.py"))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


NEIGHBORHOODS = load_script("build-neighborhoods")  # simplify_ring
REGION_STREETS = NEIGHBORHOODS.REGION_STREETS  # shapefiles, midpoints, polygons
BuildError = REGION_STREETS.BuildError


class Place:
    """One outline to build: `counties` (GEOIDs, merged) or `city` (the name of
    one California place). `area` is its code in `streets`, 0 for the total."""

    def __init__(self, region, area, name, streets, counties=(), city=None):
        self.region, self.area, self.name, self.streets = region, area, name, streets
        self.counties, self.city = tuple(counties), city


NYC, LA, BAY = "nyc-streets.bin", "la-county-streets.bin", "bay-area-streets.bin"
PLACES = [
    Place(1, 0, "New York City", NYC, ("36061", "36005", "36047", "36081", "36085")),
    Place(1, 1, "Manhattan", NYC, ("36061",)),
    Place(1, 2, "Bronx", NYC, ("36005",)),
    Place(1, 3, "Brooklyn", NYC, ("36047",)),
    Place(1, 4, "Queens", NYC, ("36081",)),
    Place(1, 5, "Staten Island", NYC, ("36085",)),
    Place(2, 0, "Los Angeles County", LA, ("06037",)),
    Place(2, 1, "Lancaster", LA, city="Lancaster"),
    Place(3, 0, "The Bay", BAY, ("06" + county for county in REGION_STREETS.REGIONS["bay"].counties)),
    Place(3, 1, "San Francisco", BAY, ("06075",)),
    Place(3, 2, "Castro Valley", BAY, city="Castro Valley"),
]


# MARK: - Geometry


def edges(ring):
    """Its edges in order, the closing one included. `ring` is open."""
    return zip(ring, ring[1:] + ring[:1])


def signed_area(ring):
    """Square metres; negative for an outer ring, which runs clockwise."""
    scale = math.cos(math.radians(ring[0][1])) * 111_320.0 * 110_540.0
    x, y = ring[0]
    return scale * sum((p[0] - x) * (q[1] - y) - (q[0] - x) * (p[1] - y) for p, q in edges(ring)) / 2


def dissolve(shapes):
    """The rings around `shapes` (each a list of open rings) taken together."""
    left = set()
    for shape in shapes:
        for ring in shape:
            for p, q in edges(ring):
                if (q, p) in left:
                    left.remove((q, p))
                elif (p, q) in left:
                    raise BuildError(f"the edge from {p} to {q} is there twice the same way: shapes overlap")
                else:
                    left.add((p, q))
    following = {}
    for p, q in sorted(left):
        if p in following:
            raise BuildError(f"two rings meet at {p}: which way the outline goes on is not known")
        following[p] = q
    rings = []
    while following:
        start = min(following)
        ring, point = [start], following.pop(start)
        while point != start:
            ring.append(point)
            point = following.pop(point)
        rings.append(ring)
    check_outside(rings, shapes)
    return rings


def check_outside(rings, shapes):
    """Fails when an edge of `rings` has one of `shapes` 1 m to its left: a
    border between two of them that did not cancel, since their vertices
    differ there."""
    boundaries = [REGION_STREETS.Boundary(shape) for shape in shapes]
    for ring in rings:
        for p, q in edges(ring):
            scale_x = math.cos(math.radians(p[1])) * 111_320.0
            dx, dy = (q[0] - p[0]) * scale_x, (q[1] - p[1]) * 110_540.0
            length = math.hypot(dx, dy)
            beside = ((p[0] + q[0]) / 2 - dy / length / scale_x, (p[1] + q[1]) / 2 + dx / length / 110_540.0)
            if any(boundary.contains(beside) for boundary in boundaries):
                raise BuildError(f"the edge from {p} to {q} has land on both sides: a shared border did not cancel")


def split_pieces(rings):
    """(the outer rings that are drawn, those left out), largest first (eng
    E4). Holes are in neither."""
    outer = sorted((ring for ring in rings if signed_area(ring) < 0), key=signed_area)
    drawn = [ring for ring in outer if signed_area(ring) <= signed_area(outer[0]) * LEAST_SHARE]
    return drawn, outer[len(drawn):]


def simplified_outline(rings):
    """What is written for the pieces `rings`: simplified, on the Float32
    points the file holds."""
    outline = []
    for ring in rings:
        simplified = NEIGHBORHOODS.simplify_ring(ring, TOLERANCE_METERS)
        if len(simplified) < 3:
            raise BuildError(f"a piece at {ring[0]} has no shape at {TOLERANCE_METERS:g} m")
        if len(simplified) > MAX_POINTS:
            raise BuildError(f"a piece at {ring[0]} has {len(simplified)} points, over {MAX_POINTS}")
        outline.append([tuple(map(REGION_STREETS.float32, point)) for point in simplified])
    if not outline:
        raise BuildError("no outer ring: nothing to draw")
    return outline


def is_near(outline, point, meters):
    """Whether an edge of `outline` is within `meters` of `point`."""
    scale_x = math.cos(math.radians(point[1])) * 111_320.0
    flat = [[((x - point[0]) * scale_x, (y - point[1]) * 110_540.0) for x, y in ring] for ring in outline]
    return any(NEIGHBORHOODS.distance_to_chord((0.0, 0.0), p, q) <= meters for ring in flat for p, q in edges(ring))


def share_inside(outline, points, grown):
    """The share of `points` inside `outline` or within `grown` metres of it."""
    boundary = REGION_STREETS.Boundary(outline)
    return sum(boundary.contains(p) or is_near(outline, p, grown) for p in points) / len(points) if points else 0.0


# MARK: - Input


def read_counties(dbf, shp, wanted):
    """{GEOID: open rings} of the counties `wanted`."""
    index = {i: row["GEOID"] for i, row in enumerate(REGION_STREETS.read_dbf(dbf, ["GEOID"])) if row["GEOID"] in wanted}
    if sorted(index.values()) != sorted(wanted):
        raise BuildError(f"counties found: {sorted(index.values())}, wanted: {sorted(wanted)}")
    return {index[i]: [ring[:-1] if ring[0] == ring[-1] else ring for ring in rings]
            for i, rings in REGION_STREETS.read_shp(shp, set(index))}


def street_midpoints(data):
    """[(area code, midpoint by length)] of a street file's street blocks."""
    magic, version = struct.unpack_from("<4sH", data)
    if (magic, version) == (b"NYCS", 1):
        count, offset, record = struct.unpack_from("<I", data, 10)[0], 34, "<IBH"
    elif magic == b"MBRS" and version in (2, 3):
        count, areas = struct.unpack_from("<IB", data, 12)
        offset, record = 17 + areas * 5, "<IBBH"
    else:
        raise BuildError(f"not a street file: {magic!r} version {version}")
    found = []
    for _ in range(count):
        _, area, *road_class, vertices = struct.unpack_from(record, data, offset)
        offset += struct.calcsize(record)
        if road_class in ([], [REGION_STREETS.ROAD_CLASS_STREET]):
            flat = struct.unpack_from(f"<{2 * vertices}f", data, offset)
            found.append((area, REGION_STREETS.midpoint_by_length(list(zip(flat[::2], flat[1::2])))))
        offset += vertices * 8
    return found


def download(name):
    """(.dbf bytes, .shp bytes) of the boundary file `name`."""
    url = f"{BASE_URL}/{name}.zip"
    try:
        path = REGION_STREETS.cached(url, f"{name}.zip")
    except urllib.error.HTTPError as error:
        raise BuildError(f"{url}: HTTP {error.code}. Census has no such file; BOUNDARY_YEAR is {BOUNDARY_YEAR}, "
                         "and no other year is tried.") from error
    print(f"Census cartographic boundaries {BOUNDARY_YEAR}: {url}")
    return tuple(REGION_STREETS.read_zip_member(path, f"{name}.{kind}") for kind in ("dbf", "shp"))


# MARK: - Build


def encode(outlines):
    """The file's bytes, from [(region id, area code, rings)]."""
    keys = [(region, area) for region, area, _ in outlines]
    if keys != sorted(set(keys)):
        raise BuildError(f"outlines are not by region and area, once each: {keys}")
    body = bytearray(struct.pack("<4sHH", b"MBPO", FORMAT_VERSION, len(outlines)))
    for region, area, rings in outlines:
        body += struct.pack("<HBH", region, area, len(rings))
        for ring in rings:
            body += struct.pack("<H", len(ring))
            for lon, lat in ring:
                body += struct.pack("<ff", lon, lat)
    return bytes(body)


def check_streets(place, outline, left_out, midpoints):
    """(the share E3 asks for, the share with the drawn pieces alone, how many
    blocks); stops the build when the first is under LEAST_INSIDE."""
    points = [point for area, point in midpoints if place.area in (0, area)]
    share = share_inside(outline + left_out, points, GROWN_METERS)
    if share < LEAST_INSIDE:
        raise BuildError(f"{place.name}: {share:.3%} of {len(points)} street blocks are inside its outline grown by "
                         f"{GROWN_METERS:g} m, under {LEAST_INSIDE:.0%}")
    return share, share_inside(outline, points, GROWN_METERS), len(points)


def main(argv):
    parser = argparse.ArgumentParser(description="Build the outlines of the places that have milestones.")
    parser.add_argument("output", nargs="?", default=DEFAULT_OUTPUT, help="where to write the outlines")
    options = parser.parse_args(argv)
    counties = read_counties(*download(COUNTIES_NAME), {county for place in PLACES for county in place.counties})
    cities_dbf, cities_shp = download(PLACES_NAME)

    outlines, midpoints = [], {}
    for place in PLACES:
        if place.city:
            shapes = [REGION_STREETS.place_from(cities_dbf, cities_shp, place.city, REGION_STREETS.STATE_FIPS)[1]]
        else:
            shapes = [counties[county] for county in place.counties]
        drawn, left_out = split_pieces(dissolve(shapes))
        outline = simplified_outline(drawn)
        if place.streets not in midpoints:
            with open(os.path.join(RESOURCES, place.streets), "rb") as handle:
                midpoints[place.streets] = street_midpoints(handle.read())
        share, drawn_share, blocks = check_streets(place, outline, left_out, midpoints[place.streets])
        print(f"  {place.region}.{place.area} {place.name}: {len(outline)} piece(s), "
              f"{sum(map(len, outline))} points {list(map(len, outline))}, {len(left_out)} left out; "
              f"{share:.3%} of {blocks} street blocks inside, {drawn_share:.3%} in the drawn pieces alone")
        outlines.append((place.region, place.area, outline))

    data = encode(outlines)
    with open(options.output, "wb") as handle:
        handle.write(data)
    print(f"wrote {os.path.abspath(options.output)} ({len(data)} bytes)")


if __name__ == "__main__":
    try:
        main(sys.argv[1:])
    except BuildError as failure:
        sys.exit(f"error: {failure}")
