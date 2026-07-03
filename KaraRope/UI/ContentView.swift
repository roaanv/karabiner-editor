// Root view: toolbar (layer picker, Revert/Apply), the virtual keyboard, and
// the action editor panel for the selected key.
import SwiftUI

struct ContentView: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(spacing: 16) {
            KeyboardView(model: model)
            if let selectedKey = model.selectedKey {
                // Placeholder until the ActionEditorPanel lands in Task 10.
                Text("Selected: \(KeyboardLayout.legend(for: selectedKey))")
                    .font(.headline)
            } else {
                Text("Click a key to configure it")
                    .foregroundStyle(.secondary)
            }
        }
        .padding(20)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("Layer", selection: $model.selectedLayer) {
                    ForEach(0..<6) { layer in
                        Text("Layer \(layer)").tag(layer)
                    }
                }
                .pickerStyle(.segmented)
            }
            ToolbarItemGroup(placement: .primaryAction) {
                Button("Revert") {
                    model.revert()
                }
                .disabled(!model.isDirty)

                Button {
                    model.apply()
                } label: {
                    Label(model.isDirty ? "Apply •" : "Apply", systemImage: "checkmark.circle")
                }
                .disabled(!model.isDirty || model.readOnly)
                .keyboardShortcut("s")
            }
        }
    }
}
