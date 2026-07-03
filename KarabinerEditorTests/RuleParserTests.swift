// Round-trip tests for KarabinerRuleParser: parsing the generator's output
// must reproduce the original MappingSet (modulo documented normalizations).
import Foundation
import Testing
@testable import KarabinerEditor

@Suite struct RuleParserTests {
    private func roundTrip(_ set: MappingSet,
                           appName: KarabinerRuleParser.AppNameResolver = { $0 }) -> MappingSet {
        let rule = KarabinerRuleGenerator.managedRule(for: set)
        let manipulators = rule["manipulators"] as? [[String: Any]] ?? []
        return KarabinerRuleParser.mappingSet(fromManipulators: manipulators, appName: appName)
    }

    @Test func roundTripComprehensive() {
        var set = MappingSet()
        set.upsert(KeyMapping(layer: 0, keyCode: "spacebar", tap: nil, hold: .layer(1)))
        set.upsert(KeyMapping(layer: 0, keyCode: "caps_lock", tap: .key("escape"), hold: .layer(2)))
        set.upsert(KeyMapping(layer: 0, keyCode: "a", tap: nil, hold: .modifier([.shift])))
        set.upsert(KeyMapping(layer: 0, keyCode: "f", tap: nil, hold: .modifier([.command, .option])))
        set.upsert(KeyMapping(layer: 0, keyCode: "quote", fromModifiers: [.command],
                              tap: .shortcut("b", [.control]), hold: nil))
        set.upsert(KeyMapping(layer: 0, keyCode: "q", tap: .key("escape"), hold: nil))
        set.upsert(KeyMapping(layer: 1, keyCode: "i", tap: .key("up_arrow"), hold: nil))
        set.upsert(KeyMapping(layer: 1, keyCode: "s",
                              tap: .application(bundleID: "com.apple.Safari", name: "com.apple.Safari"),
                              hold: nil))

        let parsed = roundTrip(set)
        #expect(parsed.mappings.count == set.mappings.count)
        for original in set.mappings {
            let match = parsed.mapping(layer: original.layer, keyCode: original.keyCode)
            #expect(match == original, "mismatch for \(original.layer)/\(original.keyCode)")
        }
    }

    @Test func explicitTapOfSelfNormalizesToNil() {
        // tap = the key itself is indistinguishable from the generator's
        // default; the canonical form is tap = nil.
        var set = MappingSet()
        set.upsert(KeyMapping(layer: 0, keyCode: "spacebar", tap: .key("spacebar"), hold: .layer(1)))
        let parsed = roundTrip(set)
        let mapping = parsed.mapping(layer: 0, keyCode: "spacebar")
        #expect(mapping?.tap == nil)
        #expect(mapping?.hold == .layer(1))
    }

    @Test func applicationNameComesFromResolver() {
        var set = MappingSet()
        set.upsert(KeyMapping(layer: 0, keyCode: "s",
                              tap: .application(bundleID: "com.apple.Safari", name: "whatever"), hold: nil))
        let parsed = roundTrip(set) { bundleID in
            bundleID == "com.apple.Safari" ? "Safari" : bundleID
        }
        #expect(parsed.mapping(layer: 0, keyCode: "s")?.tap
            == .application(bundleID: "com.apple.Safari", name: "Safari"))
    }

    @Test func configRootParsing() throws {
        // Fixture has no managed rule → empty set.
        let fixtureURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/karabiner-foreign.json")
        var root = try JSONSerialization.jsonObject(with: Data(contentsOf: fixtureURL)) as? [String: Any] ?? [:]
        #expect(KarabinerRuleParser.mappingSet(inConfigRoot: root) == MappingSet())

        // Insert a managed rule into the selected profile → parsed back out.
        var set = MappingSet()
        set.upsert(KeyMapping(layer: 0, keyCode: "f", tap: nil, hold: .modifier([.command])))
        var profiles = root["profiles"] as? [[String: Any]] ?? []
        var complex = profiles[1]["complex_modifications"] as? [String: Any] ?? [:]
        var rules = complex["rules"] as? [[String: Any]] ?? []
        rules.insert(KarabinerRuleGenerator.managedRule(for: set), at: 0)
        complex["rules"] = rules
        profiles[1]["complex_modifications"] = complex
        root["profiles"] = profiles
        #expect(KarabinerRuleParser.mappingSet(inConfigRoot: root) == set)
    }

    @Test func foreignManipulatorShapesAreSkipped() {
        let exotic: [[String: Any]] = [
            ["type": "basic", "from": ["key_code": "x"],
             "to_delayed_action": ["to_if_invoked": [["key_code": "y"]]]],
            ["type": "mouse_motion_to_scroll"],
        ]
        #expect(KarabinerRuleParser.mappingSet(fromManipulators: exotic) == MappingSet())
    }
}

// MARK: - Modifier-trigger idiom round-trip (v0.1.5)

@Suite struct ModifierTriggerParserTests {
    @Test func chordFriendlyTriggerRoundTrips() {
        var set = MappingSet()
        set.upsert(KeyMapping(layer: 0, keyCode: "left_command", tap: nil, hold: .layer(1)))
        set.upsert(KeyMapping(layer: 1, keyCode: "h", tap: .key("left_arrow"), hold: nil))
        let rule = KarabinerRuleGenerator.managedRule(for: set)
        let parsed = KarabinerRuleParser.mappingSet(
            fromManipulators: rule["manipulators"] as? [[String: Any]] ?? [])
        #expect(parsed.mapping(layer: 0, keyCode: "left_command")
            == KeyMapping(layer: 0, keyCode: "left_command", tap: nil, hold: .layer(1)))
        #expect(parsed.mappings.count == 2)
    }

    @Test func classicTriggerWithTapStillRoundTrips() {
        var set = MappingSet()
        set.upsert(KeyMapping(layer: 0, keyCode: "left_command", tap: .key("escape"), hold: .layer(2)))
        let rule = KarabinerRuleGenerator.managedRule(for: set)
        let parsed = KarabinerRuleParser.mappingSet(
            fromManipulators: rule["manipulators"] as? [[String: Any]] ?? [])
        #expect(parsed.mapping(layer: 0, keyCode: "left_command")
            == KeyMapping(layer: 0, keyCode: "left_command", tap: .key("escape"), hold: .layer(2)))
    }
}
