import SwiftUI
import UIKit

@objc(KeyboardController)
final class KeyboardController: UIInputViewController {
    private let board = Board()
    private var height: NSLayoutConstraint?

    override func viewDidLoad() {
        super.viewDidLoad()
        board.owner = self
        let host = UIHostingController(rootView: Keys(board: board))
        addChild(host)
        host.view.backgroundColor = .clear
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
    @Published var bar = KeyboardBar()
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
    @Published var editAction: EditAction?
    @Published var editSession = UUID()
    @Published var cursorMode = false
    private(set) var clipboardSource = false
    private var anchor: EditAnchor?
    var insertingEdit: Bool { clipboardSource && anchor?.selected.isEmpty == true }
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
    @Published var source = ""
    @Published var full = false
    @Published var globe = true
    private var undo: (original: String, new: String, document: UUID)?
    private var lastDocument: UUID?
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

    func reset() {
        bar = KeyboardBar()
        nextAt = nil
        undoneAt = nil
        leaveMic()
        launch = nil
        editAction = nil
        glided = nil
        pendingSwipe = nil
        cursorMode = false
        search?.cancel()
        pane = .keys
        source = ""
        voice = ""
        notice = ""
        clips = []
        suggestions = []
        undo = nil
        anchor = nil
    }

    func reload() {
        reset()
        prefs = Store.settings
        full = owner?.hasFullAccess ?? false
        globe = owner?.needsInputModeSwitchKey ?? true
        let code = UserDefaults.standard.string(forKey: "current") ?? "fa"
        let active = prefs.languages.first { $0.id == code } ?? prefs.languages.first ?? .persian
        lastDocument = proxy?.documentIdentifier
        use(active)
        updateTraits()
        if full, proxy?.isSecureTextEntry != true, let active = Store.mic, active.state != .ready {
            mic = active
            pane = .voice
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
        bar.resume()
        undoneAt = nil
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

    func refresh() {
        if lastDocument != proxy?.documentIdentifier {
            reset()
            updateTraits()
        }
        let selected = proxy?.isSecureTextEntry != true && proxy?.selectedText?.isEmpty == false
        bar.selection(selected)
        if pane == .edit && !clipboardSource && (editAction == nil || source.isEmpty) { captureSelection() }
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
            let options = lexicon.nextWords(after: context)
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
            let lex = lexicon
            let completions = extra
            let previous = Writing.previousWord(context, token: token)
            let items = await Task.detached {
                lex.suggestions(token, extra: completions, previous: previous)
            }.value
            if !Task.isCancelled {
                suggestedFor = token
                suggestions = items
            }
        }
    }

    func swipe(_ path: [CGPoint]) {
        bar.resume()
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
        let prediction = lexicon.prediction(
            path, grid: GlideGrid(rows: letterRows, hasShift: hasShift), previous: previous)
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
        bar.resume()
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
            let edit = lexicon.spaceEdit(
                before: before, after: proxy.documentContextAfterInput, enabled: prefs.correction)
        {
            for _ in edit.original { proxy.deleteBackward() }
            proxy.insertText(edit.replacement)
            undo = (edit.original, edit.replacement, proxy.documentIdentifier)
            shifted = false
            refresh()
            return
        }
        let text = Writing.insertion(
            key, before: proxy.documentContextBeforeInput,
            rtl: language.rtl, enabled: prefs.directionMark && !restricted)
        proxy.insertText(text)
        if !symbols { shifted = false }
        refresh()
    }

    func accept(_ item: String) {
        bar.resume()
        if let pendingSwipe {
            guard let proxy, pendingSwipe.anchor == editAnchor(proxy), canSwipe,
                pendingSwipe.choices.contains(item)
            else {
                refresh()
                return
            }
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
            for _ in glided.word { proxy.deleteBackward() }
            proxy.insertText(item)
            self.glided = (item, glided.choices, glided.document)
            undo = (glided.word, item, glided.document)
            refresh()
            return
        }
        let old = Writing.token(before)
        guard !old.isEmpty, suggestions.contains(item), old == suggestedFor else { return }
        for _ in old { proxy.deleteBackward() }
        proxy.insertText(item + " ")
        undo = (old, item + " ", proxy.documentIdentifier)
        refresh()
    }

    func erase() {
        bar.resume()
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

    func translate() {
        if pane != .edit { open(.edit) }
        editSession = UUID()
        if !clipboardSource { captureSelection() }
        editAction = .translate
    }

    func open(_ item: Pane) {
        bar.resume()
        if pane == .voice {
            cancelLaunch()
            leaveMic()
        }
        editAction = nil
        clipboardSource = false
        notice = ""
        source = ""
        undo = nil
        anchor = nil
        voice = ""
        clips = []
        pane = pane == item ? .keys : item
        switch pane {
        case .edit:
            let saved = Store.settings
            prefs.engines = saved.engines
            prefs.currentEngine = saved.currentEngine
            full = owner?.hasFullAccess ?? false
            captureSelection()
        case .voice:
            voice = Store.voice
            mic = Store.mic
            if mic?.state == .ready, full { send(.record) }
            if mic == nil, full, proxy?.isSecureTextEntry != true {
                let item = MicLaunch(server: Store.settings.speechServer)
                if Store.write(item, "mic-launch") { launch = item } else { notice = "درخواست ضبط ذخیره نشد." }
            }
        case .clips:
            full = owner?.hasFullAccess ?? false
            clips = Store.clips
        default: break
        }
        refresh()
    }

    private func editAnchor(_ proxy: any UITextDocumentProxy) -> EditAnchor {
        EditAnchor(
            document: proxy.documentIdentifier, selected: proxy.selectedText ?? "",
            before: proxy.documentContextBeforeInput, after: proxy.documentContextAfterInput)
    }

    func captureSelection(clipboard: Bool = false) {
        guard let proxy, proxy.isSecureTextEntry != true else { return }
        let current = editAnchor(proxy)
        if clipboard {
            guard full, let value = UIPasteboard.general.string, !value.isEmpty, value.count <= 8000 else {
                notice = "کپی و سپس دسترسی کامل کیبورد را بررسی کنید."
                return
            }
            source = value
        } else {
            if source != current.selected { source = current.selected }
        }
        clipboardSource = clipboard
        anchor = current
        if !notice.isEmpty && !source.isEmpty { notice = "" }
    }

    func replace(_ result: String) -> Bool {
        guard let proxy, proxy.isSecureTextEntry != true, let anchor,
            anchor.permits(editAnchor(proxy), source: source, clipboard: clipboardSource)
        else { return false }
        proxy.insertText(result)
        return true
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
        if let launch, Store.launch?.id == launch.id { Store.remove("mic-launch") }
        launch = nil
    }

    private func leaveMic() {
        if mic?.state == .recording { send(.pause) }
        mic = nil
        pendingMic = false
        lastPulse = .distantPast
    }

    func followMic() async {
        while pane == .voice, !Task.isCancelled {
            let now = Date()
            let next = Store.mic
            if let launch, next != nil || !launch.valid(for: launch.server, at: now) { self.launch = nil }
            if mic?.revision != next?.revision || mic?.session != next?.session {
                pendingMic = false
                notice = ""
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
