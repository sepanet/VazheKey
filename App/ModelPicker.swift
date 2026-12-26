import SwiftUI

struct ModelPicker: View {
    let server: SpeechServer
    @Binding var model: String
    @State private var confirmLive = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Menu {
                ForEach(server.choices) { option in
                    Button {
                        if option.id == SpeechServer.liveModel && model != option.id {
                            confirmLive = true
                        } else {
                            model = option.id
                        }
                    } label: {
                        Label(
                            option.label + "\n" + option.id,
                            systemImage: option.id == model ? "checkmark.circle.fill" : "waveform")
                    }
                }
            } label: {
                HStack {
                    Text("مدل").foregroundStyle(.secondary)
                    Spacer()
                    Text(model).lineLimit(1).minimumScaleFactor(0.7)
                    Image(systemName: "chevron.up.chevron.down")
                }
            }.font(.subheadline)
            if let option = server.choices.first(where: { $0.id == model }) {
                Text(option.label).font(.caption.bold())
                Text(option.detail).font(.caption).foregroundStyle(.secondary)
            }
        }
        .alert("تبدیل زنده با OpenAI فعال شود؟", isPresented: $confirmLive) {
            Button("فعال کردن ارسال زنده") { model = SpeechServer.liveModel }
            Button("لغو", role: .cancel) {}
        } message: {
            Text(
                "در این حالت با شروع هر ضبط، صدای شما مستقیم و هم‌زمان به OpenAI می‌رود. هزینه بر اساس حساب API شماست. با انتخاب مدل ضبط و تبدیل می‌توانید به ارسال پس از تأیید برگردید."
            )
        }
    }
}

struct ActiveSpeechModel: View {
    @Binding var prefs: Preferences
    var showContext = false

    var body: some View {
        if let server = prefs.speechServer, !server.choices.isEmpty {
            ModelPicker(
                server: server,
                model: Binding(
                    get: { prefs.speechServer?.model ?? server.model },
                    set: { value in
                        if let i = prefs.speechServers?.firstIndex(where: { $0.id == server.id }) {
                            prefs.speechServers?[i].model = value
                        }
                    }))
            if showContext {
                TextField(
                    "زمینهٔ گفتار یا نام‌های خاص (اختیاری)",
                    text: Binding(
                        get: { prefs.speechServer?.context ?? "" },
                        set: { value in
                            if let i = prefs.speechServers?.firstIndex(where: { $0.id == server.id }) {
                                prefs.speechServers?[i].context = String(value.prefix(300))
                            }
                        }), axis: .vertical
                ).lineLimit(1...4).autocorrectionDisabled()
                Text(
                    "مثلاً «گفت‌وگوی فارسی دربارهٔ برنامهٔ VazheKey و خیابان ولیعصر». این توضیح همراه هر ضبط آنلاین برای همین سرویس فرستاده می‌شود. از اطلاعات حساس استفاده نکنید."
                )
                .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}
