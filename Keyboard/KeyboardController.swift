import SwiftUI
import UIKit

@objc(KeyboardController)
final class KeyboardController: UIInputViewController {
    private let board = Board()
    private var height: NSLayoutConstraint?

    override func viewDidLoad() {
        super.viewDidLoad()
        board.owner = self
        // Let iOS draw the same material behind the extension and the system globe.
        view.backgroundColor = .clear
        view.isOpaque = false
        let host = UIHostingController(rootView: Keys(board: board))
        addChild(host)
        host.view.backgroundColor = .clear
        host.view.isOpaque = false
        host.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            host.view.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
        ])
        host.didMove(toParent: self)
        height = view.heightAnchor.constraint(equalToConstant: CGFloat(Appearance().height))
        height?.priority = UILayoutPriority(999)
        height?.isActive = true
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        board.reload()
        view.setNeedsLayout()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        board.refresh()
        board.settleFocus()
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        let landscape = traitCollection.verticalSizeClass == .compact
        let points = CGFloat((board.prefs.appearance ?? Appearance()).points(landscape: landscape))
        if height?.constant != points { height?.constant = points }
    }

    override func viewWillDisappear(_ animated: Bool) {
        board.reset()
        super.viewWillDisappear(animated)
    }

    override func textDidChange(_ textInput: (any UITextInput)?) { board.refresh() }
    override func selectionDidChange(_ textInput: (any UITextInput)?) { board.refresh() }
}

@MainActor
final class Board: ObservableObject {
    enum Pane { case keys, emoji, clips, edit, voice, options }
    weak var owner: KeyboardController?
    var proxy: (any UITextDocumentProxy)? { owner?.textDocumentProxy }
    @Published var pane: Pane = .keys
    @Published var prefs = Preferences()
    @Published var language = Language.persian
    @Published var shifted = false
    @Published var symbols = false
    @Published var suggestions = [String]()
    @Published var clips = [Clip]()
    @Published var notice = ""
    @Published var voice = ""
    @Published var mic: MicStatus?
    @Published var pendingMic = false
    @Published var launch: MicLaunch?
    @Published var alertOffered = false
    @Published var focus: EditAnchor?
    @Published var preparedRange: AutomaticSelection?
    @Published var fieldSummary: (origin: EditAnchor, count: Int)?
    @Published var readingField = false
    var preparationID = UUID()
    var preparingRange: Task<Void, Never>?
    @Published var documentEdits: DocumentEdits?
    private var focusUpdate: Task<Void, Never>?
    private var loadedHistory: UUID?
    @Published var cursorMode = false
    private var glided: (word: String, choices: [String], document: UUID)?
    private var pendingSwipe: (anchor: EditAnchor, choices: [String])?
    var needsSwipeChoice: Bool { pendingSwipe != nil }
    var fa: Bool { language.id == "fa" }
    var letterRows: [String] { fa ? prefs.layout.rows : language.rows }
    var hasShift: Bool { !fa || !prefs.layout.fullRows }
    var canSwipe: Bool {
        prefs.swipe && !symbols && !shifted && proxy?.isSecureTextEntry != true
            && (fa || language.id == "en" || !prefs.personalWords.isEmpty)
    }
    private var sentAt = Date.distantPast
    private var lastPulse = Date.distantPast
    @Published var full = false
    @Published var globe = true
    private var undo: (original: String, new: String, document: UUID)?
    private var lastDocument: UUID?
    private var memory = PersonalVocabulary()
    private var learningID: UUID?
    private var typingRun = TypingRun()
    private var saveLearning: Task<Void, Never>?
    private var phrases = PhraseBook()
    private var lexicon = Lexicon(language: .persian)
    private var suggestedFor = ""
    private var nextAt: EditAnchor?
    private var undoneAt: EditAnchor?
    private var search: Task<Void, Never>?
    private var loadWords: Task<Void, Never>?
    private let checker = UITextChecker()
    private var systemLanguage: String?
    private var restricted: Bool {
        guard let proxy else { return true }
        if proxy.isSecureTextEntry == true || proxy.autocorrectionType == .no { return true }
        switch proxy.keyboardType {
        case .URL, .emailAddress, .asciiCapable, .numberPad, .decimalPad, .phonePad: return true
        default: return false
        }
    }

    private func flushLearning() {
        guard let task = saveLearning, let learningID else { return }
        task.cancel()
        saveLearning = nil
        LearningStore.save(memory, id: learningID)
    }

    private func learn(_ key: String, proxy: any UITextDocumentProxy) {
        guard learningID != nil, full, fa, !restricted, pane == .keys,
            proxy.selectedText?.isEmpty != false, proxy.documentContextAfterInput?.first?.isLetter != true
        else {
            typingRun = TypingRun()
            return
        }
        let completed = typingRun.key(
            key, before: proxy.documentContextBeforeInput, document: proxy.documentIdentifier, allowed: true)
        rememberTyped(completed)
    }

    private func rememberTyped(_ completed: [String]) {
        guard learningID != nil, full, fa, !restricted, pane == .keys,
            !completed.isEmpty, memory.record(completed), saveLearning == nil
        else { return }
        saveLearning = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            if !Task.isCancelled { self?.flushLearning() }
        }
    }

    func reset() {
        flushLearning()
        typingRun = TypingRun()
        stopPreparingRange()
        nextAt = nil
        undoneAt = nil
        leaveMic()
        launch = nil
        alertOffered = false
        focusUpdate?.cancel()
        loadedHistory = nil
        documentEdits = nil
        focus = nil
        glided = nil
        pendingSwipe = nil
        cursorMode = false
        search?.cancel()
        pane = .keys
        voice = ""
        notice = ""
        clips = []
        suggestions = []
        undo = nil
    }

    func reload() {
        reset()
        prefs = Store.settings
        full = owner?.hasFullAccess ?? false
        globe = owner?.needsInputModeSwitchKey ?? true
        phrases = PhraseBook(prefs.personalPhrases ?? "")
        let id = full ? prefs.learningID : nil
        if id != learningID {
            learningID = id
            memory = id.map(LearningStore.load) ?? PersonalVocabulary()
        }
        let code = UserDefaults.standard.string(forKey: "current") ?? "fa"
        let active = prefs.languages.first { $0.id == code } ?? prefs.languages.first ?? .persian
        lastDocument = proxy?.documentIdentifier
        use(active)
        updateTraits()
        guard full, let proxy, proxy.isSecureTextEntry != true else { return }
        if let active = Store.mic, active.state != .ready {
            mic = active
            pane = .voice
        } else if let failure: MicFeedback = Store.read("mic-feedback", fallback: nil) {
            Store.remove("mic-feedback")
            if (0..<MicLaunch.lifetime).contains(Date().timeIntervalSince(failure.issued)) {
                notice = failure.message
                pane = .voice
            }
        }
    }

    private func updateTraits() {
        lastDocument = proxy?.documentIdentifier
        switch proxy?.keyboardType {
        case .asciiCapable, .URL, .emailAddress:
            use(.english, remember: false)
        case .numberPad, .decimalPad, .numbersAndPunctuation, .phonePad:
            symbols = true
        default: break
        }
    }

    func use(_ language: Language, remember: Bool = true) {
        undoneAt = nil
        typingRun = TypingRun()
        self.language = language
        glided = nil
        pendingSwipe = nil
        notice = ""
        owner?.primaryLanguage = language.id
        if remember { UserDefaults.standard.set(language.id, forKey: "current") }
        shifted = false
        symbols = false
        undo = nil
        pane = .keys
        loadWords?.cancel()
        let personal = prefs.personalWords
        let layout = prefs.layout
        lexicon = Lexicon(language: language, personal: personal, layout: layout)
        systemLanguage = UITextChecker.availableLanguages.first { $0 == language.id || $0.hasPrefix(language.id + "_") }
        if ["fa", "en"].contains(language.id) {
            loadWords = Task {
                let result = await Task.detached(priority: .utility) {
                    let file = Bundle.main.url(forResource: language.id, withExtension: "txt")
                    let words = file.flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
                    let context: PersianContext = language.id == "fa" ? .bundled : PersianContext()
                    return Lexicon(
                        language: language, personal: personal, dictionary: words, layout: layout, context: context)
                }.value
                guard !Task.isCancelled else { return }
                self.lexicon = result
                self.refresh()
            }
        }
        refresh()
    }

    func language(at offset: Int) -> Language? {
        SpaceInteraction.language(in: prefs.languages, current: language, offset: offset)
    }

    func nextLanguage() {
        if let next = language(at: 1) { use(next) }
    }

    // UIKit can initially hand us the previous field or an empty proxy.
    func settleFocus() {
        focusUpdate?.cancel()
        focusUpdate = Task { [weak self] in
            for delay in [80, 220, 450] {
                try? await Task.sleep(nanoseconds: UInt64(delay) * 1_000_000)
                guard !Task.isCancelled else { return }
                self?.refresh()
            }
        }
    }

    func refresh() {
        if lastDocument != proxy?.documentIdentifier {
            reset()
            updateTraits()
        }
        if pane == .edit {
            let item = fieldEditor.read()
            if focus != item { focus = item }
            if loadedHistory != item?.document {
                loadedHistory = item?.document
                documentEdits = item.flatMap { EditFiles.local?.read($0.document) }
            }
        }
        search?.cancel()
        nextAt = nil
        if let pendingSwipe, pane == .keys, canSwipe, let proxy,
            pendingSwipe.anchor == editAnchor(proxy)
        {
            suggestions = pendingSwipe.choices
            return
        }
        if pane == .keys, prefs.suggestions, let glided, glided.document == proxy?.documentIdentifier,
            proxy?.selectedText?.isEmpty != false, proxy?.documentContextBeforeInput?.hasSuffix(glided.word) == true
        {
            suggestions = glided.choices
            return
        }
        glided = nil
        pendingSwipe = nil
        suggestions = []
        guard pane == .keys, prefs.suggestions, !restricted, !symbols,
            proxy?.selectedText?.isEmpty != false, let context = proxy?.documentContextBeforeInput
        else { return }
        let token = Writing.token(context)
        if token.isEmpty {
            var options = lexicon.nextWords(after: context)
            if context.last == " " {
                let trigger = Writing.token(String(context.suffix(48)).trimmingCharacters(in: .whitespaces))
                options = phrases.options(after: trigger, memory: fa ? memory : PersonalVocabulary(), fallback: options)
            }
            if !options.isEmpty, let proxy {
                nextAt = editAnchor(proxy)
                suggestions = options
            }
            return
        }
        search = Task {
            try? await Task.sleep(nanoseconds: 45_000_000)
            guard !Task.isCancelled else { return }
            var extra = [String]()
            if let systemLanguage, token.count >= 2 {
                let range = NSRange(token.startIndex..., in: token)
                extra = checker.completions(forPartialWordRange: range, in: token, language: systemLanguage) ?? []
            }
            let learned = fa ? memory.matches(token) : []
            let continuations = phrases.options(after: token, memory: fa ? memory : PersonalVocabulary(), fallback: [])
            let lex = lexicon
            let completions = extra
            let previous = Writing.previousWord(context, token: token)
            let items = await Task.detached {
                lex.suggestions(token, extra: completions, previous: previous)
            }.value
            if !Task.isCancelled {
                suggestedFor = token
                suggestions = items
                if let word = learned.first, !items.contains(word) {
                    suggestions.insert(word, at: min(1, items.count))
                    suggestions = Array(suggestions.prefix(3))
                }
                if let tail = continuations.first, proxy?.documentContextAfterInput?.first?.isLetter != true {
                    let suggestion = token + " " + tail
                    suggestions = [suggestion] + suggestions.filter { $0 != suggestion }.prefix(2)
                }
            }
        }
    }

    func swipe(_ path: [CGPoint]) {
        typingRun = TypingRun()
        guard canSwipe, let proxy, proxy.selectedText?.isEmpty != false else { return }
        search?.cancel()
        pendingSwipe = nil
        glided = nil
        undo = nil
        suggestions = []
        suggestedFor = ""
        nextAt = nil
        let original = editAnchor(proxy)
        let previous = Writing.token(String((original.before ?? "").suffix(64)).trimmingCharacters(in: .whitespaces))
        let grid = GlideGrid(rows: letterRows, hasShift: hasShift)
        let learned = fa && !restricted ? path.first.map { memory.glideWords(from: $0, grid: grid) } ?? [] : []
        let prediction = lexicon.prediction(path, grid: grid, previous: previous, learned: learned)
        guard let best = prediction.choices.first else {
            notice = "واژه پیدا نشد"
            return
        }
        guard prediction.confident else {
            notice = ""
            pendingSwipe = (original, prediction.choices)
            suggestions = prediction.choices
            return
        }
        insertSwipe(best, matches: prediction.choices, proxy: proxy)
    }

    private func insertSwipe(_ best: String, matches: [String], proxy: any UITextDocumentProxy) {
        let before = proxy.documentContextBeforeInput
        pendingSwipe = nil
        let prefix = before?.last.map { $0.isLetter || $0.isNumber } == true ? " " : ""
        let original = prefix + best
        let text = Writing.insertion(
            original, before: before, rtl: language.rtl, enabled: prefs.directionMark && !restricted)
        proxy.insertText(text)
        glided = (best, matches, proxy.documentIdentifier)
        undo = ("", text, proxy.documentIdentifier)
        notice = ""
        refresh()
    }

    func moveCursor(_ steps: Int) {
        typingRun = TypingRun()
        guard let proxy, steps != 0 else { return }
        undo = nil
        glided = nil
        pendingSwipe = nil
        let direction = steps < 0 ? -1 : 1
        let text = direction < 0 ? proxy.documentContextBeforeInput : proxy.documentContextAfterInput
        let length = abs(steps)
        let units = text.map { direction < 0 ? $0.suffix(length).utf16.count : $0.prefix(length).utf16.count }
        proxy.adjustTextPosition(byCharacterOffset: direction * (units ?? length))
        refresh()
    }

    func type(_ key: String) {
        notice = ""
        glided = nil
        pendingSwipe = nil
        guard let proxy else { return }
        undo = nil
        let skip = undoneAt
        undoneAt = nil
        if key == " ", prefs.correction, !restricted, proxy.selectedText?.isEmpty != false,
            skip == nil || skip != editAnchor(proxy),
            let before = proxy.documentContextBeforeInput,
            !fa || !memory.contains(Writing.token(before)),
            let edit = lexicon.spaceEdit(
                before: before, after: proxy.documentContextAfterInput, enabled: prefs.correction)
        {
            typingRun = TypingRun()
            for _ in edit.original { proxy.deleteBackward() }
            proxy.insertText(edit.replacement)
            undo = (edit.original, edit.replacement, proxy.documentIdentifier)
            shifted = false
            refresh()
            return
        }
        learn(key, proxy: proxy)
        let text = Writing.insertion(
            key, before: proxy.documentContextBeforeInput,
            rtl: language.rtl, enabled: prefs.directionMark && !restricted)
        proxy.insertText(text)
        if !symbols { shifted = false }
        refresh()
    }

    func accept(_ item: String) {
        typingRun = TypingRun()
        if let pendingSwipe {
            guard let proxy, pendingSwipe.anchor == editAnchor(proxy), canSwipe,
                pendingSwipe.choices.contains(item)
            else {
                refresh()
                return
            }
            // Only a deliberate choice can teach a swipe, never a guess.
            rememberTyped([item])
            insertSwipe(item, matches: pendingSwipe.choices, proxy: proxy)
            return
        }
        guard let proxy, proxy.selectedText?.isEmpty != false, let before = proxy.documentContextBeforeInput else {
            return
        }
        if let nextAt {
            guard nextAt == editAnchor(proxy), suggestions.contains(item) else {
                refresh()
                return
            }
            type(item + " ")
            return
        }
        if let glided, glided.document == proxy.documentIdentifier, glided.choices.contains(item),
            before.hasSuffix(glided.word)
        {
            rememberTyped([item])
            for _ in glided.word { proxy.deleteBackward() }
            proxy.insertText(item)
            self.glided = (item, glided.choices, glided.document)
            undo = (glided.word, item, glided.document)
            refresh()
            return
        }
        let old = Writing.token(before)
        guard !old.isEmpty, suggestions.contains(item), old == suggestedFor else { return }
        if item.hasPrefix(old + " ") {
            guard proxy.documentContextAfterInput?.first?.isLetter != true else { return }
            type(String(item.dropFirst(old.count)) + " ")
            return
        }
        for _ in old { proxy.deleteBackward() }
        proxy.insertText(item + " ")
        undo = (old, item + " ", proxy.documentIdentifier)
        refresh()
    }

    func erase() {
        typingRun = TypingRun()
        if pendingSwipe != nil {
            pendingSwipe = nil
            refresh()
            return
        }
        guard let proxy else { return }
        if let undo, undo.document == proxy.documentIdentifier, proxy.selectedText?.isEmpty != false,
            proxy.documentContextBeforeInput?.hasSuffix(undo.new) == true
        {
            for _ in undo.new { proxy.deleteBackward() }
            proxy.insertText(undo.original)
            if !undo.original.isEmpty { undoneAt = editAnchor(proxy) }
        } else {
            proxy.deleteBackward()
        }
        undo = nil
        refresh()
    }

    func open(_ item: Pane) {
        typingRun = TypingRun()
        // A host can replace its initial proxy after viewDidAppear. Reconcile
        // before opening a panel so refresh cannot discard the tap.
        if lastDocument != proxy?.documentIdentifier { refresh() }
        if item == .voice && pane == .voice {
            tapMic(repeated: true)
            return
        }
        if pane == .edit { stopPreparingRange() }
        if pane == .voice {
            cancelLaunch()
            leaveMic()
        }
        focus = nil
        notice = ""
        undo = nil
        voice = ""
        clips = []
        pane = pane == item ? .keys : item
        switch pane {
        case .edit:
            settleFocus()
            let saved = Store.settings
            prefs.engines = saved.engines
            prefs.currentEngine = saved.currentEngine
            full = owner?.hasFullAccess ?? false
        case .voice:
            voice = Store.voice
            tapMic()
        case .clips:
            full = owner?.hasFullAccess ?? false
            clips = Store.clips
        default: break
        }
        refresh()
        if pane == .edit { prepareRange() }
    }

    func editAnchor(_ proxy: any UITextDocumentProxy) -> EditAnchor {
        EditAnchor(
            document: proxy.documentIdentifier, selected: proxy.selectedText ?? "",
            before: proxy.documentContextBeforeInput, after: proxy.documentContextAfterInput)
    }

    func save(_ items: [Clip]) {
        guard full, Store.write(items, "clips") else {
            notice = "برای ذخیره از اپ همراه یا دسترسی کامل استفاده کنید."
            return
        }
        clips = items
    }

}

extension Board {
    func tapMic(repeated: Bool = false) {
        full = owner?.hasFullAccess == true
        let now = Date()
        let current = Store.mic
        mic = current
        notice = ""
        switch MicTap.route(
            full: full, secure: proxy == nil || proxy?.isSecureTextEntry == true, status: current,
            pending: pendingMic, now: now)
        {
        case .needAccess:
            mic = nil
            notice = "دسترسی کامل کیبورد خاموش است."
        case .protected:
            mic = nil
            notice = "دیکته در این کادر در دسترس نیست."
        case .wait: break
        case .record: send(.record)
        case .resume: send(.resume)
        case .showControls:
            if repeated, current?.state == .recording { send(.pause) }
        case .requestApp:
            let settings = Store.settings
            if let launch, launch.valid(for: settings.speechServer, at: now) {
                notice =
                    Store.launch == nil
                    ? "در حال بررسی مجوز میکروفون در VazheKey…" : "درخواست ثبت شده است. VazheKey را باز کنید."
                return
            }
            cancelLaunch()
            let request = MicLaunch(server: settings.speechServer, now: now)
            Store.remove("mic-feedback")
            guard Store.write(request, "mic-launch") else {
                notice = "درخواست ضبط ذخیره نشد. دسترسی کامل کیبورد را بررسی کنید."
                return
            }
            launch = request
            if settings.dictationAlerts == true {
                Task { [weak self] in
                    let offered = await MicAlert.offer(request)
                    guard self?.launch?.id == request.id else { return }
                    self?.alertOffered = offered
                    if !offered, Store.launch?.id == request.id {
                        self?.notice = "اعلان در دسترس نیست. خود برنامه را باز کنید."
                    }
                }
            }
        }
    }

    func send(_ action: MicCommand.Action) {
        guard full, proxy?.isSecureTextEntry != true, let mic, !pendingMic else { return }
        let now = Date()
        let command = MicCommand(id: UUID(), session: mic.session, action: action, issued: now, revision: mic.revision)
        guard mic.accepts(command, at: now), Store.write(command, "mic-command") else {
            notice = "ارتباط با اپ قطع شد. دیکته را دوباره فعال کنید."
            return
        }
        notice = ""
        pendingMic = true
        sentAt = now
    }

    func cancelLaunch() {
        if let launch, Store.launch?.id == launch.id {
            Store.remove("mic-launch")
            MicAlert.clear()
        }
        launch = nil
        alertOffered = false
    }

    private func leaveMic() {
        if mic?.state == .recording { send(.pause) }
        mic = nil
        pendingMic = false
        lastPulse = .distantPast
    }

    func followMic() async {
        while pane == .voice, !Task.isCancelled, full, let proxy, proxy.isSecureTextEntry != true {
            let now = Date()
            let next = Store.mic
            if mic?.revision != next?.revision || mic?.session != next?.session {
                pendingMic = false
                notice = next == nil ? "ارتباط با اپ قطع شد. دوباره میکروفون را بزنید." : ""
            }
            if let launch {
                if next != nil {
                    cancelLaunch()
                } else if let failure: MicFeedback = Store.read("mic-feedback", fallback: nil),
                    failure.request == launch.id
                {
                    notice = failure.message
                    Store.remove("mic-feedback")
                    cancelLaunch()
                } else if !launch.valid(for: Store.settings.speechServer, at: now) {
                    notice = "مهلت ضبط تمام شد یا سرویس تغییر کرد. دوباره میکروفون را بزنید."
                    cancelLaunch()
                }
            }
            if pendingMic && now.timeIntervalSince(sentAt) > 4 {
                pendingMic = false
                notice = "پاسخی دریافت نشد. دوباره تلاش کنید."
            }
            if let next, next.state == .recording, full, now.timeIntervalSince(lastPulse) >= 1 {
                Store.write(MicHeartbeat(session: next.session, date: now), "mic-presence")
                lastPulse = now
            }
            if mic != next { mic = next }
            try? await Task.sleep(nanoseconds: 260_000_000)
        }
    }

    func insertTranscript(_ status: MicStatus) {
        guard let proxy, proxy.isSecureTextEntry != true, let fresh = Store.mic,
            fresh.session == status.session, fresh.revision == status.revision,
            fresh.state == .result, !fresh.text.isEmpty
        else { return }
        if proxy.selectedText?.isEmpty == false {
            notice = "برای حفظ متن انتخاب‌شده، ابتدا نشانگر را در محل درج قرار دهید."
            return
        }
        type(fresh.text)
        send(.cancel)
        open(.keys)
    }
}
