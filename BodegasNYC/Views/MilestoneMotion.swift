import SwiftUI

/// The celebration's one clock (#280 PR 3, design DS2, DS3): where each
/// thing is `t` seconds in, as pure functions, so the whole of it is tested
/// without a view. At `atRest` everything is where it ends up, which is also
/// the still version (Reduce Motion, VoiceOver, a milestone opened again).
nonisolated struct MilestoneMotion: Sendable, Equatable {
    /// A place lights up and is counted before its medal.
    var hasLights = false

    static let atRest = Double.infinity

    // MARK: Lights on (DS3)

    static let zoomFrom = 1.9
    private static let zoomSeconds = 0.7
    private static let lightsStart = 0.6
    /// The wave's last block starts this long after its first.
    private static let waveSeconds = 1.2
    private static let blockSeconds = 0.26
    private static let countSeconds = 1.5
    private static let popStart = 2.1
    private static let popSeconds = 0.42
    static let lightsBurst = 2.15

    func mapScale(at time: Double) -> Double {
        guard hasLights else { return 1 }
        return 1 + (Self.zoomFrom - 1) * (1 - Self.easeOut(Self.progress(time, from: 0, over: Self.zoomSeconds)))
    }

    /// How lit a block at `order` (0 first, 1 last) is.
    func light(of order: Double, at time: Double) -> Double {
        guard hasLights else { return 1 }
        return Self.progress(time, from: Self.lightsStart + order * Self.waveSeconds, over: Self.blockSeconds)
    }

    /// The counter's whole percent on its way to `target`.
    func count(to target: Int, at time: Double) -> Int {
        let part = Self.easeOut(Self.progress(time, from: Self.lightsStart, over: Self.countSeconds))
        return Int((Double(target) * part).rounded(.down))
    }

    func countScale(at time: Double) -> Double {
        let part = Self.progress(time, from: Self.popStart, over: Self.popSeconds)
        return 1 + 0.5 * (part < 0.4 ? part / 0.4 : (1 - part) / 0.6)
    }

    func countOpacity(at time: Double) -> Double {
        guard hasLights else { return 0 }
        return Self.progress(time, from: 0.3, over: 0.3) - Self.progress(time, from: medalStart, over: 0.3)
    }

    // MARK: The medal (DS2)

    var medalStart: Double { hasLights ? 2.8 : 0 }
    /// The coins and the haptic.
    var landing: Double { medalStart + 1.1 }
    /// The name, date and buttons are all in: it has played.
    var rest: Double { medalStart + 1.85 }
    /// The rays and the last coins have stopped.
    var end: Double { medalStart + 4.6 }

    /// How dimmed the map is behind the medal: it comes back as the medal
    /// settles, so at rest the lit blocks can be read.
    func dim(at time: Double) -> Double {
        Self.progress(time, from: medalStart, over: 0.3) * (1 - settle(at: time))
    }

    /// The medal's way from the middle of the map, large, to its place under
    /// it: 0 to 1, once the burst has thinned.
    func settle(at time: Double) -> Double {
        let part = Self.progress(time, from: medalStart + 2.6, over: 0.6)
        return part * part * (3 - 2 * part)
    }

    struct Medal: Equatable {
        var scale = 1.0
        /// Three turns, ending face on.
        var degrees = 1_080.0
        var opacity = 1.0
    }

    private static let medalCurve = UnitCurve.bezier(
        startControlPoint: UnitPoint(x: 0.3, y: 0.1), endControlPoint: UnitPoint(x: 0.3, y: 1)
    )

    /// From the distance to 1.22, back under 1, then still.
    func medal(at time: Double) -> Medal {
        let part = Self.medalCurve.value(at: Self.progress(time, from: medalStart, over: 1.5))
        func between(_ first: Double, _ last: Double, _ start: Double, _ end: Double) -> Double {
            first + (last - first) * (part - start) / (end - start)
        }
        if part < 0.72 {
            return Medal(
                scale: between(0.05, 1.22, 0, 0.72), degrees: between(0, 980, 0, 0.72),
                opacity: min(1, between(0, 1, 0, 0.3))
            )
        }
        if part < 0.86 {
            return Medal(scale: between(1.22, 0.94, 0.72, 0.86), degrees: between(980, 1_080, 0.72, 0.86))
        }
        return Medal(scale: between(0.94, 1, 0.86, 1))
    }

    struct Rays: Equatable {
        var opacity = 0.55
        var degrees = 200.0
        var scale = 1.0
    }

    func rays(at time: Double) -> Rays {
        let part = Self.progress(time, from: medalStart + 1, over: 3.6)
        if part < 0.3 {
            let start = part / 0.3
            return Rays(opacity: 0.9 * start, degrees: 60 * start, scale: 0.3 + 0.7 * start)
        }
        let turn = (part - 0.3) / 0.7
        return Rays(opacity: 0.9 - 0.35 * turn, degrees: 60 + 140 * turn)
    }

    /// The lines under the name and the buttons, coming in from below. The
    /// name itself is there from the start (DS9).
    func foot(at time: Double) -> Double {
        Self.easeOut(Self.progress(time, from: medalStart + 1.5, over: 0.35))
    }

    // MARK: Pieces

    private static func progress(_ time: Double, from start: Double, over seconds: Double) -> Double {
        min(1, max(0, (time - start) / seconds))
    }

    private static func easeOut(_ part: Double) -> Double { 1 - pow(1 - part, 3) }
}

/// A burst of coins: each falls on its own arc and turns as it goes. The
/// same coins every time, so a capture can be compared with the last one.
nonisolated struct MilestoneCoins: Sendable, Equatable {
    struct Coin: Sendable, Equatable {
        let position: CGPoint
        let size: CGSize
        let opacity: Double
        /// Which of the burst's colours.
        let tint: Int
    }

    private struct Seed: Equatable {
        let velocityX, velocityY, life, radius, spin: Double
    }

    private let seeds: [Seed]
    /// Points and frames are the options board's: a stage 300 points wide
    /// at 60 frames a second.
    private static let stageWidth = 300.0
    private static let gravity = 0.18

    init(count: Int, seed: UInt64 = 405) {
        var generator = SplitMix(state: seed)
        seeds = (0 ..< count).map { _ in
            let angle = generator.unit() * 2 * .pi
            let speed = 7 * (0.35 + generator.unit())
            return Seed(
                velocityX: cos(angle) * speed, velocityY: sin(angle) * speed - 1.5,
                life: 70 * (0.6 + 0.6 * generator.unit()), radius: 4 * (0.6 + 0.7 * generator.unit()),
                spin: generator.unit() * 6
            )
        }
    }

    /// The coins in the air `time` seconds after the burst from `origin`;
    /// none before it or once they have all gone.
    func coins(at time: Double, from origin: CGPoint, width: Double) -> [Coin] {
        guard time >= 0, time.isFinite else { return [] }
        let frame = time * 60
        let unit = min(width, 500) / Self.stageWidth
        return seeds.enumerated().compactMap { index, seed in
            guard frame < seed.life else { return nil }
            let fall = Self.gravity * frame * frame / 2
            let radius = seed.radius * unit
            return Coin(
                position: CGPoint(
                    x: origin.x + seed.velocityX * frame * unit, y: origin.y + (seed.velocityY * frame + fall) * unit
                ),
                size: CGSize(width: radius * 2, height: radius * 2 * abs(cos(seed.spin + 0.3 * frame))),
                opacity: min(1, (seed.life - frame) / 20),
                tint: index
            )
        }
    }

    private struct SplitMix {
        var state: UInt64

        mutating func unit() -> Double {
            state &+= 0x9E37_79B9_7F4A_7C15
            var mixed = state
            mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
            mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
            return Double((mixed ^ (mixed >> 31)) >> 11) / Double(1 << 53)
        }
    }
}
