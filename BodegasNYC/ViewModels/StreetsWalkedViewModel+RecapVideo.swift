import Foundation

// Recap video (#221 PR 2): its one event.
extension StreetsWalkedViewModel {
    /// `recap_video_shared` (eng E15): the share sheet completed a recap
    /// video. No properties.
    func recapVideoShared() {
        telemetry.capture(.recapVideoShared)
    }
}
