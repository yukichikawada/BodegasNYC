import SwiftUI

/// What a drag on the medal does (#307 spec "Flick", design DS11).
nonisolated enum MilestoneMedalFlick {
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

/// The medal's clock and curves (#307 spec "Motion", design D1, D3, DS7, DS9).
nonisolated enum MilestoneMedalMotion {
    /// How a medal comes onto the map.
    enum Arrival: Equatable {
        /// The first time: it falls from above and bounces once.
        case drops
        /// The first time under Reduce Motion: it fades in at rest.
        case fadesIn
        /// Back after another occupant of the slot: the slot's own fade.
        case returns
    }

    /// Why it leaves.
    enum Exit: Equatable { case displaced, opened, flicked }

    /// After the slot is the medal's and the map is in front.
    static let dropDelay: TimeInterval = 0.3
    static let dropHeight: CGFloat = 140
    static let spring = Spring(response: 0.45, dampingRatio: 0.55)
    static let fadeInSeconds: TimeInterval = 0.1
    /// The spring first reaches its end here, before the bounce: the haptic.
    static let landsAt: TimeInterval = 0.185
    static let fanStagger: TimeInterval = 0.08
    static let labelDelay: TimeInterval = 0.5
    static let labelSeconds: TimeInterval = 0.2
    /// The one dip that hints at the flick, once all has come to rest.
    static let dipDelay: TimeInterval = 1.2
    static let dipDistance: CGFloat = 12
    static let dipSeconds: TimeInterval = 0.4
    static let stillSeconds: TimeInterval = 0.2
    static let raysSeconds: TimeInterval = 20
    static let pressedScale: CGFloat = 0.96
    static let openedScale: CGFloat = 1.15
    static let openedSeconds: TimeInterval = 0.15
    static let pastThresholdOpacity = 0.6

    static func arrival(hasLanded: Bool, reduceMotion: Bool) -> Arrival {
        if hasLanded { return .returns }
        return reduceMotion ? .fadesIn : .drops
    }

    static func dips(_ arrival: Arrival) -> Bool { arrival == .drops }

    /// The fan's back medal drops first.
    static func fanDelay(_ index: Int, of count: Int) -> TimeInterval { Double(count - 1 - index) * fanStagger }

    static func landing(_ arrival: Arrival, count: Int) -> TimeInterval {
        arrival == .drops ? fanDelay(0, of: count) + landsAt : stillSeconds
    }

    /// It may wait through a whole walk, so its rays turn only where they are
    /// seen and power is not short (eng E6).
    static func raysTurn(isMapInFront: Bool, reduceMotion: Bool, isLowPower: Bool) -> Bool {
        isMapInFront && !reduceMotion && !isLowPower
    }

    static func animation(entering arrival: Arrival) -> Animation {
        .easeInOut(duration: arrival == .fadesIn ? stillSeconds : BrowseMotion.BottomSlot.transitionSeconds)
    }

    static func animation(leaving exit: Exit, reduceMotion: Bool) -> Animation {
        switch exit {
        case .displaced: .easeInOut(duration: BrowseMotion.BottomSlot.transitionSeconds)
        case .opened: .easeOut(duration: openedSeconds)
        case .flicked where reduceMotion: .easeInOut(duration: stillSeconds)
        case .flicked: .easeIn(duration: 0.2)
        }
    }
}

/// Why the medal is leaving and how tall it is, for its removal transition. A
/// reference, because a view that is being removed is not given new values.
final class MilestoneMedalExit {
    var reason = MilestoneMedalMotion.Exit.displaced
    var height: CGFloat = 0
}

/// The medal's place in the slot's transition: opened, it swells as it fades;
/// flicked, it falls off the bottom edge; displaced, it goes down with a fade
/// as a card does. Under Reduce Motion each only fades.
struct MilestoneMedalTransition: Transition {
    let exit: MilestoneMedalExit
    let arrival: MilestoneMedalMotion.Arrival
    let reduceMotion: Bool
    /// The front medal's middle.
    let anchor: UnitPoint

    func body(content: Content, phase: TransitionPhase) -> some View {
        let leaves = phase == .didDisappear
        let moves = leaves && !reduceMotion
        content
            .scaleEffect(moves && exit.reason == .opened ? MilestoneMedalMotion.openedScale : 1, anchor: anchor)
            .offset(y: moves && exit.reason != .opened ? distance : 0)
            .opacity(isClear(phase) ? 0 : 1)
    }

    private var distance: CGFloat {
        // Past the attribution row and the home indicator.
        exit.reason == .flicked ? exit.height + MilestoneMapMedalLayout.baseline + 60 : exit.height
    }

    private func isClear(_ phase: TransitionPhase) -> Bool {
        switch phase {
        case .willAppear: arrival != .drops
        case .identity: false
        case .didDisappear: exit.reason != .flicked || reduceMotion
        }
    }
}
