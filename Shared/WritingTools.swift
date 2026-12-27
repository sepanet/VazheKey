import SwiftUI

struct WritingTools: View {
    private enum PickerKind { case language, register, tone, length, engine }

    let translating: Bool
    let prefs: Preferences
    let sample: String
    let selected: Bool
    let canConnect: Bool
    let canUndo: Bool
    let canRedo: Bool
    let run: (EditingPlan) async throws -> Void
    let history: (EditStep) async throws -> Void

    @State private var choice: Engine?
    @State private var target: String?
    @State private var options = TranslationOptions()
    @State private var picker: PickerKind?
    @State private var notice = ""
    @State private var busy = ""
    @State private var work: Task<Void, Never>?
    @Environment(\.colorScheme) private var scheme

    private var accent: Color { scheme == .dark ? .mintKey : .lagoon }
    private var engine: Engine? { choice ?? (prefs.engine.kind == .rules ? nil : prefs.engine) }
    private var language: String {
        target ?? (Writing.rtl(sample, fallback: true) ? Language.english.name : Language.persian.name)
    }
    private var engineName: String {
        guard let engine else { return "انتخاب موتور" }
        return engine.remote ? (engine.destination?.host ?? engine.name) : engine.name
    }
    private var scope: String { sample.isEmpty ? "متن خالی" : selected ? "بخش انتخابی" : "کل متن" }

    var body: some View {
        VStack(spacing: 4) {
            header
            if let picker {
                selector(picker)
            } else {
                if !notice.isEmpty {
                    Text(notice).font(.caption).foregroundStyle(.red)
                        .lineLimit(3).minimumScaleFactor(0.82)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                ScrollView {
                    if translating { translationOptions } else { actions }
                }.scrollBounceBehavior(.basedOnSize)
                    .disabled(work != nil).opacity(work == nil ? 1 : 0.55)
            }
        }
        .padding(.horizontal, 6).padding(.bottom, 3)
        .font(.subheadline)
        .buttonStyle(.plain)
        .tint(accent)
        .environment(\.layoutDirection, .rightToLeft)
        .onChange(of: translating) { _, _ in
            cancel()
            picker = nil
            notice = ""
        }
        .onDisappear { cancel() }
    }

    private var header: some View {
        HStack(spacing: 6) {
            if picker != nil {
                Button {
                    picker = nil
                } label: {
                    Label("برگشت", systemImage: "chevron.forward").font(.subheadline.bold()).foregroundStyle(accent)
                }
                Spacer()
            } else if work != nil {
                ProgressView().controlSize(.small)
                Text(busy).font(.caption)
                Spacer()
                Button("لغو", action: cancel).foregroundStyle(accent)
            } else {
                Text(scope).font(.caption.bold()).lineLimit(1).minimumScaleFactor(0.75)
                    .foregroundStyle(.secondary).fixedSize(horizontal: true, vertical: false)
                Button {
                    picker = .engine
                    notice = ""
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: engine?.remote == true ? "cloud" : "cpu")
                        Text(engineName).lineLimit(1).minimumScaleFactor(0.75)
                        Image(systemName: "chevron.down").font(.caption2)
                    }.font(.caption).foregroundStyle(accent).padding(.horizontal, 8)
                        .frame(minHeight: 30).background(accent.opacity(0.1), in: Capsule())
                }.accessibilityLabel("انتخاب موتور، \(engineName)")
                Spacer(minLength: 0)
                HStack(spacing: 2) {
                    historyButton(.undo, available: canUndo)
                    historyButton(.redo, available: canRedo)
                }.environment(\.layoutDirection, .leftToRight)
            }
        }.frame(height: 36)
    }

    private func historyButton(_ step: EditStep, available: Bool) -> some View {
        Button {
            launch(step == .undo ? "در حال بازگردانی…" : "در حال انجام دوباره…") { try await history(step) }
        } label: {
            Image(systemName: step == .undo ? "arrow.uturn.left" : "arrow.uturn.right")
                .font(.system(size: 16, weight: .semibold)).foregroundStyle(available ? accent : .secondary)
                .frame(width: 40, height: 36).contentShape(Rectangle())
        }.disabled(!available).opacity(available ? 1 : 0.42)
            .accessibilityLabel(step == .undo ? "برگرداندن ویرایش" : "انجام دوباره")
    }

    private var actions: some View {
        VStack(spacing: 5) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: 5), spacing: 6) {
                ForEach(EditAction.writingTools, id: \.self) { action in
                    Button {
                        perform(action)
                    } label: {
                        VStack(spacing: 5) {
                            Image(systemName: action.icon).font(.system(size: 18, weight: .medium))
                                .foregroundStyle(accent)
                            Text(action.rawValue).font(.caption.weight(.medium))
                                .lineLimit(1).minimumScaleFactor(0.66)
                        }
                        .frame(maxWidth: .infinity, minHeight: 55)
                        .background(Color.primary.opacity(0.075), in: RoundedRectangle(cornerRadius: 11))
                    }
                }
            }
            Text(actionHint).font(.caption2).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 2)
        }
    }

    private var actionHint: String {
        guard !sample.isEmpty else { return "متنی بنویسید یا از کلیپ‌بورد در نوشته درج کنید." }
        guard let engine else { return "پاک‌سازی روی گوشی انجام می‌شود. برای ابزارهای دیگر موتور انتخاب کنید." }
        if engine.remote { return "با لمس ابزار، \(scope) به \(engine.name) ارسال می‌شود. پاک‌سازی آفلاین است." }
        return "ویرایش روی همین دستگاه انجام می‌شود."
    }

    private var translationOptions: some View {
        VStack(spacing: 5) {
            HStack(spacing: 5) {
                field("زبان مقصد", language, .language)
                field("رسمیت", options.register.rawValue, .register)
            }
            HStack(spacing: 5) {
                field("لحن", options.tone.rawValue, .tone)
                field("طول", options.length.rawValue, .length)
            }
            HStack(spacing: 8) {
                Toggle("بومی‌سازی", isOn: $options.localize)
                    .font(.caption.bold()).toggleStyle(.switch).controlSize(.small)
                    .accessibilityHint("اصطلاح‌ها را مطابق فرهنگ و زبان روزمرهٔ مقصد ترجمه کن")
                    .fixedSize()
                Spacer(minLength: 0)
                Button {
                    perform(.translate)
                } label: {
                    Text(engine?.remote == true ? "ارسال و ترجمه" : "ترجمه")
                        .font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.75)
                        .padding(.horizontal, 16).frame(minHeight: 36)
                        .foregroundStyle(.white).background(Color.lagoon, in: Capsule())
                }
            }.padding(.horizontal, 3)
            Text(
                options.localize
                    ? "اصطلاح‌ها با فرهنگ و زبان روزمرهٔ مقصد هماهنگ می‌شوند."
                    : "ترجمه تا جای ممکن به بیان نویسنده وفادار می‌ماند."
            )
            .font(.caption2).foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func field(_ label: String, _ value: String, _ kind: PickerKind) -> some View {
        Button {
            notice = ""
            picker = kind
        } label: {
            HStack(spacing: 4) {
                Text(label).font(.caption).foregroundStyle(.secondary)
                Spacer(minLength: 1)
                Text(value).font(.subheadline.weight(.semibold))
                Image(systemName: "chevron.down").font(.caption2).foregroundStyle(accent)
            }.lineLimit(1).minimumScaleFactor(0.66)
                .padding(.horizontal, 9).frame(minHeight: 40)
                .background(Color.primary.opacity(0.075), in: RoundedRectangle(cornerRadius: 10))
        }
    }

    private func selector(_ mode: PickerKind) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 5) {
                switch mode {
                case .engine:
                    if prefs.engines.isEmpty {
                        Text("موتور آنلاین را در تنظیمات VazheKey، بخش «ویرایش و ترجمه» اضافه کنید.").font(.caption)
                    }
                    ForEach(prefs.engines + [Engine.apple]) { item in
                        let label = item.remote ? "\(item.name) · \(item.model)" : "\(item.name) · روی گوشی"
                        row(label, chosen: item == engine) { choice = item }
                    }
                case .language:
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 5) {
                        ForEach(TranslationOptions.targets(languages: prefs.languages), id: \.self) { name in
                            row(name, chosen: name == language) { target = name }
                        }
                    }
                case .register:
                    ForEach(TranslationOptions.Register.allCases, id: \.self) { value in
                        row(value.rawValue, chosen: options.register == value) { options.register = value }
                    }
                case .tone:
                    ForEach(TranslationOptions.Tone.allCases, id: \.self) { value in
                        row(value.rawValue, chosen: options.tone == value) { options.tone = value }
                    }
                case .length:
                    ForEach(TranslationOptions.Length.allCases, id: \.self) { value in
                        row(value.rawValue, chosen: options.length == value) { options.length = value }
                    }
                }
            }
        }.scrollBounceBehavior(.basedOnSize)
    }

    private func row(_ title: String, chosen: Bool, select: @escaping () -> Void) -> some View {
        Button {
            select()
            picker = nil
        } label: {
            HStack {
                Image(systemName: chosen ? "checkmark.circle.fill" : "circle").foregroundStyle(accent)
                Text(title)
                Spacer(minLength: 0)
            }.padding(.horizontal, 9).frame(minHeight: 36)
                .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 9))
        }
    }

    private func perform(_ action: EditAction) {
        guard !sample.isEmpty else {
            notice = "ابتدا در کادر متن چیزی بنویسید."
            return
        }
        var plan = EditingPlan(source: sample, preferred: engine ?? .rules, action: action)
        guard plan.engine != nil else {
            picker = .engine
            return
        }
        guard !plan.online || canConnect else {
            notice = EditError.access.localizedDescription
            return
        }
        plan.target = language
        plan.translation = options
        let request = plan
        launch(action.rawValue + "…") { try await run(request) }
    }

    private func cancel() {
        work?.cancel()
        work = nil
    }

    private func launch(_ title: String, operation: @escaping @MainActor () async throws -> Void) {
        guard work == nil else { return }
        busy = title
        notice = ""
        work = Task { @MainActor in
            defer { if !Task.isCancelled { work = nil } }
            do {
                try Task.checkCancellation()
                try await operation()
            } catch {
                guard !Task.isCancelled else { return }
                if let failure = error as? LocalizedError {
                    notice = failure.errorDescription ?? "ویرایش انجام نشد."
                } else if (error as? URLError)?.code == .timedOut {
                    notice = "زمان پاسخ‌گویی تمام شد. دوباره تلاش کنید."
                } else {
                    notice = "اتصال به موتور ویرایش برقرار نشد."
                }
            }
        }
    }
}

extension EditAction {
    fileprivate var icon: String {
        switch self {
        case .tidy: return "wand.and.stars"
        case .fix: return "checkmark.circle"
        case .formal: return "briefcase"
        case .short: return "arrow.down.right.and.arrow.up.left"
        case .friendly: return "face.smiling"
        case .rewrite: return "arrow.triangle.2.circlepath"
        case .simplify: return "text.alignright"
        case .expand: return "arrow.up.left.and.arrow.down.right"
        case .summary: return "doc.text"
        case .bullets: return "list.bullet"
        case .translate: return "globe"
        }
    }
}
