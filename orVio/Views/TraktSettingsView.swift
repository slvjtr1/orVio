import SwiftUI

struct TraktSettingsView: View {
    @Environment(LocalStore.self) private var store
    @Environment(OrVioThemeManager.self) private var theme

    @State private var userCode: String?
    @State private var verifyURL: String?
    @State private var statusText: String?
    @State private var isLinking = false

    private var isConnected: Bool {
        !store.traktAccessToken.isEmpty
    }

    var body: some View {
        @Bindable var s = store

        List {
            Section {
                Text("Trakt is optional. Provide your own free Trakt API Client ID (from trakt.tv/oauth/applications) to link via Device Code. No secrets are embedded in orVio.")
                    .font(.footnote)
                    .foregroundStyle(OrVioPalette.secondaryText)
                    .listRowBackground(OrVioPalette.surface)
            }

            Section("Credentials") {
                TextField("Trakt Client ID", text: $s.traktClientId)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .listRowBackground(OrVioPalette.surface)

                if isConnected {
                    LabeledContent("Status", value: "Connected")
                        .foregroundStyle(.green)
                        .listRowBackground(OrVioPalette.surface)
                    Toggle("Auto-Scrobble Playback", isOn: $s.traktScrobbleEnabled)
                        .listRowBackground(OrVioPalette.surface)
                    Button("Disconnect Trakt", role: .destructive) {
                        store.traktAccessToken = ""
                        statusText = "Disconnected."
                    }
                    .listRowBackground(OrVioPalette.surface)
                } else {
                    Button {
                        Task { await startPairing() }
                    } label: {
                        HStack {
                            Spacer()
                            if isLinking {
                                ProgressView().tint(theme.preset.onAccent)
                            } else {
                                Text("Link with Device Code")
                                    .font(.headline)
                            }
                            Spacer()
                        }
                        .foregroundStyle(theme.preset.onAccent)
                        .padding(.vertical, 6)
                    }
                    .disabled(store.traktClientId.trimmingCharacters(in: .whitespaces).isEmpty || isLinking)
                    .listRowBackground(theme.preset.accent)
                }
            }

            if let userCode, let verifyURL {
                Section("Enter This Code") {
                    Text(userCode)
                        .font(.title.monospaced().bold())
                        .foregroundStyle(theme.preset.highlight)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .listRowBackground(OrVioPalette.surface)
                    if let url = URL(string: verifyURL) {
                        Link("Open \(verifyURL)", destination: url)
                            .listRowBackground(OrVioPalette.surface)
                    }
                }
            }

            if let statusText {
                Section {
                    Text(statusText)
                        .font(.footnote)
                        .foregroundStyle(OrVioPalette.secondaryText)
                        .listRowBackground(OrVioPalette.surface)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(OrVioPalette.background)
        .navigationTitle("Trakt")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func startPairing() async {
        isLinking = true
        statusText = "Requesting device code…"
        let clientId = store.traktClientId.trimmingCharacters(in: .whitespaces)
        do {
            let codeResp = try await TraktClient.shared.requestDeviceCode(clientId: clientId)
            userCode = codeResp.user_code
            verifyURL = codeResp.verification_url
            statusText = "Waiting for authorization…"

            let interval = max(codeResp.interval, 4)
            let deadline = Date().addingTimeInterval(TimeInterval(min(codeResp.expires_in, 180)))
            while Date() < deadline && !Task.isCancelled {
                try? await Task.sleep(for: .seconds(interval))
                if let token = try await TraktClient.shared.pollForToken(
                    clientId: clientId,
                    deviceCode: codeResp.device_code
                ) {
                    store.traktAccessToken = token.access_token
                    userCode = nil
                    verifyURL = nil
                    statusText = "Trakt linked successfully!"
                    break
                }
            }
        } catch {
            statusText = error.localizedDescription
        }
        isLinking = false
    }
}
