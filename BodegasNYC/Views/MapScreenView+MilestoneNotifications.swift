import SwiftUI
import UIKit

// A tapped milestone notification (#280 PR 4): it opens over the map once
// nothing else is up, by the rule a walk link waits by.
extension MapScreenView {
    var milestoneNotifications: MilestoneNotifications? { streetsWalkedViewModel?.notifications }

    func milestoneTapHooks(_ content: some View) -> some View {
        content.task(id: MilestoneTapKey(
            tap: milestoneNotifications?.tapped?.id, scenePhase: scenePhase, isForeground: isForeground
        )) { await openTappedMilestones() }
    }

    private struct MilestoneTapKey: Hashable {
        let tap: Int?
        let scenePhase: ScenePhase
        let isForeground: Bool
    }

    /// Re-checks every 0.5 s while a tap waits, as a walk link does.
    private func openTappedMilestones() async {
        var gate = SharedWalkPresentation()
        while let tap = milestoneNotifications?.tapped, !Task.isCancelled {
            let inputs = SharedWalkPresentation.Inputs(
                isEnvironmentReady: isMapUncovered, isOnboardingShowing: false,
                isSomethingPresented: SharedWalkPresenter.isSomethingPresented()
            )
            if gate.check(inputs, now: Date()), let streetsWalkedViewModel {
                let destination = await streetsWalkedViewModel.destination(of: tap)
                // Cancelled or covered meanwhile: it still waits.
                if !Task.isCancelled, isMapUncovered, milestoneNotifications?.take(tap) == true {
                    if let destination { open(destination) }
                    return
                }
            }
            guard (try? await Task.sleep(for: SharedWalkPresentation.pollInterval)) != nil else { return }
        }
    }

    /// The Settings menu's item (DS10): the app's page under Notifications in
    /// Settings, or the prompt when the phone was never asked.
    func openMilestoneNotificationSettings() {
        guard let milestoneNotifications else { return }
        if milestoneNotifications.access == .notAsked {
            Task { await milestoneNotifications.requestAccess() }
        } else if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
            UIApplication.shared.open(url)
        }
    }
}

/// Goes back to the map for a tapped notification, as `HistoryFileLanding`
/// does for a file: a pushed detail is popped once nothing is over it. Goes on
/// the `NavigationStack` itself: its root's tasks do not start under a detail.
struct MilestoneTapLanding: ViewModifier {
    @Binding var path: [Bodega]
    let isOnboardingShowing: Bool
    let notifications: MilestoneNotifications?
    @Environment(\.scenePhase) private var scenePhase

    private struct Key: Hashable {
        let tap: Int?
        let isOnboardingShowing: Bool
        let isOnMap: Bool
        let scenePhase: ScenePhase
    }

    func body(content: Content) -> some View {
        content.task(id: Key(
            tap: notifications?.tapped?.id, isOnboardingShowing: isOnboardingShowing,
            isOnMap: path.isEmpty, scenePhase: scenePhase
        )) {
            while notifications?.tapped != nil, !path.isEmpty, !Task.isCancelled {
                if scenePhase == .active, !isOnboardingShowing, !SharedWalkPresenter.isSomethingPresented() {
                    path = []
                    return
                }
                guard (try? await Task.sleep(for: SharedWalkPresentation.pollInterval)) != nil else { return }
            }
        }
    }
}
