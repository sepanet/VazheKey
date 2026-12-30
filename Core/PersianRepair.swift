import Foundation

/// A suggestion may be useful without being safe to commit at a space.
struct RepairChoice {
    let text: String
    let automatic: Bool
}

extension Lexicon {
    private struct Option {
        let text: String
        let score: Double
        let eligible: Bool
    }

    private func familiar(_ word: String) -> Bool {
        known.contains(word) || context.count(word) >= 2
    }

    private func common(_ word: String) -> Bool {
        favorites.contains(word) || context.count(word) >= 4
    }

    private func frequency(_ word: String) -> Double {
        let n = max(context.count(word), favorites.contains(word) ? 35 : 0)
        return min(1.9, log1p(Double(n)) * 0.32)
    }

    private func association(_ left: String, _ right: String) -> Double {
        if Self.continuations[left]?.contains(right) == true { return 2.8 }
        let n = context.pair(left, right)
        return n > 0 ? min(2.6, 0.8 + log1p(Double(n)) * 0.48) : 0
    }

    private func spelling(_ word: String) -> String? {
        if familiar(word) { return word }
        if let joined = context.withJoiner(word) { return joined }
        if word.hasPrefix("می") || word.hasPrefix("نمی") || word == "انها" || word == "ایا",
            let fixed = correction(word)
        {
            return fixed
        }
        if let form = context.database?.lookup(word), form.strength >= 4 {
            return form.word
        }
        if word.hasSuffix("ها"), word.count >= 5 {
            let base = String(word.dropLast(2))
            if common(base) { return base + "‌ها" }
        }
        return nil
    }

    // Prefixes and productive suffixes can be part of a single written word.
    // Avoid a full space unless the pair itself has positive evidence.
    private static let prefixes: Set<String> = [
        "می", "نمی", "نا", "بی", "هم", "بر", "باز", "پیش", "پس", "هر", "بد", "خود",
    ]
    private static let suffixes: Set<String> = [
        "ها", "های", "تر", "تری", "ترین", "گر", "گاه", "کار", "دار", "مند", "وار", "بان", "ستان", "یی", "گی",
        "م", "ت", "ش", "ام", "ات", "اش", "ای", "ایم", "اند", "مان", "تان", "شان", "شون", "تون", "مون", "ان", "یم", "ید",
        "ند", "ین", "گان", "هایی", "می", "ست",
    ]

    private func splitCandidates(_ letters: [Character], previous: String) -> [Option] {
        var result = [Option]()
        guard (4...32).contains(letters.count) else { return [] }
        for i in 2...(letters.count - 2) {
            let a = String(letters[..<i])
            guard a.unicodeScalars.last?.value != 0x200c, let first = spelling(a) else { continue }
            let b = String(letters[i...])
            guard let second = spelling(b) else { continue }
            let link = association(first, second)
            if link == 0 && (Self.prefixes.contains(first) || Self.suffixes.contains(second)) { continue }
            let both = common(first) && common(second)
            let spoken =
                !both && letters.count >= 7
                && [first, second].allSatisfy {
                    common($0) || (context.database?.lookup($0)?.strength ?? 0) >= 4
                }
            let shortEnd =
                b.count == 2
                && ![
                    "از", "به", "که", "در", "با", "تا", "را", "رو", "هم", "شد", "تو", "من", "کن", "یا", "ما", "نه",
                    "او", "بر",
                ].contains(b)
            let supported = link > 0 || ((both || spoken) && letters.count >= 5 && !shortEnd)
            let score =
                4.2 + frequency(first) + frequency(second) + link
                + 0.6 * association(previous, first)
                + (both && letters.count >= 7 ? 0.9 : 0)
            result.append(Option(text: first + " " + second, score: score, eligible: supported))
        }
        return result
    }

    private static let soundGroups: [Character: Set<Character>] = {
        var groups = [Character: Set<Character>]()
        for letters in ["آا", "زضظذ", "صسث", "تط", "حه", "غق"] {
            for c in letters { groups[c] = Set(letters).subtracting([c]) }
        }
        return groups
    }()

    // Try only edits within one touch. Insertions at the end of the token
    // are left to completions, so a partially typed word is never expanded.
    private func typoCandidates(_ letters: [Character], previous: String) -> [Option] {
        guard (3...16).contains(letters.count) else { return [] }
        var best: [String: Double] = [:]
        var supplemental = Set<String>()
        func offer(_ value: [Character], _ weight: Double, needsContext: Bool = false) {
            var word = String(value)
            if !familiar(word) {
                guard letters.count >= 5, let match = context.database?.lookup(word), match.strength >= 2 else {
                    return
                }
                word = match.word
                if !familiar(word) { supplemental.insert(word) }
            }
            let link = association(previous, word)
            if needsContext && link == 0 { return }
            if letters.count < 5 && !common(word) && link == 0 { return }
            let penalty: Double
            if supplemental.contains(word) {
                penalty = (context.database?.lookup(word)?.strength ?? 0) >= 4 ? 0.85 : 2.4
            } else {
                penalty = 0
            }
            let score = weight + frequency(word) + link - penalty
            best[word] = max(best[word] ?? 0, score)
        }
        let alphabet = Array(grid.rows.joined())
        for i in letters.indices {
            if i > 0 {
                var swapped = letters
                if letters[i] == letters[i - 1] {
                    swapped.remove(at: i)
                } else {
                    swapped.swapAt(i, i - 1)
                }
                offer(swapped, 6.6, needsContext: letters.count == 3)
            }
            for sound in Self.soundGroups[letters[i]] ?? [] {
                var alternative = letters
                alternative[i] = sound
                offer(alternative, i == 0 && sound == "آ" ? 6.4 : 5.55)
            }
            // Never strip a possible negative prefix, possessive, or verb ending.
            if letters.count >= 5 && i > 0 && i < letters.count - 1 {
                var shorter = letters
                shorter.remove(at: i)
                offer(shorter, 4.9)
            }
            for letter in alphabet {
                if letters.count >= 4, letter != letters[i], let a = grid.positions[letters[i]],
                    let b = grid.positions[letter],
                    Glide.distance(a, b) <= 1.55
                {
                    var neighbor = letters
                    neighbor[i] = letter
                    offer(neighbor, Glide.distance(a, b) < 1.15 ? 5.4 : 5.1)
                    if neighbor.suffix(2) == ["ه", "ا"],
                        let plural = context.withJoiner(String(neighbor)),
                        plural.unicodeScalars.suffix(3).first?.value == 0x200c
                    {
                        offer(Array(plural), 5.1)
                    }
                }
                if letters.count < 5 && i == 0 { continue }
                var longer = letters
                longer.insert(letter, at: i)
                offer(longer, letters.count < 5 ? 5.8 : 5.0)
            }
        }
        return best.map { word, score in
            if supplemental.contains(word) {
                let strength = context.database?.lookup(word)?.strength ?? 0
                let strong = association(previous, word) > 0 || (strength >= 4 && score >= 5.7)
                return Option(text: word, score: score, eligible: strong)
            }
            return Option(
                text: word, score: score,
                eligible: letters.count < 5
                    ? score >= 6.5
                        && (association(previous, word) > 0 || context.count(word) >= 30 || favorites.contains(word))
                    : score >= 6.5 || common(word) || (known.contains(word) && context.isEmpty))
        }
    }

    func persianChoices(_ token: String, previous: String) -> [RepairChoice] {
        guard !token.isEmpty, token.count <= 32, !protected.contains(token) else { return [] }
        let word = token.replacingOccurrences(of: "ي", with: "ی").replacingOccurrences(of: "ك", with: "ک")
        guard !protected.contains(word) else { return [] }
        func direct(_ text: String) -> [RepairChoice] { [RepairChoice(text: text, automatic: true)] }
        if word.count <= 4 && protected.contains(where: { $0.hasPrefix(word) }) { return [] }
        if word == "ملا" {
            let title = ["جناب", "حضرت", "آقای", "شیخ", "میرزا", "یک", "آن", "این"].contains(previous)
            return [RepairChoice(text: "مثلا", automatic: !title)]
        }
        if let fixed = correction(word) { return direct(fixed) }
        if known.contains(word) || context.count(word) > 0 {
            return word == token ? [] : direct(word)
        }
        guard word.unicodeScalars.allSatisfy({ (0x0621...0x06ff).contains($0.value) || $0.value == 0x200c })
        else { return [] }
        if let joined = spelling(word), joined != word { return direct(joined) }
        let entry = context.database?.lookup(word)
        if let exact = entry, exact.strength > 0 {
            if exact.word == word, exact.strength >= 4 || word.count >= 6 {
                return word == token ? [] : direct(word)
            }
            if !word.unicodeScalars.contains("\u{200c}"), exact.strength >= 2,
                exact.word.hasPrefix("می‌") || exact.word.hasPrefix("نمی‌") || exact.strength >= 3
            {
                return direct(exact.word)
            }
        }
        let letters = Array(word)
        var options = splitCandidates(letters, previous: previous)
        // Preserve the internal structure of half-spaced words. A possessive
        // (دستگاهم) or conjugated word should not be shortened to its stem.
        let inflected = ["م", "ت", "ش", "ی", "ند", "یم", "ید", "ان", "تان", "شان", "مان"].contains { ending in
            word.hasSuffix(ending) && word.count >= ending.count + 3 && familiar(String(word.dropLast(ending.count)))
        }
        let negative = word.hasPrefix("ن") && familiar(String(word.dropFirst()))
        let containsJoiner = word.unicodeScalars.contains("\u{200c}")
        if !containsJoiner {
            options += typoCandidates(letters, previous: previous)
        }
        let preserve =
            negative || inflected || (containsJoiner && word.hasSuffix("ها"))
            || (entry?.word == word && ((entry?.strength ?? 0) > 0 || word.count >= 6))
        if preserve {
            options = options.map { option in
                let parts = option.text.split(separator: " ")
                let clearGap = parts.count == 2 && association(String(parts[0]), String(parts[1])) > 0
                return Option(text: option.text, score: option.score, eligible: option.eligible && clearGap)
            }
        }
        options.sort { $0.score == $1.score ? $0.text < $1.text : $0.score > $1.score }
        let lead = options.count >= 2 ? options[0].score - options[1].score : Double.infinity
        return options.prefix(3).enumerated().map { index, option in
            RepairChoice(text: option.text, automatic: index == 0 && option.eligible && lead >= 1.15)
        }
    }
}
