import Combine
import Foundation
import os

nonisolated struct DictionaryRuleUsage: Equatable, Sendable {
    let observedSince: Date
    var count: Int
    var lastUsed: Date?

    func isInactive(at date: Date, calendar: Calendar = .current) -> Bool {
        let start = calendar.startOfDay(for: lastUsed ?? observedSince)
        return (calendar.dateComponents([.day], from: start, to: calendar.startOfDay(for: date)).day ?? 0) >= 90
    }
}

@MainActor
final class DictionaryStore: ObservableObject {
    @Published private(set) var dictionary = DictionaryFile(entries: [])

    @Published private(set) var usageByID: [String: DictionaryRuleUsage]?
    private let pendingUsage = OSAllocatedUnfairLock(initialState: [String: Int]())
    private let databaseURL: URL
    private let fileManager: FileManager
    private let glossaryBuilder: PromptGlossaryBuilder
    private var cachedNormalizer: TermNormalizer?

    init(
        dictionaryURL: URL,
        fileManager: FileManager = .default,
        glossaryBuilder: PromptGlossaryBuilder? = nil
    ) {
        self.databaseURL = dictionaryURL
        self.fileManager = fileManager
        self.glossaryBuilder = glossaryBuilder ?? PromptGlossaryBuilder()
    }

    var entries: [TermEntry] {
        dictionary.entries
    }

    func load() throws {
        flushUsage()
        let loadedDictionary = try withDatabase { database in
            try DatabaseMigrator.migrate(database)
            try seedSampleDictionaryIfNeeded(in: database)
            return try fetchDictionary(from: database)
        }
        setDictionary(loadedDictionary)
    }

    func save() throws {
        try replaceDictionary(dictionary)
    }

    func replaceDictionary(_ newDictionary: DictionaryFile) throws {
        flushUsage()
        let normalizedDictionary = DictionaryFile(entries: DictionaryMerger.normalizedEntries(newDictionary.entries))
        try withDatabase { database in
            try DatabaseMigrator.migrate(database)
            try database.transaction {
                try database.execute("DELETE FROM dictionary_entries;")
                for entry in normalizedDictionary.entries {
                    try insert(entry, into: database)
                }
                try FirstLaunchBootstrapState.markCompleted(in: database)
            }
        }
        setDictionary(normalizedDictionary)
    }

    func upsertEntry(_ entry: TermEntry) throws {
        try replaceDictionary(DictionaryFile(entries: dictionary.entries + [entry]))
    }

    func importEntries(_ importedEntries: [TermEntry]) throws {
        let mergedEntries = try DictionaryMerger.mergedEntries(
            existingEntries: dictionary.entries,
            importedEntries: importedEntries
        )
        try replaceDictionary(DictionaryFile(entries: mergedEntries))
    }

    func deleteEntry(id: String) throws {
        let entries = dictionary.entries.filter { $0.id != id }
        try replaceDictionary(DictionaryFile(entries: entries))
    }

    func promptGlossary(limit: Int, language: String = "en") throws -> String {
        glossaryBuilder.build(entries: entries, limit: limit, language: language)
    }

    func makeNormalizer() -> TermNormalizer {
        if let cachedNormalizer {
            return cachedNormalizer
        }

        let normalizer = TermNormalizer(entries: entries, recordUsage: usageRecorder)
        cachedNormalizer = normalizer
        return normalizer
    }

    func makeImportPreviewBuilder() -> DictionaryImportPreviewBuilder {
        DictionaryImportPreviewBuilder(recordUsage: usageRecorder)
    }

    func testPhrase(_ text: String) throws -> DictionaryPhraseResult {
        let result = try makeNormalizer().apply(to: text)
        flushUsage()
        return result
    }

    private var usageRecorder: TermNormalizer.UsageRecorder {
        // Coalesce segment and import callbacks before writing to the shared database.
        { [weak self, pendingUsage] hits in
            let schedule = pendingUsage.withLock { pending in
                let first = pending.isEmpty
                pending.merge(hits, uniquingKeysWith: +)
                return first
            }
            if schedule {
                Task { @MainActor [weak self] in self?.flushUsage() }
            }
        }
    }

    private func flushUsage() {
        let counts = pendingUsage.withLock { pending in
            defer { pending.removeAll() }
            return pending
        }
        guard !counts.isEmpty else { return }
        let now = Date()
        do {
            try withDatabase { db in
                try db.transaction {
                    for (id, count) in counts {
                        let statement = try db.prepare(
                            """
                            INSERT INTO dictionary_rule_usage (rule_id, observed_since, replacement_count, last_used)
                            VALUES (?, ?, ?, ?)
                            ON CONFLICT(rule_id) DO UPDATE SET
                                replacement_count = replacement_count + excluded.replacement_count,
                                last_used = excluded.last_used;
                            """)
                        statement.bindText(id, at: 1)
                        statement.bindDouble(now.timeIntervalSince1970, at: 2)
                        statement.bindInt64(Int64(count), at: 3)
                        statement.bindDouble(now.timeIntervalSince1970, at: 4)
                        try statement.stepDone()
                    }
                }
            }
            if var current = usageByID {
                for (id, count) in counts {
                    current[id]?.count += count
                    current[id]?.lastUsed = now
                }
                usageByID = current
            }
        } catch {
            usageByID = nil
        }
    }

    private func loadUsage() throws -> [String: DictionaryRuleUsage] {
        try withDatabase { db in
            let observe = try db.prepare(
                """
                INSERT OR IGNORE INTO dictionary_rule_usage (rule_id, observed_since)
                SELECT id, ? FROM dictionary_entries;
                """)
            observe.bindDouble(Date().timeIntervalSince1970, at: 1)
            try observe.stepDone()
            let rows = try db.prepare(
                """
                SELECT rule_id, observed_since, replacement_count, last_used
                FROM dictionary_rule_usage JOIN dictionary_entries ON id = rule_id;
                """)
            var result: [String: DictionaryRuleUsage] = [:]
            while try rows.step() == .row {
                result[rows.string(at: 0)] = DictionaryRuleUsage(
                    observedSince: Date(timeIntervalSince1970: rows.double(at: 1)),
                    count: Int(rows.int64(at: 2)),
                    lastUsed: rows.optionalDouble(at: 3).map(Date.init(timeIntervalSince1970:)))
            }
            return result
        }
    }

    private func setDictionary(_ newDictionary: DictionaryFile) {
        usageByID = try? loadUsage()
        cachedNormalizer = nil
        dictionary = newDictionary
    }

    private func withDatabase<T>(_ body: (SQLiteConnection) throws -> T) throws -> T {
        let database = try SQLiteConnection.open(
            at: databaseURL,
            fileManager: fileManager,
            makeError: DictionaryStoreError.sqlite
        )
        return try body(database)
    }

    private func seedSampleDictionaryIfNeeded(in database: SQLiteConnection) throws {
        let count = try dictionaryEntryCount(in: database)
        guard count == 0 else {
            try FirstLaunchBootstrapState.markCompleted(in: database)
            return
        }

        guard try FirstLaunchBootstrapState.canSeedFreshDefaults(in: database) else {
            try FirstLaunchBootstrapState.markCompleted(in: database)
            return
        }

        try database.transaction {
            for entry in Self.sampleDictionary.entries {
                try insert(entry, into: database)
            }
            try FirstLaunchBootstrapState.markCompleted(in: database)
        }
    }

    private func fetchDictionary(from database: SQLiteConnection) throws -> DictionaryFile {
        DictionaryFile(
            entries: try fetchEntries(from: database)
        )
    }

    private func dictionaryEntryCount(in database: SQLiteConnection) throws -> Int {
        let statement = try database.prepare("SELECT COUNT(*) FROM dictionary_entries;")

        guard try statement.step() == .row else {
            throw DictionaryStoreError.invalidRow("Unable to count dictionary entries")
        }
        return statement.int(at: 0)
    }

    private func insert(_ entry: TermEntry, into database: SQLiteConnection) throws {
        let statement = try database.prepare(
            """
            INSERT OR REPLACE INTO dictionary_entries (
                id,
                canonical,
                variants
            ) VALUES (?, ?, ?);
            """
        )

        statement.bindText(entry.id, at: 1)
        statement.bindText(entry.canonical, at: 2)
        statement.bindText(entry.variants.joined(separator: "\n"), at: 3)

        try statement.stepDone()
    }

    private func fetchEntries(from database: SQLiteConnection) throws -> [TermEntry] {
        let statement = try database.prepare(
            """
            SELECT id, canonical, variants
            FROM dictionary_entries
            ORDER BY canonical COLLATE NOCASE ASC;
            """
        )

        var entries: [TermEntry] = []
        while true {
            switch try statement.step() {
            case .row:
                entries.append(
                    TermEntry(
                        id: statement.string(at: 0),
                        canonical: statement.string(at: 1),
                        variants: splitList(statement.string(at: 2))
                    )
                )
            case .done:
                return entries
            }
        }
    }

    private func splitList(_ value: String) -> [String] {
        value
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private static let sampleDictionary = DictionaryFile(
        entries: [
            TermEntry(
                id: "postgresql",
                canonical: "PostgreSQL",
                variants: [
                    "постгрес", "постгресе", "постгресом", "постгреса", "постгресу", "постгрескуэль", "postgres", "postgre sequel", "Postgres", "postgre sql", "Postgre SQL"
                ]
            ),
            TermEntry(
                id: "typescript",
                canonical: "TypeScript",
                variants: ["тайпскрипт", "тайп скрипт", "type script", "Typescript"]
            ),
            TermEntry(
                id: "nextjs",
                canonical: "Next.js",
                variants: ["некст джей эс", "next js", "nextjs", "NextJS", "Next JS"]
            ),
            TermEntry(
                id: "trpc",
                canonical: "tRPC",
                variants: ["ти ар пи си", "т р п с", "trpc", "TRPC", "t rpc", "t-rpc"]
            ),
            TermEntry(
                id: "prisma",
                canonical: "Prisma",
                variants: ["призма", "prisma", "Prisma ORM", "призма orm"]
            ),
            TermEntry(
                id: "redis",
                canonical: "Redis",
                variants: ["редис", "redis", "REDIS"]
            )
        ]
    )
}

private enum DictionaryStoreError: LocalizedError {
    case sqlite(String)
    case invalidRow(String)

    var errorDescription: String? {
        switch self {
        case let .sqlite(message):
            return "Dictionary database error: \(message)"
        case let .invalidRow(message):
            return "Invalid dictionary database row: \(message)"
        }
    }
}
