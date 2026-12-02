import Observation
import SwiftUI
import UIKit

/// Owns everything that happens after a bodega is added (#25, eng review R9,
/// design DD11/DD15): the insert, the camera move, the pin drop and its
/// haptic, the one-time first-add card, and the VoiceOver announcement.
///
/// Timeline for one add (`bodegaWasSubmitted`):
/// 1. Synchronously: insert into both view models (R6), highlight the pin
///    (R7), record the first add (the app's single `markFirstBodegaAdded()`
///    call site), mark the pin `.pending` (rendered invisible) and move the
///    camera.
/// 2. When the camera settles on the pin (`cameraDidSettle`), or after a
///    0.65 s fallback: `.dropping` (the pin's spring), the haptic, and the
///    VoiceOver announcement (DD15), posted here rather than at submit so
///    the add sheet's dismissal can't interrupt it.
/// 3. First add only, 0.6 s after the drop (the 0.5 s spring has landed):
///    the first-add card. It auto-dismisses 8 s after its 0.25 s entrance
///    transition, unless VoiceOver is running.
/// 4. 1.5 s after the drop: the drop state clears. The highlight clears
///    with it, except on the first add, where it holds until the card is
///    dismissed so the pin it celebrates can't be clustered or filtered
///    away underneath it.
///
/// Each add owns its bodega id: a later step, or `cancel()`, only clears the
/// drop state and highlight while they still belong to that id, so an older
/// add can never clear a newer one.
@MainActor
@Observable
final class AddCompletionCoordinator {
    enum DropState: Equatable {
        case none
        case pending(Bodega.ID)
        case dropping(Bodega.ID)

        var bodegaID: Bodega.ID? {
            switch self {
            case .none: nil
            case .pending(let id), .dropping(let id): id
            }
        }
    }

    /// What one pin should render, from `dropState` (see `BodegaPinView`).
    enum PinPhase: Equatable {
        case atRest
        case pending
        case dropping
    }

    static let settleFallback: Duration = .milliseconds(650)
    static let cardDelay: Duration = .milliseconds(600)
    static let clearDelay: Duration = .milliseconds(1500)
    /// The card slot's transition (`MapScreenView`, DD13). The auto-dismiss
    /// clock starts when the card has finished appearing (DD11); it is
    /// counted from here rather than from a view callback, so the whole
    /// timeline stays on one injected clock.
    static let cardTransitionSeconds: TimeInterval = 0.25
    static let cardTransition: Duration = .seconds(cardTransitionSeconds)
    static let cardAutoDismiss: Duration = .seconds(8)
    /// The span the camera flies to for a new pin (street zoom).
    static let cameraSpan = 0.004
    /// How far the settled camera center may be from `cameraCenter(for:)`
    /// and still count as "settled on the pin": a quarter of the target
    /// span. Screen-relative rather than tight, since MapKit rounds the
    /// settled center and the top chrome makes the visible area's centre
    /// differ from the full view's. A settle from an earlier, unrelated
    /// camera change is still rejected; the fallback covers it.
    static let settleTolerance = cameraSpan / 4

    /// Where the camera centres for a new pin: a sixth of the span south of
    /// it, so the pin sits about a third of the way down the map. The bottom
    /// card floats over the map without insetting it (#58), and at large
    /// text sizes it covers much of the lower half, so a centred pin could
    /// land under it.
    ///
    /// The offset is screen-down at any rotation (#156 eng D5): about 74 m
    /// along the bearing `heading + 180°`. The add flow lands north-up and
    /// passes 0, which is exactly today's sixth of the span south; Show on
    /// Map keeps the settled heading and passes it.
    /// `scale` shortens the offset for a closer view (a level block-zoom
    /// landing, `BodegaMapViewModel.landingOffsetScale`); 1 is the 74 m.
    static func cameraCenter(for pin: Coordinate, heading: Double, scale: Double = 1) -> Coordinate {
        let offset = cameraSpan / 6 * scale
        let radians = heading * .pi / 180
        let cosine = cos(pin.latitude * .pi / 180)
        return Coordinate(
            latitude: pin.latitude - offset * cos(radians),
            longitude: pin.longitude - offset * sin(radians) / cosine
        )
    }

    private(set) var dropState: DropState = .none {
        didSet { updateFirstAddSequence() }
    }
    private(set) var firstAddCard: Bodega? {
        didSet { updateFirstAddSequence() }
    }
    private(set) var hapticTrigger = 0

    /// The first add's sequence is under way: from the submit, through the
    /// camera move and the drop, until its card is dismissed. The month-end
    /// card waits for all of it, not only the card (#221 eng E12), since the
    /// card is `nil` during the camera move. Stored and observed, so a view
    /// that read it while it was false re-renders at the submit (a computed
    /// read that short-circuits never reaches `dropState`).
    private(set) var isFirstAddSequenceActive = false

    /// Centres the map on the coordinate it's given (`cameraCenter(for:)`).
    /// Assigned once the owning view's state exists (`BrowseView` binds it
    /// to its camera position on appear), hence a `var`.
    @ObservationIgnored var moveCamera: (Coordinate) -> Void

    @ObservationIgnored private let firstRunState: FirstRunState
    @ObservationIgnored private let insert: (Bodega) -> Void
    @ObservationIgnored private let setHighlighted: (Bodega.ID?) -> Void
    @ObservationIgnored private let isVoiceOverRunning: () -> Bool
    @ObservationIgnored private let announce: (String) -> Void
    @ObservationIgnored private let onFirstAdd: () -> Void
    @ObservationIgnored private let telemetry: Telemetry
    @ObservationIgnored private let clock: any Clock<Duration>

    /// The add in progress: its bodega, whether it is the first, and the
    /// task waiting out its current step.
    @ObservationIgnored private var current: Bodega?
    @ObservationIgnored private var currentIsFirstAdd = false {
        didSet { updateFirstAddSequence() }
    }
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var cardDismissTask: Task<Void, Never>?
    /// The bodega this coordinator last highlighted, so it only ever clears
    /// its own highlight.
    @ObservationIgnored private var highlightedID: Bodega.ID?

    init(
        firstRunState: FirstRunState,
        insert: @escaping (Bodega) -> Void,
        moveCamera: @escaping (Coordinate) -> Void,
        setHighlighted: @escaping (Bodega.ID?) -> Void,
        isVoiceOverRunning: @escaping () -> Bool = { UIAccessibility.isVoiceOverRunning },
        announce: @escaping (String) -> Void = { AddCompletionCoordinator.postHighPriorityAnnouncement($0) },
        onFirstAdd: @escaping () -> Void = {},
        telemetry: Telemetry = Telemetry(sinks: []),
        clock: any Clock<Duration> = ContinuousClock()
    ) {
        self.firstRunState = firstRunState
        self.insert = insert
        self.moveCamera = moveCamera
        self.setHighlighted = setHighlighted
        self.isVoiceOverRunning = isVoiceOverRunning
        self.announce = announce
        self.onFirstAdd = onFirstAdd
        self.telemetry = telemetry
        self.clock = clock
    }

    /// The pin phase for one bodega.
    func pinPhase(for id: Bodega.ID) -> PinPhase {
        switch dropState {
        case .pending(id): .pending
        case .dropping(id): .dropping
        default: .atRest
        }
    }

    /// A successful add. Everything up to the camera move happens before
    /// this returns; the rest runs on the clock.
    func bodegaWasSubmitted(_ bodega: Bodega) {
        let previous = task
        cancel()

        insert(bodega)
        highlightedID = bodega.id
        setHighlighted(bodega.id)
        let isFirstAdd = firstRunState.markFirstBodegaAdded()
        if isFirstAdd {
            // The first add ends the tutorial (#22).
            onFirstAdd()
        }
        let amenityCount = BodegaFilter.Amenity.allCases.filter { $0.isSatisfied(by: bodega) }.count
        telemetry.capture(.bodegaAdded(isFirst: isFirstAdd, amenityCount: amenityCount))

        current = bodega
        currentIsFirstAdd = isFirstAdd
        dropState = .pending(bodega.id)
        moveCamera(Self.cameraCenter(for: bodega.coordinate, heading: 0))

        let clock = clock
        let telemetry = telemetry
        task = Task { [weak self] in
            // The previous add was cancelled above; let it unwind first.
            await previous?.value
            do {
                try await clock.sleep(for: Self.settleFallback)
            } catch {
                telemetry.record(error, context: "add_completion.settle")
                return
            }
            self?.beginDrop(of: bodega.id)
        }
    }

    /// The map's camera finished moving (`onMapCameraChange(frequency:
    /// .onEnd)`). Starts the drop if a pin is waiting and the camera came to
    /// rest on its `cameraCenter(for:)`; pass `nil` to skip the position check.
    func cameraDidSettle(center: Coordinate? = nil) {
        guard case .pending(let id) = dropState, let bodega = current, bodega.id == id else { return }
        if let center {
            let target = Self.cameraCenter(for: bodega.coordinate, heading: 0)
            let latOff = abs(center.latitude - target.latitude)
            let lonOff = abs(center.longitude - target.longitude)
            guard latOff <= Self.settleTolerance, lonOff <= Self.settleTolerance else { return }
        }
        beginDrop(of: id)
    }

    /// A navigation push: every step not yet
    /// taken is skipped (no card, no haptic if it hasn't fired), the drop
    /// state and highlight are cleared if they belong to this add, and the
    /// card goes away. The insert has already happened and stays.
    func cancel() {
        task?.cancel()
        task = nil
        if let current {
            clearDrop(ifOwnedBy: current.id)
            clearHighlight(ifOwnedBy: current.id)
        }
        current = nil
        currentIsFirstAdd = false
        dismissFirstAddCard()
    }

    /// Done on the card, or its auto-dismiss.
    /// Also releases the first add's highlight, held while the card was up.
    func dismissFirstAddCard() {
        cardDismissTask?.cancel()
        cardDismissTask = nil
        if let card = firstAddCard, current?.id != card.id {
            clearHighlight(ifOwnedBy: card.id)
        }
        firstAddCard = nil
    }

    /// DD15's announcement at high priority, so other speech doesn't cut it
    /// off.
    static func postHighPriorityAnnouncement(_ text: String) {
        var message = AttributedString(text)
        message.accessibilitySpeechAnnouncementPriority = .high
        AccessibilityNotification.Announcement(message).post()
    }

    // MARK: Steps

    private func beginDrop(of id: Bodega.ID) {
        guard dropState == .pending(id), let bodega = current, bodega.id == id else { return }
        task?.cancel()
        dropState = .dropping(id)
        hapticTrigger += 1
        announce(AppCopy.addedAnnouncement(name: bodega.name).text)

        let clock = clock
        let telemetry = telemetry
        let showsCard = currentIsFirstAdd
        task = Task { [weak self] in
            do {
                var elapsed: Duration = .zero
                if showsCard {
                    try await clock.sleep(for: Self.cardDelay)
                    elapsed = Self.cardDelay
                    self?.showFirstAddCard(bodega)
                }
                try await clock.sleep(for: Self.clearDelay - elapsed)
            } catch {
                telemetry.record(error, context: "add_completion.drop")
                return
            }
            self?.finish(id)
        }
    }

    private func showFirstAddCard(_ bodega: Bodega) {
        guard current?.id == bodega.id else { return }
        firstAddCard = bodega
        cardDismissTask?.cancel()
        // VoiceOver users get as long as they need (DD15).
        guard !isVoiceOverRunning() else { return }
        let clock = clock
        let telemetry = telemetry
        cardDismissTask = Task { [weak self] in
            do {
                try await clock.sleep(for: Self.cardTransition + Self.cardAutoDismiss)
            } catch {
                telemetry.record(error, context: "add_completion.card")
                return
            }
            guard self?.firstAddCard?.id == bodega.id else { return }
            self?.dismissFirstAddCard()
        }
    }

    private func finish(_ id: Bodega.ID) {
        guard current?.id == id else { return }
        clearDrop(ifOwnedBy: id)
        // The first add keeps its highlight while its card is up (see
        // `dismissFirstAddCard`).
        if firstAddCard?.id != id {
            clearHighlight(ifOwnedBy: id)
        }
        current = nil
        currentIsFirstAdd = false
        task = nil
    }

    /// Writes only on a change, so observers see the two edges alone.
    private func updateFirstAddSequence() {
        let active = firstAddCard != nil || (currentIsFirstAdd && dropState != .none)
        if active != isFirstAddSequenceActive { isFirstAddSequenceActive = active }
    }

    private func clearDrop(ifOwnedBy id: Bodega.ID) {
        if dropState.bodegaID == id {
            dropState = .none
        }
    }

    private func clearHighlight(ifOwnedBy id: Bodega.ID) {
        guard highlightedID == id else { return }
        highlightedID = nil
        setHighlighted(nil)
    }
}
