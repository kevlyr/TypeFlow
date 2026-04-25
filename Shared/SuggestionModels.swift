import Foundation

struct SuggestionsPayload: Decodable {
    let suggestions: [String]
}

enum SuggestionError: LocalizedError {
    case missingAPIKey
    case missingOpenAccess
    case missingContext
    case noSuggestions
    case invalidResponse
    case api(String)
    case network(String)

    var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            return "Add your Gemini API key in the app first."
        case .missingOpenAccess:
            return "Enable Allow Full Access for the keyboard in iOS Settings."
        case .missingContext:
            return "Keep typing to see suggestions."
        case .noSuggestions:
            return "No suggestion was ready for this context yet."
        case .invalidResponse:
            return "Gemini returned something unreadable."
        case .api(let message):
            return message
        case .network(let message):
            return message
        }
    }
}
