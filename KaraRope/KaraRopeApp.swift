// App entry point. Composes real file-system paths into the data layer and
// hands an AppModel to the UI. This is the only place real paths are created;
// everything below takes injected URLs so tests can run against temp dirs.
import SwiftUI

@main
struct KaraRopeApp: App {
    private static let home = FileManager.default.homeDirectoryForCurrentUser
    private static let configURL = home.appendingPathComponent(".config/karabiner/karabiner.json")
    private static let backupsURL = home.appendingPathComponent(".config/karabiner/kara-rope-backups")
    private static let sidecarURL = home.appendingPathComponent(".config/kara-rope/mappings.json")

    @State private var model = AppModel(pipeline: ApplyPipeline(
        configStore: KarabinerConfigStore(configURL: KaraRopeApp.configURL),
        sidecar: MappingSidecarStore(sidecarURL: KaraRopeApp.sidecarURL),
        backup: BackupService(sourceURL: KaraRopeApp.configURL,
                              backupDirectoryURL: KaraRopeApp.backupsURL)
    ))

    var body: some Scene {
        WindowGroup {
            ContentView(model: model,
                        info: SidebarInfo(configPath: Self.configURL.path,
                                          backupsFolderURL: Self.backupsURL))
                .task {
                    model.loadOnLaunch()
                }
        }
        .defaultSize(width: 1220, height: 800)
    }
}
