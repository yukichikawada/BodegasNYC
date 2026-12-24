import SwiftUI

/// The medal's name on the cards' material, ending in a small chevron, the
/// sign that it opens (D1).
struct MilestoneMapLabel: View {
    let title: String
    let form: MilestoneMapMedalLayout.Label
    let isContrastIncreased: Bool

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Text("\(title)\u{00A0}\(chevron)")
            .font(font)
            .foregroundStyle(.primary)
            .multilineTextAlignment(.leading)
            .lineLimit(form.lineLimit)
            // Less than the full size only where the height runs out:
            // landscape at the largest sizes.
            .minimumScaleFactor(0.5)
            .padding(form.insets)
            .background {
                // A capsule on one line; its corners stay clear of more.
                shape.fill(.regularMaterial).shadow(color: .black.opacity(0.3), radius: 2, y: 1)
            }
            .overlay {
                if isContrastIncreased { shape.strokeBorder(Color(.separator), lineWidth: 1) }
            }
    }

    private var font: Font {
        form.fontScale < 1 ? Font(Self.font(at: dynamicTypeSize, scale: form.fontScale)) : .subheadline.bold()
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 20) }

    private var chevron: Text {
        Text(Image(systemName: "chevron.forward")).font(.caption.bold()).foregroundStyle(.secondary)
    }

    static func font(at size: DynamicTypeSize, scale: CGFloat = 1) -> UIFont {
        let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(size))
        let base = UIFont.preferredFont(forTextStyle: .subheadline, compatibleWith: traits)
        return .systemFont(ofSize: base.pointSize * scale, weight: .bold)
    }

    /// The last word keeps the chevron beside it.
    static func widestWord(of title: String, at size: DynamicTypeSize) -> CGFloat {
        let font = font(at: size)
        let words = title.split(separator: " ")
        let widths = words.enumerated().map { index, word in
            (String(word) as NSString).size(withAttributes: [.font: font]).width
                + (index == words.count - 1 ? font.pointSize : 0)
        }
        return (widths.max() ?? 0).rounded(.up)
    }
}
