import SwiftUI

/// "Play as": the segmented Attack · Defend · Keep switch that scopes everything below it.
struct RolePicker: View {
    let model: LessonCatalogModel
    let onChange: (String) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Play as")
                .font(.system(.footnote, weight: .semibold))
                .foregroundStyle(SL.muted)
            Picker("Play as", selection: Binding(get: { model.role }, set: { role in
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) { model.select(role: role) }
                onChange(role)
            })) {
                ForEach(model.taxonomy.roles) { role in
                    Label(role.label, systemImage: role.symbol).tag(role.id)
                }
            }
            .pickerStyle(.segmented)
            if let role = model.currentRole {
                Text(role.blurb)
                    .font(.system(.footnote))
                    .foregroundStyle(SL.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// A heading for a Learn section, with an optional trailing note.
struct LearnSectionHeader: View {
    let title: String
    var symbol: String? = nil
    var note: String? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if let symbol {
                Image(systemName: symbol)
                    .font(.system(.callout, weight: .semibold))
                    .foregroundStyle(SL.tint)
                    .accessibilityHidden(true)
            }
            Text(title)
                .font(.system(.title3, weight: .semibold))
                .foregroundStyle(SL.ink)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            if let note {
                Text(note)
                    .font(.system(.footnote))
                    .foregroundStyle(SL.muted)
            }
        }
    }
}

/// One game moment's lessons in a horizontal row, or a "coming soon" card when it has none.
struct MomentShelf: View {
    let shelf: LessonCatalogModel.Shelf
    let taxonomy: LessonTaxonomy

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            LearnSectionHeader(title: shelf.moment.label, symbol: shelf.moment.symbol,
                               note: shelf.items.isEmpty ? nil : "\(shelf.items.count)")
                .padding(.horizontal, 16)
            if shelf.items.isEmpty {
                EmptyShelfCard(text: shelf.moment.blurb)
                    .padding(.horizontal, 16)
            } else {
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: 12) {
                        ForEach(shelf.items) { item in
                            LessonCard(item: item, taxonomy: taxonomy)
                        }
                    }
                    .scrollTargetLayout()
                    .padding(.horizontal, 16)
                }
                .scrollIndicators(.hidden)
                .scrollTargetBehavior(.viewAligned)
            }
        }
    }
}

/// A shelf with no lessons yet: what it will teach, marked coming soon.
struct EmptyShelfCard: View {
    let text: String
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 10))
        layout {
            ComingSoonTag()
            Text(text)
                .font(.system(.footnote))
                .foregroundStyle(SL.muted)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 18)
                .strokeBorder(SL.cardBorder, style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
        }
        .accessibilityElement(children: .combine)
    }
}

/// Shown above the shelves when the selected role has no lessons to open yet.
struct EmptyRoleBanner: View {
    let role: LessonTaxonomy.Role
    var readyRoles: [LessonTaxonomy.Role] = []

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: role.symbol)
                .font(.system(.title3, weight: .semibold))
                .foregroundStyle(SL.iconTileText)
                .scaledFrame(width: 44, relativeTo: .title3)
                .background(SL.iconTile, in: RoundedRectangle(cornerRadius: 14))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text("Lessons for \(role.label) are on the way")
                    .font(.system(.callout, weight: .semibold))
                    .foregroundStyle(SL.ink)
                Text(detailCopy)
                    .font(.system(.footnote))
                    .foregroundStyle(SL.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(SL.card, in: RoundedRectangle(cornerRadius: 22))
        .accessibilityElement(children: .combine)
    }

    private var detailCopy: String {
        switch readyRoles.count {
        case 0:
            return "Here's what this role will cover as new lessons arrive."
        case 1:
            return "Here's what this role will cover. \(readyRoles[0].label) has lessons ready to play now."
        default:
            let names = ListFormatter.localizedString(byJoining: readyRoles.map(\.label))
            return "Here's what this role will cover. \(names) have lessons ready to play now."
        }
    }
}

/// Condenses empty "coming soon" shelves into one compact bottom teaser instead of
/// breaking up populated lesson shelves.
struct UpcomingMomentsTeaser: View {
    let role: LessonTaxonomy.Role?
    let moments: [LessonTaxonomy.Moment]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                ComingSoonTag()
                Text(heading)
                    .font(.system(.footnote, weight: .semibold))
                    .foregroundStyle(SL.ink)
            }
            FlowRow(spacing: 8) {
                ForEach(moments) { moment in
                    Label(moment.label, systemImage: moment.symbol)
                        .font(.system(.caption, weight: .medium))
                        .foregroundStyle(SL.muted)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(SL.card, in: Capsule())
                        .overlay(Capsule().strokeBorder(SL.cardBorder))
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 20)
                .strokeBorder(SL.cardBorder, style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
        }
    }

    private var heading: String {
        if let role {
            return "More \(role.label.lowercased()) moments"
        }
        return "More game moments"
    }
}

/// Every lesson that opens, in every role, as a list with a sort menu.
struct AllLessonsSection: View {
    let model: LessonCatalogModel

    var body: some View {
        let lessons = model.allLessons
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                LearnSectionHeader(title: "All lessons", note: "\(lessons.count) · offline")
                Menu {
                    Picker("Sort", selection: Binding(get: { model.sort }, set: { model.sort = $0 })) {
                        ForEach(LessonCatalogModel.Sort.allCases) { Text($0.label).tag($0) }
                    }
                } label: {
                    Label("Sort: \(model.sort.label)", systemImage: "arrow.up.arrow.down")
                        .font(.system(.footnote, weight: .semibold))
                        .foregroundStyle(SL.link)
                        .minimumTapArea()
                }
            }
            VStack(spacing: 0) {
                ForEach(Array(lessons.enumerated()), id: \.element.id) { index, item in
                    if index > 0 { Divider().overlay(SL.line).padding(.leading, 84) }
                    CatalogLink(item: item) {
                        LessonRow(thumbnail: item.thumbnail, title: item.title, subtitle: item.subtitle,
                                  isStartingLesson: item.source == .overFake,
                                  level: item.catalog.map { ($0.level, model.taxonomy) })
                    }
                }
            }
            .background(SL.card, in: RoundedRectangle(cornerRadius: 22))
        }
    }
}
