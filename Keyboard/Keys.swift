import SwiftUI

struct Keys: View {
    @ObservedObject var board: Board
    @Environment(\.colorScheme) var scheme
    private var theme: KeyboardTheme { board.prefs.appearance?.theme ?? .automatic }
    private var dark: Bool { theme == .automatic ? scheme == .dark : theme != .light }
    private var midnight: Bool { theme == .midnight }
    private var surface: Color {
        if midnight { return .night }
        return dark ? Color(white: 0.075) : Color(red: 0.90, green: 0.93, blue: 0.95)
    }
    private var accent: Color { dark ? .mintKey : .lagoon }
    private var regular: Color {
        midnight ? Color(red: 0.13, green: 0.23, blue: 0.34) : dark ? Color(white: 0.26) : .white
    }
    private var control: Color {
        midnight
            ? Color(red: 0.09, green: 0.17, blue: 0.24)
            : dark ? Color(white: 0.18) : Color(red: 0.79, green: 0.83, blue: 0.86)
    }
    private var rtl: Bool { board.language.rtl }

    var body: some View {
        VStack(spacing: 3) {
            if board.pane == .keys && (board.prefs.suggestions || board.needsSwipeChoice) && !board.symbols {
                suggestions
            }
            HStack(spacing: 4) {
                if board.pane == .keys && board.fa && board.prefs.layout.fullRows {
                    Button(board.language.id.uppercased()) { board.nextLanguage() }
                        .frame(maxWidth: .infinity, maxHeight: .infinity).accessibilityLabel("زبان بعدی")
                } else {
                    tool(.options, "slider.horizontal.3", "تنظیمات")
                }
                tool(.clips, "doc.on.clipboard", "کلیپ‌بورد")
                Button {
                    board.open(.edit)
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "sparkles")
                        Text("AI").fontWeight(.bold)
                    }.frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color.lagoon, in: Capsule()).foregroundStyle(.white)
                }.accessibilityLabel("ویرایش متن انتخابی")
                tool(.voice, "mic.fill", "دیکته و درج متن گفتار")
                    .overlay(alignment: .topTrailing) {
                        if board.prefs.speechServer?.live == true {
                            Text("زنده").font(.system(size: 9, weight: .bold)).foregroundStyle(.red)
                                .allowsHitTesting(false)
                        }
                    }
                tool(.emoji, "face.smiling", "ایموجی")
                Button {
                    if board.pane == .keys { board.owner?.dismissKeyboard() } else { board.open(.keys) }
                } label: {
                    Image(systemName: board.pane == .keys ? "keyboard.chevron.compact.down" : "keyboard")
                        .frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
                }.accessibilityLabel(board.pane == .keys ? "بستن کیبورد" : "تایپ")
            }.font(.system(size: 17, weight: .medium)).frame(height: 34).padding(.horizontal, 4)
            content.frame(maxWidth: .infinity, maxHeight: .infinity).zIndex(1)
            if board.pane != .keys && board.globe {
                HStack {
                    globe.frame(width: 48, height: 28)
                    Spacer()
                }
            }
        }
        .buttonStyle(.plain)
        .padding(4).tint(accent)
        .background(surface)
        .environment(\.colorScheme, dark ? .dark : .light)
        .environment(\.layoutDirection, .leftToRight)
        .dynamicTypeSize(...DynamicTypeSize.large)
    }

    private func tool(_ item: Board.Pane, _ icon: String, _ label: String) -> some View {
        Button {
            board.open(item)
        } label: {
            Image(systemName: icon)
                .foregroundStyle(board.pane == item ? accent : Color.primary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(board.pane == item ? accent.opacity(0.13) : Color.clear, in: Capsule())
                .contentShape(Rectangle())
        }.accessibilityLabel(label)
    }

    @ViewBuilder private var content: some View {
        switch board.pane {
        case .keys: typing
        case .edit: Actions(board: board)
        case .clips:
            ShelfView(
                items: board.clips, notice: board.notice, paste: board.paste,
                save: board.save,
                insert: {
                    board.type($0)
                    board.open(.keys)
                })
        case .emoji:
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 36))], spacing: 10) {
                    ForEach(
                        Array(
                            "😀😃😄😁😆😅😂🤣🥲😊😍🥰😘😉🙂🙃😎🤩🥳🤔🫡😐🥺😢😭😤😡🤯😴😬😇🤗🤭🫠😋😜🥹👍👎👏🙌🙏🤝🤌✌️👌👋🫶💪❤️🧡💛💚💙💜🖤🤍💔💕💯✨🔥⭐️🌙☀️🌈🌹🌸🍀🎉🎁🎂🍎🍉🍕☕️⚽️🐱🐶🦋🚗✈️📍☎️💡✅❌❓"
                        ).map { String($0) }, id: \.self
                    ) { emoji in
                        Button(emoji) { board.type(emoji) }.font(.system(size: 27))
                    }
                }.padding(5)
            }
        case .voice:
            DictationPanel(board: board)
        case .options:
            ScrollView {
                VStack(spacing: 6) {
                    ScrollView(.horizontal) {
                        HStack(spacing: 16) {
                            ForEach(board.prefs.languages) { language in
                                Button(language.name) { board.use(language) }.font(.subheadline.bold())
                            }
                        }.foregroundStyle(accent)
                    }
                    if board.fa {
                        Button("آ، همزه و اعراب") {
                            board.open(.keys)
                            board.symbols = false
                            board.shifted = true
                        }
                    }
                    Toggle(
                        "تایپ کشیدنی", isOn: Binding(get: { board.prefs.swipe }, set: { board.prefs.swipeEnabled = $0 })
                    )
                    Toggle("پیشنهاد واژه", isOn: $board.prefs.suggestions)
                    Toggle("اصلاح با فاصله", isOn: $board.prefs.correction)
                    Toggle("علامت راست‌به‌چپ", isOn: $board.prefs.directionMark)
                    Text("تغییرات موقت است. برای ذخیره و افزودن زبان یا موتور، اپ VazheKey را باز کنید.")
                        .font(.caption).foregroundStyle(.secondary)
                }.padding(.horizontal, 12).environment(\.layoutDirection, .rightToLeft)
            }
        }
    }

    private var suggestions: some View {
        HStack(spacing: 6) {
            if board.cursorMode {
                Label("برای جابه‌جایی نشانگر انگشت را بکشید", systemImage: "arrow.left.and.right")
            } else if board.suggestions.isEmpty {
                if board.notice.isEmpty {
                    Button(board.language.name) { board.nextLanguage() }
                        .foregroundStyle(.secondary).frame(maxWidth: .infinity)
                        .accessibilityLabel("زبان بعدی")
                } else {
                    Text(board.notice).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                }
            } else {
                if board.needsSwipeChoice {
                    Image(systemName: "hand.tap").foregroundStyle(accent)
                        .accessibilityLabel("انتخاب واژه برای درج")
                }
                ForEach(board.suggestions, id: \.self) { item in
                    Button {
                        board.accept(item)
                    } label: {
                        Text(item).lineLimit(1).minimumScaleFactor(0.7)
                            .frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
                    }
                }
            }
        }
        .environment(\.layoutDirection, rtl ? .rightToLeft : .leftToRight)
        .font(.subheadline).frame(height: 25)
    }

    private var typing: some View {
        GeometryReader { proxy in
            let keyHeight = max(18, (proxy.size.height - 15) / 4)
            VStack(spacing: 5) {
                if board.symbols || board.shifted {
                    ForEach(0..<3, id: \.self) { index in
                        HStack(spacing: 3) {
                            if index == 2 { shiftKey }
                            let keys = rows[index]
                            ForEach(keys.indices, id: \.self) { i in
                                let value =
                                    board.shifted && !board.symbols && !rtl
                                    ? keys[i].uppercased(with: board.language.locale) : keys[i]
                                key(value) { board.type(value.replacingOccurrences(of: "◌", with: "")) }
                            }
                            if index == 2 { deleteKey }
                        }.frame(height: keyHeight)
                    }
                } else {
                    Letters(board: board, regular: regular, control: control, accent: accent)
                        .frame(height: keyHeight * 3 + 10)
                }
                bottom(width: proxy.size.width).frame(height: keyHeight)
            }
        }
    }

    private var shiftKey: some View {
        key(board.shifted ? "shift.fill" : "shift", icon: true, special: true) { board.shifted.toggle() }
            .accessibilityLabel("تغییر نویسه‌ها")
    }
    private var deleteKey: some View {
        RepeatDelete(action: board.erase).background(control, in: RoundedRectangle(cornerRadius: 7))
    }

    private func bottom(width: CGFloat) -> some View {
        let compact = board.fa && board.prefs.layout.fullRows
        let ratio: CGFloat = compact ? (board.globe ? 0.42 : 0.49) : (board.globe ? 0.28 : 0.33)
        return HStack(spacing: 4) {
            key(board.symbols ? "ABC" : (rtl ? "۱۲۳" : "123"), special: true) {
                board.symbols.toggle()
                board.shifted = false
                board.refresh()
            }
            if board.globe { globe }
            if board.fa && board.prefs.layout.fullRows {
                key("gearshape.fill", icon: true, special: true) { board.open(.options) }.accessibilityLabel(
                    "تنظیمات و زبان‌ها")
            } else {
                key(board.language.id.uppercased(), special: true) { board.nextLanguage() }.accessibilityLabel(
                    "زبان بعدی")
                key(rtl ? "،" : ",") { board.type(rtl ? "،" : ",") }
            }
            CursorSpace(board: board, regular: regular)
                .frame(width: max(72, width * ratio))
            if rtl { key("نیم", special: true) { board.type("\u{200c}") }.accessibilityLabel("نیم‌فاصله") }
            if !board.fa || !board.prefs.layout.fullRows { key(".") { board.type(".") } }
            key("return", icon: true, special: true, actionKey: true) { board.type("\n") }.accessibilityLabel("بازگشت")
        }
    }

    private var rows: [[String]] {
        var list = board.language.rows
        if board.symbols {
            let digits = board.language.id == "fa" && board.prefs.usePersianDigits ? "۱۲۳۴۵۶۷۸۹۰" : "1234567890"
            if board.shifted {
                let extras = ["fr": "éèêëàâôîïùûüçœ", "es": "áéíóúü¿¡"]
                if let letters = extras[board.language.id] {
                    let keys = Array(letters).map { String($0) }
                    return [
                        Array(keys.prefix(8)), Array(keys.dropFirst(8)) + ["[", "]", "%", "+"],
                        ["=", "#", "_", "<", ">", "€"],
                    ]
                }
            }
            list =
                board.shifted
                ? ["[]{}#%^*+=", "_\\|~<>€£¥•", "«»؛…٫٬"]
                : [digits, "-/:;()$&@\"", rtl ? "،.؟!'٪" : ".,?!'_%"]
        } else if board.shifted && ["fa", "ar"].contains(board.language.id) {
            return [
                Array("آأإؤئءةۀيكى").map { String($0) },
                "ًٌٍَُِّْ".unicodeScalars.map { "◌" + String($0) },
                Array("؟!؛«»ـ").map { String($0) },
            ]
        }
        return list.map { row in row.map { String($0) } }
    }

    private var globe: some View {
        InputSwitch(controller: board.owner).frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(control, in: RoundedRectangle(cornerRadius: 7))
    }

    private func key(
        _ title: String, icon: Bool = false, special: Bool = false,
        actionKey: Bool = false, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Group {
                if icon { Image(systemName: title) } else { Text(title).lineLimit(1).minimumScaleFactor(0.5) }
            }
            .font(.system(size: special || title.count > 1 ? 15 : 21))
            .foregroundStyle(actionKey ? Color.white : Color.primary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(actionKey ? Color.lagoon : (special ? control : regular), in: RoundedRectangle(cornerRadius: 7))
            .shadow(color: .black.opacity(0.14), radius: 0, y: 1)
            .contentShape(Rectangle())
        }.buttonStyle(KeyPress())
    }

}

private struct KeyPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.55 : 1)
    }
}

struct RepeatDelete: View {
    let action: () -> Void
    @GestureState private var pressing = false
    @State private var repeating: Task<Void, Never>?
    var body: some View {
        Image(systemName: "delete.left").frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .updating($pressing) { _, state, _ in state = true }
                    .onChanged { gesture in
                        if abs(gesture.translation.width) > 40 || abs(gesture.translation.height) > 48 {
                            stop()
                            return
                        }
                        guard repeating == nil else { return }
                        action()
                        repeating = Task { @MainActor in
                            try? await Task.sleep(nanoseconds: 420_000_000)
                            while !Task.isCancelled {
                                action()
                                try? await Task.sleep(nanoseconds: 85_000_000)
                            }
                        }
                    }.onEnded { _ in stop() }
            )
            .onChange(of: pressing) { _, active in if !active { stop() } }
            .onDisappear { stop() }
            .accessibilityLabel("حذف").accessibilityAddTraits(.isButton).accessibilityAction { action() }
    }
    private func stop() {
        repeating?.cancel()
        repeating = nil
    }
}

private struct InputSwitch: UIViewRepresentable {
    weak var controller: KeyboardController?
    func makeUIView(context: Context) -> UIButton {
        let button = UIButton(type: .system)
        button.tintColor = .label
        button.setImage(UIImage(systemName: "globe"), for: .normal)
        button.accessibilityLabel = "کیبورد بعدی"
        button.addTarget(
            controller, action: #selector(UIInputViewController.handleInputModeList(from:with:)), for: .allTouchEvents)
        return button
    }
    func updateUIView(_ uiView: UIButton, context: Context) {}
}
