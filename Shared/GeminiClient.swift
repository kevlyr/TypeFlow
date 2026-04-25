import Foundation

final class GeminiClient {
    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    func fetchSuggestions(
        typedContext: String,
        settings: KeyboardSettings,
        excludedSuggestions: [String] = []
    ) async throws -> [String] {
        guard !settings.apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw SuggestionError.missingAPIKey
        }

        let modelName = settings.modelName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? KeyboardSettings.default.modelName
            : settings.modelName.trimmingCharacters(in: .whitespacesAndNewlines)

        let prompt = buildPrompt(
            typedContext: typedContext,
            optionalTone: settings.optionalTone.trimmingCharacters(in: .whitespacesAndNewlines),
            excludedSuggestions: excludedSuggestions
        )

        var components = URLComponents(string: "https://generativelanguage.googleapis.com/v1beta/models/\(modelName):generateContent")
        components?.queryItems = [URLQueryItem(name: "key", value: settings.apiKey)]

        guard let url = components?.url else {
            throw SuggestionError.invalidResponse
        }

        let data = try await sendGenerateContentRequest(
            url: url,
            prompt: prompt,
            settings: settings
        )

        let envelope: GenerateContentResponse
        do {
            envelope = try JSONDecoder().decode(GenerateContentResponse.self, from: data)
        } catch {
            throw SuggestionError.api("Gemini returned a response we couldn't decode.")
        }

        guard let rawText = Self.extractResponseText(from: envelope) else {
            throw SuggestionError.api("Gemini returned an empty suggestion payload.")
        }

        let suggestions = try parseSuggestions(from: rawText, typedContext: typedContext)

        guard suggestions.isEmpty == false else {
            throw SuggestionError.noSuggestions
        }

        return suggestions
    }

    private func buildPrompt(typedContext: String, optionalTone: String, excludedSuggestions: [String]) -> String {
        let lengthGuidance = Self.lengthGuidance(for: typedContext)
        let exclusionsBlock: String
        if excludedSuggestions.isEmpty {
            exclusionsBlock = "Avoid repeating the user's recent wording."
        } else {
            let items = excludedSuggestions.prefix(8).map { "- \($0)" }.joined(separator: "\n")
            exclusionsBlock = """
            Do not return any suggestion that is the same as or very close to these already shown suggestions:
            \(items)
            """
        }
        return """
        Complete the user's message with exactly one directly insertable next phrase, sentence, or sentences. Infer tone and intent.
        Output plain text only.
        First person POV only.
        No labels.
        No markdown.
        No explanations.
        No quotes.
        No JSON.
        No roleplay headers.
        Continue naturally from the exact cursor position.
        Do not repeat words already typed.
        Do not restate the last phrase.
        Do not start with ellipses.
        Length guidance: \(lengthGuidance.description)
        Length guidance is not strict; make as long or short as you reasonably can to provide a good suggestion.
        Never be longer than about 1 short paragraph or \(lengthGuidance.maxCharacters) characters.
        \(exclusionsBlock)

        User message: \(typedContext)
        Tone: \(optionalTone.isEmpty ? "auto" : optionalTone)
        """
    }

    private func sendGenerateContentRequest(url: URL, prompt: String, settings: KeyboardSettings) async throws -> Data {
        let primaryRequest = GenerateContentRequest(
            contents: [
                .init(role: "user", parts: [.init(text: prompt)])
            ],
            generationConfig: .init(
                temperature: settings.temperature,
                maxOutputTokens: 320,
                thinkingConfig: .init(thinkingLevel: "minimal")
            )
        )

        let fallbackRequest = GenerateContentRequest(
            contents: [
                .init(role: "user", parts: [.init(text: prompt)])
            ],
            generationConfig: .init(
                temperature: settings.temperature,
                maxOutputTokens: 320,
                thinkingConfig: nil
            )
        )

        do {
            return try await performRequest(url: url, body: primaryRequest)
        } catch let error as SuggestionError {
            if case .api(let message) = error {
                let lowered = message.lowercased()
                if lowered.contains("thinking") || lowered.contains("thinkinglevel") {
                    return try await performRequest(url: url, body: fallbackRequest)
                }
            }
            throw error
        }
    }

    private func performRequest(url: URL, body: GenerateContentRequest) async throws -> Data {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(body)

        let data: Data
        let response: URLResponse

        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw SuggestionError.network("Couldn't reach Gemini. Check your connection and Full Access.")
        }

        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            let message = Self.parseErrorMessage(from: data) ?? "Gemini request failed with status \(http.statusCode)."
            throw SuggestionError.api(message)
        }

        return data
    }

    private func parseSuggestions(from rawText: String, typedContext: String) throws -> [String] {
        let candidateLines = rawText
            .replacingOccurrences(of: "```", with: "")
            .components(separatedBy: .newlines)
            .map { line in
                line
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .trimmingCharacters(in: CharacterSet(charactersIn: "-*0123456789. ").union(.whitespaces))
                    .trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
            }
            .filter { Self.isUsableSuggestionLine($0) }

        guard candidateLines.isEmpty == false else {
            throw SuggestionError.invalidResponse
        }

        let best = candidateLines.max { lhs, rhs in
            Self.scoreSuggestionLine(lhs) < Self.scoreSuggestionLine(rhs)
        } ?? candidateLines[0]

        let cleaned = Self.cleanContinuation(best, typedContext: typedContext)
        guard cleaned.isEmpty == false else {
            throw SuggestionError.invalidResponse
        }

        return [cleaned]
    }

    private static func isUsableSuggestionLine(_ line: String) -> Bool {
        let lowered = line.lowercased()
        let blockedPrefixes = [
            "role:",
            "rules:",
            "context:",
            "tone:",
            "typed_context:",
            "optional_tone_or_use_case:",
            "output:",
            "response:"
        ]

        if line.isEmpty || line == "{" || line == "}" || line == "[" || line == "]" {
            return false
        }

        if blockedPrefixes.contains(where: { lowered.hasPrefix($0) }) {
            return false
        }

        if lowered.contains("json") ||
            lowered.contains("requested") ||
            lowered.contains("here is") ||
            lowered.contains("suggestions") ||
            lowered.contains("ai writing assistant") ||
            lowered.contains("ios keyboard") ||
            lowered.contains("plain text only") ||
            lowered.contains("no labels") ||
            lowered.contains("no markdown") {
            return false
        }

        return true
    }

    private static func scoreSuggestionLine(_ line: String) -> Int {
        let lowered = line.lowercased()
        var score = 0

        if line.count >= 8 { score += 2 }
        if line.count >= 16 { score += 2 }
        if line.contains(" ") { score += 3 }
        if lowered.hasPrefix("i ") || lowered.hasPrefix("i'm") || lowered.hasPrefix("can ") || lowered.hasPrefix("could ") {
            score += 2
        }
        if line.hasSuffix(".") || line.hasSuffix("!") || line.hasSuffix("?") {
            score += 1
        }
        if lowered.contains(":") { score -= 4 }
        if lowered.hasPrefix("role") || lowered.hasPrefix("context") || lowered.hasPrefix("tone") {
            score -= 5
        }

        return score
    }

    private static func cleanContinuation(_ suggestion: String, typedContext: String) -> String {
        let lengthGuidance = lengthGuidance(for: typedContext)
        var cleaned = suggestion.trimmingCharacters(in: .whitespacesAndNewlines)

        while cleaned.hasPrefix(".") || cleaned.hasPrefix(",") || cleaned.hasPrefix(":") || cleaned.hasPrefix(";") {
            cleaned.removeFirst()
            cleaned = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        let contextWords = tokenize(typedContext)
        var suggestionWords = cleaned.split(whereSeparator: \.isWhitespace).map(String.init)

        for overlap in stride(from: min(4, min(contextWords.count, suggestionWords.count)), through: 2, by: -1) {
            let contextSuffix = contextWords.suffix(overlap).map(normalizeWord)
            let suggestionPrefix = suggestionWords.prefix(overlap).map(normalizeWord)

            if contextSuffix == suggestionPrefix {
                suggestionWords.removeFirst(overlap)
                cleaned = suggestionWords.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
                break
            }
        }

        while cleaned.hasPrefix(".") || cleaned.hasPrefix(",") || cleaned.hasPrefix(":") || cleaned.hasPrefix(";") {
            cleaned.removeFirst()
            cleaned = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        return clampSuggestion(cleaned, maxCharacters: lengthGuidance.maxCharacters)
    }

    private static func tokenize(_ text: String) -> [String] {
        text.split(whereSeparator: \.isWhitespace).map(String.init)
    }

    private static func normalizeWord(_ word: String) -> String {
        word
            .lowercased()
            .trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
    }

    private static func clampSuggestion(_ text: String, maxCharacters: Int) -> String {
        guard text.count > maxCharacters else {
            return text
        }

        let prefix = String(text.prefix(maxCharacters))
        if let lastSpace = prefix.lastIndex(of: " ") {
            return String(prefix[..<lastSpace]).trimmingCharacters(in: .whitespacesAndNewlines)
        }

        return prefix.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func lengthGuidance(for typedContext: String) -> SuggestionLengthGuidance {
        let length = typedContext.count

        switch length {
        case ..<30:
            return .init(description: "Usually keep it brief.", maxCharacters: 36)
        case ..<80:
            return .init(description: "Usually keep it short, but finish a natural thought if needed.", maxCharacters: 56)
        case ..<160:
            return .init(description: "You can be fuller when the continuation is obvious.", maxCharacters: 220)
        default:
            return .init(description: "Adapt intelligently to the draft; a short paragraph is okay only when clearly warranted.", maxCharacters: 420)
        }
    }

    private struct SuggestionLengthGuidance {
        let description: String
        let maxCharacters: Int
    }

    private static func parseErrorMessage(from data: Data) -> String? {
        guard
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let error = json["error"] as? [String: Any]
        else {
            return nil
        }

        return error["message"] as? String
    }

    private static func extractResponseText(from response: GenerateContentResponse) -> String? {
        for candidate in response.candidates {
            for part in candidate.content.parts {
                if let text = part.text?.trimmingCharacters(in: .whitespacesAndNewlines),
                   text.isEmpty == false {
                    return text
                }
            }
        }

        return nil
    }
}

private struct GenerateContentRequest: Encodable {
    let contents: [RequestContent]
    let generationConfig: GenerationConfig

    struct RequestContent: Encodable {
        let role: String
        let parts: [Part]
    }

    struct Part: Encodable {
        let text: String
    }

    struct GenerationConfig: Encodable {
        let temperature: Double
        let maxOutputTokens: Int
        let thinkingConfig: ThinkingConfig?
    }

    struct ThinkingConfig: Encodable {
        let thinkingLevel: String
    }
}

private struct GenerateContentResponse: Decodable {
    let candidates: [Candidate]

    struct Candidate: Decodable {
        let content: Content
    }

    struct Content: Decodable {
        let parts: [Part]
    }

    struct Part: Decodable {
        let text: String?
    }
}
