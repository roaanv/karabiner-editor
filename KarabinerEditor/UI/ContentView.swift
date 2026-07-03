// Root view: sidebar (foreign rules + status), toolbar (layer picker,
// Revert/Apply), the virtual keyboard, the action editor panel, and the
// onboarding / read-only / drift states.
import SwiftUI

struct ContentView: View {
    @Bindable var model: AppModel
    let info: SidebarInfo

    @State private var confirmingRefresh = false
    @State private var showingBackups = false

    var body: some View {
        NavigationSplitView {
            ForeignRulesSidebar(model: model, info: info)
                .navigationSplitViewColumnWidth(min: 220, ideal: 260)
        } detail: {
            detail
        }
        // Keep the window at least as large as the fixed-size keyboard plus
        // the editor panel, so keys can never clip off-screen.
        .frame(minWidth: 1150, minHeight: 720)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("Layer", selection: $model.selectedLayer) {
                    ForEach(0..<6) { layer in
                        Text("Layer \(layer)").tag(layer)
                    }
                }
                .pickerStyle(.segmented)
                .disabled(model.configMissing)
            }
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    if model.isDirty {
                        confirmingRefresh = true
                    } else {
                        model.loadOnLaunch()
                    }
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .keyboardShortcut("r")
                .help("Reload karabiner.json and Karabiner Editor's mappings from disk (⌘R)")

                Button {
                    showingBackups = true
                } label: {
                    Label("Backups", systemImage: "clock.arrow.circlepath")
                }
                .help("Browse configuration backups and restore a previous version")

                Button("Revert") {
                    model.revert()
                }
                .disabled(!model.isDirty)

                Button {
                    model.apply()
                } label: {
                    Label(model.isDirty ? "Apply •" : "Apply", systemImage: "checkmark.circle")
                }
                .disabled(!model.isDirty || model.readOnly || model.configMissing)
                .keyboardShortcut("s")
                .help("Back up karabiner.json, then write the Karabiner Editor rule (⌘S)")
            }
        }
        .alert(
            "Couldn't apply changes",
            isPresented: Binding(
                get: { model.lastError != nil },
                set: { if !$0 { model.lastError = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.lastError ?? "")
        }
        .sheet(isPresented: $showingBackups) {
            BackupsSheet(model: model)
        }
        .confirmationDialog(
            "Reload configuration from disk?",
            isPresented: $confirmingRefresh
        ) {
            Button("Reload and Discard My Changes", role: .destructive) {
                model.loadOnLaunch()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("You have unapplied changes in Karabiner Editor. Reloading picks up edits made in other tools but discards your unapplied changes.")
        }
    }

    @ViewBuilder
    private var detail: some View {
        if model.configMissing {
            onboarding
        } else {
            VStack(spacing: 14) {
                if model.readOnly {
                    banner("karabiner.json could not be parsed — read-only mode. Fix the file, then Retry.",
                           color: .orange) {
                        Button("Retry") { model.loadOnLaunch() }
                    }
                }
                if model.drifted {
                    banner("karabiner.json doesn't match Karabiner Editor's last-applied mappings (edited outside the app?).",
                           color: .yellow) {
                        Button("Regenerate from Karabiner Editor's mappings") { model.regenerateFromSidecar() }
                    }
                }

                KeyboardView(model: model)
                Divider()
                Group {
                    if let selectedKey = model.selectedKey {
                        // No .id() here on purpose: the panel must keep its
                        // phase/type selection when the user switches keys.
                        ActionEditorPanel(model: model, keyCode: selectedKey)
                    } else {
                        Text("Click a key to configure it")
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                    }
                }
                .frame(minHeight: 290, alignment: .topLeading)
                .disabled(model.readOnly)
            }
            .padding(20)
        }
    }

    private var onboarding: some View {
        VStack(spacing: 12) {
            Image(systemName: "keyboard.badge.exclamationmark")
                .font(.system(size: 44))
                .foregroundStyle(.secondary)
            Text("Karabiner-Elements not found")
                .font(.title2.weight(.semibold))
            Text("Karabiner Editor edits ~/.config/karabiner/karabiner.json, which doesn't exist yet. Install and launch Karabiner-Elements first — it creates the file and does the actual key remapping.")
                .frame(maxWidth: 420)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Link("Get Karabiner-Elements",
                 destination: URL(string: "https://karabiner-elements.pqrs.org/")!)
            Button("Retry") { model.loadOnLaunch() }
        }
        .padding(40)
    }

    private func banner(_ text: String, color: Color,
                        @ViewBuilder action: () -> some View) -> some View {
        HStack {
            Image(systemName: "exclamationmark.triangle.fill")
            Text(text)
            Spacer()
            action()
        }
        .font(.callout)
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 8).fill(color.opacity(0.15)))
    }
}
