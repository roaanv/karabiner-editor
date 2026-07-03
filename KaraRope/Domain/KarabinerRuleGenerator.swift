// Deterministic translation of a MappingSet into the single Karabiner-Elements
// rule KaraRope manages. Pure functions over JSON trees ([String: Any]) so the
// output can be spliced into karabiner.json without typed re-serialization.
//
// Manipulator order matters (Karabiner is first-match-wins): layer-conditioned
// manipulators come first (layers 5 → 1), then base-layer mappings, then layer
// triggers last, each group sorted by key code for stable output.
import Foundation

enum KarabinerRuleGenerator {
    static let descriptionPrefix = "kara-rope:"
    static let layerVariable = "kara_rope_layer"

    static func managedRule(for set: MappingSet) -> [String: Any] {
        [
            "description": "\(descriptionPrefix) managed mappings (edit with KaraRope, not by hand) [\(set.contentHash)]",
            "manipulators": orderedMappings(set).map(manipulator(for:)),
        ]
    }

    static func isManagedRule(_ rule: [String: Any]) -> Bool {
        (rule["description"] as? String)?.hasPrefix(descriptionPrefix) ?? false
    }

    // MARK: - Ordering

    private static func orderedMappings(_ set: MappingSet) -> [KeyMapping] {
        let active = set.mappings.filter { !$0.isEmpty }
        func isTrigger(_ m: KeyMapping) -> Bool {
            if case .layer = m.hold { return true }
            return false
        }
        let layerKeys = active.filter { $0.layer > 0 }
            .sorted { $0.layer == $1.layer ? $0.keyCode < $1.keyCode : $0.layer > $1.layer }
        let baseNonTriggers = active.filter { $0.layer == 0 && !isTrigger($0) }
            .sorted { $0.keyCode < $1.keyCode }
        let triggers = active.filter { $0.layer == 0 && isTrigger($0) }
            .sorted { $0.keyCode < $1.keyCode }
        return layerKeys + baseNonTriggers + triggers
    }

    // MARK: - Manipulators

    private static func manipulator(for mapping: KeyMapping) -> [String: Any] {
        var fromModifiers: [String: Any] = ["optional": ["any"]]
        if !mapping.fromModifiers.isEmpty {
            // Mandatory = the combo must be held to match, and Karabiner
            // consumes those modifiers so only the mapped output is emitted.
            fromModifiers["mandatory"] = mapping.fromModifiers.map(\.rawValue)
        }
        var m: [String: Any] = [
            "type": "basic",
            "from": [
                "key_code": mapping.keyCode,
                "modifiers": fromModifiers,
            ] as [String: Any],
        ]

        if case .layer(let target) = mapping.hold {
            // Layer trigger: hold sets the shared variable, release clears it,
            // tap falls back to the key itself. Guarded so a trigger can't fire
            // while another layer is active.
            m["to"] = [setVariable(to: target)]
            m["to_after_key_up"] = [setVariable(to: 0)]
            m["to_if_alone"] = events(for: mapping.tap ?? .key(mapping.keyCode))
            m["conditions"] = [layerCondition(equals: 0)]
            return m
        }

        if mapping.layer > 0 {
            m["conditions"] = [layerCondition(equals: mapping.layer)]
        }

        if let hold = mapping.hold {
            m["to_if_alone"] = events(for: mapping.tap ?? .key(mapping.keyCode))
            m["to_if_held_down"] = events(for: hold)
        } else if let tap = mapping.tap {
            m["to"] = events(for: tap)
        }
        return m
    }

    private static func events(for action: KeyAction) -> [[String: Any]] {
        switch action {
        case .key(let keyCode):
            [["key_code": keyCode]]
        case .modifier(let modifiers):
            modifiers.map { ["key_code": $0.rawValue] }
        case .shortcut(let keyCode, let modifiers):
            [["key_code": keyCode, "modifiers": modifiers.map(\.rawValue)]]
        case .application(let bundleID, _):
            [["shell_command": "open -b '\(bundleID)'"]]
        case .layer:
            // Unreachable: validate() rejects .layer outside hold, and the
            // trigger path above consumes hold-.layer before reaching here.
            []
        }
    }

    private static func setVariable(to value: Int) -> [String: Any] {
        ["set_variable": ["name": layerVariable, "value": value] as [String: Any]]
    }

    private static func layerCondition(equals value: Int) -> [String: Any] {
        ["type": "variable_if", "name": layerVariable, "value": value]
    }
}
