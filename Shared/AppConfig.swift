import Foundation

enum AppConfig {
    static let appGroupID = "group.com.kevinluo.typeflow"
    static let legacyDefaultModelName = "gemini-2.5-flash"

    enum Key: String {
        case apiKey
        case modelName
        case optionalTone
    }
}

struct KeyboardSettings {
    var apiKey: String
    var modelName: String
    var optionalTone: String

    static let `default` = KeyboardSettings(
        apiKey: "",
        modelName: "gemma-4-31b-it",
        optionalTone: ""
    )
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
            optionalTone: defaults?.string(forKey: AppConfig.Key.optionalTone.rawValue) ?? ""
        )
    }

    func save(_ settings: KeyboardSettings) {
        defaults?.set(settings.apiKey, forKey: AppConfig.Key.apiKey.rawValue)
        defaults?.set(settings.modelName, forKey: AppConfig.Key.modelName.rawValue)
        defaults?.set(settings.optionalTone, forKey: AppConfig.Key.optionalTone.rawValue)
    }
}
