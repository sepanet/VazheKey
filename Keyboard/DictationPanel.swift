import SwiftUI

struct DictationPanel: View {
    @ObservedObject var board: Board

    var body: some View {
        VStack(spacing: 5) {
            if let mic = board.mic, board.full {
                HStack {
                    Image(systemName: mic.state == .recording ? "record.circle.fill" : "mic.fill")
                        .foregroundStyle(mic.state == .recording ? Color.red : Color.lagoon)
                    Text(mic.liveSpeech ? "زنده • OpenAI" : mic.host ?? "روی گوشی").lineLimit(1).minimumScaleFactor(
                        0.65)
                    Text(mic.language.uppercased()).font(.caption.bold())
                    Spacer()
                    Button("خاموش") { board.send(.close) }.foregroundStyle(.red)
                }.font(.caption)
                if mic.state == .result {
                    ScrollView {
                        Text(mic.text).frame(maxWidth: .infinity, alignment: .leading)
                            .environment(
                                \.layoutDirection, Writing.rtl(mic.text, fallback: true) ? .rightToLeft : .leftToRight)
                    }
                } else {
                    if mic.state == .processing { ProgressView() }
                    if !mic.text.isEmpty {
                        ScrollView {
                            Text(mic.text).frame(maxWidth: .infinity, alignment: .leading)
                                .environment(
                                    \.layoutDirection,
                                    Writing.rtl(mic.text, fallback: true) ? .rightToLeft : .leftToRight)
                        }.defaultScrollAnchor(.bottom)
                    } else {
                        Text(mic.message).font(.subheadline).lineLimit(2).minimumScaleFactor(0.75)
                    }
                    if mic.state == .recording || mic.state == .paused {
                        Text(String(format: "%02d:%02d", mic.seconds / 60, mic.seconds % 60))
                            .font(.title3.monospacedDigit().bold()).environment(\.layoutDirection, .leftToRight)
                    }
                }
                if board.pendingMic {
                    HStack {
                        ProgressView()
                        Text("در انتظار پاسخ VazheKey…").font(.caption)
                    }
                }
                if !board.notice.isEmpty { Text(board.notice).font(.caption).foregroundStyle(.red) }
                HStack(spacing: 10) {
                    if mic.state != .ready {
                        Button("حذف") { board.send(.cancel) }.foregroundStyle(.red)
                    }
                    if mic.state == .recording || mic.state == .paused {
                        Button(mic.state == .paused ? "ادامه" : "مکث") {
                            board.send(mic.state == .paused ? .resume : .pause)
                        }.disabled(mic.seconds >= 300)
                    }
                    Spacer()
                    switch mic.state {
                    case .recording, .paused:
                        action(mic.liveSpeech ? "پایان" : mic.host == nil ? "توقف و تبدیل" : "توقف و ارسال") {
                            board.send(.finish)
                        }
                    case .failed:
                        action(
                            mic.liveSpeech ? "ارسال فایل به OpenAI" : mic.host == nil ? "تلاش دوباره" : "ارسال دوباره"
                        ) { board.send(.retry) }
                    case .processing: EmptyView()
                    case .result: action("درج متن") { board.insertTranscript(mic) }
                    case .ready: action("شروع ضبط") { board.send(.record) }
                    }
                }.lineLimit(1).minimumScaleFactor(0.75)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 9) {
                        if let launch = board.launch {
                            TimelineView(.periodic(from: launch.issued, by: 1)) { context in
                                let left = max(
                                    0, Int(ceil(MicLaunch.lifetime - context.date.timeIntervalSince(launch.issued))))
                                HStack {
                                    Label("VazheKey را باز کنید", systemImage: "mic.fill").font(.headline)
                                    Spacer()
                                    Text("\(left) ثانیه").font(.caption.monospacedDigit())
                                }
                            }
                            if board.alertOffered {
                                Label("روی اعلان بزنید یا خود برنامه را باز کنید.", systemImage: "bell.fill")
                            } else if Store.settings.dictationAlerts != true {
                                Text(
                                    "برای میان‌بر، در تنظیمات گفتار VazheKey «اعلان باز کردن اپ برای دیکته» را روشن کنید."
                                ).font(.caption)
                            }
                            Text(
                                launch.server?.live == true
                                    ? "با باز شدن برنامه، ضبط و ارسال زنده به OpenAI خودکار شروع می‌شود. سپس برگردید."
                                    : "ضبط خودکار شروع می‌شود. برای دیدن کنترل‌ها به اینجا برگردید.")
                            Button("لغو درخواست ضبط", role: .destructive) { board.cancelLaunch() }
                        } else {
                            if board.full {
                                action("درخواست ضبط") { board.tapMic() }
                            } else {
                                Text("Settings → General → Keyboard → Keyboards → VazheKey → Allow Full Access")
                                    .environment(\.layoutDirection, .leftToRight)
                            }
                        }
                        if !board.notice.isEmpty { Text(board.notice).foregroundStyle(.red) }
                        if !board.voice.isEmpty {
                            Button("درج متن ارسالی از اپ") {
                                board.cancelLaunch()
                                board.type(board.voice)
                                board.open(.keys)
                            }.buttonStyle(.borderedProminent)
                            Text(board.voice).lineLimit(2)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .font(.subheadline)
        .padding(.horizontal, 12)
        .environment(\.layoutDirection, .rightToLeft)
        .disabled(board.pendingMic)
        .task { await board.followMic() }
    }

    private func action(_ label: String, run: @escaping () -> Void) -> some View {
        Button(label, action: run).buttonStyle(.borderedProminent).tint(.lagoon)
    }
}
