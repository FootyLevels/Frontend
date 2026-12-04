import Foundation
import Observation

/// One card in Learn: a bundled lesson, the built-in Over Fake lesson, or a "coming soon" stub.
struct CatalogItem: Identifiable, Hashable {
    enum Source: Hashable {
        case bundled(LessonLibrary.Entry)
        case overFake
        case comingSoon
    }

    let id: String
    let title: String
    let subtitle: String
    /// Names of the moves it teaches, for search.
    let skills: [String]
    /// The asset-catalog image for its thumbnail.
    let thumbnail: String
    let catalog: LessonCatalog?
    let source: Source

    var isComingSoon: Bool { source == .comingSoon }

    /// The opening drills previewed on Learn's hero card.
    var practice: [LessonLibrary.Drill] {
        switch source {
        case .bundled(let entry): return entry.practice
        case .overFake:
            return OverFakeLessonContent.drills.prefix(2).map {
                LessonLibrary.Drill(title: $0.title, level: $0.level, reps: $0.reps)
            }
        case .comingSoon: return []
        }
    }

    init(id: String, title: String, subtitle: String, skills: [String] = [], thumbnail: String? = nil,
         catalog: LessonCatalog?, source: Source) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.skills = skills
        self.thumbnail = thumbnail ?? "LessonThumb-\(id)"
        self.catalog = catalog
        self.source = source
    }

    init(entry: LessonLibrary.Entry) {
        self.init(id: entry.id, title: entry.title, subtitle: entry.subtitle, skills: entry.skills,
                  catalog: entry.catalog, source: .bundled(entry))
    }

    init(stub: LessonStub) {
        self.init(id: stub.id, title: stub.title, subtitle: stub.subtitle ?? "Coming soon", catalog: stub.catalog,
                  source: .comingSoon)
    }

    /// The Over Fake lesson is built into the app rather than shipped as a bundle.
    static let overFake = CatalogItem(
        id: "over-fake", title: "The over fake",
        subtitle: "Shape one way, step across the ball, then take it the other way.",
        skills: ["Over fake", "Step-over"],
        catalog: LessonCatalog(role: "attack", moment: "beat-your-man", level: 1, positions: ["winger", "attacking-mid"],
                               techniques: ["step-over", "feint"], setup: ["solo"], minutes: 5),
        source: .overFake)
}

/// The filters on Learn's chip row. Each facet matches any of its chosen values; facets combine.
struct CatalogFilters: Equatable {
    var levels: Set<Int> = []
    var setups: Set<String> = []
    var durations: Set<String> = []
    var positions: Set<String> = []
    var techniques: Set<String> = []

    var isEmpty: Bool { count == 0 }
    var count: Int { levels.count + setups.count + durations.count + positions.count + techniques.count }

    enum Facet: String, CaseIterable, Identifiable {
        case level, setup, duration, position, technique
        var id: String { rawValue }

        var label: String {
            switch self {
            case .level: return "Level"
            case .setup: return "Setup"
            case .duration: return "Time"
            case .position: return "Position"
            case .technique: return "Technique"
            }
        }
    }

    /// The chosen values of one facet, as strings (levels as "1"…"5").
    func values(_ facet: Facet) -> Set<String> {
        switch facet {
        case .level: return Set(levels.map(String.init))
        case .setup: return setups
        case .duration: return durations
        case .position: return positions
        case .technique: return techniques
        }
    }

    func contains(_ facet: Facet, _ value: String) -> Bool { values(facet).contains(value) }

    mutating func toggle(_ facet: Facet, _ value: String) {
        func flip(_ set: inout Set<String>) { if set.remove(value) == nil { set.insert(value) } }
        switch facet {
        case .level:
            guard let level = Int(value) else { return }
            if levels.remove(level) == nil { levels.insert(level) }
        case .setup: flip(&setups)
        case .duration: flip(&durations)
        case .position: flip(&positions)
        case .technique: flip(&techniques)
        }
    }

    mutating func clear(_ facet: Facet) {
        switch facet {
        case .level: levels = []
        case .setup: setups = []
        case .duration: durations = []
        case .position: positions = []
        case .technique: techniques = []
        }
    }
}

/// Everything Learn shows, worked out from the lessons, the catalog and the user's choices.
/// The views only draw what this returns, so the browsing rules are tested here.
@MainActor
@Observable
final class LessonCatalogModel {
    struct Shelf: Identifiable, Equatable {
        let moment: LessonTaxonomy.Moment
        let items: [CatalogItem]
        var id: String { moment.id }
    }

    struct ResolvedCollection: Identifiable, Equatable {
        let collection: LessonCollection
        let items: [CatalogItem]
        var id: String { collection.id }
        var cover: CatalogItem? { items.first { $0.id == collection.cover } ?? items.first }
    }

    struct PathStep: Identifiable, Equatable {
        enum State: Equatable {
            case done
            /// The one to do next: everything it builds on is done.
            case next
            /// Still playable; `after` names the unfinished lessons it builds on.
            case upcoming(after: [String])
            case comingSoon
        }

        let item: CatalogItem
        let state: State
        var id: String { item.id }
    }

    enum Sort: String, CaseIterable, Identifiable {
        case level, title
        var id: String { rawValue }
        var label: String { self == .level ? "Level" : "A–Z" }
    }

    let taxonomy: LessonTaxonomy
    let items: [CatalogItem]
    let collections: [LessonCollection]

    var role: String
    var query = ""
    var filters = CatalogFilters()
    var sort = Sort.level
    /// Lessons whose drills are all finished.
    var completed: Set<String> = []

    init(data: LessonCatalogData, lessons: [CatalogItem], role: String? = nil) {
        taxonomy = data.taxonomy
        // A shipped lesson replaces a stub with the same id.
        let shipped = Set(lessons.map(\.id))
        items = lessons + data.stubs.filter { !shipped.contains($0.id) }.map(CatalogItem.init(stub:))
        collections = data.collections
        let roles = data.taxonomy.roles.map(\.id)
        self.role = role.flatMap { roles.contains($0) ? $0 : nil } ?? roles.first ?? "attack"
    }

    /// The model for the lessons in the app bundle, or nil when the catalog doesn't ship.
    static func shipped(role: String? = nil, bundle: Bundle = .main) -> LessonCatalogModel? {
        guard let data = LessonCatalogData.shipped(in: bundle) else { return nil }
        let lessons = [CatalogItem.overFake] + LessonLibrary.lessons(in: bundle).map(CatalogItem.init(entry:))
        return LessonCatalogModel(data: data, lessons: lessons, role: role)
    }

    // MARK: - The selected role

    var currentRole: LessonTaxonomy.Role? { taxonomy.role(role) }

    /// Lessons and stubs for the selected role, easiest first.
    var roleItems: [CatalogItem] {
        items.filter { $0.catalog?.role == role }.sorted(by: byLevel)
    }

    /// Lessons that can be opened in the selected role.
    var playable: [CatalogItem] { roleItems.filter { !$0.isComingSoon } }

    /// The hero lesson: a featured lesson of the role, else its easiest.
    var featured: CatalogItem? { playable.first { $0.catalog?.featured == true } ?? playable.first }

    /// The next uncompleted step on the role's ladder, falling back to `featured`.
    var nextLesson: CatalogItem? {
        path.first { $0.state == .next }?.item ?? featured
    }

    /// Roles that have at least one playable lesson right now, in taxonomy order.
    var readyRoles: [LessonTaxonomy.Role] {
        let readyIds = Set(items.filter { !$0.isComingSoon }.compactMap { $0.catalog?.role })
        return taxonomy.roles.filter { readyIds.contains($0.id) }
    }

    /// One shelf per game moment of the role, in taxonomy order, including empty ones
    /// (they show "coming soon" so the shape of the role is visible before its content).
    var shelves: [Shelf] {
        let mine = roleItems
        return taxonomy.moments(for: role).map { moment in
            Shelf(moment: moment, items: mine.filter { $0.catalog?.moment == moment.id })
        }
    }

    /// The role's collections, each with the lessons it names that ship, in its order.
    var roleCollections: [ResolvedCollection] {
        let byId = Dictionary(items.filter { !$0.isComingSoon }.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return collections.filter { $0.role == role }.compactMap { collection in
            let members = collection.lessonIds.compactMap { byId[$0] }
            return members.isEmpty ? nil : ResolvedCollection(collection: collection, items: members)
        }
    }

    /// The role's lessons in learning order: every lesson after the ones it builds on, otherwise
    /// by level, then title. Prerequisites that aren't in the role, or don't ship, don't hold
    /// a lesson back. A loop (which the pipeline's `catalog` check rejects) is broken by level.
    var path: [PathStep] {
        let mine = roleItems
        let ids = Set(mine.map(\.id))
        var placed: [CatalogItem] = []
        var remaining = mine
        while !remaining.isEmpty {
            let placedIds = Set(placed.map(\.id))
            let ready = remaining.firstIndex { item in
                (item.catalog?.prerequisites ?? []).allSatisfy { !ids.contains($0) || placedIds.contains($0) }
            } ?? 0
            placed.append(remaining.remove(at: ready))
        }
        let playableIds = Set(mine.filter { !$0.isComingSoon }.map(\.id))
        var foundNext = false
        return placed.map { item in
            if item.isComingSoon { return PathStep(item: item, state: .comingSoon) }
            if completed.contains(item.id) { return PathStep(item: item, state: .done) }
            let waiting = (item.catalog?.prerequisites ?? []).filter { playableIds.contains($0) && !completed.contains($0) }
            if waiting.isEmpty && !foundNext {
                foundNext = true
                return PathStep(item: item, state: .next)
            }
            return PathStep(item: item, state: .upcoming(after: waiting))
        }
    }

    // MARK: - All lessons

    /// Every lesson that opens, in every role, including ones without a catalog block.
    var allLessons: [CatalogItem] {
        let open = items.filter { !$0.isComingSoon }
        switch sort {
        case .level: return open.sorted(by: byLevel)
        case .title: return open.sorted(by: byTitle)
        }
    }

    // MARK: - Search and filters

    var isFiltering: Bool { !trimmedQuery.isEmpty || !filters.isEmpty }

    /// What search and filters match in the selected role. A lesson without a catalog block can
    /// match a search but never a filter, since it has nothing to filter on.
    var results: [CatalogItem] { results(with: filters) }

    func results(with filters: CatalogFilters) -> [CatalogItem] {
        items.filter { item in
            guard !item.isComingSoon else { return false }
            if let catalog = item.catalog {
                guard catalog.role == role else { return false }
            } else if !filters.isEmpty {
                return false
            }
            return matchesQuery(item) && matches(item, filters)
        }
        .sorted(by: byLevel)
    }

    /// How many lessons match `value` in `facet` alongside the search and other active facets.
    /// Clearing other selections within `facet` prevents a 0-match option (e.g. Wall) from
    /// inheriting the union count of an already-ticked sibling (e.g. Solo).
    func count(adding value: String, to facet: CatalogFilters.Facet) -> Int {
        var trial = filters
        trial.clear(facet)
        trial.toggle(facet, value)
        return results(with: trial).count
    }

    /// The values a facet offers in the selected role, with their labels, in taxonomy order.
    func options(_ facet: CatalogFilters.Facet) -> [(value: String, label: String)] {
        switch facet {
        case .level: return taxonomy.levels.map { (String($0.value), "\($0.value) · \($0.label)") }
        case .setup: return taxonomy.setups.map { ($0.id, $0.label) }
        case .duration: return taxonomy.durations.map { ($0.id, $0.label) }
        case .position: return taxonomy.positions.map { ($0.id, $0.label) }
        case .technique: return taxonomy.techniques(for: role).map { ($0.id, $0.label) }
        }
    }

    /// The active filters as removable chips, in facet order.
    var activeChips: [(facet: CatalogFilters.Facet, value: String, label: String)] {
        CatalogFilters.Facet.allCases.flatMap { facet in
            options(facet).filter { filters.contains(facet, $0.value) }.map { (facet, $0.value, $0.label) }
        }
    }

    /// Switching role keeps the search but drops techniques that belong to another role.
    func select(role newRole: String) {
        guard taxonomy.role(newRole) != nil else { return }
        role = newRole
        let allowed = Set(taxonomy.techniques(for: newRole).map(\.id))
        filters.techniques = filters.techniques.intersection(allowed)
    }

    func clearFilters() {
        filters = CatalogFilters()
        query = ""
    }

    // MARK: - Matchup

    /// The lessons for other roles that answer this one, shipped or coming soon.
    func counters(of item: CatalogItem) -> [CatalogItem] {
        let byId = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return (item.catalog?.counters ?? []).compactMap { byId[$0] }.filter { $0.catalog?.role != item.catalog?.role }
    }

    func item(_ id: String) -> CatalogItem? { items.first { $0.id == id } }

    // MARK: - Matching

    private var trimmedQuery: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func matchesQuery(_ item: CatalogItem) -> Bool {
        let words = trimmedQuery.split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty else { return true }
        var haystack = [item.title, item.subtitle] + item.skills
        if let catalog = item.catalog {
            haystack += catalog.techniques.compactMap { taxonomy.technique($0)?.label }
            haystack += catalog.positions.compactMap { taxonomy.position($0)?.label }
            haystack.append(taxonomy.moment(catalog.moment)?.label ?? "")
        }
        // Every word has to appear somewhere, ignoring case and accents.
        return words.allSatisfy { word in
            haystack.contains { $0.range(of: word, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        }
    }

    private func matches(_ item: CatalogItem, _ filters: CatalogFilters) -> Bool {
        guard !filters.isEmpty else { return true }
        guard let catalog = item.catalog else { return false }
        func any(_ chosen: Set<String>, _ values: [String]) -> Bool { chosen.isEmpty || !chosen.isDisjoint(with: values) }
        let bucket = catalog.minutes.flatMap { taxonomy.duration(forMinutes: $0)?.id }
        return (filters.levels.isEmpty || filters.levels.contains(catalog.level))
            && any(filters.setups, catalog.setup)
            && any(filters.positions, catalog.positions)
            && any(filters.techniques, catalog.techniques)
            && (filters.durations.isEmpty || bucket.map(filters.durations.contains) == true)
    }

    private func byTitle(_ a: CatalogItem, _ b: CatalogItem) -> Bool {
        a.title.localizedStandardCompare(b.title) == .orderedAscending
    }

    /// Easiest first; lessons without a level go last; then by title.
    private func byLevel(_ a: CatalogItem, _ b: CatalogItem) -> Bool {
        let la = a.catalog?.level ?? .max, lb = b.catalog?.level ?? .max
        return la != lb ? la < lb : byTitle(a, b)
    }
}
