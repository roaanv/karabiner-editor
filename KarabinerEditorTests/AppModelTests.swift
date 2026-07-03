// Unit tests for AppModel: selection, dirty tracking, badges, and the
// apply/revert/regenerate intents over a temp-dir pipeline.
import Foundation
import Testing
@testable import KarabinerEditor

@MainActor
@Suite struct AppModelTests {
    private func makeModel(config: Bool = true) throws -> AppModel {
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
        let pipeline = ApplyPipeline(
            configStore: KarabinerConfigStore(configURL: configURL),
            sidecar: MappingSidecarStore(sidecarURL: dir.appendingPathComponent("mappings.json")),
            backup: BackupService(sourceURL: configURL,
                                  backupDirectoryURL: dir.appendingPathComponent("backups"))
        )
        let model = AppModel(pipeline: pipeline)
        model.loadOnLaunch()
        return model
    }

    @Test func setActionCreatesMappingAndMarksDirty() throws {
        let model = try makeModel()
        #expect(!model.isDirty)
        model.setAction(.key("escape"), phase: .tap, forKey: "a")
        #expect(model.isDirty)
        #expect(model.mapping(for: "a")?.tap == .key("escape"))
    }

    @Test func clearingBothPhasesRemovesMapping() throws {
        let model = try makeModel()
        model.setAction(.key("escape"), phase: .tap, forKey: "a")
        model.setAction(.modifier([.shift]), phase: .hold, forKey: "a")
        model.setAction(nil, phase: .tap, forKey: "a")
        model.setAction(nil, phase: .hold, forKey: "a")
        #expect(model.mapping(for: "a") == nil)
        #expect(!model.isDirty)
    }

    @Test func applySuccessClearsDirtyAndStampsTime() throws {
        let model = try makeModel()
        model.setAction(.modifier([.shift]), phase: .hold, forKey: "a")
        model.apply()
        #expect(model.lastError == nil)
        #expect(!model.isDirty)
        #expect(model.lastAppliedAt != nil)
    }

    @Test func applyInvalidSetSurfacesErrorAndStaysDirty() throws {
        let model = try makeModel()
        // Layer action in the tap phase is rejected by domain validation.
        model.setAction(.layer(1), phase: .tap, forKey: "a")
        model.apply()
        #expect(model.lastError != nil)
        #expect(model.isDirty)
    }

    @Test func revertRestoresSavedMappings() throws {
        let model = try makeModel()
        model.setAction(.key("escape"), phase: .tap, forKey: "a")
        model.revert()
        #expect(!model.isDirty)
        #expect(model.mapping(for: "a") == nil)
    }

    @Test func badgesRenderPerActionKind() throws {
        let model = try makeModel()
        model.setAction(.key("escape"), phase: .tap, forKey: "a")
        model.setAction(.modifier([.shift]), phase: .hold, forKey: "a")
        #expect(model.badge(for: "a") == ("esc", "⇧"))

        model.setAction(.layer(1), phase: .hold, forKey: "spacebar")
        #expect(model.badge(for: "spacebar").hold == "L1")

        model.setAction(.application(bundleID: "com.apple.Safari", name: "Safari"), phase: .tap, forKey: "s")
        #expect(model.badge(for: "s").tap == "Safari")

        model.setAction(.shortcut("b", [.control]), phase: .tap, forKey: "q")
        #expect(model.badge(for: "q").tap == "⌃B")
    }

    @Test func layerSelectionScopesMappings() throws {
        let model = try makeModel()
        model.setAction(.key("up_arrow"), phase: .tap, forKey: "i")   // layer 0
        model.selectedLayer = 1
        #expect(model.mapping(for: "i") == nil)
        model.setAction(.key("down_arrow"), phase: .tap, forKey: "i") // layer 1
        #expect(model.mapping(for: "i")?.tap == .key("down_arrow"))
        model.selectedLayer = 0
        #expect(model.mapping(for: "i")?.tap == .key("up_arrow"))
    }

    @Test func loadOnLaunchPicksUpForeignRules() throws {
        let model = try makeModel()
        #expect(model.foreignRules.count == 3)
        #expect(!model.readOnly && !model.configMissing && !model.drifted)
    }

    @Test func refreshPicksUpExternalConfigEditsAndDropsUnsavedEdits() throws {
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
        let model = AppModel(pipeline: pipeline)
        model.loadOnLaunch()
        #expect(model.foreignRules.count == 3)

        // Simulate another tool adding a rule to karabiner.json.
        var root = try JSONSerialization.jsonObject(with: Data(contentsOf: configURL)) as? [String: Any] ?? [:]
        var profiles = root["profiles"] as? [[String: Any]] ?? []
        var profile = profiles[1]
        var complex = profile["complex_modifications"] as? [String: Any] ?? [:]
        var rules = complex["rules"] as? [[String: Any]] ?? []
        rules.append(["description": "externally added rule", "manipulators": []])
        complex["rules"] = rules
        profile["complex_modifications"] = complex
        profiles[1] = profile
        root["profiles"] = profiles
        try JSONSerialization.data(withJSONObject: root).write(to: configURL)

        // Unsaved in-memory edit; refresh is documented to discard it.
        model.setAction(.key("escape"), phase: .tap, forKey: "a")
        model.loadOnLaunch()
        #expect(model.foreignRules.map(\.description).contains("externally added rule"))
        #expect(model.foreignRules.count == 4)
        #expect(!model.isDirty)
        #expect(model.mapping(for: "a") == nil)
    }

    @Test func missingConfigFlagged() throws {
        let model = try makeModel(config: false)
        #expect(model.configMissing)
    }
}

// MARK: - Editor-supporting helpers (Task 10)

@MainActor
@Suite struct AppModelEditorHelperTests {
    struct StubCatalog: AppCatalog {
        func apps() -> [AppInfo] {
            [AppInfo(bundleID: "com.example.one", name: "One"),
             AppInfo(bundleID: "com.example.two", name: "Two")]
        }
    }

    private func makeModel() throws -> AppModel {
        let fileManager = FileManager.default
        let dir = fileManager.temporaryDirectory
            .appendingPathComponent("karabiner-editor-tests-\(UUID().uuidString)")
        try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        let configURL = dir.appendingPathComponent("karabiner.json")
        let pipeline = ApplyPipeline(
            configStore: KarabinerConfigStore(configURL: configURL),
            sidecar: MappingSidecarStore(sidecarURL: dir.appendingPathComponent("mappings.json")),
            backup: BackupService(sourceURL: configURL,
                                  backupDirectoryURL: dir.appendingPathComponent("backups"))
        )
        return AppModel(pipeline: pipeline, appCatalog: StubCatalog())
    }

    @Test func layerTargetsOnlyForHoldOnBaseLayer() throws {
        let model = try makeModel()
        #expect(model.availableLayerTargets(phase: .hold) == [1, 2, 3, 4, 5])
        #expect(model.availableLayerTargets(phase: .tap) == [])
        model.selectedLayer = 2
        #expect(model.availableLayerTargets(phase: .hold) == [])
    }

    @Test func installedApplicationsComeFromInjectedCatalog() throws {
        let model = try makeModel()
        #expect(model.installedApplications().map(\.name) == ["One", "Two"])
    }
}

// MARK: - From-modifier combos (v0.1.3)

@MainActor
@Suite struct AppModelComboTests {
    private func makeModel() throws -> AppModel {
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
        let model = AppModel(pipeline: pipeline)
        model.loadOnLaunch()
        return model
    }

    @Test func fromModifiersFlow() throws {
        let model = try makeModel()
        // No mapping yet → no-op.
        model.setFromModifiers([.command], forKey: "quote")
        #expect(model.mapping(for: "quote") == nil)

        // cmd+' → ctrl+b, the user's hand-written rule reproduced in-app.
        model.setAction(.shortcut("b", [.control]), phase: .tap, forKey: "quote")
        model.setFromModifiers([.command], forKey: "quote")
        #expect(model.mapping(for: "quote")?.fromModifiers == [.command])
        #expect(model.comboBadge(for: "quote") == "⌘")
        #expect(model.badge(for: "quote").tap == "⌃B")

        // Later action edits keep the combo.
        model.setAction(.key("escape"), phase: .hold, forKey: "quote")
        #expect(model.mapping(for: "quote")?.fromModifiers == [.command])

        // Bare keys have no combo badge.
        model.setAction(.key("escape"), phase: .tap, forKey: "a")
        #expect(model.comboBadge(for: "a") == nil)

        // Applies and validates cleanly end to end.
        model.apply()
        #expect(model.lastError == nil)
        #expect(!model.isDirty)
    }
}
