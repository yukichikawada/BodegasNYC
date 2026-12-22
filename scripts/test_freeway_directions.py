#!/usr/bin/env python3
"""Tests for scripts/freeway_directions.py (#280 PR 0), on made-up roads.

    python3 -m unittest discover -s scripts -p 'test_*.py' -v

`BundledSidecarTests.test_rebuilds_byte_identical` is slow (about 15 s a
region) and skips without the cached TIGER files.
"""

import math
import os
import struct
import subprocess
import sys
import types
import unittest
from unittest import mock

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.join(HERE, "..")
RESOURCES = os.path.join(ROOT, "BodegasNYC", "Resources")
sys.path.insert(0, HERE)
import freeway_directions as fd  # noqa: E402

LATITUDE = 34.0
SCALE_X = math.cos(math.radians(LATITUDE)) * 111_320.0


def block(block_id, points, name="I- 9", route=9):
    """A block through `points`, metres east and north of a corner. Its nodes
    are its end points, so blocks meet where they share one."""
    length = sum(math.dist(p, q) for p, q in zip(points, points[1:]))
    return types.SimpleNamespace(
        id=block_id, route=route, length=length, start_node=points[0], end_node=points[-1],
        vertices=[(x / SCALE_X, LATITUDE + y / 110_540.0) for x, y in points],
        edges=[types.SimpleNamespace(names={name})],
    )


def run(blocks, first=fd.EAST, bearing=90.0, stated=None, stated_side=None):
    return fd.route_directions(9, blocks, first, bearing, stated, stated_side)


def divided(start, end, y=0.0, first_id=1, apart=30.0):
    """An east-west freeway: the eastbound side at `y`, digitised west, the
    westbound `apart` metres north of it, digitised west too."""
    return [block(first_id, [(end, y), (start, y)]), block(first_id + 1, [(end, y + apart), (start, y + apart)])]


class DerivationTests(unittest.TestCase):
    def test_a_divided_route_keeps_right_whatever_way_it_is_digitised(self):
        # protects=AC 10's divided route: each carriageway gets the direction traffic keeping right has, for every combination of digitising orders; fails_when=vertex order decides, or left and right are swapped; no_claim=straight parallel lines
        for flip_first in (False, True):
            for flip_second in (False, True):
                south, north = [(0, 0), (3000, 0)], [(0, 30), (3000, 30)]
                result = run([block(1, south[::-1] if flip_first else south),
                              block(2, north[::-1] if flip_second else north)])
                self.assertEqual(result.members, {fd.EAST: [1], fd.WEST: [2]})
                self.assertTrue(result.is_written)

    def test_the_bearing_names_the_way(self):
        # protects=the per-route compass table: a north-south pair, and a route signed north that runs west (the 238), are named by the table's bearing; fails_when=names come from the map alone; no_claim=that the table's own entries are the signed ones (Caltrans's field, by hand)
        north_south = run([block(1, [(0, 0), (0, 3000)]), block(2, [(30, 0), (30, 3000)])], fd.NORTH, 0.0)
        self.assertEqual(north_south.members, {fd.NORTH: [2], fd.SOUTH: [1]})
        west_as_north = run(divided(0, 3000), fd.NORTH, 270.0)
        self.assertEqual(west_as_north.members, {fd.NORTH: [2], fd.SOUTH: [1]})

    def test_an_undivided_stretch_is_in_no_direction(self):
        # protects=AC 10's undivided stretch: one line that both carriageways run into is in neither direction, and a route with more than 2% of it is not written; fails_when=the line is given to one side; no_claim=a line joined to one carriageway only would take its way
        sides = [block(1, [(0, 0), (3000, 0)]), block(2, [(0, 30), (3000, 30)])]
        meet = [block(3, [(3000, 0), (3100, 15)]), block(4, [(3000, 30), (3100, 15)])]
        result = run(sides + meet + [block(5, [(3100, 15), (4000, 15)])])
        self.assertEqual(result.members, {fd.EAST: [1, 3], fd.WEST: [2, 4]})
        self.assertEqual(result.unassigned, [5])
        self.assertFalse(result.is_written)

    def test_carriageways_that_swap_sides_far_apart_follow_through(self):
        # protects=the I-5's case: past a node where the two carriageways cross, 400 m apart with nothing beside them, each keeps the direction it came in with; fails_when=the stretch is left out, or the crossing hands on the other side's way; no_claim=one made-up crossing
        blocks = [block(1, [(0, 0), (3000, 0)]), block(2, [(0, 40), (3000, 40)]),
                  block(3, [(3000, 0), (3100, 20)]), block(4, [(3000, 40), (3100, 20)]),
                  block(5, [(3100, 20), (4000, 200), (6000, 200)]), block(6, [(3100, 20), (4000, -200), (6000, -200)])]
        result = run(blocks)
        self.assertEqual(result.members, {fd.EAST: [1, 3, 5], fd.WEST: [2, 4, 6]})

    def test_carpool_lines_are_left_out(self):
        # protects=the opposite-side search ignores a carpool line in the median, and the line itself is in no direction; fails_when=it votes or is assigned; no_claim=ramps never reach here: the build keeps S1100 edges only as freeways (asserted)
        result = run(divided(0, 3000) + [block(3, [(0, 15), (3000, 15)], name="I-9 Hov")])
        self.assertEqual((result.members, result.unassigned), ({fd.EAST: [1], fd.WEST: [2]}, [3]))
        with open(os.path.join(HERE, "build-region-streets.py"), encoding="utf-8") as handle:
            self.assertIn('FREEWAY_MTFCC = "S1100"', handle.read())

    def test_a_truck_roadway_beside_the_main_one_goes_the_same_way(self):
        # protects=counting lines on each side, not taking the nearest: four roadways, two each way, are split two and two; fails_when=an inner roadway takes its nearest neighbour for the opposite side; no_claim=equal pairs
        lines = [block(i, [(0, y), (3000, y)]) for i, y in ((1, 0), (2, 20), (3, 45), (4, 65))]
        self.assertEqual(run(lines).members, {fd.EAST: [1, 2], fd.WEST: [3, 4]})

    def test_two_carriageways_joined_at_the_end_are_told_apart(self):
        # protects=a freeway whose two sides TIGER joins into one line where it ends: a turn at a node splits it, and a block that turns back inside itself is in no direction; fails_when=both sides get one name; no_claim=sharp turns only
        joined = run([block(1, [(0, 0), (3000, 0)]), block(2, [(3000, 0), (0, 5)])])
        self.assertEqual(joined.members, {fd.EAST: [1], fd.WEST: [2]})
        inside = run([block(1, [(0, 0), (3000, 0)]), block(2, [(0, 30), (3000, 30)]),
                      block(3, [(3000, 0), (3200, 15), (3000, 30)])])
        self.assertEqual((inside.members, inside.unassigned), ({fd.EAST: [1], fd.WEST: [2]}, [3]))

    def test_stated_chains_win_and_must_exist(self):
        # protects=STATED: a named chain takes its stated direction (or none) over its votes, and a block that is not in the route fails the build; fails_when=an exception is ignored or goes stale silently; no_claim=that the stated directions are right
        self.assertEqual(run(divided(0, 3000), stated={1: fd.WEST, 2: None}).members, {fd.EAST: [], fd.WEST: [1]})
        with self.assertRaises(ValueError):
            run(divided(0, 3000), stated={99: fd.EAST})

    def test_uneven_directions_are_not_written(self):
        # protects=the spec's 10% line: a route whose two sides differ by more is in the file without directions, one under it has them; fails_when=the line is dropped or measured wrong; no_claim=made-up lengths
        def sides(shorter):
            return run([block(1, [(0, 0), (3000, 0)]), block(2, [(0, 30), (shorter, 30)])])
        self.assertTrue(sides(2750).is_written)
        self.assertFalse(sides(2650).is_written)
        self.assertEqual(fd.encode(2, 7, [sides(2650)]), b"MBRD" + struct.pack("<HIHHHBI", 1, 7, 2, 1, 9, 0, 0))

    def test_side_roadways(self):
        # protects=#280 D6's rule: beside a long carriageway, a busway in the median and an outer truck roadway are side roadways and the carriageways are not; of two roadways of like length the outer is; fails_when=main lanes are left out, the inner of a like pair is, or a side roadway counts; no_claim=made-up lines; the hand-set chains are Caltrans's
        main = divided(0, 20000, apart=60.0)
        busway = [block(3, [(5000, 20), (7000, 20)]), block(4, [(5000, 40), (7000, 40)])]
        truck = [block(5, [(12000, -25), (14000, -25)])]
        self.assertEqual(run(main + busway + truck).side, [3, 4, 5])
        pairs = divided(0, 3000) + [block(3, [(0, -20), (2500, -20)]), block(4, [(0, 50), (2500, 50)])]
        self.assertEqual(run(pairs).side, [3, 4])
        self.assertEqual(run(divided(0, 3000)).side, [])

    def test_a_single_line_is_a_side_roadway_only_beside_the_main_lanes(self):
        # protects=a carpool line, and a stated two-way line beside the carriageways, are side roadways, while an undivided stretch with nothing beside it is main lanes; fails_when=an undivided bridge is left out of a freeway's length, or a two-way busway counts; no_claim=made-up lines
        sides = divided(0, 3000)
        self.assertEqual(run(sides + [block(3, [(0, 15), (3000, 15)], name="I-9 Hov")]).side, [3])
        self.assertEqual(run(sides + [block(3, [(500, -40), (2500, -40)])], stated={3: None}).side, [3])
        meet = [block(3, [(3000, 0), (3100, 15)]), block(4, [(3000, 30), (3100, 15)]), block(5, [(3100, 15), (6000, 15)])]
        undivided = run([block(1, [(0, 0), (3000, 0)]), block(2, [(0, 30), (3000, 30)])] + meet)
        self.assertEqual((undivided.unassigned, undivided.side), ([5], []))

    def test_stated_sides_win_and_must_exist(self):
        # protects=STATED_SIDE: it turns the rule round both ways, and a block not in the route fails the build; fails_when=ignored or stale silently; no_claim=that it is right
        pair = divided(0, 3000) + [block(3, [(0, -20), (2500, -20)]), block(4, [(0, 50), (2500, 50)])]
        self.assertEqual(run(pair, stated_side={3: False, 1: True}).side, [1, 4])
        with self.assertRaises(ValueError):
            run(pair, stated_side={99: True})

    def assert_refused(self, blocks, *parts, **stated):
        """The build fails with a message holding every one of `parts`."""
        with self.assertRaises(ValueError) as caught:
            run(blocks, **stated)
        for part in ("route 9", *parts):
            self.assertIn(part, str(caught.exception))

    def test_a_stated_block_on_a_carpool_line_is_refused(self):
        # protects=no hand-set entry is passed over in silence: one on a carpool line, in either table, fails naming the route and block; fails_when=the entry is ignored; no_claim=made-up lines
        blocks = divided(0, 3000) + [block(3, [(0, 15), (3000, 15)], name="I-9 Hov")]
        self.assert_refused(blocks, "STATED block 3", "carpool", stated={3: fd.EAST})
        self.assert_refused(blocks, "STATED_SIDE block 3", "carpool", stated_side={3: False})

    def test_a_stated_block_that_turns_back_is_refused(self):
        # protects=an entry on a block that holds both carriageways, which is in no chain, fails in either table; fails_when=the entry is ignored; no_claim=made-up lines
        blocks = [block(1, [(0, 0), (3000, 0)]), block(2, [(0, 30), (3000, 30)]),
                  block(3, [(3000, 0), (3200, 15), (3000, 30)])]
        self.assert_refused(blocks, "STATED block 3", "turns back", stated={3: fd.EAST})
        self.assert_refused(blocks, "STATED_SIDE block 3", "turns back", stated_side={3: True})

    def test_stated_blocks_of_one_chain_must_agree(self):
        # protects=two entries that land in one chain with different values fail in either table, None included, and two that agree pass; fails_when=the first one wins; no_claim=made-up lines
        blocks = [block(1, [(0, 0), (3000, 0)]), block(3, [(3000, 0), (6000, 0)]), block(2, [(0, 30), (6000, 30)])]
        self.assert_refused(blocks, "block 3", "block 1", "same chain", stated={1: fd.EAST, 3: fd.WEST})
        self.assert_refused(blocks, "block 3", "block 1", "same chain", stated={1: fd.EAST, 3: None})
        self.assert_refused(blocks, "block 3", "block 1", "same chain", stated_side={1: True, 3: False})
        self.assertEqual(run(blocks, stated={1: fd.WEST, 3: fd.WEST}).members[fd.WEST], [1, 2, 3])

    def test_a_stated_direction_the_route_lacks_is_refused(self):
        # protects=a compass code outside the route's signed pair fails naming the block; fails_when=it fails later without saying where, or is written; no_claim=that a code of the pair is right
        self.assert_refused(divided(0, 3000), "block 1", stated={1: fd.NORTH})

    def test_a_stated_route_that_is_not_in_the_data_is_refused(self):
        # protects=a STATED or STATED_SIDE key for a route the region does not have fails naming the route and its blocks; fails_when=the entry is never read; no_claim=other regions' keys, which that region's build checks
        blocks = [types.SimpleNamespace(**{**vars(b), "route": 5}) for b in divided(0, 3000)]
        for table in ("STATED", "STATED_SIDE"):
            with mock.patch.multiple(fd, STATED={}, STATED_SIDE={}), mock.patch.object(fd, table, {2: {77: {123: None}}}):
                with self.assertRaises(ValueError) as caught:
                    fd.region_directions(2, blocks)
            for part in ("route 77", table + " ", "123"):
                self.assertIn(part, str(caught.exception))

    def test_the_result_does_not_depend_on_input_order(self):
        # protects=a reproducible sidecar; fails_when=block order changes the bytes; no_claim=one reversal
        blocks = divided(0, 3000) + divided(3000, 6000, first_id=3)
        self.assertEqual(fd.encode(2, 7, [run(blocks)]), fd.encode(2, 7, [run(blocks[::-1])]))


class BundledSidecarTests(unittest.TestCase):
    FILES = {"la": "la-county", "bay": "bay-area"}

    def test_each_names_its_street_files_stamp(self):
        # protects=E5: both bundled sidecars carry their street file's dataset stamp and region id; fails_when=one file is rebuilt without the other; no_claim=contents
        for stem in self.FILES.values():
            with open(os.path.join(RESOURCES, f"{stem}-streets.bin"), "rb") as handle:
                streets = handle.read(12)
            with open(os.path.join(RESOURCES, f"{stem}-directions.bin"), "rb") as handle:
                sidecar = handle.read(12)
            self.assertEqual(sidecar[:6], b"MBRD\x01\x00")
            self.assertEqual(sidecar[6:12], streets[6:12])

    def test_rebuilds_byte_identical(self):
        # protects=the committed sidecars are the script's output; fails_when=either was made by other code or the build is not reproducible; no_claim=skips without the cache; the 2026 vintage only
        if not os.path.exists(os.path.join(ROOT, "build", "region-streets-cache", "tl_2026_06013_edges.zip")):
            self.skipTest("build/region-streets-cache/ lacks the TIGER files")
        out = os.path.join(ROOT, "build", "freeway-directions-test")
        os.makedirs(out, exist_ok=True)
        for region, stem in self.FILES.items():
            subprocess.run([sys.executable, os.path.join(HERE, "build-region-streets.py"),
                            os.path.join(out, f"{stem}-streets.bin"), "--region", region],
                           check=True, capture_output=True)
            with open(os.path.join(out, f"{stem}-directions.bin"), "rb") as built, \
                    open(os.path.join(RESOURCES, f"{stem}-directions.bin"), "rb") as committed:
                self.assertEqual(built.read(), committed.read())


if __name__ == "__main__":
    unittest.main()
