import SwiftUI

// What the medal on the map shows and says (#307 spec S2 to S4, design D2, D4,
// DS12), decided without a view.
extension MilestoneMapMedal {
    nonisolated struct Face: Equatable, Sendable {
        /// Front first: one medal, or a fan of two or three. Only the front
        /// one is struck: of the others too little shows to read.
        let medals: [MilestoneMedal]
        let diameter: CGFloat
        /// Turning rays behind the front medal: for all but a small milestone.
        let hasRays: Bool
        let title: String
        /// The title and the count line, which is not on the map.
        let accessibilityLabel: String
        let hint: AppCopy.MilestoneMoment

        static let bigDiameter: CGFloat = 96
        static let smallDiameter: CGFloat = 72
        static let fanCount = 3

        /// `nil` with no snapshot, or one that does not hold everything the
        /// offer names: then nothing is drawn and nothing is marked.
        init?(
            _ offer: MilestoneOffer, in snapshot: MilestoneSnapshot?, catalog: RegionCatalog = .shipped,
            lastActive: Region
        ) {
            guard let earned = snapshot?.earned, !earned.isEmpty,
                  offer.ids.isSubset(of: Set(earned.map(\.id))) else { return nil }
            func medal(_ earned: EarnedMilestone) -> MilestoneMedal {
                .onMap(earned.milestone, in: catalog, lastActive: lastActive)
            }
            var isBig = false
            switch offer.kind {
            case .one(let one, _):
                isBig = one.milestone.size == .big
                medals = [medal(one)]
                hasRays = isBig
            case .several:
                let fan = earned.filter { offer.ids.contains($0.id) }.prefix(Self.fanCount).map(medal)
                medals = fan.prefix(1) + fan.dropFirst().map(\.blank)
                hasRays = true
            case .reveal(let count):
                medals = [.count(count, lastActive: lastActive)]
                    + (snapshot?.revealed ?? []).prefix(Self.fanCount - 1).map { medal($0).blank }
                hasRays = true
            }
            diameter = isBig ? Self.bigDiameter : Self.smallDiameter
            title = offer.title(in: catalog)
            accessibilityLabel = AppCopy.spokenPlaces([title, offer.message].compactMap(\.self).joined(separator: " "))
            hint = switch offer.opens {
            case .screen: .rowHint
            case .milestone: .milestoneHint
            case .list: .listHint
            case .neighborhood: .neighborhoodHint
            case .neighborhoods: .neighborhoodsHint
            }
        }
    }
}
