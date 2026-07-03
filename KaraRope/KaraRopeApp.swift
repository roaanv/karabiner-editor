// App entry point. Composes real file-system paths into the data layer and
// hands an AppModel to the UI. This is the only place real paths are created;
// everything below takes injected URLs so tests can run against temp dirs.
import SwiftUI

@main
struct KaraRopeApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}
