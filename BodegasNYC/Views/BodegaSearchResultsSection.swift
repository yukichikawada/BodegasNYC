import SwiftUI

/// The Filters sheet's Results section (#213 design review, "States of the
/// Results section"), one state at a time:
///
/// - loading: one spinner row (the sheet holds the section back for 0.5 s);
/// - rows: `BodegaRow`s with distance, nearest first with a fix and newest
///   first without, each one VoiceOver element with the hint "Shows it on
///   the map.";
/// - search-only miss: `noSearchMatchesTitle(query)` / "Try the cross
///   street.";
/// - miss with Must Have on: "Nothing with all of that." and Clear Filters,
///   which drops the switches and keeps the text (design DD6);
/// - fetch failed: "Couldn't reach the map." in `.primary` and a `.bordered`
///   Retry; the text and switches are kept.
struct BodegaSearchResultsSection: View {
    let results: BodegaSearchViewModel.Results
    let userFix: UserFix?
    let reservesDistanceSlot: Bool
    let onRetry: () -> Void
    let onClearAmenities: () -> Void
    let onChoose: (Bodega) -> Void

    var body: some View {
        Section {
            switch results {
            case .hidden:
                EmptyView()
            case .loading:
                ProgressView()
                    .frame(maxWidth: .infinity)
            case .rows(let bodegas):
                ForEach(bodegas) { bodega in
                    row(bodega)
                }
            case .searchMiss(let query):
                message(
                    title: AppCopy.noSearchMatchesTitle(query).text,
                    body: AppCopy.emptyNoSearchMatchesBody.copy.text
                )
            case .filterMiss:
                VStack(alignment: .leading, spacing: 12) {
                    message(title: AppCopy.emptyNoFilterMatchesTitle.copy.text, body: nil)
                    Button(AppCopy.clearFiltersAction.copy.text, action: onClearAmenities)
                        .buttonStyle(.bordered)
                }
            case .failed:
                VStack(alignment: .leading, spacing: 12) {
                    message(title: AppCopy.emptyLoadFailedTitle.copy.text, body: nil)
                    Button(AppCopy.retryAction.copy.text, action: onRetry)
                        .buttonStyle(.bordered)
                }
            }
        } header: {
            Text(AppCopy.searchResultsLabel.copy.text)
        }
    }

    private func row(_ bodega: Bodega) -> some View {
        Button {
            onChoose(bodega)
        } label: {
            BodegaRow(
                bodega: bodega,
                distance: bodega.coordinate.blockDistance(from: userFix),
                reservesDistanceSlot: reservesDistanceSlot
            )
            .frame(maxWidth: .infinity, alignment: .leading)
            // On the label, so the space between the name and the distance
            // takes the tap too: a plain button hits only what its label draws.
            .contentShape(Rectangle())
        }
        // Names are never tinted (the duplicate sheet's match row, #20 DS1).
        .buttonStyle(.plain)
        .accessibilityHint(AppCopy.searchResultHint.copy.text)
        .accessibilityIdentifier(BodegaFilterSheet.resultRowID)
    }

    /// A state's title in `.primary` over its body in `textMuted` (the
    /// sheet is an opaque surface, #95 D6).
    private func message(title: String, body: String?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .foregroundStyle(.primary)
            if let body {
                Text(body)
                    .font(.subheadline)
                    .foregroundStyle(Color.textMuted)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }
}
