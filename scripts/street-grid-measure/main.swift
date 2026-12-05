import Darwin
import Foundation

// What a street grid costs to load and hold, and how fast it answers, with
// the app's own grid code built optimized (-O) for this Mac (#251 PR A2).
// A stand-in for a Release build on a phone, not a phone measurement.
// Usage: scripts/measure-street-grid.sh <street file.bin>...

func footprint() -> Int {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
    let result = withUnsafeMutablePointer(to: &info) { pointer in
        pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
            task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
        }
    }
    return result == KERN_SUCCESS ? Int(info.phys_footprint) : 0
}

func megabytes(_ bytes: Int) -> String { String(format: "%.1f MB", Double(bytes) / 1_048_576) }

func seconds(_ duration: Duration) -> String {
    let parts = duration.components
    return String(format: "%.3f s", Double(parts.seconds) + Double(parts.attoseconds) * 1e-18)
}

/// SplitMix64, as `BodegasNYCTests/StreetGridResults.swift`.
struct Generator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }
    mutating func unit() -> Double { Double(next() >> 11) * 0x1p-53 }
}

let clock = ContinuousClock()
for path in CommandLine.arguments.dropFirst() {
    let url = URL(filePath: path)
    let data = try Data(contentsOf: url, options: .mappedIfSafe)
    var times: [Duration] = []
    for attempt in 0 ..< 3 {
        malloc_zone_pressure_relief(nil, 0)
        let before = footprint()
        let start = clock.now
        let grid = try StreetGrid(data: data)
        times.append(clock.now - start)
        malloc_zone_pressure_relief(nil, 0)
        if attempt == 0 {
            let added = megabytes(footprint() - before)
            print("\(url.lastPathComponent): footprint added \(added), segments \(grid.segmentCount)")
            for part in grid.memoryBreakdown {
                print("  \(part.name) \(megabytes(part.bytes))")
            }
            print("  arrays \(megabytes(grid.memoryBreakdown.reduce(0) { $0 + $1.bytes }))")

            // 200,000 lookups within 60 m of random vertices, radius 30 m.
            var random = Generator(state: 0x5EED)
            let points = (0 ..< 200_000).map { _ in
                let line = grid.polyline(for: Int(random.next() % UInt64(grid.segmentCount)))
                let vertex = line[Int(random.next() % UInt64(line.count))]
                return Coordinate(
                    latitude: vertex.latitude + (random.unit() * 2 - 1) * 60 / StreetGrid.metersPerDegreeLatitude,
                    longitude: vertex.longitude + (random.unit() * 2 - 1) * 60 / 92_000
                )
            }
            var hits = 0
            let queryStart = clock.now
            for point in points where grid.nearestSegment(to: point, within: 30) != nil {
                hits += 1
            }
            print("  200,000 lookups \(seconds(clock.now - queryStart)) (\(hits) matched)")
        }
        withExtendedLifetime(grid) {}
    }
    print("  load \(times.map(seconds).joined(separator: ", ")); median \(seconds(times.sorted()[1]))")
}
