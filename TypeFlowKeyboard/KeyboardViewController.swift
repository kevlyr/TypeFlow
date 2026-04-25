import UIKit

final class KeyboardViewController: UIInputViewController {
    private enum KeyboardMode {
        case letters
        case numbers
        case symbols
    }

    private struct KeyboardRowLayout {
        let leadingInset: CGFloat
        let trailingInset: CGFloat
        let keyWidths: [CGFloat]
        let height: CGFloat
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
    private let toneContainer = UIView()
    private let toneStack = UIStackView()
    private let statusContainer = UIView()
    private let statusLabel = UILabel()
    private let keyboardRowsStack = UIStackView()

    private var suggestionButtons: [UIButton] = []
    private var rowStacks: [UIStackView] = []
    private var currentMode: KeyboardMode = .letters
    private var isShiftEnabled = true
    private var lastRenderedWidth: CGFloat = 0
    private var selectedToneID = "auto" {
        didSet { reloadToneButtons() }
    }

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
    private var currentSuggestionContext = ""
    private var suggestionHistory: [String] = []
    private var currentSuggestionIndex = 0
    private var prefetchedSuggestion: String?
    private var pendingAdvanceToPrefetch = false
    private var prefetchTask: Task<Void, Never>?
    private var deleteRepeatTimer: Timer?
    private var deleteHoldStartTime: Date?
    private weak var deleteButton: UIButton?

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

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let width = view.bounds.width.rounded(.down)
        if abs(width - lastRenderedWidth) > 1 {
            lastRenderedWidth = width
            renderKeyboard()
        }
    }

    private func setupLayout() {
        view.backgroundColor = UIColor(red: 0.81, green: 0.84, blue: 0.89, alpha: 1.0)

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

        suggestionContainer.backgroundColor = UIColor(white: 1.0, alpha: 0.95)
        suggestionContainer.layer.cornerRadius = 12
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

        let swipeLeft = UISwipeGestureRecognizer(target: self, action: #selector(handleSuggestionSwipe(_:)))
        swipeLeft.direction = .left
        suggestionContainer.addGestureRecognizer(swipeLeft)

        let swipeRight = UISwipeGestureRecognizer(target: self, action: #selector(handleSuggestionSwipe(_:)))
        swipeRight.direction = .right
        suggestionContainer.addGestureRecognizer(swipeRight)

        toneContainer.backgroundColor = .clear
        toneStack.axis = .horizontal
        toneStack.spacing = 6
        toneStack.alignment = .fill
        toneStack.distribution = .fillEqually
        toneStack.translatesAutoresizingMaskIntoConstraints = false
        toneContainer.addSubview(toneStack)

        NSLayoutConstraint.activate([
            toneStack.leadingAnchor.constraint(equalTo: toneContainer.leadingAnchor),
            toneStack.trailingAnchor.constraint(equalTo: toneContainer.trailingAnchor),
            toneStack.topAnchor.constraint(equalTo: toneContainer.topAnchor),
            toneStack.bottomAnchor.constraint(equalTo: toneContainer.bottomAnchor),
            toneContainer.heightAnchor.constraint(equalToConstant: 30)
        ])

        statusContainer.backgroundColor = UIColor.white.withAlphaComponent(0.92)
        statusContainer.layer.cornerRadius = 12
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
        rootStack.addArrangedSubview(toneContainer)
        rootStack.addArrangedSubview(statusContainer)
        rootStack.addArrangedSubview(keyboardRowsStack)
    }

    private func renderKeyboard() {
        rowStacks.forEach { row in
            keyboardRowsStack.removeArrangedSubview(row)
            row.removeFromSuperview()
        }
        rowStacks.removeAll()

        let layout = makeKeyboardLayout(for: currentMode)

        for (index, row) in keyRows(for: currentMode).enumerated() {
            let rowLayout = layout[index]
            let rowStack = UIStackView()
            rowStack.axis = .horizontal
            rowStack.spacing = 6
            rowStack.alignment = .fill
            rowStack.distribution = .fill

            let leadingSpacer = makeRowSpacer(width: rowLayout.leadingInset)
            rowStack.addArrangedSubview(leadingSpacer)

            for (keyIndex, key) in row.enumerated() {
                let button = makeKeyButton(for: key)
                rowStack.addArrangedSubview(button)
                button.widthAnchor.constraint(equalToConstant: rowLayout.keyWidths[keyIndex]).isActive = true
            }

            let trailingSpacer = makeRowSpacer(width: rowLayout.trailingInset)
            rowStack.addArrangedSubview(trailingSpacer)

            rowStack.heightAnchor.constraint(equalToConstant: rowLayout.height).isActive = true
            keyboardRowsStack.addArrangedSubview(rowStack)
            rowStacks.append(rowStack)
        }
        reloadToneButtons()
    }

    private func makeRowSpacer(width: CGFloat) -> UIView {
        let spacer = UIView()
        spacer.translatesAutoresizingMaskIntoConstraints = false
        spacer.widthAnchor.constraint(equalToConstant: width).isActive = true
        return spacer
    }

    private func makeKeyboardLayout(for mode: KeyboardMode) -> [KeyboardRowLayout] {
        let totalWidth = max(320, view.bounds.width - 12)
        let gap: CGFloat = 6
        let rowHeight: CGFloat = 48

        let topKeyWidth = floor((totalWidth - gap * 9) / 10)

        switch mode {
        case .letters:
            let row1 = KeyboardRowLayout(
                leadingInset: 0,
                trailingInset: 0,
                keyWidths: Array(repeating: topKeyWidth, count: 10),
                height: rowHeight
            )

            let row2Inset = floor((totalWidth - (topKeyWidth * 9 + gap * 8)) / 2)
            let row2 = KeyboardRowLayout(
                leadingInset: row2Inset,
                trailingInset: row2Inset,
                keyWidths: Array(repeating: topKeyWidth, count: 9),
                height: rowHeight
            )

            let wideModifier = floor(topKeyWidth * 1.42)
            let row3CoreWidth = wideModifier * 2 + topKeyWidth * 7 + gap * 8
            let row3Inset = floor(max(0, (totalWidth - row3CoreWidth) / 2))
            let row3 = KeyboardRowLayout(
                leadingInset: row3Inset,
                trailingInset: row3Inset,
                keyWidths: [wideModifier] + Array(repeating: topKeyWidth, count: 7) + [wideModifier],
                height: rowHeight
            )

            let small = floor(topKeyWidth * 1.28)
            let globe = small
            let returnKey = floor(topKeyWidth * 1.62)
            let space = max(120, floor(totalWidth - small - globe - returnKey - gap * 3))
            let row4 = KeyboardRowLayout(
                leadingInset: 0,
                trailingInset: 0,
                keyWidths: [small, globe, space, returnKey],
                height: rowHeight
            )

            return [row1, row2, row3, row4]

        case .numbers:
            let row1 = KeyboardRowLayout(
                leadingInset: 0,
                trailingInset: 0,
                keyWidths: Array(repeating: topKeyWidth, count: 10),
                height: rowHeight
            )

            let row2 = KeyboardRowLayout(
                leadingInset: 0,
                trailingInset: 0,
                keyWidths: Array(repeating: topKeyWidth, count: 10),
                height: rowHeight
            )

            let wideModifier = floor(topKeyWidth * 1.42)
            let row3Width = wideModifier * 2 + topKeyWidth * 5 + gap * 6
            let row3Inset = floor(max(0, (totalWidth - row3Width) / 2))
            let row3 = KeyboardRowLayout(
                leadingInset: row3Inset,
                trailingInset: row3Inset,
                keyWidths: [wideModifier] + Array(repeating: topKeyWidth, count: 5) + [wideModifier],
                height: rowHeight
            )

            let small = floor(topKeyWidth * 1.28)
            let globe = small
            let returnKey = floor(topKeyWidth * 1.62)
            let space = max(120, floor(totalWidth - small - globe - returnKey - gap * 3))
            let row4 = KeyboardRowLayout(
                leadingInset: 0,
                trailingInset: 0,
                keyWidths: [small, globe, space, returnKey],
                height: rowHeight
            )

            return [row1, row2, row3, row4]

        case .symbols:
            let row1 = KeyboardRowLayout(
                leadingInset: 0,
                trailingInset: 0,
                keyWidths: Array(repeating: topKeyWidth, count: 10),
                height: rowHeight
            )

            let row2 = KeyboardRowLayout(
                leadingInset: 0,
                trailingInset: 0,
                keyWidths: Array(repeating: topKeyWidth, count: 10),
                height: rowHeight
            )

            let wideModifier = floor(topKeyWidth * 1.42)
            let row3Width = wideModifier * 2 + topKeyWidth * 5 + gap * 6
            let row3Inset = floor(max(0, (totalWidth - row3Width) / 2))
            let row3 = KeyboardRowLayout(
                leadingInset: row3Inset,
                trailingInset: row3Inset,
                keyWidths: [wideModifier] + Array(repeating: topKeyWidth, count: 5) + [wideModifier],
                height: rowHeight
            )

            let small = floor(topKeyWidth * 1.28)
            let globe = small
            let returnKey = floor(topKeyWidth * 1.62)
            let space = max(120, floor(totalWidth - small - globe - returnKey - gap * 3))
            let row4 = KeyboardRowLayout(
                leadingInset: 0,
                trailingInset: 0,
                keyWidths: [small, globe, space, returnKey],
                height: rowHeight
            )

            return [row1, row2, row3, row4]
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
        let isSpecial = specialKeyIDs.contains(key.id)
        button.backgroundColor = isSpecial
            ? UIColor(red: 0.70, green: 0.74, blue: 0.80, alpha: 1.0)
            : UIColor(white: 0.985, alpha: 1.0)
        button.layer.cornerRadius = 8
        button.layer.borderWidth = 0.5
        button.layer.borderColor = UIColor(white: 0.73, alpha: 0.7).cgColor
        button.layer.shadowColor = UIColor.black.withAlphaComponent(0.10).cgColor
        button.layer.shadowOpacity = 1
        button.layer.shadowOffset = CGSize(width: 0, height: 1)
        button.layer.shadowRadius = 1
        button.setTitleColor(.label, for: .normal)
        button.titleLabel?.font = UIFont.systemFont(ofSize: 18, weight: .regular)

        if let systemImage = key.systemImage {
            button.setImage(UIImage(systemName: systemImage), for: .normal)
            button.tintColor = .label
        } else {
            button.setTitle(key.title, for: .normal)
        }

        button.addTarget(self, action: #selector(handleKeyPress(_:)), for: .touchUpInside)

        if key.id == "delete" {
            let longPress = UILongPressGestureRecognizer(target: self, action: #selector(handleDeleteLongPress(_:)))
            longPress.minimumPressDuration = 0.35
            longPress.cancelsTouchesInView = false
            button.addGestureRecognizer(longPress)
            deleteButton = button
        }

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

    @objc private func handleSuggestionSwipe(_ gesture: UISwipeGestureRecognizer) {
        switch gesture.direction {
        case .left:
            showNextSuggestionFromCarousel()
        case .right:
            showPreviousSuggestionFromCarousel()
        default:
            break
        }
    }

    private func reloadToneButtons() {
        toneStack.arrangedSubviews.forEach {
            toneStack.removeArrangedSubview($0)
            $0.removeFromSuperview()
        }

        for tone in KeyboardSettings.quickToneOptions {
            let button = UIButton(type: .system)
            button.setTitle(tone.displayName, for: .normal)
            button.titleLabel?.font = UIFont.systemFont(ofSize: 12, weight: .medium)
            button.layer.cornerRadius = 8
            button.layer.borderWidth = 0.5
            button.layer.borderColor = UIColor.systemGray4.cgColor
            let isSelected = tone.id == selectedToneID
            button.backgroundColor = isSelected ? UIColor.white : UIColor.white.withAlphaComponent(0.72)
            button.setTitleColor(isSelected ? .label : .secondaryLabel, for: .normal)
            button.addAction(UIAction { [weak self] _ in
                self?.selectedToneID = tone.id
                self?.suggestions = []
                self?.scheduleSuggestionsIfNeeded(force: true)
            }, for: .touchUpInside)
            toneStack.addArrangedSubview(button)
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
            resetSuggestionCarousel()
            suggestions = []
            statusMessage = SuggestionError.missingOpenAccess.localizedDescription
            return
        }

        let settings = settingsStore.load()
        if settings.apiKey.isEmpty {
            resetSuggestionCarousel()
            suggestions = []
            statusMessage = SuggestionError.missingAPIKey.localizedDescription
            return
        }

        if meaningfulContext(from: textDocumentProxy.documentContextBeforeInput) == nil {
            resetSuggestionCarousel()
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
            guard deleteRepeatTimer == nil else { return }
            deleteOnce()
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

    @objc private func handleDeleteLongPress(_ gesture: UILongPressGestureRecognizer) {
        switch gesture.state {
        case .began:
            startDeleteRepeat()
        case .ended, .cancelled, .failed:
            stopDeleteRepeat()
        default:
            break
        }
    }

    private func startDeleteRepeat() {
        stopDeleteRepeat()
        deleteHoldStartTime = Date()
        deleteRepeatTimer = Timer.scheduledTimer(withTimeInterval: 0.09, repeats: true) { [weak self] _ in
            self?.handleRepeatedDeleteTick()
        }
    }

    private func stopDeleteRepeat() {
        deleteRepeatTimer?.invalidate()
        deleteRepeatTimer = nil
        deleteHoldStartTime = nil
    }

    private func handleRepeatedDeleteTick() {
        let heldDuration = Date().timeIntervalSince(deleteHoldStartTime ?? Date())
        if heldDuration > 1.0 {
            deleteWordChunk()
        } else {
            deleteOnce()
        }
    }

    private func deleteOnce() {
        textDocumentProxy.deleteBackward()
        scheduleSuggestionsIfNeeded(force: true)
    }

    private func deleteWordChunk() {
        let context = textDocumentProxy.documentContextBeforeInput ?? ""
        let trailingWhitespaceCount = context.reversed().prefix { $0.isWhitespace }.count
        let trimmedContext = String(context.dropLast(trailingWhitespaceCount))
        let lastTokenCount = trimmedContext.reversed().prefix { !$0.isWhitespace }.count
        let deleteCount = max(1, trailingWhitespaceCount + max(1, lastTokenCount))

        for _ in 0..<deleteCount {
            textDocumentProxy.deleteBackward()
        }

        scheduleSuggestionsIfNeeded(force: true)
    }

    private func scheduleSuggestionsIfNeeded(force: Bool = false) {
        guard hasFullAccess else {
            resetSuggestionCarousel()
            suggestions = []
            statusMessage = SuggestionError.missingOpenAccess.localizedDescription
            return
        }

        var settings = settingsStore.load()
        guard settings.apiKey.isEmpty == false else {
            resetSuggestionCarousel()
            suggestions = []
            statusMessage = SuggestionError.missingAPIKey.localizedDescription
            return
        }

        if let tone = KeyboardSettings.quickToneOptions.first(where: { $0.id == selectedToneID }),
           tone.id != "auto" {
            let baseTone = settings.optionalTone.trimmingCharacters(in: .whitespacesAndNewlines)
            settings.optionalTone = baseTone.isEmpty ? tone.promptHint : "\(baseTone) \(tone.promptHint)"
        }

        guard let context = meaningfulContext(from: textDocumentProxy.documentContextBeforeInput) else {
            lastObservedContext = ""
            resetSuggestionCarousel()
            suggestions = []
            statusMessage = SuggestionError.missingContext.localizedDescription
            return
        }

        if context != currentSuggestionContext {
            resetSuggestionCarousel()
            currentSuggestionContext = context
        }

        if force == false, context == lastObservedContext {
            return
        }
        lastObservedContext = context

        if let cached = suggestionsCache[context] {
            applyInitialSuggestionResults(cached, for: context, settings: settings)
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
                let results = try await client.fetchSuggestions(
                    typedContext: context,
                    settings: settings,
                    excludedSuggestions: self.suggestionHistory
                )
                guard Task.isCancelled == false else { return }

                await MainActor.run {
                    if self.meaningfulContext(from: self.textDocumentProxy.documentContextBeforeInput) == context {
                        self.applyInitialSuggestionResults(results, for: context, settings: settings)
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

    private func applyInitialSuggestionResults(_ results: [String], for context: String, settings: KeyboardSettings) {
        guard let first = results.first else { return }
        currentSuggestionContext = context
        suggestionHistory = [first]
        currentSuggestionIndex = 0
        prefetchedSuggestion = nil
        suggestions = [first]
        suggestionsCache[context] = [first]
        prefetchNextSuggestion(for: context, settings: settings)
    }

    private func prefetchNextSuggestion(for context: String, settings: KeyboardSettings) {
        guard currentSuggestionContext == context else { return }
        guard prefetchedSuggestion == nil else { return }

        prefetchTask?.cancel()
        let exclusions = suggestionHistory

        prefetchTask = Task { [weak self] in
            guard let self else { return }
            do {
                let results = try await client.fetchSuggestions(
                    typedContext: context,
                    settings: settings,
                    excludedSuggestions: exclusions
                )
                guard Task.isCancelled == false else { return }
                guard let next = results.first else { return }

                await MainActor.run {
                    guard self.currentSuggestionContext == context else { return }
                    guard self.suggestionHistory.contains(next) == false else { return }
                    self.prefetchedSuggestion = next
                    if self.pendingAdvanceToPrefetch {
                        self.pendingAdvanceToPrefetch = false
                        self.showNextSuggestionFromCarousel()
                    }
                }
            } catch {
                guard Task.isCancelled == false else { return }
            }
        }
    }

    private func showNextSuggestionFromCarousel() {
        guard currentSuggestionContext.isEmpty == false else { return }

        if currentSuggestionIndex + 1 < suggestionHistory.count {
            currentSuggestionIndex += 1
            suggestions = [suggestionHistory[currentSuggestionIndex]]
            statusMessage = nil
            return
        }

        if let prefetchedSuggestion {
            suggestionHistory.append(prefetchedSuggestion)
            currentSuggestionIndex = suggestionHistory.count - 1
            suggestions = [prefetchedSuggestion]
            self.prefetchedSuggestion = nil
            statusMessage = nil

            var settings = settingsStore.load()
            if let tone = KeyboardSettings.quickToneOptions.first(where: { $0.id == selectedToneID }),
               tone.id != "auto" {
                let baseTone = settings.optionalTone.trimmingCharacters(in: .whitespacesAndNewlines)
                settings.optionalTone = baseTone.isEmpty ? tone.promptHint : "\(baseTone) \(tone.promptHint)"
            }
            prefetchNextSuggestion(for: currentSuggestionContext, settings: settings)
            return
        }

        statusMessage = "Loading another option…"
        pendingAdvanceToPrefetch = true
        var settings = settingsStore.load()
        if let tone = KeyboardSettings.quickToneOptions.first(where: { $0.id == selectedToneID }),
           tone.id != "auto" {
            let baseTone = settings.optionalTone.trimmingCharacters(in: .whitespacesAndNewlines)
            settings.optionalTone = baseTone.isEmpty ? tone.promptHint : "\(baseTone) \(tone.promptHint)"
        }
        prefetchNextSuggestion(for: currentSuggestionContext, settings: settings)
    }

    private func showPreviousSuggestionFromCarousel() {
        guard currentSuggestionIndex > 0 else { return }
        currentSuggestionIndex -= 1
        suggestions = [suggestionHistory[currentSuggestionIndex]]
        statusMessage = nil
    }

    private func resetSuggestionCarousel() {
        prefetchTask?.cancel()
        prefetchTask = nil
        currentSuggestionContext = ""
        suggestionHistory = []
        currentSuggestionIndex = 0
        prefetchedSuggestion = nil
        pendingAdvanceToPrefetch = false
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
