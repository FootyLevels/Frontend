import SwiftUI

/// "Your ladder": the role's lessons in learning order, from level 1 up. Nothing is locked;
/// a lesson that builds on unfinished ones just says so.
struct LevelPathView: View {
    let model: LessonCatalogModel

    var body: some View {
        let steps = model.path
        if !steps.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                let done = steps.filter { $0.state == .done }.count
                let playable = steps.filter { $0.state != .comingSoon }.count
                LearnSectionHeader(title: "Your ladder", symbol: "stairs", note: playable > 0 ? "\(done) of \(playable) done" : nil)
                    .padding(.horizontal, 16)
                ScrollView(.horizontal) {
                    HStack(alignment: .top, spacing: 0) {
                        ForEach(Array(steps.enumerated()), id: \.element.id) { index, step in
                            PathNode(step: step, number: index + 1, isLast: index == steps.count - 1, model: model)
                        }
                    }
                    // Room for the ring around the next step, which the scroll view would clip.
                    .padding(.horizontal, 20)
                    .padding(.vertical, 6)
                }
                .scrollIndicators(.hidden)
            }
        }
    }
}

private struct PathNode: View {
    let step: LessonCatalogModel.PathStep
    let number: Int
    let isLast: Bool
    let model: LessonCatalogModel
    @ScaledMetric(relativeTo: .footnote) private var scaledWidth: CGFloat = 112
    @ScaledMetric(relativeTo: .footnote) private var scaledDot: CGFloat = 34
    private var width: CGFloat { min(scaledWidth, 220) }
    private var dot: CGFloat { min(scaledDot, 64) }

    var body: some View {
        CatalogLink(item: step.item) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 0) {
                    ZStack {
                        Circle().fill(fill)
                        if step.state == .done {
                            Image(systemName: "checkmark").font(.system(.footnote, weight: .bold))
                        } else {
                            Text("\(number)").font(.system(.footnote, weight: .bold)).monospacedDigit()
                        }
                    }
                    .foregroundStyle(ink)
                    .frame(width: dot, height: dot)
                    .overlay(Circle().strokeBorder(step.state == .next ? SL.tint : .clear, lineWidth: 2).padding(-4))
                    if !isLast {
                        Rectangle().fill(SL.line).frame(height: 2)
                    }
                }
                Text(step.item.title)
                    .font(.system(.footnote, weight: .semibold))
                    .foregroundStyle(SL.ink)
                    .lineLimit(2, reservesSpace: true)
                    .multilineTextAlignment(.leading)
                    .padding(.trailing, 10)
                Text(caption)
                    .font(.system(.caption2))
                    .foregroundStyle(step.state == .next ? SL.tint : SL.muted)
                    .lineLimit(2)
                    .padding(.trailing, 10)
            }
            .frame(width: width, alignment: .leading)
            .contentShape(.rect)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Step \(number), \(step.item.title), \(caption)")
        }
    }

    private var fill: Color {
        switch step.state {
        case .done: return SL.green
        case .next: return SL.lime
        case .upcoming: return SL.iconTile
        case .comingSoon: return SL.card
        }
    }

    private var ink: Color {
        switch step.state {
        case .done: return SL.onGreen
        case .next: return .black
        case .upcoming: return SL.iconTileText
        case .comingSoon: return SL.muted
        }
    }

    private var caption: String {
        let level = step.item.catalog.flatMap { model.taxonomy.level($0.level)?.label } ?? ""
        switch step.state {
        case .done: return "Done"
        case .next: return "Up next · \(level)"
        case .comingSoon: return "Coming soon"
        case .upcoming(let after):
            let names = after.compactMap { model.item($0)?.title }
            return names.isEmpty ? level : "After \(names.joined(separator: ", "))"
        }
    }
}

/// "From one video" and other ordered sets of lessons.
struct CollectionShelf: View {
    let model: LessonCatalogModel

    var body: some View {
        let collections = model.roleCollections
        if !collections.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                LearnSectionHeader(title: "Collections", symbol: "square.stack")
                    .padding(.horizontal, 16)
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: 12) {
                        ForEach(collections) { resolved in
                            NavigationLink {
                                CollectionView(resolved: resolved, taxonomy: model.taxonomy)
                            } label: {
                                CollectionCard(resolved: resolved)
                            }
                            .buttonStyle(.plain)
                            .accessibilityHint("Opens the collection")
                        }
                    }
                    .padding(.horizontal, 16)
                }
                .scrollIndicators(.hidden)
            }
        }
    }
}

private struct CollectionCard: View {
    let resolved: LessonCatalogModel.ResolvedCollection
    @ScaledMetric(relativeTo: .callout) private var scaledWidth: CGFloat = 240
    private var width: CGFloat { min(scaledWidth, 300) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            LessonThumbnail(name: resolved.cover?.thumbnail ?? "", size: nil)
                .frame(width: width, height: width * 0.5)
                .overlay(alignment: .bottomLeading) {
                    Label("\(resolved.items.count) lessons", systemImage: "square.stack")
                        .font(.system(.caption, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .slGlass(radius: 14)
                        .padding(8)
                }
            Text(resolved.collection.title)
                .font(.system(.callout, weight: .semibold))
                .foregroundStyle(SL.ink)
            if let subtitle = resolved.collection.subtitle {
                Text(subtitle)
                    .font(.system(.footnote))
                    .foregroundStyle(SL.muted)
                    .lineLimit(2)
            }
        }
        .frame(width: width, alignment: .leading)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

/// A collection's lessons, in its order.
struct CollectionView: View {
    let resolved: LessonCatalogModel.ResolvedCollection
    let taxonomy: LessonTaxonomy

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let subtitle = resolved.collection.subtitle {
                    Text(subtitle).font(.system(.subheadline)).foregroundStyle(SL.muted)
                }
                VStack(spacing: 0) {
                    ForEach(Array(resolved.items.enumerated()), id: \.element.id) { index, item in
                        if index > 0 { Divider().overlay(SL.line).padding(.leading, 84) }
                        CatalogLink(item: item) {
                            LessonRow(thumbnail: item.thumbnail, title: "\(index + 1). \(item.title)", subtitle: item.subtitle,
                                      level: item.catalog.map { ($0.level, taxonomy) })
                        }
                    }
                }
                .background(SL.card, in: RoundedRectangle(cornerRadius: 22))
            }
            .padding(16)
        }
        .background(SL.page)
        .navigationTitle(resolved.collection.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// In a lesson: the lessons for the other side of the duel, e.g. how defenders stop this move.
struct MatchupCard: View {
    let lessonId: String
    @Environment(LessonCatalogModel.self) private var catalog: LessonCatalogModel?

    var body: some View {
        if let catalog, let item = catalog.item(lessonId), let role = item.catalog?.role {
            let counters = catalog.counters(of: item)
            if !counters.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    SheetSectionLabel(text: heading(for: role, counters: counters, taxonomy: catalog.taxonomy))
                    ForEach(counters) { counter in
                        CatalogLink(item: counter) {
                            HStack(spacing: 12) {
                                Image(systemName: catalog.taxonomy.role(counter.catalog?.role ?? "")?.symbol ?? "figure.soccer")
                                    .font(.system(.callout, weight: .semibold))
                                    .foregroundStyle(SL.iconTileText)
                                    .scaledFrame(width: 40, relativeTo: .callout)
                                    .background(SL.iconTile, in: RoundedRectangle(cornerRadius: 12))
                                    .accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(counter.title)
                                        .font(.system(.callout, weight: .semibold))
                                        .foregroundStyle(SL.ink)
                                    Text(counter.subtitle)
                                        .font(.system(.footnote))
                                        .foregroundStyle(SL.muted)
                                        .lineLimit(2)
                                }
                                Spacer(minLength: 0)
                                if counter.isComingSoon {
                                    ComingSoonTag()
                                } else {
                                    Image(systemName: "chevron.right")
                                        .font(.system(.footnote, weight: .semibold))
                                        .foregroundStyle(SL.muted)
                                        .accessibilityHidden(true)
                                }
                            }
                            .padding(12)
                            .background(SL.raised, in: RoundedRectangle(cornerRadius: 16))
                            .overlay(RoundedRectangle(cornerRadius: 16).stroke(SL.cardBorder))
                            .contentShape(.rect)
                            .accessibilityElement(children: .combine)
                        }
                    }
                    Text("Practise it with a partner: one of you plays each side.")
                        .font(.system(.footnote))
                        .foregroundStyle(SL.muted)
                }
                .padding(.top, 18)
            }
        }
    }

    private func heading(for role: String, counters: [CatalogItem], taxonomy: LessonTaxonomy) -> String {
        let other = counters.first?.catalog?.role ?? ""
        let them = taxonomy.role(other)?.label ?? "The other side"
        switch other {
        case "defend": return "Matchup · how defenders stop this"
        case "attack": return role == "keep" ? "Matchup · what strikers try" : "Matchup · what attackers try"
        case "keep": return "Matchup · how keepers answer"
        default: return "Matchup · \(them)"
        }
    }
}
