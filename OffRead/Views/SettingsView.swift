import SwiftUI

struct SettingsView: View {
    @Environment(Player.self) private var player
    @Environment(\.dismiss) private var dismiss
    @State private var voices: [Voice] = []

    var body: some View {
        @Bindable var preferences = player.preferences
        NavigationStack {
            Form {
                Section {
                    NavigationLink {
                        VoicePicker(voices: voices, selection: $preferences.options.voiceID)
                    } label: {
                        LabeledContent("Voice", value: voices.first {
                            $0.id == preferences.options.voiceID
                        }?.name ?? "System default")
                    }
                    VStack {
                        LabeledContent("Rate") {
                            Text(preferences.options.rate * 2, format: .number.precision(.fractionLength(2)))
                        }
                        Slider(value: $preferences.options.rate, in: 0.25...0.75, step: 0.025)
                            .accessibilityLabel("Speech rate")
                    }
                    VStack {
                        LabeledContent("Pitch") {
                            Text(preferences.options.pitch, format: .number.precision(.fractionLength(2)))
                        }
                        Slider(value: $preferences.options.pitch, in: 0.5...2, step: 0.05)
                            .accessibilityLabel("Pitch")
                    }
                    Button("Reset rate and pitch") {
                        preferences.options.rate = 0.5
                        preferences.options.pitch = 1
                    }
                } header: {
                    Text("Narration")
                } footer: {
                    Text("Rate is relative to the default slider setting. Actual speed varies by voice. Download additional voices in iOS Accessibility settings.")
                }
                Section("Reader") {
                    Toggle("Highlight current sentence", isOn: $preferences.highlight)
                    Toggle("Keep screen on while reading", isOn: $preferences.keepAwake)
                }
            }
            .navigationTitle("Settings")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .onAppear { voices = player.engine.voices }
        }
    }
}

private struct VoicePicker: View {
    let voices: [Voice]
    @Binding var selection: String
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""

    private var grouped: [String: [Voice]] {
        let locale = Locale(identifier: "en")
        return Dictionary(grouping: voices.filter { voice in
            let language = locale.localizedString(forIdentifier: voice.language) ?? voice.language
            return search.isEmpty || voice.name.localizedCaseInsensitiveContains(search)
                || language.localizedCaseInsensitiveContains(search)
        }) { voice in
            locale.localizedString(forIdentifier: voice.language) ?? voice.language
        }
    }

    var body: some View {
        let groups = grouped
        List {
            row("System default", id: "")
            ForEach(groups.keys.sorted(), id: \.self) { language in
                Section(language) {
                    ForEach((groups[language] ?? []).sorted { $0.name < $1.name }) { voice in
                        row(voice.name, id: voice.id)
                    }
                }
            }
        }
        .navigationTitle("Voice")
        .searchable(text: $search, prompt: "Voice or language")
    }

    private func row(_ title: String, id: String) -> some View {
        Button {
            selection = id
            dismiss()
        } label: {
            HStack {
                Text(title).foregroundStyle(.primary)
                Spacer()
                if selection == id { Image(systemName: "checkmark") }
            }
        }
    }
}
