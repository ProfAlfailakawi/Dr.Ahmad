import AppIntents
import Foundation

// MARK: - Shortcuts, Siri suggestions and Spotlight (App Intents)
//
// Every action here only OPENS the app on the right place: nothing is spoken (no dialog), nothing plays by itself
// (an episode opens ready and paused on «استمع»), nothing is sent. The pieces come from the reading the native screens
// already use (the page's own snapshot, cached on the device): public content, the same for everybody.

/// Reads the library on the main actor (where the screens keep it) for queries that run anywhere.
enum DrIntentData {
    static func snapshot() async -> DrSnapshot {
        await MainActor.run { DrNative.shared.cachedSnapshot }
    }
}

// MARK: Entities

/// An article, a book or a paper. Its id («article:<slug>») is the same on every launch and every device.
struct DrLibraryEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = TypeDisplayRepresentation(name: "مادة من المكتبة")
    static var defaultQuery = DrLibraryQuery()

    var id: String
    var kind: DrLibraryItem.Kind
    @Property(title: "العنوان") var title: String
    @Property(title: "التفاصيل") var subtitle: String

    init(_ item: DrLibraryItem) {
        id = item.id
        kind = item.kind
        title = item.title
        subtitle = item.subtitle
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(title)", subtitle: "\(subtitle)", image: .init(systemName: DrLibraryItem.symbol(kind)))
    }
}

struct DrLibraryQuery: EntityStringQuery {
    func entities(for identifiers: [DrLibraryEntity.ID]) async throws -> [DrLibraryEntity] {
        let ids = identifiers.filter { DrLibraryItem.parse($0).map { $0.kind != .episode } ?? false }
        return DrCatalog.lookup(ids, in: await DrIntentData.snapshot()).map(DrLibraryEntity.init)
    }

    func entities(matching string: String) async throws -> [DrLibraryEntity] {
        DrCatalog.search(string, in: await DrIntentData.snapshot(), limit: 40).map(DrLibraryEntity.init)
    }

    /// The newest articles, then the books and the papers.
    func suggestedEntities() async throws -> [DrLibraryEntity] {
        let s = await DrIntentData.snapshot()
        let items = Array(DrCatalog.items(s, kinds: [.article]).prefix(12)) + DrCatalog.items(s, kinds: [.book, .paper])
        return items.prefix(40).map(DrLibraryEntity.init)
    }
}

/// An episode of «مجلس الفكرة».
struct DrEpisodeEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = TypeDisplayRepresentation(name: "حلقة استماع")
    static var defaultQuery = DrEpisodeQuery()

    var id: String
    @Property(title: "السؤال") var title: String
    @Property(title: "التفاصيل") var subtitle: String

    init(_ item: DrLibraryItem) {
        id = item.id
        title = item.title
        subtitle = item.subtitle
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(title)", subtitle: "\(subtitle)", image: .init(systemName: "headphones"))
    }
}

struct DrEpisodeQuery: EntityStringQuery {
    func entities(for identifiers: [DrEpisodeEntity.ID]) async throws -> [DrEpisodeEntity] {
        let ids = identifiers.filter { DrLibraryItem.parse($0)?.kind == .episode }
        return DrCatalog.lookup(ids, in: await DrIntentData.snapshot()).map(DrEpisodeEntity.init)
    }

    func entities(matching string: String) async throws -> [DrEpisodeEntity] {
        DrCatalog.search(string, in: await DrIntentData.snapshot(), kinds: [.episode], limit: 40).map(DrEpisodeEntity.init)
    }

    func suggestedEntities() async throws -> [DrEpisodeEntity] {
        DrCatalog.items(await DrIntentData.snapshot(), kinds: [.episode]).prefix(20).map(DrEpisodeEntity.init)
    }
}

// MARK: Intents

enum DrSectionEntity: String, AppEnum {
    case articles, books, listen, contact, card
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "قسم"
    static var caseDisplayRepresentations: [DrSectionEntity: DisplayRepresentation] = [
        .articles: "المقالات", .books: "الكتب والأبحاث", .listen: "استمع", .contact: "تواصل", .card: "البطاقة الرقمية"]
}

struct DrOpenSectionIntent: AppIntent {
    static var title: LocalizedStringResource = "افتح قسماً"
    static var description = IntentDescription("يفتح قسماً من موقع د. أحمد الفيلكاوي داخل التطبيق.")
    static var openAppWhenRun = true
    /// iOS 26+: the declaration the system reads (`openAppWhenRun` above serves iOS 16–25).
    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { .foreground(.immediate) }
    @Parameter(title: "القسم") var section: DrSectionEntity
    init() {}
    init(section: DrSectionEntity) { self.section = section }

    static var parameterSummary: some ParameterSummary { Summary("افتح \(\.$section)") }

    func perform() async throws -> some IntentResult {
        let id = DrShared.screens[section.rawValue] ?? "/articles"
        await MainActor.run { DrCompanion.shared.open(.screen(id)) }
        return .result()
    }
}

struct DrTodayArticleIntent: AppIntent {
    static var title: LocalizedStringResource = "مقال اليوم"
    static var description = IntentDescription("يفتح مقال اليوم من مقالات الدكتور.")
    static var openAppWhenRun = true
    /// iOS 26+: the declaration the system reads (`openAppWhenRun` above serves iOS 16–25).
    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { .foreground(.immediate) }

    func perform() async throws -> some IntentResult {
        let item = DrShared.readBriefing()?.featured()
        await MainActor.run {
            if let item { DrCompanion.shared.open(.article(item.id)) } else { DrCompanion.shared.open(.screen("/articles")) }
        }
        return .result()
    }
}

/// Open one article, book or paper by name (Shortcuts lists and searches them).
struct DrOpenItemIntent: AppIntent {
    static var title: LocalizedStringResource = "افتح من المكتبة"
    static var description = IntentDescription("يفتح مقالاً أو كتاباً أو بحثاً من مكتبة د. أحمد الفيلكاوي.")
    static var openAppWhenRun = true
    /// iOS 26+: the declaration the system reads (`openAppWhenRun` above serves iOS 16–25).
    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { .foreground(.immediate) }
    @Parameter(title: "المادة") var item: DrLibraryEntity
    init() {}
    init(item: DrLibraryEntity) { self.item = item }

    static var parameterSummary: some ParameterSummary { Summary("افتح \(\.$item)") }

    func perform() async throws -> some IntentResult {
        guard let (kind, slug) = DrLibraryItem.parse(item.id) else { return .result() }
        await MainActor.run { DrCompanion.shared.open(kind: kind, slug: slug) }
        return .result()
    }
}

/// Look for words among the articles: «المقالات» opens with them in its search field.
struct DrSearchArticlesIntent: AppIntent {
    static var title: LocalizedStringResource = "ابحث في المقالات"
    static var description = IntentDescription("يفتح المقالات وفيها ما تبحث عنه.")
    static var openAppWhenRun = true
    /// iOS 26+: the declaration the system reads (`openAppWhenRun` above serves iOS 16–25).
    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { .foreground(.immediate) }
    @Parameter(title: "الكلمات") var words: String
    init() {}

    static var parameterSummary: some ParameterSummary { Summary("ابحث في المقالات عن \(\.$words)") }

    func perform() async throws -> some IntentResult {
        let q = String(words.trimmingCharacters(in: .whitespacesAndNewlines).prefix(120))
        await MainActor.run { DrCompanion.shared.search(q) }
        return .result()
    }
}

/// An episode opens on «استمع» ready and PAUSED: it plays only when the person presses play.
struct DrCueEpisodeIntent: AppIntent {
    static var title: LocalizedStringResource = "جهّز حلقة للاستماع"
    static var description = IntentDescription("يفتح «استمع» على الحلقة جاهزةً ومتوقفة؛ لا يبدأ الصوت إلا بضغطة تشغيل.")
    static var openAppWhenRun = true
    /// iOS 26+: the declaration the system reads (`openAppWhenRun` above serves iOS 16–25).
    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { .foreground(.immediate) }
    @Parameter(title: "الحلقة") var episode: DrEpisodeEntity
    init() {}

    static var parameterSummary: some ParameterSummary { Summary("جهّز \(\.$episode)") }

    func perform() async throws -> some IntentResult {
        guard let (_, slug) = DrLibraryItem.parse(episode.id) else { return .result() }
        await MainActor.run { DrCompanion.shared.open(kind: .episode, slug: slug) }
        return .result()
    }
}

/// Only actions whose phrases need nothing more are spoken shortcuts: «ابحث في المقالات» and «جهّز حلقة» need words or an
/// episode, which Siri would have to ask for aloud, so they stay as Shortcuts actions without a phrase.
struct DrShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: DrTodayArticleIntent(), phrases: ["Today's article in \(.applicationName)", "Open today's article in \(.applicationName)"],
                    shortTitle: "مقال اليوم", systemImageName: "doc.text")
        AppShortcut(intent: DrOpenItemIntent(), phrases: ["Open \(\.$item) in \(.applicationName)", "Read \(\.$item) in \(.applicationName)"],
                    shortTitle: "افتح من المكتبة", systemImageName: "books.vertical")
        AppShortcut(intent: DrOpenSectionIntent(section: .listen), phrases: ["Open Listen in \(.applicationName)"],
                    shortTitle: "استمع", systemImageName: "headphones.circle")
        AppShortcut(intent: DrOpenSectionIntent(section: .articles), phrases: ["Open articles in \(.applicationName)"],
                    shortTitle: "المقالات", systemImageName: "doc.text.magnifyingglass")
        AppShortcut(intent: DrOpenSectionIntent(section: .contact), phrases: ["Contact the doctor in \(.applicationName)"],
                    shortTitle: "تواصل", systemImageName: "envelope")
    }
}
