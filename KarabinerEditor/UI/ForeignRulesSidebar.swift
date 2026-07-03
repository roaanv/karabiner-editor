// Sidebar: the user's hand-written Karabiner rules (read-only, never touched
// by Karabiner Editor) plus config status and a shortcut to the backups folder.
import AppKit
import SwiftUI

/// Static display facts composed in KarabinerEditorApp (the only place that knows
/// real paths).
struct SidebarInfo {
    let configPath: String
    let backupsFolderURL: URL
}

struct ForeignRulesSidebar: View {
    let model: AppModel
    let info: SidebarInfo

    var body: some View {
        List {
            Section {
                if model.foreignRules.isEmpty {
                    Text("None")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(model.foreignRules) { rule in
                        Label(rule.description, systemImage: "lock")
                            .lineLimit(2)
                            .help(rule.description)
                    }
                }
            } header: {
                Text("Hand-written Karabiner rules")
            } footer: {
                Text("Managed outside Karabiner Editor; shown for reference and never modified.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Section("Status") {
                LabeledContent("Config") {
                    Text(info.configPath)
                        .font(.caption)
                        .lineLimit(2)
                        .truncationMode(.head)
                }
                LabeledContent("Last applied") {
                    Text(model.lastAppliedAt
                        .map { $0.formatted(date: .abbreviated, time: .shortened) } ?? "—")
                }
                Button("Open backups folder") {
                    NSWorkspace.shared.open(info.backupsFolderURL)
                }
                .font(.caption)
            }
        }
        .listStyle(.sidebar)
    }
}
