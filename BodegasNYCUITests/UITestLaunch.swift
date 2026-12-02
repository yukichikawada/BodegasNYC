//
//  UITestLaunch.swift
//  BodegasNYCUITests
//

/// Launch arguments every `-UITestFixtures` launch adds (#236).
enum UITestLaunch {
    /// `UITestFixtures.noAnimationsArgument`: UIKit animations off, so a sheet,
    /// push, menu or alert is on screen settled at once. XCUITest waits for the
    /// app to go idle after every tap; with animations that wait was 0.7 to
    /// 2.3 s a tap, without them it is about 0. Assertions read settled state.
    static let noAnimations = ["-UITestNoAnimations"]
}
