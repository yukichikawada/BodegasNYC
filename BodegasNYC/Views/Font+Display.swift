import SwiftUI

// `nonisolated`: a pure `Font` value, called from synchronous Swift Testing
// cases, which Xcode 27.2's compiler rejects under default main-actor isolation.
nonisolated extension Font {
    /// DESIGN.md D5 display register: SF Pro heavy, condensed width.
    /// Used on exactly five surfaces in the app: onboarding page titles, the
    /// first-add card title, the bodega name in the detail header, the Streets
    /// Walked intro's headline and the milestone screen's name (#280 PR 3).
    /// Nothing else changes width.
    static func display(_ style: Font.TextStyle) -> Font {
        .system(style, weight: .heavy).width(.condensed)
    }

    /// The same register at a fixed size, for lettering that is part of a
    /// picture and scales with it: the milestone's medal and counter (#280
    /// PR 3). Never for text that has to be read.
    static func displayArt(size: CGFloat, weight: Font.Weight = .heavy) -> Font {
        .system(size: size, weight: weight).width(.condensed)
    }
}
