import AVFoundation
import CoreVideo
import UIKit

/// Writes a month's recap video (#221 eng E10, design DS1, DS4, D5): H.264
/// in an `.mp4`, 1080 x 1920 px, 30 fps, no audio, tagged Rec. 709. The
/// frames are `WalkRecapRenderer`'s, so the video is what the tab played:
/// min(8, N + 1) s of the month filling in, then 2 s holding the totals.
///
/// It streams. A frame is 8.3 MB, so 300 held at once would be 2.5 GB: at
/// most one frame picture is alive. Each presentation is drawn once,
/// straight into a buffer from the adaptor's pool, and that buffer is
/// appended for each of its frames at `frame / 30` s, waiting on
/// `isReadyForMoreMediaData`. It runs off the main actor (E7) and takes only
/// the scene's bitmap and projected points.
///
/// Cancellation calls `cancelWriting()` and deletes the file; any failure
/// deletes it too, so a file at `url` is only ever a whole video.
nonisolated enum WalkRecapVideo {
    static let pixelWidth = 1_080
    static let pixelHeight = 1_920

    /// One presentation and how many frames in a row show it.
    struct Run: Equatable, Sendable {
        let presentation: WalkRecapPresentation
        let frames: Int
    }

    struct WriterFailed: Error, Equatable {
        let reason: String
    }

    /// The video's frames as runs of one presentation (DS4): each step for
    /// its share of the play time, then the totals for the hold.
    static func runs(_ timeline: WalkRecapTimeline) -> [Run] {
        var runs: [Run] = []
        for frame in 0 ..< timeline.totalFrames {
            let presentation = timeline.presentation(atFrame: frame)
            if let last = runs.last, last.presentation == presentation {
                runs[runs.count - 1] = Run(presentation: presentation, frames: last.frames + 1)
            } else {
                runs.append(Run(presentation: presentation, frames: 1))
            }
        }
        return runs
    }

    /// Writes `month` over `scene` to `url` and reports the share of
    /// frames written. `runs` is the month's own (`runs(_:)`) unless a test
    /// gives others. `drew` sees each presentation's buffer once it is
    /// drawn, so tests can watch how many stay alive (#239). Throws
    /// `CancellationError` when cancelled and `WriterFailed` when
    /// AVFoundation fails; either way nothing is left at `url`.
    @concurrent
    static func write(
        _ scene: WalkRecapScene,
        month: WalkRecapMonth,
        bodegasAdded: Int,
        to url: URL,
        runs: [Run]? = nil,
        progress: @escaping @Sendable (Double) -> Void = { _ in },
        drew: @escaping @Sendable (CVPixelBuffer) -> Void = { _ in }
    ) async throws {
        let runs = runs ?? Self.runs(month.timeline)
        let writer: AVAssetWriter
        do {
            writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        } catch {
            throw WriterFailed(reason: "\(error)")
        }
        let frames = Frames(scene: scene, month: month, bodegasAdded: bodegasAdded, runs: runs)
        do {
            try await encode(frames, with: writer, progress: progress, drew: drew)
        } catch {
            if writer.status == .writing { writer.cancelWriting() }
            try? FileManager.default.removeItem(at: url)
            throw error
        }
    }

    /// What the frames draw.
    private struct Frames {
        let scene: WalkRecapScene
        let month: WalkRecapMonth
        let bodegasAdded: Int
        let runs: [Run]

        func text(_ presentation: WalkRecapPresentation) -> WalkRecapText {
            month.text(presentation, bodegasAdded: bodegasAdded)
        }
    }

    private static func encode(
        _ frames: Frames,
        with writer: AVAssetWriter,
        progress: @Sendable (Double) -> Void,
        drew: @Sendable (CVPixelBuffer) -> Void
    ) async throws {
        writer.shouldOptimizeForNetworkUse = true
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: outputSettings)
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: pixelWidth,
                kCVPixelBufferHeightKey as String: pixelHeight,
                kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
            ]
        )
        guard writer.canAdd(input) else { throw WriterFailed(reason: "the writer refused the video input") }
        writer.add(input)
        guard writer.startWriting() else { throw failure(of: writer) }
        writer.startSession(atSourceTime: .zero)
        let total = frames.runs.reduce(0) { $0 + $1.frames }
        var frame = 0
        for run in frames.runs {
            try Task.checkCancellation()
            let buffer = try drawn(frames.scene, run.presentation, frames.text(run.presentation), adaptor, writer)
            drew(buffer)
            for _ in 0 ..< run.frames {
                while !input.isReadyForMoreMediaData {
                    guard writer.status == .writing else { throw failure(of: writer) }
                    try await Task.sleep(for: .milliseconds(2))
                }
                try Task.checkCancellation()
                let time = CMTime(value: CMTimeValue(frame), timescale: CMTimeScale(WalkRecapTimeline.framesPerSecond))
                guard adaptor.append(buffer, withPresentationTime: time) else { throw failure(of: writer) }
                frame += 1
                progress(Double(frame) / Double(max(total, 1)))
            }
        }
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw failure(of: writer) }
    }

    /// H.264, the frame's size, tagged Rec. 709.
    private static var outputSettings: [String: Any] {
        [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: pixelWidth,
            AVVideoHeightKey: pixelHeight,
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2
            ],
            AVVideoCompressionPropertiesKey: [
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
                AVVideoExpectedSourceFrameRateKey: WalkRecapTimeline.framesPerSecond,
                AVVideoAllowFrameReorderingKey: false
            ]
        ]
    }

    /// One presentation drawn into a fresh buffer from the adaptor's pool:
    /// the one frame picture alive while its frames are appended.
    private static func drawn(
        _ scene: WalkRecapScene,
        _ presentation: WalkRecapPresentation,
        _ text: WalkRecapText,
        _ adaptor: AVAssetWriterInputPixelBufferAdaptor,
        _ writer: AVAssetWriter
    ) throws -> CVPixelBuffer {
        guard let pool = adaptor.pixelBufferPool else { throw failure(of: writer) }
        var made: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &made)
        guard let buffer = made else { throw WriterFailed(reason: "no pixel buffer") }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let context = CGContext(
            data: CVPixelBufferGetBaseAddress(buffer),
            width: pixelWidth,
            height: pixelHeight,
            bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
            space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else { throw WriterFailed(reason: "no bitmap context") }
        // UIKit's points, top-left origin, at 3x.
        let scale = CGFloat(pixelWidth) / WalkRecapRenderer.frameSize.width
        context.translateBy(x: 0, y: CGFloat(pixelHeight))
        context.scaleBy(x: scale, y: -scale)
        UIGraphicsPushContext(context)
        WalkRecapRenderer.draw(scene, presentation, text: text, part: .frame, in: context)
        UIGraphicsPopContext()
        let tags: [(CFString, CFString)] = [
            (kCVImageBufferColorPrimariesKey, kCVImageBufferColorPrimaries_ITU_R_709_2),
            (kCVImageBufferTransferFunctionKey, kCVImageBufferTransferFunction_ITU_R_709_2),
            (kCVImageBufferYCbCrMatrixKey, kCVImageBufferYCbCrMatrix_ITU_R_709_2)
        ]
        for (key, value) in tags {
            CVBufferSetAttachment(buffer, key, value, .shouldPropagate)
        }
        return buffer
    }

    private static func failure(of writer: AVAssetWriter) -> WriterFailed {
        WriterFailed(reason: writer.error.map { "\($0)" } ?? "writer status \(writer.status.rawValue)")
    }
}
