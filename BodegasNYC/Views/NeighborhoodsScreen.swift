import SwiftUI
import UIKit

/// The Neighborhoods screen (#297 PR 2, design DS3 to DS5), pushed from its
/// row in Your Blocks, or opened by the map's medal or a notification for
/// several neighborhood milestones. One group per borough with progress: the
/// borough's map beside its name and counts, then its badges. Only a
/// neighborhood with progress has one. The order is settled once and stays
/// while the screen is open; numbers and pictures change in place.
struct NeighborhoodsScreen: View {
    let viewModel: StreetsWalkedViewModel
    /// The neighborhood its own screen opened over this one for: where Back
    /// from it lands.
    var openedOver: String?
    let onOpen: (String) -> Void
    /// Closes the whole sheet.
    let onDone: () -> Void
    @State private var order: NeighborhoodsContent.Order?
    /// The last borough walked in comes first, which the streets say. The
    /// last count's are there when the screen opens from its row; opened from
    /// the map, or during a count, it waits this long for them at most.
    @State private var isWaiting = true
    @State private var width: CGFloat = 0
    @State private var opened: String?
    @AccessibilityFocusState private var focused: String?

    static let patience: Duration = .seconds(1)
    static let margin: CGFloat = 16

    var body: some View {
        let input = viewModel.neighborhoodsInput
        let record = viewModel.milestoneRecord.neighborhoods
        let settled = viewModel.neighborhoodsAreSettled(hasWaited: !isWaiting)
        ScrollViewReader { reader in
            ScrollView {
                // Listed once, it stays: a count that lands later does not blank it.
                if let input, settled || order != nil {
                    content(NeighborhoodsContent(input).ordered(by: order), input: input)
                }
            }
            .task { await returnToBadge(reader, input: input) }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(AppCopy.Neighborhoods.title.copy.text)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(AppCopy.doneAction.copy.text, action: onDone)
            }
        }
        .task(id: viewModel.neighborhoodsLoad) { await viewModel.loadNeighborhoods() }
        .task {
            try? await Task.sleep(for: Self.patience)
            isWaiting = false
        }
        // Only once there are numbers to order by.
        .onChange(of: settled && input?.shares != nil && record.all != nil, initial: true) { _, isReady in
            if isReady, order == nil, let input { order = NeighborhoodsContent(input).order }
        }
    }

    /// Back from a neighborhood: to its badge, for VoiceOver too.
    private func returnToBadge(_ reader: ScrollViewProxy, input: NeighborhoodsInput?) async {
        guard let code = opened ?? openedOver else { return }
        if opened == nil, let borough = input?.all?.neighborhood(code: code)?.areaCode {
            // Its borough first: a badge is not there to scroll to before.
            reader.scrollTo(borough, anchor: .top)
            try? await Task.sleep(for: .milliseconds(50))
            reader.scrollTo(code, anchor: .center)
        }
        focused = code
    }

    @ViewBuilder
    private func content(_ content: NeighborhoodsContent, input: NeighborhoodsInput) -> some View {
        // Lazy: a borough below the screen costs nothing until it is scrolled to.
        LazyVStack(alignment: .leading, spacing: 24) {
            switch content.state {
            case .failed(let phase):
                if let line = YourBlocksSheet.failureLine(phase) {
                    message(AppCopy.yourBlocksLine(line, in: input.region.voice).text, id: "neighborhoods.failure")
                }
            case .empty:
                message(AppCopy.Neighborhoods.empty.copy.text, id: "neighborhoods.empty")
            case .counting, .listed:
                ForEach(content.boroughs) { group($0, input: input).id($0.id) }
                if !content.boroughs.isEmpty {
                    Text(AppCopy.Neighborhoods.footer.copy.text)
                        .font(.footnote)
                        .foregroundStyle(Color.textMuted)
                        .padding(.horizontal, Self.margin)
                        .accessibilityIdentifier("neighborhoods.footer")
                }
            }
        }
        .padding(Self.margin)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func message(_ text: String, id: String) -> some View {
        Text(text)
            .font(.body)
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Self.margin)
            .background(Self.ground)
            .accessibilityIdentifier(id)
    }

    private func group(_ borough: NeighborhoodsContent.Borough, input: NeighborhoodsInput) -> some View {
        VStack(alignment: .leading, spacing: Self.margin) {
            BoroughHeader(
                borough: borough,
                outlines: viewModel.milestoneRecord.neighborhoods.outlines,
                streets: viewModel.milestoneRecord.neighborhoods.streets,
                color: input.region.palette.walkedColor
            )
            if !borough.badges.isEmpty {
                Divider()
                NeighborhoodGrid(
                    badges: borough.badges,
                    width: width - Self.margin * 4,
                    container: width,
                    outlines: viewModel.milestoneRecord.neighborhoods.outlines,
                    streets: viewModel.milestoneRecord.neighborhoods.streets,
                    color: input.region.palette.walkedColor,
                    focused: $focused
                ) { code in
                    opened = code
                    onOpen(code)
                }
            }
        }
        .padding(Self.margin)
        .background(Self.ground)
    }

    private static var ground: some View {
        RoundedRectangle(cornerRadius: 12).fill(Color(.secondarySystemGroupedBackground))
    }
}

/// A borough's map beside its name, "9 of 32 started" and "1 finished"; over
/// them at the accessibility sizes. VoiceOver hears the numbers with the map.
private struct BoroughHeader: View {
    let borough: NeighborhoodsContent.Borough
    let outlines: NeighborhoodOutlines?
    let streets: NeighborhoodStreets?
    let color: Color
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 16))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 16))
        layout {
            BoroughMapView(borough: borough, outlines: outlines, streets: streets, color: color)
                .accessibilityIdentifier("neighborhoods.borough.\(borough.id)")
            VStack(alignment: .leading, spacing: 4) {
                Text(borough.name)
                    .font(.title2.bold())
                    .foregroundStyle(.primary)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilitySortPriority(1)
                Group {
                    Text(borough.started.map { AppCopy.neighborhoodsStarted($0, of: borough.total).text }
                        ?? AppCopy.countingPlaceholder)
                    if borough.started != nil, borough.finished > 0 {
                        Text(AppCopy.neighborhoodsFinished(borough.finished).text)
                    }
                }
                .font(.subheadline)
                .monospacedDigit()
                .foregroundStyle(Color.textMuted)
                .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .contain)
    }
}

/// The badges of one borough. Lazy, so only those on screen are drawn (eng
/// E6).
private struct NeighborhoodGrid: View {
    let badges: [NeighborhoodsContent.Badge]
    let width: CGFloat
    let container: CGFloat
    let outlines: NeighborhoodOutlines?
    let streets: NeighborhoodStreets?
    let color: Color
    @AccessibilityFocusState.Binding var focused: String?
    let onOpen: (String) -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let count = NeighborhoodColumns.count(
            width: width, container: container, isAccessibilitySize: dynamicTypeSize.isAccessibilitySize,
            widestWord: NeighborhoodGridWords.widest(badges.map(\.name), at: dynamicTypeSize)
        )
        let column = GridItem(.flexible(), spacing: NeighborhoodColumns.spacing, alignment: .top)
        LazyVGrid(columns: Array(repeating: column, count: count), spacing: 14) {
            ForEach(badges) { badge in
                Button { onOpen(badge.code) } label: { cell(badge) }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(badge.accessibilityLabel)
                    .accessibilityHint(AppCopy.MilestoneMoment.neighborhoodHint.copy.text)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityIdentifier("neighborhoods.badge.\(badge.code)")
                    .accessibilityFocused($focused, equals: badge.code)
                    .id(badge.code)
            }
        }
    }

    private func cell(_ badge: NeighborhoodsContent.Badge) -> some View {
        VStack(spacing: 2) {
            NeighborhoodBadgeView(
                badge: badge, outline: outlines?[badge: badge.code] ?? NeighborhoodBadgeOutline([]), streets: streets,
                side: NeighborhoodBadgeView.gridSide, color: color,
                ground: Color(.secondarySystemGroupedBackground)
            )
            .padding(.bottom, 2)
            Text(badge.name)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 3)
            Text(badge.caption)
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(Color.textMuted)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .top)
        .contentShape(Rectangle())
    }
}

/// The words of the names in a grid.
enum NeighborhoodGridWords {
    /// The widest word of `names` in the cell's type. A name breaks at its
    /// spaces and after a hyphen.
    static func widest(_ names: [String], at size: DynamicTypeSize) -> CGFloat {
        let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(size))
        let base = UIFont.preferredFont(forTextStyle: .caption1, compatibleWith: traits)
        let font = UIFont.systemFont(ofSize: base.pointSize, weight: .semibold)
        let words = Set(names.flatMap { $0.replacing("-", with: "- ").split(separator: " ").map(String.init) })
        return words.map { ($0 as NSString).size(withAttributes: [.font: font]).width.rounded(.up) }.max() ?? 0
    }
}
