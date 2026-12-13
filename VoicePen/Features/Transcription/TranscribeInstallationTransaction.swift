import Foundation

nonisolated struct TranscribeInstallationTransaction: Codable {
    static let journalName = ".voicepen-install-transaction.json"
    private static let processIdentity = UUID()
    var processIdentity: UUID = Self.processIdentity
    let targetName: String
    let backupName: String
    let previousMarker: Data?
    let hadTarget: Bool
    var committedMarker: Data?

    func begin(in directory: URL) throws {
        try JSONEncoder().encode(self).write(to: directory.appendingPathComponent(Self.journalName), options: .atomic)
    }

    func commit(in directory: URL) throws {
        var committed = self
        committed.committedMarker = try Data(contentsOf: directory.appendingPathComponent(".voicepen-download-complete"))
        try committed.begin(in: directory)
        try Self.finishCommitted(committed, in: directory)
    }

    @discardableResult
    static func recover(in directory: URL, expectedFileName: String, includingCurrentProcess: Bool = false) throws -> Bool {
        let manager = FileManager.default
        let journal = directory.appendingPathComponent(journalName)
        guard manager.fileExists(atPath: journal.path) else { return false }
        guard (try manager.attributesOfItem(atPath: journal.path)[.type]) as? FileAttributeType == .typeRegular else {
            throw TranscribeError.incompatibleModel
        }
        let transaction = try JSONDecoder().decode(Self.self, from: Data(contentsOf: journal))
        guard transaction.targetName == expectedFileName, validName(expectedFileName),
            transaction.backupName.hasPrefix(".previous-"),
            UUID(uuidString: String(transaction.backupName.dropFirst(".previous-".count))) != nil
        else {
            throw TranscribeError.incompatibleModel
        }
        if transaction.processIdentity == processIdentity && !includingCurrentProcess { return false }
        let target = directory.appendingPathComponent(transaction.targetName)
        let backup = directory.appendingPathComponent(transaction.backupName)
        let marker = directory.appendingPathComponent(".voicepen-download-complete")
        if manager.fileExists(atPath: target.path),
            (try manager.attributesOfItem(atPath: target.path)[.type]) as? FileAttributeType != .typeRegular
        {
            throw TranscribeError.incompatibleModel
        }
        if transaction.committedMarker != nil {
            try finishCommitted(transaction, in: directory)
            return true
        }
        if transaction.hadTarget, manager.fileExists(atPath: backup.path) {
            guard (try manager.attributesOfItem(atPath: backup.path)[.type]) as? FileAttributeType == .typeRegular else {
                throw TranscribeError.incompatibleModel
            }
            if manager.fileExists(atPath: target.path) {
                _ = try manager.replaceItemAt(target, withItemAt: backup)
            } else {
                try manager.moveItem(at: backup, to: target)
            }
        } else if !transaction.hadTarget, manager.fileExists(atPath: target.path) {
            try manager.removeItem(at: target)
        }
        if let previousMarker = transaction.previousMarker {
            try previousMarker.write(to: marker, options: .atomic)
        } else if manager.fileExists(atPath: marker.path) {
            try manager.removeItem(at: marker)
        }
        try manager.removeItem(at: journal)
        return false
    }

    private static func finishCommitted(_ transaction: Self, in directory: URL) throws {
        let manager = FileManager.default
        let target = directory.appendingPathComponent(transaction.targetName)
        let backup = directory.appendingPathComponent(transaction.backupName)
        let marker = directory.appendingPathComponent(".voicepen-download-complete")
        guard let committedMarker = transaction.committedMarker,
            try Data(contentsOf: marker) == committedMarker,
            (try manager.attributesOfItem(atPath: target.path)[.type]) as? FileAttributeType == .typeRegular
        else { throw TranscribeError.incompatibleModel }
        let identity = try JSONDecoder().decode(TranscribeInstallationIdentity.self, from: committedMarker)
        guard let byteSize = identity.byteSize, let sha256 = identity.sha256 else { throw TranscribeError.incompatibleModel }
        try VerifiedModelAssetDownloader().verify(ModelAssetRemoteFile(downloadURL: "", byteSize: byteSize, sha256: sha256), at: target)
        if manager.fileExists(atPath: backup.path) {
            guard (try manager.attributesOfItem(atPath: backup.path)[.type]) as? FileAttributeType == .typeRegular else {
                throw TranscribeError.incompatibleModel
            }
            try manager.removeItem(at: backup)
        }
        try manager.removeItem(at: directory.appendingPathComponent(journalName))
    }

    private static func validName(_ name: String) -> Bool {
        !name.isEmpty && name != "." && name != ".." && !name.contains("/")
    }
}
