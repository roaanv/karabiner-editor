// Round-trip tests for KarabinerConfigStore: managed-rule insertion/replacement
// must preserve all foreign rules and unknown fields node-for-node.
import Foundation
import Testing
@testable import KarabinerEditor

@Suite struct ConfigStoreTests {
    private let fileManager = FileManager.default

    private func fixtureURL() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/karabiner-foreign.json")
    }

    /// Copies the fixture into a fresh temp dir and returns the copy's URL.
    private func makeConfigCopy() throws -> URL {
        let dir = fileManager.temporaryDirectory
            .appendingPathComponent("karabiner-editor-tests-\(UUID().uuidString)")
        try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        let target = dir.appendingPathComponent("karabiner.json")
        try fileManager.copyItem(at: fixtureURL(), to: target)
        return target
    }

    private func parse(_ url: URL) throws -> [String: Any] {
        try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any] ?? [:]
    }

    private func selectedRules(of root: [String: Any]) -> [[String: Any]] {
        let profiles = root["profiles"] as? [[String: Any]] ?? []
        let selected = profiles.first { $0["selected"] as? Bool == true } ?? [:]
        return (selected["complex_modifications"] as? [String: Any])?["rules"] as? [[String: Any]] ?? []
    }

    private func sampleManagedRule() -> [String: Any] {
        var set = MappingSet()
        set.upsert(KeyMapping(layer: 0, keyCode: "a", tap: .key("a"), hold: .modifier([.shift])))
        return KarabinerRuleGenerator.managedRule(for: set)
    }

    @Test func loadReturnsForeignRulesInOrder() throws {
        let store = KarabinerConfigStore(configURL: try makeConfigCopy())
        let foreign = try store.load()
        #expect(foreign.map(\.description) == [
            "space+hjkl → arrow keys",
            "exotic rule with delayed action",
            "third rule",
        ])
    }

    @Test func loadExcludesManagedRule() throws {
        let url = try makeConfigCopy()
        let store = KarabinerConfigStore(configURL: url)
        try store.write(managedRule: sampleManagedRule())
        let foreign = try store.load()
        #expect(foreign.count == 3)
        #expect(!foreign.contains { $0.description.hasPrefix("karabiner-editor:") })
        #expect(try store.currentManagedRuleDescription()?.hasPrefix("karabiner-editor:") == true)
    }

    @Test func writePreservesForeignContentNodeForNode() throws {
        let url = try makeConfigCopy()
        let original = try parse(url)
        let store = KarabinerConfigStore(configURL: url)
        try store.write(managedRule: sampleManagedRule())

        let written = try parse(url)
        let rules = selectedRules(of: written)
        #expect(KarabinerRuleGenerator.isManagedRule(rules[0]))
        // Foreign rules follow, unchanged, in original order.
        let originalRules = selectedRules(of: original)
        #expect(NSArray(array: Array(rules.dropFirst())) == NSArray(array: originalRules))
        // Unknown top-level key survives.
        #expect(NSDictionary(dictionary: written["x_custom"] as? [String: Any] ?? [:])
            == NSDictionary(dictionary: original["x_custom"] as? [String: Any] ?? [:]))
        // Unselected profile untouched.
        let originalOther = (original["profiles"] as? [[String: Any]])?[0] ?? [:]
        let writtenOther = (written["profiles"] as? [[String: Any]])?[0] ?? [:]
        #expect(NSDictionary(dictionary: writtenOther) == NSDictionary(dictionary: originalOther))
        // Sibling keys of complex_modifications survive (parameters).
        let writtenSelected = (written["profiles"] as? [[String: Any]])?[1] ?? [:]
        let parameters = (writtenSelected["complex_modifications"] as? [String: Any])?["parameters"] as? [String: Any]
        #expect(parameters?["basic.to_if_alone_timeout_milliseconds"] as? Int == 1000)
    }

    @Test func writeReplacesLegacyManagedRule() throws {
        let url = try makeConfigCopy()
        var root = try parse(url)
        var profiles = root["profiles"] as? [[String: Any]] ?? []
        var selected = profiles[1]
        var complex = selected["complex_modifications"] as? [String: Any] ?? [:]
        var rules = complex["rules"] as? [[String: Any]] ?? []
        rules.insert([
            "description": "kara" + "-rope: managed mappings (edit with " + "Kara" + "Rope, not by hand) [legacy]",
            "manipulators": [],
        ], at: 0)
        complex["rules"] = rules
        selected["complex_modifications"] = complex
        profiles[1] = selected
        root["profiles"] = profiles
        try JSONSerialization.data(withJSONObject: root).write(to: url)

        let store = KarabinerConfigStore(configURL: url)
        try store.write(managedRule: sampleManagedRule())

        let writtenRules = selectedRules(of: try parse(url))
        #expect(writtenRules.filter(KarabinerRuleGenerator.isManagedRule).count == 1)
        #expect((writtenRules[0]["description"] as? String)?.hasPrefix("karabiner-editor:") == true)
    }

    @Test func writeTwiceReplacesNotDuplicates() throws {
        let url = try makeConfigCopy()
        let store = KarabinerConfigStore(configURL: url)
        try store.write(managedRule: sampleManagedRule())
        try store.write(managedRule: sampleManagedRule())
        let rules = selectedRules(of: try parse(url))
        #expect(rules.filter(KarabinerRuleGenerator.isManagedRule).count == 1)
        #expect(rules.count == 4)
    }

    @Test func writeCreatesComplexModificationsWhenAbsent() throws {
        let url = try makeConfigCopy()
        var root = try parse(url)
        var profiles = root["profiles"] as? [[String: Any]] ?? []
        profiles[1]["complex_modifications"] = nil
        root["profiles"] = profiles
        try JSONSerialization.data(withJSONObject: root).write(to: url)

        let store = KarabinerConfigStore(configURL: url)
        try store.write(managedRule: sampleManagedRule())
        let written = try parse(url)
        let rules = selectedRules(of: written)
        #expect(rules.count == 1)
        #expect(KarabinerRuleGenerator.isManagedRule(rules[0]))
        // Sibling keys of the profile untouched.
        let selected = (written["profiles"] as? [[String: Any]])?[1] ?? [:]
        #expect(selected["devices"] != nil)
        #expect(selected["fn_function_keys"] != nil)
    }

    @Test func unparseableFileNeverGetsWritten() throws {
        let url = try makeConfigCopy()
        let garbage = Data("not json {{{".utf8)
        try garbage.write(to: url)
        let store = KarabinerConfigStore(configURL: url)
        #expect(throws: ConfigStoreError.unparseable) { try store.load() }
        #expect(throws: ConfigStoreError.unparseable) {
            try store.write(managedRule: sampleManagedRule())
        }
        #expect(try Data(contentsOf: url) == garbage)
    }

    @Test func missingFileThrowsMissing() throws {
        let url = try makeConfigCopy().deletingLastPathComponent()
            .appendingPathComponent("nonexistent.json")
        let store = KarabinerConfigStore(configURL: url)
        #expect(throws: ConfigStoreError.missing) { try store.load() }
    }

    @Test func noProfilesThrows() throws {
        let url = try makeConfigCopy()
        try JSONSerialization.data(withJSONObject: ["profiles": []]).write(to: url)
        let store = KarabinerConfigStore(configURL: url)
        #expect(throws: ConfigStoreError.noProfiles) { try store.load() }
        #expect(throws: ConfigStoreError.noProfiles) {
            try store.write(managedRule: sampleManagedRule())
        }
    }

    @Test func atomicWriteLeavesNoTempFiles() throws {
        let url = try makeConfigCopy()
        let store = KarabinerConfigStore(configURL: url)
        try store.write(managedRule: sampleManagedRule())
        let siblings = try fileManager.contentsOfDirectory(atPath: url.deletingLastPathComponent().path)
        #expect(!siblings.contains { $0.hasSuffix(".tmp") })
    }
}
