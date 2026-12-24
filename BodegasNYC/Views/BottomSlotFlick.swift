import CoreGraphics

/// What a drag on an occupant of the map's bottom slot does: the milestone
/// medal (#307 spec "Flick", design DS11) and the cards that are swiped away
/// (#313 D3). One rule, so everything in the slot leaves the same way.
nonisolated enum BottomSlotFlick {
    enum Outcome: Equatable { case dismiss, stay }

    static let threshold: CGFloat = 40
    static let predictedThreshold: CGFloat = 120
    static let minimumDistance: CGFloat = 8

    /// At release: gone when the finger is below where it started and either
    /// it went far enough or it was still going.
    static func outcome(translation: CGSize, predictedEnd: CGSize) -> Outcome {
        guard translation.height > 0 else { return .stay }
        return isPastThreshold(translation) || predictedEnd.height >= predictedThreshold ? .dismiss : .stay
    }

    static func isPastThreshold(_ translation: CGSize) -> Bool { translation.height >= threshold }

    /// Down with the finger, one to one; a fifth of the way up and to the
    /// sides, 12 pt at most.
    static func offset(for translation: CGSize) -> CGSize {
        func band(_ distance: CGFloat) -> CGFloat { max(-12, min(12, distance * 0.2)) }
        let down = translation.height > 0 ? translation.height : band(translation.height)
        return CGSize(width: band(translation.width), height: down)
    }
}
