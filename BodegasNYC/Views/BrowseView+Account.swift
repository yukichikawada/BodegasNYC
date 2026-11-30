import SwiftUI

// MARK: - Settings menu's account and app sections (#21, #127, #147, #213)

extension BrowseView {
    /// What the map's Settings (gear) menu shows above and below its Streets
    /// Walked sections (#213 eng R5): the account ("Your Account…" opens the
    /// Account sheet, #127 DS1, or Sign In), Show Intro Again, then the
    /// sharing switch, the Privacy Policy and the version (#147 DS2, #191).
    /// `MapScreenView` renders the gear; the sheets and the onboarding replay
    /// stay here.
    var settingsAccountSections: SettingsAccountSections {
        SettingsAccountSections(
            isSignedIn: sessionStore.isSignedIn,
            telemetry: telemetry,
            showAccount: { showingAccount = true },
            showSignIn: { showingSignIn = true },
            showIntroAgain: {
                withAnimation(OnboardingView.animation(reduceMotion: reduceMotion)) {
                    showingOnboarding = true
                }
            }
        )
    }

    /// Sign In or the Account sheet closed: VoiceOver goes back to the gear
    /// they opened from (#127 DS7, #213 PR 3).
    func accountSheetDidDismiss() {
        settingsFocusRequest += 1
    }
}

// MARK: - Browse events (#147)

/// `filter_applied` on each change of the required amenities. Search text
/// is not an amenity, so typing never emits.
struct BrowseTelemetryEvents: ViewModifier {
    let telemetry: Telemetry
    let filter: BodegaFilter

    func body(content: Content) -> some View {
        content
            .onChange(of: filter.requiredAmenities) { _, amenities in
                telemetry.capture(.filterApplied(amenityCount: amenities.count))
            }
    }
}
