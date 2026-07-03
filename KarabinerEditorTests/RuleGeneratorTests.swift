// Golden tests for KarabinerRuleGenerator: every idiom from the design spec's
// "Karabiner translation" section, plus manipulator ordering and the managed
// rule description contract.
import Foundation
import Testing
@testable import KarabinerEditor

@Suite struct RuleGeneratorTests {
    private func manipulators(for mappings: [KeyMapping]) -> [[String: Any]] {
        var set = MappingSet()
        mappings.forEach { set.upsert($0) }
        let rule = KarabinerRuleGenerator.managedRule(for: set)
        return rule["manipulators"] as? [[String: Any]] ?? []
    }

    @Test func tapOnlyKey() throws {
        let all = manipulators(for: [KeyMapping(layer: 0, keyCode: "a", tap: .key("escape"), hold: nil)])
        let m = try #require(all.first)
        #expect(all.count == 1)
        #expect(m["type"] as? String == "basic")
        let from = try #require(m["from"] as? [String: Any])
        #expect(from["key_code"] as? String == "a")
        let optional = (from["modifiers"] as? [String: Any])?["optional"] as? [String]
        #expect(optional == ["any"])
        let to = try #require(m["to"] as? [[String: Any]])
        #expect(to.count == 1)
        #expect(to[0]["key_code"] as? String == "escape")
        #expect(m["conditions"] == nil)
    }

    @Test func tapHoldModifier() throws {
        let all = manipulators(for: [KeyMapping(layer: 0, keyCode: "a", tap: .key("a"), hold: .modifier([.shift]))])
        let m = try #require(all.first)
        let alone = try #require(m["to_if_alone"] as? [[String: Any]])
        #expect(alone[0]["key_code"] as? String == "a")
        let held = try #require(m["to_if_held_down"] as? [[String: Any]])
        #expect(held.count == 1)
        #expect(held[0]["key_code"] as? String == "left_shift")
        #expect(m["parameters"] == nil)
    }

    @Test func multiModifierHoldEmitsOneEventPerModifier() throws {
        let all = manipulators(for: [KeyMapping(layer: 0, keyCode: "f", tap: nil, hold: .modifier([.command, .option]))])
        let m = try #require(all.first)
        let held = try #require(m["to_if_held_down"] as? [[String: Any]])
        #expect(held.map { $0["key_code"] as? String } == ["left_command", "left_option"])
        // No explicit tap: the key taps as itself.
        let alone = try #require(m["to_if_alone"] as? [[String: Any]])
        #expect(alone[0]["key_code"] as? String == "f")
    }

    @Test func layerTrigger() throws {
        let all = manipulators(for: [KeyMapping(layer: 0, keyCode: "spacebar", tap: .key("spacebar"), hold: .layer(1))])
        let m = try #require(all.first)
        let to = try #require(m["to"] as? [[String: Any]])
        let setVar = try #require(to[0]["set_variable"] as? [String: Any])
        #expect(setVar["name"] as? String == "karabiner_editor_layer")
        #expect(setVar["value"] as? Int == 1)
        let up = try #require(m["to_after_key_up"] as? [[String: Any]])
        let clearVar = try #require(up[0]["set_variable"] as? [String: Any])
        #expect(clearVar["value"] as? Int == 0)
        let alone = try #require(m["to_if_alone"] as? [[String: Any]])
        #expect(alone[0]["key_code"] as? String == "spacebar")
        let conditions = try #require(m["conditions"] as? [[String: Any]])
        #expect(conditions[0]["type"] as? String == "variable_if")
        #expect(conditions[0]["name"] as? String == "karabiner_editor_layer")
        #expect(conditions[0]["value"] as? Int == 0)
    }

    @Test func layerTriggerWithoutTapDefaultsToSelf() throws {
        let all = manipulators(for: [KeyMapping(layer: 0, keyCode: "caps_lock", tap: nil, hold: .layer(2))])
        let m = try #require(all.first)
        let alone = try #require(m["to_if_alone"] as? [[String: Any]])
        #expect(alone[0]["key_code"] as? String == "caps_lock")
    }

    @Test func layerKey() throws {
        let all = manipulators(for: [KeyMapping(layer: 1, keyCode: "i", tap: .key("up_arrow"), hold: nil)])
        let m = try #require(all.first)
        let conditions = try #require(m["conditions"] as? [[String: Any]])
        #expect(conditions[0]["type"] as? String == "variable_if")
        #expect(conditions[0]["value"] as? Int == 1)
        let to = try #require(m["to"] as? [[String: Any]])
        #expect(to[0]["key_code"] as? String == "up_arrow")
    }

    @Test func shortcutAction() throws {
        let all = manipulators(for: [KeyMapping(layer: 0, keyCode: "q", tap: .shortcut("b", [.control]), hold: nil)])
        let m = try #require(all.first)
        let to = try #require(m["to"] as? [[String: Any]])
        #expect(to[0]["key_code"] as? String == "b")
        #expect(to[0]["modifiers"] as? [String] == ["left_control"])
    }

    @Test func applicationAction() throws {
        let all = manipulators(for: [KeyMapping(layer: 1, keyCode: "s", tap: .application(bundleID: "com.apple.Safari", name: "Safari"), hold: nil)])
        let m = try #require(all.first)
        let to = try #require(m["to"] as? [[String: Any]])
        #expect(to[0]["shell_command"] as? String == "open -b 'com.apple.Safari'")
    }

    @Test func manipulatorOrdering() throws {
        let all = manipulators(for: [
            KeyMapping(layer: 0, keyCode: "spacebar", tap: nil, hold: .layer(1)),   // trigger → last
            KeyMapping(layer: 0, keyCode: "a", tap: .key("escape"), hold: nil),     // base non-trigger → third
            KeyMapping(layer: 1, keyCode: "j", tap: .key("left_arrow"), hold: nil), // layer 1 → second
            KeyMapping(layer: 2, keyCode: "k", tap: .key("down_arrow"), hold: nil), // layer 2 → first
        ])
        let fromKeys = all.map { ($0["from"] as? [String: Any])?["key_code"] as? String }
        #expect(fromKeys == ["k", "j", "a", "spacebar"])
    }

    @Test func descriptionContract() {
        var set = MappingSet()
        set.upsert(KeyMapping(layer: 0, keyCode: "a", tap: .key("b"), hold: nil))
        let rule = KarabinerRuleGenerator.managedRule(for: set)
        let description = rule["description"] as? String ?? ""
        #expect(description.hasPrefix("karabiner-editor:"))
        #expect(description.hasSuffix("[\(set.contentHash)]"))
        #expect(KarabinerRuleGenerator.isManagedRule(rule))
        #expect(!KarabinerRuleGenerator.isManagedRule(["description": "space+hjkl → arrow keys"]))
    }

    @Test func emptyMappingsAreSkipped() {
        let all = manipulators(for: [KeyMapping(layer: 0, keyCode: "a", tap: nil, hold: nil)])
        #expect(all.isEmpty)
    }
}

// MARK: - From-modifier combos (v0.1.3)

@Suite struct ComboGeneratorTests {
    @Test func comboToComboEmitsMandatoryModifiers() throws {
        var set = MappingSet()
        set.upsert(KeyMapping(layer: 0, keyCode: "quote", fromModifiers: [.command],
                              tap: .shortcut("b", [.control]), hold: nil))
        let rule = KarabinerRuleGenerator.managedRule(for: set)
        let m = try #require((rule["manipulators"] as? [[String: Any]])?.first)
        let from = try #require(m["from"] as? [String: Any])
        let modifiers = try #require(from["modifiers"] as? [String: Any])
        #expect(modifiers["mandatory"] as? [String] == ["left_command"])
        #expect(modifiers["optional"] as? [String] == ["any"])
        let to = try #require(m["to"] as? [[String: Any]])
        #expect(to[0]["key_code"] as? String == "b")
        #expect(to[0]["modifiers"] as? [String] == ["left_control"])
    }

    @Test func bareKeyEmitsNoMandatory() throws {
        var set = MappingSet()
        set.upsert(KeyMapping(layer: 0, keyCode: "a", tap: .key("escape"), hold: nil))
        let rule = KarabinerRuleGenerator.managedRule(for: set)
        let m = try #require((rule["manipulators"] as? [[String: Any]])?.first)
        let modifiers = ((m["from"] as? [String: Any])?["modifiers"] as? [String: Any]) ?? [:]
        #expect(modifiers["mandatory"] == nil)
    }
}

// MARK: - Modifier-key layer triggers (v0.1.5)

@Suite struct ModifierTriggerTests {
    private func manipulator(for mapping: KeyMapping) throws -> [String: Any] {
        var set = MappingSet()
        set.upsert(mapping)
        let rule = KarabinerRuleGenerator.managedRule(for: set)
        return try #require((rule["manipulators"] as? [[String: Any]])?.first)
    }

    @Test func commandHoldLayerKeepsChordsWorking() throws {
        let m = try manipulator(for: KeyMapping(layer: 0, keyCode: "left_command", tap: nil, hold: .layer(1)))
        // The key posts its own modifier immediately: quick ⌘A still works.
        let to = try #require(m["to"] as? [[String: Any]])
        #expect(to.count == 1)
        #expect(to[0]["key_code"] as? String == "left_command")
        // Long hold enters the layer.
        let held = try #require(m["to_if_held_down"] as? [[String: Any]])
        let setVariable = try #require(held[0]["set_variable"] as? [String: Any])
        #expect(setVariable["value"] as? Int == 1)
        // Release exits; trigger guarded against nested layers.
        let up = try #require(m["to_after_key_up"] as? [[String: Any]])
        #expect((up[0]["set_variable"] as? [String: Any])?["value"] as? Int == 0)
        let conditions = try #require(m["conditions"] as? [[String: Any]])
        #expect(conditions[0]["value"] as? Int == 0)
        // No to_if_alone: `to` already posts the modifier normally.
        #expect(m["to_if_alone"] == nil)
    }

    @Test func modifierTriggerWithExplicitTapUsesClassicIdiom() throws {
        let m = try manipulator(for: KeyMapping(layer: 0, keyCode: "left_command", tap: .key("escape"), hold: .layer(1)))
        let to = try #require(m["to"] as? [[String: Any]])
        #expect(to[0]["set_variable"] != nil)
        let alone = try #require(m["to_if_alone"] as? [[String: Any]])
        #expect(alone[0]["key_code"] as? String == "escape")
    }

    @Test func nonModifierTriggerStillUsesClassicIdiom() throws {
        let m = try manipulator(for: KeyMapping(layer: 0, keyCode: "spacebar", tap: nil, hold: .layer(1)))
        let to = try #require(m["to"] as? [[String: Any]])
        #expect(to[0]["set_variable"] != nil)
        #expect(m["to_if_held_down"] == nil)
    }
}
