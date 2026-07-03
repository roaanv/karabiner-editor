// Inverse of KarabinerRuleGenerator: rebuilds a MappingSet from a managed rule
// found in a karabiner.json tree. Used by backup restore, where the sidecar
// must be re-derived from the restored file. Only shapes the generator emits
// are recognized; anything else is skipped (hand-edits are unsupported).
//
// Normalizations (semantics identical, representation canonicalized):
// - a tap that outputs the key itself becomes tap = nil (generator default)
// - a single-event action whose key_code is a modifier becomes .modifier
import Foundation

enum KarabinerRuleParser {
    /// Resolves an application display name from a bundle id (the generated
    /// shell command only carries the bundle id). Defaults to the id itself.
    typealias AppNameResolver = (String) -> String

    /// Parses the managed rule of the selected profile; empty set if absent.
    static func mappingSet(inConfigRoot root: [String: Any],
                           appName: AppNameResolver = { $0 }) -> MappingSet {
        guard let profiles = root["profiles"] as? [[String: Any]], !profiles.isEmpty else {
            return MappingSet()
        }
        let selected = profiles.first { $0["selected"] as? Bool == true } ?? profiles[0]
        let rules = (selected["complex_modifications"] as? [String: Any])?["rules"] as? [[String: Any]] ?? []
        guard let managed = rules.first(where: KarabinerRuleGenerator.isManagedRule),
              let manipulators = managed["manipulators"] as? [[String: Any]] else {
            return MappingSet()
        }
        return mappingSet(fromManipulators: manipulators, appName: appName)
    }

    static func mappingSet(fromManipulators manipulators: [[String: Any]],
                           appName: AppNameResolver = { $0 }) -> MappingSet {
        var set = MappingSet()
        for manipulator in manipulators {
            if let mapping = mapping(from: manipulator, appName: appName) {
                set.upsert(mapping)
            }
        }
        return set
    }

    // MARK: - Internals

    private static func mapping(from m: [String: Any],
                                appName: AppNameResolver) -> KeyMapping? {
        guard m["type"] as? String == "basic",
              let from = m["from"] as? [String: Any],
              let keyCode = from["key_code"] as? String else { return nil }

        let fromModifiers = ((from["modifiers"] as? [String: Any])?["mandatory"] as? [String])?
            .compactMap(Modifier.init(rawValue:)) ?? []

        var layer = 0
        if let conditions = m["conditions"] as? [[String: Any]],
           let condition = conditions.first(where: {
               $0["type"] as? String == "variable_if"
                   && $0["name"] as? String == KarabinerRuleGenerator.layerVariable
           }),
           let value = condition["value"] as? Int {
            layer = value // 0 on trigger guards, n on layer keys
        }

        var tap: KeyAction?
        var hold: KeyAction?

        if let held = m["to_if_held_down"] as? [[String: Any]],
           let setVariable = held.first?["set_variable"] as? [String: Any],
           setVariable["name"] as? String == KarabinerRuleGenerator.layerVariable,
           let target = setVariable["value"] as? Int, target > 0 {
            // Chord-friendly modifier trigger: `to` is the key's own
            // pass-through, so there is no tap action to recover.
            layer = 0
            hold = .layer(target)
            tap = nil
        } else if let to = m["to"] as? [[String: Any]],
           let setVariable = to.first?["set_variable"] as? [String: Any],
           setVariable["name"] as? String == KarabinerRuleGenerator.layerVariable,
           let target = setVariable["value"] as? Int, target > 0 {
            // Classic layer trigger.
            layer = 0
            hold = .layer(target)
            tap = action(fromEvents: m["to_if_alone"] as? [[String: Any]] ?? [], appName: appName)
        } else if let held = m["to_if_held_down"] as? [[String: Any]] {
            hold = action(fromEvents: held, appName: appName)
            tap = action(fromEvents: m["to_if_alone"] as? [[String: Any]] ?? [], appName: appName)
        } else if let to = m["to"] as? [[String: Any]] {
            tap = action(fromEvents: to, appName: appName)
        }

        // Generator default for hold-only mappings: tap falls back to the key
        // itself. Canonicalize that back to nil.
        if hold != nil, tap == .key(keyCode) { tap = nil }

        guard tap != nil || hold != nil else { return nil }
        return KeyMapping(layer: layer, keyCode: keyCode,
                          fromModifiers: fromModifiers, tap: tap, hold: hold)
    }

    private static func action(fromEvents events: [[String: Any]],
                               appName: AppNameResolver) -> KeyAction? {
        guard !events.isEmpty else { return nil }

        if events.count == 1, let shell = events[0]["shell_command"] as? String {
            guard let bundleID = bundleID(fromOpenCommand: shell) else { return nil }
            return .application(bundleID: bundleID, name: appName(bundleID))
        }

        if events.count == 1, let key = events[0]["key_code"] as? String {
            if let outputModifiers = events[0]["modifiers"] as? [String] {
                return .shortcut(key, outputModifiers.compactMap(Modifier.init(rawValue:)))
            }
            if let modifier = Modifier(rawValue: key) {
                return .modifier([modifier])
            }
            return .key(key)
        }

        // Several events, each a bare modifier key: a multi-modifier action.
        let modifiers = events.compactMap {
            ($0["key_code"] as? String).flatMap(Modifier.init(rawValue:))
        }
        if modifiers.count == events.count, !modifiers.isEmpty {
            return .modifier(modifiers)
        }
        return nil
    }

    private static func bundleID(fromOpenCommand shell: String) -> String? {
        let prefix = "open -b '"
        guard shell.hasPrefix(prefix), shell.hasSuffix("'"),
              shell.count > prefix.count + 1 else { return nil }
        return String(shell.dropFirst(prefix.count).dropLast())
    }
}
