//
//  UITestLaunch.swift
//  BodegasNYCUITests
//

/// Launch arguments every `-UITestFixtures` launch adds (#236).
enum UITestLaunch {
    /// `UITestFixtures.animationSpeedArgument`: Core Animation runs this many
    /// times faster in the app's windows, so XCUITest's wait for the app to
    /// idle after a tap or launch is shorter. Assertions read settled state.
    static let fastAnimations = ["-UITestAnimationSpeed", "10"]
}
