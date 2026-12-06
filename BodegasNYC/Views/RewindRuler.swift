import SwiftUI

/// Rewind's day ruler (#220 design DS4.6, DS4.7): a strip of one tick per
/// day, 22pt apart, under a needle fixed at the centre, moved by a drag (not
/// a `ScrollView`). The selection follows the tick under the needle while
/// dragging and snaps to it on release (0.15 s ease-out, instant under
/// Reduce Motion); both ends clamp with no rubber band and no momentum.
/// Tapping "Today" jumps to today. Drawn in a `Canvas`, only the ticks in
/// view, so a long history costs what fits on screen.
struct RewindRuler: View {
    static let height: CGFloat = 58
    static let dayWidth: CGFloat = 22

    let range: WalkRewind
    let selectionIndex: Int
    let onSelectIndex: (Int) -> Void

    @State private var ticks: [WalkRewindTick] = []
    @State private var dragStart: Double?
    @State private var dragPosition: Double?
    @State private var ruledWidth: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    /// The region's walked colour for the dots (#251 DS1).
    @Environment(\.walkedColor) private var walkedColor

    private var isContrastIncreased: Bool { contrast == .increased }

    var body: some View {
        let position = dragPosition ?? Double(selectionIndex)
        RewindRulerCanvas(
            position: position, ticks: ticks, isContrastIncreased: isContrastIncreased, walkedColor: walkedColor
        )
            .animation(dragPosition != nil || reduceMotion ? nil : .easeOut(duration: 0.15), value: position)
            // Labels cap at .xxLarge (DESIGN.md's third cap exception).
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .mask { if isContrastIncreased { Rectangle() } else { Self.edgeFade } }
            .frame(maxWidth: .infinity)
            .frame(height: Self.height)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { ruledWidth = $0 }
            .contentShape(Rectangle())
            .gesture(drag)
            .onTapGesture { location in tapped(at: location) }
            .onChange(of: range, initial: true) { ticks = range.ticks }
    }

    private static let edgeFade = LinearGradient(
        stops: [
            .init(color: .clear, location: 0),
            .init(color: .black, location: 0.15),
            .init(color: .black, location: 0.85),
            .init(color: .clear, location: 1)
        ],
        startPoint: .leading,
        endPoint: .trailing
    )

    private var drag: some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { value in
                let start = dragStart ?? Double(selectionIndex)
                dragStart = start
                let position = Self.clamped(start - value.translation.width / Self.dayWidth, count: range.count)
                dragPosition = position
                let index = Int(position.rounded())
                if index != selectionIndex { onSelectIndex(index) }
            }
            .onEnded { _ in
                dragStart = nil
                dragPosition = nil
            }
    }

    /// The "Today" label (and its tick) jumps to today.
    private func tapped(at location: CGPoint) {
        guard ruledWidth > 0 else { return }
        let todayX = ruledWidth / 2 + CGFloat(range.count - 1 - selectionIndex) * Self.dayWidth
        if abs(location.x - todayX) <= Self.dayWidth { onSelectIndex(range.count - 1) }
    }

    static func clamped(_ position: Double, count: Int) -> Double {
        min(max(position, 0), Double(max(count - 1, 0)))
    }
}

/// The ruler's drawing at a fractional position (animatable, so the snap
/// slides). Tick 1pt `.secondary` (`.primary` under Increase Contrast), 18pt
/// on a walked day under a 6pt `walked` dot, 10pt otherwise; the 2 x 24pt
/// `.primary` needle; `.caption2` `.primary` labels under the ticks.
private struct RewindRulerCanvas: View, Animatable {
    var position: Double
    let ticks: [WalkRewindTick]
    let isContrastIncreased: Bool
    let walkedColor: Color

    var animatableData: Double {
        get { position }
        set { position = newValue }
    }

    /// Room under the tick baseline for the labels (`.caption2` at `.xxLarge`).
    private static let labelBand: CGFloat = 20

    var body: some View {
        Canvas { context, size in
            let dayWidth = RewindRuler.dayWidth
            let center = size.width / 2
            let baseline = size.height - Self.labelBand
            let tickStyle: GraphicsContext.Shading = isContrastIncreased ? .style(.primary) : .style(.secondary)
            let reach = Double(center / dayWidth) + 1
            let first = max(0, Int((position - reach).rounded(.down)))
            let last = min(ticks.count - 1, Int((position + reach).rounded(.up)))
            if first <= last {
                for index in first ... last {
                    let tick = ticks[index]
                    let tickX = center + CGFloat(Double(index) - position) * dayWidth
                    let height: CGFloat = tick.isWalked ? 18 : 10
                    let tickRect = CGRect(x: tickX - 0.5, y: baseline - height, width: 1, height: height)
                    context.fill(Path(tickRect), with: tickStyle)
                    if tick.isWalked {
                        let dot = CGRect(x: tickX - 3, y: baseline - height - 2 - 6, width: 6, height: 6)
                        context.fill(Path(ellipseIn: dot), with: .color(walkedColor))
                    }
                    if let label = tick.labelText {
                        context.draw(
                            Text(label).font(.caption2).foregroundStyle(.primary),
                            at: CGPoint(x: tickX, y: baseline + 4),
                            anchor: .top
                        )
                    }
                }
            }
            let needle = CGRect(x: center - 1, y: baseline - 24, width: 2, height: 24)
            context.fill(Path(roundedRect: needle, cornerRadius: 1), with: .style(.primary))
        }
        .accessibilityHidden(true)
    }
}
