import Foundation

#if canImport(NaturalLanguage)
    import NaturalLanguage
#endif

extension Engine {
    static let openAIChat = "https://api.openai.com/v1/chat/completions"
    static let suggestedChatModel = "gpt-6-luna"
    var legacyOpenAI: Bool {
        endpoint == Self.openAIChat
            && (model == "gpt-4.1" || model == "gpt-4.1-mini" || model.hasPrefix("gpt-4.1-20")
                || model.hasPrefix("gpt-4.1-mini-20"))
    }
}

// Cleanup is a separate operation. Choosing a different action never silently
// changes the provider, even if the configured provider was removed.
struct EditingPlan: Equatable {
    var action: EditAction
    var choice: Engine?
    var target: String
    var targetCode = ""

    // Use a confident local match only as a same-language shortcut. For short,
    // ambiguous or mixed inputs the selected model resolves it in one request.
    private func isTargetLanguage(_ text: String) -> Bool {
        #if canImport(NaturalLanguage)
            guard !targetCode.isEmpty, text.filter({ $0.isLetter }).count >= 12 else { return false }
            let detector = NLLanguageRecognizer()
            detector.processString(text)
            let scores = detector.languageHypotheses(withMaximum: 2)
            return scores.contains { language, score in language.rawValue == targetCode && score >= 0.92 }
        #else
            return false
        #endif
    }
    var translation = TranslationOptions()
    init(source: String, preferred: Engine, action: EditAction?) {
        self.action = action ?? .fix
        choice = preferred.kind == .rules ? nil : preferred
        target = ""
    }

    var engine: Engine? { action == .tidy ? .rules : choice }
    var online: Bool { engine?.remote == true }

    func execute(
        source: String, canConnect: Bool, persian: Bool,
        onDevice: (String, String) async throws -> String,
        remote: (Engine, String, String) async throws -> String
    ) async throws -> String {
        guard !source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw EditError.empty }
        guard source.count <= 8000, source.utf8.count <= 48000 else { throw EditError.large }
        guard let engine else { throw EditError.noEngine }
        try Task.checkCancellation()
        let text: String
        let prompt = action.instruction(target: target, options: translation, sameLanguage: isTargetLanguage(source))
        switch engine.kind {
        case .rules:
            guard action == .tidy else { throw EditError.noEngine }
            text = Writing.normalize(source, persian: persian)
        case .apple:
            text = try await onDevice(source, prompt)
        case .chat, .anthropic:
            guard canConnect else { throw EditError.access }
            text = try await remote(engine, source, prompt)
        }
        try Task.checkCancellation()
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw EditError.empty }
        guard text.count <= 8000, text.utf8.count <= 48000 else { throw EditError.large }
        if action.preserveContent, !target.isEmpty {
            try TranslationSegments.validate(source: source, result: text)
        }
        guard source != text else { throw EditError.unchanged }
        return text
    }
}

// Preserve the selection to which an edit belongs. Clipboard-only text may
// be inserted at the original caret, never over a different selection.
struct EditAnchor: Codable, Equatable {
    let document: UUID
    let selected: String
    let before: String?
    let after: String?
    func permits(_ current: EditAnchor, source: String, clipboard: Bool) -> Bool {
        guard self == current, !source.isEmpty else { return false }
        return selected == source || (clipboard && selected.isEmpty)
    }
}
