// Root observable model: holds the in-memory MappingSet being edited, dirty
// state against the last-applied set, selection, and the apply/revert intents.
// Pure Swift over the injected ApplyPipeline so it is fully unit-testable.
import Foundation
import Observation

@MainActor
@Observable
final class AppModel {
    enum Phase {
        case tap, hold
    }

    private let pipeline: ApplyPipeline
    private let appCatalog: any AppCatalog

    private(set) var mappings = MappingSet()
    private(set) var savedMappings = MappingSet()
    private(set) var foreignRules: [ForeignRule] = []
    private(set) var readOnly = false
    private(set) var configMissing = false
    private(set) var drifted = false
    var selectedLayer = 0
    var selectedKey: KeyCode?
    var lastError: String?
    private(set) var lastAppliedAt: Date?

    var isDirty: Bool { mappings != savedMappings }

    init(pipeline: ApplyPipeline, appCatalog: any AppCatalog = SystemAppCatalog()) {
        self.pipeline = pipeline
        self.appCatalog = appCatalog
    }

    func loadOnLaunch() {
        let state = pipeline.loadState()
        mappings = state.mappings
        savedMappings = state.mappings
        foreignRules = state.foreignRules
        readOnly = state.readOnly
        configMissing = state.configMissing
        drifted = state.drifted
    }

    // MARK: - Derived state for views

    /// The mapping for a key on the currently selected layer.
    func mapping(for key: KeyCode) -> KeyMapping? {
        mappings.mapping(layer: selectedLayer, keyCode: key)
    }

    /// Short keycap badge text per phase, nil when unassigned.
    func badge(for key: KeyCode) -> (tap: String?, hold: String?) {
        let mapping = mapping(for: key)
        return (mapping?.tap.map(label(for:)), mapping?.hold.map(label(for:)))
    }

    func label(for action: KeyAction) -> String {
        switch action {
        case .key(let keyCode):
            KeyboardLayout.legend(for: keyCode)
        case .modifier(let modifiers):
            modifiers.map(\.symbol).joined()
        case .layer(let target):
            "L\(target)"
        case .shortcut(let keyCode, let modifiers):
            modifiers.map(\.symbol).joined() + KeyboardLayout.legend(for: keyCode)
        case .application(_, let name):
            name
        }
    }

    /// From-modifier combo of a key's mapping on the selected layer, as keycap
    /// badge text ("⌘", "⌃⌥", …), nil when the mapping is a bare key.
    func comboBadge(for key: KeyCode) -> String? {
        guard let mapping = mapping(for: key), !mapping.fromModifiers.isEmpty else { return nil }
        return mapping.fromModifiers.map(\.symbol).joined()
    }

    /// Layers a hold action may activate: only from the base layer, and only
    /// in the hold phase (spec: no layer chaining, no layer-as-tap).
    func availableLayerTargets(phase: Phase) -> [Int] {
        phase == .hold && selectedLayer == 0 ? Array(1...5) : []
    }

    /// Existing config backups, newest first.
    func availableBackups() -> [URL] {
        pipeline.availableBackups()
    }

    /// Launchable applications for the Application action picker.
    func installedApplications() -> [AppInfo] {
        appCatalog.apps()
    }

    // MARK: - Intents

    /// Assigns (or clears, with nil) one phase of a key on the selected layer.
    /// A mapping with neither phase assigned is removed entirely.
    func setAction(_ action: KeyAction?, phase: Phase, forKey key: KeyCode) {
        var mapping = mappings.mapping(layer: selectedLayer, keyCode: key)
            ?? KeyMapping(layer: selectedLayer, keyCode: key, tap: nil, hold: nil)
        switch phase {
        case .tap: mapping.tap = action
        case .hold: mapping.hold = action
        }
        if mapping.isEmpty {
            mappings.remove(layer: selectedLayer, keyCode: key)
        } else {
            mappings.upsert(mapping)
        }
    }

    /// Sets the from-modifier combo on a key's existing mapping (both phases
    /// share it). No-op when the key has no mapping yet — the editor re-sends
    /// the combo right after the first action is assigned.
    func setFromModifiers(_ modifiers: [Modifier], forKey key: KeyCode) {
        guard var mapping = mappings.mapping(layer: selectedLayer, keyCode: key) else { return }
        mapping.fromModifiers = modifiers
        mappings.upsert(mapping)
    }

    /// Restores karabiner.json from a backup and reloads all state.
    func restore(fromBackupAt url: URL) {
        do {
            try pipeline.restore(fromBackupAt: url)
            loadOnLaunch()
            lastAppliedAt = Date()
        } catch {
            lastError = String(describing: error)
        }
    }

    func apply() {
        persist(mappings)
    }

    /// Rewrites karabiner.json from the last-applied set, clearing drift.
    func regenerateFromSidecar() {
        persist(savedMappings)
    }

    func revert() {
        mappings = savedMappings
    }

    private func persist(_ set: MappingSet) {
        do {
            try pipeline.apply(set)
            savedMappings = set
            lastAppliedAt = Date()
            drifted = false
        } catch {
            lastError = String(describing: error)
        }
    }
}
