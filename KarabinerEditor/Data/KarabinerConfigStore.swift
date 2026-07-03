// Reads and writes karabiner.json as a generic JSON tree so hand-written
// ("foreign") rules and unknown fields round-trip node-for-node. The store
// only ever touches the one managed rule (matched by description prefix) in
// the selected profile; everything else is preserved verbatim.
import Foundation

/// A hand-written Karabiner rule the app displays read-only and never edits.
struct ForeignRule: Equatable, Identifiable, Sendable {
    var id: Int              // index within the profile's rules array
    var description: String
}

enum ConfigStoreError: Error, Equatable {
    case missing
    case unparseable
    case noProfiles
}

final class KarabinerConfigStore: Sendable {
    private let configURL: URL

    init(configURL: URL) {
        self.configURL = configURL
    }

    /// Foreign (non-managed) rules of the selected profile, in file order.
    func load() throws -> [ForeignRule] {
        let profile = try selectedProfile(in: try readRoot())
        return rules(of: profile).enumerated().compactMap { index, rule in
            guard !KarabinerRuleGenerator.isManagedRule(rule) else { return nil }
            return ForeignRule(id: index, description: rule["description"] as? String ?? "(unnamed rule)")
        }
    }

    /// Description of the managed rule currently in the file, for drift checks.
    func currentManagedRuleDescription() throws -> String? {
        let profile = try selectedProfile(in: try readRoot())
        return rules(of: profile)
            .first(where: KarabinerRuleGenerator.isManagedRule)?["description"] as? String
    }

    /// The managed rule's manipulators as currently in the file, nil when the
    /// rule is absent. Drift is judged on these (the part Karabiner executes),
    /// not on the description hash, so encoding changes can't false-alarm.
    func currentManagedRuleManipulators() throws -> [[String: Any]]? {
        let profile = try selectedProfile(in: try readRoot())
        guard let managed = rules(of: profile).first(where: KarabinerRuleGenerator.isManagedRule) else {
            return nil
        }
        return managed["manipulators"] as? [[String: Any]] ?? []
    }

    /// Re-reads the file, replaces/inserts the managed rule at index 0 of the
    /// selected profile's rules (creating complex_modifications if absent) and
    /// writes atomically. Throws without writing on any read/parse failure.
    func write(managedRule: [String: Any]) throws {
        var root = try readRoot()
        guard var profiles = root["profiles"] as? [[String: Any]], !profiles.isEmpty else {
            throw ConfigStoreError.noProfiles
        }
        let index = selectedIndex(in: profiles)
        var profile = profiles[index]
        var complex = profile["complex_modifications"] as? [String: Any] ?? [:]
        var ruleList = complex["rules"] as? [[String: Any]] ?? []
        ruleList.removeAll(where: KarabinerRuleGenerator.isManagedRule)
        ruleList.insert(managedRule, at: 0)
        complex["rules"] = ruleList
        profile["complex_modifications"] = complex
        profiles[index] = profile
        root["profiles"] = profiles

        let data = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])
        try writeAtomically(data)
    }

    /// Replaces the entire file with the given JSON tree (restore path). Does
    /// not read the current file first, so it also recovers configs that are
    /// unparseable or missing.
    func writeWholeConfig(_ root: [String: Any]) throws {
        guard let profiles = root["profiles"] as? [[String: Any]], !profiles.isEmpty else {
            throw ConfigStoreError.noProfiles
        }
        let data = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])
        try writeAtomically(data)
    }

    /// Removes the managed rule (if present), leaving the config as if Karabiner Editor
    /// had never written to it. Foreign content is preserved node-for-node.
    func removeManagedRule() throws {
        var root = try readRoot()
        guard var profiles = root["profiles"] as? [[String: Any]], !profiles.isEmpty else {
            throw ConfigStoreError.noProfiles
        }
        let index = selectedIndex(in: profiles)
        var profile = profiles[index]
        guard var complex = profile["complex_modifications"] as? [String: Any],
              var ruleList = complex["rules"] as? [[String: Any]],
              ruleList.contains(where: KarabinerRuleGenerator.isManagedRule) else {
            return // nothing to remove
        }
        ruleList.removeAll(where: KarabinerRuleGenerator.isManagedRule)
        complex["rules"] = ruleList
        profile["complex_modifications"] = complex
        profiles[index] = profile
        root["profiles"] = profiles

        let data = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])
        try writeAtomically(data)
    }

    // MARK: - Internals

    private func readRoot() throws -> [String: Any] {
        guard FileManager.default.fileExists(atPath: configURL.path) else {
            throw ConfigStoreError.missing
        }
        guard let data = try? Data(contentsOf: configURL),
              let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw ConfigStoreError.unparseable
        }
        return root
    }

    private func selectedIndex(in profiles: [[String: Any]]) -> Int {
        profiles.firstIndex { $0["selected"] as? Bool == true } ?? 0
    }

    private func selectedProfile(in root: [String: Any]) throws -> [String: Any] {
        guard let profiles = root["profiles"] as? [[String: Any]], !profiles.isEmpty else {
            throw ConfigStoreError.noProfiles
        }
        return profiles[selectedIndex(in: profiles)]
    }

    private func rules(of profile: [String: Any]) -> [[String: Any]] {
        (profile["complex_modifications"] as? [String: Any])?["rules"] as? [[String: Any]] ?? []
    }

    private func writeAtomically(_ data: Data) throws {
        let fileManager = FileManager.default
        let directory = configURL.deletingLastPathComponent()
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        let tempURL = directory.appendingPathComponent(".karabiner-editor-\(UUID().uuidString).tmp")
        try data.write(to: tempURL)
        do {
            if fileManager.fileExists(atPath: configURL.path) {
                _ = try fileManager.replaceItemAt(configURL, withItemAt: tempURL)
            } else {
                try fileManager.moveItem(at: tempURL, to: configURL)
            }
        } catch {
            try? fileManager.removeItem(at: tempURL)
            throw error
        }
    }
}
