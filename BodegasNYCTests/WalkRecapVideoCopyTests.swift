//
//  WalkRecapVideoCopyTests.swift
//  BodegasNYCTests
//
//  Share Video's words (#221 PR 2, design DS5, DS7, DS8): the fixed
//  strings, the privacy lines with and without a bodega you added, the
//  file's name and the share sheet's title, and the voice rules over them.
//

import Foundation
import Testing

@testable import BodegasNYC

@Suite
struct WalkRecapVideoCopyTests {
    private typealias R = WalkRecapTests

    /// protects=DS8's strings with their kinds: Share Video, its hint,
    /// "Making the video…", the failure line, "Video ready." and the
    /// privacy lines; fails_when=a string drifts from the design review;
    /// no_claim=where each is shown (view, UI test).
    @Test func fixedStringsMatchTheDesignReview() {
        typealias Video = AppCopy.RecapVideo
        let table: [(Video, CopyString.Kind, String)] = [
            (.shareVideo, .label, "Share Video"),
            (.shareVideoHint, .body, "Shares the whole month."),
            (.makingVideo, .value, "Making the video"),
            (.videoFailed, .body, "The video didn't come out. Try again."),
            (.videoReady, .body, "Video ready."),
            (.privacyWhatGoes, .body, "The video shows the blocks you walked this month and the day each one was new."),
            (.privacyBefore, .body, "Blocks you walked before show too, where they're on the map."),
            (.privacyBodegas, .body, "So do bodegas you added."),
            (.privacyWhereYouLive, .body, "Where you walk most can show where you live.")
        ]
        #expect(table.count == Video.allCases.count)
        for (string, kind, text) in table {
            #expect(string.copy.kind == kind && string.copy.text == text, "\(string)")
        }
        #expect(Video.makingVideo.withTrailingEllipsis == "Making the video\u{2026}")
        #expect(AppCopy.cancelAction.copy.text == "Cancel")
    }

    /// protects=DS8's four privacy lines in order, the fourth Share a
    /// Walk's, and line 2's second sentence only when the month has a
    /// bodega you added; fails_when=the order changes, line 4 is not the
    /// shared one, or the bodega sentence shows without a bodega or is
    /// missing with one; no_claim=the bodega count itself (session tests).
    @Test func privacyLinesFollowTheMonth() {
        let without = AppCopy.recapVideoPrivacyLines(hasBodegasAdded: false).map(\.text)
        #expect(without == [
            "The video shows the blocks you walked this month and the day each one was new.",
            "Blocks you walked before show too, where they're on the map.",
            "Where you walk most can show where you live.",
            "Anyone who gets it can pass it on. It can't be taken back."
        ])
        #expect(without[3] == AppCopy.ShareWalk.consequencePassedOn.copy.text)
        let with = AppCopy.recapVideoPrivacyLines(hasBodegasAdded: true).map(\.text)
        #expect(with[1] == "Blocks you walked before show too, where they're on the map. So do bodegas you added.")
        #expect(with[0] == without[0] && Array(with.dropFirst(2)) == Array(without.dropFirst(2)))
    }

    /// protects=DS8's file name and share title: "Walks, October 2026" for
    /// a finished month, the dates for the current one ("Walks, Nov 1–5,
    /// 2026"), never "so far"; fails_when=the title says "so far", drops
    /// the year, or names the app; no_claim=how a destination shows a
    /// file's name.
    @Test func theTitleNamesTheMonth() {
        let october = WalkRecapMonth(month: R.october, history: R.history(), today: R.nov5)
        let november = WalkRecapMonth(month: R.november, history: R.history(), today: R.nov5)
        #expect(AppCopy.recapVideoTitle(october).text == "Walks, October 2026")
        #expect(AppCopy.recapVideoTitle(november).text == "Walks, Nov 1\u{2013}5, 2026")
    }

    /// protects=AC 9 as eng D3 rewrites it after the probe: the app's
    /// Info.plist has the add-only Photos key (the share sheet offers Save
    /// Video only with it) and no read-write Photos key; fails_when=the
    /// add-only key goes (Save Video disappears) or a key that lets the
    /// app read the library appears; no_claim=the system's prompt wording
    /// or the phone's behaviour (owner check).
    @Test func onlyTheAddOnlyPhotosKey() {
        let info = Bundle.main.infoDictionary ?? [:]
        #expect(info["CFBundleIdentifier"] as? String == "Yukichi.BodegasNYC", "not the app's bundle")
        #expect((info["NSPhotoLibraryAddUsageDescription"] as? String)?.isEmpty == false)
        #expect(info["NSPhotoLibraryUsageDescription"] == nil)
    }

    /// protects=the voice rules (AppCopyVoiceTests' `VoiceRule`) over every
    /// Share Video string, the privacy lines and both titles;
    /// fails_when=a string gains "!", "we", an em dash, the app's name, a
    /// period on a value or a lowercase start; no_claim=tone.
    @Test func everyStringKeepsTheVoice() {
        let october = WalkRecapMonth(month: R.october, history: R.history(), today: R.nov5)
        let november = WalkRecapMonth(month: R.november, history: R.history(), today: R.nov5)
        let copy = AppCopy.RecapVideo.allCases.map(\.copy)
            + AppCopy.recapVideoPrivacyLines(hasBodegasAdded: true)
            + [AppCopy.recapVideoTitle(october), AppCopy.recapVideoTitle(november)]
        for string in copy {
            for rule in VoiceRule.allCases {
                #expect(rule.passes(string), "\(rule) fails for \"\(string.text)\"")
            }
        }
    }
}
