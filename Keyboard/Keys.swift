import SwiftUI

struct Keys: View {
    @ObservedObject var board: Board
    @Environment(\.colorScheme) var scheme
    private var theme: KeyboardTheme { board.prefs.appearance?.theme ?? .automatic }
    private var dark: Bool { theme == .automatic ? scheme == .dark : theme != .light }
    private var midnight: Bool { theme == .midnight }
    private var surface: Color {
        if midnight { return .night }
        if theme == .automatic || (scheme == .dark) == dark { return .clear }
        return dark ? Color(white: 0.125) : Color(red: 0.886, green: 0.89, blue: 0.91)
    }
    private var accent: Color { dark ? .mintKey : .lagoon }
    private var regular: Color {
        midnight ? Color(red: 0.13, green: 0.23, blue: 0.34) : dark ? Color(white: 0.26) : .white
    }
    private var control: Color {
        midnight
            ? Color(red: 0.09, green: 0.17, blue: 0.24)
            : dark ? Color(white: 0.18) : Color(red: 0.715, green: 0.733, blue: 0.773)
    }
    private var rtl: Bool { board.language.rtl }

    var body: some View {
        GeometryReader { bounds in
            let metrics = KeyboardMetrics(height: bounds.size.height)
            VStack(spacing: KeyboardMetrics.belowBar) {
                bar(height: metrics.bar).zIndex(board.pane == .keys ? 0 : 2)
                content(metrics).frame(maxWidth: .infinity, maxHeight: .infinity).zIndex(1)
                if board.pane != .keys && board.globe {
                    HStack {
                        globe.frame(width: 48, height: 28)
                        Spacer()
                    }
                }
            }
            .padding(KeyboardMetrics.inset)
        }
        .buttonStyle(.plain)
        .tint(accent)
        .background(surface)
        .environment(\.colorScheme, dark ? .dark : .light)
        .environment(\.layoutDirection, .leftToRight)
        .dynamicTypeSize(...DynamicTypeSize.large)
    }

    private func bar(height: CGFloat) -> some View {
        GeometryReader { bounds in
            HStack(spacing: 0) {
                if board.pane == .keys {
                    suggestions.frame(maxWidth: .infinity, maxHeight: .infinity).clipped()
                } else {
                    Button {
                        board.open(board.pane == .clips ? .edit : .keys)
                    } label: {
                        Label(
                            board.pane == .clips ? "برگشت به AI" : "کیبورد",
                            systemImage: board.pane == .clips ? "arrow.left" : "keyboard"
                        )
                        .font(.subheadline.bold()).foregroundStyle(accent)
                        .padding(.horizontal, 8).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                }
                HStack(spacing: 0) {
                    tool(.voice, board.mic?.state == .recording ? "waveform" : "mic.fill", "دیکته")
                    Button {
                        board.open(.edit)
                    } label: {
                        Text("AI").font(.system(size: 15, weight: .bold, design: .rounded))
                            .foregroundStyle(Color.white)
                            .frame(width: 32, height: min(30, height - 2))
                            .background(Color.lagoon, in: RoundedRectangle(cornerRadius: 10))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .contentShape(Rectangle())
                    }.accessibilityLabel("ویرایش و کلیپ‌بورد")
                    Button {
                        if board.pane == .edit { board.open(.keys) } else { board.owner?.dismissKeyboard() }
                    } label: {
                        Image(systemName: board.pane == .edit ? "keyboard" : "keyboard.chevron.compact.down")
                            .foregroundStyle(board.pane == .edit ? accent : Color.primary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
                    }.accessibilityLabel(board.pane == .edit ? "برگشت به تایپ" : "مخفی کردن کیبورد")
                }.font(.system(size: 16, weight: .medium))
                    .frame(width: KeyWidths.tools(bounds.size.width), height: height)
            }
        }.frame(height: height)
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

    @ViewBuilder private func content(_ metrics: KeyboardMetrics) -> some View {
        switch board.pane {
        case .keys: typing(metrics)
        case .edit: Actions(board: board)
        case .clips:
            ShelfView(
                items: board.clips, notice: board.notice, canRead: board.full && board.proxy?.isSecureTextEntry != true,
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
        HStack(spacing: 4) {
            if board.cursorMode {
                Label("برای جابه‌جایی نشانگر انگشت را بکشید", systemImage: "arrow.left.and.right")
            } else if board.suggestions.isEmpty {
                if !board.notice.isEmpty {
                    Text(board.notice).foregroundStyle(.secondary)
                }
            } else {
                if board.needsSwipeChoice {
                    Image(systemName: "hand.tap").foregroundStyle(accent)
                        .accessibilityLabel("انتخاب واژه برای درج")
                }
                ForEach(board.suggestions, id: \.self) { item in
                    if item != board.suggestions.first { Divider().frame(height: 17) }
                    Button {
                        board.accept(item)
                    } label: {
                        Text(item).lineLimit(item.contains(" ") ? 2 : 1).minimumScaleFactor(0.7)
                            .frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
                    }
                }
            }
        }
        .environment(\.layoutDirection, rtl ? .rightToLeft : .leftToRight)
        .font(.subheadline)
    }

    private func typing(_ metrics: KeyboardMetrics) -> some View {
        GeometryReader { proxy in
            VStack(spacing: metrics.gap) {
                Letters(
                    board: board, regular: regular, control: control, accent: accent, metrics: metrics,
                    values: rows, hasShift: board.symbols || board.shifted || board.hasShift
                )
                .frame(height: metrics.characterHeight)
                bottom(width: proxy.size.width).frame(height: metrics.keyHeight)
            }
        }
    }

    private func bottom(width: CGFloat) -> some View {
        let simple = board.fa && board.prefs.layout.fullRows
        let widths = KeyWidths.bottom(width: width, simple: simple, rtl: rtl, globe: board.globe)
        return HStack(spacing: 4) {
            key(board.symbols ? "ABC" : (rtl ? "۱۲۳" : "123"), special: true) {
                board.symbols.toggle()
                board.shifted = false
                board.refresh()
            }
            if board.globe { globe }
            Image(systemName: "gearshape.fill").font(.system(size: 17))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(control, in: RoundedRectangle(cornerRadius: 7)).contentShape(Rectangle())
                .gesture(
                    LongPressGesture(minimumDuration: 0.4).exclusively(before: TapGesture())
                        .onEnded { value in
                            switch value {
                            case .first:
                                UISelectionFeedbackGenerator().selectionChanged()
                                board.open(.options)
                            case .second: board.nextLanguage()
                            }
                        }
                )
                .accessibilityLabel("زبان بعدی")
                .accessibilityHint("برای تنظیمات نگه دارید.")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { board.nextLanguage() }
                .accessibilityAction(named: "تنظیمات") { board.open(.options) }
            key("face.smiling", icon: true, special: true) { board.open(.emoji) }.accessibilityLabel("ایموجی")
            if !simple { key(rtl ? "،" : ",") { board.type(rtl ? "،" : ",") } }
            CursorSpace(board: board, regular: regular).frame(width: widths.space)
            if rtl { key("نیم", special: true) { board.type("\u{200c}") }.accessibilityLabel("نیم‌فاصله") }
            if !simple { key(".") { board.type(".") } }
            key("return", icon: true, special: true, actionKey: true) { board.type("\n") }.frame(width: widths.enter)
                .accessibilityLabel("بازگشت")
        }
    }

    private var rows: [[String]] {
        var list = board.letterRows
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
        return list.map { row in
            row.map {
                let letter = String($0)
                return board.shifted && !board.symbols && !rtl ? letter.uppercased(with: board.language.locale) : letter
            }
        }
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
            .font(.system(size: special || title.count > 1 ? 16 : 23))
            .foregroundStyle(actionKey ? Color.white : Color.primary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(actionKey ? Color.lagoon : (special ? control : regular), in: RoundedRectangle(cornerRadius: 7))
            .shadow(color: .black.opacity(0.14), radius: 0, y: 1)
            .contentShape(Rectangle())
        }.buttonStyle(KeyPress(preview: !special && !icon ? title : nil, regular: regular))
    }

}

private struct KeyPress: ButtonStyle {
    let preview: String?
    let regular: Color
    @State private var linger = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.55 : 1)
            .task(id: configuration.isPressed) {
                guard preview != nil else { return }
                if configuration.isPressed {
                    linger = true
                    return
                }
                try? await Task.sleep(nanoseconds: 115_000_000)
                if !Task.isCancelled { linger = false }
            }
            .overlay(alignment: .top) {
                if let preview, configuration.isPressed || linger {
                    KeyPreview(text: preview, height: 36, regular: regular).offset(y: -40)
                }
            }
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
