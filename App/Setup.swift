import SwiftUI

struct Setup: View {
    @Binding var prefs: Preferences
    @State private var intro = false
    @State private var addingLanguage = false
    @State private var addingEngine = false
    @State private var confirmOpenAI = false
    @State private var issue = ""

    var body: some View {
        Form {
            Section {
                Button {
                    intro = true
                } label: {
                    Label("نمایش دوبارهٔ معرفی", systemImage: "play.rectangle")
                }
                NavigationLink {
                    Guide()
                } label: {
                    Label("فعال‌سازی کیبورد و حریم خصوصی", systemImage: "lock.shield")
                }
            }
            Section {
                NavigationLink {
                    AppearanceSettings(prefs: $prefs)
                } label: {
                    Label("ارتفاع و تم کیبورد", systemImage: "paintpalette")
                }
                NavigationLink {
                    SpeechSettings(prefs: $prefs)
                } label: {
                    Label("گفتار و سرویس آنلاین", systemImage: "waveform")
                }
            }
            Section {
                Picker("چیدمان فارسی", selection: Binding(get: { prefs.layout }, set: { prefs.persianLayout = $0 })) {
                    ForEach(PersianLayout.allCases, id: \.self) { Text($0.name).tag($0) }
                }
                VStack(spacing: 4) {
                    ForEach(prefs.layout.rows, id: \.self) { row in
                        HStack(spacing: 3) {
                            ForEach(Array(row), id: \.self) { letter in
                                Text(String(letter)).font(.callout).frame(maxWidth: .infinity, minHeight: 26)
                                    .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 4))
                            }
                        }
                    }
                }.environment(\.layoutDirection, .leftToRight).padding(.vertical, 4)
                Toggle("تایپ کشیدنی", isOn: Binding(get: { prefs.swipe }, set: { prefs.swipeEnabled = $0 }))
                HelpTip(
                    "کشیدن، فاصله و حروف دیگر",
                    "روی حروف یک واژه بکشید. اگر علامت دست را دیدید، یکی از گزینه‌های بالای نوار را لمس کنید یا حذف را بزنید تا لغو شود. واژه‌نامهٔ فارسی و انگلیسی آفلاین است. برای جابه‌جایی بین زبان‌ها روی فاصله به چپ یا راست بکشید. برای حرکت نشانگر ابتدا مکث کنید. روی «ا» نگه دارید، انگشتتان را به «آ» یا یکی از شکل‌های دیگر بکشید و رها کنید. روی ردیف بالا اعداد هم در دسترس‌اند."
                )
                Toggle("پیشنهاد واژه", isOn: $prefs.suggestions)
                Toggle("اصلاح خودکار با فاصله", isOn: $prefs.correction)
                HelpTip(
                    "انتخاب واژه و فاصلهٔ جاافتاده",
                    "پایگاه آفلاین VazheKey از واژه‌نامه‌های لیلک و هضم، آمار نوشته‌های رسمی و محاوره‌ای و قواعد ساخت واژه کمک می‌گیرد. مثلاً «نمیتونستم» به «نمی‌تونستم» تبدیل می‌شود. حرف‌های مجاور، فراوانی و کلمهٔ قبلی روی ترتیب پیشنهادها اثر دارند. اگر دو واژه چسبیده باشند، مثلاً «سلامخوبی»، با زدن فاصله به «سلام خوبی» تبدیل می‌شوند. اگر چند جواب نزدیک باشند، از نوار پیشنهادها انتخاب کنید. اگر اصلاحی را نمی‌خواهید، بلافاصله حذف را بزنید یا آن واژه را به واژه‌های شخصی بیفزایید."
                )
                Toggle("اعداد فارسی", isOn: $prefs.usePersianDigits)
                Toggle("علامت جهت برای زبان‌های راست‌چین", isOn: $prefs.directionMark)
                NavigationLink {
                    VocabularySettings(prefs: $prefs)
                } label: {
                    Label("واژه‌ها، جمله‌ها و یادگیری", systemImage: "text.book.closed")
                }
            } header: {
                Text("نوشتن")
            } footer: {
                Text(
                    "با زدن فاصله، خطاهای رایج فارسی و انگلیسی و غلط‌هایی که یک اصلاح مطمئن دارند، درست می‌شوند. برای برگرداندن واژه بلافاصله حذف را بزنید. واژه‌های شخصی اصلاح نمی‌شوند. علامت نامرئی RLM در شروع پاراگراف همراه متن کپی می‌شود."
                )
            }
            Section {
                ForEach(prefs.languages) { item in
                    HStack {
                        Text(item.name)
                        Spacer()
                        Text(item.id).foregroundStyle(.secondary)
                        Button(role: .destructive) {
                            prefs.languages.removeAll { $0.id == item.id }
                        } label: {
                            Image(systemName: "minus.circle")
                        }.disabled(prefs.languages.count == 1).buttonStyle(.borderless)
                    }
                }
                Menu("افزودن زبان") {
                    ForEach(Language.presets.filter { item in !prefs.languages.contains { $0.id == item.id } }) {
                        item in
                        Button(item.name) { prefs.languages.append(item) }
                    }
                    Button("چیدمان اختصاصی") { addingLanguage = true }
                }
            } header: {
                Text("زبان‌های فعال")
            } footer: {
                Text(
                    "برای تغییر زبان روی چرخ‌دنده بزنید یا روی فاصله بکشید. برای تنظیمات، چرخ‌دنده را نگه دارید. افزودن چیدمان به‌تنهایی پشتیبانی مدل گفتار یا ویرایش را تغییر نمی‌دهد."
                )
            }
            Section {
                Picker("موتور پیش‌فرض", selection: $prefs.currentEngine) {
                    ForEach([Engine.rules, .apple] + prefs.engines) { item in Text(item.name).tag(item.id) }
                }
                ForEach(prefs.engines) { engine in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(engine.name)
                            Text(engine.destination?.host ?? "").font(.caption).foregroundStyle(.secondary)
                            Text(engine.model).font(.caption2)
                            if engine.legacyOpenAI {
                                Button("تغییر به " + Engine.suggestedChatModel) {
                                    if let i = prefs.engines.firstIndex(where: { $0.id == engine.id }) {
                                        prefs.engines[i].model = Engine.suggestedChatModel
                                    }
                                }.buttonStyle(.borderless).font(.caption)
                            }
                        }
                        Spacer()
                        Button(role: .destructive) {
                            do {
                                try Vault.set("", id: engine.id)
                                if prefs.currentEngine == engine.id { prefs.currentEngine = Engine.rules.id }
                                prefs.engines.removeAll { $0.id == engine.id }
                            } catch { issue = error.localizedDescription }
                        } label: {
                            Image(systemName: "trash")
                        }.buttonStyle(.borderless)
                    }
                }
                if prefs.speechServer?.openAI == true
                    && !prefs.engines.contains(where: { $0.endpoint == Engine.openAIChat })
                {
                    Button("راه‌اندازی ویرایش با کلید گفتار OpenAI") { confirmOpenAI = true }
                }
                Button("افزودن موتور یا سرور اختصاصی") { addingEngine = true }
                if !issue.isEmpty { Text(issue).foregroundStyle(.red) }
            } header: {
                Text("ویرایش با AI")
            } footer: {
                Text(
                    "پاک‌سازی آفلاین قاعده‌محور است. Apple Intelligence به دستگاه سازگار، iOS 26، مدل آماده و زبان پشتیبانی‌شده نیاز دارد. فارسی ممکن است در دسترس نباشد. تغییر خودکار به سرویس اینترنتی انجام نمی‌شود."
                )
            }
            Section {
                HelpTip(
                    "راهنمای ویرایش با AI",
                    "در نوار کیبورد AI را بزنید. در ویرایشگر VazheKey با دسترسی کامل، اگر چیزی انتخاب نکرده باشید، کل متن انتخاب می‌شود. در برنامه‌های دیگر ممکن است متن بدون نمایش انتخاب خوانده شود. «زبان اصلی» زبان نوشته را حفظ می‌کند. با انتخاب زبان دیگر، موتور متن ورودی را تشخیص می‌دهد و خروجی را به زبان انتخابی می‌نویسد. زبان و سبک ذخیره می‌شوند. «اعمال» یا ابزار دلخواه را بزنید. در حالت آنلاین، بخش انتخابی یا در نبود انتخاب، کل نوشته به سرویس نمایش‌داده‌شده فرستاده می‌شود. پاک‌سازی همیشه آفلاین است. برای دسترسی به کلیپ‌بورد، آیکون آن را در پنل AI بزنید."
                )
            }
            Section("مجوزها") {
                ForEach(["VazheDB", "Hazm", "PerDT", "WhisperKit"], id: \.self) { name in
                    NavigationLink(name) {
                        ScrollView {
                            if let file = Bundle.main.url(forResource: name, withExtension: "txt"),
                                let text = try? String(contentsOf: file, encoding: .utf8)
                            {
                                Text(text).font(.caption).padding().environment(\.layoutDirection, .leftToRight)
                            }
                        }.navigationTitle(name)
                    }
                }
            }
        }
        .navigationTitle("تنظیمات")
        .alert("استفاده از کلید گفتار برای ویرایش متن؟", isPresented: $confirmOpenAI) {
            Button("افزودن و انتخاب موتور") { addOpenAIText() }
            Button("لغو", role: .cancel) {}
        } message: {
            Text(
                "یک نسخهٔ جداگانه از کلید OpenAI در Keychain ذخیره می‌شود. با اجرای ویرایش آنلاین، متن انتخابی یا کل نوشته و دستور به مدل \(Engine.suggestedChatModel) فرستاده می‌شود و هزینهٔ API دارد. کلید ویرایش را از همین بخش می‌توانید جداگانه پاک کنید."
            )
        }
        .fullScreenCover(isPresented: $intro) { Introduction { intro = false } }
        .sheet(isPresented: $addingLanguage) { NewLanguage(prefs: $prefs) }
        .sheet(isPresented: $addingEngine) { NewEngine(prefs: $prefs) }
    }

    private func addOpenAIText() {
        guard let server = prefs.speechServer, server.openAI else { return }
        do {
            let key = try Vault.key(server.id)
            guard !key.isEmpty else { throw EditError.key }
            let engine = Engine(
                id: UUID().uuidString, name: "OpenAI · متن", kind: .chat, endpoint: Engine.openAIChat,
                model: Engine.suggestedChatModel)
            try Vault.set(key, id: engine.id)
            prefs.engines.append(engine)
            prefs.currentEngine = engine.id
            issue = ""
        } catch { issue = error.localizedDescription }
    }
}

struct Guide: View {
    @Environment(\.dismiss) var dismiss
    var body: some View {
        List {
            Section("۱  •  افزودن کیبورد") {
                Text("Settings → General → Keyboard → Keyboards → Add New Keyboard → VazheKey")
                    .environment(\.layoutDirection, .leftToRight)
                Text(
                    "در ویرایشگر، کرهٔ زمین را نگه دارید و VazheKey را انتخاب کنید. فیلدهای رمز و بعضی اپ‌ها فقط کیبورد سیستم را می‌پذیرند."
                )
            }
            Section("۲  •  دسترسی کامل، اختیاری") {
                Text(
                    "برای تایپ، پیشنهادها، پاک‌سازی و خواندن متن ارسالی لازم نیست. برای افزودن و تغییر کلیپ‌ها در کیبورد یا اتصال مستقیم کیبورد به سرور، Allow Full Access لازم است. می‌توانید این کارها را در اپ همراه هم انجام دهید."
                )
                Text(
                    "یادگیری فارسی اختیاری است. با روشن کردن آن، واژه‌ها و عبارت‌های پرتکرار فقط روی این دستگاه می‌مانند. خاموش کردن یادگیری آن‌ها را پاک می‌کند. با باز کردن پنل کلیپ‌بورد آخرین متن کپی‌شده نمایش داده می‌شود. آیفون ممکن است مجوز جای‌گذاری بخواهد. برای نگهداری متن، آن را سنجاق کنید. متن‌های سنجاق‌شده و متن ارسالی به کیبورد تا زمان حذف یا جایگزینی می‌مانند. اطلاعات حساس را ذخیره نکنید."
                )
            }
            Section("۳  •  گفتار فارسی") {
                Text(
                    "برای دیکته از کیبورد، دسترسی کامل را روشن کنید. مدل آفلاین یا سرویس آنلاین را انتخاب کنید. در اپ مقصد میکروفون کیبورد را بزنید. اگر ضبط آماده نیست، ظرف ۴۵ ثانیه روی اعلان بزنید یا VazheKey را باز کنید. برای دریافت اعلان، در «گفتار و سرویس آنلاین» گزینهٔ «اعلان باز کردن اپ برای دیکته» را روشن کنید. ضبط شروع می‌شود. به اپ مقصد برگردید، ضبط را پایان دهید و متن را درج کنید. برای خاموش کردن میکروفون، «خاموش» را بزنید."
                )
            }
            Section("۴  •  هوش مصنوعی") {
                Text(
                    "با باز کردن AI، تعداد نویسه‌های بخش انتخابی یا کل متنِ قابل خواندن را بررسی کنید. برای برگشت به تایپ، روی نماد کیبورد در بالا سمت راست بزنید. در AI نام زبان را لمس و زبان‌های دلخواه را سنجاق کنید. رسمیت، لحن، طول و بومی‌سازی را زیر ابزارهای AI تنظیم کنید. دو پیکان برای برگشت و انجام دوباره هستند. تا ۱۰ ویرایش اخیر هر یک از ۸ کادر آخر روی دستگاه می‌ماند. برای حذف تاریخچهٔ کادر جاری به پایین پنل AI بروید. بعضی برنامه‌ها دسترسی به کل نوشته یا شناسهٔ ثابت به کیبورد نمی‌دهند. در این صورت «انتخاب همه» را امتحان کنید."
                )
            }
            Section("۵  •  تنظیم اندازه و تم") {
                Text(
                    "در تنظیمات، ارتفاع و تم کیبورد را باز کنید. نوار را جابه‌جا کنید و با باز کردن مجدد کیبورد، اندازه را امتحان کنید."
                )
            }
        }.navigationTitle("راه‌اندازی").toolbar { Button("بستن") { dismiss() } }
    }
}

private struct NewLanguage: View {
    @Binding var prefs: Preferences
    @Environment(\.dismiss) var dismiss
    @State private var code = ""
    @State private var label = ""
    @State private var rtl = false
    @State private var rows = ["", "", ""]

    var body: some View {
        NavigationStack {
            Form {
                TextField("نام زبان", text: $label)
                TextField("کد زبان، مانند it", text: $code)
                Toggle("راست‌به‌چپ", isOn: $rtl)
                Section("ردیف‌ها از چپ به راست، هر ردیف ۱ تا ۱۲ کلید") {
                    ForEach(0..<3, id: \.self) { i in
                        TextField("ردیف \(i + 1)", text: $rows[i]).environment(\.layoutDirection, .leftToRight)
                    }
                }
                if let language = Language.custom(code: code, name: label, rtl: rtl, rows: rows),
                    !prefs.languages.contains(where: { $0.id == language.id })
                {
                    Button("افزودن") {
                        prefs.languages.append(language)
                        dismiss()
                    }
                } else {
                    Text("نام، کد یکتا و سه ردیف بدون فاصله وارد کنید.").font(.caption)
                }
            }.autocorrectionDisabled().textInputAutocapitalization(.never).navigationTitle("چیدمان تازه")
        }
    }
}

private struct NewEngine: View {
    @Binding var prefs: Preferences
    @Environment(\.dismiss) var dismiss
    @State private var name = ""
    @State private var kind = Engine.Kind.chat
    @State private var url = ""
    @State private var key = ""
    @State private var model = ""
    @State private var message = ""
    private let samples = [
        ("OpenAI", Engine.openAIChat),
        ("Gemini", "https://generativelanguage.googleapis.com/v1beta/openai/chat/completions"),
        ("Anthropic", "https://api.anthropic.com/v1/messages"),
        ("Ollama", "https://ai.example.org/v1/chat/completions"),
    ]

    var body: some View {
        NavigationStack {
            Form {
                Section("۱  •  الگو یا اطلاعات سرور خودتان") {
                    Menu("پر کردن از الگو") {
                        ForEach(samples.indices, id: \.self) { i in
                            Button(samples[i].0) {
                                name = samples[i].0
                                url = samples[i].1
                                kind = i == 2 ? .anthropic : .chat
                                key = ""
                                model = i == 0 ? Engine.suggestedChatModel : ""
                            }
                        }
                    }
                    TextField("نام نمایشی", text: $name)
                    Picker("قالب API", selection: $kind) {
                        Text("OpenAI Chat").tag(Engine.Kind.chat)
                        Text("Anthropic Messages").tag(Engine.Kind.anthropic)
                    }
                }
                Section {
                    TextField("HTTPS endpoint", text: $url, axis: .vertical).keyboardType(.URL)
                    if url == samples[0].1 {
                        Menu("مدل‌های پیشنهادی OpenAI") {
                            Button("GPT-6 Luna") { model = Engine.suggestedChatModel }
                            Button("GPT-4.1 mini · قدیمی") { model = "gpt-4.1-mini" }
                            Button("GPT-4.1 · قدیمی") { model = "gpt-4.1" }
                        }
                    }
                    TextField("Model ID", text: $model)
                    SecureField("API key", text: $key)
                } header: {
                    Text("۲  •  نشانی، شناسهٔ مدل و کلید")
                } footer: {
                    Text(
                        "نشانی کامل HTTPS را وارد کنید. برای Ollama دامنهٔ نمونه را با نشانی امن سرور خود عوض کنید. مدل را از فهرست سرویس یا ollama list بردارید. کلید فقط برای سرور بدون احراز هویت اختیاری است. کلید در Keychain همین دستگاه ذخیره می‌شود."
                    )
                }.environment(\.layoutDirection, .leftToRight)
                Section {
                    Button("ذخیره و انتخاب موتور") { add() }
                    if !message.isEmpty { Text(message).foregroundStyle(.red) }
                } footer: {
                    Text(
                        "با اجرای ویرایش آنلاین، متن انتخابی یا کل نوشته و کلید به همین دامنه ارسال می‌شوند و هزینه و سیاست حریم خصوصی سرویس اعمال می‌شود. از سرور قابل اعتماد استفاده کنید."
                    )
                }
            }
            .autocorrectionDisabled().textInputAutocapitalization(.never).navigationTitle("موتور جدید")
        }
    }

    private func add() {
        let engine = Engine(
            id: UUID().uuidString, name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            kind: kind, endpoint: url.trimmingCharacters(in: .whitespacesAndNewlines),
            model: model.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !engine.name.isEmpty, !engine.model.isEmpty, engine.destination != nil,
            !prefs.engines.contains(where: { $0.name == engine.name })
        else {
            message = "نام یکتا، مدل و نشانی کامل HTTPS بدون پارامتر لازم است."
            return
        }
        do {
            try Vault.set(key.trimmingCharacters(in: .whitespacesAndNewlines), id: engine.id)
            prefs.engines.append(engine)
            prefs.currentEngine = engine.id
            dismiss()
        } catch { message = error.localizedDescription }
    }
}

private struct VocabularySettings: View {
    @Binding var prefs: Preferences
    @State private var clear = false
    @State private var saved = ""
    var body: some View {
        Form {
            Section {
                Toggle(
                    "یادگیری فارسی روی گوشی",
                    isOn: Binding(
                        get: { prefs.learningID != nil },
                        set: { enabled in
                            if enabled {
                                prefs.learningID = UUID()
                                saved = ""
                            } else {
                                erase(keepLearning: false)
                            }
                        }))
                if prefs.learningID != nil {
                    Button("پاک کردن آموخته‌ها", role: .destructive) { clear = true }
                    if !saved.isEmpty { Text(saved).font(.footnote) }
                }
            } footer: {
                Text(
                    "با دسترسی کامل، واژه‌ها و عبارت‌های دو تا هشت‌کلمه‌ای که با خود کیبورد تکرار می‌کنید روی گوشی ذخیره می‌شوند. بعد از نوشتن کلمهٔ اول، جمله را لمس کنید. بعد از فاصله فقط ادامهٔ آن را می‌بینید. این پیشنهادها ممکن است در برنامه‌های دیگر هم دیده شوند. خاموش کردن یادگیری، آموخته‌ها را پاک می‌کند."
                )
            }
            Section {
                TextField("مثلاً نام‌ها و واژه‌های تخصصی", text: $prefs.personalWords, axis: .vertical)
                    .autocorrectionDisabled().lineLimit(2...6)
            } header: {
                Text("واژه‌های شخصی")
            } footer: {
                Text("واژه‌ها را با فاصله جدا کنید. این واژه‌ها پیشنهاد می‌شوند و با زدن فاصله تغییر نمی‌کنند.")
            }
            Section {
                TextField(
                    "مثلاً سلام وقت شما بخیر",
                    text: Binding(
                        get: { prefs.personalPhrases ?? "" },
                        set: { prefs.personalPhrases = $0 }), axis: .vertical
                )
                .autocorrectionDisabled().lineLimit(4...10)
            } header: {
                Text("عبارت‌ها و جمله‌های شخصی")
            } footer: {
                Text(
                    "هر جمله را در یک خط بنویسید. تا ۲۵۰ خط، هر خط حداکثر ۱۲۰ نویسه و برای هر کلمهٔ آغازین سه جمله. بعد از نوشتن «سلام» و فاصله، «وقت شما بخیر» پیشنهاد می‌شود. در این فهرست‌ها اطلاعات محرمانه وارد نکنید."
                )
            }
        }
        .navigationTitle("واژه‌ها و یادگیری")
        .confirmationDialog("آموخته‌های کیبورد پاک شوند؟", isPresented: $clear, titleVisibility: .visible) {
            Button("پاک کردن آموخته‌ها", role: .destructive) { erase(keepLearning: true) }
            Button("لغو", role: .cancel) {}
        } message: {
            Text("واژه‌ها و جمله‌های دستی باقی می‌مانند.")
        }
    }

    private func erase(keepLearning: Bool) {
        let old = prefs.learningID
        prefs.learningID = keepLearning ? UUID() : nil
        if let old { Store.remove(LearningStore.name(old)) }
        saved = "آموخته‌ها پاک شدند."
    }
}
