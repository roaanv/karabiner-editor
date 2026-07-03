// Timestamped copies of karabiner.json taken before every write. Backing up
// is a hard precondition of writing, and nothing in the app ever deletes or
// prunes a backup.
import Foundation

final class BackupService: Sendable {
    private let sourceURL: URL
    private let backupDirectoryURL: URL

    init(sourceURL: URL, backupDirectoryURL: URL) {
        self.sourceURL = sourceURL
        self.backupDirectoryURL = backupDirectoryURL
    }

    /// Copies the source file to backupDirectory/karabiner-<timestamp>Z.json,
    /// creating the directory if needed. Throws if the source is missing or
    /// the copy fails. Appends -1, -2, ... on same-second name collisions.
    @discardableResult
    func backUp() throws -> URL {
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: backupDirectoryURL, withIntermediateDirectories: true)

        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.locale = Locale(identifier: "en_US_POSIX")
        let stamp = formatter.string(from: Date())

        var candidate = backupDirectoryURL.appendingPathComponent("karabiner-\(stamp)Z.json")
        var suffix = 0
        while fileManager.fileExists(atPath: candidate.path) {
            suffix += 1
            candidate = backupDirectoryURL.appendingPathComponent("karabiner-\(stamp)Z-\(suffix).json")
        }
        try fileManager.copyItem(at: sourceURL, to: candidate)
        return candidate
    }
}
