// KeyMapping (one key's tap/hold assignment on one layer) and MappingSet
// (the app's entire source-of-truth document, persisted as the sidecar file).
import CryptoKit
import Foundation

/// What one key does on one layer. `fromModifiers` scopes the whole mapping
/// to a combo: with [.command] the mapping fires on ⌘+key and the bare key is
/// left alone (Karabiner `mandatory` modifiers, which are consumed on match).
struct KeyMapping: Equatable, Codable, Sendable {
    var layer: Int
    var keyCode: KeyCode
    var fromModifiers: [Modifier] = []
    var tap: KeyAction?
    var hold: KeyAction?

    /// True when neither phase is assigned; such mappings are dropped.
    var isEmpty: Bool { tap == nil && hold == nil }
}

extension KeyMapping {
    // Custom Codable, in an extension to keep the memberwise init:
    // - decoding tolerates sidecars written before fromModifiers existed
    // - encoding omits an empty fromModifiers so the canonical JSON (and any
    //   digest of it) is identical to the pre-fromModifiers format. Fields
    //   added in the future must follow the same omit-default rule.
    private enum CodingKeys: String, CodingKey {
        case layer, keyCode, fromModifiers, tap, hold
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        layer = try container.decode(Int.self, forKey: .layer)
        keyCode = try container.decode(KeyCode.self, forKey: .keyCode)
        fromModifiers = try container.decodeIfPresent([Modifier].self, forKey: .fromModifiers) ?? []
        tap = try container.decodeIfPresent(KeyAction.self, forKey: .tap)
        hold = try container.decodeIfPresent(KeyAction.self, forKey: .hold)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(layer, forKey: .layer)
        try container.encode(keyCode, forKey: .keyCode)
        if !fromModifiers.isEmpty {
            try container.encode(fromModifiers, forKey: .fromModifiers)
        }
        try container.encodeIfPresent(tap, forKey: .tap)
        try container.encodeIfPresent(hold, forKey: .hold)
    }
}

/// The full set of Karabiner Editor-managed mappings. Persisted verbatim to
/// ~/.config/karabiner-editor/mappings.json; karabiner.json is generated from it.
struct MappingSet: Equatable, Codable, Sendable {
    var version: Int = 1
    var mappings: [KeyMapping] = []

    enum ValidationError: Error, Equatable {
        case duplicateMapping(layer: Int, keyCode: KeyCode)
        case layerActionNotHold(keyCode: KeyCode)
        case layerActionOutsideBase(keyCode: KeyCode)
        case layerOutOfRange(Int)
    }

    /// Enforces the spec's domain invariants. UI prevents most of these, but
    /// the apply pipeline validates again before any file is written.
    func validate() throws {
        var seen = Set<String>()
        for mapping in mappings {
            if !seen.insert("\(mapping.layer)/\(mapping.keyCode)").inserted {
                throw ValidationError.duplicateMapping(layer: mapping.layer, keyCode: mapping.keyCode)
            }
            if case .layer = mapping.tap {
                throw ValidationError.layerActionNotHold(keyCode: mapping.keyCode)
            }
            if case .layer(let target) = mapping.hold {
                guard (1...5).contains(target) else {
                    throw ValidationError.layerOutOfRange(target)
                }
                guard mapping.layer == 0 else {
                    throw ValidationError.layerActionOutsideBase(keyCode: mapping.keyCode)
                }
            }
        }
    }

    /// Replaces the mapping occupying the same (layer, keyCode) slot, if any.
    mutating func upsert(_ mapping: KeyMapping) {
        if let index = mappings.firstIndex(where: { $0.layer == mapping.layer && $0.keyCode == mapping.keyCode }) {
            mappings[index] = mapping
        } else {
            mappings.append(mapping)
        }
    }

    mutating func remove(layer: Int, keyCode: KeyCode) {
        mappings.removeAll { $0.layer == layer && $0.keyCode == keyCode }
    }

    func mapping(layer: Int, keyCode: KeyCode) -> KeyMapping? {
        mappings.first { $0.layer == layer && $0.keyCode == keyCode }
    }

    /// Stable 16-hex-char digest of the canonical JSON encoding. Embedded in
    /// the generated rule description so drift is detectable on launch.
    var contentHash: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(self) else { return "0000000000000000" }
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined().prefix(16).lowercased()
    }
}
