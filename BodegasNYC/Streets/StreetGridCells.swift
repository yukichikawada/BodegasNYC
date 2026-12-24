import Foundation

/// A uniform grid over the data's bounding box in compressed rows: cell
/// `c`'s edges are `edges[starts[c] ..< starts[c + 1]]`, an edge being the
/// global index of its first vertex, ascending within a cell. Each edge is
/// in every cell its bounding box overlaps (eng A1).
///
/// Since #251 PR A2 a lookup reads an edge's endpoints, block and kind from
/// the grid's own arrays (shared with `StreetGrid`, not copied) instead of
/// a 40-byte record per edge, and the index is built in two passes over the
/// edges with no array per edge.
nonisolated struct StreetGridCells: Sendable {
    let originLatitude: Double
    let originLongitude: Double
    let rows: Int
    let columns: Int
    let starts: [Int32]
    /// Global indexes of edges' first vertices, cell by cell.
    let edges: [Int32]
    /// The grid's vertices: `StreetGrid`'s own storage.
    let vertices: GridVertices
    /// The segment each vertex belongs to: `StreetGrid`'s own array.
    let vertexSegment: [Int32]
    /// Per segment, the tie-break key: `StreetGrid`'s own array.
    let physicalIDs: [UInt32]
    /// One per segment: its area and road class (`SegmentFilter.kind`),
    /// read only when a lookup filters (#251 A1).
    let kinds: [UInt16]

    /// A nearest-edge result: the edge's first vertex, how far along it the
    /// projection lands (0...1) and the distance in metres.
    struct EdgeHit {
        var vertex: Int
        var fraction: Double
        var distance: Double
    }

    /// `kinds` holds one `SegmentFilter.kind` per segment.
    init(
        vertices: GridVertices, vertexStarts: [Int32], vertexSegment: [Int32], physicalIDs: [UInt32], kinds: [UInt16]
    ) {
        let bounds = vertices.bounds
        let originLatitude = bounds.minLatitude - StreetGrid.cellLatitudeDegrees
        let originLongitude = bounds.minLongitude - StreetGrid.cellLongitudeDegrees
        let maxLatitude = bounds.maxLatitude + StreetGrid.cellLatitudeDegrees
        let maxLongitude = bounds.maxLongitude + StreetGrid.cellLongitudeDegrees
        let rows = max(1, Int(((maxLatitude - originLatitude) / StreetGrid.cellLatitudeDegrees).rounded(.up)))
        let columns = max(1, Int(((maxLongitude - originLongitude) / StreetGrid.cellLongitudeDegrees).rounded(.up)))
        self.originLatitude = originLatitude
        self.originLongitude = originLongitude
        self.rows = rows
        self.columns = columns
        self.vertices = vertices
        self.vertexSegment = vertexSegment
        self.physicalIDs = physicalIDs
        self.kinds = kinds

        let walk = EdgeCells(
            vertices: vertices, vertexStarts: vertexStarts,
            originLatitude: originLatitude, originLongitude: originLongitude, rows: rows, columns: columns
        )
        var counts = [Int32](repeating: 0, count: rows * columns + 1)
        walk.forEach { _, cell in counts[cell + 1] += 1 }
        for cell in 1 ..< counts.count {
            counts[cell] += counts[cell - 1]
        }
        var fill = counts
        var refs = [Int32](repeating: 0, count: Int(counts.last ?? 0))
        walk.forEach { edge, cell in
            refs[Int(fill[cell])] = Int32(edge)
            fill[cell] += 1
        }
        starts = counts
        edges = refs
    }

    /// The nearest edge within `radius` metres among the 3x3 cells around
    /// `coordinate`: its first vertex, how far along it the projection lands
    /// (0...1) and the distance. Ties within 0.01 m go to the lower
    /// `physicalid`. Only edges of blocks `filter` admits are candidates,
    /// and with a `heading` only edges it admits (a driven leg's, #278).
    /// Cells are read row by row, west to east, each cell's edges ascending.
    func nearestEdge(
        to coordinate: Coordinate, within radius: Double, filter: SegmentFilter = .all, heading: Heading? = nil
    ) -> EdgeHit? {
        let row = Int(((coordinate.latitude - originLatitude) / StreetGrid.cellLatitudeDegrees).rounded(.down))
        let column = Int(((coordinate.longitude - originLongitude) / StreetGrid.cellLongitudeDegrees).rounded(.down))
        guard row >= -1, row <= rows, column >= -1, column <= columns else { return nil }
        var best = Best(
            point: coordinate,
            scaleX: cos(coordinate.latitude * .pi / 180) * StreetGrid.metersPerDegreeLongitudeAtEquator,
            scaleY: StreetGrid.metersPerDegreeLatitude,
            radius: radius
        )
        let filters = !filter.admitsAll
        withBuffers { buffers in
            for cellRow in max(0, row - 1) ... min(rows - 1, row + 1) {
                let rowStart = cellRow * columns
                // The row's three cells are adjacent, so their edges are one run.
                let first = rowStart + max(0, column - 1)
                let last = rowStart + min(columns - 1, column + 1)
                for slot in Int(buffers.starts[first]) ..< Int(buffers.starts[last + 1]) {
                    let vertex = Int(buffers.edges[slot])
                    let segment = Int(buffers.owners[vertex])
                    if filters, !filter.admits(kind: buffers.kinds[segment]) { continue }
                    let ends = buffers.ends(of: vertex)
                    if let heading, !heading.admits(ends) { continue }
                    best.consider(ends, vertex: vertex, physicalID: buffers.physicalIDs[segment])
                }
            }
        }
        return best.vertex >= 0 ? EdgeHit(vertex: best.vertex, fraction: best.fraction, distance: best.distance) : nil
    }

    /// The arrays a lookup reads, as buffers (the lookup is the matcher's
    /// hot loop).
    private struct Buffers {
        var starts: UnsafeBufferPointer<Int32>
        var edges: UnsafeBufferPointer<Int32>
        var owners: UnsafeBufferPointer<Int32>
        var physicalIDs: UnsafeBufferPointer<UInt32>
        var kinds: UnsafeBufferPointer<UInt16>
        var singles: UnsafeBufferPointer<Float>
        var doubles: UnsafeBufferPointer<Double>
        var isSingle: Bool

        /// The edge from `vertex` to the next, widened to `Double`.
        func ends(of vertex: Int) -> EdgeEnds {
            let index = vertex * 2
            if isSingle {
                return EdgeEnds(
                    startLatitude: Double(singles[index]), startLongitude: Double(singles[index + 1]),
                    endLatitude: Double(singles[index + 2]), endLongitude: Double(singles[index + 3])
                )
            }
            return EdgeEnds(
                startLatitude: doubles[index], startLongitude: doubles[index + 1],
                endLatitude: doubles[index + 2], endLongitude: doubles[index + 3]
            )
        }
    }

    private func withBuffers(_ body: (Buffers) -> Void) {
        starts.withUnsafeBufferPointer { starts in
            edges.withUnsafeBufferPointer { edges in
                vertexSegment.withUnsafeBufferPointer { owners in
                    physicalIDs.withUnsafeBufferPointer { physicalIDs in
                        kinds.withUnsafeBufferPointer { kinds in
                            vertices.singles.withUnsafeBufferPointer { singles in
                                vertices.doubles.withUnsafeBufferPointer { doubles in
                                    body(Buffers(
                                        starts: starts, edges: edges, owners: owners, physicalIDs: physicalIDs,
                                        kinds: kinds, singles: singles, doubles: doubles, isSingle: vertices.isSingle
                                    ))
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    struct EdgeEnds {
        var startLatitude: Double
        var startLongitude: Double
        var endLatitude: Double
        var endLongitude: Double
    }

    /// A driven leg's direction (#278): an edge is a candidate only when it
    /// runs within `maxDegrees` of the leg either way along it, since a
    /// block's digitising order is not the way it is driven (#251 eng A9).
    /// Every edge is measured in the plane at the leg's start, so a leg's
    /// lookups and `nearestEdge` judge each edge alike, bit for bit.
    struct Heading: Sendable, Equatable {
        /// The leg's direction in its plane, a unit vector.
        let unitX: Double
        let unitY: Double
        /// Metres per degree of longitude in that plane.
        let scaleX: Double
        /// The cosine of `maxDegrees`, squared.
        let cosineSquared: Double

        /// `nil` when the leg from `start` to `end` is shorter than
        /// `minimumMeters`: its direction means nothing, so every edge is a
        /// candidate, as before #278.
        init?(from start: Coordinate, to end: Coordinate, minimumMeters: Double, maxDegrees: Double) {
            let scaleX = cos(start.latitude * .pi / 180) * StreetGrid.metersPerDegreeLongitudeAtEquator
            let deltaX = (end.longitude - start.longitude) * scaleX
            let deltaY = (end.latitude - start.latitude) * StreetGrid.metersPerDegreeLatitude
            let length = (deltaX * deltaX + deltaY * deltaY).squareRoot()
            guard length > 0, length >= minimumMeters else { return nil }
            let cosine = cos(maxDegrees * .pi / 180)
            self.unitX = deltaX / length
            self.unitY = deltaY / length
            self.scaleX = scaleX
            self.cosineSquared = cosine * cosine
        }

        /// Whether `edge`'s undirected angle to the leg is at most the
        /// largest angle. An edge of no length runs no way, so never.
        func admits(_ edge: EdgeEnds) -> Bool {
            let deltaX = (edge.endLongitude - edge.startLongitude) * scaleX
            let deltaY = (edge.endLatitude - edge.startLatitude) * StreetGrid.metersPerDegreeLatitude
            let lengthSquared = deltaX * deltaX + deltaY * deltaY
            let along = deltaX * unitX + deltaY * unitY
            return lengthSquared > 0 && along * along >= cosineSquared * lengthSquared
        }
    }

    /// The running nearest edge of one lookup (`nearestEdge`, and a leg's
    /// lookups, `StreetGrid+Leg.swift`).
    struct Best {
        let point: Coordinate
        let scaleX: Double
        let scaleY: Double
        let radius: Double
        var vertex = -1
        var fraction = 0.0
        var distance = Double.infinity
        var physicalID = UInt32.max

        init(point: Coordinate, scaleX: Double, scaleY: Double, radius: Double) {
            self.point = point
            self.scaleX = scaleX
            self.scaleY = scaleY
            self.radius = radius
        }

        mutating func consider(_ edge: EdgeEnds, vertex candidateVertex: Int, physicalID candidateID: UInt32) {
            let startX = (edge.startLongitude - point.longitude) * scaleX
            let startY = (edge.startLatitude - point.latitude) * scaleY
            let edgeX = (edge.endLongitude - point.longitude) * scaleX - startX
            let edgeY = (edge.endLatitude - point.latitude) * scaleY - startY
            let lengthSquared = edgeX * edgeX + edgeY * edgeY
            let along = lengthSquared > 0 ? min(1, max(0, -(startX * edgeX + startY * edgeY) / lengthSquared)) : 0
            let nearestX = startX + along * edgeX
            let nearestY = startY + along * edgeY
            let candidate = (nearestX * nearestX + nearestY * nearestY).squareRoot()
            guard candidate <= radius else { return }
            let tie = StreetGrid.tieMeters
            if candidate < distance - tie || (candidate <= distance + tie && candidateID < physicalID) {
                vertex = candidateVertex
                fraction = along
                distance = candidate
                physicalID = candidateID
            }
        }
    }
}

/// Every edge of a grid with each cell its bounding box overlaps, for
/// building `StreetGridCells` without holding a list per edge.
private nonisolated struct EdgeCells {
    let vertices: GridVertices
    let vertexStarts: [Int32]
    let originLatitude: Double
    let originLongitude: Double
    let rows: Int
    let columns: Int

    private func row(_ latitude: Double) -> Int {
        let cell = Int(((latitude - originLatitude) / StreetGrid.cellLatitudeDegrees).rounded(.down))
        return min(rows - 1, max(0, cell))
    }

    private func column(_ longitude: Double) -> Int {
        let cell = Int(((longitude - originLongitude) / StreetGrid.cellLongitudeDegrees).rounded(.down))
        return min(columns - 1, max(0, cell))
    }

    /// Calls `body` with each edge (its first vertex) and each cell it is
    /// in, edges ascending. A vertex's row and column are worked out once,
    /// for the edge that ends at it and the one that starts there: a cell
    /// never decreases as the coordinate grows, so the lower end's cell is
    /// the lower of the two ends' cells.
    func forEach(_ body: (_ edge: Int, _ cell: Int) -> Void) {
        for segment in 0 ..< (vertexStarts.count - 1) {
            let start = Int(vertexStarts[segment])
            let end = Int(vertexStarts[segment + 1])
            guard end - start >= 2 else { continue }
            var fromRow = row(vertices.latitude(start))
            var fromColumn = column(vertices.longitude(start))
            var edge = start
            while edge < end - 1 {
                let toRow = row(vertices.latitude(edge + 1))
                let toColumn = column(vertices.longitude(edge + 1))
                if fromRow == toRow, fromColumn == toColumn {
                    body(edge, fromRow * columns + fromColumn)
                } else {
                    for cellRow in min(fromRow, toRow) ... max(fromRow, toRow) {
                        for cellColumn in min(fromColumn, toColumn) ... max(fromColumn, toColumn) {
                            body(edge, cellRow * columns + cellColumn)
                        }
                    }
                }
                fromRow = toRow
                fromColumn = toColumn
                edge += 1
            }
        }
    }
}
