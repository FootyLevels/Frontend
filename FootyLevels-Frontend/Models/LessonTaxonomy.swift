import Foundation

/// Where a lesson sits in the Learn tab: the optional `catalog` block of `lesson.json`.
/// The ids come from `LessonTaxonomy`; see `lesson_pipeline/SPEC.md`, "Catalog".
/// `lesson_pipeline/app_contract.py` mirrors this decoder.
struct LessonCatalog: Decodable, Hashable {
    /// attack, defend or keep: the "Play as" switch.
    let role: String
    /// The game-moment shelf; it belongs to `role`.
    let moment: String
    /// 1 Foundation … 5 Elite.
    let level: Int
    var positions: [String] = []
    var techniques: [String] = []
    var setup: [String] = []
    /// A typical session with the lesson's drills.
    var minutes: Int? = nil
    /// Lesson ids to learn first; they order the level path.
    var prerequisites: [String] = []
    /// Lesson ids for another role that answer this one (the Matchup card).
    var counters: [String] = []
    var featured = false

    init(role: String, moment: String, level: Int, positions: [String] = [], techniques: [String] = [],
         setup: [String] = [], minutes: Int? = nil, prerequisites: [String] = [], counters: [String] = [],
         featured: Bool = false) {
        self.role = role
        self.moment = moment
        self.level = level
        self.positions = positions
        self.techniques = techniques
        self.setup = setup
        self.minutes = minutes
        self.prerequisites = prerequisites
        self.counters = counters
        self.featured = featured
    }

    private enum CodingKeys: String, CodingKey {
        case role, moment, level, positions, techniques, setup, minutes, prerequisites, counters, featured
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        role = try c.decode(String.self, forKey: .role)
        moment = try c.decode(String.self, forKey: .moment)
        level = try c.decode(Int.self, forKey: .level)
        positions = try c.decodeIfPresent([String].self, forKey: .positions) ?? []
        techniques = try c.decodeIfPresent([String].self, forKey: .techniques) ?? []
        setup = try c.decodeIfPresent([String].self, forKey: .setup) ?? []
        minutes = try c.decodeIfPresent(Int.self, forKey: .minutes)
        prerequisites = try c.decodeIfPresent([String].self, forKey: .prerequisites) ?? []
        counters = try c.decodeIfPresent([String].self, forKey: .counters) ?? []
        featured = try c.decodeIfPresent(Bool.self, forKey: .featured) ?? false
    }
}

/// The categories lessons are browsed by: `LessonCatalog.bundle/taxonomy.json`, the same file the
/// lesson pipeline checks lessons against. List order is display order, so a new shelf or filter
/// is a data change. Ids a lesson names that aren't listed here are simply not shown.
struct LessonTaxonomy: Decodable {
    struct Role: Decodable, Hashable, Identifiable {
        let id: String
        let label: String
        let symbol: String
        let blurb: String
    }

    struct Position: Decodable, Hashable, Identifiable {
        let id: String
        let label: String
        let short: String
    }

    struct Moment: Decodable, Hashable, Identifiable {
        let id: String
        let role: String
        let label: String
        let symbol: String
        let blurb: String
    }

    struct Technique: Decodable, Hashable, Identifiable {
        let id: String
        let label: String
        let roles: [String]
    }

    struct Level: Decodable, Hashable, Identifiable {
        let value: Int
        let label: String
        let blurb: String
        var id: Int { value }
    }

    struct Setup: Decodable, Hashable, Identifiable {
        let id: String
        let label: String
        let symbol: String
    }

    struct Duration: Decodable, Hashable, Identifiable {
        let id: String
        let label: String
        let minMinutes: Int?
        let maxMinutes: Int?

        func contains(_ minutes: Int) -> Bool {
            (minMinutes ?? .min) <= minutes && minutes <= (maxMinutes ?? .max)
        }
    }

    let version: Int
    let roles: [Role]
    let positions: [Position]
    let moments: [Moment]
    let techniques: [Technique]
    let levels: [Level]
    let setups: [Setup]
    let durations: [Duration]

    func role(_ id: String) -> Role? { roles.first { $0.id == id } }
    func moment(_ id: String) -> Moment? { moments.first { $0.id == id } }
    func level(_ value: Int) -> Level? { levels.first { $0.value == value } }
    func setup(_ id: String) -> Setup? { setups.first { $0.id == id } }
    func position(_ id: String) -> Position? { positions.first { $0.id == id } }
    func technique(_ id: String) -> Technique? { techniques.first { $0.id == id } }

    /// The shelves for one role, in display order.
    func moments(for role: String) -> [Moment] { moments.filter { $0.role == role } }
    /// The technique filters that make sense for one role.
    func techniques(for role: String) -> [Technique] { techniques.filter { $0.roles.contains(role) } }
    func duration(forMinutes minutes: Int) -> Duration? { durations.first { $0.contains(minutes) } }
}

/// An ordered set of lessons, e.g. the moves taught from one video.
struct LessonCollection: Decodable, Hashable, Identifiable {
    let id: String
    let title: String
    let subtitle: String?
    let role: String
    let lessonIds: [String]
    /// The lesson whose thumbnail the set shows.
    let cover: String?
}

/// A planned lesson, shown as "coming soon" so an empty role or shelf still shows its shape.
struct LessonStub: Decodable, Hashable, Identifiable {
    let id: String
    let title: String
    let subtitle: String?
    let catalog: LessonCatalog
}

/// Everything in `LessonCatalog.bundle`: the taxonomy, collections and stubs.
struct LessonCatalogData {
    let taxonomy: LessonTaxonomy
    let collections: [LessonCollection]
    let stubs: [LessonStub]

    enum LoadError: LocalizedError, Equatable {
        case missing(String)
        case unreadable(String)

        var errorDescription: String? {
            switch self {
            case .missing(let file): return "The lesson catalog is missing \(file)."
            case .unreadable(let file): return "The lesson catalog's \(file) can't be read."
            }
        }
    }

    private struct Collections: Decodable { let collections: [LessonCollection] }
    private struct Stubs: Decodable { let stubs: [LessonStub] }

    static func load(from url: URL) throws -> LessonCatalogData {
        func read<T: Decodable>(_ type: T.Type, _ name: String) throws -> T {
            guard let data = try? Data(contentsOf: url.appendingPathComponent(name)) else { throw LoadError.missing(name) }
            do { return try JSONDecoder().decode(type, from: data) } catch { throw LoadError.unreadable(name) }
        }
        return LessonCatalogData(taxonomy: try read(LessonTaxonomy.self, "taxonomy.json"),
                                 collections: try read(Collections.self, "collections.json").collections,
                                 stubs: try read(Stubs.self, "stubs.json").stubs)
    }

    /// The catalog the app ships, or nil when it's missing or damaged (Learn then falls back to
    /// its plain list; `LessonCatalogTests` makes sure that never ships).
    static func shipped(in bundle: Bundle = .main) -> LessonCatalogData? {
        guard let url = bundle.url(forResource: "LessonCatalog", withExtension: "bundle") else { return nil }
        return try? load(from: url)
    }
}
