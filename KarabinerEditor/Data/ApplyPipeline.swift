// Orchestrates a safe Apply: validate → back up karabiner.json → write the
// regenerated managed rule → persist the sidecar. Any failure aborts the rest,
// and the sidecar is only saved after the config write succeeded. Also owns
// restore-from-backup, which re-derives the sidecar from the restored file.
import AppKit
import Foundation

/// Everything the UI needs to know after loading, with errors folded into
/// flags so launch never throws.
struct LoadedState: Sendable {
    var mappings = MappingSet()
    var foreignRules: [ForeignRule] = []
    var drifted = false        // managed rule in file ≠ generator output for sidecar set
    var readOnly = false       // config exists but could not be parsed
    var configMissing = false  // Karabiner not installed / no config file
}

final class ApplyPipeline: Sendable {
    private let configStore: KarabinerConfigStore
    private let sidecar: MappingSidecarStore
    private let backup: BackupService

    init(configStore: KarabinerConfigStore, sidecar: MappingSidecarStore, backup: BackupService) {
        self.configStore = configStore
        self.sidecar = sidecar
        self.backup = backup
    }

    func loadState() -> LoadedState {
        var state = LoadedState()
        state.mappings = (try? sidecar.load()) ?? MappingSet()
        do {
            state.foreignRules = try configStore.load()
            // Drift is structural: what Karabiner is executing (the file's
            // manipulators) vs what the app would generate from the sidecar.
            let actual = try configStore.currentManagedRuleManipulators()
            if let actual {
                let expected = KarabinerRuleGenerator.managedRule(for: state.mappings)["manipulators"] as? [[String: Any]] ?? []
                state.drifted = NSArray(array: actual) != NSArray(array: expected)
            } else {
                state.drifted = !state.mappings.mappings.isEmpty
            }
        } catch ConfigStoreError.missing {
            state.configMissing = true
        } catch {
            state.readOnly = true
        }
        return state
    }

    /// Existing config backups, newest first.
    func availableBackups() -> [URL] {
        backup.listBackups()
    }

    /// Restores karabiner.json from a backup file: the current config is
    /// backed up first (when present), the backup's content replaces the file
    /// wholesale (recovering even unparseable configs), the managed rule is
    /// regenerated from the parsed backup so file and sidecar can never
    /// disagree, and the sidecar is re-derived from it.
    func restore(fromBackupAt backupURL: URL) throws {
        let data = try Data(contentsOf: backupURL)
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw ConfigStoreError.unparseable
        }
        let restored = KarabinerRuleParser.mappingSet(inConfigRoot: root, appName: Self.applicationDisplayName)
        try backup.backUpIfSourceExists()
        try configStore.writeWholeConfig(root)
        if restored.mappings.filter({ !$0.isEmpty }).isEmpty {
            try configStore.removeManagedRule()
        } else {
            try configStore.write(managedRule: KarabinerRuleGenerator.managedRule(for: restored))
        }
        try sidecar.save(restored)
    }

    /// The generated shell command only stores the bundle id; look the display
    /// name back up for the restored sidecar (falls back to the bundle id).
    private static func applicationDisplayName(bundleID: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID),
              let bundle = Bundle(url: url) else { return bundleID }
        return (bundle.localizedInfoDictionary?["CFBundleDisplayName"]
            ?? bundle.infoDictionary?["CFBundleDisplayName"]
            ?? bundle.infoDictionary?["CFBundleName"]) as? String
            ?? url.deletingPathExtension().lastPathComponent
    }

    func apply(_ set: MappingSet) throws {
        try set.validate()
        try backup.backUp()
        if set.mappings.allSatisfy(\.isEmpty) {
            // Nothing mapped: leave karabiner.json as if Karabiner Editor never wrote
            // to it, rather than an empty managed rule.
            try configStore.removeManagedRule()
        } else {
            try configStore.write(managedRule: KarabinerRuleGenerator.managedRule(for: set))
        }
        try sidecar.save(set)
    }
}
