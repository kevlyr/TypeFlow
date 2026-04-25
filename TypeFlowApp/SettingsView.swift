import SwiftUI

struct SettingsView: View {
    @State private var apiKey = ""
    @State private var modelName = ""
    @State private var optionalTone = ""
    @State private var savedMessage = ""

    private let store = SharedSettingsStore.shared

    var body: some View {
        NavigationStack {
            Form {
                Section("Gemini") {
                    SecureField("API Key", text: $apiKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    TextField("Model", text: $modelName)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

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
    }

    private func save() {
        let settings = KeyboardSettings(
            apiKey: apiKey.trimmingCharacters(in: .whitespacesAndNewlines),
            modelName: modelName.trimmingCharacters(in: .whitespacesAndNewlines),
            optionalTone: optionalTone.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        store.save(settings)
        savedMessage = "Saved for the keyboard extension."
    }
}

#Preview {
    SettingsView()
}
