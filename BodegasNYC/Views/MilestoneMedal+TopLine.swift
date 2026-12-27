import UIKit

/// How a medal's lines of small capitals are set, in parts of its diameter
/// (`MilestoneMedalView`).
nonisolated enum MilestoneMedalWords {
    static let fontSize: CGFloat = 0.07
    static let tracking: CGFloat = 0.007
    static let topWidth: CGFloat = 0.62
    static let bottomWidth: CGFloat = 0.6
    static let topLines = 2
    /// The least they shrink to.
    static let minimumScale: CGFloat = 0.6

    /// Whether `text` fits the top at the least size. Measured on the smallest
    /// medal of the screen, a little inside the width; SwiftUI shrinks the
    /// letters and not the space between them.
    static func fitsTop(_ text: String) -> Bool {
        let diameter: CGFloat = 128
        let font = UIFont.systemFont(ofSize: diameter * fontSize * minimumScale, weight: .heavy)
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .kern: diameter * tracking]
        let width = diameter * topWidth * 0.97
        let capitals = text.uppercased()
        // A line breaks at a space or after a hyphen.
        let widest = capitals.replacingOccurrences(of: "-", with: "- ").split(separator: " ")
            .map { (String($0) as NSString).size(withAttributes: attributes).width }.max() ?? 0
        let height = (capitals as NSString).boundingRect(
            with: CGSize(width: width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: attributes, context: nil
        ).height
        return widest <= width && height <= font.lineHeight * (CGFloat(topLines) + 0.5)
    }
}

nonisolated extension MilestoneMedal {
    /// A neighborhood's name as a medal's top line takes it (#297 DS13): the
    /// whole of it while it fits at the medal's least size; else its first
    /// place, with the name's bracketed part if the place has none of its own
    /// ("A · B (East)" is "A (East)"); else that cut short.
    static func topLine(
        _ name: String, fits: (String) -> Bool = MilestoneMedalWords.fitsTop
    ) -> String {
        // A line never starts with a dot: it stays with the place before it.
        let whole = name.replacingOccurrences(of: AppCopy.walksSeparator, with: "\u{00A0}\u{00B7} ")
        if fits(whole) { return whole }
        var short = name.components(separatedBy: AppCopy.walksSeparator)[0]
        if !short.hasSuffix(")"), name.hasSuffix(")"), let bracket = name.lastIndex(of: "(") {
            short += " " + name[bracket...]
        }
        while !fits(short), short.count > 2 {
            let cut = short.dropLast(short.hasSuffix("\u{2026}") ? 2 : 1)
            short = cut.trimmingCharacters(in: .whitespaces) + "\u{2026}"
        }
        return short
    }
}
