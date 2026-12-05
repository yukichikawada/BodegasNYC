import Foundation

/// A street grid's vertices, latitude and longitude interleaved (#251 PR A2,
/// eng A10). A street file stores each coordinate as a `Float32`, and the
/// grid used to widen every one to `Double` at load; it now keeps the
/// `Float32` and widens at the point of use, which gives exactly the same
/// `Double`, in half the bytes.
///
/// A grid built from made-up segments (tests) may hold a coordinate no
/// `Float32` equals; from the first such coordinate on the store keeps
/// `Double`s instead, so it too hands back exactly what it was given.
nonisolated struct GridVertices: Sendable {
    /// Latitude, longitude, latitude, ...: every file's vertices.
    private(set) var singles: [Float] = []
    /// The same pairs as `Double`, used instead of `singles` (then empty)
    /// once a coordinate is not exactly a `Float32`.
    private(set) var doubles: [Double] = []
    private(set) var isSingle = true

    var count: Int { (isSingle ? singles.count : doubles.count) / 2 }

    mutating func reserveCapacity(_ vertices: Int) {
        if isSingle {
            singles.reserveCapacity(vertices * 2)
        } else {
            doubles.reserveCapacity(vertices * 2)
        }
    }

    /// A vertex as a street file stores it.
    mutating func append(latitude: Float, longitude: Float) {
        if isSingle {
            singles.append(latitude)
            singles.append(longitude)
        } else {
            doubles.append(Double(latitude))
            doubles.append(Double(longitude))
        }
    }

    /// A vertex given as `Double`s: kept as `Float32` while that is exact
    /// (bit for bit), as `Double` from the first one where it is not.
    mutating func append(_ coordinate: Coordinate) {
        if isSingle {
            let latitude = Float(coordinate.latitude)
            let longitude = Float(coordinate.longitude)
            if Double(latitude).bitPattern == coordinate.latitude.bitPattern,
               Double(longitude).bitPattern == coordinate.longitude.bitPattern {
                append(latitude: latitude, longitude: longitude)
                return
            }
            doubles = singles.map(Double.init)
            singles = []
            isSingle = false
        }
        doubles.append(coordinate.latitude)
        doubles.append(coordinate.longitude)
    }

    func latitude(_ vertex: Int) -> Double {
        isSingle ? Double(singles[vertex * 2]) : doubles[vertex * 2]
    }

    func longitude(_ vertex: Int) -> Double {
        isSingle ? Double(singles[vertex * 2 + 1]) : doubles[vertex * 2 + 1]
    }

    /// `(minLatitude, maxLatitude, minLongitude, maxLongitude)` with
    /// `Sequence.min()`'s and `max()`'s semantics over the widened values
    /// (the first of equals, `<` comparisons); zeros when empty.
    var bounds: RegionBounds {
        guard count > 0 else { return RegionBounds(minLatitude: 0, maxLatitude: 0, minLongitude: 0, maxLongitude: 0) }
        var minLatitude = latitude(0), maxLatitude = minLatitude
        var minLongitude = longitude(0), maxLongitude = minLongitude
        for vertex in 1 ..< count {
            let lat = latitude(vertex), lon = longitude(vertex)
            if lat < minLatitude { minLatitude = lat }
            if maxLatitude < lat { maxLatitude = lat }
            if lon < minLongitude { minLongitude = lon }
            if maxLongitude < lon { maxLongitude = lon }
        }
        return RegionBounds(
            minLatitude: minLatitude, maxLatitude: maxLatitude, minLongitude: minLongitude, maxLongitude: maxLongitude
        )
    }

    /// Bytes held, count times stride.
    var bytes: Int {
        singles.count * MemoryLayout<Float>.stride + doubles.count * MemoryLayout<Double>.stride
    }
}
