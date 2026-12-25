import Darwin
import Foundation

nonisolated enum AgentToolStatus: Equatable, Sendable {
    case notInstalled, installed, conflict, failed

    static func check(_ file: URL, contents: Data, executable: Bool = false) -> Self {
        inspect(file, contents: contents, executable: executable, install: false)
    }

    static func publish(_ file: URL, contents: Data, executable: Bool = false) -> Self {
        inspect(file, contents: contents, executable: executable, install: true)
    }

    private static func inspect(_ file: URL, contents: Data, executable: Bool, install: Bool) -> Self {
        let directory = open(file.deletingLastPathComponent().path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard directory >= 0 else {
            if errno == ENOENT && !install { return .notInstalled }
            return errno == ELOOP || errno == ENOTDIR ? .conflict : .failed
        }
        defer { close(directory) }
        let name = file.lastPathComponent
        func existing() -> Self {
            var info = stat()
            guard fstatat(directory, name, &info, AT_SYMLINK_NOFOLLOW) == 0 else {
                return errno == ENOENT ? .notInstalled : .failed
            }
            guard info.st_mode & S_IFMT == S_IFREG else { return .conflict }
            let fd = openat(directory, name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
            guard fd >= 0 else { return .failed }
            defer { close(fd) }
            guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_size == contents.count,
                !executable || faccessat(directory, name, X_OK, 0) == 0
            else { return .conflict }
            let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
            return (try? handle.read(upToCount: contents.count + 1)) == contents ? .installed : .conflict
        }

        let status = existing()
        guard install, status == .notInstalled else { return status }
        // Publish the completed file exclusively, even if another installer wins the race.
        let temporary = ".voicepen-\(UUID().uuidString)"
        let fd = openat(directory, temporary, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o600)
        guard fd >= 0 else { return .failed }
        defer {
            close(fd)
            unlinkat(directory, temporary, 0)
        }
        do {
            try FileHandle(fileDescriptor: fd, closeOnDealloc: false).write(contentsOf: contents)
            guard !executable || fchmod(fd, 0o700) == 0 else { return .failed }
            guard linkat(directory, temporary, directory, name, 0) == 0 || errno == EEXIST else { return .failed }
            return existing()
        } catch {
            return .failed
        }
    }
}

nonisolated struct AgentLauncher: Sendable {
    let home: URL
    let executable: URL?
    let path: String

    private var bin: URL { home.appendingPathComponent(".local/bin", isDirectory: true) }

    var isDirectoryOnPath: Bool {
        path.split(separator: ":").contains { component in
            component.hasPrefix("/") && URL(fileURLWithPath: String(component), isDirectory: true).path == bin.path
        }
    }

    func status() -> AgentToolStatus { resolve(install: false) }
    func install() -> AgentToolStatus { resolve(install: true) }

    private func resolve(install: Bool) -> AgentToolStatus {
        guard let executable, executable.isFileURL, FileManager.default.isExecutableFile(atPath: executable.path) else {
            return .failed
        }
        for directory in [bin.deletingLastPathComponent(), bin] {
            if install && mkdir(directory.path, 0o700) != 0 && errno != EEXIST { return .failed }
            var info = stat()
            guard lstat(directory.path, &info) == 0 else { return errno == ENOENT && !install ? .notInstalled : .failed }
            guard info.st_mode & S_IFMT == S_IFDIR else { return .conflict }
        }
        let literal = executable.path.replacingOccurrences(of: "'", with: "'\\''")
        let contents = Data("#!/bin/sh\nexec '\(literal)' --cli \"$@\"\n".utf8)
        let file = bin.appendingPathComponent("voicepen")
        return install
            ? AgentToolStatus.publish(file, contents: contents, executable: true)
            : AgentToolStatus.check(file, contents: contents, executable: true)
    }
}
