# typeflow

Minimal iOS MVP for a Gemini-powered writing keyboard with a containing app for local configuration.

## Setup

1. Create a Gemini API key in Google AI Studio.
2. Open the project in Xcode.
3. Update signing for the app target and keyboard extension target.
4. If your Apple team rejects the default identifiers, change both bundle IDs and the shared App Group ID to values owned by your team, then keep the App Group value aligned in [Shared/AppConfig.swift](/Users/kevinluo/Documents/Sp26/TypeFlow/Shared/AppConfig.swift), [TypeFlowApp/TypeFlowApp.entitlements](/Users/kevinluo/Documents/Sp26/TypeFlow/TypeFlowApp/TypeFlowApp.entitlements), and [TypeFlowKeyboard/TypeFlowKeyboard.entitlements](/Users/kevinluo/Documents/Sp26/TypeFlow/TypeFlowKeyboard/TypeFlowKeyboard.entitlements).
5. Run the containing app on an iPhone or simulator. A physical device is the most reliable way to test third-party keyboards.
6. Paste your Gemini API key into the `typeflow` app and save.
7. In iOS Settings, enable the `typeflow` keyboard.
8. Turn on `Allow Full Access`.
9. Open a normal text field, switch to `typeflow`, type some context, pause briefly, then tap one of the suggestions shown in the top suggestion bar.

## Notes

- The keyboard only reads `textDocumentProxy.documentContextBeforeInput`.
- Third-party keyboards are unavailable in secure fields, phone-pad fields, and apps that reject custom keyboards.
- Network access from the keyboard depends on `RequestsOpenAccess = true` and the user enabling `Allow Full Access`.
- For MVP simplicity, the Gemini API key is stored locally in an App Group `UserDefaults` container shared between the app and keyboard extension. This is convenient for testing but is not the strongest storage option compared with a Keychain-based design.
- The containing app includes a model picker and a creativity/temperature control for the keyboard request.
- Suggestions are fetched automatically after a short debounce instead of on every keystroke, and recent contexts are cached to reduce duplicate Gemini calls.
