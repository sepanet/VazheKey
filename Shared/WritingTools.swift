import SwiftUI

struct WritingTools: View {
    private enum PickerKind { case language, register, tone, length, engine }

    let prefs: Preferences
    let sample: String
    let selected: Bool
    let canConnect: Bool
    let canUndo: Bool
    let canRedo: Bool
    let clipboard: () -> Void
    let clearHistory: () throws -> Void
    let run: (EditingPlan) async throws -> Void
    let history: (EditStep) async throws -> Void

    var scopeLabel: String? = nil

    @State private var settings = WritingPreferences()
    @State private var picker: PickerKind?
    @State private var notice = ""
    @State private var busy = ""
    @State private var work: Task<Void, Never>?
    @State private var confirmingClear = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.scenePhase) private var phase

    private var accent: Color { scheme == .dark ? .mintKey : .lagoon }
    private var engine: Engine? {
        if let id = settings.engineID, settings.defaultID == prefs.currentEngine {
            return (prefs.engines + [Engine.apple]).first { $0.id == id }
        }
        return prefs.engine.kind == .rules ? nil : prefs.engine
    }
    private var languages: [OutputLanguage] { OutputLanguage.catalog(prefs.languages) }
    private var language: OutputLanguage {
        languages.first { $0.id == settings.language } ?? .original
    }
    private var engineName: String {
        guard let engine else { return "انتخاب موتور" }
        return engine.remote ? (engine.destination?.host ?? engine.name) : engine.name
    }

    var body: some View {
        VStack(spacing: 4) {
            if picker == .language {
                LanguageBrowser(settings: $settings, catalog: languages) { picker = nil }
            } else if let picker {
                selector(picker)
            } else {
                header
                if !notice.isEmpty {
                    Button {
                        notice = ""
                    } label: {
                        Text(notice).font(.caption).foregroundStyle(.red)
                            .lineLimit(3).minimumScaleFactor(0.82)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                ScrollView {
                    VStack(spacing: 4) {
                        controls
                        actions
                        styleControls
                        Text(actionHint).font(.caption2).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 3)
                        maintenance
                    }
                }.scrollBounceBehavior(.basedOnSize)
                    .disabled(work != nil).opacity(work == nil ? 1 : 0.55)
            }
        }
        .padding(.horizontal, 4).padding(.bottom, 2)
        .font(.subheadline)
        .buttonStyle(.plain)
        .tint(accent)
        .environment(\.layoutDirection, .rightToLeft)
        .onAppear { settings = Store.writing }
        .onChange(of: phase) { _, value in
            if value == .active { settings = Store.writing }
            if value == .background { cancel() }
        }
        .onChange(of: sample) { _, _ in
            if scopeLabel == nil { notice = "" }
            confirmingClear = false
        }
        .onChange(of: settings) { _, value in
            if value != Store.writing { Store.remember(value, share: canConnect) }
        }
        .onDisappear { cancel() }
    }

    @ViewBuilder private var header: some View {
        if work != nil {
            HStack {
                ProgressView().controlSize(.small)
                Text(busy).font(.caption)
                Spacer()
                Button("لغو", action: cancel).foregroundStyle(accent)
            }.frame(height: 44)
        } else {
            HStack(spacing: 5) {
                Button {
                    picker = .engine
                    notice = ""
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(scopeLabel ?? (selected ? "بخش انتخابی" : "کل متن")).font(.caption.bold()).lineLimit(1)
                            .minimumScaleFactor(0.75)
                        HStack(spacing: 4) {
                            Image(systemName: engine?.remote == true ? "cloud" : "cpu")
                            Text(engineName)
                            Image(systemName: "chevron.down").font(.system(size: 9))
                        }.font(.caption2).foregroundStyle(accent).lineLimit(1).minimumScaleFactor(0.7)
                    }.frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                }.accessibilityLabel("انتخاب موتور، \(engineName)")
                Button(action: clipboard) {
                    Image(systemName: "doc.on.clipboard").font(.system(size: 19, weight: .medium))
                        .frame(width: 44, height: 44)
                        .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
                }.accessibilityLabel("کلیپ‌بورد")
                HStack(spacing: 5) {
                    historyButton(.undo, available: canUndo)
                    historyButton(.redo, available: canRedo)
                }.environment(\.layoutDirection, .leftToRight)
            }
        }
    }

    private func historyButton(_ step: EditStep, available: Bool) -> some View {
        Button {
            launch(step == .undo ? "در حال بازگردانی…" : "در حال انجام دوباره…") { try await history(step) }
        } label: {
            Image(systemName: step == .undo ? "arrow.uturn.left" : "arrow.uturn.right")
                .font(.system(size: 20, weight: .semibold)).foregroundStyle(available ? accent : Color.secondary)
                .frame(width: 54, height: 44)
                .background(
                    available ? accent.opacity(0.16) : Color.primary.opacity(0.05),
                    in: RoundedRectangle(cornerRadius: 12))
        }.disabled(!available).opacity(available ? 1 : 0.48)
            .accessibilityLabel(step == .undo ? "برگرداندن ویرایش" : "انجام دوباره")
    }

    private var controls: some View {
        HStack(spacing: 5) {
            Button {
                notice = ""
                picker = .language
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "globe").foregroundStyle(accent)
                    Text(language.name).font(.subheadline.weight(.medium))
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.down").font(.caption2)
                }.padding(.horizontal, 9).frame(minHeight: 32)
                    .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 10))
            }.accessibilityLabel("زبان، \(language.name)")
            Button {
                perform(.apply)
            } label: {
                Text("اعمال").font(.subheadline.bold()).frame(width: 78, height: 32)
                    .foregroundStyle(.white).background(Color.lagoon, in: RoundedRectangle(cornerRadius: 10))
            }
        }.lineLimit(1).minimumScaleFactor(0.7)
    }

    private var actions: some View {
        VStack(spacing: 4) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: 5), spacing: 4) {
                ForEach(EditAction.writingTools, id: \.self) { action in
                    Button {
                        perform(action)
                    } label: {
                        VStack(spacing: 2) {
                            Image(systemName: action.icon).font(.system(size: 15, weight: .medium))
                                .foregroundStyle(accent)
                            Text(action.rawValue).font(.caption).lineLimit(1).minimumScaleFactor(0.66)
                        }
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background(Color.primary.opacity(0.075), in: RoundedRectangle(cornerRadius: 10))
                    }
                }
            }
        }
    }

    private var actionHint: String {
        guard let engine else { return "پاک‌سازی روی گوشی انجام می‌شود. برای ابزارهای دیگر موتور انتخاب کنید." }
        if engine.remote { return "اجرای ابزار، متن را به \(engine.name) می‌فرستد. پاک‌سازی آفلاین است." }
        return "ویرایش روی همین دستگاه انجام می‌شود."
    }

    private func selector(_ mode: PickerKind) -> some View {
        VStack(spacing: 4) {
            HStack {
                Button {
                    picker = nil
                } label: {
                    Label("برگشت", systemImage: "chevron.forward").font(.subheadline.bold()).foregroundStyle(accent)
                        .frame(height: 32)
                }
                Spacer()
                Text(mode == .register ? "رسمیت" : mode == .tone ? "لحن" : mode == .length ? "طول" : "موتور")
                    .font(.subheadline.bold())
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 5) {
                    switch mode {
                    case .engine:
                        if prefs.engines.isEmpty {
                            Text("موتور آنلاین را در تنظیمات VazheKey، بخش «ویرایش با AI» اضافه کنید.").font(.caption)
                        }
                        ForEach(prefs.engines + [Engine.apple]) { item in
                            let label = item.remote ? "\(item.name) · \(item.model)" : "\(item.name) · روی گوشی"
                            row(label, chosen: item == engine) {
                                settings.defaultID = prefs.currentEngine
                                settings.engineID = item.id
                                picker = nil
                            }
                        }
                    case .register:
                        ForEach(TranslationOptions.Register.allCases, id: \.self) { value in
                            row(value.rawValue, chosen: settings.style.register == value) {
                                settings.style.register = value
                                picker = nil
                            }
                        }
                    case .tone:
                        ForEach(TranslationOptions.Tone.allCases, id: \.self) { value in
                            row(value.rawValue, chosen: settings.style.tone == value) {
                                settings.style.tone = value
                                picker = nil
                            }
                        }
                    case .length:
                        ForEach(TranslationOptions.Length.allCases, id: \.self) { value in
                            row(value.rawValue, chosen: settings.style.length == value) {
                                settings.style.length = value
                                picker = nil
                            }
                        }
                    case .language: EmptyView()
                    }
                }
            }.scrollBounceBehavior(.basedOnSize)
        }
    }

    private var styleControls: some View {
        HStack(spacing: 4) {
            style("رسمیت", settings.style.register.rawValue, .register)
            style("لحن", settings.style.tone.rawValue, .tone)
            style("طول", settings.style.length.rawValue, .length)
            Button {
                settings.style.localize.toggle()
            } label: {
                VStack(spacing: 2) {
                    Image(systemName: settings.style.localize ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(settings.style.localize ? accent : Color.secondary)
                    Text("بومی‌سازی").font(.caption.bold()).lineLimit(1).minimumScaleFactor(0.7)
                }.frame(maxWidth: .infinity, minHeight: 40)
                    .background(
                        settings.style.localize ? accent.opacity(0.14) : Color.primary.opacity(0.06),
                        in: RoundedRectangle(cornerRadius: 10))
            }.accessibilityValue(settings.style.localize ? "روشن" : "خاموش")
        }
    }

    private var maintenance: some View {
        VStack(spacing: 4) {
            Button("بازنشانی سبک") {
                settings.style = TranslationOptions()
                confirmingClear = false
            }.font(.caption.bold()).foregroundStyle(accent).frame(minHeight: 32)
            Divider()
            Text("۱۰ تغییر اخیر هر کادر روی همین دستگاه می‌ماند.").font(.caption).foregroundStyle(.secondary)
            Button(confirmingClear ? "تأیید حذف تاریخچهٔ این کادر" : "پاک کردن تاریخچهٔ این کادر") {
                if confirmingClear {
                    do { try clearHistory() } catch { notice = FieldFailure.storage.localizedDescription }
                    confirmingClear = false
                } else {
                    confirmingClear = true
                }
            }.foregroundStyle(.red).font(.caption.bold()).frame(minHeight: 30)
        }
    }

    private func style(_ title: String, _ value: String, _ mode: PickerKind) -> some View {
        Button {
            picker = mode
        } label: {
            VStack(spacing: 3) {
                HStack(spacing: 3) {
                    Text(title).font(.caption2)
                    Image(systemName: "chevron.down").font(.system(size: 8))
                }.foregroundStyle(.secondary)
                Text(value).font(.caption.bold()).lineLimit(1).minimumScaleFactor(0.72)
            }.frame(maxWidth: .infinity, minHeight: 40)
                .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 10))
        }
    }

    private func row(_ title: String, chosen: Bool, select: @escaping () -> Void) -> some View {
        Button(action: select) {
            HStack {
                Image(systemName: chosen ? "checkmark.circle.fill" : "circle").foregroundStyle(accent)
                Text(title)
                Spacer(minLength: 0)
            }.padding(.horizontal, 9).frame(minHeight: 36)
                .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 9))
        }
    }

    private func perform(_ action: EditAction) {
        var plan = EditingPlan(source: sample, preferred: engine ?? .rules, action: action)
        guard plan.engine != nil else {
            picker = .engine
            return
        }
        guard !plan.online || canConnect else {
            notice = EditError.access.localizedDescription
            return
        }
        plan.target = language.instructionName
        plan.targetCode = language.id
        plan.translation = settings.style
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
        case .apply: return "checkmark"
        }
    }
}
