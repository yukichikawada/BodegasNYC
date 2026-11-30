import Foundation
import MapKit

/// What the map's floating Streets Walked button shows and opens (#213 PR 2:
/// eng R2, design DS2 and the face table), as a pure function of history,
/// the recorder, the count and the scope, so every row of the table is
/// unit-tested (`MapFloatingButtonsTests`).
///
/// | History | Recorder | Count | Face | Tap |
/// |---|---|---|---|---|
/// | none | off | any | `figure.walk` | intro |
/// | none | paused | any | problem symbol | intro (paused page) |
/// | none | recording | ready | label over "0%" | Your Blocks |
/// | any | off or recording | ready | label over percentage | Your Blocks |
/// | any | paused | ready | problem symbol over percentage | Your Blocks |
/// | any | any | counting | label over "—" | Your Blocks |
/// | any | any | failed or unavailable | `figure.walk` | Your Blocks |
///
/// The first two rows outrank the rest: with no history and no recording
/// there is nothing to count, whatever the count state says.
struct StreetsWalkedButtonFace: Equatable {
    enum Tap: Equatable, Sendable {
        /// `MapScreenView.presentStreetsWalkedIntro()`.
        case intro
        /// `streetsSheet = .yourBlocks`.
        case yourBlocks
    }

    /// The text face's top line.
    enum Top: Equatable, Sendable {
        /// MN, BK, QN, BX, SI, or NYC (`nil`).
        case scope(Borough?)
        /// While paused (design DS2): the problem's own symbol.
        case problem(RecorderProblem)
    }

    enum Face: Equatable, Sendable {
        /// A 52 pt glass circle with one SF Symbol.
        case symbol(String)
        /// A 52 pt fixed-width glass capsule: `top` over the percentage,
        /// `nil` while counting ("—").
        case progress(top: Top, percent: BoroughProgress.Percent?)
    }

    /// The count as the button reads it (`YourBlocksContent.Phase` folded).
    enum Count: Equatable, Sendable {
        case counting
        case ready
        /// The first count failed, or the street data did not load.
        case failed

        init(_ phase: YourBlocksContent.Phase) {
            switch phase {
            case .unavailable, .countFailed: self = .failed
            case .counting: self = .counting
            case .zero, .counted: self = .ready
            }
        }
    }

    static let walkSymbol = "figure.walk"

    let face: Face
    let tap: Tap
    let scope: Borough?
    let pausedProblem: RecorderProblem?

    init(
        hasHistory: Bool,
        recordingState: StreetsWalkedViewModel.RecordingState,
        count: Count,
        scope: Borough?,
        progress: [BoroughProgress]
    ) {
        self.scope = scope
        let paused = recordingState.pausedProblem
        pausedProblem = paused
        guard hasHistory || recordingState == .recording else {
            face = .symbol(paused?.symbolName ?? Self.walkSymbol)
            tap = .intro
            return
        }
        tap = .yourBlocks
        switch count {
        case .failed:
            face = .symbol(Self.walkSymbol)
        case .counting:
            face = .progress(top: .scope(scope), percent: nil)
        case .ready:
            face = .progress(
                top: paused.map(Top.problem) ?? .scope(scope),
                percent: Self.percent(of: scope, in: progress)
            )
        }
    }

    /// The scope's percent: the borough's own, or citywide for `nil`.
    static func percent(of scope: Borough?, in progress: [BoroughProgress]) -> BoroughProgress.Percent {
        if let scope {
            let entry = progress.first { $0.borough == scope }
            return BoroughProgress.percent(walked: entry?.walked ?? 0, total: entry?.total ?? 0)
        }
        let city = progress.reduce((walked: 0, total: 0)) { ($0.walked + $1.walked, $0.total + $1.total) }
        return BoroughProgress.percent(walked: city.walked, total: city.total)
    }

    // MARK: Text

    /// The top line's text when it is a label (MN … NYC), else `nil`.
    var scopeLabel: String? {
        guard case .progress(.scope(let scope), _) = face else { return nil }
        return AppCopy.YourBlocks.shortPlace(scope).copy.text
    }

    /// "3.2%", or "—" while counting; `nil` on a symbol face.
    var percentText: String? {
        guard case .progress(_, let percent) = face else { return nil }
        return percent.map(AppCopy.percentText) ?? AppCopy.countingPlaceholder
    }

    // MARK: VoiceOver (#213 design review, "VoiceOver")

    /// "Your Blocks" when the tap opens Your Blocks, else "Streets Walked".
    var accessibilityLabel: String {
        switch tap {
        case .yourBlocks: AppCopy.YourBlocks.title.copy.text
        case .intro: AppCopy.StreetsWalkedIntro.title.copy.text
        }
    }

    var accessibilityHint: String {
        switch tap {
        case .yourBlocks: AppCopy.YourBlocks.buttonHint.copy.text
        case .intro: AppCopy.YourBlocks.introButtonHint.copy.text
        }
    }

    /// "Brooklyn, 3.2 percent", "New York City, counting", with ", Recording
    /// paused" while paused; a paused symbol face reads "Recording paused";
    /// any other symbol face has no value.
    var accessibilityValue: String {
        let paused = AppCopy.YourBlocks.recordingPausedValue.copy.text
        guard case .progress(_, let percent) = face else {
            return pausedProblem == nil ? "" : paused
        }
        let place = AppCopy.YourBlocks.place(scope).copy.text
        let amount = percent.map(AppCopy.spokenPercent) ?? "counting"
        return pausedProblem == nil ? "\(place), \(amount)" : "\(place), \(amount), \(paused)"
    }
}

/// The map button's scope (#213 spec 3, eng R6): NYC before the first settle
/// and before the mask arrives, recomputed at each settle and, when the mask
/// arrives late, for the last settled region unless the camera is moving.
/// One per map (each window has its own camera).
struct MapButtonScope {
    private(set) var borough: Borough?
    private var lastRegion: MKCoordinateRegion?

    /// The camera came to rest over `region`.
    mutating func cameraDidSettle(region: MKCoordinateRegion, mask: BoroughCellMask?) {
        lastRegion = region
        borough = mask?.scope(for: region)
    }

    /// The mask arrived after the camera settled (eng R6). While the camera
    /// moves the next settle recomputes instead, so the label never changes
    /// mid-gesture (AC 8).
    mutating func maskDidArrive(_ mask: BoroughCellMask, isCameraMoving: Bool) {
        guard !isCameraMoving, let lastRegion else { return }
        borough = mask.scope(for: lastRegion)
    }
}
