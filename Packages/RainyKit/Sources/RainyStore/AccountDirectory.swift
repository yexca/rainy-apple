import Foundation

/// The directory of one account, and where things are in it.
struct AccountDirectory: Sendable {
    let url: URL

    var database: URL { url.appending(path: "store.sqlite") }
    var downloads: URL { url.appending(path: "downloads", directoryHint: .isDirectory) }
    var covers: URL { url.appending(path: "covers", directoryHint: .isDirectory) }

    func prepare() throws {
        // Somebody has it again.
        try? FileManager.default.removeItem(at: removalMark)
        for directory in [url, downloads, covers] {
            // New files take over the protection of their directory. Music plays on while the device is locked.
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try FileManager.default.setAttributes(
                [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
                ofItemAtPath: directory.path(percentEncoded: false)
            )
        }
        // The credential does not leave the device either, and an old backup would send plays a second time.
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var url = url
        try url.setResourceValues(values)
    }

    /// Keeps a database that cannot be read, in the place of the last one that could not.
    func setDatabaseAside() throws {
        let aside = url.appending(path: "store.broken.sqlite")
        // The journal belongs to the database: with it, somebody may still read what is in there.
        let files = FileManager.default
        for suffix in ["", "-journal"] {
            let (from, to) = (Self.path(of: database) + suffix, Self.path(of: aside) + suffix)
            if files.fileExists(atPath: to) { try files.removeItem(atPath: to) }
            if files.fileExists(atPath: from) { try files.moveItem(atPath: from, toPath: to) }
        }
    }

    // MARK: Removing

    private static let removedExtension = "removed"
    private var removalMark: URL { url.appending(path: "signed-out") }

    /// Says that nobody wants the directory any more, while something in it is still in use.
    func markForRemoval() { try? Data().write(to: removalMark) }

    /// Takes the directory out of its place first, so that no half of it is ever found there.
    func remove() {
        let name = "\(url.lastPathComponent)-\(UUID().uuidString).\(Self.removedExtension)"
        let removed = url.deletingLastPathComponent().appending(path: name)
        do {
            try FileManager.default.moveItem(at: url, to: removed)
            try FileManager.default.removeItem(at: removed)
        } catch {
            try? FileManager.default.removeItem(at: url)
        }
    }

    /// Removes what the app did not get to remove before it ended.
    static func finishRemovals(in storage: URL) {
        let found = try? FileManager.default.contentsOfDirectory(at: storage, includingPropertiesForKeys: nil)
        for url in found ?? [] {
            let mark = AccountDirectory(url: url).removalMark
            guard url.pathExtension == removedExtension || FileManager.default.fileExists(atPath: path(of: mark))
            else { continue }
            try? FileManager.default.removeItem(at: url)
        }
    }

    static func path(of url: URL) -> String { url.path(percentEncoded: false) }
}
