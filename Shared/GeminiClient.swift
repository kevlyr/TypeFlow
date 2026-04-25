import Foundation

final class GeminiClient {
    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    func fetchSuggestions(
        typedContext: String,
        settings: KeyboardSettings
    ) async throws -> [String] {
        guard !settings.apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw SuggestionError.missingAPIKey
        }

        let modelName = settings.modelName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? KeyboardSettings.default.modelName
            : settings.modelName.trimmingCharacters(in: .whitespacesAndNewlines)

        let prompt = buildPrompt(
            typedContext: typedContext,
            optionalTone: settings.optionalTone.trimmingCharacters(in: .whitespacesAndNewlines)
        )

        var components = URLComponents(string: "https://generativelanguage.googleapis.com/v1beta/models/\(modelName):generateContent")
        components?.queryItems = [URLQueryItem(name: "key", value: settings.apiKey)]

        guard let url = components?.url else {
            throw SuggestionError.invalidResponse
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(
            GenerateContentRequest(
                contents: [
                    .init(role: "user", parts: [.init(text: prompt)])
                ],
                generationConfig: .init(
                    temperature: 0.8,
                    maxOutputTokens: 120
                )
            )
        )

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

        let envelope: GenerateContentResponse
        do {
            envelope = try JSONDecoder().decode(GenerateContentResponse.self, from: data)
        } catch {
            throw SuggestionError.api("Gemini returned a response we couldn't decode.")
        }

        guard let rawText = envelope.candidates.first?.content.parts.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines),
              rawText.isEmpty == false else {
            throw SuggestionError.api("Gemini returned an empty suggestion payload.")
        }

        let suggestions = try parseSuggestions(from: rawText)

        guard suggestions.isEmpty == false else {
            throw SuggestionError.noSuggestions
        }

        return suggestions
    }

    private func buildPrompt(typedContext: String, optionalTone: String) -> String {
        """
        You are typeflow, an AI writing assistant inside an iOS keyboard. The user is typing in another app. You only know the text immediately before the cursor. Infer the user's likely intent and suggest the best next thing they could say.

        Use cases include professional emails, salary negotiation, playful texts to friends, concise replies, and well-structured AI chatbot prompts.

        Return exactly one directly insertable phrase or sentence as plain text.

        Rules:
        - Suggest complete phrases or sentences, not single words.
        - Make each suggestion directly insertable.
        - Keep each suggestion concise.
        - Do not mention that you lack context.
        - Do not include markdown.
        - Do not include explanations, labels, quotes, or JSON.
        - Infer what the user is trying to do, who they may be writing to if guessable, and whether the situation feels formal, casual, persuasive, emotional, playful, or prompt-engineering-related.
        - Return exactly 1 suggestion.
        - Do not include any preamble like "Here is the response" or "Sure".

        typed_context:
        \(typedContext)

        optional_tone_or_use_case:
        \(optionalTone.isEmpty ? "none" : optionalTone)
        """
    }

    private func parseSuggestions(from rawText: String) throws -> [String] {
        let candidateLines = rawText
            .replacingOccurrences(of: "```", with: "")
            .components(separatedBy: .newlines)
            .map { line in
                line
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .trimmingCharacters(in: CharacterSet(charactersIn: "-*0123456789. ").union(.whitespaces))
                    .trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
            }
            .filter { line in
                let lowered = line.lowercased()
                return !line.isEmpty &&
                    line != "{" &&
                    line != "}" &&
                    line != "[" &&
                    line != "]" &&
                    lowered.contains("json") == false &&
                    lowered.contains("requested") == false &&
                    lowered.contains("here is") == false &&
                    lowered.contains("suggestions") == false
            }

        guard let first = candidateLines.first else {
            throw SuggestionError.invalidResponse
        }

        return [first]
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
