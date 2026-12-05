#!/usr/bin/env python3
"""Tests for scripts/build-region-streets.py (#249 PR 0, #251 PR A).

Run from the repo root (Python 3 standard library only):

    python3 -m unittest discover -s scripts -p 'test_*.py' -v

The recorded sample lives in BodegasNYCTests/Fixtures/tiger-sample/ (see
tiger-sample.md there). It was cut from the TIGER/Line 2026 files the build
script caches, by:

    python3 scripts/test_build_region_streets.py --record

which needs build/region-streets-cache/ filled by one run of the build
script. Synthetic cases (ids, rings, exact boundaries) are built in memory.
"""

import hashlib
import importlib.util
import os
import struct
import subprocess
import sys
import unittest

# Run in a child process: loads this file by path, prints hash("bodega") and
# the recorded sample's built bytes as hex.
CHILD_BUILD = """
import importlib.util, sys
spec = importlib.util.spec_from_file_location("sample_tests", sys.argv[1])
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)
print(hash("bodega"), module.build_sample()[0].hex())
"""

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.join(HERE, "..")
FIXTURES = os.path.join(ROOT, "BodegasNYCTests", "Fixtures", "tiger-sample")

_spec = importlib.util.spec_from_file_location("build_region_streets", os.path.join(HERE, "build-region-streets.py"))
brs = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(brs)

# The recording windows: (min lon, min lat, max lon, max lat). A is on
# Lancaster's south-west boundary (Quartz Hill side); B is on SR-14 near
# Avenue M inside the city, for freeways, ramps and dirt streets.
WINDOW_A = (-118.23433, 34.64263, -118.22833, 34.64863)
WINDOW_B = (-118.15600, 34.64450, -118.15200, 34.64850)
# The place polygons are clipped to the windows grown by this much, so a
# street leaving a window still finds the real boundary near its midpoint.
POLYGON_MARGIN = 0.01
SAMPLE_PLACES = ["Lancaster", "Quartz Hill"]

# Pinned from the recorded sample (see the tests that use them).
SAMPLE_STAMP = 1354251862  # printed by --record on 2026-12-04


def read(name):
    with open(os.path.join(FIXTURES, name), "rb") as handle:
        return handle.read()


def sample_edges():
    return brs.edges_from(read("tiger-sample-edges.dbf"), read("tiger-sample-edges.shp"))


def sample_place(name):
    return brs.place_from(read("tiger-sample-places.dbf"), read("tiger-sample-places.shp"), name, "06")


def sample_mtfcc():
    return {
        int(row["TLID"]): row["MTFCC"]
        for row in brs.read_dbf(read("tiger-sample-edges.dbf"), ["TLID", "MTFCC"])
    }


def build_sample():
    _, edges = sample_edges()
    _, rings = sample_place("Lancaster")
    return brs.build(edges, {"Lancaster": rings})


def edge(tlid, a, b, vertices, name="Main St", mtfcc="S1400"):
    return brs.Edge(tlid, mtfcc, name, a, b, list(vertices))


def parse(data):
    """Decodes a format 2 file: (header dict, [(id, area, class, vertices)])."""
    assert data[:4] == b"MBRS"
    version, stamp, region, count, area_count = struct.unpack_from("<HIHIB", data, 4)
    offset = 17
    areas = []
    for _ in range(area_count):
        areas.append(struct.unpack_from("<BI", data, offset))
        offset += 5
    header = {"version": version, "stamp": stamp, "region": region, "count": count, "areas": areas, "size": offset}
    segments = []
    while offset < len(data):
        sid, area, road_class, n = struct.unpack_from("<IBBH", data, offset)
        offset += 8
        vertices = [struct.unpack_from("<ff", data, offset + 8 * k) for k in range(n)]
        offset += 8 * n
        segments.append((sid, area, road_class, vertices))
    return header, segments


SQUARE = [[(0.0, 0.0), (0.01, 0.0), (0.01, 0.01), (0.0, 0.01)]]


class ClassFilterTests(unittest.TestCase):
    def test_only_secondary_and_local_streets_are_read(self):
        # protects=only S1200 and S1400 edges become blocks; fails_when=a freeway (S1100), ramp (S1630), alley or service road (S17xx), trail (S1500) or non-road edge (hydro, rail, boundary) is kept; no_claim=the recorded sample holds a few of each class from two small windows, not every MTFCC TIGER uses
        read_count, edges = sample_edges()
        mtfcc = sample_mtfcc()
        self.assertEqual(read_count, len(mtfcc))
        dropped_classes = {c for c in mtfcc.values() if c not in ("S1200", "S1400")}
        self.assertTrue({"S1100", "S1630"} <= dropped_classes, dropped_classes)
        self.assertTrue(any(not c.startswith("S") for c in dropped_classes), dropped_classes)
        self.assertEqual({e.tlid for e in edges}, {t for t, c in mtfcc.items() if c in ("S1200", "S1400")})

    def test_no_written_block_comes_from_a_freeway(self):
        # protects=the file holds no segment made from an S1100 edge (AC 6); fails_when=a freeway edge is merged into a chain or written as its own block; no_claim=checked on the recorded sample; the bundled file's own check is in the PR report
        _, _, blocks, _ = build_sample()
        mtfcc = sample_mtfcc()
        for block in blocks:
            for e in block.edges:
                self.assertIn(mtfcc[e.tlid], ("S1200", "S1400"))
        self.assertTrue(blocks)


class BoundaryTests(unittest.TestCase):
    def line(self, tlid, x0, x1, y=0.005):
        return edge(tlid, tlid * 10, tlid * 10 + 1, [(x0, y), (x1, y)])

    def test_a_street_crossing_the_boundary_is_kept_whole_when_its_midpoint_is_inside(self):
        # protects=eng A7: a block is kept or dropped whole by its midpoint by length; fails_when=the street is cut at the boundary, or dropped because one end is outside; no_claim=a straight synthetic line across a square; curved real streets are covered by the recorded-sample test
        crossing_in = self.line(1, -0.004, 0.006)  # midpoint x = 0.001, inside
        crossing_out = self.line(2, -0.008, 0.002)  # midpoint x = -0.003, outside
        data, _, blocks, _ = brs.build([crossing_in, crossing_out], {"Lancaster": SQUARE})
        self.assertEqual([b.id for b in blocks], [1])
        _, segments = parse(data)
        self.assertEqual(len(segments), 1)
        self.assertAlmostEqual(segments[0][3][0][0], -0.004, places=6)  # the outside end is still there
        self.assertAlmostEqual(segments[0][3][-1][0], 0.006, places=6)

    def test_a_midpoint_exactly_on_the_boundary_counts_as_inside(self):
        # protects=the even-odd rule's tie: a point on the ring is inside; fails_when=a block whose midpoint lands on the boundary is dropped; no_claim=exact float equality on a synthetic square; real midpoints rarely land exactly on a ring
        # The east and north sides: a plain ray cast to +x reads these as outside.
        on_edge = self.line(3, 0.005, 0.015)  # midpoint x = 0.01, on the east side
        self.assertTrue(brs.Boundary(SQUARE).contains((0.01, 0.005)))
        self.assertTrue(brs.Boundary(SQUARE).contains((0.005, 0.01)))
        self.assertTrue(brs.Boundary(SQUARE).contains((0.01, 0.01)))  # a corner
        _, _, blocks, _ = brs.build([on_edge], {"Lancaster": SQUARE})
        self.assertEqual([b.id for b in blocks], [3])

    def test_a_hole_is_outside(self):
        # protects=even-odd over every ring, so a hole in the city (an unincorporated pocket) is outside; fails_when=rings are tested one by one and a point in a hole reads as inside; no_claim=a synthetic square with a square hole
        hole = [(0.004, 0.004), (0.006, 0.004), (0.006, 0.006), (0.004, 0.006)]
        boundary = brs.Boundary(SQUARE + [hole])
        self.assertFalse(boundary.contains((0.005, 0.005)))
        self.assertTrue(boundary.contains((0.002, 0.005)))
        self.assertFalse(boundary.contains((0.02, 0.005)))

    def test_recorded_streets_crossing_lancasters_boundary_go_by_their_midpoint(self):
        # protects=on real TIGER geometry and the real city polygon, a merged block that crosses the boundary is kept whole when its midpoint is inside and dropped when it is outside; fails_when=crossing blocks are cut, or all kept, or all dropped; no_claim=two crossing blocks from one recorded window; the polygon is Lancaster's, clipped to the window grown by 0.01 degrees
        _, edges = sample_edges()
        _, rings = sample_place("Lancaster")
        boundary = brs.Boundary(rings)
        chains = brs.merge_chains(edges)
        crossing = [c for c in chains if len({boundary.contains(v) for v in c.vertices}) == 2]
        kept_ids = {b.id for b in brs.build(edges, {"Lancaster": rings})[2]}
        inside = [c for c in crossing if boundary.contains(brs.midpoint_by_length(c.vertices))]
        outside = [c for c in crossing if not boundary.contains(brs.midpoint_by_length(c.vertices))]
        self.assertTrue(inside and outside, (len(inside), len(outside)))
        for chain in inside:
            self.assertIn(chain.id, kept_ids)
        for chain in outside:
            self.assertNotIn(chain.id, kept_ids)

    def test_the_place_is_found_by_name(self):
        # protects=the city is looked up by NAME and state and its GEOID is the one reported; fails_when=another place's polygon (Quartz Hill, next door) is used, or a missing name passes silently; no_claim=a two-record recorded place file
        geoid, _ = sample_place("Lancaster")
        self.assertEqual(geoid, "0640130")
        self.assertNotEqual(sample_place("Quartz Hill")[0], geoid)
        with self.assertRaises(brs.BuildError):
            sample_place("Lancaster Town")


class ChainMergeTests(unittest.TestCase):
    def test_edges_through_a_two_edge_node_with_one_name_become_one_block(self):
        # protects=consecutive edges meeting at a node touched by exactly two kept edges with the same full name join; id is the lowest TLID; vertices run in travel order along the lowest TLID's own direction, the shared node written once; fails_when=the chain stays split, takes another id, repeats a vertex or comes out of order; no_claim=synthetic edges, one of them stored against travel order
        a = edge(30, 1, 2, [(0.001, 0.005), (0.002, 0.005)])
        b = edge(10, 3, 2, [(0.003, 0.005), (0.0025, 0.0051), (0.002, 0.005)])  # stored backwards
        c = edge(20, 3, 4, [(0.003, 0.005), (0.004, 0.005)])
        blocks = brs.merge_chains([a, b, c])
        self.assertEqual(len(blocks), 1)
        self.assertEqual(blocks[0].id, 10)
        self.assertEqual(
            blocks[0].vertices,
            [(0.004, 0.005), (0.003, 0.005), (0.0025, 0.0051), (0.002, 0.005), (0.001, 0.005)],
        )

    def test_a_name_change_or_a_third_edge_stops_the_chain(self):
        # protects=blocks end at intersections and where the street's name changes; fails_when=two streets meeting at a corner merge, or a T intersection merges two of its three arms; no_claim=synthetic edges
        a = edge(1, 1, 2, [(0.0, 0.0), (0.001, 0.0)], name="Ave J")
        b = edge(2, 2, 3, [(0.001, 0.0), (0.002, 0.0)], name="10th St W")
        self.assertEqual(sorted(len(x.edges) for x in brs.merge_chains([a, b])), [1, 1])
        c = edge(3, 4, 5, [(0.0, 0.01), (0.001, 0.01)])
        d = edge(4, 5, 6, [(0.001, 0.01), (0.002, 0.01)])
        e = edge(5, 5, 7, [(0.001, 0.01), (0.001, 0.011)])
        self.assertEqual(sorted(len(x.edges) for x in brs.merge_chains([c, d, e])), [1, 1, 1])

    def test_two_unnamed_edges_join(self):
        # protects=two blank FULLNAMEs count as the same name, so an unnamed street is one block between intersections; fails_when=unnamed streets are left as one block per TIGER edge; no_claim=synthetic edges
        a = edge(1, 1, 2, [(0.0, 0.0), (0.001, 0.0)], name="")
        b = edge(2, 2, 3, [(0.001, 0.0), (0.002, 0.0)], name="")
        self.assertEqual([len(x.edges) for x in brs.merge_chains([a, b])], [2])

    def test_a_closed_ring_is_one_block_starting_at_its_lowest_tlid(self):
        # protects=a loop street with no intersection is one block and the walk round it ends; fails_when=the merge loops forever, drops an edge, or starts somewhere arbitrary; no_claim=a synthetic three-edge triangle
        a = edge(7, 1, 2, [(0.0, 0.0), (0.001, 0.0)])
        b = edge(5, 2, 3, [(0.001, 0.0), (0.0005, 0.001)])
        c = edge(9, 3, 1, [(0.0005, 0.001), (0.0, 0.0)])
        blocks = brs.merge_chains([a, b, c])
        self.assertEqual(len(blocks), 1)
        self.assertEqual(blocks[0].id, 5)
        self.assertEqual(blocks[0].vertices[0], (0.001, 0.0))
        self.assertEqual(blocks[0].vertices[-1], (0.001, 0.0))
        self.assertEqual(len(blocks[0].vertices), 4)

    def test_recorded_sample_merges_and_keeps_every_edge_once(self):
        # protects=on real TIGER topology every kept edge lands in exactly one block and at least one recorded chain merges; fails_when=an edge is lost or written twice, or TNIDF/TNIDT do not line up with the geometry; no_claim=chains are cut at the recording windows' edges, so counts here differ from the county run
        _, edges = sample_edges()
        brs.check_node_positions(edges)
        chains = brs.merge_chains(edges)
        tlids = [e.tlid for c in chains for e in c.edges]
        self.assertEqual(sorted(tlids), sorted(e.tlid for e in edges))
        self.assertTrue(any(len(c.edges) > 1 for c in chains))
        for chain in chains:
            self.assertEqual(chain.id, min(e.tlid for e in chain.edges))


class ValidationTests(unittest.TestCase):
    def test_an_id_above_uint32_max_fails(self):
        # protects=every id fits the file's UInt32; fails_when=a TLID of 2^32 or more is written truncated; no_claim=synthetic ids; the bundled file's largest TLID is in the PR report
        ok = edge(brs.UINT32_MAX, 1, 2, [(0.001, 0.005), (0.002, 0.005)])
        brs.build([ok], {"Lancaster": SQUARE})
        too_big = edge(brs.UINT32_MAX + 1, 1, 2, [(0.001, 0.005), (0.002, 0.005)])
        with self.assertRaises(brs.BuildError):
            brs.build([too_big], {"Lancaster": SQUARE})

    def test_a_block_with_fewer_than_two_vertices_fails(self):
        # protects=every written block has at least 2 vertices, as StreetGrid's parser requires; fails_when=a one-point block is written; no_claim=a synthetic block built directly, since a real TIGER edge always has two
        block = brs.Block([edge(1, 1, 2, [(0.0, 0.0)])], [(0.0, 0.0)])
        block.area = 1
        with self.assertRaises(brs.BuildError):
            brs.validate([block])


class StampTests(unittest.TestCase):
    def test_the_stamp_is_the_segment_sections_sha256(self):
        # protects=eng A6: the header's stamp is the first 4 bytes of SHA-256 over every byte after the header, read little-endian, and the header matches format 2 (region 2, one area coded 1, road class 0); fails_when=the stamp hashes the wrong range or byte order, or a header field is out of place; no_claim=checked on the recorded sample, not on the bundled file
        data, stamp, blocks, _ = build_sample()
        header, segments = parse(data)
        digest = hashlib.sha256(data[header["size"] :]).digest()
        self.assertEqual(data[6:10], digest[:4])
        self.assertEqual(stamp, struct.unpack("<I", digest[:4])[0])
        self.assertEqual(header["stamp"], stamp)
        self.assertEqual((header["version"], header["region"]), (2, 2))
        self.assertEqual(header["areas"], [(1, len(blocks))])
        self.assertEqual(header["count"], len(segments))
        self.assertEqual([s[0] for s in segments], sorted(b.id for b in blocks))
        self.assertEqual({(s[1], s[2]) for s in segments}, {(1, 0)})

    def test_two_runs_write_the_same_bytes(self):
        # protects=the build is deterministic across processes, whatever the string hash seed; fails_when=set or dict order keyed by hashed strings leaks into the output, so two runs of the script write different bytes; no_claim=two child processes on the recorded sample with seeds 1 and 2, not every seed; the bundled file's two-run check is in the PR report
        outputs = []
        for seed in ("1", "2"):
            env = dict(os.environ, PYTHONHASHSEED=seed)
            child = subprocess.run(
                [sys.executable, "-c", CHILD_BUILD, os.path.abspath(__file__)],
                env=env, capture_output=True, text=True, check=True,
            )
            string_hash, data = child.stdout.split()
            outputs.append((string_hash, data))
        self.assertNotEqual(outputs[0][0], outputs[1][0], "the seeds did not change string hashing")
        self.assertEqual(outputs[0][1], outputs[1][1])
        self.assertIsNotNone(SAMPLE_STAMP, "record the sample and pin its stamp")
        self.assertEqual(build_sample()[1], SAMPLE_STAMP)

    def test_the_stamp_changes_when_one_vertex_changes(self):
        # protects=eng A6: any change to the street data changes the stamp, so the app rebuilds that region's cache; fails_when=a moved vertex keeps the old stamp; no_claim=one vertex moved by 1e-4 degrees (more than Float32's step) on the recorded sample
        _, edges = sample_edges()
        _, rings = sample_place("Lancaster")
        _, before, blocks, _ = brs.build(edges, {"Lancaster": rings})
        target = blocks[0].edges[0]
        lon, lat = target.vertices[0]
        # The vertex is a node, so it moves in every edge that touches it and
        # the TNIDF/TNIDT position check still passes.
        moved = [
            brs.Edge(e.tlid, e.mtfcc, e.name, e.from_node, e.to_node,
                     [(lon + 1e-4, lat) if v == (lon, lat) else v for v in e.vertices])
            for e in edges
        ]
        data, after, moved_blocks, _ = brs.build(moved, {"Lancaster": rings})
        self.assertEqual([b.id for b in moved_blocks], [b.id for b in blocks])
        self.assertNotEqual(before, after)
        self.assertEqual(data[6:10], hashlib.sha256(data[parse(data)[0]["size"] :]).digest()[:4])


class MidpointByLengthTests(unittest.TestCase):
    Y = 0.005

    def test_the_midpoint_is_by_length_not_the_vertex_average(self):
        # protects=eng A7's midpoint is the point halfway along the polyline by length; fails_when=the vertex average (or any vertex-weighted point) decides, which moves toward wherever vertices cluster; no_claim=two synthetic straight polylines with clustered vertices across a square; curves are covered by the recorded-sample boundary test
        y = self.Y
        # Vertices bunched outside, most of the length inside: length-midpoint x = 0.001 (inside), vertex average x = -0.001925 (outside).
        kept = edge(1, 10, 11, [(-0.004, y), (-0.0039, y), (-0.0038, y), (0.006, y)])
        # Vertices bunched inside, most of the length outside: length-midpoint x = -0.0009 (outside), vertex average x = 0.002575 (inside).
        dropped = edge(2, 20, 21, [(-0.008, y), (0.006, y), (0.0061, y), (0.0062, y)])
        for e, expected_x in ((kept, 0.001), (dropped, -0.0009)):
            mid = brs.midpoint_by_length(e.vertices)
            self.assertAlmostEqual(mid[0], expected_x, places=9)
            self.assertAlmostEqual(mid[1], y, places=12)
        _, _, blocks, _ = brs.build([kept, dropped], {"Lancaster": SQUARE})
        self.assertEqual([b.id for b in blocks], [1])


class DocumentedFailureTests(unittest.TestCase):
    def test_edges_that_disagree_on_a_nodes_position_fail(self):
        # protects=geometry must agree with TNIDF/TNIDT: an edge stored against its node ids is caught when another edge touches the same node; fails_when=a reversed or misnumbered edge is merged anyway, producing a chain that jumps; no_claim=there is no separate node table, so a lone edge with no neighbour at its nodes cannot be checked and passes (asserted below)
        a = edge(1, 1, 2, [(0.0, 0.0), (0.001, 0.0)])
        b_reversed = edge(2, 2, 3, [(0.002, 0.0), (0.001, 0.0)])  # says 2 -> 3, drawn 3 -> 2
        with self.assertRaises(brs.BuildError):
            brs.check_node_positions([a, b_reversed])
        with self.assertRaises(brs.BuildError):
            brs.build([a, b_reversed], {"Lancaster": SQUARE})
        brs.check_node_positions([b_reversed])  # the stated limit: nothing to compare against

    def test_a_multi_part_kept_edge_fails(self):
        # protects=a kept edge with more than one part stops the build instead of being joined blindly; fails_when=the parts are concatenated into one polyline that jumps between them; no_claim=a synthetic one-record shapefile built with this file's writers; parts of dropped classes (not decoded) are not checked
        fields = [("TLID", "N", 10), ("MTFCC", "C", 5), ("FULLNAME", "C", 100), ("TNIDF", "N", 10), ("TNIDT", "N", 10)]
        dbf = _dbf(fields, [[7, "S1400", "Split St", 1, 2]])
        shp = _shp([[[(0.0, 0.0), (0.001, 0.0)], [(0.002, 0.0), (0.003, 0.0)]]], 3)
        with self.assertRaises(brs.BuildError):
            brs.edges_from(dbf, shp)
        dbf_freeway = _dbf(fields, [[7, "S1100", "Split Fwy", 1, 2]])
        self.assertEqual(brs.edges_from(dbf_freeway, shp), (1, []))

    def test_a_loop_edge_is_its_own_block(self):
        # protects=an edge whose TNIDF equals its TNIDT (a closed loop street) is written as one block as stored, and never merged, because its node is touched twice by the same edge; fails_when=the loop is dropped, written twice, changes shape, or is merged with a street meeting it at that node; no_claim=synthetic edges; removing the script's "two different edges" guard changes nothing observable (a lone loop still closes as a one-edge ring), so this test does not pin that guard
        loop = edge(1, 5, 5, [(0.002, 0.002), (0.004, 0.002), (0.004, 0.004), (0.002, 0.002)])
        _, _, blocks, _ = brs.build([loop], {"Lancaster": SQUARE})
        self.assertEqual([(b.id, b.vertices) for b in blocks], [(1, loop.vertices)])
        stem = edge(2, 5, 6, [(0.002, 0.002), (0.001, 0.001)])
        chains = brs.merge_chains([loop, stem])
        self.assertEqual(sorted([e.tlid for e in c.edges] for c in chains), [[1], [2]])

    def test_two_edges_between_the_same_two_nodes_make_one_ring(self):
        # protects=two same-named edges joining the same pair of nodes (a loop drawn as two halves) close into one block starting at the lowest TLID's TNIDF; fails_when=the walk does not stop, drops a half, or starts elsewhere; no_claim=synthetic edges
        a = edge(8, 1, 2, [(0.002, 0.002), (0.004, 0.002), (0.004, 0.004)])
        b = edge(6, 1, 2, [(0.002, 0.002), (0.002, 0.004), (0.004, 0.004)])
        blocks = brs.merge_chains([a, b])
        self.assertEqual(len(blocks), 1)
        self.assertEqual(blocks[0].id, 6)
        self.assertEqual(
            blocks[0].vertices,
            [(0.002, 0.002), (0.002, 0.004), (0.004, 0.004), (0.004, 0.002), (0.002, 0.002)],
        )

    def test_a_block_over_65535_vertices_fails(self):
        # protects=a block's vertex count fits the file's UInt16; fails_when=a count of 65,536 is written and wraps to 0; no_claim=one synthetic straight edge; Lancaster's largest block has 62 vertices
        def straight(count):
            return edge(1, 1, 2, [(0.001 + 0.008 * i / count, 0.005) for i in range(count)])

        brs.build([straight(brs.MAX_VERTICES)], {"Lancaster": SQUARE})
        with self.assertRaises(brs.BuildError):
            brs.build([straight(brs.MAX_VERTICES + 1)], {"Lancaster": SQUARE})


def parse3(data):
    """Decodes a format 3 file: (header dict, [(id, area, class, vertices)],
    [(route id, name, [block ids])])."""
    assert data[:4] == b"MBRS"
    version, stamp, region, count, area_count = struct.unpack_from("<HIHIB", data, 4)
    offset = 17
    areas = []
    for _ in range(area_count):
        areas.append(struct.unpack_from("<BI", data, offset))
        offset += 5
    header = {"version": version, "stamp": stamp, "region": region, "count": count, "areas": areas, "size": offset}
    segments = []
    for _ in range(count):
        sid, area, road_class, n = struct.unpack_from("<IBBH", data, offset)
        offset += 8
        segments.append((sid, area, road_class, [struct.unpack_from("<ff", data, offset + 8 * k) for k in range(n)]))
        offset += 8 * n
    routes = []
    (route_count,) = struct.unpack_from("<H", data, offset)
    offset += 2
    for _ in range(route_count):
        route_id, name_length = struct.unpack_from("<HB", data, offset)
        offset += 3
        name = data[offset : offset + name_length].decode("utf-8")
        offset += name_length
        (block_count,) = struct.unpack_from("<I", data, offset)
        offset += 4
        routes.append((route_id, name, list(struct.unpack_from(f"<{block_count}I", data, offset))))
        offset += 4 * block_count
    assert offset == len(data), (offset, len(data))
    return header, segments, routes


# Pinned from the recorded sample built the county way (`build_county_sample`).
COUNTY_SAMPLE_STAMP = 1840998507  # printed on 2026-12-05 after the 800 m freeway cap

# A route table for synthetic freeways, in priority order.
ROUTES = [
    (5, "I-5", ("I- 5", "Golden State Fwy")),
    (14, "SR 14", ("State Rte 14", "Antelope Valley Fwy")),
    (138, "SR 138", ("State Rte 138",)),
]


def build_county_sample():
    _, edges = brs.edges_from(read("tiger-sample-edges.dbf"), read("tiger-sample-edges.shp"), brs.COUNTY_MTFCC)
    _, rings = sample_place("Lancaster")
    return brs.build_region(
        edges, {"Lancaster": rings}, rest_area=brs.REST_AREA, routes=brs.FREEWAY_ROUTES, fold_meters=brs.FOLD_METERS
    )


def county(edges, places=None, **options):
    """A county-shaped build of synthetic edges: Lancaster is SQUARE, the rest is area 2."""
    options.setdefault("rest_area", brs.REST_AREA)
    options.setdefault("routes", ROUTES)
    return brs.build_region(edges, places or {"Lancaster": SQUARE}, **options)


def line(tlid, a, b, x0, x1, y=0.005, name="Main St", mtfcc="S1400", alternates=()):
    """A straight east-west edge from x0 to x1 between nodes a and b."""
    return brs.Edge(tlid, mtfcc, name, a, b, [(x0, y), (x1, y)], alternates)


# One metre of longitude at y = 0.005 degrees, in degrees (the script's plane).
METER = 1 / 111_320.0


class CountyAreaTests(unittest.TestCase):
    def test_blocks_outside_every_polygon_go_to_the_rest_area_by_midpoint(self):
        # protects=#251 PR A item 1: with a rest area, a block whose midpoint by length is in Lancaster is area 1 and every other kept block is area 2, a block crossing the city line goes whole to the side of its midpoint, and the header lists both areas with their counts; fails_when=blocks outside the city are dropped, a crossing block is cut or goes by an end, or the rest area takes blocks inside the city; no_claim=a synthetic square stands in for the city polygon
        inside = line(1, 10, 11, 0.002, 0.004)
        crossing_in = line(2, 20, 21, -0.004, 0.006, y=0.006)  # midpoint x = 0.001
        crossing_out = line(3, 30, 31, -0.008, 0.002, y=0.007)  # midpoint x = -0.003
        far = line(4, 40, 41, 0.5, 0.6)
        built = county([inside, crossing_in, crossing_out, far], fold_meters=None)
        self.assertEqual({b.id: b.area for b in built.blocks}, {1: 1, 2: 1, 3: 2, 4: 2})
        header, segments, routes = parse3(built.data)
        self.assertEqual((header["version"], header["region"]), (3, 2))
        self.assertEqual(header["areas"], [(1, 2), (2, 2)])
        self.assertEqual({s[0]: s[1] for s in segments}, {1: 1, 2: 1, 3: 2, 4: 2})
        self.assertAlmostEqual(segments[2][3][0][0], -0.008, places=6)  # never cut
        self.assertEqual(routes, [])

    def test_the_recorded_sample_keeps_freeways_in_their_area_and_no_ramp(self):
        # protects=#251 PR A items 1 and 3 on real TIGER rows: S1100 edges become road class 1 blocks, areas by midpoint like streets (each SR 14 piece is area 1 exactly when its midpoint is in the city polygon, and pieces on both sides exist), every freeway block is in route 14, and no block holds an S1630 ramp or any class but S1100, S1200 and S1400; fails_when=a ramp or another class is kept, a freeway is written as a street, merged with a street, put in an area by anything but its midpoint, or left out of its route; no_claim=two small windows (4 freeway, 8 ramp edges) and the city polygon clipped to them; the bundled file's counts are in the PR report
        built = build_county_sample()
        mtfcc = sample_mtfcc()
        self.assertTrue(any(c == "S1630" for c in mtfcc.values()))
        freeways = [b for b in built.blocks if b.road_class == brs.ROAD_CLASS_FREEWAY]
        self.assertTrue(freeways)
        for block in built.blocks:
            classes = {mtfcc[e.tlid] for e in block.edges}
            if block.road_class == brs.ROAD_CLASS_FREEWAY:
                self.assertEqual(classes, {"S1100"})
                self.assertEqual(block.route, 14)
            else:
                self.assertTrue(classes <= {"S1200", "S1400"}, classes)
                self.assertIsNone(block.route)
        city = brs.Boundary(sample_place("Lancaster")[1])
        for block in freeways:
            self.assertEqual(block.area, 1 if city.contains(brs.midpoint_by_length(block.vertices)) else 2)
        self.assertEqual({b.area for b in freeways}, {1, 2})
        _, segments, routes = parse3(built.data)
        self.assertEqual(routes, [(14, "SR 14", sorted(b.id for b in freeways))])
        self.assertEqual({s[0] for s in segments if s[2] == 1}, {b.id for b in freeways})


class FreewayRouteTests(unittest.TestCase):
    def test_a_freeway_block_takes_its_route_from_any_of_its_names(self):
        # protects=item 3: a freeway block is in the route whose table entry lists its FULLNAME or one of its alternate names, routes are written sorted by id with their names and ascending block ids, and only routes with blocks are written; fails_when=only FULLNAME is read (a "Golden State Fwy" edge whose number is an alternate is lost), a route with no block is written, or ids are out of order; no_claim=synthetic edges and a three-entry table
        a = line(30, 1, 2, 0.1, 0.11, name="Golden State Fwy", mtfcc="S1100")
        b = line(20, 3, 4, 0.2, 0.21, name="Some Fwy", mtfcc="S1100", alternates={"I- 5"})
        c = line(10, 5, 6, 0.3, 0.31, name="Antelope Valley Fwy", mtfcc="S1100")
        built = county([a, b, c])
        self.assertEqual({blk.id: blk.route for blk in built.blocks}, {30: 5, 20: 5, 10: 14})
        _, _, routes = parse3(built.data)
        self.assertEqual(routes, [(5, "I-5", [20, 30]), (14, "SR 14", [10])])

    def test_a_freeway_name_missing_from_the_table_fails_the_build(self):
        # protects=item 3: the table is complete by construction, so a freeway block whose names match no entry stops the build and names the block; fails_when=the block is written with no route, or put in some default route; no_claim=a synthetic edge; the bundled build's 501 freeway blocks all matched (PR report)
        lost = line(7, 1, 2, 0.1, 0.11, name="Unknown Fwy", mtfcc="S1100", alternates={"El Camino Real"})
        with self.assertRaises(brs.BuildError) as raised:
            county([lost])
        self.assertIn("7", str(raised.exception))
        with self.assertRaises(brs.BuildError):
            brs.build_region([lost], {"Lancaster": SQUARE})  # no table at all

    def test_two_routes_on_one_carriageway_go_by_table_order_and_are_reported(self):
        # protects=item 3: a block whose names match two entries is in the earlier one only, and is listed with both ids and the winner; fails_when=the block is in both routes, in the later one, or the overlap goes unreported; no_claim=a synthetic concurrency (TIGER's SR 14 with SR 138 in Palmdale is the model; the real table leaves 138 out)
        shared = line(9, 1, 2, 0.1, 0.11, name="Antelope Valley Fwy", mtfcc="S1100", alternates={"State Rte 138"})
        built = county([shared])
        self.assertEqual(built.blocks[0].route, 14)
        self.assertEqual(built.two_routes, [(9, [14, 138], 14)])
        _, _, routes = parse3(built.data)
        self.assertEqual(routes, [(14, "SR 14", [9])])

    def test_freeway_chains_never_join_streets_and_break_where_the_route_changes(self):
        # protects=item 1 and 3: freeways merge apart from streets, so a street and a freeway with the same name meeting at a node stay two blocks of their own classes, a freeway touching a street node does not stop the street's own merge, and a freeway chain under one name stops where its route set changes; fails_when=a block mixes classes, a street chain that merged on main is split by a freeway at its node, or one block spans two routes; no_claim=synthetic edges
        street_a = line(1, 1, 2, 0.1, 0.11, name="Artesia Blvd", mtfcc="S1200")
        street_b = line(2, 2, 3, 0.11, 0.12, name="Artesia Blvd", mtfcc="S1200")
        freeway = line(3, 2, 4, 0.11, 0.115, name="Artesia Blvd", mtfcc="S1100", alternates={"I- 5"})
        freeway.vertices[-1] = (0.115, 0.006)
        built = county([street_a, street_b, freeway])
        self.assertEqual(sorted((b.id, b.road_class, len(b.edges)) for b in built.blocks), [(1, 0, 2), (3, 1, 1)])
        five = line(4, 10, 11, 0.2, 0.21, name="Ventura Fwy", mtfcc="S1100", alternates={"I- 5"})
        fourteen = line(5, 11, 12, 0.21, 0.22, name="Ventura Fwy", mtfcc="S1100", alternates={"State Rte 14"})
        built = county([five, fourteen])
        self.assertEqual(sorted((b.id, b.route) for b in built.blocks), [(4, 5), (5, 14)])


class FoldingTests(unittest.TestCase):
    """Synthetic streets on y = 0.005, far east of SQUARE (area 2) unless
    placed in it. Node ids are the edges' ends; lengths are in metres."""

    def chain(self, lengths, start_node=100, x0=0.5, names=None, area_y=0.005, mtfcc=None):
        """Consecutive edges of `lengths` metres, each its own block (names differ)."""
        edges = []
        x = x0
        for index, length in enumerate(lengths):
            name = names[index] if names else f"Street {index}"
            kind = mtfcc[index] if mtfcc else "S1400"
            edges.append(line(index + 1, start_node + index, start_node + index + 1, x, x + length * METER,
                              y=area_y, name=name, mtfcc=kind, alternates={"I- 5"} if kind == "S1100" else ()))
            x += length * METER
        return edges

    def fold(self, edges, **options):
        return county(edges, fold_meters=brs.FOLD_METERS, **options)

    def test_a_short_block_joins_the_longer_neighbour_and_keeps_its_id(self):
        # protects=#257: a block under 20 m joins the longer of the blocks continuing it at its two-block nodes, the joined block keeps the longer block's id and direction, the short block's vertices are added at the shared node, and it is counted as joined; fails_when=it joins the shorter neighbour, the short block's id survives, the geometry is lost or doubled, or it is dropped; no_claim=straight synthetic streets
        edges = self.chain([50, 5, 80])  # ids 1, 2, 3
        built = self.fold(edges)
        self.assertEqual(sorted((b.id, round(b.length)) for b in built.blocks), [(1, 50), (3, 85)])
        joined = next(b for b in built.blocks if b.id == 3)
        self.assertEqual(joined.vertices[0], edges[1].vertices[0])
        self.assertEqual(joined.vertices[-1], edges[2].vertices[-1])
        self.assertEqual(len(joined.vertices), 3)
        self.assertEqual(built.joined, [(2, 2)])
        self.assertEqual(built.dropped, [])
        self.assertEqual([s[0] for s in parse3(built.data)[1]], [1, 3])

    def test_a_tie_goes_to_the_lower_id(self):
        # protects=#257's tie rule: two neighbours of equal length, the one with the lower id takes the short block; fails_when=the higher id wins or the choice depends on the order edges were read; no_claim=lengths equal to the metre plane's rounding, synthetic
        edges = self.chain([40, 5, 40])
        for order in (edges, edges[::-1]):
            built = self.fold(list(order))
            self.assertEqual(sorted((b.id, round(b.length)) for b in built.blocks), [(1, 45), (3, 40)])

    def test_joins_repeat_until_no_short_block_has_a_neighbour(self):
        # protects=#257's repeat: three short blocks in a row collapse into one block that is then joined again, a joined block still under 20 m is taken again, and the result keeps the longest block's id; fails_when=folding stops after one pass and leaves blocks under 20 m with a neighbour, or ids of the short pieces survive; no_claim=synthetic streets
        edges = self.chain([4, 6, 3, 100])  # ids 1..4
        built = self.fold(edges)
        self.assertEqual([(b.id, round(b.length)) for b in built.blocks], [(4, 113)])
        self.assertEqual(sorted(i for i, _ in built.joined), [1, 2, 3])
        # Shorts only: they fold into one piece still under 20 m with no neighbour left, so it is dropped.
        built = self.fold(self.chain([4, 6, 3]))
        self.assertEqual(built.blocks, [])
        self.assertEqual(len(built.joined), 2)
        self.assertEqual(len(built.dropped), 1)

    def test_a_join_never_crosses_an_area_boundary(self):
        # protects=#257 and item 1: a short block in Lancaster whose only neighbour is a county block is not joined to it (so no block straddles the city line) and is dropped; fails_when=the join crosses areas; no_claim=a synthetic square city whose east side is the line, block midpoints placed on either side
        short_inside = line(1, 1, 2, 0.01 - 8 * METER, 0.01 - 1 * METER)  # 7 m, midpoint inside
        county_block = line(2, 2, 3, 0.01 - 1 * METER, 0.01 + 99 * METER, name="Other St")  # midpoint outside
        built = self.fold([short_inside, county_block])
        self.assertEqual([(b.id, b.area) for b in built.blocks], [(2, 2)])
        self.assertEqual(built.joined, [])
        self.assertEqual(built.dropped, [(1, 1)])

    def test_a_join_never_crosses_a_road_class_and_freeways_never_fold(self):
        # protects=#257: a short street whose only neighbour is a freeway is dropped, not joined, and a freeway block under 20 m is neither joined nor dropped; fails_when=a street joins a freeway or a short freeway is folded or removed; no_claim=synthetic edges
        edges = self.chain([10, 300], mtfcc=["S1400", "S1100"])
        built = self.fold(edges)
        self.assertEqual([(b.id, b.road_class) for b in built.blocks], [(2, 1)])
        self.assertEqual(built.dropped, [(1, 2)])
        short_freeway = self.chain([10, 300], mtfcc=["S1100", "S1400"])
        built = self.fold(short_freeway)
        self.assertEqual(sorted((b.id, b.road_class, round(b.length)) for b in built.blocks), [(1, 1, 10), (2, 0, 300)])

    def test_a_short_block_with_no_two_block_node_is_dropped(self):
        # protects=#257: a short piece between two intersections (three blocks at each end, as inside a divided-road junction) has no neighbour to join and is dropped, while the blocks around it stay whole; fails_when=it joins a block through a three-way node, or a neighbour is changed; no_claim=synthetic streets
        piece = line(1, 1, 2, 0.5, 0.5 + 10 * METER)
        west = line(2, 3, 1, 0.5 - 100 * METER, 0.5, name="West")
        north_1 = line(3, 1, 4, 0.5, 0.5 + 100 * METER, y=0.006, name="North")
        east = line(4, 2, 5, 0.5 + 10 * METER, 0.5 + 110 * METER, name="East")
        north_2 = line(5, 2, 6, 0.5 + 10 * METER, 0.5 + 110 * METER, y=0.006, name="Other")
        north_1.vertices[0] = piece.vertices[0]
        north_2.vertices[0] = piece.vertices[-1]
        built = self.fold([piece, west, north_1, east, north_2])
        self.assertEqual(sorted(b.id for b in built.blocks), [2, 3, 4, 5])
        self.assertEqual(built.dropped, [(1, 2)])
        self.assertEqual(built.joined, [])
        self.assertTrue(all(len(b.edges) == 1 for b in built.blocks))

    def test_the_recorded_sample_folds_to_no_street_under_20_m(self):
        # protects=#251 AC 2's "no street block shorter than 20 m" on real TIGER geometry, and that every street block of the county build either is written, was joined or was dropped; fails_when=a short street is written, or a block is lost without being counted; no_claim=the sample's four short blocks are all dropped (no two-block node); joins on real data are in the bundled build's report
        built = build_county_sample()
        written_streets = [b for b in built.blocks if b.road_class == brs.ROAD_CLASS_STREET]
        self.assertTrue(all(b.length >= brs.FOLD_METERS for b in written_streets))
        before = [length for _, road, length in built.lengths_before_fold if road == brs.ROAD_CLASS_STREET]
        self.assertEqual(len(before), len(written_streets) + len(built.joined) + len(built.dropped))
        self.assertTrue(built.dropped)

    def test_the_county_build_is_deterministic(self):
        # protects=the county-shaped build (rest area, routes, folding) writes the same bytes in every process, whatever the hash seed, and its stamp is SHA-256 over the segments and routes; fails_when=set or dict order leaks into folding order, route choice or the route section; no_claim=two seeds on the recorded sample
        outputs = []
        for seed in ("1", "2"):
            env = dict(os.environ, PYTHONHASHSEED=seed)
            child = subprocess.run(
                [sys.executable, "-c", CHILD_COUNTY_BUILD, os.path.abspath(__file__)],
                env=env, capture_output=True, text=True, check=True,
            )
            outputs.append(child.stdout.split())
        self.assertNotEqual(outputs[0][0], outputs[1][0])
        self.assertEqual(outputs[0][1], outputs[1][1])
        built = build_county_sample()
        header, _, _ = parse3(built.data)
        self.assertEqual(built.data[6:10], hashlib.sha256(built.data[header["size"] :]).digest()[:4])
        self.assertEqual(built.stamp, COUNTY_SAMPLE_STAMP)


class FreewayCapTests(unittest.TestCase):
    """Edges of `lengths` metres end to end on y = 0.005 from x = 0.5
    (area 2), TLIDs in a scrambled order so a piece's lowest is not its first."""

    TLIDS = [50, 20, 90, 10, 70, 30, 100, 40, 80, 60]

    def edges(self, lengths, mtfcc="S1100"):
        result = []
        x = 0.5
        for index, length in enumerate(lengths):
            result.append(line(self.TLIDS[index], 200 + index, 201 + index, x, x + length * METER,
                               name="I- 5", mtfcc=mtfcc))
            x += length * METER
        return result

    def test_a_long_freeway_chain_splits_at_edge_boundaries_under_the_cap(self):
        # protects=the orchestrator's 800 m cap on freeway blocks: a 3 km freeway chain of ten 300 m edges becomes five blocks of two edges, cut only at edge boundaries from the chain's travel-order start, each no longer than 800 m by the app's length, each with its own lowest TLID as id, the pieces together holding every edge once and joining end to end, all in the route; fails_when=the chain stays one block, is cut inside an edge, a piece passes 800 m while it could have stopped, a piece takes the chain's id, or an edge is lost or doubled; no_claim=straight synthetic edges
        edges = self.edges([300] * 10)
        built = county(edges)
        blocks = built.blocks
        self.assertEqual(len(blocks), 5)
        self.assertTrue(all(b.length <= brs.FREEWAY_BLOCK_MAX_METERS for b in blocks))
        self.assertTrue(all(len(b.edges) == 2 for b in blocks))
        self.assertEqual(sorted(e.tlid for b in blocks for e in b.edges), sorted(self.TLIDS))
        for block in blocks:
            self.assertEqual(block.id, min(e.tlid for e in block.edges))
            self.assertEqual(block.route, 5)
        in_order = sorted(blocks, key=lambda b: b.vertices[0][0])
        self.assertEqual([sorted(e.tlid for e in b.edges) for b in in_order],
                         [[20, 50], [10, 90], [30, 70], [40, 100], [60, 80]])
        for first, second in zip(in_order, in_order[1:]):
            self.assertEqual(first.vertices[-1], second.vertices[0])
        _, _, routes = parse3(built.data)
        self.assertEqual(routes, [(5, "I-5", sorted(b.id for b in blocks))])

    def test_a_single_edge_over_the_cap_stays_whole(self):
        # protects=the cap never cuts inside a TIGER edge: a 1,500 m edge is one block of its own between two 300 m pieces, and alone it is one block; fails_when=a long edge is split, dropped, or merged with a neighbour past the cap; no_claim=synthetic edges
        built = county(self.edges([300, 1500, 300]))
        self.assertEqual(sorted((b.id, round(b.length)) for b in built.blocks), [(20, 1500), (50, 300), (90, 300)])
        alone = county(self.edges([1500]))
        self.assertEqual([(b.id, round(b.length)) for b in alone.blocks], [(50, 1500)])

    def test_streets_never_split(self):
        # protects=the cap is for freeways only: the same 3 km chain as a local street is one block, as on main; fails_when=street chains are cut; no_claim=synthetic edges
        built = county(self.edges([300] * 10, mtfcc="S1400"))
        self.assertEqual([(b.id, len(b.edges), b.road_class) for b in built.blocks], [(10, 10, 0)])

    def test_the_pieces_do_not_depend_on_input_order(self):
        # protects=determinism of the cut: the same edges read in another order give the same bytes (the cut starts from the chain's travel-order start, not from the order edges arrive); fails_when=the pieces follow the input order; no_claim=one reversal; hash-seed independence is in the county determinism test
        edges = self.edges([300, 250, 400, 120, 700, 300, 90, 500, 260, 310])
        self.assertEqual(county(edges).data, county(edges[::-1]).data)


CHILD_COUNTY_BUILD = """
import importlib.util, sys
spec = importlib.util.spec_from_file_location("sample_tests", sys.argv[1])
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)
print(hash("bodega"), module.build_county_sample().data.hex())
"""


class RawTigerSliceTests(unittest.TestCase):
    """tiger-raw-edges.shp/.dbf are five consecutive records copied byte for
    byte from tl_2026_06037_edges (dbf records 112-116, 0-based; shp records
    113-117, bytes 14292..<15068), with only the headers' record count, file
    length and bounding box rewritten. The expected values below were read
    off the full files with `dd` and `od`, not with the script's reader."""

    def test_the_reader_decodes_real_tiger_bytes(self):
        # protects=the .shp/.dbf readers decode Census's own bytes (field layout, numeric fields, blank names, little-endian doubles, part counts); fails_when=a reader bug that the test file's own writers mirror (offsets, byte order, padding) goes unseen; no_claim=five records from one county file; values checked are those listed, read with dd and od
        dbf = read("tiger-raw-edges.dbf")
        shp = read("tiger-raw-edges.shp")
        rows = list(brs.read_dbf(dbf, ["TLID", "MTFCC", "FULLNAME", "TNIDF", "TNIDT"]))
        self.assertEqual(
            [(r["TLID"], r["MTFCC"], r["FULLNAME"], r["TNIDF"], r["TNIDT"]) for r in rows],
            [
                ("141641697", "S1400", "Laurel Dr", "24469700", "24469701"),
                ("636336687", "S1400", "Pier Ave", "24456496", "24456648"),
                ("636339190", "S1630", "", "24675072", "24424471"),
                ("636339263", "S1630", "", "24424070", "24424030"),
                ("637972546", "S1100", "I- 405", "424027956", "424027716"),
            ],
        )
        shapes = dict(brs.read_shp(shp))
        self.assertEqual([len(shapes[i]) for i in range(5)], [1, 1, 1, 1, 1])
        self.assertEqual([len(shapes[i][0]) for i in range(5)], [2, 7, 11, 9, 2])
        self.assertEqual(shapes[0][0], [(-118.110081, 34.04581), (-118.110082, 34.04515)])
        self.assertEqual(shapes[1][0][0], (-118.4744, 34.003036))
        self.assertEqual(shapes[1][0][3], (-118.473561, 34.003518))
        self.assertEqual(shapes[1][0][-1], (-118.472558, 34.004129))

        read_count, kept = brs.edges_from(dbf, shp)
        self.assertEqual(read_count, 5)
        self.assertEqual(
            [(e.tlid, e.name, e.from_node, e.to_node, len(e.vertices)) for e in kept],
            [(141641697, "Laurel Dr", 24469700, 24469701, 2), (636336687, "Pier Ave", 24456496, 24456648, 7)],
        )


# MARK: - Recording the sample


def _shp(records, shape_type):
    """A minimal shapefile (.shp) holding `records`, each a list of parts."""
    body = bytearray()
    all_points = [p for parts in records for part in parts for p in part]
    for number, parts in enumerate(records, start=1):
        points = [p for part in parts for p in part]
        xs = [p[0] for p in points]
        ys = [p[1] for p in points]
        content = struct.pack("<i4d", shape_type, min(xs), min(ys), max(xs), max(ys))
        content += struct.pack("<ii", len(parts), len(points))
        start = 0
        for part in parts:
            content += struct.pack("<i", start)
            start += len(part)
        for x, y in points:
            content += struct.pack("<2d", x, y)
        body += struct.pack(">ii", number, len(content) // 2) + content
    xs = [p[0] for p in all_points]
    ys = [p[1] for p in all_points]
    header = struct.pack(">i5ii", 9994, 0, 0, 0, 0, 0, (100 + len(body)) // 2)
    header += struct.pack("<ii4d4d", 1000, shape_type, min(xs), min(ys), max(xs), max(ys), 0, 0, 0, 0)
    return bytes(header + body)


def _dbf(fields, rows):
    """A minimal dBASE III table; `fields` is [(name, type, length)]."""
    record_length = 1 + sum(length for _, _, length in fields)
    header_length = 32 + 32 * len(fields) + 1
    out = bytearray(struct.pack("<BBBBIHH20x", 3, 126, 12, 4, len(rows), header_length, record_length))
    for name, kind, length in fields:
        out += struct.pack("<11sc4xBB14x", name.encode("ascii"), kind.encode("ascii"), length, 0)
    out += b"\r"
    for row in rows:
        out += b" "
        for (name, kind, length), value in zip(fields, row):
            raw = str(value).encode("utf-8")
            out += raw.rjust(length) if kind == "N" else raw.ljust(length)
    out += b"\x1a"
    return bytes(out)


def _clip_ring(ring, box):
    """Sutherland-Hodgman: `ring` clipped to the rectangle `box`."""
    min_x, min_y, max_x, max_y = box
    planes = [
        (lambda p: p[0] >= min_x, lambda p, q: (min_x, p[1] + (q[1] - p[1]) * (min_x - p[0]) / (q[0] - p[0]))),
        (lambda p: p[0] <= max_x, lambda p, q: (max_x, p[1] + (q[1] - p[1]) * (max_x - p[0]) / (q[0] - p[0]))),
        (lambda p: p[1] >= min_y, lambda p, q: (p[0] + (q[0] - p[0]) * (min_y - p[1]) / (q[1] - p[1]), min_y)),
        (lambda p: p[1] <= max_y, lambda p, q: (p[0] + (q[0] - p[0]) * (max_y - p[1]) / (q[1] - p[1]), max_y)),
    ]
    points = list(ring)
    for inside, cut in planes:
        if not points:
            break
        result = []
        for i, current in enumerate(points):
            previous = points[i - 1]
            if inside(current):
                if not inside(previous):
                    result.append(cut(previous, current))
                result.append(current)
            elif inside(previous):
                result.append(cut(previous, current))
        points = result
    return points


def record():
    cache = brs.CACHE_DIR
    edges_zip = os.path.join(cache, f"{brs.EDGES_NAME}.zip")
    places_zip = os.path.join(cache, f"{brs.PLACES_NAME}.zip")
    dbf = brs.read_zip_member(edges_zip, f"{brs.EDGES_NAME}.dbf")
    shp = brs.read_zip_member(edges_zip, f"{brs.EDGES_NAME}.shp")
    names = ["STATEFP", "COUNTYFP", "TLID", "MTFCC", "FULLNAME", "TNIDF", "TNIDT"]
    rows = list(brs.read_dbf(dbf, names))

    def touches(points, box):
        return any(box[0] <= x <= box[2] and box[1] <= y <= box[3] for x, y in points)

    picked = []
    for index, parts in brs.read_shp(shp):
        points = [p for part in parts for p in part]
        if points and (touches(points, WINDOW_A) or touches(points, WINDOW_B)):
            picked.append((int(rows[index]["TLID"]), rows[index], parts))
    picked.sort(key=lambda item: item[0])
    fields = [("STATEFP", "C", 2), ("COUNTYFP", "C", 3), ("TLID", "N", 10), ("MTFCC", "C", 5),
              ("FULLNAME", "C", 100), ("TNIDF", "N", 10), ("TNIDT", "N", 10)]
    with open(os.path.join(FIXTURES, "tiger-sample-edges.dbf"), "wb") as handle:
        handle.write(_dbf(fields, [[row[n] for n in names] for _, row, _ in picked]))
    with open(os.path.join(FIXTURES, "tiger-sample-edges.shp"), "wb") as handle:
        handle.write(_shp([parts for _, _, parts in picked], 3))

    place_dbf = brs.read_zip_member(places_zip, f"{brs.PLACES_NAME}.dbf")
    place_shp = brs.read_zip_member(places_zip, f"{brs.PLACES_NAME}.shp")
    boxes = [
        (w[0] - POLYGON_MARGIN, w[1] - POLYGON_MARGIN, w[2] + POLYGON_MARGIN, w[3] + POLYGON_MARGIN)
        for w in (WINDOW_A, WINDOW_B)
    ]
    place_rows = []
    place_shapes = []
    for name in SAMPLE_PLACES:
        geoid, rings = brs.place_from(place_dbf, place_shp, name, "06")
        clipped = []
        for box in boxes:
            for ring in rings:
                part = _clip_ring(ring, box)
                if len(part) >= 3:
                    clipped.append(part + [part[0]])
        place_rows.append(["06", geoid, name])
        place_shapes.append(clipped)
    place_fields = [("STATEFP", "C", 2), ("GEOID", "C", 7), ("NAME", "C", 100)]
    with open(os.path.join(FIXTURES, "tiger-sample-places.dbf"), "wb") as handle:
        handle.write(_dbf(place_fields, place_rows))
    with open(os.path.join(FIXTURES, "tiger-sample-places.shp"), "wb") as handle:
        handle.write(_shp(place_shapes, 5))
    print(f"recorded {len(picked)} edges and {len(place_rows)} places into {FIXTURES}")


if __name__ == "__main__":
    if "--record" in sys.argv:
        os.makedirs(FIXTURES, exist_ok=True)
        record()
        print(f"sample stamp: {build_sample()[1]}")
    else:
        unittest.main()
