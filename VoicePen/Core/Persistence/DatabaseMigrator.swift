import Foundation
import SQLite3

nonisolated enum DatabaseMigrator {
    static let currentSchemaVersion = 14

    private static let migrations: [DatabaseMigration] = [
        DatabaseMigration(
            version: 1,
            name: "Initial VoicePen schema",
            statements: [
                """
                CREATE TABLE IF NOT EXISTS app_settings (
                    key TEXT PRIMARY KEY NOT NULL,
                    value TEXT NOT NULL
                );
                """,
                """
                CREATE TABLE IF NOT EXISTS dictionary_entries (
                    id TEXT PRIMARY KEY NOT NULL,
                    canonical TEXT NOT NULL,
                    variants TEXT NOT NULL
                );
                """,
                """
                CREATE INDEX IF NOT EXISTS idx_dictionary_entries_canonical
                ON dictionary_entries(canonical COLLATE NOCASE ASC);
                """,
                """
                CREATE TABLE IF NOT EXISTS voice_history (
                    id TEXT PRIMARY KEY NOT NULL,
                    created_at REAL NOT NULL,
                    duration REAL,
                    raw_text TEXT NOT NULL,
                    final_text TEXT NOT NULL,
                    status TEXT NOT NULL,
                    error_message TEXT
                );
                """,
                """
                CREATE INDEX IF NOT EXISTS idx_voice_history_created_at
                ON voice_history(created_at DESC);
                """
            ]
        ),
        DatabaseMigration(
            version: 2,
            name: "Simplify dictionary schema",
            statements: [
                "DROP TABLE IF EXISTS dictionary_entries;",
                """
                CREATE TABLE dictionary_entries (
                    id TEXT PRIMARY KEY NOT NULL,
                    canonical TEXT NOT NULL,
                    variants TEXT NOT NULL
                );
                """,
                """
                CREATE INDEX IF NOT EXISTS idx_dictionary_entries_canonical
                ON dictionary_entries(canonical COLLATE NOCASE ASC);
                """
            ]
        ),
        DatabaseMigration(
            version: 3,
            name: "Add voice pipeline timings",
            statements: [
                """
                ALTER TABLE voice_history
                ADD COLUMN timings_json TEXT;
                """
            ]
        ),
        DatabaseMigration(
            version: 4,
            name: "Add voice history model metadata",
            statements: [
                """
                ALTER TABLE voice_history
                ADD COLUMN model_metadata_json TEXT;
                """
            ]
        ),
        DatabaseMigration(
            version: 5,
            name: "Add compressed voice history text storage",
            statements: [
                """
                ALTER TABLE voice_history
                ADD COLUMN text_storage_format TEXT NOT NULL DEFAULT 'plain';
                """,
                """
                ALTER TABLE voice_history
                ADD COLUMN raw_text_compressed BLOB;
                """,
                """
                ALTER TABLE voice_history
                ADD COLUMN final_text_compressed BLOB;
                """
            ]
        ),
        DatabaseMigration(
            version: 6,
            name: "Add voice history recognized word count",
            statements: [
                """
                ALTER TABLE voice_history
                ADD COLUMN recognized_word_count INTEGER;
                """
            ]
        ),
        DatabaseMigration(
            version: 7,
            name: "Add voice history diagnostics",
            statements: [
                """
                ALTER TABLE voice_history
                ADD COLUMN diagnostic_notes_json TEXT;
                """
            ]
        ),
        DatabaseMigration(
            version: 8,
            name: "Add meeting history",
            statements: [
                """
                CREATE TABLE IF NOT EXISTS meeting_history (
                    id TEXT PRIMARY KEY NOT NULL,
                    created_at REAL NOT NULL,
                    duration REAL NOT NULL,
                    transcript_text TEXT NOT NULL,
                    status TEXT NOT NULL,
                    source_flags_json TEXT NOT NULL,
                    error_message TEXT,
                    timings_json TEXT,
                    model_metadata_json TEXT,
                    recognized_word_count INTEGER,
                    text_storage_format TEXT NOT NULL DEFAULT 'plain',
                    transcript_text_compressed BLOB
                );
                """,
                """
                CREATE INDEX IF NOT EXISTS idx_meeting_history_created_at
                ON meeting_history(created_at DESC);
                """
            ]
        ),
        DatabaseMigration(
            version: 9,
            name: "Add recoverable meeting audio",
            statements: [
                """
                ALTER TABLE meeting_history
                ADD COLUMN recovery_audio_json TEXT;
                """
            ]
        ),
        DatabaseMigration(
            version: 10,
            name: "Add meeting speaker count",
            statements: [
                """
                ALTER TABLE meeting_history
                ADD COLUMN speaker_count INTEGER;
                """
            ]
        ),
        DatabaseMigration(
            version: 11,
            name: "Remove hotkey hold duration setting",
            statements: [
                """
                DELETE FROM app_settings
                WHERE key = 'hotkey.holdDuration';
                """
            ]
        ),
        DatabaseMigration(
            version: 12,
            name: "Add archived audio history links",
            statements: [
                """
                CREATE TABLE IF NOT EXISTS archived_audio_links (
                    owner_kind TEXT NOT NULL,
                    owner_id TEXT NOT NULL,
                    url TEXT NOT NULL,
                    created_at REAL NOT NULL,
                    PRIMARY KEY (owner_kind, owner_id, url)
                );
                """,
                """
                CREATE INDEX IF NOT EXISTS idx_archived_audio_links_owner
                ON archived_audio_links(owner_kind, owner_id);
                """
            ]
        ),
        DatabaseMigration(
            version: 13,
            name: "Add dictation word review hints",
            statements: ["ALTER TABLE voice_history ADD COLUMN word_confidence BLOB;"]
        ),
        DatabaseMigration(
            version: 14,
            name: "Track local dictionary replacement usage",
            statements: [
                """
                CREATE TABLE dictionary_rule_usage (
                    rule_id TEXT PRIMARY KEY NOT NULL,
                    observed_since REAL NOT NULL,
                    replacement_count INTEGER NOT NULL DEFAULT 0,
                    last_used REAL
                );
                """
            ]
        )
    ]

    static func migrate(_ database: OpaquePointer) throws {
        let initialVersion = try userVersion(in: database)
        guard initialVersion <= currentSchemaVersion else {
            throw DatabaseMigrationError.unsupportedFutureVersion(
                databaseVersion: initialVersion,
                appVersion: currentSchemaVersion
            )
        }

        for migration in migrations where migration.version > initialVersion {
            try run(migration, in: database)
        }
    }

    static func migrate(_ database: SQLiteConnection) throws {
        try migrate(database.rawDatabase)
    }

    static func userVersion(in database: OpaquePointer) throws -> Int {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, "PRAGMA user_version;", -1, &statement, nil) == SQLITE_OK, let statement else {
            throw DatabaseMigrationError.sqlite(String(cString: sqlite3_errmsg(database)))
        }
        defer { sqlite3_finalize(statement) }

        guard sqlite3_step(statement) == SQLITE_ROW else {
            throw DatabaseMigrationError.sqlite(String(cString: sqlite3_errmsg(database)))
        }

        return Int(sqlite3_column_int(statement, 0))
    }

    static func userVersion(in database: SQLiteConnection) throws -> Int {
        try userVersion(in: database.rawDatabase)
    }

    private static func run(_ migration: DatabaseMigration, in database: OpaquePointer) throws {
        try execute("BEGIN IMMEDIATE TRANSACTION;", in: database)
        do {
            for statement in migration.statements {
                try execute(statement, in: database)
            }
            try execute("PRAGMA user_version = \(migration.version);", in: database)
            try execute("COMMIT;", in: database)
        } catch {
            try? execute("ROLLBACK;", in: database)
            throw DatabaseMigrationError.failed(version: migration.version, name: migration.name, underlying: error)
        }
    }

    private static func execute(_ sql: String, in database: OpaquePointer) throws {
        guard sqlite3_exec(database, sql, nil, nil, nil) == SQLITE_OK else {
            throw DatabaseMigrationError.sqlite(String(cString: sqlite3_errmsg(database)))
        }
    }
}

nonisolated struct DatabaseMigration {
    let version: Int
    let name: String
    let statements: [String]
}

enum DatabaseMigrationError: LocalizedError {
    case sqlite(String)
    case unsupportedFutureVersion(databaseVersion: Int, appVersion: Int)
    case failed(version: Int, name: String, underlying: Error)

    var errorDescription: String? {
        switch self {
        case let .sqlite(message):
            return "Database migration error: \(message)"
        case let .unsupportedFutureVersion(databaseVersion, appVersion):
            return "Database schema version \(databaseVersion) is newer than this VoicePen build supports (\(appVersion))."
        case let .failed(version, name, underlying):
            return "Database migration \(version) (\(name)) failed: \(underlying.localizedDescription)"
        }
    }
}
