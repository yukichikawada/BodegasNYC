#!/usr/bin/env python3
"""Build a region's street file (format 2) from Census TIGER/Line (#249).

Stage 1 builds one region: region 2 (Los Angeles County), whose only area is
the city of Lancaster, California (area code 1), written to
BodegasNYC/Resources/la-county-streets.bin.

Usage (from the repo root; Python 3 standard library only):

    python3 scripts/build-region-streets.py [output_path] [--details path.tsv]

`--details` also writes one tab-separated row per block written (id, area,
TLIDs, MTFCCs, names, midpoint, vertex count, length) for QA; it is never
bundled.

Inputs, TIGER/Line vintage 2026 (TIGER_YEAR below; published 2026-09-24),
downloaded once into build/region-streets-cache/ (gitignored) and read from
the zip files as they are; nothing is extracted:

    https://www2.census.gov/geo/tiger/TIGER2026/EDGES/tl_2026_06037_edges.zip
        All Lines (edges), Los Angeles County, state 06, county 037.
        Fields used: TLID, MTFCC, FULLNAME, TNIDF, TNIDT (all present in
        the 2026 file, with TFIDL, TFIDR, SMID, address and flag fields).
    https://www2.census.gov/geo/tiger/TIGER2026/PLACE/tl_2026_06_place.zip
        Places, California. The city is looked up by NAME and STATEFP and
        must match exactly one record (Lancaster: GEOID 0640130).

Both are NAD83 longitude/latitude (EPSG:4269); they are written as they are,
without a datum shift to WGS84 (about 1 m in California, under the
matcher's 30 m radius).

Rules (spec #249 PR 2 item 1, as amended by the eng review):
- Keeps edges whose MTFCC is S1200 (secondary road) or S1400 (local street).
  Every other edge is dropped: S1100 freeways, S1500 4WD trails, S1630
  ramps, S1640 service drives, S1710-S1780 walkways, alleys, private and
  service roads and parking lots, and every non-road edge (hydro, rail,
  boundaries).
- Chain merge: two kept edges join when they meet at a node (TNIDF/TNIDT)
  touched by exactly two kept edges, the two are different edges, and their
  FULLNAME is equal (two blank names are equal). Merging runs over every
  kept edge in the county, before the boundary. A chain's id is its lowest
  TLID; its vertices run in travel order, in the direction of that lowest
  TLID's own edge (TNIDF to TNIDT), with each shared node written once. A
  closed chain (every node joinable) starts at its lowest TLID's TNIDF.
- Boundary (eng A7): a whole block is kept when the point halfway along its
  polyline, by length, is inside the place's polygon (even-odd over every
  ring; a point exactly on a ring counts as inside). A street crossing the
  boundary is never cut.
- Fails when an id is above UInt32.max, a block has fewer than 2 vertices or
  more than 65,535, a kept edge has more than one part, or two kept edges
  disagree on the position of a node they share (an edge alone at its nodes
  has nothing to be checked against).
- Blocks are written sorted by id.

File layout (format 2), little-endian:
    header:  b"MBRS", UInt16 format version (2), UInt32 dataset stamp,
             UInt16 region id, UInt32 segment count, UInt8 area count,
             area count x (UInt8 area code, UInt32 block count)
    segment: UInt32 id, UInt8 area code, UInt8 road class (0 = street),
             UInt16 vertex count, vertex count x (Float32 lon, Float32 lat)

Dataset stamp (eng A6): SHA-256 over the segment section (every byte after
the header, to the end of the file); the stamp is the digest's first 4 bytes
read as a little-endian UInt32. Written little-endian like every header
field, so the file's bytes 6..<10 are exactly the digest's bytes 0..<4.
Any change to any segment byte changes the stamp, which makes the app rebuild
that region's walked-block cache once. The Census vintage is recorded here
only, not in the file.
"""

import argparse
import hashlib
import math
import os
import struct
import sys
import urllib.request
import zipfile

TIGER_YEAR = 2026
STATE_FIPS = "06"
COUNTY_FIPS = "037"
BASE_URL = f"https://www2.census.gov/geo/tiger/TIGER{TIGER_YEAR}"
EDGES_NAME = f"tl_{TIGER_YEAR}_{STATE_FIPS}{COUNTY_FIPS}_edges"
PLACES_NAME = f"tl_{TIGER_YEAR}_{STATE_FIPS}_place"
EDGES_URL = f"{BASE_URL}/EDGES/{EDGES_NAME}.zip"
PLACES_URL = f"{BASE_URL}/PLACE/{PLACES_NAME}.zip"

FORMAT_VERSION = 2
MAGIC = b"MBRS"
REGION_ID = 2
# (area code, place NAME) in the order the header lists them.
AREAS = [(1, "Lancaster")]
ROAD_CLASS_STREET = 0
KEPT_MTFCC = frozenset({"S1200", "S1400"})
UINT32_MAX = 0xFFFFFFFF
MAX_VERTICES = 0xFFFF

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
CACHE_DIR = os.path.join(ROOT, "build", "region-streets-cache")
DEFAULT_OUTPUT = os.path.join(ROOT, "BodegasNYC", "Resources", "la-county-streets.bin")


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
    __slots__ = ("tlid", "mtfcc", "name", "from_node", "to_node", "vertices")

    def __init__(self, tlid, mtfcc, name, from_node, to_node, vertices):
        self.tlid = tlid
        self.mtfcc = mtfcc
        self.name = name
        self.from_node = from_node
        self.to_node = to_node
        self.vertices = vertices


class Block:
    __slots__ = ("id", "edges", "vertices", "area")

    def __init__(self, edges, vertices):
        self.id = min(edge.tlid for edge in edges)
        self.edges = edges
        self.vertices = vertices
        self.area = None


def load_edges(edges_zip):
    """Reads the county's edges; returns (records read, kept Edges)."""
    dbf = read_zip_member(edges_zip, f"{EDGES_NAME}.dbf")
    shp = read_zip_member(edges_zip, f"{EDGES_NAME}.shp")
    return edges_from(dbf, shp)


def edges_from(dbf, shp):
    rows = list(read_dbf(dbf, ["TLID", "MTFCC", "FULLNAME", "TNIDF", "TNIDT"]))
    wanted = {i for i, row in enumerate(rows) if row["MTFCC"] in KEPT_MTFCC}
    kept = []
    for index, parts in read_shp(shp, wanted):
        row = rows[index]
        vertices = [vertex for part in parts for vertex in part]
        if len(parts) != 1:
            raise BuildError(f"TLID {row['TLID']} has {len(parts)} parts")
        kept.append(
            Edge(int(row["TLID"]), row["MTFCC"], row["FULLNAME"], int(row["TNIDF"]), int(row["TNIDT"]), vertices)
        )
    return len(rows), kept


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


def merge_chains(edges):
    """Joins edges through nodes touched by exactly two different kept edges
    with the same FULLNAME. Returns Blocks, unsorted."""
    incident = {}
    for edge in edges:
        incident.setdefault(edge.from_node, []).append(edge)
        incident.setdefault(edge.to_node, []).append(edge)

    def joinable(node):
        touching = incident[node]
        return len(touching) == 2 and touching[0] is not touching[1] and touching[0].name == touching[1].name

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

        ordered = []  # (edge, oriented vertices)
        for edge, exit_node in reversed(backward if not closed else []):
            # `exit_node` is where this edge meets the next one toward the seed.
            vertices = edge.vertices if edge.to_node == exit_node else edge.vertices[::-1]
            ordered.append((edge, vertices))
        ordered.append((seed, seed.vertices))
        node = seed.to_node
        for edge in forward:
            vertices = edge.vertices if edge.from_node == node else edge.vertices[::-1]
            node = far_end(edge, node)
            ordered.append((edge, vertices))

        joined = list(ordered[0][1])
        for _, vertices in ordered[1:]:
            if vertices[0] != joined[-1]:
                raise BuildError(f"chain through TLID {seed.tlid} does not connect")
            joined.extend(vertices[1:])
        chain = [edge for edge, _ in ordered]
        for edge in chain:
            if edge.tlid in visited:
                raise BuildError(f"TLID {edge.tlid} is in two chains")
            visited.add(edge.tlid)
        blocks.append(Block(chain, joined))
    return blocks


def clip(blocks, boundary, area_code):
    """Blocks whose midpoint by length is inside `boundary`, tagged with the area."""
    kept = []
    for block in blocks:
        if boundary.contains(midpoint_by_length(block.vertices)):
            block.area = area_code
            kept.append(block)
    return kept


def validate(blocks):
    for block in blocks:
        if block.id > UINT32_MAX or block.id < 0:
            raise BuildError(f"block id {block.id} does not fit a UInt32")
        if len(block.vertices) < 2:
            raise BuildError(f"block {block.id} has {len(block.vertices)} vertices")
        if len(block.vertices) > MAX_VERTICES:
            raise BuildError(f"block {block.id} has {len(block.vertices)} vertices, over {MAX_VERTICES}")


def encode(blocks, region_id, area_codes):
    """Returns (file bytes, stamp). `blocks` must already be validated."""
    blocks = sorted(blocks, key=lambda b: b.id)
    ids = [b.id for b in blocks]
    if len(set(ids)) != len(ids):
        raise BuildError("duplicate block ids")
    segments = bytearray()
    for block in blocks:
        segments += struct.pack("<IBBH", block.id, block.area, ROAD_CLASS_STREET, len(block.vertices))
        for lon, lat in block.vertices:
            segments += struct.pack("<ff", lon, lat)
    digest = hashlib.sha256(bytes(segments)).digest()
    stamp = struct.unpack("<I", digest[:4])[0]
    header = bytearray(MAGIC)
    header += struct.pack("<HIHIB", FORMAT_VERSION, stamp, region_id, len(blocks), len(area_codes))
    for code in area_codes:
        header += struct.pack("<BI", code, sum(1 for b in blocks if b.area == code))
    return bytes(header + segments), stamp


def build(edges, places, region_id=REGION_ID, areas=AREAS):
    """`places` maps an area's name to its rings. Returns (bytes, stamp, blocks, chains)."""
    check_node_positions(edges)
    chains = merge_chains(edges)
    written = []
    for code, name in areas:
        written += clip(chains, Boundary(places[name]), code)
    validate(written)
    data, stamp = encode(written, region_id, [code for code, _ in areas])
    return data, stamp, sorted(written, key=lambda b: b.id), chains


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


def write_details(path, blocks):
    with open(path, "w", encoding="utf-8") as handle:
        handle.write("id\tarea\ttlids\tmtfcc\tnames\tmid_lat\tmid_lon\tvertices\tmeters\n")
        for block in blocks:
            lon, lat = midpoint_by_length(block.vertices)
            names = sorted({edge.name for edge in block.edges})
            handle.write(
                f"{block.id}\t{block.area}\t{','.join(str(e.tlid) for e in block.edges)}\t"
                f"{','.join(sorted({e.mtfcc for e in block.edges}))}\t{'|'.join(names)}\t"
                f"{lat:.6f}\t{lon:.6f}\t{len(block.vertices)}\t{polyline_length(block.vertices):.1f}\n"
            )


def main(argv):
    parser = argparse.ArgumentParser(description="Build a region's street file from TIGER/Line.")
    parser.add_argument("output", nargs="?", default=DEFAULT_OUTPUT, help="where to write the street file")
    parser.add_argument("--details", help="also write one TSV row per block to this path")
    options = parser.parse_args(argv)
    details = options.details
    output = os.path.abspath(options.output)

    edges_zip = cached(EDGES_URL, f"{EDGES_NAME}.zip")
    places_zip = cached(PLACES_URL, f"{PLACES_NAME}.zip")
    fields = dbf_fields(read_zip_member(edges_zip, f"{EDGES_NAME}.dbf")[:8192])
    print(f"TIGER/Line {TIGER_YEAR}: {EDGES_URL}")
    print(f"TIGER/Line {TIGER_YEAR}: {PLACES_URL}")
    print(f"edges fields: {', '.join(fields)}")

    read_count, edges = load_edges(edges_zip)
    places = {}
    for code, name in AREAS:
        geoid, rings = load_place(places_zip, name)
        places[name] = rings
        print(f"area {code} {name}: place GEOID {geoid}, {len(rings)} ring(s), {sum(len(r) for r in rings)} vertices")

    data, stamp, blocks, chains = build(edges, places)
    edges_in_blocks = sum(len(b.edges) for b in blocks)
    lons = [struct.unpack("<f", struct.pack("<f", v[0]))[0] for b in blocks for v in b.vertices]
    lats = [struct.unpack("<f", struct.pack("<f", v[1]))[0] for b in blocks for v in b.vertices]

    print(f"edges read: {read_count}")
    print(f"edges kept (MTFCC {', '.join(sorted(KEPT_MTFCC))}): {len(edges)}")
    print(f"county chains after merge: {len(chains)} ({len(edges) - len(chains)} edges merged away)")
    print(f"blocks written: {len(blocks)} from {edges_in_blocks} edges ({edges_in_blocks - len(blocks)} merged away)")
    for code, name in AREAS:
        print(f"  {name} ({code}): {sum(1 for b in blocks if b.area == code)}")
    by_class = {}
    for block in blocks:
        key = "+".join(sorted({e.mtfcc for e in block.edges}))
        by_class[key] = by_class.get(key, 0) + 1
    print("blocks by MTFCC: " + ", ".join(f"{k} {v}" for k, v in sorted(by_class.items())))
    print(f"unnamed blocks: {sum(1 for b in blocks if all(not e.name for e in b.edges))}")
    print(f"vertices: {len(lons)}")
    print(f"bounding box: lon {min(lons):.6f} to {max(lons):.6f}, lat {min(lats):.6f} to {max(lats):.6f}")
    for code, name in AREAS:
        inside, merged = edge_level_count(edges, Boundary(places[name]))
        print(f"edge-level reading (clip edges, then merge), {name}: {inside} edges, {merged} blocks")
    print(f"dataset stamp: {stamp} (0x{stamp:08x})")

    os.makedirs(os.path.dirname(output), exist_ok=True)
    with open(output, "wb") as handle:
        handle.write(data)
    print(f"wrote {output} ({len(data)} bytes)")
    if details:
        write_details(details, blocks)
        print(f"wrote {details}")


if __name__ == "__main__":
    try:
        main(sys.argv[1:])
    except BuildError as error:
        print(f"error: {error}", file=sys.stderr)
        sys.exit(1)
