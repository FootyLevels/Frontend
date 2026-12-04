import SwiftUI
import UIKit

/// The screen a Learn card opens. Coming-soon stubs open nothing.
struct CatalogDestination: View {
    let item: CatalogItem
    var startStage: LessonStage = .watch

    var body: some View {
        switch item.source {
        case .bundled(let entry): PackageLessonView(entry: entry, startStage: startStage)
        case .overFake: PackageLessonView.overFake(startStage: startStage)
        case .comingSoon: EmptyView()
        }
    }
}

/// A card that opens its lesson, or a plain card for a stub.
struct CatalogLink<Label: View>: View {
    let item: CatalogItem
    @ViewBuilder let label: () -> Label

    var body: some View {
        if item.isComingSoon {
            label()
                .accessibilityHint("Coming soon")
        } else {
            NavigationLink { CatalogDestination(item: item) } label: { label() }
                .buttonStyle(.plain)
                .accessibilityHint("Opens the lesson")
        }
    }
}

/// Filled dots for a lesson's level, with the level's name for VoiceOver.
struct LevelBadge: View {
    let level: Int
    let taxonomy: LessonTaxonomy
    var onImage = false

    var body: some View {
        let count = max(taxonomy.levels.count, level)
        HStack(spacing: 3) {
            ForEach(1...count, id: \.self) { dot in
                Circle()
                    .fill(dot <= level ? (onImage ? SL.lime : SL.tint) : (onImage ? Color.white.opacity(0.35) : SL.line))
                    .frame(width: 6, height: 6)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Level \(level), \(taxonomy.level(level)?.label ?? "")")
    }
}

struct ComingSoonTag: View {
    var body: some View {
        Text("Coming soon")
            .font(.system(.caption2, weight: .semibold))
            .foregroundStyle(SL.iconTileText)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(SL.iconTile, in: Capsule())
    }
}

/// A shelf card: thumbnail, title, level, setup and time.
struct LessonCard: View {
    let item: CatalogItem
    let taxonomy: LessonTaxonomy
    @ScaledMetric(relativeTo: .callout) private var scaledWidth: CGFloat = 168
    @Environment(\.dynamicTypeSize) private var typeSize

    /// Grows with the text size, but never past most of a phone's width.
    private var width: CGFloat { min(scaledWidth, 300) }

    var body: some View {
        CatalogLink(item: item) {
            VStack(alignment: .leading, spacing: 6) {
                LessonThumbnail(name: item.thumbnail, size: nil)
                    .frame(width: width, height: width * 0.62)
                    .overlay(alignment: .topLeading) {
                        if item.isComingSoon { ComingSoonTag().padding(8) }
                    }
                Text(item.title)
                    .font(.system(.callout, weight: .semibold))
                    .foregroundStyle(SL.ink)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                if let catalog = item.catalog {
                    // Side by side normally; stacked at accessibility text sizes so nothing clips.
                    let layout = typeSize.isAccessibilitySize
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                        : AnyLayout(HStackLayout(spacing: 8))
                    layout {
                        LevelBadge(level: catalog.level, taxonomy: taxonomy)
                        if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                        HStack(spacing: 8) {
                            ForEach(catalog.setup.prefix(2), id: \.self) { id in
                                if let setup = taxonomy.setup(id) {
                                    Image(systemName: setup.symbol)
                                        .accessibilityLabel(setup.label)
                                }
                            }
                            if let minutes = catalog.minutes {
                                Text("\(minutes) min").monospacedDigit()
                            }
                        }
                    }
                    .font(.system(.caption))
                    .foregroundStyle(SL.muted)
                }
            }
            .frame(width: width, alignment: .leading)
            .opacity(item.isComingSoon ? 0.7 : 1)
            .contentShape(.rect)
            .accessibilityElement(children: .combine)
        }
    }
}

/// A list row: thumbnail, title and subtitle.
struct LessonRow: View {
    let thumbnail: String
    let title: String
    let subtitle: String
    var isStartingLesson = false
    /// Shown under the subtitle when the lesson has a catalog block.
    var level: (Int, LessonTaxonomy)? = nil

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            LessonThumbnail(name: thumbnail)
            VStack(alignment: .leading, spacing: 3) {
                FlowRow(spacing: 8) {
                    Text(title)
                        .font(.system(.callout, weight: .semibold))
                        .foregroundStyle(SL.ink)
                    if isStartingLesson {
                        Text("Start here")
                            .font(.system(.caption2, weight: .semibold))
                            .foregroundStyle(SL.onGreen)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(SL.green, in: Capsule())
                    }
                }
                Text(subtitle)
                    .font(.system(.footnote))
                    .foregroundStyle(SL.muted)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                if let (value, taxonomy) = level {
                    LevelBadge(level: value, taxonomy: taxonomy).padding(.top, 2)
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.system(.footnote, weight: .semibold))
                .foregroundStyle(SL.muted)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

/// A lesson's colour-graded still, or a plain tile when the lesson has none yet.
/// `size` nil fills the frame its parent gives it.
struct LessonThumbnail: View {
    let name: String
    var size: CGFloat? = 58

    var body: some View {
        let image = Group {
            if UIImage(named: name) != nil {
                Image(name)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: "figure.soccer")
                    .font(.system(.title3))
                    .foregroundStyle(SL.iconTileText)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(SL.iconTile)
            }
        }
        Group {
            if let size {
                image.scaledFrame(width: size, relativeTo: .callout)
            } else {
                // A filled image is larger than its frame; the clear box keeps the parent's size.
                Color.clear.overlay { image }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .accessibilityHidden(true)
    }
}
