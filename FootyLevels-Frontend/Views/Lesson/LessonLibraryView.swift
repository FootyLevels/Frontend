import SwiftUI
import UIKit

/// The "Learn" tab. With the lesson catalog (`LessonCatalog.bundle`): a "Play as" switch, then
/// the role's lessons on one shelf per game moment, then every lesson. Without it, a plain list.
/// Every lesson plays from the app bundle, so Learn works offline and without an account.
struct LessonLibraryView: View {
    /// Nil for the Debug local-sample entry, which has no account to show.
    var appState: AppStateViewModel? = nil
    @AppStorage("learn.role") private var savedRole = "attack"
    @State private var catalog: LessonCatalogModel?
    @State private var lessons = LessonLibrary.lessons()
    /// True once the hero has scrolled away, so the status bar gets a backdrop.
    @State private var scrolledPastHero = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        NavigationStack {
            GeometryReader { proxy in
                let statusBar = proxy.safeAreaInsets.top
                // The scroll view runs under the status bar so the hero image reaches
                // the top edge; the hero pads its own content below the status bar.
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        LearnHero(featured: featuredItem, emptyRole: emptyRole, appState: appState, topInset: statusBar)
                        if let catalog {
                            catalogSections(catalog)
                        } else {
                            if appState?.isLoggedIn == .loggedIn {
                                UserLessonsSection().padding(.horizontal, 16)
                            }
                            lessonList.padding(.horizontal, 16)
                        }
                    }
                    .padding(.bottom, 96)
                }
                .onScrollGeometryChange(for: Bool.self) { geometry in
                    geometry.contentOffset.y > 240
                } action: { _, scrolled in
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { scrolledPastHero = scrolled }
                }
                .ignoresSafeArea(edges: .top)
                .overlay(alignment: .top) {
                    // Keeps list text from sitting under the clock once the hero is gone.
                    Rectangle()
                        .fill(.bar)
                        .frame(height: statusBar)
                        .ignoresSafeArea(edges: .top)
                        .opacity(scrolledPastHero ? 1 : 0)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .background(SL.page)
            .toolbar(.hidden, for: .navigationBar)
        }
        // Lessons opened from here read it for their Matchup card.
        .environment(catalog)
        .tint(SL.tint)
        .task {
            if catalog == nil { catalog = LessonCatalogModel.shipped(role: savedRole) }
            refreshProgress()
        }
        .onAppear(perform: refreshProgress)
    }

    /// Finished lessons move the ladder on; drills are finished inside a lesson, so this runs
    /// whenever Learn comes back into view.
    private func refreshProgress() {
        catalog?.completed = ProfileStats.completedLessons()
    }

    /// The hero lesson: the next uncompleted step on the role's ladder, else The over fake.
    private var featuredItem: CatalogItem? {
        if let catalog { return catalog.nextLesson }
        return CatalogItem.overFake
    }

    /// The selected role when it has nothing to open yet.
    private var emptyRole: LessonTaxonomy.Role? {
        guard let catalog, catalog.playable.isEmpty else { return nil }
        return catalog.currentRole
    }

    @ViewBuilder
    private func catalogSections(_ catalog: LessonCatalogModel) -> some View {
        RolePicker(model: catalog) { savedRole = $0 }
            .padding(.horizontal, 16)
        LessonFilterBar(model: catalog)
            .padding(.horizontal, 16)
        if catalog.isFiltering {
            LessonResultsGrid(model: catalog)
                .padding(.horizontal, 16)
        } else {
            if let role = emptyRole {
                EmptyRoleBanner(role: role, readyRoles: catalog.readyRoles).padding(.horizontal, 16)
            }
            LevelPathView(model: catalog)
            let populated = catalog.shelves.filter { !$0.items.isEmpty }
            let upcoming = catalog.shelves.filter { $0.items.isEmpty }.map(\.moment)
            ForEach(populated) { shelf in
                MomentShelf(shelf: shelf, taxonomy: catalog.taxonomy)
            }
            CollectionShelf(model: catalog)
            if !upcoming.isEmpty {
                UpcomingMomentsTeaser(role: catalog.currentRole, moments: upcoming)
                    .padding(.horizontal, 16)
            }
            AllLessonsSection(model: catalog)
                .padding(.horizontal, 16)
        }
        if appState?.isLoggedIn == .loggedIn {
            UserLessonsSection().padding(.horizontal, 16)
        }
    }

    /// Learn without the catalog: the Over Fake, then every bundled lesson.
    private var lessonList: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Lessons")
                    .font(.system(.title2))
                    .foregroundStyle(SL.ink)
                Spacer(minLength: 8)
                Text("\(lessons.count + 1) · available offline")
                    .font(.system(.footnote))
                    .foregroundStyle(SL.muted)
            }
            VStack(spacing: 0) {
                NavigationLink {
                    PackageLessonView.overFake()
                } label: {
                    LessonRow(thumbnail: "LessonThumb-over-fake", title: "The over fake",
                              subtitle: "Shape one way, step across the ball, then take it the other way.",
                              isStartingLesson: true)
                }
                .buttonStyle(.plain)
                ForEach(lessons) { lesson in
                    Divider().overlay(SL.line).padding(.leading, 84)
                    NavigationLink {
                        PackageLessonView(entry: lesson)
                    } label: {
                        LessonRow(thumbnail: "LessonThumb-\(lesson.id)", title: lesson.title, subtitle: lesson.subtitle)
                    }
                    .buttonStyle(.plain)
                }
            }
            .background(SL.card, in: RoundedRectangle(cornerRadius: 22))
        }
    }
}

/// The top of Learn: a colour-graded, motion-blurred still of a real lesson clip with the
/// brand, the profile photo, the drills to practise next and the way into the featured lesson.
private struct LearnHero: View {
    let featured: CatalogItem?
    /// The selected role, when it has no lessons yet.
    let emptyRole: LessonTaxonomy.Role?
    let appState: AppStateViewModel?
    /// The status bar's height: the image runs under it, the content starts below it.
    let topInset: CGFloat
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                BrandMark(size: 20, onImage: true)
                    .padding(.top, 10)
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 10) {
                    if let appState, appState.isLoggedIn == .loggedIn {
                        ProfileButton(user: appState.currentUser)
                    }
                    if let featured, !featured.practice.isEmpty {
                        // Opens the lesson at Practise, where these drills are.
                        NavigationLink {
                            CatalogDestination(item: featured, startStage: .practise)
                        } label: {
                            PracticeCard(drills: featured.practice)
                        }
                        .buttonStyle(.plain)
                        .frame(maxWidth: 200)
                        .accessibilityHint("Opens \(featured.title) at Practise")
                    }
                }
            }
            Spacer(minLength: 56)
            Text("Learn the move,\nin motion.")
                .font(.system(.largeTitle))
                .tracking(-0.6)
                .foregroundStyle(.white)
                .accessibilityAddTraits(.isHeader)
            Text("Watch the move, explore it in 3D, then practise one step at a time.")
                .font(.system(.subheadline))
                .foregroundStyle(.white.opacity(0.92))
                .fixedSize(horizontal: false, vertical: true)
            if let featured {
                FlowRow(spacing: 10) {
                    NavigationLink {
                        CatalogDestination(item: featured)
                    } label: {
                        HStack(spacing: 10) {
                            Text("Start \(featured.title.replacingOccurrences(of: " Lesson", with: ""))")
                                .font(.system(.subheadline, weight: .semibold))
                            Image(systemName: "arrow.up.right")
                                .font(.system(.footnote, weight: .bold))
                                .foregroundStyle(SL.onGreen)
                                .scaledFrame(width: 32, relativeTo: .footnote)
                                .background(SL.tint, in: Circle())
                        }
                        .foregroundStyle(Color.black)
                        .padding(.leading, 18)
                        .padding(.trailing, 7)
                        .frame(minHeight: 46)
                        .background(Color.white, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    Text(featured.skills.count == 1 ? "1 skill · offline" : "\(featured.skills.count) skills · offline")
                        .font(.system(.footnote))
                        .foregroundStyle(.white.opacity(0.92))
                        .frame(minHeight: 46)
                }
            } else if let emptyRole {
                Label("\(emptyRole.label): lessons coming soon", systemImage: emptyRole.symbol)
                    .font(.system(.subheadline, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .frame(minHeight: 46)
                    .slGlass(radius: 23)
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, topInset + 8)
        .padding(.bottom, 24)
        .frame(maxWidth: .infinity, minHeight: 440 + topInset, alignment: .topLeading)
        .background {
            ZStack {
                Image("LearnHero")
                    .resizable()
                    .scaledToFill()
                    .accessibilityHidden(true)
                // Keep the brand mark, practise card and status bar legible over the top of the hero.
                LinearGradient(colors: [.black.opacity(colorScheme == .dark ? 0.45 : 0.28), .clear],
                               startPoint: .top, endPoint: .center)
                LinearGradient(colors: [.clear, .black.opacity(0.6)], startPoint: .center, endPoint: .bottom)
            }
            .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: 36, bottomTrailingRadius: 36))
        }
    }
}

/// Frosted card on the hero listing the featured lesson's first drills.
private struct PracticeCard: View {
    let drills: [LessonLibrary.Drill]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Label("Practise next", systemImage: "clock")
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .accessibilityHidden(true)
            }
            .font(.system(.caption, weight: .semibold))
            .padding(.horizontal, 4)
            ForEach(Array(drills.enumerated()), id: \.offset) { index, drill in
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        if index == 0 {
                            Circle().fill(SL.lime).frame(width: 6, height: 6)
                        }
                        Text(drill.title)
                            .font(.system(.footnote, weight: .semibold))
                            .lineLimit(2)
                    }
                    HStack {
                        Text(drill.level.components(separatedBy: " · ").last ?? drill.level)
                        Spacer(minLength: 6)
                        Text("\(drill.reps) reps").monospacedDigit()
                    }
                    .font(.system(.caption2))
                    .opacity(0.92)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.white.opacity(index == 0 ? 0.2 : 0.1), in: RoundedRectangle(cornerRadius: 14))
            }
        }
        .foregroundStyle(.white)
        .padding(10)
        .slGlass(radius: 22)
        .accessibilityElement(children: .combine)
    }
}
