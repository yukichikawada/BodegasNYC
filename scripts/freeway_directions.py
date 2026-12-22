"""Which way each freeway block's traffic runs, which blocks are side roadways,
and the sidecar that says so (#280 PR 0). Used by `scripts/build-region-streets.py`, which writes a
region's street file and its sidecar in one run.

A street file (format 3) has no direction: TIGER/Line has no one-way field,
and a block's vertices run in digitising order. A divided freeway is two
lines, one per carriageway, so direction is derived from geometry, one route
at a time:

1. Chains. A route's blocks are joined end to end at every node exactly two
   of them touch, unless the road turns back there by more than
   `HAIRPIN_DEGREES` (where a freeway ends, TIGER can join its two
   carriageways into one line). A block that turns back inside itself holds
   both carriageways and is in no direction. Blocks named as carpool lanes
   (`HOV_NAME`) are left out of everything and are in no direction.
2. Which way a chain is driven. Every `SAMPLE_METERS` along it, the route's
   other lines running the same way (within `PARALLEL_DEGREES`) within
   `ACROSS_METERS` are counted on its left and on its right. Traffic keeps
   right, so a carriageway has more of the route on its left: more on the
   left votes for vertex order, more on the right against it, equal counts
   for neither. The chain takes the way `MAJORITY` of its votes agree on,
   when it has at least `MINIMUM_VOTES` and they are at least `VOTING_SHARE`
   of its samples (a crossing alone must not settle a long chain). (Counting lines, not taking the nearest,
   keeps a truck or bus roadway beside the main one from voting wrong.)
3. Where three or more blocks meet, chains run straight into each other
   (within `THROUGH_DEGREES`) and traffic runs on. A chain with no majority
   takes the way of the decided chains it runs straight into, when all of
   them agree. This is how the I-5's stretch with its carriageways apart and
   swapped is settled. Where they disagree the chain is one line for both
   ways, and is in no direction.
4. `STATED` gives the direction of the few chains the rules get wrong.
5. Which name that way has. `COMPASS` gives each route's signed pair. The
   route's longest decided chain is named by its displacement; each shorter
   one by the nearest named block within `NEAR_METERS` (the same name when it
   is driven the same way), else by its own displacement when that is at
   least `STRAIGHT_SHARE` of its length. Chains left over are tried again
   as long as others get names, then are in no direction.
6. Side roadways (#280 D6): a route's main lanes are its blocks less these. A
   chain is one when, for at least `SIDE_SHARE` of its samples, another
   chain of its direction runs beside it (within `BESIDE_METERS`) that is at
   least `MAIN_RATIO` times as long (a busway beside the whole carriageway),
   or that is on its left and not that much shorter (truck and local lanes
   run outside the main ones). A chain in no direction is one when directed
   lines run beside it; one with nothing beside it (an undivided stretch, a
   double-deck bridge) is main lanes. Carpool lines are always side
   roadways. `STATED_SIDE` corrects the rule by hand.
7. Every route is in the file. Its directions are written only when at least `MINIMUM_ASSIGNED` of its length is
   in a direction and its two directions' lengths are within
   `MAXIMUM_DIFFERENCE` of each other (of the longer); without them it has
   its side roadways only.

Sidecar layout, little-endian:
    header:    b"MBRD", UInt16 format version (1), UInt32 dataset stamp of
               the street file it was made with, UInt16 region id, UInt16
               route count
    per route, by id: UInt16 route id, UInt8 direction count (2 or 0), per
               direction, by compass code: UInt8 compass code (0 north,
               1 east, 2 south, 3 west), UInt32 block count, that many UInt32
               block ids (ascending); then the side roadways: UInt32 block
               count (may be 0), that many UInt32 block ids (ascending)
The street file is not touched, so its dataset stamp does not move.
"""

import math
import struct

MAGIC = b"MBRD"
FORMAT_VERSION = 1

NORTH, EAST, SOUTH, WEST = 0, 1, 2, 3
COMPASS_NAMES = {NORTH: "northbound", EAST: "eastbound", SOUTH: "southbound", WEST: "westbound"}

SAMPLE_METERS = 50.0
ACROSS_METERS = 100.0
PARALLEL_DEGREES = 30.0
HAIRPIN_DEGREES = 90.0
THROUGH_DEGREES = 45.0
MINIMUM_VOTES = 3
VOTING_SHARE = 0.25
MAJORITY = 0.9
NEAR_METERS = 400.0
STRAIGHT_SHARE = 0.4
BESIDE_METERS = 150.0
MAIN_RATIO = 7.0
SIDE_SHARE = 0.5
MINIMUM_ASSIGNED = 0.98
MAXIMUM_DIFFERENCE = 0.10
HOV_NAME = "Hov"

NORTH_SOUTH = (NORTH, 0.0)
EAST_WEST = (EAST, 90.0)

# Per region id, per route id: (the first of its two directions, the bearing
# that direction makes overall, in degrees from north). The pairs are the
# `Direction` field of Caltrans's State Highway Network postmiles (NB/SB or
# EB/WB), read 2026-12-21. The 238 is signed north while it runs west.
COMPASS = {
    2: {
        2: EAST_WEST, 5: NORTH_SOUTH, 10: EAST_WEST, 14: NORTH_SOUTH, 47: NORTH_SOUTH, 57: NORTH_SOUTH,
        60: EAST_WEST, 71: NORTH_SOUTH, 91: EAST_WEST, 101: NORTH_SOUTH, 103: NORTH_SOUTH, 105: EAST_WEST,
        110: NORTH_SOUTH, 118: EAST_WEST, 134: EAST_WEST, 170: NORTH_SOUTH, 210: EAST_WEST, 405: NORTH_SOUTH,
        605: NORTH_SOUTH, 710: NORTH_SOUTH,
    },
    3: {
        1: NORTH_SOUTH, 4: EAST_WEST, 13: NORTH_SOUTH, 17: NORTH_SOUTH, 24: EAST_WEST, 80: EAST_WEST,
        84: NORTH_SOUTH, 85: NORTH_SOUTH, 87: NORTH_SOUTH, 92: EAST_WEST, 101: NORTH_SOUTH, 160: NORTH_SOUTH,
        205: EAST_WEST, 237: EAST_WEST, 238: (NORTH, 270.0), 242: NORTH_SOUTH, 280: NORTH_SOUTH,
        380: EAST_WEST, 580: EAST_WEST, 680: NORTH_SOUTH, 880: NORTH_SOUTH, 980: EAST_WEST,
    },
}

# Per region id, per route id: a block of a chain and that chain's direction,
# None for one line both ways, for the chains the rules above get wrong. The
# west end of the I-10's busway (longitude -118.24 to -118.17) runs beside the
# freeway, not in its middle, first with its two sides swapped and then as one
# line. The directions are Caltrans's postmiles' (above).
# The I-80's chain is westbound, past an interchange, with everything on its
# right.
STATED = {
    2: {10: {241132652: EAST, 141622834: WEST, 142734072: None}},
    3: {80: {124995126: WEST}},
}

# Per region id, per route id: a block of a chain and whether that chain is a
# side roadway, where the rule above disagrees with Caltrans. The postmiles of
# the I-5's truck lanes are a supplemental route (`RteSuffix` S); the other
# two pairs have postmiles on the main one only.
STATED_SIDE = {
    2: {5: {142045563: True}},
    3: {85: {638147641: False, 638148281: True}, 580: {124989263: False, 124989265: True}},
}


def heading(p, q):
    """The angle of `p` to `q`, radians from east."""
    return math.atan2(q[1] - p[1], q[0] - p[0])


def turn(a, b):
    """The angle between two headings, degrees, 0 to 180."""
    return abs((math.degrees(b - a) + 180) % 360 - 180)


class Line:
    """A freeway block in metres on its region's plane."""

    __slots__ = ("id", "points", "nodes", "length", "hov", "turns_back")

    def __init__(self, block, scale_x):
        self.id = block.id
        self.points = []
        for lon, lat in block.vertices:
            point = (lon * scale_x, lat * 110_540.0)
            if not self.points or point != self.points[-1]:
                self.points.append(point)
        self.nodes = (block.start_node, block.end_node)
        self.length = block.length
        self.hov = any(HOV_NAME in name.split() for edge in block.edges for name in edge.names)
        self.turns_back = turn(self.leaving(0), self.leaving(1)) < 180 - HAIRPIN_DEGREES and any(
            turn(heading(a, b), heading(b, c)) > HAIRPIN_DEGREES
            for a, b, c in zip(self.points, self.points[1:], self.points[2:])
        )

    def leaving(self, end):
        """The heading away from the node at `end` (0 first, 1 last)."""
        if end == 0:
            return heading(self.points[0], self.points[1])
        return heading(self.points[-1], self.points[-2])

    def samples(self, spacing=SAMPLE_METERS):
        """(point, unit vector in vertex order) every `spacing` metres."""
        due = min(spacing, sum(math.dist(p, q) for p, q in zip(self.points, self.points[1:]))) / 2
        for p, q in zip(self.points, self.points[1:]):
            length = math.dist(p, q)
            unit = ((q[0] - p[0]) / length, (q[1] - p[1]) / length)
            while due < length:
                yield (p[0] + unit[0] * due, p[1] + unit[1] * due), unit
                due += spacing
            due -= length


class Edges:
    """The lines' edges in square cells, for lookups near a point."""

    def __init__(self, lines, cell):
        self.cell = cell
        self.cells = {}
        for line in lines:
            for index, (p, q) in enumerate(zip(line.points, line.points[1:])):
                for key in self._keys(min(p[0], q[0]), min(p[1], q[1]), max(p[0], q[0]), max(p[1], q[1])):
                    self.cells.setdefault(key, []).append((line, index))

    def _keys(self, min_x, min_y, max_x, max_y):
        for x in range(int(min_x // self.cell), int(max_x // self.cell) + 1):
            for y in range(int(min_y // self.cell), int(max_y // self.cell) + 1):
                yield x, y

    def near(self, point, radius):
        found = set()
        for key in self._keys(point[0] - radius, point[1] - radius, point[0] + radius, point[1] + radius):
            found.update((line.id, index, line) for line, index in self.cells.get(key, ()))
        return [(line, index) for _, index, line in found]


def lines_across(edges, line, point, unit, reach):
    """The ids of the route's other lines crossing the perpendicular at
    `point` within `reach` metres, on the left and on the right."""
    left, right = set(), set()
    for other, index in edges.near(point, reach):
        if other is line:
            continue
        p, q = other.points[index], other.points[index + 1]
        before = (p[0] - point[0]) * unit[0] + (p[1] - point[1]) * unit[1]
        after = (q[0] - point[0]) * unit[0] + (q[1] - point[1]) * unit[1]
        if (before > 0) == (after > 0):
            continue
        if abs(after - before) < math.cos(math.radians(PARALLEL_DEGREES)) * math.dist(p, q):
            continue
        t = before / (before - after)
        x = p[0] + (q[0] - p[0]) * t - point[0]
        y = p[1] + (q[1] - p[1]) * t - point[1]
        offset = unit[0] * y - unit[1] * x
        if 0 < abs(offset) <= reach:
            (left if offset > 0 else right).add(other.id)
    return left, right


class Chain:
    """Blocks end to end: [(Line, 1 in vertex order, -1 against it)]. `way`
    is 1 when traffic runs in the chain's order, -1 against it, 0 unknown."""

    def __init__(self, members):
        self.members = members
        self.length = sum(line.length for line, _ in members)
        self.way = 0
        self.compass = None

    def end(self, last):
        """(node, heading leaving it into the chain) at the last or first end."""
        line, sign = self.members[-1 if last else 0]
        end = int((sign > 0) == last)
        return line.nodes[end], line.leaving(end)

    def state(self, compass, first, bearing):
        """Takes a stated `compass`, and the way it is driven from where the
        chain leads."""
        self.compass = compass
        if compass is not None:
            self.way = 1
            x, y = self.displacement()
            along = x * math.sin(math.radians(bearing)) + y * math.cos(math.radians(bearing))
            self.way = 1 if (along > 0) == (compass == first) else -1

    def displacement(self):
        """First to last point, in the way traffic runs."""
        first, first_sign = self.members[0]
        last, last_sign = self.members[-1]
        start = first.points[0 if first_sign > 0 else -1]
        end = last.points[-1 if last_sign > 0 else 0]
        return ((end[0] - start[0]) * self.way, (end[1] - start[1]) * self.way)


def make_chains(lines):
    """`lines` as Chains (step 1)."""
    touching = {}
    for line in lines:
        for end in (0, 1):
            touching.setdefault(line.nodes[end], []).append((line, end))

    def following(line, end):
        """The (line, end it is entered at) the road continues on."""
        here = touching[line.nodes[end]]
        if line.turns_back or len(here) != 2:
            return None
        other, entered = here[1] if here[0] == (line, end) else here[0]
        if other is line or other.turns_back:
            return None
        if 180 - turn(line.leaving(end), other.leaving(entered)) > HAIRPIN_DEGREES:
            return None
        return other, entered

    seen = set()
    chains = []
    for seed in sorted(lines, key=lambda line: line.id):
        if seed.id in seen:
            continue
        seen.add(seed.id)
        sides = []
        for end in (0, 1):
            side, step = [], following(seed, end)
            while step and step[0].id not in seen:
                line, entered = step
                seen.add(line.id)
                # Leaving the seed's first end, the chain runs the other way.
                side.append((line, 1 if (entered == 0) == (end == 1) else -1))
                step = following(line, 1 - entered)
            sides.append(side)
        chains.append(Chain(sides[0][::-1] + [(seed, 1)] + sides[1]))
    return chains


def vote(chain, edges):
    """Sets `way` by which side the rest of the route is on (step 2)."""
    forward = backward = samples = 0
    for line, sign in chain.members:
        for point, unit in line.samples():
            samples += 1
            left, right = map(len, lines_across(edges, line, point, unit, ACROSS_METERS))
            if left != right:
                if (left > right) == (sign > 0):
                    forward += 1
                else:
                    backward += 1
    votes = forward + backward
    if votes >= max(MINIMUM_VOTES, VOTING_SHARE * samples) and max(forward, backward) >= MAJORITY * votes:
        chain.way = 1 if forward > backward else -1


def straight_through(legs, leg):
    """The legs of a node `leg` runs straight into. `legs` are (chain, last,
    heading leaving the node). Where two lines cross at one node (two legs on
    each side) only the partner of the straighter pairing."""
    ahead = [other for other in legs if 180 - turn(leg[2], other[2]) <= THROUGH_DEGREES]
    beside = [other for other in legs if other is not leg and turn(leg[2], other[2]) <= THROUGH_DEGREES]
    if len(ahead) == 2 and len(beside) == 1:
        def bend(first, second):
            return 180 - turn(first[2], second[2])
        a, b = ahead
        return [a] if bend(leg, a) + bend(beside[0], b) <= bend(leg, b) + bend(beside[0], a) else [b]
    return ahead


def node_legs(chains):
    """Every chain end by its node: node to [(chain, last, heading)]."""
    legs = {}
    for chain in chains:
        for last in (False, True):
            node, leaving = chain.end(last)
            legs.setdefault(node, []).append((chain, last, leaving))
    return legs


def runs_into(chain, legs):
    """[(chain, 1 when it runs on in the same order, else -1)] for every
    chain `chain` runs straight into, at either end."""
    found = []
    for last in (False, True):
        here = legs[chain.end(last)[0]]
        mine = next(leg for leg in here if leg[0] is chain and leg[1] == last)
        # Traffic goes in at one leg and out at the other.
        found += [(other, -1 if other_last == last else 1)
                  for other, other_last, _ in straight_through(here, mine) if other is not chain]
    return found


def longest_first(chains):
    return sorted(chains, key=lambda chain: (-chain.length, chain.members[0][0].id))


def follow_agreement(chains, legs):
    """Chains with no vote take the way every decided chain they run into
    agrees on (step 3)."""
    while True:
        settled = []
        for chain in chains:
            if chain.way == 0:
                ways = {other.way * order for other, order in runs_into(chain, legs) if other.way != 0}
                if len(ways) == 1:
                    settled.append((chain, ways.pop()))
        if not settled:
            return
        for chain, way in settled:
            chain.way = way


def name_chains(chains, first, bearing):
    """Sets each decided chain's `compass` (step 5)."""
    axis = (math.sin(math.radians(bearing)), math.cos(math.radians(bearing)))
    opposite = (first + 2) % 4
    named = []
    travel = {}

    def name(chain):
        """`chain`'s compass code, or None while it can't be told."""
        x, y = chain.displacement()
        along = x * axis[0] + y * axis[1]
        by_displacement = first if along > 0 else opposite
        if not named:
            return by_displacement if along else None
        votes = {first: 0, opposite: 0}
        edges = Edges(named, NEAR_METERS)
        for line, sign in chain.members:
            for point, unit in line.samples(4 * SAMPLE_METERS):
                nearest = nearest_edge(edges, point)
                if nearest is None:
                    continue
                other, index = nearest
                p, q = other.points[index], other.points[index + 1]
                way, compass = travel[other.id]
                dot = (unit[0] * (q[0] - p[0]) + unit[1] * (q[1] - p[1])) * sign * chain.way * way
                votes[compass if dot > 0 else (compass + 2) % 4] += 1
        best = max(votes, key=votes.get)
        if votes[best] and votes[best] >= MAJORITY * sum(votes.values()):
            return best
        return by_displacement if abs(along) >= STRAIGHT_SHARE * chain.length else None

    waiting = longest_first(chain for chain in chains if chain.way != 0)
    progress = True
    while waiting and progress:
        progress = False
        for chain in waiting:
            chain.compass = name(chain)
            if chain.compass is None:
                continue
            progress = True
            for line, sign in chain.members:
                named.append(line)
                travel[line.id] = (sign * chain.way, chain.compass)
        waiting = [chain for chain in waiting if chain.compass is None]


def nearest_edge(edges, point):
    best = None
    for line, index in edges.near(point, NEAR_METERS):
        p, q = line.points[index], line.points[index + 1]
        x, y = q[0] - p[0], q[1] - p[1]
        t = max(0, min(1, ((point[0] - p[0]) * x + (point[1] - p[1]) * y) / (x * x + y * y)))
        found = (math.dist(point, (p[0] + x * t, p[1] + y * t)), line.id, index)
        if found[0] <= NEAR_METERS and (best is None or found < best[0]):
            best = (found, line)
    return (best[1], best[0][2]) if best else None


def side_chains(chains, lines):
    """The chains that are side roadways (step 6). `chains` have their `way`
    and `compass`, or `compass` None; `lines` are all of theirs."""
    edges = Edges(lines, BESIDE_METERS)
    of = {line.id: chain for chain in chains for line, _ in chain.members}
    side = []
    for chain in chains:
        yields = samples = 0
        for line, sign in chain.members:
            for point, unit in line.samples():
                samples += 1
                left, right = lines_across(edges, line, point, unit, BESIDE_METERS)
                if sign * chain.way < 0:
                    left, right = right, left
                yields += side_here(chain, {id(of[i]): of[i] for i in left}, {id(of[i]): of[i] for i in right})
        if yields >= SIDE_SHARE * samples:
            side.append(chain)
    return side


def side_here(chain, left, right):
    """Whether `chain` is a side roadway where `left` and `right` (chains by
    identity) are beside it."""
    if chain.compass is None:
        return any(other.compass is not None for other in [*left.values(), *right.values()])
    for others, is_left in ((left, True), (right, False)):
        for other in others.values():
            if other is chain or other.compass != chain.compass:
                continue
            if other.length >= MAIN_RATIO * chain.length:
                return True
            if is_left and chain.length < MAIN_RATIO * other.length:
                return True
    return False


class RouteDirections:
    """One route's result: block ids per compass code, and lengths."""

    def __init__(self, route_id, compass, blocks, first, side=()):
        self.route_id = route_id
        self.members = {code: [] for code in sorted((first, (first + 2) % 4))}
        self.meters = dict.fromkeys(self.members, 0.0)
        self.total = sum(block.length for block in blocks)
        self.unassigned = []
        self.side = sorted(side)
        self.side_meters = sum(block.length for block in blocks if block.id in side)
        for block in sorted(blocks, key=lambda b: b.id):
            code = compass.get(block.id)
            if code is None:
                self.unassigned.append(block.id)
            else:
                self.members[code].append(block.id)
                self.meters[code] += block.length

    @property
    def assigned_share(self):
        return sum(self.meters.values()) / self.total

    @property
    def difference(self):
        """How much shorter the shorter direction is, of the longer."""
        longest = max(self.meters.values())
        return (longest - min(self.meters.values())) / longest if longest else 1.0

    @property
    def is_written(self):
        return self.assigned_share >= MINIMUM_ASSIGNED and self.difference <= MAXIMUM_DIFFERENCE


def check_stated(route_id, blocks, lines, chains, table, entries):
    """Raises ValueError, naming the route and block, for an entry of a
    hand-set `table` that would be passed over: a block not in the route, on a
    carpool line or in a block that turns back, or two blocks of one chain
    given different values."""
    known = {block.id for block in blocks}
    carpool = known - {line.id for line in lines}
    of = {line.id: chain for chain in chains for line, _ in chain.members}
    said = {}
    for block, value in sorted(entries.items()):
        where = f"route {route_id}: {table} block {block}"
        if block not in known:
            raise ValueError(f"{where} is not in the route")
        if block in carpool:
            raise ValueError(f"{where} is on a carpool line, which is always a side roadway in no direction")
        if block not in of:
            raise ValueError(f"{where} turns back inside itself, so it is in no chain")
        other, before = said.setdefault(id(of[block]), (block, value))
        if before != value:
            raise ValueError(f"{where} says {value}, but block {other} of the same chain says {before}")


def route_directions(route_id, blocks, first, bearing, stated=None, stated_side=None):
    """The directions of one route's `blocks` (steps 1 to 6). `stated` and
    `stated_side` entries that could not take effect raise ValueError
    (`check_stated`)."""
    stated, stated_side = stated or {}, stated_side or {}
    latitudes = [lat for block in blocks for _, lat in block.vertices]
    middle = (min(latitudes) + max(latitudes)) / 2
    scale_x = math.cos(math.radians(middle)) * 111_320.0
    lines = [Line(block, scale_x) for block in blocks]
    lines = [line for line in lines if not line.hov]
    edges = Edges(lines, ACROSS_METERS)
    # A block holding both carriageways hands on no way, and takes none.
    chains = [chain for chain in make_chains(lines) if not chain.members[0][0].turns_back]
    check_stated(route_id, blocks, lines, chains, "STATED", stated)
    check_stated(route_id, blocks, lines, chains, "STATED_SIDE", stated_side)
    for block, code in stated.items():
        if code not in (None, first, (first + 2) % 4):
            raise ValueError(f"route {route_id}: STATED gives block {block} direction {code}, which the route does not have")
    compass = {}
    derived = []
    for chain in chains:
        said = [stated[line.id] for line, _ in chain.members if line.id in stated]
        if said:
            compass.update((line.id, said[0]) for line, _ in chain.members)
            chain.state(said[0], first, bearing)
        else:
            vote(chain, edges)
            derived.append(chain)
    follow_agreement(derived, node_legs(derived))
    name_chains(derived, first, bearing)
    compass.update((line.id, chain.compass) for chain in derived for line, _ in chain.members)
    found = {id(chain) for chain in side_chains(chains, [line for chain in chains for line, _ in chain.members])}
    side = set()
    for chain in chains:
        said = [stated_side[line.id] for line, _ in chain.members if line.id in stated_side]
        if said[0] if said else id(chain) in found:
            side.update(line.id for line, _ in chain.members)
    side |= {block.id for block in blocks} - {line.id for line in lines}
    return RouteDirections(route_id, compass, blocks, first, side)


def region_directions(region_id, blocks):
    """Every route's `RouteDirections`, by route id. `blocks` are the build's;
    a route missing from `COMPASS` raises KeyError."""
    routes = {}
    for block in blocks:
        if block.route is not None:
            routes.setdefault(block.route, []).append(block)
    for table, entries in (("STATED", STATED), ("STATED_SIDE", STATED_SIDE)):
        for route_id, stated in entries.get(region_id, {}).items():
            if route_id not in routes:
                raise ValueError(f"route {route_id}: {table} has blocks {sorted(stated)}, but the region has no such route")
    return [
        route_directions(
            route_id, routes[route_id], *COMPASS[region_id][route_id],
            stated=STATED.get(region_id, {}).get(route_id),
            stated_side=STATED_SIDE.get(region_id, {}).get(route_id),
        )
        for route_id in sorted(routes)
    ]


def encode(region_id, stamp, results):
    """The sidecar's bytes (step 7)."""
    data = bytearray(MAGIC)
    data += struct.pack("<HIHH", FORMAT_VERSION, stamp, region_id, len(results))
    for result in results:
        members = result.members if result.is_written else {}
        data += struct.pack("<HB", result.route_id, len(members))
        for code, ids in members.items():
            data += struct.pack(f"<BI{len(ids)}I", code, len(ids), *ids)
        data += struct.pack(f"<I{len(result.side)}I", len(result.side), *result.side)
    return bytes(data)


def print_report(results, names):
    print("freeway directions (route, km each way, unassigned, difference, directions written; side roadways):")
    total = unassigned = 0.0
    for result in results:
        lengths = ", ".join(f"{COMPASS_NAMES[code]} {meters / 1000:.3f}" for code, meters in result.meters.items())
        missing = result.total - sum(result.meters.values()) if result.unassigned else 0.0
        total += result.total
        unassigned += missing
        print(f"  {names[result.route_id]}: {lengths} km; unassigned {len(result.unassigned)} blocks, "
              f"{missing / 1000:.3f} km ({100 * missing / result.total:.2f}%); "
              f"difference {100 * result.difference:.2f}%; {'written' if result.is_written else 'NOT WRITTEN'}; "
              f"side {len(result.side)} blocks, {result.side_meters / 1000:.3f} km "
              f"({100 * result.side_meters / result.total:.2f}%)")
    blocks = sum(len(ids) for result in results for ids in result.members.values())
    missing_blocks = sum(len(result.unassigned) for result in results)
    print(f"  all routes: unassigned {missing_blocks} of {blocks + missing_blocks} blocks, "
          f"{unassigned / 1000:.3f} of {total / 1000:.3f} km ({100 * unassigned / total:.2f}%); "
          f"{sum(result.is_written for result in results)} of {len(results)} routes' directions written; "
          f"side {sum(result.side_meters for result in results) / 1000:.3f} km")
