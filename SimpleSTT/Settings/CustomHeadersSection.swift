import SwiftUI

struct CustomHeadersSection: View {
    private enum Symbol {
        static let delete = "minus.circle"
    }

    let store: CustomHeaderStore

    @State private var state = CustomHeadersEditorState()

    var body: some View {
        Section("Custom headers") {
            let errors = CustomHeaderValidator.errors(in: state.headers)
            ForEach($state.headers) { $header in
                HStack {
                    Toggle("Enabled", isOn: $header.isEnabled)
                        .labelsHidden()
                    TextField("Name", text: $header.name, prompt: Text("X-Example-Token"))
                        .labelsHidden()
                    SecureField("Value", text: $header.value, prompt: Text("Value"))
                        .labelsHidden()
                    Button("Delete header", systemImage: Symbol.delete) {
                        remove(header.id)
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                }
                if let error = errors[header.id] {
                    Text(error.localizedDescription)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
            Button("Add header") {
                state.headers.append(CustomHeader())
            }
            if let error = state.error {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
            if state.canReset {
                Button("Reset headers") {
                    state.reset(using: store)
                }
            }
        }
        .onAppear {
            guard !state.canSave else { return }
            state.load(from: store)
        }
        .onChange(of: state.headers) { state.save(to: store) }
    }

    private func remove(_ id: CustomHeader.ID) {
        state.headers.removeAll { $0.id == id }
    }
}
