import Foundation

/// One model call with all the context. Keep the separators on the phone and
/// require a one-to-one response before touching any part of the document.
struct TranslationSegments {
    private struct Part: Codable {
        let id: Int
        let text: String
    }
    private struct Message: Codable { let segments: [Part] }
    private let source: String
    private let ranges: [Range<String.Index>]

    static let instructions = """

        The input is a JSON document. Read all segments together for context. Return JSON matching the schema.
        Return exactly one transformed text per id, in the same order. No merging, omissions or extra commentary.
        Each text contains only that segment's output. Preserve placeholders and question marks in the target script.
        """
    static var format: [String: Any] {
        let item: [String: Any] = [
            "type": "object", "additionalProperties": false, "required": ["id", "text"],
            "properties": ["id": ["type": "integer"], "text": ["type": "string"]],
        ]
        let schema: [String: Any] = [
            "type": "object", "additionalProperties": false, "required": ["segments"],
            "properties": ["segments": ["type": "array", "items": item] as [String: Any]],
        ]
        return [
            "type": "json_schema",
            "json_schema": ["name": "edited_message", "strict": true, "schema": schema] as [String: Any],
        ]
    }

    init?(source: String, engine: Engine) {
        guard engine.kind == .chat, engine.destination?.host?.lowercased() == "api.openai.com",
            ["gpt-4o", "gpt-4.1", "gpt-5", "gpt-6", "o3", "o4"].contains(where: { engine.model.hasPrefix($0) })
        else { return nil }
        self.source = source
        var parts = [Range<String.Index>]()
        var start = source.startIndex
        while start < source.endIndex {
            if source[start].isWhitespace {
                start = source.index(after: start)
                continue
            }
            var end = start
            while end < source.endIndex && !source[end].isNewline {
                let current = source[end]
                end = source.index(after: end)
                if ".!?؟。？！".contains(current), end == source.endIndex || source[end].isWhitespace { break }
            }
            var limit = end
            while limit > start && source[source.index(before: limit)].isWhitespace {
                limit = source.index(before: limit)
            }
            parts.append(start..<limit)
            start = end
        }
        guard !parts.isEmpty else { return nil }
        ranges = parts
    }

    func input() throws -> String {
        let parts = ranges.enumerated().map { Part(id: $0.offset, text: String(source[$0.element])) }
        return String(decoding: try JSONEncoder().encode(Message(segments: parts)), as: UTF8.self)
    }

    func assemble(_ output: String) throws -> String {
        guard let message = try? JSONDecoder().decode(Message.self, from: Data(output.utf8)),
            message.segments.count == ranges.count
        else { throw EditError.incomplete }
        var result = ""
        var last = source.startIndex
        for (i, range) in ranges.enumerated() {
            let item = message.segments[i]
            let text = item.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard item.id == i, !text.isEmpty else { throw EditError.incomplete }
            try Self.validate(source: String(source[range]), result: text)
            result += source[last..<range.lowerBound] + text
            last = range.upperBound
        }
        result += source[last...]
        return result
    }

    static func validate(source: String, result: String) throws {
        func questions(_ text: String) -> Int {
            text.split(whereSeparator: { !"?؟？".contains($0) }).count
        }
        guard questions(result) >= questions(source),
            !source.contains(where: \.isLetter) || result.contains(where: \.isLetter)
        else { throw EditError.incomplete }
        // Catch gross omissions even on plain-text endpoints. Do not compare
        // character counts for scripts that can express the same text compactly.
        let original = source.filter(\.isLetter).count
        if original >= 36, result.filter(\.isLetter).count * 3 < original,
            !result.unicodeScalars.contains(where: { (0x3000...0x9fff).contains($0.value) })
        {
            throw EditError.incomplete
        }
    }
}
