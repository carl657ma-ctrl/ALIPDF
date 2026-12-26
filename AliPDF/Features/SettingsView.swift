import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @AppStorage("alipdf.appearance") private var appearance = "system"
    @State private var showClearConfirm = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Appearance") {
                    Picker("Theme", selection: $appearance) {
                        Text("System").tag("system")
                        Text("Light").tag("light")
                        Text("Dark").tag("dark")
                    }
                }
                Section("Home") {
                    Button("Clear recents", role: .destructive) {
                        showClearConfirm = true
                    }
                    .disabled(model.recents.items.isEmpty)
                }
                Section("About") {
                    LabeledContent("Version", value: "1.0.0")
                    Text("AliPDF runs completely on your device. No accounts, ads, analytics or servers. Your PDFs never leave your iPhone or iPad.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Settings")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .confirmationDialog("Clear all recents?", isPresented: $showClearConfirm,
                                titleVisibility: .visible) {
                Button("Clear recents", role: .destructive) { model.recents.clear() }
                Button("Cancel", role: .cancel) {}
            }
        }
    }
}
