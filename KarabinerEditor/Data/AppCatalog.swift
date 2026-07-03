// Enumeration of launchable applications for the Application action picker.
// Behind a protocol so AppModel tests can inject a fixed catalog.
import Foundation

struct AppInfo: Identifiable, Equatable, Sendable {
    var id: String { bundleID }
    let bundleID: String
    let name: String
}

protocol AppCatalog: Sendable {
    func apps() -> [AppInfo]
}

/// Reads /Applications (top level) and returns name + bundle id, sorted by name.
struct SystemAppCatalog: AppCatalog {
    func apps() -> [AppInfo] {
        let applicationsURL = URL(fileURLWithPath: "/Applications")
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: applicationsURL, includingPropertiesForKeys: nil)) ?? []
        return urls
            .filter { $0.pathExtension == "app" }
            .compactMap { url -> AppInfo? in
                guard let bundle = Bundle(url: url), let bundleID = bundle.bundleIdentifier else {
                    return nil
                }
                let name = (bundle.localizedInfoDictionary?["CFBundleDisplayName"]
                    ?? bundle.infoDictionary?["CFBundleDisplayName"]
                    ?? bundle.infoDictionary?["CFBundleName"]) as? String
                    ?? url.deletingPathExtension().lastPathComponent
                return AppInfo(bundleID: bundleID, name: name)
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}
