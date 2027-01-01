import SwiftUI

/// One-time local migration from Stremio into orVio's on-device database.
/// Imports: Add-ons, Watchlist, Continue Watching progress, and Watched history.
/// Privacy guarantee: email, password, and authKey are NEVER stored on disk.
struct StremioImportView: View {
    @Environment(LocalStore.self) private var store
    @Environment(OrVioThemeManager.self) private var theme

    enum Method: String, CaseIterable {
        case credentials = "Email & Password"
        case authKey = "Auth Key"
    }

    @State private var method: Method = .credentials
    @State private var email = ""
    @State private var password = ""
    @State private var authKey = ""
    @State private var isImporting = false
    @State private var summaryMessage: String?
    @State private var errorMessage: String?

    var body: some View {
        Form {
            Section {
                Text("Transfer your **Add-ons**, **Watchlist**, **Continue Watching**, and **Watched history** from Stremio directly onto this iPhone. After this one-time import, orVio runs 100% locally with zero Stremio account connection.")
                    .font(.footnote)
                    .foregroundStyle(OrVioPalette.secondaryText)
                    .listRowBackground(OrVioPalette.surface)
            }

            Section {
                Picker("Method", selection: $method) {
                    ForEach(Method.allCases, id: \.self) { m in
                        Text(m.rawValue).tag(m)
                    }
                }
                .pickerStyle(.segmented)
                .listRowBackground(OrVioPalette.surface)

                if method == .credentials {
                    TextField("Email", text: $email)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .listRowBackground(OrVioPalette.surface)

                    SecureField("Password", text: $password)
                        .listRowBackground(OrVioPalette.surface)
                } else {
                    TextField("Paste Stremio authKey", text: $authKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .listRowBackground(OrVioPalette.surface)
                }
            } footer: {
                Text("Your credentials are used only once in memory to download your data locally, then immediately discarded. Nothing is saved or sent anywhere else.")
            }

            Section {
                Button {
                    Task { await runImport() }
                } label: {
                    HStack {
                        Spacer()
                        if isImporting {
                            ProgressView().tint(theme.preset.onAccent)
                        } else {
                            Label("Import Locally Now", systemImage: "square.and.arrow.down.on.square")
                                .font(.headline)
                        }
                        Spacer()
                    }
                    .foregroundStyle(theme.preset.onAccent)
                    .padding(.vertical, 6)
                }
                .listRowBackground(theme.preset.accent)
                .disabled(isImporting)
            }

            if let summaryMessage {
                Section("Import Complete") {
                    Text(summaryMessage)
                        .font(.subheadline)
                        .foregroundStyle(.green)
                        .listRowBackground(OrVioPalette.surface)
                }
            }

            if let errorMessage {
                Section("Error") {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(OrVioPalette.highlightCrimson)
                        .listRowBackground(OrVioPalette.surface)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(OrVioPalette.background)
        .navigationTitle("Import from Stremio")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func runImport() async {
        isImporting = true
        summaryMessage = nil
        errorMessage = nil
        do {
            let result: StremioImportResult
            if method == .credentials {
                result = try await StremioImporter.shared.importWithCredentials(email: email, password: password)
            } else {
                result = try await StremioImporter.shared.importWithAuthKey(authKey)
            }
            // Clear sensitive inputs from memory immediately
            email = ""
            password = ""
            authKey = ""

            let stats = store.mergeImportedData(addons: result.addons, library: result.library)
            summaryMessage = "Saved 100% locally:\n• \(stats.addonsAdded) add-ons added\n• \(stats.libraryAdded) library items added (\(stats.libraryUpdated) updated)\n• \(result.continueCount) Continue Watching items\n• \(result.watchlistCount) Watchlist items\n• \(result.watchedCount) Watched items"
        } catch {
            errorMessage = error.localizedDescription
        }
        isImporting = false
    }
}
