import SwiftUI

struct Introduction: View {
    var finish: () -> Void
    @State private var page = 0

    private struct Step {
        let icon: String
        let title: String
        let body: String
        let tip: String
    }
    private let steps = [
        Step(
            icon: "keyboard", title: "به VazheKey خوش آمدید",
            body:
                "فارسی و انگلیسی تایپ کنید، صدایتان را به متن تبدیل کنید و نوشته‌ها را در همان برنامه‌ای که استفاده می‌کنید ویرایش کنید.",
            tip:
                "برای نوشتن یک واژه روی حروف بکشید. روی «ا» مکث کنید تا «آ» و شکل‌های دیگر را ببینید. روی فاصله بکشید تا زبان عوض شود. اگر اول مکث کنید، نشانگر جابه‌جا می‌شود."
        ),
        Step(
            icon: "globe", title: "کیبورد را به آیفون اضافه کنید",
            body:
                "در تنظیمات آیفون وارد General و سپس Keyboard شوید. از بخش Keyboards، گزینهٔ Add New Keyboard و بعد VazheKey را انتخاب کنید.",
            tip: "در Notes روی کرهٔ زمین نگه دارید و VazheKey را بزنید. برای تایپ معمولی به دسترسی کامل نیاز ندارید."),
        Step(
            icon: "waveform", title: "گفتار فارسی، با انتخاب شما",
            body:
                "در برگهٔ نوشتن، زبان فارسی را انتخاب کنید. برای استفاده بدون اینترنت مدل Small را یک بار بگیرید. برای تبدیل آنلاین، سرویس و کلید API خودتان را اضافه کنید.",
            tip:
                "در حالت زنده، صدا از آغاز ضبط فرستاده می‌شود. در حالت فایل، ارسال با تأیید شماست. در حالت آفلاین صدا روی گوشی می‌ماند."
        ),
        Step(
            icon: "mic.fill", title: "دیکته در اپ‌های دیگر",
            body:
                "برای ضبط، Allow Full Access کیبورد را روشن کنید. روی میکروفون بزنید. اگر لازم بود، VazheKey را ظرف ۴۵ ثانیه باز کنید تا ضبط خودکار شروع شود.",
            tip:
                "به برنامهٔ قبلی برگردید. ضبط را تمام و متن را درج کنید. مدت آماده‌باش میکروفون را از تنظیمات گفتار تغییر دهید."
        ),
        Step(
            icon: "sparkles", title: "متن را بازبینی کنید",
            body:
                "AI را در نوار کیبورد بزنید، زبان و سبک را انتخاب کنید و «اعمال» را بزنید. با موتور آنلاین، بخش انتخابی یا در نبود انتخاب کل نوشته به سرویس انتخاب‌شده ارسال می‌شود. پیکان‌ها تغییرات همان کادر را برمی‌گردانند.",
            tip:
                "برای دیدن آخرین کپی، کلیپ‌بورد را از داخل AI باز کنید. لمس چرخ‌دنده زبان را عوض می‌کند و نگه داشتن آن تنظیمات را باز می‌کند."
        ),
    ]

    var body: some View {
        VStack(spacing: 18) {
            HStack {
                Text("VazheKey").font(.title3.bold())
                Spacer()
                Button("رد کردن", action: finish).font(.subheadline)
            }
            ProgressView(value: Double(page + 1), total: Double(steps.count)).tint(.lagoon)
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 28).fill(
                            LinearGradient(
                                colors: [.night, .lagoon], startPoint: .bottomLeading, endPoint: .topTrailing))
                        VStack(spacing: 12) {
                            Image(systemName: steps[page].icon).font(.system(size: 52, weight: .medium))
                                .foregroundStyle(Color.mintKey)
                            Text("\(page + 1) از \(steps.count)").font(.caption.bold()).foregroundStyle(.white)
                        }
                    }.frame(height: 154)
                    Text(steps[page].title).font(.title.bold()).fixedSize(horizontal: false, vertical: true)
                    Text(steps[page].body).font(.body).lineSpacing(6)
                    Label(steps[page].tip, systemImage: "lightbulb.fill").font(.subheadline)
                        .lineSpacing(5).padding(14).frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.lagoon.opacity(0.1), in: RoundedRectangle(cornerRadius: 16))
                }.frame(maxWidth: .infinity, alignment: .leading).id(page)
            }
            HStack {
                if page > 0 { Button("قبلی") { page -= 1 }.padding(.horizontal) }
                Button {
                    if page == steps.count - 1 { finish() } else { page += 1 }
                } label: {
                    Text(page == steps.count - 1 ? "شروع نوشتن" : "ادامه")
                        .bold().frame(maxWidth: .infinity).padding(.vertical, 6)
                }.buttonStyle(.borderedProminent)
            }
        }
        .padding(22).tint(.lagoon)
        .multilineTextAlignment(.leading)
        .environment(\.layoutDirection, .rightToLeft)
        .interactiveDismissDisabled()
    }
}

struct AppearanceSettings: View {
    @Binding var prefs: Preferences
    @Environment(\.colorScheme) var scheme
    private var style: Appearance { prefs.appearance ?? Appearance() }
    private var dark: Bool { style.theme == .automatic ? scheme == .dark : style.theme != .light }

    var body: some View {
        let metrics = KeyboardMetrics(height: CGFloat(style.height))
        Form {
            Section {
                VStack(spacing: KeyboardMetrics.belowBar) {
                    HStack {
                        Text("نسخه").frame(maxWidth: .infinity)
                        Divider().frame(height: 16)
                        Text("تست").frame(maxWidth: .infinity)
                        Divider().frame(height: 16)
                        Text("تس").frame(maxWidth: .infinity)
                        HStack(spacing: 10) {
                            Image(systemName: "mic.fill")
                            Text("AI").font(.caption.bold()).foregroundStyle(.white)
                                .frame(width: 30, height: 27)
                                .background(Color.lagoon, in: RoundedRectangle(cornerRadius: 9))
                            Image(systemName: "keyboard.chevron.compact.down")
                        }.font(.subheadline)
                    }.font(.subheadline).frame(height: metrics.bar)
                        .foregroundStyle(dark ? Color.white : Color.black)
                    VStack(spacing: metrics.gap) {
                        ForEach(prefs.layout.rows.prefix(2), id: \.self) { row in
                            HStack(spacing: prefs.layout == .compact ? 3 : 5) {
                                ForEach(Array(row), id: \.self) { key in
                                    Text(String(key)).frame(maxWidth: .infinity).frame(height: metrics.keyHeight)
                                        .foregroundStyle(dark ? Color.white : .black)
                                        .background(
                                            dark ? Color(white: 0.26) : Color.white,
                                            in: RoundedRectangle(cornerRadius: 6))
                                }
                            }
                        }
                    }
                }.environment(\.layoutDirection, .leftToRight).padding(6).background(
                    style.theme == .midnight ? Color.night : (dark ? Color.black : Color.gray.opacity(0.2)),
                    in: RoundedRectangle(cornerRadius: 14))
                HStack {
                    Text("ارتفاع")
                    Spacer()
                    Text("\(style.height) پوینت").monospacedDigit()
                }
                Slider(
                    value: Binding(
                        get: { Double(style.height) },
                        set: {
                            var updated = style
                            updated.height = Int($0)
                            prefs.appearance = updated
                        }), in: 216...320, step: 4)
                Picker(
                    "تم",
                    selection: Binding(
                        get: { style.theme },
                        set: {
                            var updated = style
                            updated.theme = $0
                            prefs.appearance = updated
                        })
                ) {
                    ForEach(KeyboardTheme.allCases, id: \.self) { theme in Text(theme.name).tag(theme) }
                }
                Button("بازنشانی ظاهر") { prefs.appearance = Appearance() }
            } footer: {
                Text(
                    "در نمای پیش‌فرض ارتفاع ۲۷۲ پوینت است. حروف و اعداد همیشه هم‌اندازه‌اند. برای بازگشت به پیش‌فرض «بازنشانی ظاهر» را بزنید. بخشی از نوار پایین را خود آیفون کنترل می‌کند. پس از تغییرات، کیبورد را ببندید و دوباره باز کنید."
                )
            }
        }.navigationTitle("ظاهر کیبورد")
    }
}
