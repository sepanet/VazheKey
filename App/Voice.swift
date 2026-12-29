import AVFoundation
import SwiftUI
import WhisperKit

@MainActor
final class Voice: ObservableObject {
    enum Phase { case idle, requesting, armed, recording, paused, loading, decoding, retry, preview }
    @Published var phase: Phase = .idle
    @Published var language = UserDefaults.standard.string(forKey: "speechLanguage") ?? "fa" {
        didSet { UserDefaults.standard.set(language, forKey: "speechLanguage") }
    }
    @Published var model = "base"
    @Published var message = ""
    @Published var result = ""
    @Published var seconds = 0
    @Published private(set) var partial = ""
    private var liveJob: Task<String, Error>?
    private var liveTimeout: Task<Void, Never>?
    private var launched = false
    private var idleSeconds: TimeInterval = 180
    private var firstPresence = false
    private var lastPreview = Date.distantPast
    private var requestedID: UUID?
    @Published private var installed = Set<String>()
    private let capture = AudioCapture()
    @Published private(set) var mic: MicStatus?
    private var service: SpeechServer?
    private var recordedLanguage = "fa"
    private var processing: Task<Void, Never>?
    private var idleDeadline = Date()
    private var recordingStarted = Date()
    private var lastPublished = Date.distantPast
    private var recordingID = UUID()
    private var worker: WhisperKit?
    private var workerName = ""
    private var clock: Task<Void, Never>?
    private let file = URL.temporaryDirectory.appendingPathComponent("speech.caf")
    private let root = URL.applicationSupportDirectory.appendingPathComponent("VoiceModels")
    private var modelMarker: URL { root.appendingPathComponent(model + ".path") }

    var ready: Bool { installed.contains(model) }

    init() {
        Store.remove("mic-state")
        try? FileManager.default.removeItem(at: file)
        for id in ["base", "small"]
        where FileManager.default.fileExists(atPath: root.appendingPathComponent(id + ".path").path) {
            installed.insert(id)
        }
        model = installed.contains("base") && !installed.contains("small") ? "base" : "small"
    }

    private func localFolder() -> URL? {
        guard let relative = try? String(contentsOf: modelMarker, encoding: .utf8) else { return nil }
        let folder = root.appendingPathComponent(relative)
        return FileManager.default.fileExists(atPath: folder.path) ? folder : nil
    }

    private func load(_ folder: URL) async throws {
        if workerName == model, worker != nil { return }
        worker = nil
        let config = WhisperKitConfig(modelFolder: folder.path, verbose: false, load: true, download: false)
        worker = try await WhisperKit(config)
        workerName = model
    }

    func download() async {
        guard phase == .idle else { return }
        phase = .loading
        message = "دریافت و آماده‌سازی مدل؛ اپ را باز نگه دارید."
        defer { phase = .idle }
        do {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            var directory = root
            var flags = URLResourceValues()
            flags.isExcludedFromBackup = true
            try directory.setResourceValues(flags)
            let folder = try await WhisperKit.download(variant: "openai_whisper-" + model, downloadBase: root)
            try await load(folder)
            let canonicalRoot = root.resolvingSymlinksInPath().pathComponents
            let canonicalFolder = folder.resolvingSymlinksInPath().pathComponents
            guard canonicalFolder.starts(with: canonicalRoot) else { throw EditError.unavailable }
            let relative = canonicalFolder.dropFirst(canonicalRoot.count).joined(separator: "/")
            try relative.write(to: modelMarker, atomically: true, encoding: .utf8)
            installed.insert(model)
            message = "مدل آماده است. حالا بدون اینترنت ضبط کنید."
        } catch { message = "آماده‌سازی انجام نشد. اینترنت، فضای خالی و سازگاری دستگاه را بررسی کنید." }
    }

    func removeModels() {
        guard phase == .idle else { return }
        worker = nil
        do {
            try FileManager.default.removeItem(at: root)
            installed.removeAll()
            message = "مدل‌های گفتار حذف شدند."
        } catch { message = "حذف مدل انجام نشد." }
    }

    // Called only while the host app is foregrounded. A normal app launch never records.
    func takeRequest(_ prefs: Preferences) -> Bool {
        guard UIApplication.shared.applicationState == .active, let item = Store.launch else { return false }
        Store.remove("mic-launch")
        MicAlert.clear()
        guard requestedID != item.id, item.valid(for: prefs.speechServer, at: Date()) else { return false }
        requestedID = item.id
        guard phase == .idle else {
            if mic == nil {
                message = "ابتدا کار فعلی را تمام کنید و دوباره میکروفون کیبورد را بزنید."
                Store.write(MicFeedback(request: item.id, message: message), "mic-feedback")
            }
            return false
        }
        guard prefs.speechServer != nil || ready else {
            message = "برای اولین ضبط، یک سرویس گفتار انتخاب کنید یا مدل آفلاین بگیرید."
            Store.write(MicFeedback(request: item.id, message: message), "mic-feedback")
            return true
        }
        Task {
            await start(keyboard: true, server: prefs.speechServer, request: item)
            if mic == nil {
                let reason = message.isEmpty ? "ضبط شروع نشد. دوباره میکروفون را بزنید." : message
                Store.write(MicFeedback(request: item.id, message: reason), "mic-feedback")
            }
        }
        return true
    }

    func start(keyboard: Bool, server: SpeechServer?, request: MicLaunch? = nil) async {
        guard phase == .idle, server != nil || ready else { return }
        guard !keyboard || Store.folder != nil else {
            message = "App Group در دسترس نیست."
            return
        }
        phase = .requesting
        message = ""
        guard await AVAudioApplication.requestRecordPermission() else {
            phase = .idle
            message = "مجوز میکروفون را در تنظیمات آیفون فعال کنید."
            return
        }
        // The permission sheet may briefly leave iOS in the inactive state.
        for _ in 0..<20 where UIApplication.shared.applicationState == .inactive {
            try? await Task.sleep(nanoseconds: 80_000_000)
        }
        guard phase == .requesting, UIApplication.shared.applicationState == .active,
            request?.valid(for: Store.settings.speechServer, at: Date()) != false
        else {
            phase = .idle
            message = "برای فعال‌کردن میکروفون، اپ را باز نگه دارید."
            return
        }
        idleSeconds = TimeInterval(Store.settings.idleSeconds)
        service = server
        recordedLanguage = language
        do {
            try capture.activate()
            if keyboard {
                Store.remove("mic-command")
                Store.remove("mic-presence")
                mic = MicStatus(host: server?.destination?.host, language: language)
                mic?.liveSpeech = server?.live == true
                if request != nil {
                    try beginRecording(fromLaunch: true)
                } else {
                    standby()
                }
                guard mic != nil else { return }
            } else {
                try beginRecording()
            }
            clock = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 260_000_000)
                    if !Task.isCancelled { self?.tick() }
                }
            }
        } catch { shutDown("میکروفون در دسترس نیست. پس از پایان تماس یا ضبط دیگر دوباره تلاش کنید.") }
    }

    private func beginRecording(fromLaunch: Bool = false) throws {
        recordingID = UUID()
        launched = fromLaunch
        firstPresence = false
        partial = ""
        let job = recordingID
        let feed = try capture.begin(file, live: service?.live == true)
        if let feed, let service {
            let code = recordedLanguage
            liveJob = Task { [weak self] in
                do {
                    return try await LiveTranscriber.run(feed: feed, server: service, language: code) {
                        [weak self] text in
                        guard let self, self.recordingID == job else { return }
                        self.partial = text
                        if Date().timeIntervalSince(self.lastPreview) >= 0.18 {
                            self.lastPreview = Date()
                            self.publish()
                        }
                    }
                } catch {
                    if let self, self.recordingID == job, self.phase == .recording || self.phase == .paused {
                        self.message = "اتصال زنده قطع شد. صدا روی گوشی ضبط می‌شود."
                        self.publish()
                    }
                    throw error
                }
            }
        }
        recordingStarted = Date()
        seconds = 0
        phase = .recording
        message = service?.live == true ? "ضبط و ارسال زنده به OpenAI" : "در حال ضبط • حداکثر پنج دقیقه"
        publish(.recording)
    }

    private func publish(_ state: MicStatus.State? = nil, text: String = "") {
        guard var status = mic else { return }
        if let state {
            status.state = state
            status.revision += 1
            status.text = text
        }
        if status.liveSpeech && [.recording, .paused, .processing].contains(status.state) { status.text = partial }
        lastPublished = Date()
        status.updated = lastPublished
        status.seconds = seconds
        status.message = message
        status.secondsLeft = max(0, Int(ceil(idleDeadline.timeIntervalSinceNow)))
        mic = status
        if !Store.write(status, "mic-state") { shutDown("ارتباط با کیبورد قطع شد.") }
    }

    private func tick() {
        let now = Date()
        guard capture.running, !capture.failed else {
            shutDown("ضبط قطع شد. برای ادامه، میکروفون را دوباره فعال کنید.")
            return
        }
        if phase == .recording {
            let duration = capture.duration
            if duration != seconds { seconds = duration }
            if seconds >= 300 { togglePause() }
        }
        guard let status = mic else { return }
        if [.armed, .paused, .preview, .retry].contains(phase), now >= idleDeadline {
            shutDown("مهلت دیکته به پایان رسید.")
            return
        }
        if phase == .recording {
            let presence: MicHeartbeat? = Store.read("mic-presence", fallback: nil)
            let visible = presence?.isCurrent(for: status.session, at: now) == true
            if visible { firstPresence = true }
            let inHost = launched && UIApplication.shared.applicationState == .active
            let grace: TimeInterval = launched && !firstPresence ? 25 : 5
            if !visible, !inHost, now.timeIntervalSince(recordingStarted) >= grace {
                togglePause()
                message = "کیبورد بسته شد. ضبط در مکث است."
            }
        }
        if let command: MicCommand = Store.read("mic-command", fallback: nil),
            let current = mic, current.accepts(command, at: now)
        {
            switch command.action {
            case .record:
                do { try beginRecording() } catch { shutDown("ضبط آغاز نشد.") }
            case .pause, .resume: togglePause()
            case .cancel: standby()
            case .close: shutDown()
            case .retry, .finish: finish()
            }
        }
        if now.timeIntervalSince(lastPublished) >= 1 { publish() }
    }

    func togglePause() {
        guard phase == .recording || (phase == .paused && seconds < 300) else { return }
        let pausing = phase == .recording
        if !pausing { recordingStarted = Date() }
        capture.pause(pausing)
        phase = pausing ? .paused : .recording
        idleDeadline = Date().addingTimeInterval(idleSeconds)
        message = pausing ? "ضبط در مکث است." : "در حال ضبط"
        publish(pausing ? .paused : .recording)
    }

    private func clearAudio() {
        recordingID = UUID()
        liveJob?.cancel()
        liveJob = nil
        liveTimeout?.cancel()
        liveTimeout = nil
        partial = ""
        processing?.cancel()
        processing = nil
        capture.end()
        try? FileManager.default.removeItem(at: file)
        seconds = 0
    }

    func standby() {
        guard mic != nil else { return }
        clearAudio()
        idleDeadline = Date().addingTimeInterval(idleSeconds)
        phase = .armed
        message = "در برنامهٔ مقصد میکروفون کیبورد را بزنید."
        publish(.ready)
    }

    func shutDown(_ reason: String = "") {
        clock?.cancel()
        clock = nil
        clearAudio()
        capture.deactivate()
        mic = nil
        Store.remove("mic-state")
        Store.remove("mic-presence")
        Store.remove("mic-command")
        phase = .idle
        service = nil
        message = reason
    }

    func didEnterBackground() {
        guard mic == nil, phase == .recording || phase == .paused else { return }
        if service?.live == true {
            finish()
            return
        }
        capture.deactivate()
        clock?.cancel()
        phase = .retry
        message = "ضبط متوقف شد. می‌توانید همین بخش را تبدیل یا حذف کنید."
    }

    func finish() {
        guard [.recording, .paused, .retry].contains(phase) else { return }
        let retry = phase == .retry
        let stream = retry ? nil : liveJob
        capture.end()
        if let stream {
            liveTimeout = Task {
                try? await Task.sleep(nanoseconds: 35_000_000_000)
                if !Task.isCancelled { stream.cancel() }
            }
        }
        if mic == nil {
            clock?.cancel()
            capture.deactivate()
        }
        let job = recordingID
        phase = .decoding
        message = service == nil ? "تبدیل روی گوشی…" : "در حال ارسال و تبدیل…"
        publish(.processing)
        processing = Task {
            do {
                let value: String
                if let stream {
                    value = try await stream.value
                    liveTimeout?.cancel()
                } else if var service {
                    // A live failure may be re-sent as a file only via the explicit retry button.
                    if service.live && retry { service.model = SpeechServer.fileModel }
                    value = try await SpeechUpload.send(file: file, server: service, language: recordedLanguage)
                } else {
                    guard let folder = localFolder() else { throw EditError.unavailable }
                    try await load(folder)
                    try Task.checkCancellation()
                    guard let worker else { throw EditError.unavailable }
                    let options = DecodingOptions(
                        language: recordedLanguage == "auto" ? nil : recordedLanguage,
                        detectLanguage: recordedLanguage == "auto", skipSpecialTokens: true)
                    let output: [TranscriptionResult] = try await worker.transcribe(
                        audioPath: file.path, decodeOptions: options)
                    value = output.map(\.text).joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
                }
                guard job == recordingID, !Task.isCancelled else { return }
                guard !value.isEmpty else { throw SpeechFailure.audio }
                let normalized = recordedLanguage == "fa" ? Writing.normalize(value, persian: true) : value
                try? FileManager.default.removeItem(at: file)
                if mic != nil {
                    phase = .preview
                    idleDeadline = Date().addingTimeInterval(idleSeconds)
                    message = "متن در کیبورد آمادهٔ درج است."
                    publish(.result, text: normalized)
                } else {
                    result = normalized
                    shutDown("متن به ویرایشگر اضافه شد.")
                }
            } catch {
                guard job == recordingID, !Task.isCancelled else { return }
                phase = .retry
                idleDeadline = Date().addingTimeInterval(idleSeconds)
                message =
                    (error as? SpeechFailure)?.errorDescription
                    ?? (service == nil
                        ? "تبدیل انجام نشد. مدل و زبان ضبط را بررسی کنید."
                        : "تبدیل انجام نشد. اتصال و سرویس را بررسی کنید.")
                if service?.live == true && !retry {
                    message = "تبدیل زنده کامل نشد. در صورت تمایل فایل را به gpt-transcribe بفرستید."
                }
                publish(.failed)
            }
        }
    }
}
