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
    static func run(
        text: String, action: EditAction, target: String, engine: Engine,
        canConnect: Bool, persian: Bool
    ) async throws -> String {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw EditError.empty }
        guard text.count <= 8000, text.utf8.count <= 48000 else { throw EditError.large }
        if action == .tidy { return Writing.normalize(text, persian: persian) }
        let prompt = action.instruction(target: target)
        if engine.kind == .apple {
            #if canImport(FoundationModels)
                if #available(iOS 26.0, *), SystemLanguageModel.default.isAvailable {
                    let session = LanguageModelSession { prompt }
                    return try await session.respond(to: text).content
                }
            #endif
            throw EditError.unavailable
        }
        guard canConnect else { throw EditError.access }
        let request = try Provider.request(engine: engine, key: Vault.key(engine.id), text: text, prompt: prompt)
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
    let source: String
    let prefs: Preferences
    let canConnect: Bool
    let persian: Bool
    let apply: (String) -> Bool
    let close: () -> Void
    @State private var selected: Engine?
    @State private var action: EditAction = .fix
    @State private var target = "فارسی"
    @State private var draft: String?
    @State private var error = ""
    @State private var work: Task<Void, Never>?

    init(
        source: String, prefs: Preferences, canConnect: Bool, persian: Bool, initial: EditAction? = nil,
        apply: @escaping (String) -> Bool, close: @escaping () -> Void
    ) {
        self.source = source
        self.prefs = prefs
        self.canConnect = canConnect
        self.persian = persian
        self.apply = apply
        self.close = close
        _action = State(initialValue: initial ?? .fix)
        if let initial, initial != .tidy, prefs.engine.kind == .rules {
            _selected = State(initialValue: prefs.engines.first ?? Engine.apple)
        }
    }

    private var engine: Engine { selected ?? prefs.engine }
    private var operation: EditAction { engine.kind == .rules ? .tidy : action }
    private var network: Bool { engine.remote && operation != .tidy }
    private var targets: [String] {
        var items = Language.presets.map(\.name)
        for language in prefs.languages where !items.contains(language.name) { items.append(language.name) }
        return items
    }

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Button {
                    close()
                } label: {
                    Image(systemName: "xmark.circle.fill").font(.title2)
                }
                .accessibilityLabel("بستن")
                Spacer()
                Text(draft == nil ? "ویرایش متن" : "پیش‌نمایش").bold()
                Spacer()
                Menu {
                    ForEach([Engine.rules, .apple] + prefs.engines) { choice in
                        Button(choice.name) {
                            selected = choice
                            error = ""
                        }
                    }
                } label: {
                    Label(engine.name, systemImage: engine.remote ? "network" : "iphone")
                        .lineLimit(1).minimumScaleFactor(0.65)
                }.disabled(work != nil || draft != nil)
            }
            ScrollView {
                Text(draft ?? source).frame(maxWidth: .infinity, alignment: .leading)
                    .environment(
                        \.layoutDirection, Writing.rtl(draft ?? source, fallback: persian) ? .rightToLeft : .leftToRight
                    )
                    .padding(9)
            }
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 12))
            if !error.isEmpty { Text(error).font(.caption).foregroundStyle(.red).lineLimit(2) }
            if work != nil {
                HStack {
                    ProgressView()
                    Text("در حال پردازش…")
                    Button("لغو") {
                        work?.cancel()
                        work = nil
                    }
                }.frame(height: 44)
            } else if let draft {
                HStack {
                    Button("بازگشت") {
                        self.draft = nil
                        error = ""
                    }
                    Spacer()
                    Button("جایگزینی") {
                        if apply(draft) { close() } else { error = "انتخاب عوض شده است. دوباره متن را انتخاب کنید." }
                    }.buttonStyle(.borderedProminent)
                }
            } else {
                if network {
                    Text("ارسال همین متن به \(engine.destination?.host ?? "؟")").font(.caption).lineLimit(1)
                        .foregroundStyle(.secondary)
                } else if engine.kind == .rules {
                    Text("اصلاح فاصله و نویسه‌ها • برای ترجمه موتور دیگری برگزینید")
                        .font(.caption).lineLimit(1).minimumScaleFactor(0.7)
                }
                HStack {
                    if engine.kind != .rules {
                        Menu {
                            ForEach(EditAction.allCases, id: \.self) { item in
                                Button(item.rawValue) {
                                    action = item
                                    error = ""
                                }
                            }
                        } label: {
                            Label(action.rawValue, systemImage: "chevron.down")
                        }
                        if action == .translate {
                            Menu(target) { ForEach(targets, id: \.self) { name in Button(name) { target = name } } }
                        }
                    }
                    Spacer()
                    Button(network ? "ارسال و اجرا" : "اجرای محلی", action: run)
                        .buttonStyle(.borderedProminent).disabled(source.isEmpty)
                }.lineLimit(1).minimumScaleFactor(0.7)
            }
        }
        .font(.subheadline)
        .padding(12)
        .environment(\.layoutDirection, .rightToLeft)
        .onDisappear { work?.cancel() }
    }

    private func run() {
        error = ""
        work = Task { @MainActor in
            do {
                let value = try await EditorService.run(
                    text: source, action: operation, target: target,
                    engine: engine, canConnect: canConnect, persian: persian)
                try Task.checkCancellation()
                guard !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw EditError.empty }
                draft = value
            } catch {
                if !Task.isCancelled {
                    self.error =
                        (error as? EditError)?.errorDescription ?? "پردازش انجام نشد. اتصال، زبان یا مدل را بررسی کنید."
                }
            }
            if !Task.isCancelled { work = nil }
        }
    }
}
