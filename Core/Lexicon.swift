import Foundation

struct Lexicon {
    private let entries: [Character: [String]]
    private let favorites: Set<String>
    private let known: Set<String>
    private let protected: Set<String>
    private let language: Language

    init(language: Language, personal: String = "", dictionary: String = "") {
        self.language = language
        let custom = personal.split(whereSeparator: \.isWhitespace).map(String.init)
        protected = Set(custom.map { $0.lowercased(with: language.locale) })
        var seen = Set<String>()
        let seeds: [String: String] = [
            "fa":
                "سلام سلامتی خوبی خوبم خوب خداحافظ ممنون متشکرم سپاس لطفاً ببخشید باشه حتماً فردا امروز امشب دیروز می‌خوام می‌خواهم می‌تونم می‌توانم می‌رم می‌روم می‌کنم نمی‌دانم می‌شود می‌خواستم هستم رسیدم چطور چطوری کجایی شما دوست دوستان خیلی عالی درود تهران ایران فارسی پیام ممنونم صبح بخیر روز ساعت وقت خوشحال خوشبختم تبریک جلسه برنامه کیبورد ترجمه هوش مصنوعی",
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
        "good": ["morning", "night"], "thank": ["you"], "see": ["you"], "how": ["are"],
    ]

    func prediction(_ path: [CGPoint], grid: GlideGrid, previous: String) -> GlidePrediction {
        Glide.predict(
            path, grid: grid, buckets: entries, favorites: favorites,
            context: Self.continuations[previous.lowercased()] ?? [])
    }

    func correction(_ token: String) -> String? {
        let lower = token.lowercased(with: language.locale)
        guard !protected.contains(lower) else { return nil }
        let fixes = [
            "fa": [
                "میخوام": "می‌خوام", "میخواهم": "می‌خواهم", "میروم": "می‌روم", "میکنم": "می‌کنم",
                "میشه": "می‌شه", "نمیدانم": "نمی‌دانم", "نمیدونم": "نمی‌دونم", "حتمن": "حتماً",
                "سلاام": "سلام", "سلمام": "سلام", "خاهشم": "خواهشم", "میباشد": "می‌باشد",
            ],
            "en": [
                "teh": "the", "thier": "their", "recieve": "receive", "adn": "and", "helo": "hello",
                "becuase": "because", "wierd": "weird", "tommorow": "tomorrow", "definately": "definitely",
            ],
        ]
        guard let fixed = fixes[language.id]?[lower] else { return nil }
        return cased(fixed, like: token)
    }

    func suggestions(_ token: String, extra: [String] = []) -> [String] {
        let lower = token.lowercased(with: language.locale)
        guard let initial = lower.first else { return [] }
        var result = [String]()
        if let fixed = correction(token) { result.append(fixed) }
        if language.id == "fa", result.isEmpty, !known.contains(lower),
            let alternative = nearMatch(lower)
        {
            result.append(alternative)
        }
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

    // Offer a single unambiguous transposition or doubled-key repair. Never
    // silently apply a dictionary guess to a name or uncommon Persian word.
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
        return matches.count == 1 ? matches.first : nil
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
