// Editor for the selected key, laid out HoldTap-style in three columns:
// big Tap/Hold phase cards on the left, a vertical action-type list in the
// middle (Default, Key, Modifier, Layer, Shortcut, Application), and the
// picker for the chosen type on the right. Every choice updates the in-memory
// MappingSet immediately; Apply persists. Choosing "Default" clears the phase.
import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct ActionEditorPanel: View {
    @Bindable var model: AppModel
    let keyCode: KeyCode

    @State private var phase: AppModel.Phase = .tap
    @State private var kind: ActionKind = .defaultBehavior
    @State private var searchText = ""
    @State private var shortcutModifiers: Set<Modifier> = []
    @State private var fromModifiers: Set<Modifier> = []

    enum ActionKind: String, CaseIterable, Identifiable {
        case defaultBehavior = "Default"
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

    // Every action type is always listed — hiding Layer when it didn't apply
    // made users think the feature was gone (WS-186). The Layer pane explains
    // and offers one-click navigation when it isn't applicable here.
    private var visibleKinds: [ActionKind] { ActionKind.allCases }

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            phaseColumn
            kindColumn
            actionContent
        }
        .onAppear { syncFromModel() }
        .onChange(of: phase) { syncFromModel() }
        .onChange(of: keyCode) { syncFromModel() }
        .onChange(of: model.selectedLayer) { syncFromModel() }
    }

    // MARK: - Left column: Tap / Hold cards

    private var phaseColumn: some View {
        VStack(spacing: 8) {
            PhaseCard(title: "Tap",
                      systemImage: "cursorarrow.click",
                      summary: summary(for: .tap),
                      isSelected: phase == .tap) { phase = .tap }
            PhaseCard(title: "Hold",
                      systemImage: "cursorarrow.click.badge.clock",
                      summary: summary(for: .hold),
                      isSelected: phase == .hold) { phase = .hold }
        }
        .frame(width: 150)
    }

    private func summary(for phase: AppModel.Phase) -> String {
        let mapping = model.mapping(for: keyCode)
        let action = phase == .tap ? mapping?.tap : mapping?.hold
        return action.map(model.label(for:)) ?? "–"
    }

    // MARK: - Middle column: action-type list

    private var kindColumn: some View {
        VStack(spacing: 2) {
            ForEach(visibleKinds) { entry in
                Button {
                    // Selecting a row only switches the pane. Clearing an
                    // action is an explicit button in the Default pane — a
                    // bare row click must never destroy a mapping.
                    kind = entry
                } label: {
                    HStack {
                        Text(entry.rawValue)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 5)
                    .padding(.horizontal, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 6)
                            .fill(kind == entry ? Color.accentColor.opacity(0.18) : Color.clear)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
        .frame(width: 132)
    }

    // MARK: - Right column: picker for the chosen action type

    private var actionContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(KeyboardLayout.legend(for: keyCode))
                    .font(.headline)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(RoundedRectangle(cornerRadius: 5).fill(Color.accentColor.opacity(0.2)))
                Text(phase == .tap ? "Tap configuration" : "Hold configuration")
                    .font(.headline)
                Spacer()
                Text("When pressed with:")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                modifierToggles(active: fromModifiers) { modifiers in
                    fromModifiers = modifiers
                    model.setFromModifiers(orderedModifiers(modifiers), forKey: keyCode)
                }
                .help("Map a combo instead of the bare key, e.g. ⌘' → ⌃B. The bare key keeps its normal behavior.")
            }
            kindContent
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    @ViewBuilder
    private var kindContent: some View {
        switch kind {
        case .defaultBehavior:
            VStack(alignment: .leading, spacing: 8) {
                Text(phase == .tap
                    ? "Configure what happens when you quickly press and release this key."
                    : "Configure what happens when you press and hold this key.")
                    .foregroundStyle(.secondary)
                if let action = currentAction {
                    HStack(spacing: 8) {
                        Text("Currently assigned: \(model.label(for: action))")
                            .font(.callout)
                        Button("Clear this action", role: .destructive) {
                            select(nil)
                        }
                    }
                } else {
                    Text("The key currently behaves normally on \(phase == .tap ? "tap" : "hold"). Pick an action type on the left to remap it.")
                        .font(.callout)
                        .foregroundStyle(.tertiary)
                }
            }
        case .key:
            keyList { select(.key($0)) } isSelected: { code in
                if case .key(code) = currentAction { true } else { false }
            }
        case .modifier:
            modifierToggles(active: activeModifiers) { modifiers in
                select(modifiers.isEmpty ? nil : .modifier(orderedModifiers(modifiers)))
            }
        case .layer:
            if model.availableLayerTargets(phase: phase).isEmpty {
                // Not applicable here — explain and offer one-click navigation
                // instead of hiding the feature.
                VStack(alignment: .leading, spacing: 8) {
                    Text("Activating a layer is a Hold action on a Layer 0 key (e.g. hold Space → Layer 1).")
                        .foregroundStyle(.secondary)
                    HStack(spacing: 8) {
                        if phase != .hold {
                            Button("Switch to Hold") { phase = .hold }
                        }
                        if model.selectedLayer != 0 {
                            Button("Go to Layer 0") { model.selectedLayer = 0 }
                        }
                    }
                }
            } else {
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
            TextField("Search keys — matches light up", text: $searchText)
                .textFieldStyle(.roundedBorder)
                .frame(width: 240)
            MiniKeyPicker(searchText: searchText, isSelected: isSelected, onSelect: select)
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
            .frame(height: 150)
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
        // Apply any combo chosen before the first action existed.
        model.setFromModifiers(orderedModifiers(fromModifiers), forKey: keyCode)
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
        case nil:
            // Sticky: keep the chosen action type so mapping several keys in
            // a row doesn't bounce back to Default after each key switch.
            // (An unavailable Layer pane now shows guidance instead of
            // being reset away.)
            break
        }
        if case .shortcut = currentAction {} else if kind != .shortcut { shortcutModifiers = [] }
        fromModifiers = Set(model.mapping(for: keyCode)?.fromModifiers ?? [])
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

/// One big Tap/Hold card in the editor's left column: icon, title, and a
/// one-line summary of the phase's current assignment ("–" when unassigned).
private struct PhaseCard: View {
    let title: String
    let systemImage: String
    let summary: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Image(systemName: systemImage)
                        .font(.system(size: 17))
                    Text(title)
                        .font(.title3.weight(.medium))
                }
                Text(summary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(isSelected ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.04))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(isSelected ? Color.accentColor : Color.primary.opacity(0.1),
                                  lineWidth: isSelected ? 1.5 : 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
    }
}

/// A compact keyboard-shaped picker for choosing an *output* key. Same layout
/// table as the main keyboard at roughly half scale, so it always fits the
/// window; search dims non-matching keys instead of removing them.
private struct MiniKeyPicker: View {
    let searchText: String
    let isSelected: (KeyCode) -> Bool
    let onSelect: (KeyCode) -> Void

    private static let unit: CGFloat = 28
    private static let spacing: CGFloat = 3
    private static let keyHeight: CGFloat = 24

    var body: some View {
        VStack(spacing: Self.spacing) {
            ForEach(Array(KeyboardLayout.ansiUSMacLaptop.enumerated()), id: \.offset) { _, row in
                HStack(spacing: Self.spacing) {
                    ForEach(row) { key in
                        keyCap(key)
                    }
                }
            }
        }
    }

    private func keyCap(_ key: LayoutKey) -> some View {
        let selected = isSelected(key.keyCode)
        return Button {
            onSelect(key.keyCode)
        } label: {
            Text(key.legend)
                .font(.system(size: 9))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .frame(width: Self.unit * key.widthUnits + Self.spacing * (key.widthUnits - 1),
                       height: Self.keyHeight)
                .background(
                    RoundedRectangle(cornerRadius: 4)
                        .fill(selected ? Color.accentColor.opacity(0.35) : Color.primary.opacity(0.06))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 4)
                        .strokeBorder(selected ? Color.accentColor : Color.primary.opacity(0.12))
                )
                .contentShape(RoundedRectangle(cornerRadius: 4))
        }
        .buttonStyle(.plain)
        .opacity(key.matches(searchText) ? 1 : 0.25)
        .help(key.legend)
    }
}
