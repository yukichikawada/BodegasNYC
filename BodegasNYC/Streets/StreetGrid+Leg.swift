import Foundation

// Lookups for the samples of one leg (#251 PR B2). A leg is sampled every
// 2 m and each sample looks up its nearest block among the edges of the 3x3
// cells around it, which in a dense city is a few hundred edges for every
// sample; nearly all of them are farther from the whole leg than the match
// radius, so no sample can match them. A `LegLookup` keeps, per home cell
// the leg's samples fall in, only the edges that come within the radius
// (plus a metre) of the leg, in the order `nearestEdge` reads them, and
// remembers each matched edge's metres along its block. A sample's answer
// is `nearestSegment`'s exactly: the edges dropped could not pass its radius
// test, and the edges kept are considered in the same order with the same
// arithmetic. A driven sample's freeway preference reads the same list, and
// a driven leg's direction check (#278) drops the edges running across the
// leg from it, so both answers skip them, as `nearestSegment` does with the
// same heading.
nonisolated extension StreetGrid {
    struct LegLookup {
        let filter: SegmentFilter
        /// A second filter whose nearest edge is also kept (a driven leg's
        /// freeways, eng A5); every block it admits must be one `filter`
        /// admits.
        let preferred: SegmentFilter?
        /// A driven leg's direction (#278): only edges it admits are kept.
        let heading: StreetGridCells.Heading?
        let radius: Double
        /// The leg in a local plane at its start, metres.
        fileprivate let origin: Coordinate
        fileprivate let scaleX: Double
        fileprivate let legEnd: (x: Double, y: Double)
        /// Per home cell, the edges (first vertices) a sample there reads.
        fileprivate var lists: [Int: [Int32]] = [:]
        /// `meters(at:edge:)` of each edge matched so far, by edge.
        fileprivate var along: [Int: Along] = [:]

        /// Edges further than this from the leg in its plane are dropped:
        /// the radius and a metre, against a sample's own plane being a few
        /// micrometres per metre off the leg's.
        fileprivate var reach: Double { radius + 1 }
    }

    func legLookup(
        from start: Coordinate,
        to end: Coordinate,
        within radius: Double,
        filter: SegmentFilter,
        preferring preferred: SegmentFilter? = nil,
        heading: StreetGridCells.Heading? = nil
    ) -> LegLookup {
        let scaleX = cos(start.latitude * .pi / 180) * Self.metersPerDegreeLongitudeAtEquator
        return LegLookup(
            filter: filter,
            preferred: preferred,
            heading: heading,
            radius: radius,
            origin: start,
            scaleX: scaleX,
            legEnd: (
                (end.longitude - start.longitude) * scaleX,
                (end.latitude - start.latitude) * Self.metersPerDegreeLatitude
            )
        )
    }

    /// `nearestSegment(to:within:filter:heading:)` for a sample on the leg
    /// `lookup` was made for, with `lookup.filter` and `lookup.heading`;
    /// `preferred` the same with `lookup.preferred` (`nil` when there is
    /// none, or no such block).
    func nearestSegments(
        to coordinate: Coordinate, in lookup: inout LegLookup
    ) -> (nearest: Match?, preferred: Match?) {
        let row = Int(((coordinate.latitude - cells.originLatitude) / Self.cellLatitudeDegrees).rounded(.down))
        let column = Int(((coordinate.longitude - cells.originLongitude) / Self.cellLongitudeDegrees).rounded(.down))
        guard row >= -1, row <= cells.rows, column >= -1, column <= cells.columns else { return (nil, nil) }
        let key = (row + 1) * (cells.columns + 2) + (column + 1)
        let list = lookup.lists[key] ?? candidates(row: row, column: column, for: lookup)
        lookup.lists[key] = list
        let scaleX = cos(coordinate.latitude * .pi / 180) * Self.metersPerDegreeLongitudeAtEquator
        var best = StreetGridCells.Best(
            point: coordinate, scaleX: scaleX, scaleY: Self.metersPerDegreeLatitude, radius: lookup.radius
        )
        var preferredBest = best
        for entry in list {
            let vertex = Int(entry)
            let segment = Int(vertexSegment[vertex])
            let ends = StreetGridCells.EdgeEnds(
                startLatitude: vertices.latitude(vertex), startLongitude: vertices.longitude(vertex),
                endLatitude: vertices.latitude(vertex + 1), endLongitude: vertices.longitude(vertex + 1)
            )
            best.consider(ends, vertex: vertex, physicalID: physicalIDs[segment])
            if let preferred = lookup.preferred, preferred.admits(kind: cells.kinds[segment]) {
                preferredBest.consider(ends, vertex: vertex, physicalID: physicalIDs[segment])
            }
        }
        return (match(best, &lookup), match(preferredBest, &lookup))
    }

    private func match(_ best: StreetGridCells.Best, _ lookup: inout LegLookup) -> Match? {
        guard best.vertex >= 0 else { return nil }
        let hit = StreetGridCells.EdgeHit(vertex: best.vertex, fraction: best.fraction, distance: best.distance)
        if let known = lookup.along[hit.vertex] { return match(hit, along: known) }
        let segment = Int(vertexSegment[hit.vertex])
        let walked = meters(at: Int(vertexStarts[segment + 1]) - 1, edge: hit.vertex)
        lookup.along[hit.vertex] = walked
        return match(hit, along: walked)
    }

    /// The edges `nearestEdge` reads for a sample in cell (`row`,
    /// `column`), in its order, that `lookup.filter` admits, that come
    /// within `lookup.reach` of the leg and that `lookup.heading` admits.
    private func candidates(row: Int, column: Int, for lookup: LegLookup) -> [Int32] {
        var list: [Int32] = []
        let filters = !lookup.filter.admitsAll
        for cellRow in max(0, row - 1) ... min(cells.rows - 1, row + 1) {
            let rowStart = cellRow * cells.columns
            let first = rowStart + max(0, column - 1)
            let last = rowStart + min(cells.columns - 1, column + 1)
            for slot in Int(cells.starts[first]) ..< Int(cells.starts[last + 1]) {
                let vertex = Int(cells.edges[slot])
                if filters, !lookup.filter.admits(kind: cells.kinds[Int(vertexSegment[vertex])]) { continue }
                if isBeyondReach(vertex, of: lookup) { continue }
                if let heading = lookup.heading, !heading.admits(StreetGridCells.EdgeEnds(
                    startLatitude: vertices.latitude(vertex), startLongitude: vertices.longitude(vertex),
                    endLatitude: vertices.latitude(vertex + 1), endLongitude: vertices.longitude(vertex + 1)
                )) { continue }
                list.append(Int32(vertex))
            }
        }
        return list
    }

    /// Whether the edge from `vertex` is further than `lookup.reach` from
    /// the leg, in the leg's plane: false when they may cross or touch.
    private func isBeyondReach(_ vertex: Int, of lookup: LegLookup) -> Bool {
        let origin = lookup.origin
        func local(_ index: Int) -> (x: Double, y: Double) {
            ((vertices.longitude(index) - origin.longitude) * lookup.scaleX,
             (vertices.latitude(index) - origin.latitude) * Self.metersPerDegreeLatitude)
        }
        let edgeStart = local(vertex), edgeEnd = local(vertex + 1)
        let legStart = (x: 0.0, y: 0.0), legEnd = lookup.legEnd
        let reach = lookup.reach
        // Bounding boxes first: most edges of the 3x3 cells fail this.
        if min(edgeStart.x, edgeEnd.x) > max(legStart.x, legEnd.x) + reach
            || max(edgeStart.x, edgeEnd.x) < min(legStart.x, legEnd.x) - reach
            || min(edgeStart.y, edgeEnd.y) > max(legStart.y, legEnd.y) + reach
            || max(edgeStart.y, edgeEnd.y) < min(legStart.y, legEnd.y) - reach {
            return true
        }
        return Self.segmentDistance(legStart, legEnd, edgeStart, edgeEnd) > reach
    }

    /// A point in a local plane, metres.
    typealias PlanePoint = (x: Double, y: Double)

    /// The distance between the segments `first` and `second` in a plane;
    /// 0 when they cross, touch or lie on one line (kept: the caller only
    /// drops what is far).
    static func segmentDistance(
        _ firstStart: PlanePoint, _ firstEnd: PlanePoint, _ secondStart: PlanePoint, _ secondEnd: PlanePoint
    ) -> Double {
        func cross(_ origin: PlanePoint, _ toward: PlanePoint, _ point: PlanePoint) -> Double {
            (toward.x - origin.x) * (point.y - origin.y) - (toward.y - origin.y) * (point.x - origin.x)
        }
        func straddles(_ lhs: Double, _ rhs: Double) -> Bool { (lhs <= 0 && rhs >= 0) || (lhs >= 0 && rhs <= 0) }
        if straddles(cross(secondStart, secondEnd, firstStart), cross(secondStart, secondEnd, firstEnd)),
           straddles(cross(firstStart, firstEnd, secondStart), cross(firstStart, firstEnd, secondEnd)) {
            return 0
        }
        return min(
            pointDistance(firstStart, to: secondStart, secondEnd), pointDistance(firstEnd, to: secondStart, secondEnd),
            pointDistance(secondStart, to: firstStart, firstEnd), pointDistance(secondEnd, to: firstStart, firstEnd)
        )
    }

    private static func pointDistance(_ point: PlanePoint, to start: PlanePoint, _ end: PlanePoint) -> Double {
        let edgeX = end.x - start.x, edgeY = end.y - start.y
        let lengthSquared = edgeX * edgeX + edgeY * edgeY
        let along = lengthSquared > 0
            ? min(1, max(0, ((point.x - start.x) * edgeX + (point.y - start.y) * edgeY) / lengthSquared))
            : 0
        let deltaX = start.x + along * edgeX - point.x, deltaY = start.y + along * edgeY - point.y
        return (deltaX * deltaX + deltaY * deltaY).squareRoot()
    }
}
