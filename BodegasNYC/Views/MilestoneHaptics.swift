import CoreHaptics

/// The celebration's haptic (#280 PR 3, design DS2), the app's second: a
/// hard landing, then the coins. Nothing on a phone without the hardware;
/// iOS keeps it quiet when the person has turned haptics off.
@MainActor
final class MilestoneHaptics {
    private var engine: CHHapticEngine?

    /// Wakes the engine ahead, so the landing is on time.
    func prepare() {
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return }
        engine = try? CHHapticEngine()
        engine?.playsHapticsOnly = true
        engine?.isAutoShutdownEnabled = true
        try? engine?.start()
    }

    func play() {
        guard let engine, let pattern = try? Self.pattern() else { return }
        try? engine.start()
        try? engine.makePlayer(with: pattern).start(atTime: CHHapticTimeImmediate)
    }

    private static func pattern() throws -> CHHapticPattern {
        func tap(_ time: TimeInterval, _ intensity: Float, _ sharpness: Float) -> CHHapticEvent {
            CHHapticEvent(
                eventType: .hapticTransient,
                parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness)
                ],
                relativeTime: time
            )
        }
        let coins = [(0.12, 0.6), (0.19, 0.5), (0.25, 0.55), (0.34, 0.4), (0.42, 0.35), (0.55, 0.25), (0.7, 0.2)]
        return try CHHapticPattern(
            events: [tap(0, 1, 0.4)] + coins.map { tap($0.0, Float($0.1), 0.8) }, parameters: []
        )
    }
}
