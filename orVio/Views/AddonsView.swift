import SwiftUI

struct AddonsView: View {
    @Environment(LocalStore.self) private var store
    @Environment(OrVioThemeManager.self) private var theme

    @State private var urlInput = ""
    @State private var isInstalling = false
    @State private var statusMessage: String?
    @State private var errorMessage: String?

    var body: some View {
        List {
            Section {
                HStack(spacing: 10) {
                    TextField("https://.../manifest.json or stremio://...", text: $urlInput)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)

                    Button {
                        Task { await install() }
                    } label: {
                        if isInstalling {
                            ProgressView()
                        } else {
                            Text("Add")
                                .font(.subheadline.weight(.bold))
                        }
                    }
                    .disabled(urlInput.trimmingCharacters(in: .whitespaces).isEmpty || isInstalling)
                    .tint(theme.preset.highlight)
                }
                .listRowBackground(OrVioPalette.surface)

                if let statusMessage {
                    Text(statusMessage)
                        .font(.caption)
                        .foregroundStyle(.green)
                        .listRowBackground(OrVioPalette.surface)
                }
                if let errorMessage {
                    Text(errorMessage)
                        .font(.caption)
                        .foregroundStyle(OrVioPalette.highlightCrimson)
                        .listRowBackground(OrVioPalette.surface)
                }
            } header: {
                Text("Install Add-on Locally")
            } footer: {
                Text("Add-ons are stored 100% locally on this device. No Stremio account required.")
            }

            Section("Installed Add-ons (\(store.addons.count))") {
                ForEach(store.addons) { addon in
                    HStack(alignment: .center, spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(addon.manifest.name)
                                .font(.headline)
                                .foregroundStyle(OrVioPalette.primaryText)
                            Text("v\(addon.manifest.version) · \(addon.manifest.resources?.map(\.name).joined(separator: ", ") ?? addon.manifest.types.joined(separator: ", "))")
                                .font(.caption)
                                .foregroundStyle(OrVioPalette.secondaryText)
                                .lineLimit(1)
                            if let desc = addon.manifest.description, !desc.isEmpty {
                                Text(desc)
                                    .font(.caption2)
                                    .foregroundStyle(OrVioPalette.secondaryText.opacity(0.8))
                                    .lineLimit(2)
                            }
                        }
                        Spacer()
                        Toggle("", isOn: Binding(
                            get: { addon.isEnabled },
                            set: { _ in store.toggleAddon(id: addon.manifest.id) }
                        ))
                        .labelsHidden()
                        .tint(theme.preset.accent)
                    }
                    .padding(.vertical, 4)
                    .listRowBackground(OrVioPalette.surface)
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) {
                            store.removeAddon(id: addon.manifest.id)
                        } label: {
                            Label("Remove", systemImage: "trash")
                        }
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(OrVioPalette.background)
        .navigationTitle("Add-ons")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func install() async {
        isInstalling = true
        statusMessage = nil
        errorMessage = nil
        do {
            let addon = try await AddonClient.shared.fetchManifest(from: urlInput)
            store.upsertAddon(addon)
            statusMessage = "Installed \(addon.manifest.name) v\(addon.manifest.version)"
            urlInput = ""
        } catch {
            errorMessage = error.localizedDescription
        }
        isInstalling = false
    }
}
