// Editor for the selected key: Tap|Hold phase tabs, then an action-type tab
// (None, Key, Modifier, Layer, Shortcut, Application) with a picker per type.
// Every choice updates the in-memory MappingSet immediately; Apply persists.
import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct ActionEditorPanel: View {
    @Bindable var model: AppModel
    let keyCode: KeyCode

    @State private var phase: AppModel.Phase = .tap
    @State private var kind: ActionKind = .none
    @State private var searchText = ""
    @State private var shortcutModifiers: Set<Modifier> = []

    enum ActionKind: String, CaseIterable, Identifiable {
        case none = "None"
        case key = "Key"
        case modifier = "Modifier"
        case layer = "Layer"
        case shortcut = "Shortcut"
        case application = "Application"
        var id: String { rawValue }
    }

    private var currentAction: KeyAction? {
        let mapping = model.mapping(for: keyCode)
        return phase == .tap ? mapping?.tap : mapping?.hold
    }

    private var visibleKinds: [ActionKind] {
        var kinds = ActionKind.allCases
        if model.availableLayerTargets(phase: phase).isEmpty {
            kinds.removeAll { $0 == .layer }
        }
        return kinds
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(KeyboardLayout.legend(for: keyCode))
                    .font(.title3.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color.accentColor.opacity(0.2)))

                Picker("Phase", selection: $phase) {
                    Text("Tap").tag(AppModel.Phase.tap)
                    Text("Hold").tag(AppModel.Phase.hold)
                }
                .pickerStyle(.segmented)
                .frame(width: 160)
                .labelsHidden()

                Picker("Action", selection: $kind) {
                    ForEach(visibleKinds) { kind in
                        Text(kind.rawValue).tag(kind)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                Spacer()

                if currentAction != nil {
                    Button("Clear", role: .destructive) {
                        select(nil)
                    }
                }
            }

            kindContent
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onAppear { syncFromModel() }
        .onChange(of: phase) { syncFromModel() }
        .onChange(of: keyCode) { syncFromModel() }
        .onChange(of: model.selectedLayer) { syncFromModel() }
    }

    // MARK: - Per-kind pickers

    @ViewBuilder
    private var kindContent: some View {
        switch kind {
        case .none:
            Text("Key behaves normally on \(phase == .tap ? "tap" : "hold").")
                .foregroundStyle(.secondary)
        case .key:
            keyList { select(.key($0)) } isSelected: { code in
                if case .key(code) = currentAction { true } else { false }
            }
        case .modifier:
            modifierToggles(active: activeModifiers) { modifiers in
                select(modifiers.isEmpty ? nil : .modifier(orderedModifiers(modifiers)))
            }
        case .layer:
            HStack(spacing: 8) {
                ForEach(model.availableLayerTargets(phase: phase), id: \.self) { target in
                    Button("Layer \(target)") {
                        select(.layer(target))
                    }
                    .buttonStyle(.bordered)
                    .tint(currentAction == .layer(target) ? .accentColor : .secondary)
                }
                Text("Hold to activate the layer; tap keeps the key's normal output.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        case .shortcut:
            VStack(alignment: .leading, spacing: 8) {
                modifierToggles(active: shortcutModifiers) { modifiers in
                    shortcutModifiers = modifiers
                    if case .shortcut(let code, _) = currentAction {
                        select(.shortcut(code, orderedModifiers(modifiers)))
                    }
                }
                keyList { select(.shortcut($0, orderedModifiers(shortcutModifiers))) } isSelected: { code in
                    if case .shortcut(code, _) = currentAction { true } else { false }
                }
            }
        case .application:
            applicationPicker
        }
    }

    private func keyList(select: @escaping (KeyCode) -> Void,
                         isSelected: @escaping (KeyCode) -> Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField("Search keys", text: $searchText)
                .textFieldStyle(.roundedBorder)
                .frame(width: 220)
            ScrollView(.horizontal) {
                LazyHGrid(rows: [GridItem(.fixed(26)), GridItem(.fixed(26)), GridItem(.fixed(26))],
                          spacing: 6) {
                    ForEach(filteredKeys) { key in
                        Button {
                            select(key.keyCode)
                        } label: {
                            Text(key.legend)
                                .font(.system(size: 11))
                                .frame(minWidth: 34)
                        }
                        .buttonStyle(.bordered)
                        .tint(isSelected(key.keyCode) ? .accentColor : .secondary)
                    }
                }
            }
            .frame(height: 96)
        }
    }

    private var filteredKeys: [LayoutKey] {
        let all = KeyboardLayout.ansiUSMacLaptop.flatMap { $0 }
        guard !searchText.isEmpty else { return all }
        return all.filter {
            $0.legend.localizedCaseInsensitiveContains(searchText)
                || $0.keyCode.localizedCaseInsensitiveContains(searchText)
        }
    }

    private func modifierToggles(active: Set<Modifier>,
                                 update: @escaping (Set<Modifier>) -> Void) -> some View {
        HStack(spacing: 6) {
            ForEach(Modifier.allCases, id: \.self) { modifier in
                Toggle(isOn: Binding(
                    get: { active.contains(modifier) },
                    set: { isOn in
                        var next = active
                        if isOn { next.insert(modifier) } else { next.remove(modifier) }
                        update(next)
                    }
                )) {
                    Text(modifier.symbol)
                        .font(.system(size: 14))
                        .frame(minWidth: 24)
                }
                .toggleStyle(.button)
            }
        }
    }

    private var applicationPicker: some View {
        VStack(alignment: .leading, spacing: 6) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(model.installedApplications()) { app in
                        Button {
                            select(.application(bundleID: app.bundleID, name: app.name))
                        } label: {
                            HStack {
                                Image(nsImage: NSWorkspace.shared.icon(forFile:
                                    NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.bundleID)?.path
                                        ?? "/Applications"))
                                    .resizable()
                                    .frame(width: 18, height: 18)
                                Text(app.name)
                                Spacer()
                                if case .application(app.bundleID, _) = currentAction {
                                    Image(systemName: "checkmark")
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .padding(.vertical, 2)
                    }
                }
            }
            .frame(height: 110)
            Button("Other…") {
                chooseApplicationViaPanel()
            }
        }
    }

    // MARK: - Helpers

    private var activeModifiers: Set<Modifier> {
        if case .modifier(let modifiers) = currentAction { Set(modifiers) } else { [] }
    }

    /// Stable canonical order so equal selections always encode identically.
    private func orderedModifiers(_ modifiers: Set<Modifier>) -> [Modifier] {
        Modifier.allCases.filter(modifiers.contains)
    }

    private func select(_ action: KeyAction?) {
        model.setAction(action, phase: phase, forKey: keyCode)
        syncFromModel()
    }

    private func syncFromModel() {
        switch currentAction {
        case .key: kind = .key
        case .modifier: kind = .modifier
        case .layer: kind = .layer
        case .shortcut(_, let modifiers):
            kind = .shortcut
            shortcutModifiers = Set(modifiers)
        case .application: kind = .application
        case nil: if kind == .layer, model.availableLayerTargets(phase: phase).isEmpty { kind = .none }
        }
        if case .shortcut = currentAction {} else if kind != .shortcut { shortcutModifiers = [] }
    }

    private func chooseApplicationViaPanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url,
              let bundle = Bundle(url: url), let bundleID = bundle.bundleIdentifier else { return }
        select(.application(bundleID: bundleID,
                            name: url.deletingPathExtension().lastPathComponent))
    }
}
