import SwiftUI

#if canImport(FoundationModels)
    import FoundationModels
#endif

final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession, task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

enum EditorService {
    static func apple(_ text: String, _ prompt: String) async throws -> String {
        #if canImport(FoundationModels)
            if #available(iOS 26.0, *), SystemLanguageModel.default.isAvailable {
                let session = LanguageModelSession { prompt }
                do { return try await session.respond(to: text).content } catch { throw EditError.unavailable }
            }
        #endif
        throw EditError.unavailable
    }

    static func remote(_ engine: Engine, _ text: String, _ prompt: String) async throws -> String {
        let key = try Vault.key(engine.id)
        guard !key.isEmpty || engine.endpoint != Engine.openAIChat else { throw EditError.key }
        let request = try Provider.request(engine: engine, key: key, text: text, prompt: prompt)
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.timeoutIntervalForResource = 60
        let session = URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let (bytes, response) = try await session.bytes(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200...299).contains(code) else { throw EditError.status(code) }
        var data = Data()
        for try await byte in bytes {
            guard data.count < 512_000 else { throw EditError.large }
            data.append(byte)
        }
        return try Provider.parse(data, kind: engine.kind)
    }
}

struct EditPanel: View {
    private enum Options { case action, engine, target }
    let source: String
    let prefs: Preferences
    let canConnect: Bool
    let persian: Bool
    let inserting: Bool
    let apply: (String) -> Bool
    let close: () -> Void
    @State private var plan: EditingPlan
    @State private var options: Options?
    @State private var draft: String?
    @State private var notice = ""
    @State private var copied = false
    @State private var work: Task<Void, Never>?

    init(
        source: String, prefs: Preferences, canConnect: Bool, persian: Bool, initial: EditAction? = nil,
        inserting: Bool = false,
        apply: @escaping (String) -> Bool, close: @escaping () -> Void
    ) {
        self.source = source
        self.prefs = prefs
        self.canConnect = canConnect
        self.persian = persian
        self.inserting = inserting
        self.apply = apply
        self.close = close
        let config = EditingPlan(source: source, preferred: prefs.engine, action: initial)
        _plan = State(initialValue: config)
        _options = State(initialValue: config.engine == nil ? .engine : nil)
    }

    private var targets: [String] {
        var items = Language.presets.map(\.name)
        for language in prefs.languages where !items.contains(language.name) { items.append(language.name) }
        return items
    }

    private var destination: String {
        guard let engine = plan.engine else { return "انتخاب موتور" }
        if engine.remote { return "\(engine.destination?.host ?? engine.name) · \(engine.model)" }
        return engine.name
    }

    var body: some View {
        VStack(spacing: 5) {
            HStack(spacing: 8) {
                Button(action: close) { Image(systemName: "xmark.circle.fill").font(.title3) }
                    .accessibilityLabel("بستن")
                if draft == nil && work == nil {
                    picker(plan.action.rawValue, .action)
                    if plan.action == .translate { picker(plan.target, .target) }
                    Spacer(minLength: 0)
                    if plan.action == .tidy {
                        Label("روی گوشی", systemImage: "iphone").font(.caption)
                    } else {
                        picker(plan.choice?.name ?? "انتخاب موتور", .engine)
                    }
                } else {
                    Text(draft == nil ? plan.action.rawValue : "پیش‌نمایش").bold()
                    Spacer()
                    Text(destination).font(.caption).foregroundStyle(.secondary)
                }
            }.lineLimit(1).minimumScaleFactor(0.65)
            if let options {
                selection(options)
            } else {
                ScrollView {
                    Text(draft ?? source).frame(maxWidth: .infinity, alignment: .leading)
                        .multilineTextAlignment(.leading)
                        .environment(
                            \.layoutDirection,
                            Writing.rtl(draft ?? source, fallback: persian) ? .rightToLeft : .leftToRight
                        )
                        .padding(7)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
                if !notice.isEmpty {
                    Text(notice).font(.caption).foregroundStyle(.red).lineLimit(3).minimumScaleFactor(0.8)
                }
                bottom
            }
        }
        .font(.subheadline)
        .padding(.horizontal, 10).padding(.vertical, 4)
        .environment(\.layoutDirection, .rightToLeft)
        .onDisappear { work?.cancel() }
    }

    private func picker(_ label: String, _ mode: Options) -> some View {
        Button {
            options = options == mode ? nil : mode
            notice = ""
        } label: {
            HStack(spacing: 3) {
                Text(label)
                Image(systemName: options == mode ? "chevron.up" : "chevron.down").font(.caption2)
            }.padding(.horizontal, 7).frame(minHeight: 30).background(Color.primary.opacity(0.07), in: Capsule())
        }
    }

    private func selection(_ mode: Options) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                switch mode {
                case .action:
                    ForEach(EditAction.allCases, id: \.self) { action in
                        row(action.rawValue, selected: action == plan.action) {
                            plan.action = action
                            options = plan.engine == nil ? .engine : nil
                        }
                    }
                case .target:
                    ForEach(targets, id: \.self) { language in
                        row(language, selected: plan.target == language) {
                            plan.target = language
                            options = nil
                        }
                    }
                case .engine:
                    if !canConnect {
                        Text(EditError.access.localizedDescription).font(.caption).foregroundStyle(.secondary)
                    }
                    if prefs.engines.isEmpty {
                        Text(
                            "برای ویرایش آنلاین، در تنظیمات VazheKey بخش «ویرایش و ترجمه» یک موتور متن اضافه کنید. سرویس گفتار جداست."
                        )
                        .font(.caption).foregroundStyle(.secondary)
                    }
                    ForEach(prefs.engines + [Engine.apple]) { engine in
                        let label = engine.remote ? engine.name + " · " + engine.model : engine.name + " · روی گوشی"
                        row(label, selected: plan.choice == engine) {
                            plan.choice = engine
                            options = nil
                        }
                    }
                    row("فقط پاک‌سازی فاصله‌ها و نویسه‌ها روی گوشی", selected: false) {
                        plan.action = .tidy
                        options = nil
                    }
                }
            }
        }.frame(maxHeight: .infinity)
    }

    private func row(_ label: String, selected: Bool, choose: @escaping () -> Void) -> some View {
        Button(action: choose) {
            HStack {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                Text(label)
                Spacer()
            }.padding(.horizontal, 9).frame(minHeight: 34)
                .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 9))
        }
    }

    @ViewBuilder private var bottom: some View {
        if work != nil {
            HStack {
                ProgressView()
                Text(plan.online ? "در حال ارسال و ویرایش…" : "در حال پردازش روی گوشی…").font(.caption)
                Spacer()
                Button("لغو") {
                    work?.cancel()
                    work = nil
                }.buttonStyle(.bordered)
            }
        } else if let draft {
            HStack {
                Button("بازگشت") {
                    self.draft = nil
                    notice = ""
                    copied = false
                }
                Spacer()
                if canConnect {
                    Button(copied ? "کپی شد" : "کپی نتیجه") {
                        UIPasteboard.general.setItems([["public.utf8-plain-text": draft]], options: [.localOnly: true])
                        copied = true
                    }.buttonStyle(.bordered)
                }
                Button(inserting ? "درج متن" : "جایگزینی") {
                    if apply(draft) {
                        close()
                    } else {
                        notice = "انتخاب تغییر کرده. متن اصلی را دوباره انتخاب یا نتیجه را کپی کنید."
                    }
                }.buttonStyle(.borderedProminent)
            }.lineLimit(1).minimumScaleFactor(0.75)
        } else if plan.online && !canConnect {
            Text(EditError.access.localizedDescription).font(.caption).foregroundStyle(.red)
        } else if plan.engine == nil {
            Button("انتخاب موتور ویرایش") { options = .engine }.buttonStyle(.borderedProminent)
        } else {
            HStack(spacing: 6) {
                let info = plan.action == .tidy ? "فقط فاصله و نویسه‌ها" : destination
                Text(info).font(.caption).foregroundStyle(.secondary).lineLimit(2).minimumScaleFactor(0.78)
                Spacer(minLength: 0)
                Button(plan.online ? "ارسال و اجرا" : "اجرای محلی", action: run)
                    .buttonStyle(.borderedProminent).fixedSize().disabled(source.isEmpty)
            }
        }
    }

    private func run() {
        guard work == nil else { return }
        notice = ""
        let request = plan
        work = Task { @MainActor in
            defer { if !Task.isCancelled { work = nil } }
            do {
                let output = try await request.execute(
                    source: source, canConnect: canConnect, persian: persian,
                    onDevice: EditorService.apple, remote: EditorService.remote)
                try Task.checkCancellation()
                draft = output
            } catch {
                guard !Task.isCancelled else { return }
                if let failure = error as? EditError {
                    notice = failure.localizedDescription
                } else if (error as? URLError)?.code == .timedOut {
                    notice = "زمان پاسخ‌گویی تمام شد. دوباره تلاش کنید."
                } else {
                    notice = "اتصال به موتور ویرایش برقرار نشد."
                }
            }
        }
    }
}
