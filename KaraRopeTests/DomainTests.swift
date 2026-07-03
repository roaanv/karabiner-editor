// Unit tests for the domain layer: KeyAction/KeyMapping/MappingSet and the
// static keyboard layout table.
import Foundation
import Testing
@testable import KaraRope

@Test func scaffoldSanity() {
    #expect(1 + 1 == 2)
}

// MARK: - KeyAction Codable

@Suite struct KeyActionCodableTests {
    private func roundTrip(_ action: KeyAction) throws -> KeyAction {
        let data = try JSONEncoder().encode(action)
        return try JSONDecoder().decode(KeyAction.self, from: data)
    }

    @Test func keyRoundTrips() throws {
        #expect(try roundTrip(.key("escape")) == .key("escape"))
    }

    @Test func modifierRoundTrips() throws {
        #expect(try roundTrip(.modifier([.shift, .command])) == .modifier([.shift, .command]))
    }

    @Test func layerRoundTrips() throws {
        #expect(try roundTrip(.layer(3)) == .layer(3))
    }

    @Test func shortcutRoundTrips() throws {
        #expect(try roundTrip(.shortcut("b", [.control])) == .shortcut("b", [.control]))
    }

    @Test func applicationRoundTrips() throws {
        let action = KeyAction.application(bundleID: "com.apple.Safari", name: "Safari")
        #expect(try roundTrip(action) == action)
    }
}

// MARK: - MappingSet validation

@Suite struct MappingSetValidationTests {
    @Test func duplicateMappingThrows() {
        var set = MappingSet()
        set.mappings = [
            KeyMapping(layer: 0, keyCode: "a", tap: .key("b"), hold: nil),
            KeyMapping(layer: 0, keyCode: "a", tap: .key("c"), hold: nil),
        ]
        #expect(throws: MappingSet.ValidationError.duplicateMapping(layer: 0, keyCode: "a")) {
            try set.validate()
        }
    }

    @Test func layerActionAsTapThrows() {
        var set = MappingSet()
        set.mappings = [KeyMapping(layer: 0, keyCode: "a", tap: .layer(1), hold: nil)]
        #expect(throws: MappingSet.ValidationError.layerActionNotHold(keyCode: "a")) {
            try set.validate()
        }
    }

    @Test func layerActionOutsideBaseThrows() {
        var set = MappingSet()
        set.mappings = [KeyMapping(layer: 1, keyCode: "a", tap: nil, hold: .layer(2))]
        #expect(throws: MappingSet.ValidationError.layerActionOutsideBase(keyCode: "a")) {
            try set.validate()
        }
    }

    @Test(arguments: [0, 6]) func layerOutOfRangeThrows(target: Int) {
        var set = MappingSet()
        set.mappings = [KeyMapping(layer: 0, keyCode: "spacebar", tap: nil, hold: .layer(target))]
        #expect(throws: MappingSet.ValidationError.layerOutOfRange(target)) {
            try set.validate()
        }
    }

    @Test func validSetPasses() throws {
        var set = MappingSet()
        set.mappings = [
            KeyMapping(layer: 0, keyCode: "spacebar", tap: .key("spacebar"), hold: .layer(1)),
            KeyMapping(layer: 1, keyCode: "i", tap: .key("up_arrow"), hold: nil),
        ]
        try set.validate()
    }
}

// MARK: - MappingSet operations

@Suite struct MappingSetOperationTests {
    @Test func upsertReplacesSameSlot() {
        var set = MappingSet()
        set.upsert(KeyMapping(layer: 0, keyCode: "a", tap: .key("b"), hold: nil))
        set.upsert(KeyMapping(layer: 0, keyCode: "a", tap: .key("c"), hold: nil))
        #expect(set.mappings.count == 1)
        #expect(set.mapping(layer: 0, keyCode: "a")?.tap == .key("c"))
    }

    @Test func upsertKeepsDistinctSlots() {
        var set = MappingSet()
        set.upsert(KeyMapping(layer: 0, keyCode: "a", tap: .key("b"), hold: nil))
        set.upsert(KeyMapping(layer: 1, keyCode: "a", tap: .key("c"), hold: nil))
        #expect(set.mappings.count == 2)
    }

    @Test func removeDeletesSlot() {
        var set = MappingSet()
        set.upsert(KeyMapping(layer: 0, keyCode: "a", tap: .key("b"), hold: nil))
        set.remove(layer: 0, keyCode: "a")
        #expect(set.mappings.isEmpty)
        #expect(set.mapping(layer: 0, keyCode: "a") == nil)
    }

    @Test func contentHashIsStableAndSensitive() {
        var a = MappingSet()
        a.upsert(KeyMapping(layer: 0, keyCode: "a", tap: .key("b"), hold: nil))
        var b = MappingSet()
        b.upsert(KeyMapping(layer: 0, keyCode: "a", tap: .key("b"), hold: nil))
        #expect(a.contentHash == b.contentHash)
        #expect(a.contentHash.count == 16)

        b.upsert(KeyMapping(layer: 0, keyCode: "a", tap: .key("c"), hold: nil))
        #expect(a.contentHash != b.contentHash)
    }
}

// MARK: - Keyboard layout

@Suite struct KeyboardLayoutTests {
    private let rows = KeyboardLayout.ansiUSMacLaptop
    private var allKeys: [LayoutKey] { rows.flatMap { $0 } }

    @Test func keyCodesAreUnique() {
        let codes = allKeys.map(\.keyCode)
        #expect(Set(codes).count == codes.count)
    }

    @Test func rowWidthsMatch() {
        let reference = rows[2].reduce(0.0) { $0 + $1.widthUnits }
        for (index, row) in rows.enumerated() {
            let sum = row.reduce(0.0) { $0 + $1.widthUnits }
            #expect(abs(sum - reference) < 0.01, "row \(index) sums to \(sum), expected \(reference)")
        }
    }

    @Test func requiredKeysPresent() {
        let codes = Set(allKeys.map(\.keyCode))
        var required: Set<KeyCode> = ["spacebar", "escape",
            "left_arrow", "right_arrow", "up_arrow", "down_arrow",
            "left_shift", "left_control", "left_option", "left_command",
            "right_command", "right_option", "fn"]
        required.formUnion("abcdefghijklmnopqrstuvwxyz".map(String.init))
        required.formUnion("0123456789".map(String.init))
        #expect(required.subtracting(codes).isEmpty, "missing: \(required.subtracting(codes))")
    }

    @Test func searchMatching() {
        let spacebar = LayoutKey("spacebar", "space", 5.0)
        #expect(spacebar.matches(""))          // empty query lights everything
        #expect(spacebar.matches("spa"))       // legend match
        #expect(spacebar.matches("SPACEBAR"))  // key_code match, case-insensitive
        #expect(!spacebar.matches("arrow"))
    }
}
