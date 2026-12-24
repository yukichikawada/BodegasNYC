//
//  RegionLinkTests.swift
//  BodegasNYCTests
//
//  Share link version 2 (#249 spec PR 3 item 7, AC 15, eng A5, A9): a walk
//  outside New York City leads its payload with its region id; New York
//  City's links stay version 1; a region this build does not know needs an
//  update; a version 2 link that does not decode is damaged. Payloads are
//  built here from raw varints and raw DEFLATE, independent of `encode`.
//

import Foundation
import Testing

@testable import BodegasNYC

@MainActor
struct RegionLinkTests {
    private typealias L = SharedWalkLinkTests

    /// The first `count` blocks of Lancaster's street file, in file order.
    private static func lancasterIDs(_ count: Int) throws -> Set<UInt32> {
        let grid = try StreetGridLoader.shared.grid(for: Region.lancaster.id)
        return Set((0 ..< count).map { grid.physicalIDs[$0] })
    }

    private static func walk(_ ids: Set<UInt32>, regionID: Int, estimate: Bool = false) -> SharedWalk {
        SharedWalk(
            firstDay: WalkedDayKey(value: 20261103), lastDay: WalkedDayKey(value: 20261109), blockIDs: ids,
            meters: 3_380, newCount: min(6, ids.count), isEstimate: estimate, regionID: regionID
        )
    }

    /// protects=AC 15: Lancaster walks of 1, 25, 400 and 2,000 blocks, with and without the estimate flag,
    /// encode to `#2.` links of at most 2,000 characters that decode to the same walk with region id 2;
    /// fails_when=a Lancaster walk encodes as version 1, loses its region in the round trip, or any field
    /// changes; no_claim=real walks' link lengths (Lancaster blocks in file order stand in for a walk).
    @Test(arguments: [1, 25, 400, 2_000])
    func aLancasterWalkRoundTripsAsVersion2(_ count: Int) throws {
        let ids = try Self.lancasterIDs(count)
        for estimate in [false, true] {
            let walk = Self.walk(ids, regionID: Region.lancaster.id, estimate: estimate)
            guard case .url(let url) = SharedWalkLink.encode(walk) else {
                Issue.record("\(count) Lancaster blocks did not encode")
                continue
            }
            #expect(url.absoluteString.hasPrefix(SharedWalkLink.base + "#2."))
            #expect(url.absoluteString.count <= SharedWalkLink.maxURLLength)
            let decoded = SharedWalkLink.decode(url)
            #expect(decoded == .walk(walk))
            if case .walk(let back) = decoded { #expect(back.regionID == 2) }
        }
    }

    /// protects=AC 15's "a walk in region 1 still encodes as version 1": a New York walk's link starts `#1.`
    /// and its payload is exactly version 1's varints (no region id), raw-deflated as before, so installed
    /// copies of 1.2.0 read it; the UI tests' version 1 link (made outside the app) still decodes as region
    /// 1; fails_when=New York's link gains a leading region varint, a version 2 prefix, or any other byte;
    /// no_claim=that 1.2.0's binary reads it (its decoder is this one's version 1 path, unchanged).
    @Test func aNewYorkWalkIsStillVersion1ByteForByte() throws {
        let walk = Self.walk([7, 9, 30], regionID: RegionCatalog.legacyRegionID)
        guard case .url(let url) = SharedWalkLink.encode(walk) else {
            Issue.record("the New York walk did not encode")
            return
        }
        let expected = SharedWalkLink.base + "#" + L.fragment([20261103, 6, 3_380, 3, 0, 3, 7, 2, 21])
        #expect(url.absoluteString == expected)
        let fixture = try #require(URL(string: L.uiTestLink))
        guard case .walk(let decoded) = SharedWalkLink.decode(fixture) else {
            Issue.record("the version 1 fixture link did not decode")
            return
        }
        #expect(decoded.regionID == RegionCatalog.legacyRegionID)
    }

    /// protects=eng A5 and A9: a well-formed version 2 payload whose region id the catalog does not know (0,
    /// 4, 4,000) is `.needsUpdate`; a version 2 link whose payload is not base64url, does not inflate, is
    /// empty, holds only a region id, or breaks a version 1 rule after a known region id is `.damaged`; a
    /// version 2 link naming region 1 decodes as New York's walk; fails_when=an unknown region decodes, a
    /// damaged `#2` reads as needing an update, or a known region's bad payload decodes; no_claim=what a
    /// later region's payload will hold.
    @Test func version2UnknownRegionsNeedAnUpdateAndBadPayloadsAreDamaged() {
        let body: [UInt32] = L.header + [7]
        // #252 PR B: region 3 is the Bay Area, so 4 stands for a region this build does not know.
        for unknown: UInt32 in [0, 4, 4_000] {
            #expect(SharedWalkLink.decode(fragment: L.fragment([unknown] + body, version: "2")) == .needsUpdate)
        }
        #expect(SharedWalkLink.decode(fragment: "2.AAAAAAAA.w") == .damaged)
        #expect(SharedWalkLink.decode(fragment: "2.abc.w") == .damaged)
        #expect(SharedWalkLink.decode(fragment: "2.!!!garbage") == .damaged)
        #expect(SharedWalkLink.decode(fragment: "2..w") == .damaged)
        #expect(SharedWalkLink.decode(fragment: L.fragment(rawPayload: [], version: "2")) == .damaged)
        #expect(SharedWalkLink.decode(fragment: L.fragment([2], version: "2")) == .damaged)
        #expect(SharedWalkLink.decode(fragment: L.fragment([2, 20261131, 0, 100, 1, 0, 1, 7], version: "2")) == .damaged)
        #expect(SharedWalkLink.decode(fragment: L.fragment([2] + body, extra: [1], version: "2")) == .damaged)
        #expect(SharedWalkLink.decode(fragment: String(L.fragment([2] + body, version: "2").dropLast(2))) == .damaged)

        guard case .walk(let lancaster) = SharedWalkLink.decode(fragment: L.fragment([2] + body, version: "2")) else {
            Issue.record("a well-formed Lancaster payload did not decode")
            return
        }
        #expect(lancaster.regionID == 2 && lancaster.blockIDs == [7] && lancaster.firstDay == WalkedDayKey(value: 20261103))
        guard case .walk(let newYork) = SharedWalkLink.decode(fragment: L.fragment([1] + body, version: "2")) else {
            Issue.record("a version 2 payload naming region 1 did not decode")
            return
        }
        #expect(newYork.regionID == 1)
    }

    /// protects=encode refuses a walk in a region the catalog does not know (its zone is unknown, and the
    /// decoder would ask for an update) instead of writing a link no build opens; fails_when=such a walk
    /// encodes; no_claim=that real history can hold one (every saved row's region is in the catalog).
    @Test func encodeRefusesAnUnknownRegion() {
        #expect(SharedWalkLink.encode(Self.walk([7], regionID: 9)) == .tooLong)
        #expect(ShareWalkForm.link(for: Self.walk([7], regionID: 9)) == nil)
    }

    /// protects=eng A5's load trigger: an opened Lancaster link becomes the pending walk with region 2, records
    /// `ok`, and draws its route on a fresh loader that has parsed nothing, loading Lancaster's street file
    /// (and not New York's) with no Streets Walked store; the sheet's spoken map value leads with
    /// "Lancaster" as the sender's picture does, while a New York walk's value is unchanged;
    /// fails_when=the drawing reads New York's file (no block known, "None of these blocks…"), or the
    /// value names no place outside New York or gains one in it; no_claim=the sheet's layout (UI tests).
    @Test func aLancasterLinkDrawsOnAnEmptyStore() async throws {
        let ids = try Self.lancasterIDs(12)
        let walk = Self.walk(ids, regionID: Region.lancaster.id)
        guard case .url(let url) = SharedWalkLink.encode(walk) else {
            Issue.record("did not encode")
            return
        }
        let (telemetry, sink) = makeRecordingTelemetry()
        let inbox = SharedWalkInbox { telemetry.capture($0) }
        inbox.receive(url)
        #expect(inbox.pending?.result == .walk(walk))
        #expect(sink.events == [.sharedWalkOpened(result: .opened)])

        let loader = StreetGridLoader { try StreetGridLoader.shared.grid(for: $0) }
        let drawing = await SharedWalkDrawing.load(walk, loader: loader)
        guard case .ready(let runs, let known) = drawing else {
            Issue.record("did not draw: \(drawing)")
            return
        }
        #expect(known == 12 && !runs.isEmpty)
        #expect(loader.loads(for: Region.lancaster.id) == 1 && loader.loads(for: 1) == 0)
        if case .walk(let screenWalk, _) = SharedWalkScreen.make(.walk(walk), drawing: drawing) {
            #expect(screenWalk.regionID == 2)
        } else {
            Issue.record("the sheet shows a message for a drawable Lancaster walk")
        }

        let value = AppCopy.sharedWalkMapValue(walk, someNotShown: false).text
        // #251 PR B: the place is the region's, "Los Angeles County", now that both its areas are counted.
        #expect(value == "Los Angeles County, November 3 to November 9, 2026, 12 blocks, 6 new to them, 2.1 miles.")
        let newYork = Self.walk(ids, regionID: 1)
        #expect(AppCopy.sharedWalkMapValue(newYork, someNotShown: false).text
            == "November 3 to November 9, 2026, 12 blocks, 6 new to them, 2.1 miles.")
    }
}
