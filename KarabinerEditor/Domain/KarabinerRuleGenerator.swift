// Deterministic translation of a MappingSet into the single Karabiner-Elements
// rule Karabiner Editor manages. Pure functions over JSON trees ([String: Any]) so the
// output can be spliced into karabiner.json without typed re-serialization.
//
// Manipulator order matters (Karabiner is first-match-wins): layer-conditioned
// manipulators come first (layers 5 → 1), then base-layer mappings, then layer
// triggers last, each group sorted by key code for stable output.
import Foundation

enum KarabinerRuleGenerator {
    static let descriptionPrefix = "karabiner-editor:"
    static let legacyDescriptionPrefix = "kara" + "-rope:"
    static let layerVariable = "karabiner_editor_layer"

    static func managedRule(for set: MappingSet) -> [String: Any] {
        [
            "description": "\(descriptionPrefix) managed mappings (edit with Karabiner Editor, not by hand) [\(set.contentHash)]",
            "manipulators": orderedMappings(set).map(manipulator(for:)),
        ]
    }

    static func isManagedRule(_ rule: [String: Any]) -> Bool {
        guard let description = rule["description"] as? String else { return false }
        return description.hasPrefix(descriptionPrefix) || description.hasPrefix(legacyDescriptionPrefix)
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
            if modifierKeyCodes.contains(mapping.keyCode), mapping.tap == nil {
                // Chord-friendly trigger for modifier keys: the key posts its
                // normal modifier immediately, so quick chords (⌘A, ⌘←) work
                // untouched. Holding it alone past Karabiner's held-down
                // threshold releases the modifier (Karabiner sends `to`'s
                // key_up before to_if_held_down) and enters the layer until
                // key-up. An explicit tap action opts out into the classic
                // idiom below, which sacrifices chording.
                m["to"] = [["key_code": mapping.keyCode]]
                m["to_if_held_down"] = [setVariable(to: target)]
            } else {
                // Classic trigger: hold sets the shared variable immediately,
                // tap falls back to the key itself (or the explicit tap).
                m["to"] = [setVariable(to: target)]
                m["to_if_alone"] = events(for: mapping.tap ?? .key(mapping.keyCode))
            }
            // Release clears the layer; guarded so a trigger can't fire while
            // another layer is active.
            m["to_after_key_up"] = [setVariable(to: 0)]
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

    /// Key codes that act as modifiers: layer triggers on these must keep the
    /// key usable as a modifier for quick chords.
    static let modifierKeyCodes: Set<KeyCode> = [
        "left_shift", "right_shift", "left_control", "right_control",
        "left_option", "right_option", "left_command", "right_command", "fn",
    ]

    private static func setVariable(to value: Int) -> [String: Any] {
        ["set_variable": ["name": layerVariable, "value": value] as [String: Any]]
    }

    private static func layerCondition(equals value: Int) -> [String: Any] {
        ["type": "variable_if", "name": layerVariable, "value": value]
    }
}
