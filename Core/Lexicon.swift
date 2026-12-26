import Foundation

struct Lexicon {
    private let entries: [Character: [String]]
    private let favorites: Set<String>
    private let known: Set<String>
    private let protected: Set<String>
    private let language: Language
    private let grid: GlideGrid

    init(language: Language, personal: String = "", dictionary: String = "", layout: PersianLayout = .mobile) {
        self.language = language
        grid = GlideGrid(
            rows: language.id == "fa" ? layout.rows : language.rows, hasShift: language.id != "fa" || !layout.fullRows)
        let custom = personal.split(whereSeparator: \.isWhitespace).map(String.init)
        protected = Set(custom.map { $0.lowercased(with: language.locale) })
        var seen = Set<String>()
        let seeds: [String: String] = [
            "fa":
                "سلام سلامتی خوبی خوبم خوب خداحافظ ممنون متشکرم سپاس لطفاً ببخشید باشه حتماً فردا امروز امشب دیروز می‌خوام می‌خواهم می‌تونم می‌توانم می‌رم می‌روم می‌کنم نمی‌دانم می‌شود می‌خواستم هستم رسیدم چطور چطوری کجایی شما دوست دوستان خیلی عالی درود تهران ایران فارسی پیام ممنونم صبح بخیر روز ساعت وقت خوشحال خوشبختم تبریک جلسه برنامه کیبورد ترجمه هوش مصنوعی تست",
            "en":
                "hello help here hey how home hope thanks thank that this there these their tomorrow tonight today work working wonderful world welcome please people meeting message morning good great goodbye keyboard language because beautiful really receive",
            "ar": "السلام عليكم مرحبا أهلا شكرا كيف اليوم صباح الخير مساء النور جزيلًا",
            "fr": "bonjour bonsoir merci beaucoup salut demain aujourd’hui journée bientôt",
            "de": "hallo danke morgen guten bitte heute schön",
            "es": "hola gracias buenos días mañana saludos",
            "tr": "merhaba teşekkür ederim günaydın nasılsın",
            "ru": "привет спасибо доброе утро здравствуйте сегодня",
        ]
        let conversational =
            language.id == "fa"
            ? "من ما تو شما او بابا مامان خواهر برادر عشق خوبی سلامتی متشکرم خوبم خداحافظ مرسی ممنون دوستت دارم صبح بخیر خانه خونه میام می‌آیم پیام ممنونم می‌شه اینجا اونجا می‌خواستم هستی حالت چطوره چطوری امشب اینو دارم می‌خوام الان گوشی عکس گفتار برنامه دیکته سلامتون خداقوت کجا فردا می‌تونیم می‌تونی می‌خوای می‌خوایم می‌خواد نمی‌خوام نمی‌تونم می‌دونم می‌دونی نمی‌دونم می‌شه می‌گم می‌گی می‌کنیم می‌کنه می‌کنی می‌رسیم می‌رسه می‌رسم می‌رم می‌ریم می‌ری می‌خونم می‌بینمت می‌بینم میاد میای بیا بریم خب اوکی چرا حتماً چشم قربونت دستت درد نکنه چقدر خوشحالم دلم برات تنگ شده نیست نیستم برگشتم رفتم خودت لطفاً می‌فرستم بفرست زنگ جواب دارم داری ندارم داریم دیگه چیزی نگران نباش خسته نباشی منتظرم امروز می‌خوام بعد الان کی برای چه خبر شب بخواب کمک عزیزم عزیز خواهش قابلی نداره خیلی قشنگ باشه وای ببینم یادم بارون یه آره بله نه چون نمی‌شه نمی‌خواد بذار وقت بخیر فردات مبارک چکار چند دقیقه بعداً خوبه عالیه بنویس درست گفتی امتحان اینترنت آدرس ماشین کتاب مدرسه کار سینما تا شنبه یکشنبه دوشنبه سه‌شنبه چهارشنبه پنجشنبه جمعه"
            : ""
        let common =
            custom
            + ((seeds[language.id] ?? "") + " " + conversational)
            .split(whereSeparator: \.isWhitespace).map(String.init)
        favorites = Set(common)
        let source = common + dictionary.split(whereSeparator: \.isWhitespace).map(String.init)
        let unique = source.filter { !$0.isEmpty && seen.insert($0).inserted }
        var buckets: [Character: [String]] = [:]
        for word in unique {
            let lookup = language.id == "fa" ? word : word.lowercased(with: language.locale)
            if let initial = lookup.first { buckets[initial, default: []].append(word) }
        }
        entries = buckets
        known = seen
    }

    func glide(_ path: [CGPoint], grid: GlideGrid) -> [String] {
        prediction(path, grid: grid, previous: "").choices
    }

    private static let continuations: [String: Set<String>] = [
        "سلام": ["خوبی", "عزیزم", "چطوری", "وقت"], "وقت": ["بخیر"], "صبح": ["بخیر"], "شب": ["بخیر"],
        "خیلی": ["خوب", "ممنون", "عالی", "زیاد"], "دوستت": ["دارم"], "دوست": ["دارم"],
        "من": ["هم", "می‌خوام", "نمی‌دونم"], "خواهش": ["می‌کنم"], "چه": ["خبر", "ساعت", "کار"],
        "خسته": ["نباشی", "نباشید"], "نگران": ["نباش"], "حالت": ["چطوره"], "حالتون": ["چطوره"],
        "این": ["یک", "بار", "موضوع"], "یک": ["تست", "نفر", "بار"], "تولدت": ["مبارک"], "دستت": ["درد"],
        "درد": ["نکنه"], "خدا": ["رو", "حافظ", "کنه"], "ممنون": ["از", "که"], "چطور": ["هستی", "میشه"],
        "good": ["morning", "night"], "thank": ["you"], "see": ["you"], "how": ["are"],
    ]

    func prediction(_ path: [CGPoint], grid: GlideGrid, previous: String) -> GlidePrediction {
        Glide.predict(
            path, grid: grid, buckets: entries, favorites: favorites,
            context: Self.continuations[previous.lowercased()] ?? [])
    }

    private static let fixes: [String: [String: String]] = [
        "fa": [
            "میخوام": "می‌خوام", "میخواهم": "می‌خواهم", "میروم": "می‌روم", "میکنم": "می‌کنم",
            "میشه": "می‌شه", "نمیدانم": "نمی‌دانم", "نمیدونم": "نمی‌دونم", "حتمن": "حتماً",
            "سلاام": "سلام", "سلمام": "سلام", "خاهشم": "خواهشم", "میباشد": "می‌باشد",
            "میخواد": "می‌خواد", "میرم": "می‌رم", "میگم": "می‌گم", "میکنی": "می‌کنی",
            "میتونم": "می‌تونم", "میتونی": "می‌تونی", "میتوانم": "می‌توانم", "میدونم": "می‌دونم",
            "میدونی": "می‌دونی", "میکنه": "می‌کنه", "نمیشه": "نمی‌شه", "نمیتونم": "نمی‌تونم",
            "ممنونن": "ممنون", "تس": "تست", "سلان": "سلام", "سللم": "سلام",
            "متشکزم": "متشکرم", "ببخشبد": "ببخشید", "خاهش": "خواهش", "خاهیم": "خواهیم",
            "لطفن": "لطفاً", "مرصی": "مرسی",
            "متاسفانه": "متأسفانه", "مسول": "مسئول", "تایب": "تایپ",
        ],
        "en": [
            "teh": "the", "thier": "their", "recieve": "receive", "adn": "and", "helo": "hello",
            "becuase": "because", "wierd": "weird", "tommorow": "tomorrow", "definately": "definitely",
            "tset": "test", "thnaks": "thanks", "dont": "don't", "didnt": "didn't", "im": "I'm",
        ],
    ]

    // Rules also work while the larger bundled dictionary loads.
    func correction(_ token: String) -> String? {
        let lower = token.lowercased(with: language.locale)
        guard !protected.contains(lower), let fixed = Self.fixes[language.id]?[lower] else { return nil }
        return cased(fixed, like: token)
    }

    private func repair(_ token: String) -> String? {
        if let fixed = correction(token) { return fixed }
        let lower = token.lowercased(with: language.locale)
        guard language.id == "fa" || language.id == "en",
            !protected.contains(lower), !known.contains(lower),
            !token.dropFirst().contains(where: \.isUppercase),
            let match = nearMatch(lower)
        else { return nil }
        return cased(match, like: token)
    }

    // Only the word ending at the caret is eligible. Never commit a prefix
    // suggestion on space or rewrite part of a URL, handle or identifier.
    func spaceEdit(before: String, after: String?, enabled: Bool) -> (original: String, replacement: String)? {
        guard enabled, after?.first?.isLetter != true, after?.first?.isNumber != true else { return nil }
        let word = Writing.token(before)
        guard !word.isEmpty else { return nil }
        let chunk = before.suffix(128).reversed().prefix { !$0.isWhitespace }
        guard !chunk.contains(where: { $0.isNumber || "@/#_:.\\-".contains($0) }),
            let fixed = repair(word), fixed != word
        else { return nil }
        return (word, fixed + " ")
    }

    func nextWords(after context: String) -> [String] {
        guard language.id == "fa" || language.id == "en", context.last?.isWhitespace == true else { return [] }
        let last = Writing.token(String(context.suffix(64)).trimmingCharacters(in: .whitespaces)).lowercased()
        let next = Self.continuations[last] ?? []
        return Array(next.filter { Writing.rtl($0, fallback: language.rtl) == language.rtl }.sorted().prefix(3))
    }

    func suggestions(_ token: String, extra: [String] = []) -> [String] {
        let lower = token.lowercased(with: language.locale)
        guard let initial = lower.first else { return [] }
        var result = [String]()
        if let fixed = repair(token) { result.append(fixed) }
        for word in extra + (entries[initial] ?? []) {
            let comparison =
                language.id == "fa" && !protected.contains(word) ? word : word.lowercased(with: language.locale)
            guard comparison != lower, comparison.hasPrefix(lower) else { continue }
            let candidate = cased(word, like: token)
            if !result.contains(candidate) { result.append(candidate) }
            if result.count == 3 { break }
        }
        return result
    }

    // A swapped pair or repeated letter outranks other single edits. If two
    // candidates at the same priority are known words, leave the input alone.
    private func nearMatch(_ token: String) -> String? {
        var letters = Array(token)
        guard (4...16).contains(letters.count), !protected.contains(token) else { return nil }
        var matches = Set<String>()
        for i in 1..<letters.count {
            if letters[i] == letters[i - 1] {
                var copy = letters
                copy.remove(at: i)
                let value = String(copy)
                if known.contains(value) { matches.insert(value) }
            } else {
                letters.swapAt(i - 1, i)
                let value = String(letters)
                if known.contains(value) { matches.insert(value) }
                letters.swapAt(i - 1, i)
            }
        }
        if !matches.isEmpty { return matches.count == 1 ? matches.first : nil }
        guard letters.count >= 5 else { return nil }
        let alphabet = Array(grid.rows.joined())
        guard letters.allSatisfy({ alphabet.contains($0) }) else { return nil }
        for i in letters.indices {
            var copy = letters
            copy.remove(at: i)
            let shorter = String(copy)
            if known.contains(shorter) { matches.insert(shorter) }
            let original = letters[i]
            for letter in alphabet {
                if let p = grid.positions[original], let q = grid.positions[letter],
                    Glide.distance(p, q) <= 1.5
                {
                    letters[i] = letter
                    let neighbor = String(letters)
                    if known.contains(neighbor) { matches.insert(neighbor) }
                    letters[i] = original
                }
                var longer = letters
                longer.insert(letter, at: i)
                let candidate = String(longer)
                if known.contains(candidate) { matches.insert(candidate) }
                if matches.count > 1 { return nil }
            }
        }
        // A missing final letter is indistinguishable from an unfinished prefix.
        return matches.first
    }

    private func cased(_ word: String, like token: String) -> String {
        if token.count > 1, token.allSatisfy(\.isUppercase) { return word.uppercased(with: language.locale) }
        if token.first?.isUppercase == true {
            return word.prefix(1).uppercased(with: language.locale) + word.dropFirst()
        }
        return word
    }
}

struct Clip: Identifiable, Codable, Equatable {
    let id: UUID
    let text: String
    let date: Date
    var pinned: Bool
}

enum Shelf {
    static func preview(_ value: String?) -> String? {
        guard let value, value.count <= 8000, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        return value
    }

    static func pinning(_ text: String, to items: [Clip], now: Date = Date()) -> [Clip]? {
        guard let text = preview(text) else { return nil }
        var clips = adding(text, to: items, now: now)
        guard let index = clips.firstIndex(where: { $0.text == text }) else { return nil }
        clips[index].pinned = true
        return visible(clips, now: now)
    }

    static func visible(_ items: [Clip], now: Date = Date()) -> [Clip] {
        let valid = items.filter { $0.pinned || now.timeIntervalSince($0.date) < 3600 }
        return valid.filter(\.pinned) + valid.filter { !$0.pinned }
    }

    static func adding(_ text: String, to items: [Clip], now: Date = Date()) -> [Clip] {
        var items = visible(items, now: now)
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, text.count <= 8000 else { return items }
        let existing = items.first { $0.text == text }
        items.removeAll { $0.text == text }
        let item = Clip(id: existing?.id ?? UUID(), text: text, date: now, pinned: existing?.pinned ?? false)
        return Array(visible([item] + items, now: now).prefix(30))
    }
}
