//
//  WalkRecapVideoTests.swift
//  BodegasNYCTests
//
//  The recap video's writer (#221 PR 2; eng E10, E14; design DS1, DS2, D5;
//  AC 7, AC 8): a deterministic export of October over the flat
//  snapshotter, written by AVFoundation on the test device and decoded back:
//  the file's shape, the frames at the start, the days a block and a pin
//  appear, the day after, and the hold, the hold's totals against the
//  tab's, peak memory while writing, and cancellation. The H.264 encoder
//  of the device the tests run on is the real one (on the pinned
//  simulator, the probe of 2026-12-01 found it encodes).
//

import AVFoundation
import CoreGraphics
import Foundation
import MapKit
import Testing
import UIKit

@testable import BodegasNYC

@Suite(.serialized)
@MainActor
struct WalkRecapVideoTests {
    private typealias F = StreetFixtures
    private typealias R = WalkRecapTests

    private static let ground = [0x24, 0x24, 0x26]
    private static let trail = [0x5A, 0xE3, 0xFF]

    static var october: WalkRecapMonth {
        WalkRecapMonth(month: R.october, history: R.history(), today: R.nov5)
    }

    /// October's scene over the flat snapshot, with one of the owner's
    /// bodegas added on Oct 14 in the middle of the corner's square.
    static func scene(_ month: WalkRecapMonth = october) async throws -> (WalkRecapScene, MKCoordinateRegion) {
        let layers = WalkRecapLayers.make(month: month, prefix: WalkRewindPrefix(history: R.history()), grid: F.cornerGrid())
        let snapshot = try await UITestFixtures.FlatWalkSnapshotter().snapshot(region: layers.region, size: WalkRecapRenderer.mapSize)
        let bodega = WalkRecapOwnBodega(id: UUID(), coordinate: F.coordinate(x: 50, y: 40), kind: .standard, stop: 14)
        return (WalkRecapScene.make(layers: layers, snapshot: snapshot, bodegas: [bodega]), layers.region)
    }

    static func temporaryFile() -> URL {
        URL.temporaryDirectory
            .appending(path: "WalkRecapVideoTests-\(UUID().uuidString)", directoryHint: .isDirectory)
            .appending(path: "video.mp4")
    }

    private static func point(_ x: Double, _ y: Double, region: MKCoordinateRegion) -> CGPoint {
        let coordinate = F.coordinate(x: x, y: y)
        return UITestFixtures.FlatWalkSnapshotter.project(
            CLLocationCoordinate2D(latitude: coordinate.latitude, longitude: coordinate.longitude),
            region: region,
            size: WalkRecapRenderer.mapSize
        )
    }

    /// Writes `month` (or `runs`) over `scene` to a new file.
    static func write(
        _ scene: WalkRecapScene,
        month: WalkRecapMonth = october,
        runs: [WalkRecapVideo.Run]? = nil
    ) async throws -> URL {
        let url = temporaryFile()
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try await WalkRecapVideo.write(scene, month: month, bodegasAdded: 1, to: url, runs: runs)
        return url
    }

    /// October over `scene()`, written once for the tests that only read it (#311): the export is deterministic, and
    /// each write encodes 300 frames. In the temporary directory under one name, so a run replaces the last one's.
    private static let octoberExport = Task { @MainActor in
        let (scene, region) = try await WalkRecapVideoTests.scene()
        let written = try await WalkRecapVideoTests.write(scene)
        let url = URL.temporaryDirectory.appending(path: "WalkRecapVideoTests-october.mp4")
        try? FileManager.default.removeItem(at: url)
        try FileManager.default.moveItem(at: written, to: url)
        try? FileManager.default.removeItem(at: written.deletingLastPathComponent())
        return (url: url, scene: scene, region: region)
    }

    // MARK: Decoding

    /// One decoded frame, BGRA.
    struct Frame {
        let width: Int
        let height: Int
        let bytesPerRow: Int
        let bgra: [UInt8]

        /// The colour at a point of the frame (3 px per point), RGB.
        func color(_ point: CGPoint) -> [Int] {
            let offset = Int(point.y * 3) * bytesPerRow + Int(point.x * 3) * 4
            return [Int(bgra[offset + 2]), Int(bgra[offset + 1]), Int(bgra[offset])]
        }
    }

    struct Decoded {
        let frameCount: Int
        let frames: [Int: Frame]
        let size: CGSize
        let duration: CMTime
        let audioTracks: Int
        let codec: FourCharCode
        let extensions: [String: Any]
        let frameRate: Float
    }

    /// Reads every frame of `url`, keeping `picks`.
    static func decode(_ url: URL, picks: Set<Int>) async throws -> Decoded {
        let asset = AVURLAsset(url: url)
        let track = try #require(try await asset.loadTracks(withMediaType: .video).first)
        let audio = try await asset.loadTracks(withMediaType: .audio)
        let format = try #require(try await track.load(.formatDescriptions).first)
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ])
        reader.add(output)
        #expect(reader.startReading())
        var frames: [Int: Frame] = [:]
        var index = 0
        while let sample = output.copyNextSampleBuffer() {
            if picks.contains(index), let buffer = CMSampleBufferGetImageBuffer(sample) {
                CVPixelBufferLockBaseAddress(buffer, .readOnly)
                let bytesPerRow = CVPixelBufferGetBytesPerRow(buffer)
                let height = CVPixelBufferGetHeight(buffer)
                let base = try #require(CVPixelBufferGetBaseAddress(buffer))
                let bytes = [UInt8](UnsafeRawBufferPointer(start: base, count: bytesPerRow * height))
                frames[index] = Frame(
                    width: CVPixelBufferGetWidth(buffer), height: height, bytesPerRow: bytesPerRow, bgra: bytes
                )
                CVPixelBufferUnlockBaseAddress(buffer, .readOnly)
            }
            index += 1
        }
        return Decoded(
            frameCount: index,
            frames: frames,
            size: try await track.load(.naturalSize),
            duration: try await asset.load(.duration),
            audioTracks: audio.count,
            codec: CMFormatDescriptionGetMediaSubType(format),
            extensions: CMFormatDescriptionGetExtensions(format) as? [String: Any] ?? [:],
            frameRate: try await track.load(.nominalFrameRate)
        )
    }

    /// Nearer the trail's cyan than the map's ground (H.264 is lossy).
    private static func isTrail(_ color: [Int]) -> Bool {
        distance(color, trail) < distance(color, ground)
    }

    private static func isGround(_ color: [Int]) -> Bool {
        distance(color, ground) <= 24
    }

    private static func distance(_ lhs: [Int], _ rhs: [Int]) -> Int {
        zip(lhs, rhs).map { abs($0 - $1) }.reduce(0, +)
    }

    /// The frames the month's checks look at: the start, Oct 3 (its block's
    /// day), Oct 4, Oct 13, Oct 14 (the pin's day) and the last frame.
    static func picks(_ timeline: WalkRecapTimeline) -> [String: Int] {
        [
            "start": 0,
            "oct3": timeline.firstFrame(of: 3),
            "oct4": timeline.firstFrame(of: 4),
            "oct13": timeline.firstFrame(of: 14) - 1,
            "oct14": timeline.firstFrame(of: 14),
            "hold": timeline.totalFrames - 1
        ]
    }

    /// Every way the decoded October video differs from DS2's month filling
    /// in; empty when it is right.
    static func problems(_ decoded: Decoded, region: MKCoordinateRegion) -> [String] {
        let picks = picks(october.timeline)
        let old = point(50, 0, region: region)
        let new = point(0, 40, region: region)
        // 4 pt off the line: inside the 10 pt mark, 1.5 pt outside the 5 pt trail.
        let newEdge = CGPoint(x: new.x + 4, y: new.y)
        let oldEdge = CGPoint(x: old.x, y: old.y - 4)
        let pin = point(50, 40, region: region)
        var problems: [String] = []
        func frame(_ name: String) -> Frame? { picks[name].flatMap { decoded.frames[$0] } }
        func check(_ name: String, _ ok: (Frame) -> Bool, _ why: String) {
            guard let frame = frame(name) else { return problems.append("no \(name) frame") }
            if !ok(frame) { problems.append("\(name): \(why)") }
        }
        check("start", { isTrail($0.color(old)) }, "the block from before the month is missing")
        check("start", { isGround($0.color(new)) }, "Oct 3's block shows before its day")
        check("start", { isGround($0.color(pin)) }, "the pin shows before its day")
        check("oct3", { isTrail($0.color(new)) }, "Oct 3's block is missing on its day")
        check("oct3", { isTrail($0.color(newEdge)) }, "Oct 3's block has no double-width mark on its day")
        check("oct3", { isGround($0.color(oldEdge)) }, "the old block is marked")
        check("oct4", { isTrail($0.color(new)) }, "Oct 3's block left")
        check("oct4", { isGround($0.color(newEdge)) }, "the mark outlived its day")
        check("oct13", { isGround($0.color(pin)) }, "the pin shows before Oct 14")
        check("oct14", { !isGround($0.color(pin)) }, "the pin is missing on Oct 14")
        check("hold", { !isGround($0.color(pin)) }, "the pin left in the hold")
        check("hold", { isTrail($0.color(new)) && isGround($0.color(newEdge)) }, "the hold is not all plain")
        check("hold", { isTrail($0.color(old)) }, "the old block left in the hold")
        return problems
    }

    // MARK: Tests

    /// protects=AC 7 with design D5's timing and E10's file: October (31
    /// days) is one H.264 video track, 1080 x 1920, 30 fps, 300 frames,
    /// 10 s within one frame, no audio track, tagged Rec. 709; a one-day
    /// month is 4 s (120 frames: 2 s of play, then the 2 s hold);
    /// fails_when=the frame count, size, rate or length drifts, an audio
    /// track appears, the codec is not H.264, or the colour tags are
    /// missing; no_claim=how other players treat the tags, the phone's
    /// encoder (the test runs on the simulator's).
    @Test func theFileIsTheMonthAtThirtyFramesASecond() async throws {
        let decoded = try await Self.decode(Self.octoberExport.value.url, picks: [])
        #expect(decoded.frameCount == 300)
        #expect(decoded.size == CGSize(width: 1_080, height: 1_920))
        #expect(abs(decoded.duration.seconds - 10) <= 1.0 / 30)
        #expect(abs(decoded.frameRate - 30) < 0.01)
        #expect(decoded.audioTracks == 0)
        #expect(decoded.codec == kCMVideoCodecType_H264)
        #expect(decoded.extensions["CVImageBufferColorPrimaries"] as? String == "ITU_R_709_2")
        #expect(decoded.extensions["CVImageBufferTransferFunction"] as? String == "ITU_R_709_2")
        #expect(decoded.extensions["CVImageBufferYCbCrMatrix"] as? String == "ITU_R_709_2")

        let oneDay = WalkRecapMonth(month: R.november, history: R.history(), today: WalkedDayKey(value: 20261101))
        #expect(oneDay.dayCount == 1)
        let (shortScene, _) = try await Self.scene(oneDay)
        let short = try await Self.write(shortScene, month: oneDay)
        defer { try? FileManager.default.removeItem(at: short.deletingLastPathComponent()) }
        let decodedShort = try await Self.decode(short, picks: [])
        #expect(decodedShort.frameCount == 120)
        #expect(abs(decodedShort.duration.seconds - 4) <= 1.0 / 30)
    }

    /// protects=E14's deterministic export, decoded: at frame 0 only the
    /// block walked before the month and no pin; on Oct 3 its new block
    /// appears at double width beside the old one at single width; on Oct 4
    /// it is plain; the Oct 14 bodega is absent on Oct 13 and present from
    /// Oct 14; in the hold the pin stays and every block is plain; and a
    /// video of three hundred copies of the end frame fails the same
    /// checks; fails_when=the video holds one picture, a block or pin shows
    /// early or late, the mark outlives its day, or the hold drops what the
    /// month added; no_claim=MapKit's tiles (the flat #242426 stand-in), the
    /// pin's glyph, frames other than the six decoded.
    @Test func decodedFramesShowTheMonthFillingIn() async throws {
        let (url, scene, region) = try await Self.octoberExport.value
        let picks = Set(Self.picks(Self.october.timeline).values)
        let decoded = try await Self.decode(url, picks: picks)
        #expect(Self.problems(decoded, region: region).isEmpty, "\(Self.problems(decoded, region: region))")

        let still = try await Self.write(scene, runs: [WalkRecapVideo.Run(presentation: .totals, frames: 300)])
        defer { try? FileManager.default.removeItem(at: still.deletingLastPathComponent()) }
        let stillDecoded = try await Self.decode(still, picks: picks)
        #expect(stillDecoded.frameCount == 300)
        #expect(!Self.problems(stillDecoded, region: region).isEmpty, "300 copies of the end frame passed")
    }

    /// protects=AC 7's "its last frame shows the same totals as the tab's
    /// end state": the decoded last frame's band matches the renderer's
    /// totals frame for the same month and bodega count (the tab draws the
    /// same text, `month.text(.totals, …)`), and is told apart from the
    /// last day's frame, whose band reads "Oct 31"; fails_when=the hold
    /// shows a step's line, another count or no band; no_claim=pixel
    /// equality (H.264 is lossy: means within a tolerance).
    @Test func theLastFrameShowsTheTabsTotals() async throws {
        let (url, scene, _) = try await Self.octoberExport.value
        let decoded = try await Self.decode(url, picks: [299])
        let last = try #require(decoded.frames[299])
        func rgba(_ presentation: WalkRecapPresentation) throws -> [UInt8] {
            let image = WalkRecapRenderer.render(
                scene, presentation, text: Self.october.text(presentation, bodegasAdded: 1), part: .frame, scale: 3
            )
            let cgImage = try #require(image.cgImage)
            var bytes = [UInt8](repeating: 0, count: 1_080 * 1_920 * 4)
            let context = try #require(CGContext(
                data: &bytes, width: 1_080, height: 1_920, bitsPerComponent: 8, bytesPerRow: 1_080 * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: 1_080, height: 1_920))
            return bytes
        }
        // The band's first two lines, 16 pt from the sides.
        func meanDifference(_ rendered: [UInt8]) -> Double {
            var total = 0
            var count = 0
            for y in stride(from: 440 * 3, to: 510 * 3, by: 2) {
                for x in stride(from: 16 * 3, to: 344 * 3, by: 2) {
                    let decodedRGB = last.color(CGPoint(x: Double(x) / 3, y: Double(y) / 3))
                    let offset = (y * 1_080 + x) * 4
                    for channel in 0 ..< 3 {
                        total += abs(decodedRGB[channel] - Int(rendered[offset + channel]))
                    }
                    count += 3
                }
            }
            return Double(total) / Double(count)
        }
        let totals = meanDifference(try rgba(.totals))
        let lastDay = meanDifference(try rgba(.stop(31)))
        #expect(totals < 4, "the hold's band is \(totals) from the totals")
        #expect(lastDay > totals * 2, "the hold's band is as near the last day (\(lastDay)) as the totals (\(totals))")
    }

    /// Writes October over `scene`, watching the buffers it draws and the
    /// footprint after each frame.
    private static func watchedWrite(
        _ scene: WalkRecapScene
    ) async throws -> (buffers: DrawnBuffers, baseline: UInt64, samples: [UInt64]) {
        let url = temporaryFile()
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let buffers = DrawnBuffers()
        let trace = Footprint.Trace()
        let baseline = Footprint.now()
        try await WalkRecapVideo.write(
            scene, month: october, bodegasAdded: 1, to: url,
            progress: { _ in
                buffers.count()
                trace.sample()
            },
            drew: { buffers.add($0) }
        )
        return (buffers, baseline, trace.samples)
    }

    /// protects=E10's streaming: October's 33 presentations (32 steps and
    /// the totals) are each drawn once, and after every one of its 300
    /// frames at most three drawn buffers are alive (the one being appended
    /// and any the encoder still holds; measured: never more than two), and
    /// none once the write returns. Counted through weak references to the
    /// buffers `write` hands to `drew`, so nothing else in the test process
    /// moves it (#239: the process-wide peak comparison it replaces failed
    /// once in six runs with other lanes busy). A coarse footprint ceiling
    /// stays as a backstop for pictures held outside the buffers: the rise
    /// is about +380 MB on the pinned simulator (iOS 26.5, software
    /// encoder, most of it the encoder's working set), up to +467 MB with
    /// another lane building, against 1,000 MB (QA: 600 MB left about
    /// 130 MB over a process-wide figure, the kind of margin #239 was
    /// filed for), while 300 frames held would be 2.5 GB;
    /// fails_when=steps are drawn ahead and held, a buffer is kept per run
    /// or per frame, a buffer outlives the write, or the footprint passes
    /// 1,000 MB;
    /// no_claim=the phone's footprint (eng's 150 MB target is for the
    /// phone's hardware encoder: owner check), memory freed between samples.
    @Test func writingHoldsOneFrameAtATime() async throws {
        let (scene, _) = try await Self.scene()
        let start = ContinuousClock.now
        let (buffers, baseline, samples) = try await Self.watchedWrite(scene)
        let elapsed = ContinuousClock.now - start
        let peak = (Double(samples.max() ?? 0) - Double(baseline)) / 1_048_576
        print("WalkRecapVideoTests: October 300 frames in \(elapsed); at most \(buffers.mostAlive) "
            + "buffers alive; peak +\(Int(peak)) MB")
        #expect(samples.count == 300 && buffers.counts.count == 300)
        #expect(buffers.drawn == WalkRecapVideo.runs(Self.october.timeline).count)
        #expect(buffers.mostAlive <= 3, "\(buffers.mostAlive) drawn buffers alive at once: \(buffers.counts)")
        #expect(buffers.alive == 0, "\(buffers.alive) drawn buffers outlived the write")
        #expect(peak < 1000, "writing raised the footprint by \(peak) MB")
    }

    /// protects=AC 8 and E10 for cancellation: a write cancelled part way
    /// throws `CancellationError` and leaves no file at its URL;
    /// fails_when=a partial `.mp4` stays, or the write finishes anyway;
    /// no_claim=the share flow's directory (WalkRecapVideoMakerTests).
    @Test func aCancelledWriteLeavesNoFile() async throws {
        let (scene, _) = try await Self.scene()
        let url = Self.temporaryFile()
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        await #expect(throws: CancellationError.self) {
            try await WalkRecapVideo.write(scene, month: Self.october, bodegasAdded: 1, to: url) { share in
                if share > 0.3 { withUnsafeCurrentTask { $0?.cancel() } }
            }
        }
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    /// protects=DS4's steps in the video: the runs cover exactly the
    /// timeline's frames, one run per step in order (0 to N), then the
    /// totals for the 60 hold frames; fails_when=a step is skipped or
    /// repeated, or the hold is not the totals; no_claim=none beyond protects.
    @Test func runsFollowTheTimeline() {
        for days in [1, 3, 7, 28, 31] {
            let timeline = WalkRecapTimeline(days: days)
            let runs = WalkRecapVideo.runs(timeline)
            #expect(runs.reduce(0) { $0 + $1.frames } == timeline.totalFrames)
            #expect(runs.map(\.presentation) == (0 ... days).map { .stop($0) } + [.totals])
            #expect(runs.last?.frames == 60)
        }
    }
}

/// The process's physical footprint (what iOS counts against an app).
nonisolated enum Footprint {
    static func now() -> UInt64 {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? info.phys_footprint : 0
    }

    /// The footprint after each frame.
    final class Trace: @unchecked Sendable {
        private let lock = NSLock()
        private var taken: [UInt64] = []

        var samples: [UInt64] { lock.withLock { taken } }

        func sample() {
            let now = Footprint.now()
            lock.withLock { taken.append(now) }
        }
    }
}

/// Weak references to the buffers a write drew (#239): how many are still
/// alive after each frame, and once it is done.
final class DrawnBuffers: @unchecked Sendable {
    private final class Reference {
        weak var buffer: CVPixelBuffer?
        init(_ buffer: CVPixelBuffer) { self.buffer = buffer }
    }

    private let lock = NSLock()
    private var references: [Reference] = []
    private var taken: [Int] = []

    var drawn: Int { lock.withLock { references.count } }
    var alive: Int { lock.withLock { references.count { $0.buffer != nil } } }
    var counts: [Int] { lock.withLock { taken } }
    var mostAlive: Int { counts.max() ?? 0 }

    func add(_ buffer: CVPixelBuffer) {
        lock.withLock { references.append(Reference(buffer)) }
    }

    func count() {
        let now = alive
        lock.withLock { taken.append(now) }
    }
}
