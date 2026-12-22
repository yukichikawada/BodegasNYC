#!/usr/bin/env python3
"""Build a region's street file from Census TIGER/Line (#249, #251, #252).

Each region is an entry of `REGIONS`: its region id, the counties it reads,
its listed areas (cities, by their place polygons), its rest area (every
other kept block), its freeway route table and its output file. Two regions:

    la   region 2, Los Angeles County (037): area 1 "Lancaster", rest area 2
         "Los Angeles County"; BodegasNYC/Resources/la-county-streets.bin.
    bay  region 3, the Bay Area (#252): San Francisco (075), San Mateo (081),
         Santa Clara (085), Alameda (001), Contra Costa (013); area 1 "San
         Francisco" (GEOID 0667000), area 2 "Castro Valley" (GEOID 0611964,
         a census-designated place), rest area 3 "Bay Area";
         BodegasNYC/Resources/bay-area-streets.bin.

Both are written as format 3, each with a sidecar beside it
(`la-county-directions.bin`, `bay-area-directions.bin`; #280 PR 0) saying
which freeway blocks run which way and which are side roadways. The sidecar
is made from the built blocks and carries the street file's dataset stamp;
the street file's own bytes, and so its stamp, do not depend on it. The rules
and the sidecar's layout: `scripts/freeway_directions.py`.

Usage (from the repo root; Python 3 standard library only):

    python3 scripts/build-region-streets.py [output_path] [--region la|bay]
        [--details path.tsv] [--dropped path.tsv]

`--region` defaults to `la`, so the command line from before regions builds
Los Angeles County unchanged. The output path defaults to the region's file.
`--details` also writes one tab-separated row per block written (id, area,
road class, route, TLIDs, MTFCCs, names, midpoint, vertex count, length) for
QA; `--dropped` one row per block folding dropped (id, area, TLIDs). Neither
is bundled.

Inputs, TIGER/Line vintage 2026 (TIGER_YEAR below; published 2026-09-24),
downloaded once into build/region-streets-cache/ (gitignored) and read from
the zip files as they are; nothing is extracted. For each county CCC of the
region (state 06):

    https://www2.census.gov/geo/tiger/TIGER2026/EDGES/tl_2026_06CCC_edges.zip
        All Lines (edges) of the county. Fields used: TLID, MTFCC,
        FULLNAME, TNIDF, TNIDT (all present in the 2026 files, with TFIDL,
        TFIDR, SMID, address and flag fields).
    https://www2.census.gov/geo/tiger/TIGER2026/FEATNAMES/tl_2026_06CCC_featnames.zip
        Feature names of the county: every name of every edge (TLID,
        FULLNAME), primary and alternate. Read for freeway edges only: an
        edge's FULLNAME in the edges file is one name ("Ventura Fwy"), and
        its alternates carry the route numbers ("US Hwy 101", "State Rte
        134") that tell routes sharing a name apart.
and once:
    https://www2.census.gov/geo/tiger/TIGER2026/PLACE/tl_2026_06_place.zip
        Places, California. Each city is looked up by NAME and STATEFP and
        must match exactly one record (Lancaster: GEOID 0640130).

Several counties (#252): the counties are read in the region's order. An
edge on a county line is in both counties' files under one TLID; the later
copy is dropped (it must be identical: class, name, nodes and vertices, else
the build fails). An edge's alternate names are the union over every
county's feature names file. TIGER node ids are national, so chains merge
across county lines by the rules below with nothing else to do.

Edges and places are NAD83 longitude/latitude (EPSG:4269); they are written
as they are, without a datum shift to WGS84 (about 1 m in California, under
the matcher's 30 m radius).

Rules (spec #249 PR 2 item 1 as amended by its eng review; #251 PR A as
amended by its eng review, E1 and E5; #252 PR A as amended by its eng
review, E1 and E2):
- Streets are edges whose MTFCC is S1200 (secondary road) or S1400 (local
  street), road class 0. Freeways are S1100 edges, road class 1 (except
  the edges of an unrouted freeway chain, built as streets: below). Every
  other edge is dropped: S1630 ramps, S1500 4WD trails, S1640 service
  drives, S1710-S1780 walkways, alleys, private and service roads and
  parking lots, and every non-road edge (hydro, rail, boundaries).
- Chain merge, streets and freeways apart (so a freeway touching a street
  node never changes how streets merge): two edges join when they meet at a
  node touched by exactly two edges of their class, the two are different
  edges, and their merge key is equal. A street's key is its FULLNAME (two
  blank names are equal); a freeway's is its FULLNAME and the set of routes
  its names match (the region's route table), so a chain never runs from one route
  onto another under one name. A chain's id is its lowest TLID; its
  vertices run in travel order, in the direction of that lowest TLID's own
  edge (TNIDF to TNIDT), with each shared node written once. A closed chain
  (every node joinable) starts at its lowest TLID's TNIDF.
- Freeway length cap: a freeway chain is then cut, from its travel-order
  start, at TIGER edge boundaries: a block takes the next edge only while
  its length (`app_length`) stays within FREEWAY_BLOCK_MAX_METERS. An edge
  longer than that is a block of its own. Each piece's id is its own lowest
  TLID; its vertices keep the chain's travel order. Streets are never cut.
- Areas (#249 eng A7): a block is in the first area whose place polygon
  holds the point halfway along its polyline, by length (even-odd over
  every ring; a point exactly on a ring counts as inside). A street
  crossing the boundary is never cut. A block in no polygon is in the
  region's rest area (code 2 in Los Angeles County, 3 in the Bay Area) when
  the build has one, else dropped. Freeway blocks follow the same rule.
- Folding (#257, FOLD_METERS): after the chain merge and the areas, a street
  block shorter than FOLD_METERS (its length as the app measures it, on the
  Float32 vertices the file holds: `app_length`; every length here is that
  one) is joined to the longer of the blocks that
  continue it at a node touched by exactly two kept blocks (the lower id on
  a tie). The joined block keeps the id of the longer of the two (the lower
  id on a tie) and that block's direction; the shorter one's vertices are
  added at the shared node. A join needs both blocks to be streets of the
  same area, so it never crosses an area boundary or a road class; freeway
  blocks are never folded. Short blocks are taken lowest id first, and a
  joined block still under FOLD_METERS is taken again, until no block under
  FOLD_METERS has such a neighbour. Every street block still under
  FOLD_METERS is then dropped (a piece inside a divided-road junction, with
  a third block at each end).
- Freeway routes: a freeway block's names are every name (FULLNAME and
  alternates) of every edge in it. It belongs to the first entry of the
  region's route table (`FREEWAY_ROUTES`, `BAY_FREEWAY_ROUTES`) that lists
  one of them. A block matching two entries is reported with the entry
  that won.
- Unrouted freeway chains (#252 E1): before anything else, the freeway
  edges are merged into chains (the freeway rule above, without the length
  cap). A chain whose names match no entry of the route table is built as
  a street: its edges keep MTFCC S1100 but are road class 0, and they join
  the street merge, areas and folding as streets (they are never cut). A
  chain that matches no entry but carries a numbered route name ("I- ",
  "I-", "US Hwy ", "State Rte " followed by a digit) fails the build
  instead, so a route missing from the table is still caught. The routed
  freeway edges are then merged again on their own, with the cap (so an
  unrouted chain no longer counts at a node it shares with them). Every
  freeway block written is therefore in a route; one that is not fails
  the build. Los Angeles County has no unrouted chain.
- Every kept edge is in exactly one written block, or in a block folding
  dropped, or (in a build with no rest area) in a block outside every area;
  the build fails otherwise (#252 AC 3).
- Fails when an id is above UInt32.max, a block has fewer than 2 vertices or
  more than 65,535, a kept edge has more than one part, or two kept edges
  disagree on the position of a node they share (an edge alone at its nodes
  has nothing to be checked against).
- Blocks are written sorted by id.

File layout, little-endian. Format 2 (a build with no route table) and
format 3 (with one) share the header and segments:
    header:  b"MBRS", UInt16 format version (2 or 3), UInt32 dataset stamp,
             UInt16 region id, UInt32 segment count, UInt8 area count,
             area count x (UInt8 area code, UInt32 block count)
    segment: UInt32 id, UInt8 area code, UInt8 road class (0 street,
             1 freeway), UInt16 vertex count,
             vertex count x (Float32 lon, Float32 lat)
Format 3 adds, after the last segment:
    routes:  UInt16 route count, then per route (sorted by id): UInt16 route
             id, UInt8 name length, that many bytes of UTF-8 name, UInt32
             block count, that many UInt32 block ids (ascending)
Only routes with at least one block are written.

Dataset stamp (#249 eng A6): SHA-256 over every byte after the header, to
the end of the file (the segments, and the routes in format 3); the stamp is
the digest's first 4 bytes read as a little-endian UInt32. Written
little-endian like every header field, so the file's bytes 6..<10 are
exactly the digest's bytes 0..<4. Any change to any segment or route byte
changes the stamp, which makes the app rebuild that region's walked-block
cache once. The Census vintage is recorded here only, not in the file.
"""

import argparse
import hashlib
import heapq
import math
import os
import struct
import sys
import urllib.request
import zipfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import freeway_directions  # noqa: E402  (beside this file)

TIGER_YEAR = 2026
STATE_FIPS = "06"
BASE_URL = f"https://www2.census.gov/geo/tiger/TIGER{TIGER_YEAR}"


def edges_name(county):
    return f"tl_{TIGER_YEAR}_{STATE_FIPS}{county}_edges"


def featnames_name(county):
    return f"tl_{TIGER_YEAR}_{STATE_FIPS}{county}_featnames"


PLACES_NAME = f"tl_{TIGER_YEAR}_{STATE_FIPS}_place"
PLACES_URL = f"{BASE_URL}/PLACE/{PLACES_NAME}.zip"
# Los Angeles County's names, as before regions (the sample recorder reads them).
COUNTY_FIPS = "037"
EDGES_NAME = edges_name(COUNTY_FIPS)
FEATNAMES_NAME = featnames_name(COUNTY_FIPS)

FORMAT_VERSION = 2
FORMAT_VERSION_ROUTES = 3
MAGIC = b"MBRS"
REGION_ID = 2
# (area code, place NAME) in the order the header lists them.
AREAS = [(1, "Lancaster")]
# (area code, name): every kept block outside the polygon areas.
REST_AREA = (2, "Los Angeles County")
ROAD_CLASS_STREET = 0
ROAD_CLASS_FREEWAY = 1
STREET_MTFCC = frozenset({"S1200", "S1400"})
FREEWAY_MTFCC = "S1100"
KEPT_MTFCC = STREET_MTFCC
COUNTY_MTFCC = STREET_MTFCC | {FREEWAY_MTFCC}
# Short connector blocks are folded into a neighbour below this (#257).
FOLD_METERS = 20.0
# A freeway chain is cut into blocks no longer than this (at edge
# boundaries), so the 6-of-10 tenths rule asks for under 500 m of it.
FREEWAY_BLOCK_MAX_METERS = 800.0
UINT32_MAX = 0xFFFFFFFF
MAX_VERTICES = 0xFFFF

# Freeway routes, in priority order: (route id, display name, TIGER names).
# The route id is the route's number. A block is in the first route listing
# one of its names. Numbered names ("I- 5", "US Hwy 101", "State Rte 14") are
# listed for every route; a freeway's own name is listed only where the 2026
# file uses it for that one route alone ("Pomona Fwy" is the 60 throughout;
# "Ventura Fwy" is both the 101 and the 134, "Hollywood Fwy" the 101 and the
# 170, "Santa Ana Fwy" the 5 and the 101, "Santa Monica Fwy" the 10 and the
# 101, "Terminal Island Fwy" the 103 and the 47, so those are not listed).
# Interstate and State Route 110 and 210 are one route each, by number.
# Order where TIGER gives a carriageway two route numbers: Interstates, then
# US 101, then State Routes with the through route of each pair first (60
# before its concurrency with 57; 103 before 47 on the Terminal Island
# Freeway). "State Rte 1" (on I-10 in Santa Monica) and "State Rte 138" (on
# SR 14 in Palmdale) are signed concurrencies on another route's carriageway
# and are not routes here.
FREEWAY_ROUTES = [
    (5, "I-5", ("I- 5", "Golden State Fwy")),
    (10, "I-10", ("I- 10", "San Bernardino Fwy", "E San Bernadino Fwy", "W San Bernadino Fwy")),
    (105, "I-105", ("I- 105", "Century Fwy", "Glenn Anderson Frwy & Transit Way",
                    "Glenn M Anderson Freeway and Transit")),
    (110, "I-110", ("I- 110", "State Rte 110", "Harbor Fwy", "N Harbor Fwy", "S Harbor Fwy",
                    "Harbor Frwy & Transit Way", "Pasadena Fwy")),
    (210, "I-210", ("I- 210", "State Rte 210", "Foothill Fwy")),
    (405, "I-405", ("I- 405", "San Diego Fwy")),
    (605, "I-605", ("I- 605", "San Gabriel River Fwy")),
    (710, "I-710", ("I- 710", "Long Beach Fwy")),
    (101, "US 101", ("US Hwy 101",)),
    (14, "SR 14", ("State Rte 14", "Antelope Valley Fwy")),
    (60, "SR 60", ("State Rte 60", "Pomona Fwy")),
    (103, "SR 103", ("State Rte 103",)),
    (2, "SR 2", ("State Rte 2", "Glendale Fwy")),
    (47, "SR 47", ("State Rte 47", "Vincent Thomas Brg")),
    (57, "SR 57", ("State Rte 57", "Orange Fwy")),
    (71, "SR 71", ("State Rte 71", "Corona Fwy")),
    (91, "SR 91", ("State Rte 91", "Artesia Fwy")),
    (118, "SR 118", ("State Rte 118", "Ronald Reagan Fwy", "Simi Valley Fwy")),
    (134, "SR 134", ("State Rte 134",)),
    (170, "SR 170", ("State Rte 170",)),
]

# Bay Area freeway routes (#252), same rules as Los Angeles's table, settled
# against the five counties' 2026 edges and feature names (6,644 S1100 edges,
# 1,535 km). Numbered names are listed for every route; a freeway's own name
# is listed where every S1100 edge carrying it is on that route ("Nimitz Fwy"
# is the 880 throughout, "Eastshore Fwy" the 80, with I-580 on part of it).
# Not listed: "James Lick Fwy" (the 101 and the 80), "Grove Shafter Fwy" (the
# 24 and the 980), "Sinclair Fwy" (the 680 and the 280), and the street names
# TIGER puts on a few freeway edges ("W Jackson St", "13th St", "Tunnel Rd").
# "I-80 Hov" (13 edges, 2.4 km of HOV lanes in the MacArthur Maze) is the 80
# (#252 E1). "Guadalupe Pkwy" is the 87 on every edge that carries a number,
# so the one edge without one (TLID 638069880, the 101 to 87 connector in San
# Jose) is the 87 too (#252 E1). "State Rte 35" (50 edges, on I-280 through
# San Mateo County) and "State Rte 152" (13 edges, on US 101 in Santa Clara
# County) never appear without another route's number: signed concurrencies,
# not routes here. "Richmond Pkwy" (89 edges, 22.5 km) carries no route
# number and is built as a street (#252 E1, `unrouted_chains`).
# Two-route stretches, every one in the 2026 file, with the winner (the
# through route) first; the order below gives each:
#   I-80 over I-580: the Eastshore Fwy, Albany to the MacArthur Maze (51 edges)
#   I-580 over I-880: the MacArthur Maze, where I-880 ends (5 edges)
#   I-280 over SR 1: Daly City (20 edges)
#   I-880 over SR 84: Fremont (16 edges)
#   I-680 over SR 84: Sunol (1 edge)
#   US 101 over SR 1: Doyle Dr and the Golden Gate Bridge (22 edges)
#   US 101 over SR 84: the Bayshore Fwy in Redwood City (14 edges)
# Routes end where the five counties' files end (US 101 and I-580 into Marin,
# I-80 into Solano, I-205 and I-580 into San Joaquin, SR 1 and SR 17 into
# Santa Cruz): a route's total is its length inside the five counties.
BAY_FREEWAY_ROUTES = [
    (80, "I-80", ("I- 80", "I-80 Hov", "Eastshore Fwy", "Bay Brg", "Sf Oakland Bay Brg")),
    (205, "I-205", ("I- 205",)),
    (238, "I-238", ("I- 238", "Castro Valley Fwy", "Castro Valley Fwy W")),
    (280, "I-280", ("I- 280", "Junipero Serra Fwy")),
    (380, "I-380", ("I- 380",)),
    (580, "I-580", ("I- 580", "Macarthur Fwy", "Arthur H Breed Fwy", "John T Knox Fwy")),
    (680, "I-680", ("I- 680",)),
    (880, "I-880", ("I- 880", "Nimitz Fwy")),
    (980, "I-980", ("I- 980",)),
    (101, "US 101", ("US Hwy 101", "Bayshore Fwy", "S Valley Fwy", "Golden Gate Brg")),
    (1, "SR 1", ("State Rte 1", "Cabrillo Hwy", "Coast Hwy")),
    (4, "SR 4", ("State Rte 4", "John Muir Pkwy")),
    (13, "SR 13", ("State Rte 13", "Warren Fwy")),
    (17, "SR 17", ("State Rte 17",)),
    (24, "SR 24", ("State Rte 24", "Caldecott Tunl")),
    (84, "SR 84", ("State Rte 84", "Dumbarton Brg")),
    (85, "SR 85", ("State Rte 85", "W Valley Fwy")),
    (87, "SR 87", ("State Rte 87", "Guadalupe Pkwy")),
    (92, "SR 92", ("State Rte 92", "J Arthur Younger Fwy", "J Atthur Younger (Toll Road)", "San Mateo Brg")),
    (160, "SR 160", ("State Rte 160",)),
    (237, "SR 237", ("State Rte 237", "Mountain View Alviso Rd")),
    (242, "SR 242", ("State Rte 242",)),
]

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
CACHE_DIR = os.path.join(ROOT, "build", "region-streets-cache")
RESOURCES = os.path.join(ROOT, "BodegasNYC", "Resources")
DEFAULT_OUTPUT = os.path.join(RESOURCES, "la-county-streets.bin")


class Region:
    """One street file: which counties it reads and how it labels them."""

    def __init__(self, key, region_id, counties, areas, rest_area, routes, output):
        self.key = key
        self.region_id = region_id
        self.counties = counties  # county FIPS codes, in reading order
        self.areas = areas  # [(code, place NAME)], header order
        self.rest_area = rest_area  # (code, name)
        self.routes = routes
        self.output = output  # file name under BodegasNYC/Resources


REGIONS = {
    "la": Region("la", REGION_ID, (COUNTY_FIPS,), AREAS, REST_AREA, FREEWAY_ROUTES, "la-county-streets.bin"),
    # San Francisco, San Mateo, Santa Clara, Alameda, Contra Costa (#252 O1).
    "bay": Region(
        "bay", 3, ("075", "081", "085", "001", "013"),
        [(1, "San Francisco"), (2, "Castro Valley")], (3, "Bay Area"),
        BAY_FREEWAY_ROUTES, "bay-area-streets.bin",
    ),
}


class BuildError(Exception):
    pass


# MARK: - Shapefile and dBASE reading


def read_dbf(data, fields):
    """Yields one dict per record holding `fields` (stripped strings)."""
    count, header_length, record_length = struct.unpack_from("<IHH", data, 4)
    layout = {}
    offset = 32
    position = 1  # byte 0 of each record is the deletion flag
    while data[offset] != 0x0D:
        name = data[offset : offset + 11].split(b"\0")[0].decode("ascii")
        length = data[offset + 16]
        layout[name] = (position, length)
        position += length
        offset += 32
    missing = [name for name in fields if name not in layout]
    if missing:
        raise BuildError(f"dbf has no field(s) {missing}; fields are {sorted(layout)}")
    for index in range(count):
        start = header_length + index * record_length
        record = {}
        for name in fields:
            at, length = layout[name]
            raw = data[start + at : start + at + length]
            record[name] = raw.decode("utf-8").strip()
        yield record


def dbf_fields(data):
    names = []
    offset = 32
    while data[offset] != 0x0D:
        names.append(data[offset : offset + 11].split(b"\0")[0].decode("ascii"))
        offset += 32
    return names


def read_shp(data, wanted=None):
    """Yields (index, parts) for polyline/polygon records, each part a list
    of (lon, lat). With `wanted` (a set of record indexes) other records are
    skipped without decoding."""
    file_length = struct.unpack_from(">I", data, 24)[0] * 2
    offset = 100
    index = 0
    while offset < file_length:
        _, content_words = struct.unpack_from(">II", data, offset)
        content = offset + 8
        offset = content + content_words * 2
        current = index
        index += 1
        if wanted is not None and current not in wanted:
            continue
        shape_type = struct.unpack_from("<i", data, content)[0]
        if shape_type == 0:
            yield current, []
            continue
        if shape_type not in (3, 5):
            raise BuildError(f"shape type {shape_type} at record {current} is not a polyline or polygon")
        part_count, point_count = struct.unpack_from("<ii", data, content + 36)
        starts = list(struct.unpack_from(f"<{part_count}i", data, content + 44))
        flat = struct.unpack_from(f"<{point_count * 2}d", data, content + 44 + part_count * 4)
        points = list(zip(flat[0::2], flat[1::2]))
        bounds = starts + [point_count]
        yield current, [points[bounds[i] : bounds[i + 1]] for i in range(part_count)]


def read_zip_member(path, name):
    with zipfile.ZipFile(path) as archive:
        return archive.read(name)


# MARK: - Geometry


def meters_between(a, b):
    """Local equirectangular distance, the plane the app matches in."""
    mean_lat = math.radians((a[1] + b[1]) / 2)
    dx = (b[0] - a[0]) * math.cos(mean_lat) * 111_320.0
    dy = (b[1] - a[1]) * 110_540.0
    return math.hypot(dx, dy)


def polyline_length(vertices):
    return sum(meters_between(p, q) for p, q in zip(vertices, vertices[1:]))


def float32(value):
    return struct.unpack("<f", struct.pack("<f", value))[0]


def app_length(vertices):
    """The block's length as the app measures it (`StreetGrid.length(of:)`):
    on the Float32 vertices the file holds (a step of about 0.7 m in
    longitude here), in one plane per block scaled at its first vertex's
    latitude. Folding compares this with FOLD_METERS, so a block the file
    holds is never shorter than FOLD_METERS by the app's own measure."""
    points = [(float32(lon), float32(lat)) for lon, lat in vertices]
    scale_x = math.cos(points[0][1] * math.pi / 180) * 111_320.0
    return sum(
        math.sqrt(((q[0] - p[0]) * scale_x) ** 2 + ((q[1] - p[1]) * 110_540.0) ** 2)
        for p, q in zip(points, points[1:])
    )


def midpoint_by_length(vertices):
    """The point halfway along the polyline, by length."""
    lengths = [meters_between(p, q) for p, q in zip(vertices, vertices[1:])]
    half = sum(lengths) / 2
    walked = 0.0
    for (p, q), length in zip(zip(vertices, vertices[1:]), lengths):
        if walked + length >= half and length > 0:
            t = (half - walked) / length
            return (p[0] + (q[0] - p[0]) * t, p[1] + (q[1] - p[1]) * t)
        walked += length
    return vertices[0]


class Boundary:
    """Even-odd point-in-polygon over every ring; on a ring counts as inside.
    Ring edges are bucketed into latitude bands so a test reads a few edges."""

    BAND_DEGREES = 0.002

    def __init__(self, rings):
        self.rings = rings
        edges = []
        for ring in rings:
            for p, q in zip(ring, ring[1:] + ring[:1]):
                if p != q:
                    edges.append((p, q))
        lons = [p[0] for ring in rings for p in ring]
        lats = [p[1] for ring in rings for p in ring]
        self.bbox = (min(lons), min(lats), max(lons), max(lats))
        self.bands = {}
        for edge in edges:
            low = min(edge[0][1], edge[1][1])
            high = max(edge[0][1], edge[1][1])
            for band in range(self._band(low), self._band(high) + 1):
                self.bands.setdefault(band, []).append(edge)
        self.vertex_count = len(lons)

    def _band(self, lat):
        return int(math.floor(lat / self.BAND_DEGREES))

    def contains(self, point):
        x, y = point
        min_x, min_y, max_x, max_y = self.bbox
        if x < min_x or x > max_x or y < min_y or y > max_y:
            return False
        inside = False
        for (x1, y1), (x2, y2) in self.bands.get(self._band(y), ()):
            if min(y1, y2) <= y <= max(y1, y2) and min(x1, x2) <= x <= max(x1, x2):
                if (x2 - x1) * (y - y1) - (y2 - y1) * (x - x1) == 0:
                    return True  # exactly on the boundary
            if (y1 > y) != (y2 > y):
                crossing = x1 + (y - y1) * (x2 - x1) / (y2 - y1)
                if x < crossing:
                    inside = not inside
        return inside


# MARK: - Pipeline


class Edge:
    __slots__ = ("tlid", "mtfcc", "name", "from_node", "to_node", "vertices", "alternates", "as_street")

    def __init__(self, tlid, mtfcc, name, from_node, to_node, vertices, alternates=(), as_street=False):
        self.tlid = tlid
        self.mtfcc = mtfcc
        self.name = name
        self.from_node = from_node
        self.to_node = to_node
        self.vertices = vertices
        # Every other name the edge carries (feature names file).
        self.alternates = frozenset(alternates)
        # An S1100 edge of an unrouted freeway chain, built as a street (#252 E1).
        self.as_street = as_street

    @property
    def road_class(self):
        if self.mtfcc == FREEWAY_MTFCC and not self.as_street:
            return ROAD_CLASS_FREEWAY
        return ROAD_CLASS_STREET

    @property
    def names(self):
        return {self.name} | self.alternates


class Block:
    __slots__ = ("id", "edges", "vertices", "area", "start_node", "end_node", "road_class", "length", "route")

    def __init__(self, edges, vertices, start_node=None, end_node=None):
        self.id = min(edge.tlid for edge in edges)
        self.edges = edges
        self.vertices = vertices
        self.area = None
        self.start_node = start_node
        self.end_node = end_node
        self.road_class = edges[0].road_class
        self.length = app_length(vertices)
        self.route = None


def load_edges(edges_zip, kept=KEPT_MTFCC, county=COUNTY_FIPS):
    """Reads the county's edges; returns (records read, kept Edges)."""
    dbf = read_zip_member(edges_zip, f"{edges_name(county)}.dbf")
    shp = read_zip_member(edges_zip, f"{edges_name(county)}.shp")
    return edges_from(dbf, shp, kept)


def same_edge(a, b):
    return (a.mtfcc, a.name, a.from_node, a.to_node, a.vertices) == (b.mtfcc, b.name, b.from_node, b.to_node, b.vertices)


def combine_counties(per_county):
    """`per_county` is [(records read, kept Edges)] in reading order. An edge
    on a county line is in both counties' files; the later copy is dropped
    (it must be the same edge: class, name, nodes and vertices, else the
    build fails). Returns (records read in all, kept Edges, TLIDs dropped as
    already read, in reading order)."""
    read_total = 0
    seen = {}
    kept = []
    repeated = []
    for read_count, edges in per_county:
        read_total += read_count
        for edge in edges:
            first = seen.get(edge.tlid)
            if first is None:
                seen[edge.tlid] = edge
                kept.append(edge)
                continue
            if not same_edge(first, edge):
                raise BuildError(f"TLID {edge.tlid} differs between two county files")
            repeated.append(edge.tlid)
    return read_total, kept, repeated


def merge_names(per_county):
    """TLID-to-names dicts from several feature names files, as one."""
    names = {}
    for table in per_county:
        for tlid, listed in table.items():
            names.setdefault(tlid, set()).update(listed)
    return names


def edges_from(dbf, shp, kept=KEPT_MTFCC):
    rows = list(read_dbf(dbf, ["TLID", "MTFCC", "FULLNAME", "TNIDF", "TNIDT"]))
    wanted = {i for i, row in enumerate(rows) if row["MTFCC"] in kept}
    result = []
    for index, parts in read_shp(shp, wanted):
        row = rows[index]
        vertices = [vertex for part in parts for vertex in part]
        if len(parts) != 1:
            raise BuildError(f"TLID {row['TLID']} has {len(parts)} parts")
        result.append(
            Edge(int(row["TLID"]), row["MTFCC"], row["FULLNAME"], int(row["TNIDF"]), int(row["TNIDT"]), vertices)
        )
    return len(rows), result


def alternate_names(dbf, tlids):
    """Every FULLNAME the feature names table lists for each of `tlids`."""
    names = {}
    for row in read_dbf(dbf, ["TLID", "FULLNAME"]):
        tlid = int(row["TLID"])
        if tlid in tlids and row["FULLNAME"]:
            names.setdefault(tlid, set()).add(row["FULLNAME"])
    return names


def with_alternates(edges, names):
    """`edges` with their alternate names from `names` (TLID to names)."""
    return [
        Edge(e.tlid, e.mtfcc, e.name, e.from_node, e.to_node, e.vertices, names.get(e.tlid, set()) - {e.name})
        for e in edges
    ]


def load_place(places_zip, name, state=STATE_FIPS):
    dbf = read_zip_member(places_zip, f"{PLACES_NAME}.dbf")
    shp = read_zip_member(places_zip, f"{PLACES_NAME}.shp")
    return place_from(dbf, shp, name, state)


def place_from(dbf, shp, name, state):
    """Returns (GEOID, rings) of the one place named `name` in `state`."""
    rows = list(read_dbf(dbf, ["STATEFP", "GEOID", "NAME"]))
    matches = [i for i, row in enumerate(rows) if row["NAME"] == name and row["STATEFP"] == state]
    if len(matches) != 1:
        raise BuildError(f"{len(matches)} places named {name!r} in state {state}")
    index = matches[0]
    for _, rings in read_shp(shp, {index}):
        return rows[index]["GEOID"], [ring[:-1] if ring[0] == ring[-1] else ring for ring in rings]
    raise BuildError(f"place record {index} has no shape")


def check_node_positions(edges):
    """A node's position must be the same in every kept edge that touches it
    (each edge's first vertex is its TNIDF, its last its TNIDT). An edge alone
    at its nodes has nothing to be checked against and always passes."""
    positions = {}
    for edge in edges:
        for node, vertex in ((edge.from_node, edge.vertices[0]), (edge.to_node, edge.vertices[-1])):
            seen = positions.setdefault(node, vertex)
            if seen != vertex:
                raise BuildError(f"node {node} is at {seen} and {vertex} (TLID {edge.tlid})")


def merge_chains(edges, key=lambda edge: edge.name, max_meters=None):
    """Joins edges through nodes touched by exactly two different edges of
    `edges` with the same `key` (by default FULLNAME). With `max_meters`
    each chain is then cut at edge boundaries, from its travel-order start,
    into blocks no longer than that (`split_pieces`). Returns Blocks,
    unsorted."""
    incident = {}
    for edge in edges:
        incident.setdefault(edge.from_node, []).append(edge)
        incident.setdefault(edge.to_node, []).append(edge)

    def joinable(node):
        touching = incident[node]
        return len(touching) == 2 and touching[0] is not touching[1] and key(touching[0]) == key(touching[1])

    def other(node, edge):
        first, second = incident[node]
        return second if first is edge else first

    def far_end(edge, node):
        return edge.to_node if edge.from_node == node else edge.from_node

    visited = set()
    blocks = []
    for seed in sorted(edges, key=lambda e: e.tlid):
        if seed.tlid in visited:
            continue
        # Walk backward from the seed's TNIDF to the chain's start.
        backward = []  # (edge, node it is entered from, travelling forward)
        node = seed.from_node
        closed = False
        while joinable(node):
            previous = other(node, seed if not backward else backward[-1][0])
            if previous is seed:
                closed = True
                break
            backward.append((previous, node))
            node = far_end(previous, node)
        forward = []
        if not closed:
            node = seed.to_node
            current = seed
            while joinable(node):
                following = other(node, current)
                if following is seed:
                    break
                forward.append(following)
                node = far_end(following, node)
                current = following
        else:
            # A ring: start at the seed's TNIDF and go round once.
            node = seed.to_node
            current = seed
            while True:
                following = other(node, current)
                if following is seed:
                    break
                forward.append(following)
                node = far_end(following, node)
                current = following

        ordered = []  # (edge, oriented vertices, node the edge starts at in travel order)
        for edge, exit_node in reversed(backward if not closed else []):
            # `exit_node` is where this edge meets the next one toward the seed.
            if edge.to_node == exit_node:
                ordered.append((edge, edge.vertices, edge.from_node))
            else:
                ordered.append((edge, edge.vertices[::-1], edge.to_node))
        ordered.append((seed, seed.vertices, seed.from_node))
        node = seed.to_node
        for edge in forward:
            if edge.from_node == node:
                ordered.append((edge, edge.vertices, edge.from_node))
            else:
                ordered.append((edge, edge.vertices[::-1], edge.to_node))
            node = far_end(edge, node)

        for previous, following in zip(ordered, ordered[1:]):
            if following[1][0] != previous[1][-1]:
                raise BuildError(f"chain through TLID {seed.tlid} does not connect")
        for edge, _, _ in ordered:
            if edge.tlid in visited:
                raise BuildError(f"TLID {edge.tlid} is in two chains")
            visited.add(edge.tlid)
        for piece in split_pieces(ordered, max_meters):
            joined = list(piece[0][1])
            for _, vertices, _ in piece[1:]:
                joined.extend(vertices[1:])
            last_edge, _, last_start = piece[-1]
            blocks.append(Block([edge for edge, _, _ in piece], joined, piece[0][2], far_end(last_edge, last_start)))
    return blocks


def split_pieces(ordered, max_meters):
    """`ordered` (a chain's edges in travel order) cut at edge boundaries so
    no piece's length (`app_length`) passes `max_meters`: a piece takes the
    next edge only while the joined length stays within it. An edge longer
    than `max_meters` is a piece of its own. Without `max_meters`, one piece."""
    if max_meters is None:
        return [ordered]
    pieces = []
    current = []
    vertices = []
    for item in ordered:
        candidate = vertices + item[1][1:] if current else list(item[1])
        if current and app_length(candidate) > max_meters:
            pieces.append(current)
            current, vertices = [item], list(item[1])
        else:
            current.append(item)
            vertices = candidate
    pieces.append(current)
    return pieces


def clip(blocks, boundary, area_code):
    """Blocks whose midpoint by length is inside `boundary`, tagged with the area."""
    kept = []
    for block in blocks:
        if boundary.contains(midpoint_by_length(block.vertices)):
            block.area = area_code
            kept.append(block)
    return kept


def assign_areas(blocks, boundaries, rest_area=None):
    """Each block goes to the first area whose boundary holds its midpoint
    by length, else to `rest_area` (a code) when given, else is dropped.
    `boundaries` is [(code, Boundary)] in area order. Returns the kept."""
    kept = []
    for block in blocks:
        middle = midpoint_by_length(block.vertices)
        block.area = next((code for code, boundary in boundaries if boundary.contains(middle)), rest_area)
        if block.area is not None:
            kept.append(block)
    return kept


# MARK: - Folding (#257)


def fold(blocks, fold_meters):
    """Joins every street block under `fold_meters` to a neighbour, then drops
    the ones left (see the module docstring). Returns (blocks, joined,
    dropped), where joined and dropped are lists of the shorter blocks' ids,
    with the area each was in."""
    by_id = {block.id: block for block in blocks}
    incident = {}
    for block in blocks:
        incident.setdefault(block.start_node, []).append(block.id)
        incident.setdefault(block.end_node, []).append(block.id)

    def is_short(block):
        return block.road_class == ROAD_CLASS_STREET and block.length < fold_meters

    def candidates(block):
        """(neighbour, shared node) for each end of `block` touched by
        exactly two kept blocks, the other a street of the same area."""
        found = []
        for node in (block.start_node, block.end_node):
            touching = incident[node]
            if len(touching) != 2 or block.id not in touching:
                continue
            other_id = touching[0] if touching[1] == block.id else touching[1]
            if other_id == block.id:
                continue  # a ring meeting itself
            other = by_id[other_id]
            if other.road_class == block.road_class and other.area == block.area:
                found.append((other, node))
        return found

    def oriented_from(block, node):
        """`block`'s vertices starting at `node`, and the node it ends at."""
        if block.start_node == node:
            return block.vertices, block.end_node
        return block.vertices[::-1], block.start_node

    joined = []
    queue = [block.id for block in blocks if is_short(block)]
    heapq.heapify(queue)
    while queue:
        block_id = heapq.heappop(queue)
        block = by_id.get(block_id)
        if block is None or not is_short(block):
            continue
        options = candidates(block)
        if not options:
            continue
        neighbour, node = max(options, key=lambda option: (option[0].length, -option[0].id))
        if (block.length, -block.id) > (neighbour.length, -neighbour.id):
            survivor, absorbed = block, neighbour
        else:
            survivor, absorbed = neighbour, block
        added, far = oriented_from(absorbed, node)
        if survivor.end_node == node:
            survivor.vertices = survivor.vertices + added[1:]
            survivor.end_node = far
        else:
            survivor.vertices = added[::-1][:-1] + survivor.vertices
            survivor.start_node = far
        survivor.edges = sorted(survivor.edges + absorbed.edges, key=lambda e: e.tlid)
        survivor.length = app_length(survivor.vertices)
        incident[node] = []
        touching = incident[far]
        touching[touching.index(absorbed.id)] = survivor.id
        del by_id[absorbed.id]
        joined.append((absorbed.id, absorbed.area))
        if is_short(survivor):
            heapq.heappush(queue, survivor.id)
    dropped = [(block.id, block.area) for block in by_id.values() if is_short(block)]
    kept = [block for block in by_id.values() if not is_short(block)]
    return kept, joined, dropped


# MARK: - Freeway routes


def route_ids_for(names, routes):
    """The ids of the `routes` entries listing one of `names`, table order."""
    return [route_id for route_id, _, listed in routes if names.intersection(listed)]


def freeway_key(routes):
    """A freeway edge's merge key: its FULLNAME and the routes it matches."""
    return lambda edge: (edge.name, frozenset(route_ids_for(edge.names, routes)))


NUMBERED_PREFIXES = ("I- ", "I-", "US Hwy ", "State Rte ")


def is_numbered_route(name):
    """An Interstate, US Highway or State Route name ("I- 80", "I-80 Hov",
    "US Hwy 101", "State Rte 4"): the names a route table must account for."""
    for prefix in NUMBERED_PREFIXES:
        if name.startswith(prefix) and name[len(prefix):][:1].isdigit():
            return True
    return False


def unrouted_chains(freeways, routes):
    """#252 E1. Freeway chains (merged as freeways, before the length cap)
    that match no `routes` entry. Each is returned for building as a street;
    one carrying a numbered route name (`is_numbered_route`) fails the build
    instead, since that route is missing from the table."""
    found = []
    for chain in merge_chains(freeways, freeway_key(routes)):
        names = set().union(*(edge.names for edge in chain.edges))
        if route_ids_for(names, routes):
            continue
        numbered = sorted(name for name in names if is_numbered_route(name))
        if numbered:
            raise BuildError(
                f"freeway chain {chain.id} carries {numbered}, which no route in the table lists; "
                f"its names are {sorted(names)}"
            )
        found.append(chain)
    return sorted(found, key=lambda chain: chain.id)


def as_streets(edges):
    return [
        Edge(e.tlid, e.mtfcc, e.name, e.from_node, e.to_node, e.vertices, e.alternates, as_street=True)
        for e in edges
    ]


def assign_routes(blocks, routes):
    """Sets `route` on every freeway block to the first `routes` entry listing
    one of its names. Returns [(block id, matched ids, winner)] for blocks
    that matched more than one entry. Fails on a block that matches none."""
    two_routes = []
    for block in blocks:
        if block.road_class != ROAD_CLASS_FREEWAY:
            continue
        names = set().union(*(edge.names for edge in block.edges))
        matched = route_ids_for(names, routes)
        if not matched:
            raise BuildError(f"freeway block {block.id} has no route in the table; its names are {sorted(names)}")
        block.route = matched[0]
        if len(matched) > 1:
            two_routes.append((block.id, matched, matched[0]))
    return two_routes


# MARK: - Writing


def validate(blocks):
    for block in blocks:
        if block.id > UINT32_MAX or block.id < 0:
            raise BuildError(f"block id {block.id} does not fit a UInt32")
        if len(block.vertices) < 2:
            raise BuildError(f"block {block.id} has {len(block.vertices)} vertices")
        if len(block.vertices) > MAX_VERTICES:
            raise BuildError(f"block {block.id} has {len(block.vertices)} vertices, over {MAX_VERTICES}")


def encode(blocks, region_id, area_codes, routes=None):
    """Returns (file bytes, stamp). `blocks` must already be validated.
    With `routes` (the route table; each freeway block's `route` set) the
    file is format 3 with a route section, else format 2."""
    blocks = sorted(blocks, key=lambda b: b.id)
    ids = [b.id for b in blocks]
    if len(set(ids)) != len(ids):
        raise BuildError("duplicate block ids")
    body = bytearray()
    for block in blocks:
        body += struct.pack("<IBBH", block.id, block.area, block.road_class, len(block.vertices))
        for lon, lat in block.vertices:
            body += struct.pack("<ff", lon, lat)
    version = FORMAT_VERSION
    if routes is not None:
        version = FORMAT_VERSION_ROUTES
        names = {route_id: name for route_id, name, _ in routes}
        members = {}
        for block in blocks:
            if block.route is not None:
                members.setdefault(block.route, []).append(block.id)
        body += struct.pack("<H", len(members))
        for route_id in sorted(members):
            name = names[route_id].encode("utf-8")
            if route_id > 0xFFFF or len(name) > 0xFF:
                raise BuildError(f"route {route_id} {names[route_id]!r} does not fit the route section")
            body += struct.pack("<HB", route_id, len(name)) + name
            body += struct.pack(f"<I{len(members[route_id])}I", len(members[route_id]), *members[route_id])
    digest = hashlib.sha256(bytes(body)).digest()
    stamp = struct.unpack("<I", digest[:4])[0]
    header = bytearray(MAGIC)
    header += struct.pack("<HIHIB", version, stamp, region_id, len(blocks), len(area_codes))
    for code in area_codes:
        header += struct.pack("<BI", code, sum(1 for b in blocks if b.area == code))
    return bytes(header + body), stamp


class Built:
    """What `build_region` made: the file and what the report prints."""

    def __init__(self, **fields):
        self.__dict__.update(fields)


def build_region(
    edges, places, region_id=REGION_ID, areas=AREAS, rest_area=None, routes=None, fold_meters=None,
    freeway_max_meters=FREEWAY_BLOCK_MAX_METERS,
):
    """`places` maps an area's name to its rings. Without `rest_area` blocks
    outside every area are dropped; without `routes` freeway edges fail the
    build and the file is format 2; without `fold_meters` nothing folds.
    Freeway chains are cut at `freeway_max_meters` (streets never are)."""
    check_node_positions(edges)
    streets = [e for e in edges if e.road_class == ROAD_CLASS_STREET]
    freeways = [e for e in edges if e.road_class == ROAD_CLASS_FREEWAY]
    if freeways and routes is None:
        raise BuildError(f"{len(freeways)} freeway edges and no route table")
    unrouted = unrouted_chains(freeways, routes) if freeways else []
    if unrouted:
        moved = {edge.tlid for chain in unrouted for edge in chain.edges}
        streets = streets + as_streets(e for e in freeways if e.tlid in moved)
        freeways = [e for e in freeways if e.tlid not in moved]
    chains = merge_chains(streets)
    freeway_chains = merge_chains(freeways, freeway_key(routes), freeway_max_meters) if freeways else []
    boundaries = [(code, Boundary(places[name])) for code, name in areas]
    rest_code = rest_area[0] if rest_area else None
    merged = chains + freeway_chains
    kept = assign_areas(merged, boundaries, rest_code)
    outside = [b for b in merged if b.area is None]
    unfolded = sorted(kept, key=lambda b: b.id)
    by_id = {b.id: b for b in unfolded}
    lengths = [(b.area, b.road_class, b.length) for b in unfolded]
    joined, dropped = [], []
    if fold_meters:
        kept, joined, dropped = fold(kept, fold_meters)
    # Folding grows a block in place, so a dropped id's block holds every
    # edge folded into it before it was dropped.
    dropped_edges = [(block_id, [e.tlid for e in by_id[block_id].edges]) for block_id, _ in dropped]
    check_every_edge_once(edges, kept, dropped_edges, outside)
    validate(kept)
    two_routes = assign_routes(kept, routes) if routes is not None else []
    area_codes = [code for code, _ in areas] + ([rest_code] if rest_area else [])
    data, stamp = encode(kept, region_id, area_codes, routes)
    return Built(
        data=data,
        stamp=stamp,
        blocks=sorted(kept, key=lambda b: b.id),
        chains=chains,
        freeway_chains=freeway_chains,
        unrouted=unrouted,
        lengths_before_fold=lengths,
        joined=joined,
        dropped=dropped,
        dropped_edges=dropped_edges,
        outside=outside,
        two_routes=two_routes,
    )


def check_every_edge_once(edges, blocks, dropped_edges, outside):
    """#252 AC 3 as reworded by its eng review: every kept edge is in exactly
    one written block, or in a block folding dropped, or (in a build with no
    rest area) in a block outside every area; never in two."""
    expected = sorted(e.tlid for e in edges)
    if len(set(expected)) != len(expected):
        raise BuildError("an edge was read twice")
    found = [e.tlid for b in blocks for e in b.edges]
    found += [tlid for _, tlids in dropped_edges for tlid in tlids]
    found += [e.tlid for b in outside for e in b.edges]
    if sorted(found) != expected:
        raise BuildError(f"{len(found)} edges in blocks and dropped lists, {len(expected)} read")


def build(edges, places, region_id=REGION_ID, areas=AREAS, **options):
    """`build_region` as (bytes, stamp, blocks, street chains)."""
    built = build_region(edges, places, region_id, areas, **options)
    return built.data, built.stamp, built.blocks, built.chains


def edge_level_count(edges, boundary):
    """The spec's original reading, for comparison only: clip edges by their
    own midpoint first, then merge what is left. Returns the block count."""
    inside = [edge for edge in edges if boundary.contains(midpoint_by_length(edge.vertices))]
    return len(inside), len(merge_chains(inside))


# MARK: - Download and main


def cached(url, name):
    os.makedirs(CACHE_DIR, exist_ok=True)
    path = os.path.join(CACHE_DIR, name)
    if not os.path.exists(path):
        print(f"downloading {url}", file=sys.stderr)
        partial = path + ".partial"
        with urllib.request.urlopen(url, timeout=600) as response, open(partial, "wb") as handle:
            while True:
                chunk = response.read(1 << 20)
                if not chunk:
                    break
                handle.write(chunk)
        os.replace(partial, path)
    return path


def directions_path(output):
    """The sidecar's path for a street file's: `x-streets.bin` has
    `x-directions.bin` beside it, any other `x.bin` `x-directions.bin`."""
    stem = os.path.splitext(output)[0]
    return stem.removesuffix("-streets") + "-directions.bin"


def write_details(path, blocks):
    with open(path, "w", encoding="utf-8") as handle:
        handle.write("id\tarea\tclass\troute\ttlids\tmtfcc\tnames\tmid_lat\tmid_lon\tvertices\tmeters\n")
        for block in blocks:
            lon, lat = midpoint_by_length(block.vertices)
            names = sorted({edge.name for edge in block.edges})
            handle.write(
                f"{block.id}\t{block.area}\t{block.road_class}\t{block.route if block.route is not None else ''}\t"
                f"{','.join(str(e.tlid) for e in block.edges)}\t"
                f"{','.join(sorted({e.mtfcc for e in block.edges}))}\t{'|'.join(names)}\t"
                f"{lat:.6f}\t{lon:.6f}\t{len(block.vertices)}\t{block.length:.1f}\n"
            )


def length_histogram(lengths, upper, step):
    """Counts of `lengths` in [0, step), [step, 2 step), ... below `upper`."""
    counts = [0] * int(upper // step)
    for length in lengths:
        if length < upper:
            counts[int(length // step)] += 1
    return counts


def print_report(built, edges, read_count, areas, rest_area, routes, fold_meters):
    blocks = built.blocks
    area_names = dict(areas + ([rest_area] if rest_area else []))
    classes = {ROAD_CLASS_STREET: "street", ROAD_CLASS_FREEWAY: "freeway"}
    print(f"edges read: {read_count}")
    by_mtfcc = {}
    for edge in edges:
        by_mtfcc[edge.mtfcc] = by_mtfcc.get(edge.mtfcc, 0) + 1
    print("edges kept by MTFCC: " + ", ".join(f"{k} {v}" for k, v in sorted(by_mtfcc.items())))
    print(f"unrouted freeway chains built as streets (#252 E1): {len(built.unrouted)}, "
          f"{sum(len(c.edges) for c in built.unrouted)} edges, "
          f"{sum(polyline_length(c.vertices) for c in built.unrouted) / 1000:.3f} km")
    for chain in built.unrouted:
        names = sorted(set().union(*(e.names for e in chain.edges)))
        print(f"  chain {chain.id}: {len(chain.edges)} edges, {polyline_length(chain.vertices) / 1000:.3f} km, names {names}")
    streets = sum(1 for e in edges if e.mtfcc in STREET_MTFCC) + sum(len(c.edges) for c in built.unrouted)
    print(f"street chains after merge: {len(built.chains)} ({streets - len(built.chains)} edges merged away)")
    print(f"freeway chains after merge: {len(built.freeway_chains)}")

    print(f"street blocks under 40 m before folding, by 2 m (area code: counts from [0, 2) to [38, 40)):")
    for code in sorted(area_names):
        under = [length for area, road, length in built.lengths_before_fold if area == code and road == 0]
        histogram = length_histogram(under, 40, 2)
        print(f"  {area_names[code]} ({code}): {sum(histogram)} under 40 m, "
              f"{sum(1 for length in under if length < fold_meters)} under {fold_meters:g} m: {histogram}")
    for code in sorted(area_names):
        joined = sum(1 for _, area in built.joined if area == code)
        dropped = sum(1 for _, area in built.dropped if area == code)
        print(f"folding at {fold_meters:g} m, {area_names[code]} ({code}): {joined} joined, {dropped} dropped")
    print(f"folding at {fold_meters:g} m, total: {len(built.joined)} joined, {len(built.dropped)} dropped")
    in_blocks = sum(len(b.edges) for b in blocks)
    in_dropped = sum(len(tlids) for _, tlids in built.dropped_edges)
    in_outside = sum(len(b.edges) for b in built.outside)
    print(f"kept edges: {len(edges)}; in written blocks {in_blocks}, in dropped blocks {in_dropped}, "
          f"outside every area {in_outside}; each exactly once: {in_blocks + in_dropped + in_outside == len(edges)}")

    print(f"blocks written: {len(blocks)}")
    for code in sorted(area_names):
        for road in sorted(classes):
            count = sum(1 for b in blocks if b.area == code and b.road_class == road)
            print(f"  {area_names[code]} ({code}) {classes[road]}: {count}")
    by_class = {}
    for block in blocks:
        key = "+".join(sorted({e.mtfcc for e in block.edges}))
        by_class[key] = by_class.get(key, 0) + 1
    print("blocks by MTFCC: " + ", ".join(f"{k} {v}" for k, v in sorted(by_class.items())))
    short = [b.id for b in blocks if b.road_class == ROAD_CLASS_STREET and b.length < fold_meters]
    print(f"street blocks under {fold_meters:g} m written: {len(short)}")
    print(f"unnamed blocks: {sum(1 for b in blocks if all(not e.name for e in b.edges))}")

    names = {route_id: name for route_id, name, _ in routes}
    print("routes (id, name, blocks, km, of which in each area):")
    for route_id, _, _ in sorted(routes):
        members = [b for b in blocks if b.route == route_id]
        if not members:
            print(f"  {route_id} {names[route_id]}: no blocks")
            continue
        per_area = ", ".join(
            f"{code} {sum(1 for b in members if b.area == code)}" for code in sorted(area_names)
        )
        print(f"  {route_id} {names[route_id]}: {len(members)} blocks, "
              f"{sum(polyline_length(b.vertices) for b in members) / 1000:.3f} km ({per_area})")
    freeway_blocks = [b for b in blocks if b.road_class == ROAD_CLASS_FREEWAY]
    print(f"freeway blocks: {len(freeway_blocks)}, in a route: {sum(1 for b in freeway_blocks if b.route is not None)}, "
          f"{sum(polyline_length(b.vertices) for b in freeway_blocks) / 1000:.3f} km")
    lengths = sorted(b.length for b in freeway_blocks)
    if lengths:
        print(f"freeway block lengths (m): min {lengths[0]:.1f}, median {lengths[len(lengths) // 2]:.1f}, "
              f"90th percentile {lengths[int(len(lengths) * 0.9)]:.1f}, max {lengths[-1]:.1f}")
        over = sorted((b for b in freeway_blocks if b.length > FREEWAY_BLOCK_MAX_METERS), key=lambda b: -b.length)
        print(f"freeway blocks over {FREEWAY_BLOCK_MAX_METERS:g} m (one edge each): {len(over)}, "
              f"all single edges: {all(len(b.edges) == 1 for b in over)}")
        for block in over[:5]:
            print(f"  block {block.id}: {block.length:.1f} m, route {block.route}, area {block.area}")
    print(f"blocks matching two or more routes: {len(built.two_routes)}")
    for block_id, matched, winner in built.two_routes:
        print(f"  block {block_id}: routes {matched}, in {winner}")


def write_dropped(path, built):
    """One row per block folding dropped: its id, area and every TLID in it."""
    areas = dict(built.dropped)
    with open(path, "w", encoding="utf-8") as handle:
        handle.write("id\tarea\ttlids\n")
        for block_id, tlids in built.dropped_edges:
            handle.write(f"{block_id}\t{areas[block_id]}\t{','.join(str(t) for t in tlids)}\n")


def main(argv):
    parser = argparse.ArgumentParser(description="Build a region's street file from TIGER/Line.")
    parser.add_argument("output", nargs="?", help="where to write the street file "
                        "(default: the region's file under BodegasNYC/Resources)")
    parser.add_argument("--region", choices=sorted(REGIONS), default="la", help="which region to build (default la)")
    parser.add_argument("--details", help="also write one TSV row per block to this path")
    parser.add_argument("--dropped", help="also write one TSV row per block folding dropped, with its TLIDs")
    options = parser.parse_args(argv)
    region = REGIONS[options.region]
    details = options.details
    output = os.path.abspath(options.output or os.path.join(RESOURCES, region.output))

    places_zip = cached(PLACES_URL, f"{PLACES_NAME}.zip")
    per_county = []
    names_per_county = []
    for county in region.counties:
        edges_url = f"{BASE_URL}/EDGES/{edges_name(county)}.zip"
        featnames_url = f"{BASE_URL}/FEATNAMES/{featnames_name(county)}.zip"
        edges_zip = cached(edges_url, f"{edges_name(county)}.zip")
        featnames_zip = cached(featnames_url, f"{featnames_name(county)}.zip")
        print(f"TIGER/Line {TIGER_YEAR}: {edges_url}")
        print(f"TIGER/Line {TIGER_YEAR}: {featnames_url}")
        if county == region.counties[0]:
            fields = dbf_fields(read_zip_member(edges_zip, f"{edges_name(county)}.dbf")[:8192])
            print(f"edges fields: {', '.join(fields)}")
        read_count, county_edges = load_edges(edges_zip, COUNTY_MTFCC, county)
        freeway_tlids = {e.tlid for e in county_edges if e.road_class == ROAD_CLASS_FREEWAY}
        featnames = read_zip_member(featnames_zip, f"{featnames_name(county)}.dbf")
        names_per_county.append(alternate_names(featnames, freeway_tlids))
        per_county.append((read_count, county_edges))
        print(f"county {STATE_FIPS}{county}: {read_count} edges read, {len(county_edges)} kept")
    print(f"TIGER/Line {TIGER_YEAR}: {PLACES_URL}")
    read_count, edges, repeated = combine_counties(per_county)
    print(f"region {region.key} (id {region.region_id}), counties {', '.join(region.counties)}: "
          f"{len(repeated)} kept edges already read from an earlier county file, dropped; {len(edges)} kept edges")
    edges = with_alternates(edges, merge_names(names_per_county))
    places = {}
    for code, name in region.areas:
        geoid, rings = load_place(places_zip, name)
        places[name] = rings
        print(f"area {code} {name}: place GEOID {geoid}, {len(rings)} ring(s), {sum(len(r) for r in rings)} vertices")
    print(f"area {region.rest_area[0]} {region.rest_area[1]}: every other kept block")

    built = build_region(
        edges, places, region.region_id, region.areas, rest_area=region.rest_area, routes=region.routes,
        fold_meters=FOLD_METERS,
    )
    print_report(built, edges, read_count, region.areas, region.rest_area, region.routes, FOLD_METERS)
    lons = [struct.unpack("<f", struct.pack("<f", v[0]))[0] for b in built.blocks for v in b.vertices]
    lats = [struct.unpack("<f", struct.pack("<f", v[1]))[0] for b in built.blocks for v in b.vertices]
    print(f"vertices: {len(lons)}")
    print(f"bounding box: lon {min(lons):.6f} to {max(lons):.6f}, lat {min(lats):.6f} to {max(lats):.6f}")
    print(f"dataset stamp: {built.stamp} (0x{built.stamp:08x})")

    os.makedirs(os.path.dirname(output), exist_ok=True)
    with open(output, "wb") as handle:
        handle.write(built.data)
    print(f"wrote {output} ({len(built.data)} bytes)")
    directions = freeway_directions.region_directions(region.region_id, built.blocks)
    freeway_directions.print_report(directions, {route_id: name for route_id, name, _ in region.routes})
    sidecar = freeway_directions.encode(region.region_id, built.stamp, directions)
    with open(directions_path(output), "wb") as handle:
        handle.write(sidecar)
    print(f"wrote {directions_path(output)} ({len(sidecar)} bytes)")
    if details:
        write_details(details, built.blocks)
        print(f"wrote {details}")
    if options.dropped:
        write_dropped(options.dropped, built)
        print(f"wrote {options.dropped}")


if __name__ == "__main__":
    try:
        main(sys.argv[1:])
    except BuildError as error:
        print(f"error: {error}", file=sys.stderr)
        sys.exit(1)
