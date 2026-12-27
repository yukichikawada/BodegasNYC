import UIKit

/// How a medal's lines of small capitals are set, in parts of its diameter
/// (`MilestoneMedalView`).
nonisolated enum MilestoneMedalWords {
    static let fontSize: CGFloat = 0.07
    static let tracking: CGFloat = 0.007
    static let topWidth: CGFloat = 0.62
    static let bottomWidth: CGFloat = 0.6
    /// Two, or three when a bracket has one of its own.
    static func topLines(of text: String) -> Int { text.contains("\n") ? 3 : 2 }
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
        let widest = capitals.replacingOccurrences(of: "-", with: "- ").split { $0 == " " || $0 == "\n" }
            .map { (String($0) as NSString).size(withAttributes: attributes).width }.max() ?? 0
        let height = (capitals as NSString).boundingRect(
            with: CGSize(width: width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: attributes, context: nil
        ).height
        return widest <= width && height <= font.lineHeight * (CGFloat(topLines(of: text)) + 0.5)
    }
}

nonisolated extension MilestoneMedal {
    /// `top` where there is one line for it.
    var topOnOneLine: String { top.replacingOccurrences(of: "\n", with: " ") }

    /// A neighborhood's name as a medal's top line takes it (#297 DS13): the
    /// whole of it while it fits at the medal's least size; else one of its
    /// places (`place(of:among:)`), its bracket on a line of its own if they
    /// do not fit together; else that cut short, but never in its bracket,
    /// which is what tells two parts of one neighborhood apart.
    static func topLine(
        _ name: String, among names: @autoclosure () -> [String] = [],
        fits: (String) -> Bool = MilestoneMedalWords.fitsTop
    ) -> String {
        // A line never starts with a dot: it stays with the place before it.
        let whole = name.replacingOccurrences(of: AppCopy.walksSeparator, with: "\u{00A0}\u{00B7} ")
        if fits(whole) { return whole }
        let place = place(of: name, among: names())
        if fits(place) { return place }
        var (short, bracket) = (place, "")
        if place.hasSuffix(")"), let start = place.range(of: " (", options: .backwards) {
            short = String(place[..<start.lowerBound])
            bracket = "\n(" + place[start.upperBound...]
        }
        while !fits(short + bracket), short.count > 2 {
            let cut = short.dropLast(short.hasSuffix("\u{2026}") ? 2 : 1)
            short = cut.trimmingCharacters(in: .whitespaces) + "\u{2026}"
        }
        return short + bracket
    }

    /// The place that stands for `name`: its first. A bracket belongs to the
    /// place before it and moves to no other, so where only a later place has
    /// one, that place stands in if another of `names` has the first too.
    private static func place(of name: String, among names: [String]) -> String {
        let places = name.components(separatedBy: AppCopy.walksSeparator)
        let first = places[0]
        guard !first.hasSuffix(")"), let bracketed = places.first(where: { $0.hasSuffix(")") }) else { return first }
        let others = names.filter { $0 != name }.flatMap { $0.components(separatedBy: AppCopy.walksSeparator) }
        return others.contains { $0 == first || $0.hasPrefix(first + " (") } ? bracketed : first
    }
}
