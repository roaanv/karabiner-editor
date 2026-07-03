// Tests for ApplyPipeline: ordering guarantees (backup precedes write, sidecar
// follows write) and the LoadedState flags for drift/read-only/missing.
import Foundation
import Testing
@testable import KarabinerEditor

@Suite struct ApplyPipelineTests {
    struct Env {
        let dir: URL
        let configURL: URL
        let backupsURL: URL
        let sidecarURL: URL
        let pipeline: ApplyPipeline
    }

    private func makeEnv(config: Bool = true) throws -> Env {
        let fileManager = FileManager.default
        let dir = fileManager.temporaryDirectory
            .appendingPathComponent("karabiner-editor-tests-\(UUID().uuidString)")
        try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        let configURL = dir.appendingPathComponent("karabiner.json")
        if config {
            let fixture = URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent()
                .appendingPathComponent("Fixtures/karabiner-foreign.json")
            try fileManager.copyItem(at: fixture, to: configURL)
        }
        let backupsURL = dir.appendingPathComponent("backups")
        let sidecarURL = dir.appendingPathComponent("karabiner-editor/mappings.json")
        let pipeline = ApplyPipeline(
            configStore: KarabinerConfigStore(configURL: configURL),
            sidecar: MappingSidecarStore(sidecarURL: sidecarURL),
            backup: BackupService(sourceURL: configURL, backupDirectoryURL: backupsURL)
        )
        return Env(dir: dir, configURL: configURL, backupsURL: backupsURL,
                   sidecarURL: sidecarURL, pipeline: pipeline)
    }

    private func sampleSet() -> MappingSet {
        var set = MappingSet()
        set.upsert(KeyMapping(layer: 0, keyCode: "spacebar", tap: .key("spacebar"), hold: .layer(1)))
        set.upsert(KeyMapping(layer: 1, keyCode: "i", tap: .key("up_arrow"), hold: nil))
        return set
    }

    private func backupCount(_ env: Env) -> Int {
        (try? FileManager.default.contentsOfDirectory(atPath: env.backupsURL.path).count) ?? 0
    }

    @Test func applyWritesRuleSidecarAndOneBackup() throws {
        let env = try makeEnv()
        try env.pipeline.apply(sampleSet())
        #expect(backupCount(env) == 1)
        // Sidecar persisted.
        let store = MappingSidecarStore(sidecarURL: env.sidecarURL)
        #expect(try store.load() == sampleSet())
        // Managed rule in the file.
        let configStore = KarabinerConfigStore(configURL: env.configURL)
        #expect(try configStore.currentManagedRuleDescription()?.hasPrefix("karabiner-editor:") == true)
    }

    @Test func backupFailureAbortsEverything() throws {
        let env = try makeEnv()
        let originalConfig = try Data(contentsOf: env.configURL)
        // Make the backup destination unwritable: create it as a *file*.
        try Data("blocker".utf8).write(to: env.backupsURL)

        #expect(throws: (any Error).self) { try env.pipeline.apply(sampleSet()) }
        #expect(try Data(contentsOf: env.configURL) == originalConfig)
        #expect(!FileManager.default.fileExists(atPath: env.sidecarURL.path))
    }

    @Test func invalidSetFailsBeforeAnyBackup() throws {
        let env = try makeEnv()
        var bad = MappingSet()
        bad.mappings = [
            KeyMapping(layer: 0, keyCode: "a", tap: .key("b"), hold: nil),
            KeyMapping(layer: 0, keyCode: "a", tap: .key("c"), hold: nil),
        ]
        #expect(throws: MappingSet.ValidationError.duplicateMapping(layer: 0, keyCode: "a")) {
            try env.pipeline.apply(bad)
        }
        #expect(backupCount(env) == 0)
    }

    @Test func freshStateHasNoFlags() throws {
        let env = try makeEnv()
        let state = env.pipeline.loadState()
        #expect(!state.drifted && !state.readOnly && !state.configMissing)
        #expect(state.foreignRules.count == 3)
        #expect(state.mappings == MappingSet())
    }

    @Test func appliedStateStaysClean() throws {
        let env = try makeEnv()
        try env.pipeline.apply(sampleSet())
        let state = env.pipeline.loadState()
        #expect(!state.drifted)
        #expect(state.mappings == sampleSet())
    }

    @Test func handEditedManipulatorsReportDrift() throws {
        let env = try makeEnv()
        try env.pipeline.apply(sampleSet())
        // Simulate a hand-edit to what Karabiner executes.
        var root = try JSONSerialization.jsonObject(with: Data(contentsOf: env.configURL)) as? [String: Any] ?? [:]
        var profiles = root["profiles"] as? [[String: Any]] ?? []
        var profile = profiles[1]
        var complex = profile["complex_modifications"] as? [String: Any] ?? [:]
        var rules = complex["rules"] as? [[String: Any]] ?? []
        var manipulators = rules[0]["manipulators"] as? [[String: Any]] ?? []
        manipulators[0]["to"] = [["key_code": "z"]]
        rules[0]["manipulators"] = manipulators
        complex["rules"] = rules
        profile["complex_modifications"] = complex
        profiles[1] = profile
        root["profiles"] = profiles
        try JSONSerialization.data(withJSONObject: root).write(to: env.configURL)

        #expect(env.pipeline.loadState().drifted)
    }

    @Test func descriptionOnlyEditIsNotDrift() throws {
        // Drift is structural: a stale hash in the description alone (e.g.
        // after an app update changed the encoding) must not alarm the user.
        let env = try makeEnv()
        try env.pipeline.apply(sampleSet())
        var root = try JSONSerialization.jsonObject(with: Data(contentsOf: env.configURL)) as? [String: Any] ?? [:]
        var profiles = root["profiles"] as? [[String: Any]] ?? []
        var profile = profiles[1]
        var complex = profile["complex_modifications"] as? [String: Any] ?? [:]
        var rules = complex["rules"] as? [[String: Any]] ?? []
        rules[0]["description"] = "karabiner-editor: managed mappings (edit with KarabinerEditor, not by hand) [feedfeedfeedfeed]"
        complex["rules"] = rules
        profile["complex_modifications"] = complex
        profiles[1] = profile
        root["profiles"] = profiles
        try JSONSerialization.data(withJSONObject: root).write(to: env.configURL)

        #expect(!env.pipeline.loadState().drifted)
    }

    @Test func sidecarWithoutManagedRuleReportsDrift() throws {
        let env = try makeEnv()
        // Sidecar has mappings but karabiner.json was never written.
        let store = MappingSidecarStore(sidecarURL: env.sidecarURL)
        try store.save(sampleSet())
        #expect(env.pipeline.loadState().drifted)
    }

    @Test func garbageConfigIsReadOnly() throws {
        let env = try makeEnv()
        try Data("not json".utf8).write(to: env.configURL)
        let state = env.pipeline.loadState()
        #expect(state.readOnly)
        #expect(!state.configMissing)
    }

    @Test func missingConfigIsFlagged() throws {
        let env = try makeEnv(config: false)
        let state = env.pipeline.loadState()
        #expect(state.configMissing)
        #expect(!state.readOnly)
    }
}

// MARK: - Empty-set apply (clearing all mappings)

@Suite struct EmptySetApplyTests {
    @Test func applyingEmptySetRemovesManagedRuleAndPreservesForeign() throws {
        let fileManager = FileManager.default
        let dir = fileManager.temporaryDirectory
            .appendingPathComponent("karabiner-editor-tests-\(UUID().uuidString)")
        try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        let configURL = dir.appendingPathComponent("karabiner.json")
        let fixture = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/karabiner-foreign.json")
        try fileManager.copyItem(at: fixture, to: configURL)
        let pipeline = ApplyPipeline(
            configStore: KarabinerConfigStore(configURL: configURL),
            sidecar: MappingSidecarStore(sidecarURL: dir.appendingPathComponent("mappings.json")),
            backup: BackupService(sourceURL: configURL,
                                  backupDirectoryURL: dir.appendingPathComponent("backups"))
        )
        let original = try JSONSerialization.jsonObject(with: Data(contentsOf: configURL)) as? [String: Any]

        var set = MappingSet()
        set.upsert(KeyMapping(layer: 0, keyCode: "f", tap: nil, hold: .modifier([.command])))
        try pipeline.apply(set)
        let store = KarabinerConfigStore(configURL: configURL)
        #expect(try store.currentManagedRuleDescription() != nil)

        try pipeline.apply(MappingSet())
        #expect(try store.currentManagedRuleDescription() == nil)
        // Foreign content is back to the original, node-for-node.
        let final = try JSONSerialization.jsonObject(with: Data(contentsOf: configURL)) as? [String: Any]
        #expect(NSDictionary(dictionary: final ?? [:]) == NSDictionary(dictionary: original ?? [:]))
        // No drift reported afterwards.
        #expect(!pipeline.loadState().drifted)
    }
}

// MARK: - Backup restore (v0.1.3)

@Suite struct RestoreTests {
    struct Env {
        let dir: URL
        let configURL: URL
        let pipeline: ApplyPipeline
    }

    private func makeEnv() throws -> Env {
        let fileManager = FileManager.default
        let dir = fileManager.temporaryDirectory
            .appendingPathComponent("karabiner-editor-tests-\(UUID().uuidString)")
        try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        let configURL = dir.appendingPathComponent("karabiner.json")
        let fixture = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/karabiner-foreign.json")
        try fileManager.copyItem(at: fixture, to: configURL)
        let pipeline = ApplyPipeline(
            configStore: KarabinerConfigStore(configURL: configURL),
            sidecar: MappingSidecarStore(sidecarURL: dir.appendingPathComponent("mappings.json")),
            backup: BackupService(sourceURL: configURL,
                                  backupDirectoryURL: dir.appendingPathComponent("backups"))
        )
        return Env(dir: dir, configURL: configURL, pipeline: pipeline)
    }

    private func setA() -> MappingSet {
        var set = MappingSet()
        set.upsert(KeyMapping(layer: 0, keyCode: "f", tap: nil, hold: .modifier([.command])))
        return set
    }

    @Test func restoreReturnsToPreviousState() throws {
        let env = try makeEnv()
        try env.pipeline.apply(setA())
        let backupsAfterA = Set(env.pipeline.availableBackups())

        var setB = setA()
        setB.upsert(KeyMapping(layer: 0, keyCode: "a", tap: .key("escape"), hold: nil))
        try env.pipeline.apply(setB)
        // The backup taken just before writing B captured state A.
        let aStateBackups = env.pipeline.availableBackups().filter { !backupsAfterA.contains($0) }
        #expect(aStateBackups.count == 1)

        try env.pipeline.restore(fromBackupAt: aStateBackups[0])
        let state = env.pipeline.loadState()
        #expect(state.mappings == setA())
        #expect(!state.drifted && !state.readOnly && !state.configMissing)
        #expect(state.foreignRules.count == 3)
        // Restore backed up the pre-restore (B) state: 3 backups now, none deleted.
        #expect(env.pipeline.availableBackups().count == 3)
    }

    @Test func restoringPreKarabinerEditorBackupClearsMappings() throws {
        let env = try makeEnv()
        try env.pipeline.apply(setA())
        // The only backup so far is the fixture state (no managed rule).
        let fixtureBackup = try #require(env.pipeline.availableBackups().first)

        try env.pipeline.restore(fromBackupAt: fixtureBackup)
        let state = env.pipeline.loadState()
        #expect(state.mappings == MappingSet())
        #expect(!state.drifted)
        #expect(state.foreignRules.count == 3)
        let store = KarabinerConfigStore(configURL: env.configURL)
        #expect(try store.currentManagedRuleDescription() == nil)
    }

    @Test func restoreRecoversUnparseableConfig() throws {
        let env = try makeEnv()
        try env.pipeline.apply(setA())
        var setB = setA()
        setB.upsert(KeyMapping(layer: 0, keyCode: "a", tap: .key("escape"), hold: nil))
        let backupsAfterA = Set(env.pipeline.availableBackups())
        try env.pipeline.apply(setB)
        let aStateBackup = try #require(
            env.pipeline.availableBackups().first { !backupsAfterA.contains($0) })

        // Config gets corrupted by some other tool.
        try Data("garbage {{{".utf8).write(to: env.configURL)
        #expect(env.pipeline.loadState().readOnly)

        try env.pipeline.restore(fromBackupAt: aStateBackup)
        let state = env.pipeline.loadState()
        #expect(!state.readOnly)
        #expect(state.mappings == setA())
        #expect(state.foreignRules.count == 3)
    }

    @Test func restoreFromGarbageBackupThrowsAndChangesNothing() throws {
        let env = try makeEnv()
        try env.pipeline.apply(setA())
        let garbageBackup = env.dir.appendingPathComponent("bad-backup.json")
        try Data("nope".utf8).write(to: garbageBackup)
        let before = try Data(contentsOf: env.configURL)

        #expect(throws: ConfigStoreError.unparseable) {
            try env.pipeline.restore(fromBackupAt: garbageBackup)
        }
        #expect(try Data(contentsOf: env.configURL) == before)
    }
}
