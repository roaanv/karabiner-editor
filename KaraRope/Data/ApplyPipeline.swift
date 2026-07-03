// Orchestrates a safe Apply: validate → back up karabiner.json → write the
// regenerated managed rule → persist the sidecar. Any failure aborts the rest,
// and the sidecar is only saved after the config write succeeded.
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
            let expected = KarabinerRuleGenerator.managedRule(for: state.mappings)["description"] as? String
            let actual = try configStore.currentManagedRuleDescription()
            // Drift: file has a managed rule that doesn't match the sidecar,
            // or the sidecar has mappings but the file has no managed rule.
            if let actual {
                state.drifted = actual != expected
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

    func apply(_ set: MappingSet) throws {
        try set.validate()
        try backup.backUp()
        if set.mappings.allSatisfy(\.isEmpty) {
            // Nothing mapped: leave karabiner.json as if KaraRope never wrote
            // to it, rather than an empty managed rule.
            try configStore.removeManagedRule()
        } else {
            try configStore.write(managedRule: KarabinerRuleGenerator.managedRule(for: set))
        }
        try sidecar.save(set)
    }
}
