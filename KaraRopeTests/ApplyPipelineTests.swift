// Tests for ApplyPipeline: ordering guarantees (backup precedes write, sidecar
// follows write) and the LoadedState flags for drift/read-only/missing.
import Foundation
import Testing
@testable import KaraRope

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
            .appendingPathComponent("kara-rope-tests-\(UUID().uuidString)")
        try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        let configURL = dir.appendingPathComponent("karabiner.json")
        if config {
            let fixture = URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent()
                .appendingPathComponent("Fixtures/karabiner-foreign.json")
            try fileManager.copyItem(at: fixture, to: configURL)
        }
        let backupsURL = dir.appendingPathComponent("backups")
        let sidecarURL = dir.appendingPathComponent("kara-rope/mappings.json")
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
        #expect(try configStore.currentManagedRuleDescription()?.hasPrefix("kara-rope:") == true)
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

    @Test func handEditedManagedRuleReportsDrift() throws {
        let env = try makeEnv()
        try env.pipeline.apply(sampleSet())
        // Simulate a hand-edit: rewrite the managed rule with a different hash.
        var root = try JSONSerialization.jsonObject(with: Data(contentsOf: env.configURL)) as? [String: Any] ?? [:]
        var profiles = root["profiles"] as? [[String: Any]] ?? []
        var profile = profiles[1]
        var complex = profile["complex_modifications"] as? [String: Any] ?? [:]
        var rules = complex["rules"] as? [[String: Any]] ?? []
        rules[0]["description"] = "kara-rope: managed mappings (edit with KaraRope, not by hand) [feedfeedfeedfeed]"
        complex["rules"] = rules
        profile["complex_modifications"] = complex
        profiles[1] = profile
        root["profiles"] = profiles
        try JSONSerialization.data(withJSONObject: root).write(to: env.configURL)

        #expect(env.pipeline.loadState().drifted)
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
            .appendingPathComponent("kara-rope-tests-\(UUID().uuidString)")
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
