// Sheet listing the timestamped karabiner.json backups, newest first, with
// restore. Restoring backs up the current config first (backups are never
// deleted), then replaces the file and re-derives Karabiner Editor's mappings from it.
import Foundation
import SwiftUI

struct BackupsSheet: View {
    @Bindable var model: AppModel
    @Environment(\.dismiss) private var dismiss

    @State private var backups: [URL] = []
    @State private var pendingRestore: URL?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Configuration backups")
                .font(.title3.weight(.semibold))
            Text("A backup of karabiner.json is taken before every change. Restoring backs up the current config first, then replaces it with the selected version — Karabiner Editor's mappings follow the restored file.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if backups.isEmpty {
                Text("No backups yet — one is created the first time you Apply.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 140)
            } else {
                List(backups, id: \.self) { url in
                    HStack {
                        Image(systemName: "clock.arrow.circlepath")
                            .foregroundStyle(.secondary)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(Self.displayDate(for: url))
                                .font(.body.monospacedDigit())
                            Text(url.lastPathComponent)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Restore…") {
                            pendingRestore = url
                        }
                    }
                    .padding(.vertical, 2)
                }
                .frame(minHeight: 200)
            }

            if let error = model.lastError {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            HStack {
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(width: 480, height: 400)
        .onAppear { backups = model.availableBackups() }
        .confirmationDialog(
            "Restore this backup?",
            isPresented: Binding(
                get: { pendingRestore != nil },
                set: { if !$0 { pendingRestore = nil } }
            )
        ) {
            Button("Back Up Current & Restore", role: .destructive) {
                if let url = pendingRestore {
                    model.restore(fromBackupAt: url)
                    backups = model.availableBackups()
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Your current karabiner.json is backed up first, then replaced by \(pendingRestore.map(Self.displayDate(for:)) ?? "the selected backup"). Karabiner-Elements reloads it immediately.")
        }
    }

    /// Backup names are karabiner-<yyyyMMdd-HHmmss>Z[-n].json in UTC; show a
    /// friendly local time, falling back to the raw name.
    static func displayDate(for url: URL) -> String {
        let name = url.deletingPathExtension().lastPathComponent
        guard name.hasPrefix("karabiner-") else { return name }
        let stamp = name.dropFirst("karabiner-".count).prefix(16) // yyyyMMdd-HHmmssZ
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss'Z'"
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.locale = Locale(identifier: "en_US_POSIX")
        guard let date = formatter.date(from: String(stamp)) else { return name }
        return date.formatted(date: .abbreviated, time: .standard)
    }
}
