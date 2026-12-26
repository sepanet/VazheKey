import AVFoundation
import SwiftUI
import WhisperKit

@MainActor
final class Voice: ObservableObject {
    enum Phase { case idle, requesting, recording, paused, loading, decoding, retry }
    @Published var phase: Phase = .idle
    @Published var language = "fa"
    @Published var model = "base"
    @Published var message = ""
    @Published var result = ""
    @Published var seconds = 0
    @Published private var installed = Set<String>()
    private var recorder: AVAudioRecorder?
    private var worker: WhisperKit?
    private var workerName = ""
    private var clock: Task<Void, Never>?
    private let file = URL.temporaryDirectory.appendingPathComponent("speech.caf")
    private let root = URL.applicationSupportDirectory.appendingPathComponent("VoiceModels")
    private var modelMarker: URL { root.appendingPathComponent(model + ".path") }

    var ready: Bool { installed.contains(model) }

    init() {
        try? FileManager.default.removeItem(at: file)
        for id in ["base", "small"]
        where FileManager.default.fileExists(atPath: root.appendingPathComponent(id + ".path").path) {
            installed.insert(id)
        }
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

    func start() async {
        guard phase == .idle, ready else { return }
        phase = .requesting
        guard await AVAudioApplication.requestRecordPermission() else {
            phase = .idle
            message = "مجوز میکروفون را در تنظیمات آیفون فعال کنید."
            return
        }
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.record, mode: .measurement)
            try session.setActive(true)
            let settings: [String: Any] = [
                AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 16000.0,
                AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16,
                AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false,
            ]
            let input = try AVAudioRecorder(url: file, settings: settings)
            guard input.record() else { throw CocoaError(.fileWriteUnknown) }
            recorder = input
            seconds = 0
            phase = .recording
            message = "ضبط روی دستگاه • حداکثر ۵ دقیقه"
            clock = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 300_000_000)
                    guard !Task.isCancelled, let self, self.phase == .recording else { continue }
                    self.seconds = Int(self.recorder?.currentTime ?? 0)
                    if self.seconds >= 300 || self.recorder?.isRecording != true { self.finish() }
                }
            }
        } catch {
            discard()
            message = "ضبط شروع نشد. دسترسی به میکروفون را بررسی کنید."
        }
    }

    func togglePause() {
        if phase == .recording {
            recorder?.pause()
            phase = .paused
        } else if phase == .paused, recorder?.record() == true {
            phase = .recording
        }
    }

    private func releaseAudio() {
        clock?.cancel()
        recorder?.stop()
        recorder = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    func discard() {
        releaseAudio()
        try? FileManager.default.removeItem(at: file)
        phase = .idle
        message = ""
    }

    func finish() {
        guard [.recording, .paused, .retry].contains(phase) else { return }
        releaseAudio()
        phase = .decoding
        message = "تبدیل گفتار روی همین دستگاه…"
        Task {
            do {
                guard let folder = localFolder() else { throw EditError.unavailable }
                try await load(folder)
                guard let worker else { throw EditError.unavailable }
                let options = DecodingOptions(
                    language: language == "auto" ? nil : language,
                    detectLanguage: language == "auto", skipSpecialTokens: true)
                let output: [TranscriptionResult] = try await worker.transcribe(
                    audioPath: file.path, decodeOptions: options)
                let value = output.map(\.text).joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
                guard !value.isEmpty else { throw EditError.empty }
                result = value
                discard()
                message = "متن به ویرایشگر اضافه شد."
            } catch {
                phase = .retry
                message = "گفتار تشخیص داده نشد. می‌توانید دوباره تلاش کنید یا صدای موقت را حذف کنید."
            }
        }
    }
}

struct VoiceCard: View {
    @ObservedObject var voice: Voice
    let languages: [Language]
    var body: some View {
        VStack(spacing: 14) {
            HStack {
                Label("گفتار به متن", systemImage: "waveform").font(.headline)
                Spacer()
                Menu {
                    Button("خودکار") { voice.language = "auto" }
                    ForEach(languages) { item in
                        Button(item.name) { voice.language = String(item.id.prefix(while: { $0 != "-" })) }
                    }
                } label: {
                    Label(voice.language.uppercased(), systemImage: "globe")
                }
                .disabled(voice.phase != .idle && voice.phase != .retry)
            }
            if voice.phase == .idle {
                Picker("مدل", selection: $voice.model) {
                    Text("Base · سبک").tag("base")
                    Text("Small · دقیق‌تر").tag("small")
                }.pickerStyle(.segmented)
                if voice.ready {
                    Button {
                        Task { await voice.start() }
                    } label: {
                        Label("شروع ضبط", systemImage: "mic.fill").frame(maxWidth: .infinity)
                    }.buttonStyle(.borderedProminent)
                    Button("حذف همهٔ مدل‌های گفتار", role: .destructive) { voice.removeModels() }.font(.caption)
                } else {
                    Text(
                        "یک بار مدل چندزبانهٔ Whisper را از Hugging Face دریافت کنید. حجم دانلود چند صد مگابایت است. صدا روی گوشی می‌ماند."
                    )
                    .font(.subheadline)
                    Button {
                        Task { await voice.download() }
                    } label: {
                        Label("دریافت مدل", systemImage: "arrow.down.circle.fill").frame(maxWidth: .infinity)
                    }.buttonStyle(.borderedProminent)
                }
            } else if [.recording, .paused, .retry].contains(voice.phase) {
                HStack(spacing: 16) {
                    Text(String(format: "%02d:%02d", voice.seconds / 60, voice.seconds % 60)).monospacedDigit()
                    if voice.phase != .retry {
                        Button(voice.phase == .paused ? "ادامه" : "مکث") { voice.togglePause() }
                    }
                    Spacer()
                    Button(voice.phase == .retry ? "تلاش دوباره" : "تبدیل") { voice.finish() }.buttonStyle(
                        .borderedProminent)
                    Button(role: .destructive) {
                        voice.discard()
                    } label: {
                        Image(systemName: "trash")
                    }
                }
            } else {
                ProgressView()
            }
            if !voice.message.isEmpty { Text(voice.message).font(.caption).foregroundStyle(.secondary) }
        }.padding(18).background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22))
    }
}
