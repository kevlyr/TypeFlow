import UIKit

final class KeyboardViewController: UIInputViewController {
    private enum KeyboardMode {
        case letters
        case numbers
        case symbols
    }

    private struct KeySpec {
        let id: String
        let title: String?
        let systemImage: String?
        let widthMultiplier: CGFloat?
        let fixedWidth: CGFloat?

        init(
            id: String,
            title: String? = nil,
            systemImage: String? = nil,
            widthMultiplier: CGFloat? = nil,
            fixedWidth: CGFloat? = nil
        ) {
            self.id = id
            self.title = title
            self.systemImage = systemImage
            self.widthMultiplier = widthMultiplier
            self.fixedWidth = fixedWidth
        }
    }

    private let settingsStore = SharedSettingsStore.shared
    private let client = GeminiClient()

    private let rootStack = UIStackView()
    private let suggestionContainer = UIView()
    private let suggestionStack = UIStackView()
    private let statusContainer = UIView()
    private let statusLabel = UILabel()
    private let keyboardRowsStack = UIStackView()

    private var suggestionButtons: [UIButton] = []
    private var rowStacks: [UIStackView] = []
    private var currentMode: KeyboardMode = .letters
    private var isShiftEnabled = true

    private var suggestions: [String] = [] {
        didSet { reloadSuggestions() }
    }

    private var statusMessage: String? {
        didSet { reloadSuggestions() }
    }

    private var fetchTask: Task<Void, Never>?
    private var debounceTask: Task<Void, Never>?
    private var suggestionsCache: [String: [String]] = [:]
    private var lastRequestedContext = ""
    private var lastObservedContext = ""

    override func viewDidLoad() {
        super.viewDidLoad()
        setupLayout()
        renderKeyboard()
        refreshSuggestionBar()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        fetchTask?.cancel()
        debounceTask?.cancel()
    }

    override func textDidChange(_ textInput: UITextInput?) {
        super.textDidChange(textInput)
        scheduleSuggestionsIfNeeded()
    }

    private func setupLayout() {
        view.backgroundColor = UIColor(red: 0.82, green: 0.84, blue: 0.88, alpha: 1.0)

        rootStack.axis = .vertical
        rootStack.spacing = 8
        rootStack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(rootStack)

        NSLayoutConstraint.activate([
            rootStack.topAnchor.constraint(equalTo: view.topAnchor, constant: 6),
            rootStack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 6),
            rootStack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -6),
            rootStack.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -6)
        ])

        suggestionContainer.backgroundColor = .white
        suggestionContainer.layer.cornerRadius = 10
        suggestionContainer.layer.borderWidth = 0.5
        suggestionContainer.layer.borderColor = UIColor.systemGray4.cgColor
        suggestionContainer.heightAnchor.constraint(equalToConstant: 38).isActive = true

        suggestionStack.axis = .horizontal
        suggestionStack.spacing = 0
        suggestionStack.distribution = .fill
        suggestionStack.translatesAutoresizingMaskIntoConstraints = false
        suggestionContainer.addSubview(suggestionStack)

        NSLayoutConstraint.activate([
            suggestionStack.leadingAnchor.constraint(equalTo: suggestionContainer.leadingAnchor),
            suggestionStack.trailingAnchor.constraint(equalTo: suggestionContainer.trailingAnchor),
            suggestionStack.topAnchor.constraint(equalTo: suggestionContainer.topAnchor),
            suggestionStack.bottomAnchor.constraint(equalTo: suggestionContainer.bottomAnchor)
        ])

        statusContainer.backgroundColor = UIColor.white.withAlphaComponent(0.92)
        statusContainer.layer.cornerRadius = 10
        statusContainer.isHidden = true

        statusLabel.font = UIFont.systemFont(ofSize: 13)
        statusLabel.numberOfLines = 0
        statusLabel.lineBreakMode = .byWordWrapping
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        statusContainer.addSubview(statusLabel)

        NSLayoutConstraint.activate([
            statusLabel.leadingAnchor.constraint(equalTo: statusContainer.leadingAnchor, constant: 12),
            statusLabel.trailingAnchor.constraint(equalTo: statusContainer.trailingAnchor, constant: -12),
            statusLabel.topAnchor.constraint(equalTo: statusContainer.topAnchor, constant: 8),
            statusLabel.bottomAnchor.constraint(equalTo: statusContainer.bottomAnchor, constant: -8)
        ])

        keyboardRowsStack.axis = .vertical
        keyboardRowsStack.spacing = 8

        rootStack.addArrangedSubview(suggestionContainer)
        rootStack.addArrangedSubview(statusContainer)
        rootStack.addArrangedSubview(keyboardRowsStack)
    }

    private func renderKeyboard() {
        rowStacks.forEach { row in
            keyboardRowsStack.removeArrangedSubview(row)
            row.removeFromSuperview()
        }
        rowStacks.removeAll()

        for row in keyRows(for: currentMode) {
            let rowStack = UIStackView()
            rowStack.axis = .horizontal
            rowStack.spacing = 6
            rowStack.alignment = .fill
            rowStack.distribution = .fill

            for key in row {
                let button = makeKeyButton(for: key)
                rowStack.addArrangedSubview(button)

                if let multiplier = key.widthMultiplier {
                    button.widthAnchor.constraint(equalTo: rowStack.heightAnchor, multiplier: multiplier).isActive = true
                }

                if let fixedWidth = key.fixedWidth {
                    button.widthAnchor.constraint(equalToConstant: fixedWidth).isActive = true
                }
            }

            rowStack.heightAnchor.constraint(equalToConstant: 42).isActive = true
            keyboardRowsStack.addArrangedSubview(rowStack)
            rowStacks.append(rowStack)
        }
    }

    private func keyRows(for mode: KeyboardMode) -> [[KeySpec]] {
        switch mode {
        case .letters:
            return [
                letterRow("qwertyuiop"),
                letterRow("asdfghjkl"),
                [
                    .init(id: "shift", systemImage: isShiftEnabled ? "shift.fill" : "shift", widthMultiplier: 1.25),
                    .init(id: "z", title: visibleLetter("z")),
                    .init(id: "x", title: visibleLetter("x")),
                    .init(id: "c", title: visibleLetter("c")),
                    .init(id: "v", title: visibleLetter("v")),
                    .init(id: "b", title: visibleLetter("b")),
                    .init(id: "n", title: visibleLetter("n")),
                    .init(id: "m", title: visibleLetter("m")),
                    .init(id: "delete", systemImage: "delete.left", widthMultiplier: 1.25)
                ],
                [
                    .init(id: "modeNumbers", title: "123", widthMultiplier: 1.35),
                    .init(id: "nextKeyboard", systemImage: "globe", widthMultiplier: 1.15),
                    .init(id: "space", title: "space", widthMultiplier: 4.9),
                    .init(id: "return", title: "return", widthMultiplier: 1.45)
                ]
            ]
        case .numbers:
            return [
                simpleRow(["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"]),
                simpleRow(["-", "/", ":", ";", "(", ")", "$", "&", "@", "\""]),
                [
                    .init(id: "modeSymbols", title: "#+=", widthMultiplier: 1.25),
                    .init(id: ".", title: "."),
                    .init(id: ",", title: ","),
                    .init(id: "?", title: "?"),
                    .init(id: "!", title: "!"),
                    .init(id: "'", title: "'"),
                    .init(id: "delete", systemImage: "delete.left", widthMultiplier: 1.25)
                ],
                [
                    .init(id: "modeLetters", title: "ABC", widthMultiplier: 1.35),
                    .init(id: "nextKeyboard", systemImage: "globe", widthMultiplier: 1.15),
                    .init(id: "space", title: "space", widthMultiplier: 4.9),
                    .init(id: "return", title: "return", widthMultiplier: 1.45)
                ]
            ]
        case .symbols:
            return [
                simpleRow(["[", "]", "{", "}", "#", "%", "^", "*", "+", "="]),
                simpleRow(["_", "\\", "|", "~", "<", ">", "€", "£", "¥", "•"]),
                [
                    .init(id: "modeNumbers", title: "123", widthMultiplier: 1.25),
                    .init(id: ".", title: "."),
                    .init(id: ",", title: ","),
                    .init(id: "?", title: "?"),
                    .init(id: "!", title: "!"),
                    .init(id: "'", title: "'"),
                    .init(id: "delete", systemImage: "delete.left", widthMultiplier: 1.25)
                ],
                [
                    .init(id: "modeLetters", title: "ABC", widthMultiplier: 1.35),
                    .init(id: "nextKeyboard", systemImage: "globe", widthMultiplier: 1.15),
                    .init(id: "space", title: "space", widthMultiplier: 4.9),
                    .init(id: "return", title: "return", widthMultiplier: 1.45)
                ]
            ]
        }
    }

    private func letterRow(_ letters: String) -> [KeySpec] {
        letters.map { .init(id: String($0), title: visibleLetter(String($0))) }
    }

    private func simpleRow(_ keys: [String]) -> [KeySpec] {
        keys.map { .init(id: $0, title: $0) }
    }

    private func visibleLetter(_ value: String) -> String {
        isShiftEnabled ? value.uppercased() : value.lowercased()
    }

    private func makeKeyButton(for key: KeySpec) -> UIButton {
        let button = UIButton(type: .system)
        button.accessibilityIdentifier = key.id
        button.backgroundColor = specialKeyIDs.contains(key.id)
            ? UIColor(red: 0.68, green: 0.71, blue: 0.77, alpha: 1.0)
            : .white
        button.layer.cornerRadius = 6
        button.layer.shadowColor = UIColor.black.withAlphaComponent(0.2).cgColor
        button.layer.shadowOpacity = 1
        button.layer.shadowOffset = CGSize(width: 0, height: 1)
        button.layer.shadowRadius = 0
        button.setTitleColor(.label, for: .normal)
        button.titleLabel?.font = UIFont.systemFont(ofSize: 22)

        if let systemImage = key.systemImage {
            button.setImage(UIImage(systemName: systemImage), for: .normal)
            button.tintColor = .label
        } else {
            button.setTitle(key.title, for: .normal)
        }

        button.addTarget(self, action: #selector(handleKeyPress(_:)), for: .touchUpInside)
        return button
    }

    private var specialKeyIDs: Set<String> {
        ["shift", "delete", "modeNumbers", "modeSymbols", "modeLetters", "nextKeyboard", "return"]
    }

    private func reloadSuggestions() {
        reloadStatusMessage()

        suggestionStack.arrangedSubviews.forEach {
            suggestionStack.removeArrangedSubview($0)
            $0.removeFromSuperview()
        }
        suggestionButtons.removeAll()

        if suggestions.isEmpty {
            addSuggestionPlaceholder(text: "typeflow suggestions ready")
            return
        }

        if let suggestion = suggestions.first {
            let button = UIButton(type: .system)
            var configuration = UIButton.Configuration.plain()
            configuration.title = suggestion
            configuration.contentInsets = .init(top: 8, leading: 12, bottom: 8, trailing: 12)
            configuration.baseForegroundColor = .label
            button.configuration = configuration
            button.titleLabel?.font = UIFont.systemFont(ofSize: 16)
            button.titleLabel?.lineBreakMode = .byTruncatingTail
            button.contentHorizontalAlignment = .center
            button.backgroundColor = .white
            button.addAction(UIAction { [weak self] _ in
                self?.insertSuggestion(suggestion)
            }, for: .touchUpInside)
            suggestionStack.addArrangedSubview(button)
            suggestionButtons.append(button)
        }
    }

    private func reloadStatusMessage() {
        let message = statusMessage?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let shouldShow = message.isEmpty == false
        statusContainer.isHidden = !shouldShow
        statusLabel.text = message
        statusLabel.textColor = message.contains("Thinking") ? .secondaryLabel : .systemRed
    }

    private func addSuggestionPlaceholder(text: String) {
        let label = UILabel()
        label.text = text
        label.textColor = .secondaryLabel
        label.font = UIFont.systemFont(ofSize: 14)
        label.textAlignment = .center
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.75
        suggestionStack.addArrangedSubview(label)
    }

    private func refreshSuggestionBar() {
        if hasFullAccess == false {
            suggestions = []
            statusMessage = SuggestionError.missingOpenAccess.localizedDescription
            return
        }

        let settings = settingsStore.load()
        if settings.apiKey.isEmpty {
            suggestions = []
            statusMessage = SuggestionError.missingAPIKey.localizedDescription
            return
        }

        if meaningfulContext(from: textDocumentProxy.documentContextBeforeInput) == nil {
            suggestions = []
            statusMessage = SuggestionError.missingContext.localizedDescription
            return
        }

        statusMessage = suggestions.isEmpty ? "Thinking…" : nil
        scheduleSuggestionsIfNeeded()
    }

    @objc private func handleKeyPress(_ sender: UIButton) {
        guard let key = sender.accessibilityIdentifier else { return }

        switch key {
        case "shift":
            isShiftEnabled.toggle()
            if currentMode == .letters {
                renderKeyboard()
            }
        case "delete":
            textDocumentProxy.deleteBackward()
            scheduleSuggestionsIfNeeded(force: true)
        case "space":
            textDocumentProxy.insertText(" ")
            if currentMode == .letters, isShiftEnabled {
                isShiftEnabled = false
                renderKeyboard()
            }
            scheduleSuggestionsIfNeeded(force: true)
        case "return":
            textDocumentProxy.insertText("\n")
            scheduleSuggestionsIfNeeded(force: true)
        case "nextKeyboard":
            advanceToNextInputMode()
        case "modeNumbers":
            currentMode = .numbers
            renderKeyboard()
        case "modeSymbols":
            currentMode = .symbols
            renderKeyboard()
        case "modeLetters":
            currentMode = .letters
            renderKeyboard()
        default:
            let text = currentMode == .letters ? visibleLetter(key) : key
            textDocumentProxy.insertText(text)
            if currentMode == .letters, isShiftEnabled {
                isShiftEnabled = false
                renderKeyboard()
            }
            scheduleSuggestionsIfNeeded(force: false)
        }
    }

    private func scheduleSuggestionsIfNeeded(force: Bool = false) {
        guard hasFullAccess else {
            suggestions = []
            statusMessage = SuggestionError.missingOpenAccess.localizedDescription
            return
        }

        let settings = settingsStore.load()
        guard settings.apiKey.isEmpty == false else {
            suggestions = []
            statusMessage = SuggestionError.missingAPIKey.localizedDescription
            return
        }

        guard let context = meaningfulContext(from: textDocumentProxy.documentContextBeforeInput) else {
            lastObservedContext = ""
            suggestions = []
            statusMessage = SuggestionError.missingContext.localizedDescription
            return
        }

        if force == false, context == lastObservedContext {
            return
        }
        lastObservedContext = context

        if let cached = suggestionsCache[context] {
            suggestions = cached
            statusMessage = nil
            return
        }

        if shouldRequestSuggestions(for: context) == false {
            suggestions = []
            statusMessage = "Keep typing to see smarter completions."
            return
        }

        debounceTask?.cancel()
        statusMessage = "Thinking…"

        debounceTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(900))
            guard Task.isCancelled == false else { return }
            await self?.requestSuggestions(for: context, settings: settings)
        }
    }

    @MainActor
    private func requestSuggestions(for context: String, settings: KeyboardSettings) async {
        if context == lastRequestedContext {
            return
        }
        lastRequestedContext = context

        fetchTask?.cancel()
        fetchTask = Task { [weak self] in
            guard let self else { return }

            do {
                let results = try await client.fetchSuggestions(typedContext: context, settings: settings)
                guard Task.isCancelled == false else { return }

                await MainActor.run {
                    self.suggestionsCache[context] = results
                    if self.meaningfulContext(from: self.textDocumentProxy.documentContextBeforeInput) == context {
                        self.suggestions = results
                        self.statusMessage = nil
                    }
                }
            } catch let suggestionError as SuggestionError {
                guard Task.isCancelled == false else { return }
                await MainActor.run {
                    if self.meaningfulContext(from: self.textDocumentProxy.documentContextBeforeInput) == context {
                        self.suggestions = []
                        self.statusMessage = suggestionError.localizedDescription
                    }
                }
            } catch {
                guard Task.isCancelled == false else { return }
                await MainActor.run {
                    if self.meaningfulContext(from: self.textDocumentProxy.documentContextBeforeInput) == context {
                        self.suggestions = []
                        self.statusMessage = "Couldn't load suggestions right now."
                    }
                }
            }
        }
    }

    private func meaningfulContext(from rawContext: String?) -> String? {
        guard let rawContext else { return nil }
        let trimmed = rawContext.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 6 else { return nil }
        return String(trimmed.suffix(400))
    }

    private func shouldRequestSuggestions(for context: String) -> Bool {
        if context.count >= 18 {
            return true
        }

        let components = context.split(whereSeparator: \.isWhitespace)
        if components.count >= 3 {
            return true
        }

        if let last = context.last, [".", "!", "?", ",", ":"].contains(last) {
            return true
        }

        return false
    }

    private func insertSuggestion(_ suggestion: String) {
        let prefix = textDocumentProxy.documentContextBeforeInput ?? ""
        let needsLeadingSpace = prefix.isEmpty == false && prefix.last?.isWhitespace == false
        textDocumentProxy.insertText(needsLeadingSpace ? " \(suggestion)" : suggestion)
    }
}
