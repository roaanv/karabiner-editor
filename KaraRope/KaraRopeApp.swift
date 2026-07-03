// App entry point. Composes real file-system paths into the data layer and
// hands an AppModel to the UI. This is the only place real paths are created;
// everything below takes injected URLs so tests can run against temp dirs.
import SwiftUI

@main
struct KaraRopeApp: App {
    @State private var model = AppModel(pipeline: KaraRopeApp.makePipeline())

    var body: some Scene {
        WindowGroup {
            ContentView(model: model)
                .task {
                    model.loadOnLaunch()
                }
        }
    }

    private static func makePipeline() -> ApplyPipeline {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let configURL = home.appendingPathComponent(".config/karabiner/karabiner.json")
        return ApplyPipeline(
            configStore: KarabinerConfigStore(configURL: configURL),
            sidecar: MappingSidecarStore(
                sidecarURL: home.appendingPathComponent(".config/kara-rope/mappings.json")),
            backup: BackupService(
                sourceURL: configURL,
                backupDirectoryURL: home.appendingPathComponent(".config/karabiner/kara-rope-backups"))
        )
    }
}
