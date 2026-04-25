import SwiftUI

struct SettingsView: View {
    @State private var apiKey = ""
    @State private var modelName = ""
    @State private var optionalTone = ""
    @State private var temperature = KeyboardSettings.default.temperature
    @State private var savedMessage = ""

    private let store = SharedSettingsStore.shared

    var body: some View {
        NavigationStack {
            Form {
                Section("Gemini") {
                    SecureField("API Key", text: $apiKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    Picker("Model", selection: $modelName) {
                        ForEach(AppConfig.availableModels) { model in
                            Text(model.displayName).tag(model.id)
                        }
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Creativity")
                            Spacer()
                            Text(String(format: "%.2f", temperature))
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }

                        Slider(value: $temperature, in: 0.0...1.0, step: 0.05)

                        Text("Lower is steadier and faster; higher is more creative.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }

                    TextField("Optional tone or use case", text: $optionalTone, axis: .vertical)
                        .lineLimit(2...4)

                    Button("Save Settings", action: save)

                    if !savedMessage.isEmpty {
                        Text(savedMessage)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }

                Section("How To Test") {
                    instruction("1. Create a Gemini API key in Google AI Studio.")
                    instruction("2. Paste the API key here and save.")
                    instruction("3. In iOS Settings, enable the typeflow keyboard.")
                    instruction("4. Turn on Allow Full Access.")
                    instruction("5. Open a normal text field, switch to typeflow, type context, tap Suggest, then tap a suggestion.")
                }

                Section("MVP Notes") {
                    instruction("The keyboard only uses text immediately before the cursor.")
                    instruction("The API key is stored locally in shared UserDefaults for speed of development. This is convenient for an MVP but less secure than a Keychain-based approach.")
                }
            }
            .navigationTitle("typeflow")
            .onAppear(perform: load)
        }
    }

    private func instruction(_ text: String) -> some View {
        Text(text)
            .font(.callout)
    }

    private func load() {
        let settings = store.load()
        apiKey = settings.apiKey
        modelName = settings.modelName
        optionalTone = settings.optionalTone
        temperature = settings.temperature
    }

    private func save() {
        let settings = KeyboardSettings(
            apiKey: apiKey.trimmingCharacters(in: .whitespacesAndNewlines),
            modelName: modelName,
            optionalTone: optionalTone.trimmingCharacters(in: .whitespacesAndNewlines),
            temperature: temperature
        )
        store.save(settings)
        savedMessage = "Saved for the keyboard extension."
    }
}

#Preview {
    SettingsView()
}
