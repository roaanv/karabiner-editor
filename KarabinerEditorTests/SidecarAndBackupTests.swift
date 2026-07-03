// Tests for BackupService (timestamped, collision-safe, never destructive)
// and MappingSidecarStore (round-trip, fresh-install default).
import Foundation
import Testing
@testable import KarabinerEditor

private func makeTempDir() throws -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("karabiner-editor-tests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

@Suite struct BackupServiceTests {
    @Test func backupCopiesBytesToTimestampedFile() throws {
        let dir = try makeTempDir()
        let source = dir.appendingPathComponent("karabiner.json")
        let payload = Data("{\"profiles\": []}".utf8)
        try payload.write(to: source)

        let service = BackupService(sourceURL: source,
                                    backupDirectoryURL: dir.appendingPathComponent("backups"))
        let backup = try service.backUp()
        #expect(backup.lastPathComponent.hasPrefix("karabiner-"))
        #expect(backup.lastPathComponent.hasSuffix(".json"))
        #expect(try Data(contentsOf: backup) == payload)
        // Source untouched.
        #expect(try Data(contentsOf: source) == payload)
    }

    @Test func sameSecondBackupsGetDistinctNames() throws {
        let dir = try makeTempDir()
        let source = dir.appendingPathComponent("karabiner.json")
        try Data("{}".utf8).write(to: source)
        let service = BackupService(sourceURL: source,
                                    backupDirectoryURL: dir.appendingPathComponent("backups"))
        let first = try service.backUp()
        let second = try service.backUp()
        let third = try service.backUp()
        #expect(Set([first, second, third]).count == 3)
        // All three still exist — nothing was overwritten or removed.
        for url in [first, second, third] {
            #expect(FileManager.default.fileExists(atPath: url.path))
        }
    }

    @Test func missingSourceThrows() throws {
        let dir = try makeTempDir()
        let service = BackupService(sourceURL: dir.appendingPathComponent("absent.json"),
                                    backupDirectoryURL: dir.appendingPathComponent("backups"))
        #expect(throws: (any Error).self) { try service.backUp() }
    }
}

@Suite struct MappingSidecarStoreTests {
    @Test func saveThenLoadRoundTrips() throws {
        let dir = try makeTempDir()
        let store = MappingSidecarStore(sidecarURL: dir.appendingPathComponent("nested/mappings.json"))
        var set = MappingSet()
        set.upsert(KeyMapping(layer: 0, keyCode: "spacebar", tap: .key("spacebar"), hold: .layer(1)))
        set.upsert(KeyMapping(layer: 1, keyCode: "s", tap: .application(bundleID: "com.apple.Safari", name: "Safari"), hold: nil))
        try store.save(set)
        #expect(try store.load() == set)
    }

    @Test func missingSidecarLoadsEmptySet() throws {
        let dir = try makeTempDir()
        let store = MappingSidecarStore(sidecarURL: dir.appendingPathComponent("absent.json"))
        #expect(try store.load() == MappingSet())
    }

    @Test func corruptSidecarThrows() throws {
        let dir = try makeTempDir()
        let url = dir.appendingPathComponent("mappings.json")
        try Data("garbage".utf8).write(to: url)
        let store = MappingSidecarStore(sidecarURL: url)
        #expect(throws: (any Error).self) { try store.load() }
    }
}
