#!/usr/bin/env python3
"""Tests for scripts/build-neighborhoods.py (#297 PR 0), on made-up areas and
blocks: no network, no download.

    python3 -m unittest discover -s scripts -p 'test_*.py' -v
"""

import contextlib
import importlib.util
import io
import math
import os
import struct
import unittest
from unittest import mock

HERE = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location("build_neighborhoods", os.path.join(HERE, "build-neighborhoods.py"))
bn = importlib.util.module_from_spec(spec)
spec.loader.exec_module(bn)


def square(x, y, size=1.0):
    """A closed ring. Whole and half degrees, so an edge test is exact."""
    return [[x, y], [x + size, y], [x + size, y + size], [x, y + size], [x, y]]


def area(code, *polygons, name="Somewhere", kind="0", borough="1"):
    return {
        "properties": {"nta2020": code, "ntaname": name, "ntatype": kind, "borocode": borough},
        "geometry": {"type": "MultiPolygon", "coordinates": list(polygons)},
    }


def block_at(x, y):
    """A two-point block whose midpoint is (x, y)."""
    return [(x - 0.125, y), (x + 0.125, y)]


def streets(blocks, stamp=77):
    data = struct.pack("<4sHII5I", b"NYCS", 1, stamp, len(blocks), len(blocks), 0, 0, 0, 0)
    for block_id, vertices in enumerate(blocks, 1):
        data += struct.pack("<IBH", block_id, 1, len(vertices))
        data += b"".join(struct.pack("<ff", *vertex) for vertex in vertices)
    return data


def indexes(features, blocks):
    return list(bn.build(streets(blocks), features, allow_count_change=True)[2])


class AssignmentTests(unittest.TestCase):
    def test_holes_and_every_part_count(self):
        # protects=a block is in an area by its outer rings less holes, over every part, and in none outside; fails_when=a hole counts as inside, or only the first part is read; no_claim=whole-degree squares, not real boundaries
        features = [area("AA0101", [square(0, 0, 4), square(1, 1, 2)], [square(10, 0)])]
        blocks = [block_at(0.5, 0.5), block_at(2, 2), block_at(10.5, 0.5), block_at(6, 0.5)]
        self.assertEqual(indexes(features, blocks), [1, 0, 1, 0])

    def test_the_midpoint_by_length_decides(self):
        # protects=the point halfway along the block's length decides, not its start or its middle vertex; fails_when=either of those is used: both are in the first area; no_claim=blocks within a metre of a boundary, where the plane the length is measured in matters
        features = [area("AA0101", [square(0, 0)]), area("AA0102", [square(0, 1, 3)])]
        self.assertEqual(indexes(features, [[(0.25, 0.5), (0.5, 0.5), (0.5, 2.5)]]), [2])

    def test_a_shared_edge_or_overlap_goes_to_the_lowest_code(self):
        # protects=a midpoint on a shared edge or in two areas goes to the lowest city code whatever the download's order; fails_when=feature order decides, or an edge is in neither; no_claim=the published areas have no such midpoint today
        features = [area("AA0102", [square(0, 0)]), area("AA0101", [square(1, 0, 2)]), area("AA0103", [square(2, 0, 2)])]
        blocks = [block_at(1, 0.5), block_at(2.5, 0.5), block_at(0.5, 0.5), block_at(3.5, 0.5)]
        self.assertEqual(indexes(features, blocks), [1, 1, 2, 3])
        self.assertEqual(indexes(features[::-1], blocks), [1, 1, 2, 3])


class SelectionTests(unittest.TestCase):
    def test_only_residential_areas_are_kept(self):
        # protects=O2: a park or airport is no neighborhood and its blocks are in none; fails_when=another ntatype is kept; no_claim=that the city types each area rightly
        features = [area("AA0101", [square(0, 0)]), area("AA0191", [square(1, 0)], kind="9"),
                    area("AA0181", [square(2, 0)], kind="8")]
        self.assertEqual([kept.code for kept in bn.neighborhoods_from(features, True)], ["AA0101"])
        self.assertEqual(indexes(features, [block_at(0.5, 0.5), block_at(1.5, 0.5), block_at(2.5, 0.5)]), [1, 0, 0])

    def test_another_count_than_197_stops_the_build(self):
        # protects=a changed dataset stops the build unless allowed; fails_when=196 or 198 areas pass without the flag, or 197 do not; no_claim=a change that keeps the count
        def features(count):
            return [area(f"AA{number:04}", [square(number, 0)]) for number in range(count)]
        self.assertEqual(len(bn.neighborhoods_from(features(197))), 197)
        for count in (196, 198):
            with self.assertRaisesRegex(SystemExit, f"^{count} residential areas, not 197"):
                bn.neighborhoods_from(features(count))
            self.assertEqual(len(bn.neighborhoods_from(features(count), allow_count_change=True)), count)


class NameTests(unittest.TestCase):
    def test_joining_hyphens_become_dots_and_a_names_own_stay(self):
        # protects=O4: a hyphen between two places becomes " · ", one inside a place name on the keep list stays, also beside a joining one, and nothing else changes; fails_when=a kept name is split, or brackets, apostrophes or periods are touched; no_claim=that the keep list is complete (read by hand from the 197 names)
        for published, tidied in {
            "SoHo-Little Italy-Hudson Square": "SoHo · Little Italy · Hudson Square",
            "Sunset Park (East)-Borough Park (West)": "Sunset Park (East) · Borough Park (West)",
            "Bedford-Stuyvesant (West)": "Bedford-Stuyvesant (West)",
            "Co-op City": "Co-op City",
            "Astoria (North)-Ditmars-Steinway": "Astoria (North) · Ditmars-Steinway",
            "Stuyvesant Town-Peter Cooper Village": "Stuyvesant Town · Peter Cooper Village",
            "Co-op City-Bedford-Stuyvesant": "Co-op City · Bedford-Stuyvesant",
            "Hell's Kitchen": "Hell's Kitchen",
            "St. George-New Brighton": "St. George · New Brighton",
        }.items():
            self.assertEqual(bn.tidy_name(published), tidied)


class OutlineTests(unittest.TestCase):
    @staticmethod
    def ring(*points):
        """Closed, from metres east and north of a corner in New York."""
        scale_x = math.cos(math.radians(40.7)) * 111_320.0
        return [[-74.0 + x / scale_x, 40.7 + y / 110_540.0] for x, y in points + points[:1]]

    def test_simplifying_drops_only_what_is_within_10_metres(self):
        # protects=a vertex 8 m off the line goes, one 12 m off stays, corners stay, and the first point is not repeated; fails_when=the tolerance is in degrees or another size, or the ring is left closed; no_claim=how an outline looks
        ring = self.ring((0, 0), (500, 8), (1000, 0), (1000, 1000), (500, 1012), (0, 1000))
        self.assertEqual(bn.simplify_ring(ring), [ring[index] for index in (0, 2, 3, 4, 5)])

    def test_holes_and_rings_too_small_to_draw_are_dropped(self):
        # protects=the outline holds outer rings only and none under 3 points, while a dropped speck still counts for blocks; an area left with no ring stops the build; fails_when=a hole or a two-point ring is written; no_claim=none beyond protects
        big, hole = self.ring((0, 0), (900, 0), (900, 900), (0, 900)), self.ring((300, 300), (600, 300), (600, 600))
        speck = self.ring((2000, 0), (2005, 0), (2005, 5))
        [kept] = bn.neighborhoods_from([area("AA0101", [big, hole], [speck])], True)
        self.assertEqual([len(ring) for ring in kept.outline], [4])
        inside = tuple(sum(point[axis] for point in speck[:3]) / 3 for axis in (0, 1))
        self.assertTrue(kept.boundary.contains(inside))
        with self.assertRaisesRegex(SystemExit, "no ring is left"):
            bn.neighborhoods_from([area("AA0101", [speck])], True)


class LayoutTests(unittest.TestCase):
    def test_the_sidecar_reads_back_field_by_field(self):
        # protects=the layout in the script's header, byte for byte: stamp from the street file, codes ascending, names, counts, rings, then one index per block in the street file's order; fails_when=a field moves, changes size or order; no_claim=that the app reads it (`NeighborhoodsTests`)
        features = [area("AA0102", [square(1, 0)], name="B-C", borough="3"), area("AA0101", [square(0, 0)], name="A")]
        blocks = [block_at(1.5, 0.5), block_at(5, 5), block_at(0.5, 0.5), block_at(1.5, 0.25)]
        data, _, _ = bn.build(streets(blocks, stamp=0xDEADBEEF), features, allow_count_change=True)

        def ring(x):
            return struct.pack("<HH8f", 1, 4, x, 0, x + 1, 0, x + 1, 1, x, 1)
        name = "B · C".encode()
        self.assertEqual(data, b"".join([
            b"MBNH", struct.pack("<HIHIH", 1, 0xDEADBEEF, 1, 4, 2),
            b"AA0101", struct.pack("<BH", 1, 1), b"A", struct.pack("<I", 1), ring(0),
            b"AA0102", struct.pack("<BH", 3, len(name)), name, struct.pack("<I", 2), ring(1),
            bytes([2, 0, 1, 2]),
        ]))


class ReminderTests(unittest.TestCase):
    def test_the_street_script_says_to_run_this_one(self):
        # protects=E7: a run of build-street-segments.py ends by naming build-neighborhoods.py; fails_when=the line is dropped or is not the last; no_claim=that anyone runs it (`NeighborhoodsTests` fails on a stale stamp)
        path = os.path.join(HERE, "build-street-segments.py")
        street_spec = importlib.util.spec_from_file_location("build_street_segments", path)
        script = importlib.util.module_from_spec(street_spec)
        street_spec.loader.exec_module(script)
        row = {"physicalid": "1", "objectid": "1", "boroughcode": "1",
               "the_geom": {"type": "LineString", "coordinates": [[-74, 40.7], [-74, 40.71]]}}
        printed = io.StringIO()
        with mock.patch.object(script, "fetch_json", return_value={"rowsUpdatedAt": 5}), \
                mock.patch.object(script, "fetch_rows", return_value=[row]), \
                mock.patch.object(script.sys, "argv", ["x", "/out/streets.bin"]), \
                mock.patch.object(script.os, "makedirs"), \
                mock.patch("builtins.open", mock.mock_open()), \
                contextlib.redirect_stdout(printed):
            script.main()
        self.assertIn("scripts/build-neighborhoods.py", printed.getvalue().splitlines()[-1])


if __name__ == "__main__":
    unittest.main()
