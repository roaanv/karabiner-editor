// Persistence for the app's source of truth: the MappingSet sidecar at
// ~/.config/karabiner-editor/mappings.json. karabiner.json is generated from this,
// never the other way around.
import Foundation

final class MappingSidecarStore: Sendable {
    private let sidecarURL: URL

    init(sidecarURL: URL) {
        self.sidecarURL = sidecarURL
    }

    /// A missing sidecar is a fresh install: returns an empty MappingSet.
    /// A present-but-corrupt sidecar throws, so callers can surface it rather
    /// than silently wiping the user's mappings.
    func load() throws -> MappingSet {
        guard FileManager.default.fileExists(atPath: sidecarURL.path) else {
            return MappingSet()
        }
        let data = try Data(contentsOf: sidecarURL)
        return try JSONDecoder().decode(MappingSet.self, from: data)
    }

    func save(_ set: MappingSet) throws {
        try FileManager.default.createDirectory(
            at: sidecarURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(set).write(to: sidecarURL)
    }
}
