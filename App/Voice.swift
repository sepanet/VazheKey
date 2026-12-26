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

    func start(keyboard: Bool, server: SpeechServer?) async {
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
        guard UIApplication.shared.applicationState == .active else {
            phase = .idle
            message = "برای فعال‌کردن میکروفون، اپ را باز نگه دارید."
            return
        }
        service = server
        recordedLanguage = language
        do {
            try capture.activate()
            if keyboard {
                Store.remove("mic-command")
                Store.remove("mic-presence")
                mic = MicStatus(host: server?.destination?.host, language: language)
                standby()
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

    private func beginRecording() throws {
        recordingID = UUID()
        try capture.begin(file)
        recordingStarted = Date()
        seconds = 0
        phase = .recording
        message = "در حال ضبط • حداکثر پنج دقیقه"
        publish(.recording)
    }

    private func publish(_ state: MicStatus.State? = nil, text: String = "") {
        guard var status = mic else { return }
        if let state {
            status.state = state
            status.revision += 1
            status.text = text
        }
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
        if phase == .recording, now.timeIntervalSince(recordingStarted) >= 5 {
            let presence: MicHeartbeat? = Store.read("mic-presence", fallback: nil)
            if presence?.isCurrent(for: status.session, at: now) != true {
                togglePause()
                message = "کیبورد بسته شد. ضبط در مکث است."
            }
        }
        if let command: MicCommand = Store.read("mic-command", fallback: nil),
            status.accepts(command, at: now)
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
        capture.pause(pausing)
        phase = pausing ? .paused : .recording
        idleDeadline = Date().addingTimeInterval(180)
        message = pausing ? "ضبط در مکث است." : "در حال ضبط"
        publish(pausing ? .paused : .recording)
    }

    private func clearAudio() {
        recordingID = UUID()
        processing?.cancel()
        processing = nil
        capture.end()
        try? FileManager.default.removeItem(at: file)
        seconds = 0
    }

    func standby() {
        guard mic != nil else { return }
        clearAudio()
        idleDeadline = Date().addingTimeInterval(180)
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
        capture.deactivate()
        clock?.cancel()
        phase = .retry
        message = "ضبط متوقف شد. می‌توانید همین بخش را تبدیل یا حذف کنید."
    }

    func finish() {
        guard [.recording, .paused, .retry].contains(phase) else { return }
        capture.end()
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
                if let service {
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
                    idleDeadline = Date().addingTimeInterval(180)
                    message = "متن در کیبورد آمادهٔ درج است."
                    publish(.result, text: normalized)
                } else {
                    result = normalized
                    shutDown("متن به ویرایشگر اضافه شد.")
                }
            } catch {
                guard job == recordingID, !Task.isCancelled else { return }
                phase = .retry
                idleDeadline = Date().addingTimeInterval(180)
                message =
                    (error as? SpeechFailure)?.errorDescription
                    ?? (service == nil
                        ? "تبدیل انجام نشد. مدل و زبان ضبط را بررسی کنید."
                        : "تبدیل انجام نشد. اتصال و سرویس را بررسی کنید.")
                publish(.failed)
            }
        }
    }
}
