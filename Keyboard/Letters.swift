import SwiftUI

struct Letters: View {
    @ObservedObject var board: Board
    let regular: Color
    let control: Color
    let accent: Color
    let metrics: KeyboardMetrics
    let values: [[String]]
    let hasShift: Bool
    @State private var keyCenter: CGPoint?
    @State private var released: (text: String, center: CGPoint)?
    @State private var hidePreview: Task<Void, Never>?
    private var inset: CGFloat {
        board.fa && board.prefs.layout == .compact ? 1.5 : 2.5
    }
    @State private var trail: [CGPoint] = []
    @State private var pressed = ""
    @State private var hold: Task<Void, Never>?
    @State private var strip: AlternateStrip?
    @State private var highlight: Int?
    @GestureState private var touching = false

    var body: some View {
        GeometryReader { geo in
            let height = metrics.keyHeight
            // Include half of each visual gap in the adjacent key's hit area.
            VStack(spacing: 0) {
                ForEach(0..<3, id: \.self) { row in
                    let keys = values[row]
                    HStack(spacing: 0) {
                        if row == 2 && hasShift {
                            Button {
                                board.shifted.toggle()
                            } label: {
                                Image(systemName: board.shifted ? "shift.fill" : "shift").frame(
                                    maxWidth: .infinity, maxHeight: .infinity
                                )
                                .background(control, in: RoundedRectangle(cornerRadius: 7))
                            }.accessibilityLabel("تغییر نویسه‌ها").padding(.horizontal, inset).padding(
                                .top, metrics.gap / 2)
                        }
                        ForEach(keys.indices, id: \.self) { index in
                            let count = keys.count + (row == 2 ? (hasShift ? 2 : 1) : 0)
                            let left = row == 2 && hasShift ? 1 : 0
                            let width = geo.size.width / CGFloat(count)
                            let center = CGPoint(
                                x: (CGFloat(index + left) + 0.5) * width,
                                y: metrics.centerY(row: row))
                            letterKey(
                                keys[index], row: row, index: index, center: center, size: geo.size,
                                height: height
                            )
                            .frame(width: width)
                        }
                        if row == 2 {
                            RepeatDelete(action: board.erase)
                                .background(control, in: RoundedRectangle(cornerRadius: 7))
                                .padding(.horizontal, inset).padding(.top, metrics.gap / 2)
                        }
                    }.frame(height: height + (row == 1 ? metrics.gap : metrics.gap / 2))
                }
            }
            .coordinateSpace(name: "letterGrid")
            .overlay {
                if let strip {
                    popover(strip, height: height)
                } else if let center = keyCenter ?? released?.center, !board.cursorMode {
                    let bubble = metrics.previewHeight
                    KeyPreview(text: released?.text ?? pressed, height: bubble, regular: regular)
                        .position(
                            x: min(geo.size.width - 22, max(22, center.x)), y: center.y - height / 2 - bubble / 2 - 4)
                } else if trail.count > 1 {
                    Path { p in p.addLines(trail) }
                        .stroke(
                            Color.blue.opacity(0.76),
                            style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round)
                        )
                        .allowsHitTesting(false)
                }
            }
            .onChange(of: touching) { _, active in if !active { reset() } }
            .onDisappear {
                reset()
                clearPreview()
            }
        }
    }

    private func letterKey(_ letter: String, row: Int, index: Int, center: CGPoint, size: CGSize, height: CGFloat)
        -> some View
    {
        let options =
            board.symbols || board.shifted
            ? []
            : KeyAlternates.choices(
                for: letter, row: row, index: index, language: board.language.id,
                persianDigits: board.prefs.usePersianDigits)
        return Text(board.cursorMode ? "" : letter)
            .font(.system(size: min(24, height * 0.74)))
            .lineLimit(1).minimumScaleFactor(0.75)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .topTrailing) {
                if let hint = options.first, !board.cursorMode && height >= 31 {
                    Text(hint).font(.system(size: 10)).foregroundStyle(.secondary)
                        .padding(.trailing, 3).padding(.top, 1)
                }
            }
            .background(pressed == letter ? accent.opacity(0.38) : regular, in: RoundedRectangle(cornerRadius: 6))
            .shadow(color: .black.opacity(0.15), radius: 0, y: 1)
            .padding(.horizontal, inset)
            .padding(.top, row == 0 ? 0 : metrics.gap / 2)
            .padding(.bottom, row == 2 ? 0 : metrics.gap / 2)
            .contentShape(Rectangle())
            .gesture(stroke(letter: letter, options: options, center: center, size: size, height: height))
            .accessibilityLabel(letter).accessibilityAddTraits(.isButton)
            .accessibilityAction { insert(letter) }
            .accessibilityActions {
                ForEach(options, id: \.self) { option in Button(option) { board.type(option) } }
            }
    }

    private func popover(_ strip: AlternateStrip, height: CGFloat) -> some View {
        let h = metrics.previewHeight
        return HStack(spacing: 0) {
            ForEach(strip.labels.indices, id: \.self) { i in
                Text(strip.labels[i])
                    .font(.system(size: h * 0.68, weight: .medium))
                    .foregroundStyle(highlight == i ? Color.white : Color.primary)
                    .frame(width: strip.slot, height: h)
                    .background(highlight == i ? Color.lagoon : Color.clear, in: RoundedRectangle(cornerRadius: 8))
            }
        }
        .padding(3).background(regular, in: RoundedRectangle(cornerRadius: 11))
        .overlay(RoundedRectangle(cornerRadius: 11).stroke(Color.primary.opacity(0.14)))
        .shadow(color: .black.opacity(0.3), radius: 5, y: 2)
        .position(x: strip.left + strip.width / 2, y: strip.center.y - height / 2 - h / 2 - 5)
        .allowsHitTesting(false)
    }

    private func stroke(letter: String, options: [String], center: CGPoint, size: CGSize, height: CGFloat)
        -> some Gesture
    {
        DragGesture(minimumDistance: 0, coordinateSpace: .named("letterGrid"))
            .updating($touching) { _, isDown, _ in isDown = true }
            .onChanged { value in
                if pressed.isEmpty {
                    clearPreview()
                    pressed = letter
                    keyCenter = center
                    trail = [value.startLocation]
                    if !options.isEmpty {
                        hold = Task { @MainActor in
                            try? await Task.sleep(nanoseconds: 350_000_000)
                            guard !Task.isCancelled, pressed == letter else { return }
                            let picker = AlternateStrip(values: options, keyCenter: center, width: size.width)
                            highlight = picker.defaultIndex
                            strip = picker
                            UISelectionFeedbackGenerator().selectionChanged()
                        }
                    }
                }
                guard pressed == letter else { return }
                if let strip {
                    let i = strip.selection(at: value.location, height: height)
                    if i != highlight {
                        highlight = i
                        if i != nil { UISelectionFeedbackGenerator().selectionChanged() }
                    }
                    return
                }
                let travel = Glide.distance(value.location, value.startLocation)
                if travel > 11 { hold?.cancel() }
                if travel > (board.canSwipe ? max(18, min(size.width / 20, height * 0.72)) : 24) {
                    keyCenter = nil
                }
                guard board.canSwipe, let point = trail.last, Glide.distance(point, value.location) > 1.8 else {
                    return
                }
                if trail.count < 600 { trail.append(value.location) } else { trail[trail.count - 1] = value.location }
            }
            .onEnded { value in
                defer { reset() }
                if let strip {
                    if let i = strip.selection(at: value.location, height: height) { board.type(strip.labels[i]) }
                    return
                }
                let rect = CGRect(origin: .zero, size: size).insetBy(dx: -10, dy: -12)
                guard rect.contains(value.location) else { return }
                let points = trail.isEmpty ? [value.startLocation, value.location] : trail + [value.location]
                if board.canSwipe,
                    points.contains(where: {
                        Glide.distance(value.startLocation, $0) > max(18, min(size.width / 20, height * 0.72))
                    })
                {
                    let path = points.map { point in
                        metrics.gridPoint(point, width: size.width)
                    }
                    board.swipe(path)
                } else if Glide.distance(value.startLocation, value.location) < 24 {
                    // SwiftUI can coalesce touch-down and release into one frame.
                    // Keep the bubble, never the gesture, alive for a quick tap.
                    clearPreview()
                    released = (letter, center)
                    hidePreview = Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 115_000_000)
                        guard !Task.isCancelled else { return }
                        released = nil
                    }
                    insert(letter)
                }
            }
    }

    private func clearPreview() {
        hidePreview?.cancel()
        hidePreview = nil
        released = nil
    }

    private func insert(_ letter: String) {
        board.type(letter.replacingOccurrences(of: "◌", with: ""))
    }

    private func reset() {
        keyCenter = nil
        hold?.cancel()
        hold = nil
        pressed = ""
        strip = nil
        highlight = nil
        trail.removeAll(keepingCapacity: true)
    }
}

struct KeyPreview: View {
    let text: String
    let height: CGFloat
    let regular: Color
    var body: some View {
        Text(text).font(.system(size: height * 0.72, weight: .medium))
            .lineLimit(1).minimumScaleFactor(0.65)
            .frame(width: 44, height: height)
            .background(regular, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.primary.opacity(0.16)))
            .shadow(color: .black.opacity(0.28), radius: 3, y: 2)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

struct CursorSpace: View {
    @ObservedObject var board: Board
    let regular: Color
    @GestureState private var down = false
    @State private var gesture = SpaceInteraction()
    @State private var motion = CursorMotion()
    @State private var anchor: CGFloat = 0
    @State private var timer: Task<Void, Never>?

    private var title: String {
        if board.cursorMode { return "↔" }
        if gesture.offset != 0, board.prefs.languages.count > 1,
            let next = board.language(at: gesture.offset)
        {
            return next.name
        }
        return board.fa ? "فاصله" : board.language.name
    }
    var body: some View {
        Text(title).font(.subheadline).lineLimit(1).minimumScaleFactor(0.7)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay {
                if !board.cursorMode && board.prefs.languages.count > 1 {
                    HStack {
                        Image(systemName: "chevron.left")
                        Spacer()
                        Image(systemName: "chevron.right")
                    }.font(.system(size: 9, weight: .medium)).foregroundStyle(.secondary).padding(.horizontal, 7)
                }
            }
            .background(regular.opacity(down ? 0.65 : 1), in: RoundedRectangle(cornerRadius: 7))
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .updating($down) { _, value, _ in value = true }
                    .onChanged { value in
                        if timer == nil {
                            timer = Task { @MainActor in
                                try? await Task.sleep(nanoseconds: 300_000_000)
                                guard !Task.isCancelled, gesture.mode == .tap else { return }
                                gesture.hold()
                                board.cursorMode = true
                                UISelectionFeedbackGenerator().selectionChanged()
                            }
                        }
                        let x = value.translation.width
                        gesture.move(x: x, y: value.translation.height)
                        if gesture.mode == .cursor {
                            board.moveCursor(motion.steps(horizontal: x - anchor, rtl: board.language.rtl))
                        } else {
                            anchor = x
                        }
                    }
                    .onEnded { value in
                        gesture.move(x: value.translation.width, y: value.translation.height)
                        switch gesture.mode {
                        case .tap: board.type(" ")
                        case .slide:
                            if gesture.offset != 0, board.prefs.languages.count > 1,
                                let next = board.language(at: gesture.offset)
                            {
                                board.use(next)
                                UISelectionFeedbackGenerator().selectionChanged()
                            }
                        case .cursor: break
                        }
                        reset()
                    }
            )
            .onChange(of: down) { _, active in if !active { reset() } }
            .onDisappear { reset() }
            .accessibilityLabel("فاصله")
            .accessibilityHint("برای تغییر زبان بکشید. برای جابه‌جایی نشانگر نگه دارید و بکشید.")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { board.type(" ") }
            .accessibilityAction(named: "زبان بعدی") { board.nextLanguage() }
            .accessibilityAdjustableAction { direction in board.moveCursor(direction == .increment ? 1 : -1) }
    }
    private func reset() {
        timer?.cancel()
        timer = nil
        board.cursorMode = false
        gesture = SpaceInteraction()
        motion = CursorMotion()
        anchor = 0
    }
}
