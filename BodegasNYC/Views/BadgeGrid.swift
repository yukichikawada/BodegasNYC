import SwiftUI
import UIKit

/// A group of badges on the grouped ground (#297 DS3, #323 DS13): a 12pt
/// panel, 16pt inside.
struct BadgePanel: ViewModifier {
    /// Inside a panel, and around the panels.
    static let margin: CGFloat = 16
    /// Between panels.
    static let spacing: CGFloat = 24

    static var ground: Color { Color(.secondarySystemGroupedBackground) }

    func body(content: Content) -> some View {
        content
            .padding(Self.margin)
            .background { RoundedRectangle(cornerRadius: 12).fill(Self.ground) }
    }
}

/// Badges in the columns of `NeighborhoodColumns`, in a `BadgePanel` of a
/// screen `container` wide. Lazy, so only those on screen are drawn (#297 eng
/// E6). A cell is scrolled to by its item's id.
struct BadgeGrid<Item: Identifiable, Cell: View>: View {
    let items: [Item]
    let names: [String]
    let container: CGFloat
    @ViewBuilder let cell: (Item) -> Cell
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let count = NeighborhoodColumns.count(
            width: container - BadgePanel.margin * 4, container: container,
            isAccessibilitySize: dynamicTypeSize.isAccessibilitySize,
            widestWord: NeighborhoodGridWords.widest(names, at: dynamicTypeSize)
        )
        let column = GridItem(.flexible(), spacing: NeighborhoodColumns.spacing, alignment: .top)
        LazyVGrid(columns: Array(repeating: column, count: count), spacing: 14) {
            ForEach(items) { cell($0).id($0.id) }
        }
    }
}

/// A badge over its name and one line of data.
struct BadgeCell<Badge: View>: View {
    let name: String
    let caption: String
    @ViewBuilder let badge: Badge
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(spacing: 2) {
            badge.padding(.bottom, 2)
            Text(name)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 3)
            Text(caption)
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
