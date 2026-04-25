import Foundation

enum AppConfig {
    static let appGroupID = "group.com.kevinluo.typeflow"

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
        modelName: "gemini-2.5-flash",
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
        KeyboardSettings(
            apiKey: defaults?.string(forKey: AppConfig.Key.apiKey.rawValue) ?? "",
            modelName: defaults?.string(forKey: AppConfig.Key.modelName.rawValue) ?? KeyboardSettings.default.modelName,
            optionalTone: defaults?.string(forKey: AppConfig.Key.optionalTone.rawValue) ?? ""
        )
    }

    func save(_ settings: KeyboardSettings) {
        defaults?.set(settings.apiKey, forKey: AppConfig.Key.apiKey.rawValue)
        defaults?.set(settings.modelName, forKey: AppConfig.Key.modelName.rawValue)
        defaults?.set(settings.optionalTone, forKey: AppConfig.Key.optionalTone.rawValue)
    }
}
