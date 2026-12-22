import SwiftUI
import UIKit

/// The text size and trailing inset of a form's compact date buttons at the
/// accessibility sizes (#292).
///
/// UIKit's date button is as wide as its date is written ("Jul 1, 2026" is
/// 270 pt at the largest size, "May 26, 2026" 341), takes that width whatever
/// it is offered, and neither wraps nor truncates. So the size is chosen for
/// the widest date of the reader's locale, never for the date on show: it
/// stays put while dates change, every row gets the same one, and the picker
/// stays one view (a swapped picker closes its open calendar).
struct DateButtonFit: Equatable {
    var size: DynamicTypeSize
    /// From the button to the row's trailing edge: the row's own 16 pt, or
    /// less when those few points keep a larger size.
    var trailingInset: CGFloat

    static let rowInset: CGFloat = 16
    /// Tried in order at each size (DESIGN.md's md, sm and xs steps).
    static let trailingInsets: [CGFloat] = [rowInset, 8, 4]

    /// The largest size, up to the reader's own, whose widest button fits a
    /// row `rowWidth` wide; smaller trailing insets before smaller text.
    static func fitting(
        rowWidth: CGFloat,
        upTo size: DynamicTypeSize,
        widest: (DynamicTypeSize) -> CGFloat
    ) -> DateButtonFit {
        guard size.isAccessibilitySize, rowWidth > 0 else {
            return DateButtonFit(size: size, trailingInset: rowInset)
        }
        for candidate in DynamicTypeSize.allCases.reversed() where candidate <= size && candidate >= .large {
            let room = rowWidth - rowInset - widest(candidate)
            if let inset = trailingInsets.first(where: { $0 <= room }) {
                return DateButtonFit(size: candidate, trailingInset: inset)
            }
        }
        return DateButtonFit(size: .large, trailingInset: trailingInsets[trailingInsets.count - 1])
    }
}

/// How wide UIKit's compact date button gets for the widest date of a locale,
/// read off a real `UIDatePicker` so no format is assumed. Measured once per
/// locale, calendar, years and Bold Text, then per text size.
@MainActor
enum DateButtonWidths {
    struct Context: Hashable {
        let locale: Locale
        let calendar: Calendar
        /// The years the picker offers.
        let years: ClosedRange<Int>
        /// UIKit applies Bold Text by itself; here so a change measures again.
        let isBold: Bool
    }

    private struct Measured {
        let widestDates: [Date]
        var widths: [DynamicTypeSize: CGFloat] = [:]
    }

    private static var cache: [Context: Measured] = [:]

    static func widest(at size: DynamicTypeSize, in context: Context) -> CGFloat {
        if let known = cache[context]?.widths[size] { return known }
        var measured = cache[context] ?? Measured(widestDates: widestDates(in: context))
        let ruler = Ruler(size: size, context: context)
        let width = measured.widestDates.map(ruler.width).max() ?? 0
        measured.widths[size] = width
        cache[context] = measured
        return width
    }

    /// The five widest dates: every day of the two widest months, in the
    /// widest year. Five, since two dates a hair apart can swap order between
    /// text sizes.
    private static func widestDates(in context: Context) -> [Date] {
        let ruler = Ruler(size: .accessibility5, context: context)
        func date(_ year: Int, _ month: Int, _ day: Int) -> Date? {
            context.calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))
        }
        func widestFirst<T>(_ values: some Sequence<T>, _ date: (T) -> Date?) -> [T] {
            values.compactMap { value in date(value).map { (value, ruler.width($0)) } }
                .sorted { $0.1 > $1.1 }
                .map(\.0)
        }
        let year = widestFirst(context.years) { date($0, 1, 20) }.first ?? context.years.upperBound
        let months = widestFirst(1 ... 12) { date(year, $0, 20) }.prefix(2)
        let days = months.flatMap { month in
            let first = date(year, month, 1)
            let count = first.flatMap { context.calendar.range(of: .day, in: .month, for: $0)?.count } ?? 28
            return (1 ... count).compactMap { date(year, month, $0) }
        }
        return Array(widestFirst(days) { $0 }.prefix(5))
    }

    /// A date button in a window that is never shown: outside a window a
    /// picker keeps the width of its first date.
    private struct Ruler {
        private let window = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }.first
            .map { UIWindow(windowScene: $0) }
        private let picker = UIDatePicker()

        init(size: DynamicTypeSize, context: Context) {
            picker.preferredDatePickerStyle = .compact
            picker.datePickerMode = .date
            picker.locale = context.locale
            picker.calendar = context.calendar
            picker.timeZone = context.calendar.timeZone
            picker.traitOverrides.preferredContentSizeCategory = UIContentSizeCategory(size)
            window?.addSubview(picker)
        }

        func width(_ date: Date) -> CGFloat {
            picker.date = date
            picker.setNeedsLayout()
            picker.layoutIfNeeded()
            return picker.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize).width
        }
    }
}
