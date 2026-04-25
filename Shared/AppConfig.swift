import Foundation

enum AppConfig {
    static let appGroupID = "group.com.kevinluo.typeflow"
    static let legacyDefaultModelName = "gemini-2.5-flash"
    static let availableModels: [ModelOption] = [
        .init(id: "gemma-4-31b-it", displayName: "Gemma 4 31B"),
        .init(id: "gemini-2.5-flash", displayName: "Gemini 2.5 Flash"),
        .init(id: "gemini-2.5-pro", displayName: "Gemini 2.5 Pro")
    ]

    enum Key: String {
        case apiKey
        case modelName
        case optionalTone
        case temperature
    }
}

struct ModelOption: Identifiable, Hashable {
    let id: String
    let displayName: String
}

struct ToneOption: Identifiable, Hashable {
    let id: String
    let displayName: String
    let promptHint: String
}

struct KeyboardSettings {
    var apiKey: String
    var modelName: String
    var optionalTone: String
    var temperature: Double

    static let `default` = KeyboardSettings(
        apiKey: "",
        modelName: "gemma-4-31b-it",
        optionalTone: "",
        temperature: 0.6
    )

    static let quickToneOptions: [ToneOption] = [
        .init(id: "auto", displayName: "Auto", promptHint: "Match the context naturally."),
        .init(id: "clear", displayName: "Clearer", promptHint: "Make it clearer, cleaner, and easier to understand."),
        .init(id: "bold", displayName: "Bolder", promptHint: "Make it more confident and direct without being rude."),
        .init(id: "warm", displayName: "Warmer", promptHint: "Make it warmer, more human, and more personable."),
        .init(id: "polished", displayName: "Polished", promptHint: "Make it more polished and professional.")
    ]
}

final class SharedSettingsStore {
    static let shared = SharedSettingsStore()

    private let defaults: UserDefaults?

    init(defaults: UserDefaults? = UserDefaults(suiteName: AppConfig.appGroupID)) {
        self.defaults = defaults
    }

    func load() -> KeyboardSettings {
        let storedModelName = defaults?.string(forKey: AppConfig.Key.modelName.rawValue)
        let resolvedModelName: String

        if let storedModelName,
           storedModelName.isEmpty == false,
           storedModelName != AppConfig.legacyDefaultModelName {
            resolvedModelName = storedModelName
        } else {
            resolvedModelName = KeyboardSettings.default.modelName
            defaults?.set(resolvedModelName, forKey: AppConfig.Key.modelName.rawValue)
        }

        return KeyboardSettings(
            apiKey: defaults?.string(forKey: AppConfig.Key.apiKey.rawValue) ?? "",
            modelName: resolvedModelName,
            optionalTone: defaults?.string(forKey: AppConfig.Key.optionalTone.rawValue) ?? "",
            temperature: resolvedTemperature()
        )
    }

    func save(_ settings: KeyboardSettings) {
        defaults?.set(settings.apiKey, forKey: AppConfig.Key.apiKey.rawValue)
        defaults?.set(settings.modelName, forKey: AppConfig.Key.modelName.rawValue)
        defaults?.set(settings.optionalTone, forKey: AppConfig.Key.optionalTone.rawValue)
        defaults?.set(settings.temperature, forKey: AppConfig.Key.temperature.rawValue)
    }

    private func resolvedTemperature() -> Double {
        let storedTemperature = defaults?.object(forKey: AppConfig.Key.temperature.rawValue) as? Double
        let candidate = storedTemperature ?? KeyboardSettings.default.temperature
        return min(max(candidate, 0.0), 1.0)
    }
}
