import Foundation
import Testing
@testable import FootyLevels_Frontend

/// Learn's browsing rules: the shipped catalog files, and what `LessonCatalogModel` shows for a
/// role, a search and a set of filters.
@MainActor
struct LessonCatalogModelTests {

    // MARK: - Fixtures

    private static func lesson(_ id: String, _ catalog: LessonCatalog?, title: String? = nil, skills: [String] = []) -> CatalogItem {
        CatalogItem(id: id, title: title ?? id.capitalized, subtitle: "", skills: skills, catalog: catalog,
                    source: .overFake)
    }

    private static func attack(_ moment: String, _ level: Int, techniques: [String] = [], setup: [String] = [],
                               minutes: Int? = nil, positions: [String] = [], prerequisites: [String] = [],
                               counters: [String] = [], featured: Bool = false) -> LessonCatalog {
        LessonCatalog(role: "attack", moment: moment, level: level, positions: positions, techniques: techniques,
                      setup: setup, minutes: minutes, prerequisites: prerequisites, counters: counters, featured: featured)
    }

    private func data(collections: [LessonCollection] = [], stubs: [LessonStub] = []) throws -> LessonCatalogData {
        let shipped = try #require(LessonCatalogData.shipped())
        return LessonCatalogData(taxonomy: shipped.taxonomy, collections: collections, stubs: stubs)
    }

    private var lessons: [CatalogItem] {
        [
            Self.lesson("chop", Self.attack("beat-your-man", 2, techniques: ["chop", "turn"], setup: ["solo"], minutes: 8,
                                            positions: ["winger"], counters: ["jockey"]),
                        title: "Cruyff chop", skills: ["Cruyff chop"]),
            Self.lesson("spin", Self.attack("turn-away", 3, techniques: ["turn"], setup: ["partner"], minutes: 12,
                                            prerequisites: ["chop"]), title: "Antony spin"),
            Self.lesson("elastico", Self.attack("beat-your-man", 4, techniques: ["feint"], setup: ["solo", "cones"], minutes: 4,
                                                featured: true), title: "Élastico"),
            Self.lesson("jockey", LessonCatalog(role: "defend", moment: "jockey", level: 1, techniques: ["footwork"],
                                                counters: ["chop"]), title: "Jockey the inside"),
            Self.lesson("old-lesson", nil, title: "Skill ladder", skills: ["Rainbow flick"]),
        ]
    }

    private func model(collections: [LessonCollection] = [], stubs: [LessonStub] = [], role: String? = nil) throws -> LessonCatalogModel {
        LessonCatalogModel(data: try data(collections: collections, stubs: stubs), lessons: lessons, role: role)
    }

    // MARK: - Shipped files

    @Test func theCatalogShipsAndLabelsEveryRole() throws {
        let data = try #require(LessonCatalogData.shipped())
        #expect(data.taxonomy.roles.map(\.id) == ["attack", "defend", "keep"])
        #expect(data.taxonomy.levels.map(\.value) == [1, 2, 3, 4, 5])
        for role in data.taxonomy.roles {
            #expect(!data.taxonomy.moments(for: role.id).isEmpty, "\(role.id) has no shelves")
            #expect(!data.taxonomy.techniques(for: role.id).isEmpty, "\(role.id) has no techniques")
        }
        #expect((1...120).allSatisfy { data.taxonomy.duration(forMinutes: $0) != nil })
    }

    @Test func aDamagedCatalogFileIsReported() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(throws: LessonCatalogData.LoadError.missing("taxonomy.json")) { try LessonCatalogData.load(from: folder) }
        try Data("{}".utf8).write(to: folder.appendingPathComponent("taxonomy.json"))
        #expect(throws: LessonCatalogData.LoadError.unreadable("taxonomy.json")) { try LessonCatalogData.load(from: folder) }
    }

    @Test func theShippedModelHoldsEveryBundledLessonAndTheOverFake() throws {
        let model = try #require(LessonCatalogModel.shipped())
        let ids = Set(model.allLessons.map(\.id))
        #expect(ids.contains("over-fake"))
        #expect(Set(LessonLibrary.lessons().map(\.id)).isSubset(of: ids))
        #expect(model.role == "attack")
    }

    // MARK: - Decoding

    @Test func aCatalogBlockDecodesWithDefaults() throws {
        let full = try JSONDecoder().decode(LessonCatalog.self, from: Data("""
        {"role":"attack","moment":"beat-your-man","level":2,"positions":["winger"],"techniques":["chop"],
         "setup":["solo"],"minutes":8,"prerequisites":["over-fake"],"counters":["jockey"],"featured":true}
        """.utf8))
        #expect(full == Self.attack("beat-your-man", 2, techniques: ["chop"], setup: ["solo"], minutes: 8,
                                    positions: ["winger"], prerequisites: ["over-fake"], counters: ["jockey"], featured: true))
        let bare = try JSONDecoder().decode(LessonCatalog.self, from: Data(#"{"role":"keep","moment":"crosses","level":1}"#.utf8))
        #expect(bare.techniques.isEmpty && bare.minutes == nil && !bare.featured)
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(LessonCatalog.self, from: Data(#"{"role":"keep","level":1}"#.utf8))
        }
    }

    // MARK: - Role

    @Test func roleScopesShelvesInTaxonomyOrderIncludingEmptyOnes() throws {
        let model = try model()
        let taxonomy = model.taxonomy
        #expect(model.shelves.map(\.id) == taxonomy.moments(for: "attack").map(\.id))
        #expect(model.shelves.first { $0.id == "beat-your-man" }?.items.map(\.id) == ["chop", "elastico"])
        #expect(model.shelves.first { $0.id == "finish" }?.items.isEmpty == true)
        model.select(role: "defend")
        #expect(model.shelves.map(\.id) == taxonomy.moments(for: "defend").map(\.id))
        #expect(model.playable.map(\.id) == ["jockey"])
        model.select(role: "keep")
        #expect(model.playable.isEmpty && model.featured == nil)
        model.select(role: "midfield")
        #expect(model.role == "keep")
    }

    @Test func anUnknownSavedRoleFallsBackToTheFirst() throws {
        #expect(try model(role: "midfield").role == "attack")
        #expect(try model(role: "defend").role == "defend")
    }

    @Test func theHeroIsTheFeaturedLessonElseTheEasiest() throws {
        let model = try model()
        #expect(model.featured?.id == "elastico")
        model.select(role: "defend")
        #expect(model.featured?.id == "jockey")
    }

    @Test func stubsFillShelvesButNeverOpenAndAShippedLessonReplacesOne() throws {
        let stubs = [
            LessonStub(id: "tackle-stub", title: "Poke tackle", subtitle: nil,
                       catalog: LessonCatalog(role: "defend", moment: "tackle", level: 2)),
            LessonStub(id: "jockey", title: "Old stub", subtitle: nil,
                       catalog: LessonCatalog(role: "defend", moment: "jockey", level: 1)),
        ]
        let model = try model(stubs: stubs, role: "defend")
        #expect(model.shelves.first { $0.id == "tackle" }?.items.map(\.isComingSoon) == [true])
        #expect(model.items.filter { $0.id == "jockey" }.map(\.isComingSoon) == [false])
        #expect(!model.playable.contains { $0.isComingSoon })
        #expect(!model.allLessons.contains { $0.isComingSoon })
        model.query = "poke"
        #expect(model.results.isEmpty)
    }

    // MARK: - All lessons

    @Test func allLessonsListsEveryRoleAndUncategorisedLast() throws {
        let model = try model()
        #expect(model.allLessons.map(\.id) == ["jockey", "chop", "spin", "elastico", "old-lesson"])
        model.sort = .title
        #expect(model.allLessons.map(\.title) == ["Antony spin", "Cruyff chop", "Élastico", "Jockey the inside", "Skill ladder"])
    }

    // MARK: - Search and filters

    @Test func searchMatchesTitlesSkillsTechniquesAndMomentsWithinTheRole() throws {
        let model = try model()
        #expect(!model.isFiltering)
        model.query = "  "
        #expect(!model.isFiltering)
        model.query = "elastico"
        #expect(model.results.map(\.id) == ["elastico"])          // accents ignored
        model.query = "TURN"
        #expect(model.results.map(\.id) == ["chop", "spin"])      // technique label "Turn" and moment
        model.query = "rainbow"
        #expect(model.results.map(\.id) == ["old-lesson"])        // uncategorised lessons can be searched
        model.query = "jockey"
        #expect(model.results.isEmpty)                            // another role
        model.query = "chop winger"
        #expect(model.results.map(\.id) == ["chop"])              // every word must match
    }

    @Test func eachFilterNarrowsAndFacetsCombine() throws {
        let model = try model()
        model.filters.levels = [2, 3]
        #expect(model.results.map(\.id) == ["chop", "spin"])
        model.filters.setups = ["solo"]
        #expect(model.results.map(\.id) == ["chop"])
        model.filters = CatalogFilters(durations: ["quick"])
        #expect(model.results.map(\.id) == ["elastico"])
        model.filters = CatalogFilters(durations: ["long"])
        #expect(model.results.map(\.id) == ["spin"])
        model.filters = CatalogFilters(positions: ["winger"])
        #expect(model.results.map(\.id) == ["chop"])
        model.filters = CatalogFilters(techniques: ["turn", "feint"])
        #expect(model.results.map(\.id) == ["chop", "spin", "elastico"])
        model.filters = CatalogFilters(levels: [5])
        #expect(model.results.isEmpty)
    }

    @Test func liveCountsAndChipsFollowTheFilters() throws {
        let model = try model()
        #expect(model.count(adding: "solo", to: .setup) == 2)
        model.filters.toggle(.setup, "solo")
        // Counts within the same facet reflect each option's own matches, never jumping 0-match options up.
        #expect(model.count(adding: "partner", to: .setup) == 1)
        #expect(model.count(adding: "wall", to: .setup) == 0)
        #expect(model.count(adding: "4", to: .level) == 1)
        model.filters.toggle(.level, "4")
        #expect(model.activeChips.map(\.label) == ["4 · Advanced", "Solo"])
        model.filters.toggle(.level, "4")
        #expect(model.filters.levels.isEmpty)
        model.query = "chop"
        model.clearFilters()
        #expect(!model.isFiltering && model.query.isEmpty)
    }

    @Test func nextLessonFollowsTheLadderAndReadyRolesListsPlayableRoles() throws {
        let model = try model()
        #expect(model.nextLesson?.id == "chop")
        model.completed = ["chop"]
        #expect(model.nextLesson?.id == "spin")
        #expect(model.readyRoles.map(\.id) == ["attack", "defend"])
    }

    @Test func switchingRoleDropsTechniquesOfTheOldRole() throws {
        let model = try model()
        model.filters.techniques = ["chop", "body-shape"]
        model.filters.levels = [1]
        model.query = "inside"
        model.select(role: "defend")
        #expect(model.filters.techniques == ["body-shape"])
        #expect(model.filters.levels == [1] && model.query == "inside")
        #expect(model.options(.technique).map(\.value) == model.taxonomy.techniques(for: "defend").map(\.id))
    }

    // MARK: - Path, collections, matchup

    @Test func thePathPutsPrerequisitesFirstAndMarksTheNextLesson() throws {
        let model = try model()
        #expect(model.path.map(\.id) == ["chop", "spin", "elastico"])
        #expect(model.path.map(\.state) == [.next, .upcoming(after: ["chop"]), .upcoming(after: [])])
        model.completed = ["chop"]
        #expect(model.path.map(\.state) == [.done, .next, .upcoming(after: [])])
    }

    @Test func aPrerequisiteLoopStillListsEveryLesson() throws {
        let looped = [
            Self.lesson("a", Self.attack("finish", 1, prerequisites: ["b"])),
            Self.lesson("b", Self.attack("finish", 2, prerequisites: ["a"])),
        ]
        let model = LessonCatalogModel(data: try data(), lessons: looped)
        #expect(model.path.map(\.id) == ["a", "b"])
    }

    @Test func collectionsKeepTheirOrderAndSkipMissingLessons() throws {
        let set = LessonCollection(id: "set", title: "From one video", subtitle: nil, role: "attack",
                                   lessonIds: ["spin", "missing", "chop"], cover: "chop")
        let empty = LessonCollection(id: "empty", title: "Empty", subtitle: nil, role: "attack", lessonIds: ["missing"], cover: nil)
        let model = try model(collections: [set, empty])
        #expect(model.roleCollections.map(\.id) == ["set"])
        #expect(model.roleCollections.first?.items.map(\.id) == ["spin", "chop"])
        #expect(model.roleCollections.first?.cover?.id == "chop")
        model.select(role: "defend")
        #expect(model.roleCollections.isEmpty)
    }

    @Test func countersLinkBothWaysAcrossRoles() throws {
        let model = try model()
        let chop = try #require(model.item("chop"))
        let jockey = try #require(model.item("jockey"))
        #expect(model.counters(of: chop).map(\.id) == ["jockey"])
        #expect(model.counters(of: jockey).map(\.id) == ["chop"])
        #expect(model.counters(of: try #require(model.item("old-lesson"))).isEmpty)
    }
}
