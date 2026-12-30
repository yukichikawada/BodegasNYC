#!/usr/bin/env python3
"""Tests for scripts/build-place-outlines.py (#323 PR 0), on made-up shapes
and blocks: no network, no download.

    python3 -m unittest discover -s scripts -p 'test_*.py' -v
"""

import contextlib
import importlib.util
import io
import os
import struct
import unittest
import urllib.error
from unittest import mock

HERE = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location("build_place_outlines", os.path.join(HERE, "build-place-outlines.py"))
po = importlib.util.module_from_spec(spec)
spec.loader.exec_module(po)


def box(x, y, width=1.0, height=1.0):
    """An open outer ring, clockwise as in a shapefile."""
    return [(x, y), (x, y + height), (x + width, y + height), (x + width, y)]


def corners(ring):
    """The ring from its lowest point on, so where it starts does not matter."""
    at = ring.index(min(ring))
    return ring[at:] + ring[:at]


class DissolveTests(unittest.TestCase):
    def test_counties_side_by_side_become_one_ring(self):
        # protects=a border two shapes share is gone and the outside is kept whole, in order; fails_when=the border stays, or the ring is cut or reversed; no_claim=that Census's own borders share vertices (the build checks each edge)
        left = [(0.0, 0.0), (0.0, 2.0), (1.0, 2.0), (1.0, 1.0), (1.0, 0.0)]
        right = [(1.0, 0.0), (1.0, 1.0), (1.0, 2.0), (3.0, 2.0), (3.0, 0.0)]
        [ring] = po.dissolve([[left], [right]])
        self.assertEqual(corners(ring), [(0, 0), (0, 2), (1, 2), (3, 2), (3, 0), (1, 0)])

    def test_apart_stays_apart_and_an_enclosed_gap_is_a_hole(self):
        # protects=shapes that do not touch keep a ring each, and four around a gap leave the gap's ring, which is not drawn; fails_when=separate land is joined, or a hole is written; no_claim=none beyond protects
        self.assertEqual(len(po.dissolve([[box(0, 0)], [box(5, 0)]])), 2)
        around = [
            [(0, 0), (0, 1), (0, 2), (1, 2), (1, 1), (2, 1), (2, 0)],
            [(2, 0), (2, 1), (2, 2), (1, 2), (1, 3), (3, 3), (3, 0)],
            [(0, 2), (0, 3), (1, 3), (1, 2)],
        ]
        rings = po.dissolve([[ring] for ring in around])
        self.assertEqual(sorted(len(ring) for ring in rings), [4, 8])
        drawn, left_out = po.split_pieces(rings)
        self.assertEqual(([len(ring) for ring in drawn], left_out), ([8], []))

    def test_a_border_whose_vertices_differ_stops_the_build(self):
        # protects=a shared border with a vertex only one side has stops the build instead of leaving a line across the place; fails_when=it is accepted; no_claim=borders more than 1 m apart, which are drawn as a gap
        left = [(0.0, 0.0), (0.0, 2.0), (1.0, 2.0), (1.0, 0.0)]
        right = [(1.0, 0.0), (1.0, 1.0), (1.0, 2.0), (3.0, 2.0), (3.0, 0.0)]
        with self.assertRaises(po.BuildError):
            po.dissolve([[left], [right]])
        shifted = [(1.0, 0.0), (1.0, 1.9), (3.0, 1.9), (3.0, 0.0)]
        with self.assertRaises(po.BuildError):
            po.dissolve([[left], [shifted]])


class PieceTests(unittest.TestCase):
    def test_a_piece_under_two_percent_of_the_largest_is_left_out(self):
        # protects=E4: 2 percent of the largest piece's area is the line, over it stays, largest first; fails_when=the share is of another size, or the order of the file decides; no_claim=which real islands go (the build prints how many)
        rings = [box(10, 0, 0.15, 0.13), box(0, 0), box(5, 0, 0.15, 0.14)]  # 1.95, 100 and 2.1 percent
        drawn, left_out = po.split_pieces(rings)
        self.assertEqual((drawn, left_out), ([rings[1], rings[2]], [rings[0]]))

    def test_simplifying_keeps_corners_and_drops_what_is_within_50_metres(self):
        # protects=a closed ring keeps its corners, loses a point 40 m off the line and keeps one 60 m off, on Float32 points; fails_when=the ring collapses, the tolerance is another size, or it is left closed; no_claim=how an outline looks
        near, far = 40 / 110_540.0, 60 / 110_540.0
        ring = [(0.0, 0.0), (0.0, 1.0), (0.5, 1.0 + near), (1.0, 1.0), (1.0, 0.0), (0.5, -far)]
        [simplified] = po.simplified_outline([ring])
        self.assertEqual(simplified[:4], [(0, 0), (0, 1), (1, 1), (1, 0)])
        self.assertEqual(simplified[4:], [(0.5, po.REGION_STREETS.float32(-far))])

    def test_a_ring_that_does_not_fit_its_count_stops_the_build(self):
        # protects=E4: more points than a UInt16 holds, a piece with no shape left and a place with no piece each stop the build; fails_when=any is written; no_claim=none beyond protects
        with mock.patch.object(po, "MAX_POINTS", 3), self.assertRaisesRegex(po.BuildError, "4 points, over 3"):
            po.simplified_outline([box(0, 0)])
        with self.assertRaisesRegex(po.BuildError, "no shape"):
            po.simplified_outline([box(0, 0, 0.00001, 0.00001)])
        with self.assertRaisesRegex(po.BuildError, "nothing to draw"):
            po.simplified_outline([])


class StreetCheckTests(unittest.TestCase):
    place = po.Place(1, 2, "Somewhere", "streets.bin")

    def check(self, points, left_out=()):
        return po.check_streets(self.place, [box(0, 0)], list(left_out), points)

    def test_a_place_with_under_99_percent_of_its_blocks_stops_the_build(self):
        # protects=E3: 99 of 100 blocks pass and 98 stop, by the blocks of the place's own area code, and within 300 m counts as inside; fails_when=the share, the distance or the area is not asked; no_claim=real boundaries
        inside, near = (2, (0.5, 0.5)), (2, (1 + 290 / 111_320.0, 0.001))
        past, other = (2, (1 + 310 / 111_320.0, 0.001)), (1, (9.0, 9.0))
        self.assertEqual(self.check([inside] * 98 + [near, past] + [other] * 50), (0.99, 0.99, 100))
        with self.assertRaisesRegex(po.BuildError, "Somewhere: 98.000% of 100"):
            self.check([inside] * 98 + [past] * 2)
        with self.assertRaises(po.BuildError):
            self.check([other])

    def test_blocks_on_a_piece_left_out_are_counted_apart(self):
        # protects=blocks on an island E4 leaves out pass the check but lower the second share; fails_when=they stop the build, or the report hides them; no_claim=that a badge leaves them out (PR 1)
        points = [(2, (0.5, 0.5))] * 90 + [(2, (5.05, 0.05))] * 10
        self.assertEqual(self.check(points, left_out=[box(5, 0, 0.1, 0.1)]), (1.0, 0.9, 100))
        with self.assertRaises(po.BuildError):
            self.check(points)

    def test_midpoints_are_read_from_both_kinds_of_street_file(self):
        # protects=area and midpoint of each street block, from New York's format and the region format, without freeways; fails_when=an offset is wrong, or a freeway is counted; no_claim=none beyond protects
        line = struct.pack("<4f", 0, 1, 2, 1)
        city = struct.pack("<4sHII5I", b"NYCS", 1, 7, 2, 1, 1, 0, 0, 0)
        city += struct.pack("<IBH", 1, 1, 2) + line + struct.pack("<IBH", 2, 2, 2) + line
        region = struct.pack("<4sHIHIB", b"MBRS", 3, 7, 2, 3, 2) + struct.pack("<BIBI", 1, 2, 2, 1)
        for block, (area, road_class) in enumerate([(1, 0), (1, 1), (2, 0)], 1):
            region += struct.pack("<IBBH", block, area, road_class, 2) + line
        region += struct.pack("<H", 0)
        for data in (city, region):
            found = po.street_midpoints(data)
            self.assertEqual([area for area, _ in found], [1, 2])
            for _, middle in found:
                self.assertAlmostEqual(middle[0], 1)
                self.assertEqual(middle[1], 1)


class FileTests(unittest.TestCase):
    def test_the_file_reads_back_field_by_field(self):
        # protects=the layout in the script's header, byte for byte; fails_when=a field moves or changes size, or outlines are out of order or repeated; no_claim=that the app reads it (`PlaceOutlinesTests`)
        rings = [box(0, 0), box(5, 0)]
        self.assertEqual(po.encode([(1, 0, rings), (3, 2, rings[:1])]), b"".join([
            b"MBPO", struct.pack("<HH", 1, 2),
            struct.pack("<HBH", 1, 0, 2), struct.pack("<H8f", 4, 0, 0, 0, 1, 1, 1, 1, 0),
            struct.pack("<H8f", 4, 5, 0, 5, 1, 6, 1, 6, 0),
            struct.pack("<HBH", 3, 2, 1), struct.pack("<H8f", 4, 0, 0, 0, 1, 1, 1, 1, 0),
        ]))
        for keys in ([(3, 0), (1, 0)], [(1, 0), (1, 0)]):
            with self.assertRaises(po.BuildError):
                po.encode([(*key, rings) for key in keys])

    def test_a_year_that_is_not_published_stops_the_build(self):
        # protects=E2: a 404 stops the build by name and nothing else is fetched; fails_when=another year is tried; no_claim=what Census publishes
        def missing(url, name):
            raise urllib.error.HTTPError(url, 404, "Not Found", None, None)
        with mock.patch.object(po.REGION_STREETS, "cached", side_effect=missing) as cached, \
                contextlib.redirect_stdout(io.StringIO()), self.assertRaisesRegex(po.BuildError, "HTTP 404"):
            po.main(["/dev/null"])
        cached.assert_called_once()


if __name__ == "__main__":
    unittest.main()
