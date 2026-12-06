//
//  ScaleStageMeter.swift
//  BodegasNYCTests
//
//  The stage table of a match pass (#251 PR B2): time and peak footprint
//  between consecutive `WalkedPassProfile` marks, measured from outside the
//  pass. Marks with the same name (one per window of a windowed rebuild)
//  are summed: their time added, their peak the highest. A sampler thread
//  reads the footprint every 5 ms, as `PeakFootprint` does.
//

import Foundation

@testable import BodegasNYC

final class ScaleStageMeter: @unchecked Sendable {
    struct Stage {
        var name: String
        var seconds: Double
        /// Highest footprint above the baseline while the stage ran.
        var peakBytes: Int
        var count: Int
    }

    private let lock = NSLock()
    private let clock = ContinuousClock()
    private let baseline: Int
    private var running = true
    private var lastMark: ContinuousClock.Instant
    private var peakSinceMark: Int
    private var overallPeak: Int
    private var stages: [Stage] = []

    init() {
        baseline = PeakFootprint.footprint()
        peakSinceMark = baseline
        overallPeak = baseline
        lastMark = clock.now
        Thread.detachNewThread { [self] in
            while lock.withLock({ running }) {
                let now = PeakFootprint.footprint()
                lock.withLock {
                    peakSinceMark = max(peakSinceMark, now)
                    overallPeak = max(overallPeak, now)
                }
                Thread.sleep(forTimeInterval: 0.005)
            }
        }
        WalkedPassProfile.observe { [self] name in mark(name) }
    }

    private func mark(_ name: String) {
        let now = PeakFootprint.footprint()
        let instant = clock.now
        lock.withLock {
            let peak = max(peakSinceMark, now)
            overallPeak = max(overallPeak, peak)
            let seconds = Double((instant - lastMark).components.attoseconds) / 1e18
                + Double((instant - lastMark).components.seconds)
            if let index = stages.firstIndex(where: { $0.name == name }) {
                stages[index].seconds += seconds
                stages[index].peakBytes = max(stages[index].peakBytes, peak - baseline)
                stages[index].count += 1
            } else {
                stages.append(Stage(name: name, seconds: seconds, peakBytes: peak - baseline, count: 1))
            }
            lastMark = instant
            peakSinceMark = now
        }
    }

    /// Stops sampling and observing; the stages in first-mark order and the
    /// overall peak above the baseline.
    func stop() -> (stages: [Stage], peakBytes: Int) {
        WalkedPassProfile.observe(nil)
        let now = PeakFootprint.footprint()
        return lock.withLock {
            running = false
            return (stages, max(overallPeak, now) - baseline)
        }
    }

    /// The table as text, one stage a line.
    static func table(_ stages: [Stage]) -> String {
        stages.map { stage in
            let times = stage.count > 1 ? " x\(stage.count)" : ""
            return "  \(stage.name)\(times): \(String(format: "%.2f", stage.seconds)) s, peak +\(stage.peakBytes / 1_000_000) MB"
        }.joined(separator: "\n")
    }
}
