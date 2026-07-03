// Root view: toolbar (layer picker, Revert/Apply), the virtual keyboard, and
// the action editor panel for the selected key.
import SwiftUI

struct ContentView: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(spacing: 16) {
            KeyboardView(model: model)
            Divider()
            Group {
                if let selectedKey = model.selectedKey {
                    ActionEditorPanel(model: model, keyCode: selectedKey)
                        .id("\(selectedKey)-\(model.selectedLayer)")
                } else {
                    Text("Click a key to configure it")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(minHeight: 170, alignment: .topLeading)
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
