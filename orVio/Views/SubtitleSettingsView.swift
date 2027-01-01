import SwiftUI

struct SubtitleSettingsView: View {
    @Environment(LocalStore.self) private var store
    @Environment(OrVioThemeManager.self) private var theme

    private let languages = [
        ("ara", "Arabic (العربية — RTL)"),
        ("eng", "English"),
        ("fre", "French"),
        ("spa", "Spanish"),
        ("ger", "German"),
        ("tur", "Turkish")
    ]

    var body: some View {
        @Bindable var s = store

        List {
            // Live RTL + English Preview Card
            Section("Live Preview") {
                ZStack {
                    LinearGradient(
                        colors: [OrVioPalette.deepBurgundy, Color.black],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    .frame(height: 120)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

                    let colOpt = SubtitleColorOption(rawValue: s.subtitleStyle.colorOption) ?? .white
                    Text("مرحباً بك في orVio — تجربة سينمائية رائعة")
                        .font(.system(
                            size: CGFloat(17.0 * s.subtitleStyle.fontScale),
                            weight: s.subtitleStyle.boldText ? .semibold : .regular
                        ))
                        .foregroundStyle(Color(hex: colOpt.hex))
                        .multilineTextAlignment(.center)
                        .environment(\.layoutDirection, .rightToLeft)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(
                            Color.black.opacity(s.subtitleStyle.backgroundOpacity)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                        )
                        .padding(12)
                }
                .listRowBackground(OrVioPalette.surface)
            }

            Section("Language & Layout") {
                Picker("Preferred Language", selection: $s.subtitleStyle.preferredLanguage) {
                    ForEach(languages, id: \.0) { code, label in
                        Text(label).tag(code)
                    }
                }
                .listRowBackground(OrVioPalette.surface)

                Toggle("Bold Subtitles", isOn: $s.subtitleStyle.boldText)
                    .listRowBackground(OrVioPalette.surface)
            }

            Section("Appearance") {
                VStack(alignment: .leading) {
                    Text("Font Size: \(Int(s.subtitleStyle.fontScale * 100))%")
                        .font(.subheadline)
                    Slider(value: $s.subtitleStyle.fontScale, in: 0.6...3.0, step: 0.05)
                        .tint(theme.preset.highlight)
                }
                .listRowBackground(OrVioPalette.surface)

                Picker("Text Color", selection: $s.subtitleStyle.colorOption) {
                    ForEach(SubtitleColorOption.allCases) { opt in
                        Text(opt.rawValue).tag(opt.rawValue)
                    }
                }
                .listRowBackground(OrVioPalette.surface)

                VStack(alignment: .leading) {
                    Text("Background Opacity: \(Int(s.subtitleStyle.backgroundOpacity * 100))%")
                        .font(.subheadline)
                    Slider(value: $s.subtitleStyle.backgroundOpacity, in: 0...0.9, step: 0.05)
                        .tint(theme.preset.highlight)
                }
                .listRowBackground(OrVioPalette.surface)

                VStack(alignment: .leading) {
                    Text("Vertical Position: \(Int(s.subtitleStyle.bottomOffset)) pt")
                        .font(.subheadline)
                    Slider(value: $s.subtitleStyle.bottomOffset, in: 10...120, step: 2)
                        .tint(theme.preset.highlight)
                }
                .listRowBackground(OrVioPalette.surface)
            }

            Section(header: Text("Timing"), footer: Text("Embedded ASS/SSA styled subtitles are rendered natively when playing through MobileVLCKit. External Arabic SRT subtitles support UTF-8 and Windows-1256 with RTL layout.")) {
                Stepper(
                    String(format: "Default Subtitle Delay: %+.2f s", s.subtitleStyle.delaySeconds),
                    value: $s.subtitleStyle.delaySeconds,
                    in: -10...10,
                    step: 0.25
                )
                .listRowBackground(OrVioPalette.surface)

                Stepper(
                    String(format: "Default Audio Delay: %+.2f s", s.subtitleStyle.audioDelaySeconds),
                    value: $s.subtitleStyle.audioDelaySeconds,
                    in: -5...5,
                    step: 0.25
                )
                .listRowBackground(OrVioPalette.surface)
            }
        }
        .scrollContentBackground(.hidden)
        .background(OrVioPalette.background)
        .navigationTitle("Subtitles & RTL")
        .navigationBarTitleDisplayMode(.inline)
    }
}
