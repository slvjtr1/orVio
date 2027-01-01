import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(LocalStore.self) private var store
    @Environment(OrVioThemeManager.self) private var theme
    var onScrollDelta: (CGFloat) -> Void = { _ in }

    @State private var cacheSizeText = "0 MB"
    @State private var dbSizeText = "0 KB"
    @State private var downloadsSizeText = "0 MB"
    @State private var backupDoc: OrVioBackupDocument?
    @State private var showExporter = false
    @State private var showImporter = false
    @State private var showClearCacheConfirm = false
    @State private var showResetPrefsConfirm = false
    @State private var showDiagnostics = false
    @State private var toastMessage: String?

    var body: some View {
        @Bindable var bindableStore = store

        NavigationStack {
            List {
                // Brand header card (no Account section — 100% local)
                Section {
                    HStack(spacing: 14) {
                        Image("OrVioEmblem")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 50, height: 50)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("orVio")
                                .font(.title3.weight(.heavy))
                                .foregroundStyle(OrVioPalette.primaryText)
                            Text("Your Entertainment. One Place.")
                                .font(.caption)
                                .foregroundStyle(OrVioPalette.secondaryText)
                            Text("2.0.0 (Build 1) · Local-Only")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(theme.preset.highlight)
                        }
                    }
                    .padding(.vertical, 4)
                    .listRowBackground(OrVioPalette.surface)
                }

                // A. Appearance
                OrVioSettingsSection(title: "Appearance") {
                    Picker("Language", selection: $bindableStore.appLanguage) {
                        ForEach(AppLanguageOption.allCases) { opt in
                            Text(opt.rawValue).tag(opt)
                        }
                    }
                    .listRowBackground(OrVioPalette.surface)

                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 10)], spacing: 10) {
                        ForEach(OrVioThemePreset.allCases) { preset in
                            let selected = theme.preset == preset
                            Button {
                                theme.preset = preset
                            } label: {
                                HStack(spacing: 8) {
                                    Circle()
                                        .fill(
                                            LinearGradient(
                                                colors: [preset.deep, preset.accent, preset.highlight],
                                                startPoint: .topLeading,
                                                endPoint: .bottomTrailing
                                            )
                                        )
                                        .frame(width: 22, height: 22)
                                    Text(preset.displayName)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(OrVioPalette.primaryText)
                                    Spacer()
                                    if selected {
                                        Image(systemName: "checkmark")
                                            .font(.caption2.bold())
                                            .foregroundStyle(preset.highlight)
                                    }
                                }
                                .padding(10)
                                .background(selected ? OrVioPalette.secondarySurface : OrVioPalette.elevatedBackground)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .stroke(selected ? preset.highlight.opacity(0.8) : Color.white.opacity(0.06), lineWidth: 1)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)
                    .listRowBackground(OrVioPalette.surface)

                    LabeledContent("Appearance Mode", value: "Dark (Cinematic)")
                        .listRowBackground(OrVioPalette.surface)

                    Toggle("Compact Poster Cards", isOn: $bindableStore.contentPrefs.compactCards)
                        .listRowBackground(OrVioPalette.surface)

                    Toggle("Dock Collapse on Scroll", isOn: $bindableStore.enableDockCollapse)
                        .listRowBackground(OrVioPalette.surface)

                    Toggle("Reduce Animations", isOn: $bindableStore.reduceAnimations)
                        .listRowBackground(OrVioPalette.surface)
                }

                // B. Content
                OrVioSettingsSection(title: "Content", footer: "Controls which Home rows and poster card badges are shown.") {
                    Toggle("Show Anime Row", isOn: $bindableStore.contentPrefs.showAnimeRow)
                        .listRowBackground(OrVioPalette.surface)

                    Toggle("Show Genre Rows", isOn: $bindableStore.contentPrefs.showGenreRows)
                        .listRowBackground(OrVioPalette.surface)

                    Toggle("Show Recently Watched Row", isOn: $bindableStore.contentPrefs.showRecentlyWatchedRow)
                        .listRowBackground(OrVioPalette.surface)

                    Toggle("Poster Release Year", isOn: $bindableStore.contentPrefs.showCardYear)
                        .listRowBackground(OrVioPalette.surface)

                    Toggle("Poster Type Badge", isOn: $bindableStore.contentPrefs.showCardType)
                        .listRowBackground(OrVioPalette.surface)

                    Toggle("Poster Watched Badge", isOn: $bindableStore.contentPrefs.showCardWatchedBadge)
                        .listRowBackground(OrVioPalette.surface)

                    Picker("Default Catalog Sort", selection: $bindableStore.contentPrefs.defaultCatalogSort) {
                        ForEach(CatalogSortOption.allCases) { opt in
                            Text(opt.rawValue).tag(opt.rawValue)
                        }
                    }
                    .listRowBackground(OrVioPalette.surface)
                }

                // C. Playback
                OrVioSettingsSection(title: "Playback") {
                    Picker("Playback Engine", selection: $bindableStore.playerEngine) {
                        ForEach(PlayerEngineMode.allCases) { m in
                            Text(m.rawValue).tag(m)
                        }
                    }
                    .listRowBackground(OrVioPalette.surface)

                    Picker("Network Buffer", selection: $bindableStore.bufferPreset) {
                        ForEach(BufferPreset.allCases) { b in
                            Text(b.rawValue).tag(b)
                        }
                    }
                    .listRowBackground(OrVioPalette.surface)

                    Toggle("Hardware Decoding (VideoToolbox)", isOn: $bindableStore.hardwareDecoding)
                        .listRowBackground(OrVioPalette.surface)

                    Toggle("Battery & Thermal Saver", isOn: $bindableStore.batteryThermalSaver)
                        .listRowBackground(OrVioPalette.surface)

                    Picker("Seek Duration", selection: $bindableStore.seekDurationSec) {
                        ForEach([5, 10, 15, 30], id: \.self) { sec in
                            Text("\(sec) s").tag(sec)
                        }
                    }
                    .listRowBackground(OrVioPalette.surface)

                    Toggle("Auto-play Best Stream (1-Tap)", isOn: $bindableStore.autoPlayBestStream)
                        .listRowBackground(OrVioPalette.surface)

                    Picker("Preferred Quality Cap", selection: $bindableStore.preferredQualityCap) {
                        ForEach(PreferredQualityCap.allCases) { cap in
                            Text(cap.rawValue).tag(cap)
                        }
                    }
                    .listRowBackground(OrVioPalette.surface)

                    Picker("HDR Preference", selection: $bindableStore.hdrPreference) {
                        ForEach(HDRPreference.allCases) { hp in
                            Text(hp.rawValue).tag(hp)
                        }
                    }
                    .listRowBackground(OrVioPalette.surface)

                    Toggle("Seek Preview Thumbnails", isOn: $bindableStore.seekPreviewsEnabled)
                        .listRowBackground(OrVioPalette.surface)

                    Toggle("Auto-resume Progress", isOn: $bindableStore.autoResume)
                        .listRowBackground(OrVioPalette.surface)

                    Toggle("Auto-next Episode Prompt", isOn: $bindableStore.autoNextEpisode)
                        .listRowBackground(OrVioPalette.surface)

                    Picker("External Player", selection: $bindableStore.preferredExternalPlayer) {
                        ForEach(ExternalPlayerOption.allCases) { opt in
                            Text(opt.rawValue).tag(opt)
                        }
                    }
                    .listRowBackground(OrVioPalette.surface)
                }

                // D. Subtitles & Audio
                OrVioSettingsSection(title: "Subtitles & Audio") {
                    NavigationLink { SubtitleSettingsView() } label: {
                        LabeledContent {
                            Text(store.subtitleStyle.preferredLanguage.uppercased())
                        } label: {
                            Label("Subtitles & Arabic RTL Style", systemImage: "captions.bubble.fill")
                        }
                    }
                    .listRowBackground(OrVioPalette.surface)

                    Picker("Preferred Audio Language", selection: $bindableStore.preferredAudioLanguage) {
                        Text("English").tag("eng")
                        Text("Arabic").tag("ara")
                        Text("Japanese").tag("jpn")
                        Text("French").tag("fre")
                        Text("Spanish").tag("spa")
                    }
                    .listRowBackground(OrVioPalette.surface)

                    Stepper(
                        String(format: "Subtitle Delay: %+.2f s", bindableStore.subtitleStyle.delaySeconds),
                        value: $bindableStore.subtitleStyle.delaySeconds,
                        in: -10...10,
                        step: 0.25
                    )
                    .listRowBackground(OrVioPalette.surface)

                    Stepper(
                        String(format: "Audio Delay: %+.2f s", bindableStore.subtitleStyle.audioDelaySeconds),
                        value: $bindableStore.subtitleStyle.audioDelaySeconds,
                        in: -5...5,
                        step: 0.25
                    )
                    .listRowBackground(OrVioPalette.surface)
                }

                // E. Add-ons & Integrations (existing optional Stremio import & Trakt UI unchanged)
                OrVioSettingsSection(title: "Add-ons & Integrations") {
                    NavigationLink { AddonsView() } label: {
                        LabeledContent {
                            Text("\(store.enabledAddons.count) active")
                        } label: {
                            Label("Manage Add-ons", systemImage: "puzzlepiece.extension.fill")
                        }
                    }
                    .listRowBackground(OrVioPalette.surface)

                    NavigationLink { StremioImportView() } label: {
                        Label("Import from Stremio (One-Time Local)", systemImage: "square.and.arrow.down")
                    }
                    .listRowBackground(OrVioPalette.surface)

                    NavigationLink { TraktSettingsView() } label: {
                        LabeledContent {
                            Text(store.traktAccessToken.isEmpty ? "Off" : "Linked")
                        } label: {
                            Label("Trakt Integration", systemImage: "checkmark.seal.fill")
                        }
                    }
                    .listRowBackground(OrVioPalette.surface)
                }

                // F. Streaming & Storage
                OrVioSettingsSection(title: "Streaming & Storage") {
                    Button {
                        showDiagnostics = true
                    } label: {
                        Label("Network & Add-on Diagnostics", systemImage: "waveform.path.ecg")
                    }
                    .listRowBackground(OrVioPalette.surface)

                    LabeledContent("Local Library Database", value: dbSizeText)
                        .listRowBackground(OrVioPalette.surface)

                    LabeledContent("Offline Downloads (Files App)", value: downloadsSizeText)
                        .listRowBackground(OrVioPalette.surface)

                    Button {
                        if let data = try? store.exportBackupData() {
                            backupDoc = OrVioBackupDocument(data: data)
                            showExporter = true
                        }
                    } label: {
                        Label("Export Local Backup (JSON)", systemImage: "square.and.arrow.up")
                    }
                    .listRowBackground(OrVioPalette.surface)

                    Button { showImporter = true } label: {
                        Label("Restore Local Backup (JSON)", systemImage: "arrow.down.doc")
                    }
                    .listRowBackground(OrVioPalette.surface)

                    Button(role: .destructive) {
                        showClearCacheConfirm = true
                    } label: {
                        LabeledContent {
                            Text(cacheSizeText)
                        } label: {
                            Label("Clear Image & Metadata Cache", systemImage: "trash")
                        }
                    }
                    .listRowBackground(OrVioPalette.surface)
                }

                // G. Privacy & About
                OrVioSettingsSection(
                    title: "Privacy & About",
                    footer: "orVio stores your library, watch progress, and preferences strictly on this device. No account or cloud sync is required."
                ) {
                    LabeledContent("Privacy", value: "100% On-Device")
                        .listRowBackground(OrVioPalette.surface)
                    LabeledContent("Version", value: "2.0.0")
                        .listRowBackground(OrVioPalette.surface)
                    LabeledContent("Channel", value: "Release")
                        .listRowBackground(OrVioPalette.surface)
                    LabeledContent("Build", value: "1")
                        .listRowBackground(OrVioPalette.surface)
                    LabeledContent("Engines", value: "MobileVLCKit 3.7.5 + AVPlayer")
                        .listRowBackground(OrVioPalette.surface)
                    LabeledContent("Licenses", value: "MIT / LGPL-2.1+ (VLC)")
                        .listRowBackground(OrVioPalette.surface)
                }

                // H. Advanced
                OrVioSettingsSection(title: "Advanced") {
                    LabeledContent("Thermal State", value: thermalLabel())
                        .listRowBackground(OrVioPalette.surface)

                    Picker("Image Cache RAM Limit", selection: $bindableStore.imageCacheLimitMB) {
                        Text("24 MB").tag(24)
                        Text("48 MB").tag(48)
                        Text("96 MB").tag(96)
                    }
                    .listRowBackground(OrVioPalette.surface)

                    Button {
                        SmartStreamPicker.shared.resetLearnedRefusals()
                        toastMessage = "Cleared learned stream refusals and session failures."
                    } label: {
                        LabeledContent {
                            Text(SmartStreamPicker.shared.learnedRefusalsSummary())
                        } label: {
                            Label("Reset Learned Format Checks", systemImage: "wand.and.stars")
                        }
                    }
                    .listRowBackground(OrVioPalette.surface)

                    Button(role: .destructive) {
                        showResetPrefsConfirm = true
                    } label: {
                        Label("Reset Preferences Only", systemImage: "arrow.counterclockwise")
                    }
                    .listRowBackground(OrVioPalette.surface)
                }
            }
            .dockScrollObserver(onScrollDelta)
            .scrollContentBackground(.hidden)
            .background(OrVioPalette.ambientBackdrop(accent: theme.preset.accent))
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.large)
            .safeAreaInset(edge: .bottom) {
                Color.clear.frame(height: 88)
            }
            .onAppear { updateStorageSizes() }
            .sheet(isPresented: $showDiagnostics) {
                AddonDiagnosticsSheet()
                    .environment(store)
                    .environment(theme)
            }
            .fileExporter(
                isPresented: $showExporter,
                document: backupDoc,
                contentType: .json,
                defaultFilename: "orVio-backup.json"
            ) { result in
                if case .success = result { toastMessage = "Backup exported successfully." }
            }
            .fileImporter(isPresented: $showImporter, allowedContentTypes: [.json]) { result in
                if case .success(let url) = result {
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    if let data = try? Data(contentsOf: url),
                       let stats = try? store.importBackupData(data) {
                        updateStorageSizes()
                        toastMessage = "Restored \(stats.addonsAdded) add-ons and \(stats.libraryAdded) items."
                    } else {
                        toastMessage = "Could not read backup file."
                    }
                }
            }
            .confirmationDialog(
                "Clear Cache?",
                isPresented: $showClearCacheConfirm,
                titleVisibility: .visible
            ) {
                Button("Clear Cache", role: .destructive) {
                    OrVioImageCache.shared.clearAll()
                    URLCache.shared.removeAllCachedResponses()
                    updateStorageSizes()
                    toastMessage = "Image and metadata cache cleared."
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Your Library, add-ons, and watch progress will not be affected.")
            }
            .confirmationDialog(
                "Reset Preferences?",
                isPresented: $showResetPrefsConfirm,
                titleVisibility: .visible
            ) {
                Button("Reset Preferences Only", role: .destructive) {
                    store.resetPreferencesOnly()
                    toastMessage = "Preferences reset to defaults. Your Library and add-ons were preserved."
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This resets playback, content, subtitle, and display settings while keeping your Library and add-ons safe.")
            }
            .alert("orVio", isPresented: Binding(
                get: { toastMessage != nil },
                set: { if !$0 { toastMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(toastMessage ?? "")
            }
        }
    }

    private func thermalLabel() -> String {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: return "Cool (Nominal)"
        case .fair: return "Warm (Fair)"
        case .serious: return "Hot (Serious)"
        case .critical: return "Critical"
        @unknown default: return "Unknown"
        }
    }

    private func updateStorageSizes() {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useMB, .useKB]
        formatter.countStyle = .file
        cacheSizeText = formatter.string(fromByteCount: OrVioImageCache.shared.diskSizeBytes())
        dbSizeText = formatter.string(fromByteCount: store.libraryFileSizeBytes())
        downloadsSizeText = formatter.string(fromByteCount: DownloadManager.shared.totalDiskBytes())
    }
}

private struct AddonDiagnosticsSheet: View {
    @Environment(LocalStore.self) private var store
    @Environment(OrVioThemeManager.self) private var theme
    @Environment(\.dismiss) private var dismiss

    struct ResultRow: Identifiable {
        let id: String
        let name: String
        let ok: Bool
        let latencyMs: Int
        let statusText: String
    }

    @State private var results: [ResultRow] = []
    @State private var isChecking = false

    var body: some View {
        NavigationStack {
            List {
                if isChecking && results.isEmpty {
                    OrVioLoadingState(message: "Checking installed add-ons…", accent: theme.preset.highlight)
                        .listRowBackground(Color.clear)
                } else if results.isEmpty {
                    OrVioEmptyState(
                        title: "No Results Yet",
                        message: "Tap Refresh to test connectivity to your installed add-on manifests.",
                        icon: "waveform.path.ecg",
                        accent: theme.preset.highlight
                    )
                    .listRowBackground(Color.clear)
                } else {
                    ForEach(results) { row in
                        HStack(spacing: 12) {
                            Image(systemName: row.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                .foregroundStyle(row.ok ? .green : theme.preset.highlight)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(row.name)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(OrVioPalette.primaryText)
                                Text(row.statusText)
                                    .font(.caption2)
                                    .foregroundStyle(OrVioPalette.secondaryText)
                            }
                            Spacer()
                            Text("\(row.latencyMs) ms")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(OrVioPalette.secondaryText)
                        }
                        .listRowBackground(OrVioPalette.surface)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(OrVioPalette.background)
            .navigationTitle("Diagnostics")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        Task { await runChecks() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .disabled(isChecking)
                }
            }
            .task { await runChecks() }
        }
        .presentationDetents([.medium, .large])
        .preferredColorScheme(.dark)
    }

    private func runChecks() async {
        isChecking = true
        let list = store.enabledAddons
        var collected: [ResultRow] = []
        for addon in list {
            let res = await AddonClient.shared.checkAddonHealth(addon: addon)
            collected.append(ResultRow(
                id: addon.manifest.id,
                name: addon.manifest.name,
                ok: res.ok,
                latencyMs: res.latencyMs,
                statusText: res.statusText
            ))
        }
        results = collected
        isChecking = false
    }
}

struct OrVioBackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data

    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        self.data = configuration.file.regularFileContents ?? Data()
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
