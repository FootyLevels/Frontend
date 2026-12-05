import SwiftUI

/// FootyLevels type: Geist for text, Geist Mono for labels, times and counts.
/// Every face is tied to a Dynamic Type style, so it follows the person's text size.
/// Fonts ship in `Fonts/` (SIL Open Font License, see `Geist-OFL.txt`).
extension Font {
    /// Geist at the size of `style`.
    static func geist(_ style: TextStyle, weight: Weight? = nil) -> Font {
        .custom(GeistFace.name(for: weight ?? style.defaultWeight), size: style.pointSize, relativeTo: style)
    }

    /// Geist at a fixed size, for drawn marks such as the logo that must not scale with text.
    static func geist(size: CGFloat, weight: Weight = .regular) -> Font {
        .custom(GeistFace.name(for: weight), fixedSize: size)
    }

    /// Geist Mono at the size of `style`: eyebrows, durations, counts and codes.
    static func geistMono(_ style: TextStyle, weight: Weight = .medium) -> Font {
        .custom(weight == .regular || weight == .light ? "GeistMono-Regular" : "GeistMono-Medium",
                size: style.pointSize, relativeTo: style)
    }
}

private enum GeistFace {
    static func name(for weight: Font.Weight) -> String {
        switch weight {
        case .bold, .heavy, .black: "Geist-Bold"
        case .semibold: "Geist-SemiBold"
        case .medium: "Geist-Medium"
        default: "Geist-Regular"
        }
    }
}

extension Font.TextStyle {
    /// The default (Large) size of each style, matching San Francisco's.
    var pointSize: CGFloat {
        switch self {
        case .largeTitle: 34
        case .title: 28
        case .title2: 22
        case .title3: 20
        case .headline: 17
        case .body: 17
        case .callout: 16
        case .subheadline: 15
        case .footnote: 13
        case .caption: 12
        case .caption2: 11
        @unknown default: 17
        }
    }

    /// Headlines are semibold, as in the system face; everything else is regular.
    var defaultWeight: Font.Weight { self == .headline ? .semibold : .regular }
}
