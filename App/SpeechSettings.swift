import SwiftUI
import UserNotifications

struct SpeechPicker: View {
    @Binding var prefs: Preferences

    var body: some View {
        Picker(
            "تبدیل گفتار",
            selection: Binding(
                get: { prefs.speechServer?.id ?? "" },
                set: { prefs.activeSpeechID = $0.isEmpty ? nil : $0 }
            )
        ) {
            Text("آفلاین · Whisper").tag("")
            ForEach(prefs.speechServers ?? []) { server in Text(server.name).tag(server.id) }
        }
        .pickerStyle(.menu)
    }
}

struct SpeechSettings: View {
    @Binding var prefs: Preferences
    @EnvironmentObject private var voice: Voice
    @State private var asking = false
    @State private var needsAlerts = false
    @Environment(\.openURL) private var openURL
    @State private var adding = false
    @State private var issue = ""

    var body: some View {
        Form {
            Section {
                SpeechPicker(prefs: $prefs)
                ActiveSpeechModel(prefs: $prefs, showContext: true)
                ForEach(prefs.speechServers ?? []) { server in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(server.name).font(.headline)
                            Text(server.model).font(.caption)
                            Text(server.destination?.host ?? "").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button(role: .destructive) {
                            do {
                                try Vault.set("", id: server.id)
                                if prefs.activeSpeechID == server.id { prefs.activeSpeechID = nil }
                                prefs.speechServers?.removeAll { $0.id == server.id }
                            } catch { issue = error.localizedDescription }
                        } label: {
                            Image(systemName: "trash")
                        }.buttonStyle(.borderless)
                            .accessibilityLabel("حذف \(server.name)")
                    }
                }
                Button("افزودن سرویس آنلاین") { adding = true }
                if !issue.isEmpty { Text(issue).foregroundStyle(.red) }
            } footer: {
                Text(
                    "سرویس گفتار از موتور ویرایش متن جداست. برای فارسی زبان FA را انتخاب کنید. اگر اینترنت ندارید در صفحهٔ نوشتن مدل آفلاین Small را بگیرید. این مدل از Base بزرگ‌تر است."
                )
            }.disabled(voice.phase != .idle)
            if voice.phase != .idle { Text("برای تغییر سرویس، ابتدا ضبط یا دیکتهٔ کیبورد را پایان دهید.") }
            Section {
                Toggle(
                    "اعلان باز کردن اپ برای دیکته",
                    isOn: Binding(
                        get: { prefs.dictationAlerts == true },
                        set: { enabled in
                            guard enabled else {
                                prefs.dictationAlerts = false
                                MicAlert.clear()
                                return
                            }
                            asking = true
                            Task { @MainActor in
                                let granted =
                                    (try? await UNUserNotificationCenter.current().requestAuthorization(options: [
                                        .alert
                                    ])) == true
                                prefs.dictationAlerts = granted
                                needsAlerts = !granted
                                asking = false
                            }
                        })
                ).disabled(asking)
                if needsAlerts, let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                    Button("فعال کردن اعلان در تنظیمات آیفون") { openURL(url) }
                }
            } footer: {
                Text(
                    "وقتی دیکته آماده نیست، پس از لمس میکروفون کیبورد، روی اعلان بزنید تا VazheKey باز شود. اگر اعلان دیده نشد، تا ۴۵ ثانیه خود برنامه را باز کنید."
                )
            }
            Section {
                Picker(
                    "آماده‌باش پس از ضبط",
                    selection: Binding(
                        get: { prefs.idleSeconds / 60 }, set: { prefs.standbyMinutes = $0 })
                ) {
                    ForEach([1, 3, 5, 10, 15], id: \.self) { Text("\($0) دقیقه").tag($0) }
                }
            } footer: {
                Text(
                    "در آماده‌باش نشان نارنجی آیفون روشن می‌ماند. تا وقتی ضبط را شروع نکنید صدا ذخیره یا فرستاده نمی‌شود. برای خاموش کردن زودتر، «خاموش» را در کیبورد بزنید."
                )
            }.disabled(voice.phase != .idle)
            Section("راهنمای سرویس آنلاین") {
                Text(
                    "۱. از حساب API سرویس مورد نظرتان یک کلید بگیرید. هزینهٔ API ممکن است جدا از اشتراک برنامهٔ چت باشد.")
                Link("کلیدهای OpenAI", destination: URL(string: "https://platform.openai.com/api-keys")!)
                Link("کلیدهای Groq", destination: URL(string: "https://console.groq.com/keys")!)
                Text(
                    "۲. سرویس را انتخاب و کلید را ذخیره کنید. برای مقایسهٔ دقت، یک جملهٔ ثابت را با هر دو سرویس امتحان کنید."
                )
                Text(
                    "۳. در حالت معمول، فایل پس از تأیید شما ارسال می‌شود. در مدل زنده، ارسال از ابتدای ضبط شروع می‌شود. انتخاب مدل به نوع حساب و دسترسی API وابسته است."
                )
            }
        }
        .navigationTitle("گفتار و سرویس‌ها")
        .sheet(isPresented: $adding) { NewSpeechServer(prefs: $prefs) }
    }
}

private struct NewSpeechServer: View {
    @Binding var prefs: Preferences
    @Environment(\.dismiss) private var dismiss
    @State private var preset = 0
    @State private var name = ""
    @State private var url = ""
    @State private var model = ""
    @State private var key = ""
    @State private var problem = ""

    private let templates = [
        SpeechServer(
            name: "OpenAI", endpoint: SpeechServer.openAIURL, model: SpeechServer.fileModel),
        SpeechServer(
            name: "Groq", endpoint: SpeechServer.groqURL, model: "whisper-large-v3"),
        SpeechServer(name: "اختصاصی", endpoint: "", model: ""),
    ]

    var body: some View {
        NavigationStack {
            Form {
                Picker("سرویس", selection: $preset) {
                    ForEach(templates.indices, id: \.self) { i in Text(templates[i].name).tag(i) }
                }.pickerStyle(.segmented)
                    .onChange(of: preset, initial: true) { _, i in
                        name = templates[i].name
                        url = templates[i].endpoint
                        model = templates[i].model
                        key = ""
                        problem = ""
                    }
                Section {
                    TextField("نام نمایشی", text: $name)
                    if preset != 2 { ModelPicker(server: templates[preset], model: $model) }
                    VStack {
                        TextField("HTTPS endpoint", text: $url, axis: .vertical)
                            .keyboardType(.URL).disabled(preset != 2)
                        Divider()
                        if preset == 2 {
                            TextField("Model ID", text: $model)
                            Divider()
                        }
                        SecureField("API key", text: $key)
                    }.environment(\.layoutDirection, .leftToRight)
                } footer: {
                    Text(
                        "کلید در Keychain همین دستگاه ذخیره می‌شود. برای سرور اختصاصی، نشانی کامل HTTPS سازگار با Audio Transcriptions را وارد کنید. سرور باید فایل WAV و پاسخ JSON با فیلد text را پشتیبانی کند."
                    )
                }
                if !problem.isEmpty { Text(problem).foregroundStyle(.red) }
                Button("ذخیره و انتخاب سرویس") { save() }
            }
            .autocorrectionDisabled().textInputAutocapitalization(.never)
            .navigationTitle("افزودن سرویس گفتار")
            .toolbar { Button("لغو") { dismiss() } }
        }
    }

    private func save() {
        let cleaned = key.trimmingCharacters(in: .whitespacesAndNewlines)
        let server = SpeechServer(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            endpoint: url.trimmingCharacters(in: .whitespacesAndNewlines),
            model: model.trimmingCharacters(in: .whitespacesAndNewlines))
        guard server.destination != nil, !server.name.isEmpty, preset == 2 || !cleaned.isEmpty,
            !cleaned.contains(where: \.isNewline),
            !(prefs.speechServers ?? []).contains(where: { $0.name == server.name })
        else {
            problem = "نام یکتا، نشانی امن، مدل و کلید را بررسی کنید."
            return
        }
        do {
            try Vault.set(cleaned, id: server.id)
            prefs.speechServers = (prefs.speechServers ?? []) + [server]
            prefs.activeSpeechID = server.id
            dismiss()
        } catch { problem = error.localizedDescription }
    }
}

struct VoiceCard: View {
    @ObservedObject var voice: Voice
    @Binding var prefs: Preferences
    @State private var deleteModels = false
    private var online: Bool { prefs.speechServer != nil }
    private var live: Bool { prefs.speechServer?.live == true }
    private var stopLabel: String {
        if live { return voice.phase == .retry ? "ارسال فایل به OpenAI" : "پایان" }
        return online ? "ارسال و تبدیل" : "تبدیل"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("گفتار به متن", systemImage: "waveform").font(.headline)
                Spacer()
                Menu {
                    Button("خودکار") { voice.language = "auto" }
                    ForEach(prefs.languages) { item in
                        Button(item.name) { voice.language = String(item.id.prefix(while: { $0 != "-" })) }
                    }
                } label: {
                    Label(voice.language == "fa" ? "فارسی" : voice.language.uppercased(), systemImage: "globe")
                }
                .disabled(voice.phase != .idle)
            }
            if voice.phase == .idle {
                HStack {
                    SpeechPicker(prefs: $prefs).labelsHidden()
                    Spacer()
                    NavigationLink {
                        SpeechSettings(prefs: $prefs)
                    } label: {
                        Label("سرویس آنلاین", systemImage: "plus.circle")
                    }
                }.font(.subheadline)
                ActiveSpeechModel(prefs: $prefs)
                if !online {
                    Picker("مدل", selection: $voice.model) {
                        Text("Small · دقیق‌تر").tag("small")
                        Text("Base · سبک").tag("base")
                    }.pickerStyle(.segmented)
                    if !voice.ready {
                        Text("برای تبدیل آفلاین، مدل چندزبانه را یک بار بگیرید. حجم آن چند صد مگابایت است.")
                            .font(.subheadline)
                        Button {
                            Task { await voice.download() }
                        } label: {
                            Label("دریافت مدل", systemImage: "arrow.down.circle.fill").frame(maxWidth: .infinity)
                        }.buttonStyle(.borderedProminent)
                    }
                }
                if online || voice.ready {
                    Button {
                        Task { await voice.start(keyboard: false, server: prefs.speechServer) }
                    } label: {
                        Label(live ? "شروع ضبط و ارسال زنده" : "ضبط در برنامه", systemImage: "mic.fill").frame(
                            maxWidth: .infinity)
                    }.buttonStyle(.borderedProminent)
                    Text(
                        "برای دیکته در اپ دیگر، همان‌جا میکروفون کیبورد را بزنید. اگر پیام باز کردن VazheKey آمد، فقط برنامه را باز کنید."
                    )
                    .font(.footnote).foregroundStyle(.secondary)
                }
                if !online && voice.ready {
                    Button("حذف مدل‌های گفتار", role: .destructive) { deleteModels = true }.font(.caption)
                }
            } else if voice.mic != nil {
                if let mic = voice.mic {
                    Label("میکروفون کیبورد روشن است", systemImage: "mic.fill").foregroundStyle(.red)
                    if [.ready, .paused, .result, .failed].contains(mic.state) {
                        Text("خاموشی خودکار تا \(mic.secondsLeft) ثانیهٔ دیگر").font(.caption)
                    }
                    if mic.state == .recording || mic.state == .paused || mic.state == .failed {
                        HStack {
                            if mic.state != .failed {
                                Text("\(voice.seconds) ثانیه").monospacedDigit()
                                Button(mic.state == .paused ? "ادامه" : "مکث") { voice.togglePause() }
                                    .disabled(mic.seconds >= 300)
                            }
                            Spacer()
                            Button(stopLabel) { voice.finish() }.buttonStyle(.borderedProminent)
                        }
                        Text("برای دیدن پنل دیکته به برنامهٔ قبلی برگردید.").font(.caption)
                    }
                    if mic.state == .result {
                        Button("انتقال متن به ویرایشگر") {
                            voice.result = mic.text
                            voice.shutDown()
                        }
                    }
                    Button("خاموش کردن و حذف دیکته", role: .destructive) { voice.shutDown() }
                        .buttonStyle(.bordered)
                }
            } else if [.recording, .paused, .retry].contains(voice.phase) {
                HStack(spacing: 12) {
                    Text(String(format: "%02d:%02d", voice.seconds / 60, voice.seconds % 60))
                        .monospacedDigit().environment(\.layoutDirection, .leftToRight)
                    if voice.phase != .retry && voice.seconds < 300 {
                        Button(voice.phase == .paused ? "ادامه" : "مکث") { voice.togglePause() }
                    }
                    Spacer()
                    Button(stopLabel) { voice.finish() }.buttonStyle(.borderedProminent)
                    Button(role: .destructive) {
                        voice.shutDown()
                    } label: {
                        Image(systemName: "trash")
                    }
                    .accessibilityLabel("حذف ضبط")
                }.lineLimit(1).minimumScaleFactor(0.75)
            } else {
                HStack {
                    ProgressView()
                    if voice.phase == .decoding {
                        Button("لغو و حذف صدا", role: .destructive) { voice.shutDown() }
                    }
                }
            }
            if !voice.partial.isEmpty && [.recording, .paused, .decoding].contains(voice.phase) {
                ScrollView {
                    Text(voice.partial).frame(maxWidth: .infinity, alignment: .leading)
                        .environment(
                            \.layoutDirection, Writing.rtl(voice.partial, fallback: true) ? .rightToLeft : .leftToRight)
                }.defaultScrollAnchor(.bottom).frame(height: 100)
                    .padding(10).background(Color.lagoon.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
            }
            if let server = prefs.speechServer {
                Text(
                    live
                        ? "ارسال زنده به OpenAI از لحظهٔ شروع ضبط • هزینه طبق حساب سرویس"
                        : "ارسال صدا با تأیید شما به ⁦\(server.destination?.host ?? "")⁩ • هزینه طبق حساب سرویس"
                )
                .font(.caption).foregroundStyle(.secondary)
            }
            if !voice.message.isEmpty { Text(voice.message).font(.subheadline).foregroundStyle(.secondary) }
            HelpTip(
                "راهنمای ضبط و دیکته",
                "در حالت آفلاین، صدا روی گوشی پردازش می‌شود. برای فارسی از Small یا سرویس آنلاین با زبان فارسی استفاده کنید. برای دیکته با کیبورد، یک بار دسترسی کامل و مجوز میکروفون را بدهید. روی میکروفون کیبورد بزنید. اگر نشست فعال نیست، تا ۴۵ ثانیه VazheKey را باز کنید. ضبط خودکار شروع می‌شود. به اپ مقصد برگردید و پس از تبدیل، متن را بررسی و درج کنید."
            )
        }
        .padding(16).background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22))
        .confirmationDialog("حذف همهٔ مدل‌های گفتار؟", isPresented: $deleteModels, titleVisibility: .visible) {
            Button("حذف مدل‌ها", role: .destructive) { voice.removeModels() }
        }
    }
}
