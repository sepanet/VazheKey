import SwiftUI

struct Letters: View {
    @ObservedObject var board: Board
    let regular: Color
    let control: Color
    let accent: Color
    @State private var trail: [CGPoint] = []
    @State private var pressed = ""
    @State private var start = Date()
    @GestureState private var touching = false

    var body: some View {
        GeometryReader { geo in
            let height = (geo.size.height - 10) / 3
            VStack(spacing: 5) {
                ForEach(0..<3, id: \.self) { row in
                    let keys = Array(board.letterRows[row])
                    HStack(spacing: 0) {
                        if row == 2 && board.hasShift {
                            Button {
                                board.shifted = true
                            } label: {
                                Image(systemName: "shift").frame(maxWidth: .infinity, maxHeight: .infinity)
                                    .background(control, in: RoundedRectangle(cornerRadius: 7))
                            }.accessibilityLabel("تغییر نویسه‌ها").padding(.horizontal, 1.5)
                        }
                        ForEach(keys.indices, id: \.self) { index in
                            let letter = String(keys[index])
                            let alt = alternate(row, index, letter)
                            Text(board.cursorMode ? "" : letter)
                                .font(.system(size: min(22, height * 0.68)))
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .overlay(alignment: .topTrailing) {
                                    if let alt, !board.cursorMode && height >= 31 {
                                        Text(alt).font(.system(size: 9)).foregroundStyle(.secondary)
                                            .padding(.trailing, 3).padding(.top, 1)
                                    }
                                }
                                .background(
                                    pressed == letter ? accent.opacity(0.38) : regular,
                                    in: RoundedRectangle(cornerRadius: 6)
                                )
                                .shadow(color: .black.opacity(0.15), radius: 0, y: 1)
                                .padding(.horizontal, 1.5).contentShape(Rectangle())
                                .gesture(stroke(letter: letter, alt: alt, size: geo.size))
                                .accessibilityLabel(letter).accessibilityAddTraits(.isButton)
                                .accessibilityAction { board.type(letter) }
                        }
                        if row == 2 {
                            RepeatDelete(action: board.erase)
                                .background(control, in: RoundedRectangle(cornerRadius: 7))
                                .padding(.horizontal, 1.5)
                        }
                    }.frame(height: height)
                }
            }
            .coordinateSpace(name: "letterGrid")
            .overlay {
                if trail.count > 1 {
                    Path { p in p.addLines(trail) }
                        .stroke(
                            Color.blue.opacity(0.76),
                            style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round)
                        )
                        .allowsHitTesting(false)
                }
            }
            .onChange(of: touching) { _, active in
                if !active {
                    pressed = ""
                    trail.removeAll(keepingCapacity: true)
                }
            }
        }
    }

    private func alternate(_ row: Int, _ index: Int, _ letter: String) -> String? {
        if board.fa && letter == "ا" { return "آ" }
        if board.fa && letter == "و" { return "ؤ" }
        if board.fa && letter == "ی" { return "ئ" }
        if board.fa && letter == "ز" { return "ژ" }
        if row == 0 && index < 10 && (board.fa || board.language.id == "en") {
            return String(Array(board.fa && board.prefs.usePersianDigits ? "۱۲۳۴۵۶۷۸۹۰" : "1234567890")[index])
        }
        return nil
    }

    private func stroke(letter: String, alt: String?, size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named("letterGrid"))
            .updating($touching) { _, isDown, _ in isDown = true }
            .onChanged { value in
                if pressed.isEmpty {
                    pressed = letter
                    start = value.time
                    trail = [value.startLocation]
                }
                guard board.canSwipe, let point = trail.last, Glide.distance(point, value.location) > 2 else { return }
                if trail.count < 600 { trail.append(value.location) } else { trail[trail.count - 1] = value.location }
            }
            .onEnded { value in
                defer {
                    trail.removeAll(keepingCapacity: true)
                    pressed = ""
                }
                let rect = CGRect(origin: .zero, size: size).insetBy(dx: -10, dy: -12)
                guard rect.contains(value.location) else { return }
                let points = trail + [value.location]
                if board.canSwipe,
                    points.contains(where: { Glide.distance(value.startLocation, $0) > max(17, size.width / 22) })
                {
                    let path = points.map { point in
                        CGPoint(x: point.x * 11 / size.width, y: (point.y + 2.5) * 3 / (size.height + 5))
                    }
                    board.swipe(path)
                } else if Glide.distance(value.startLocation, value.location) < 24 {
                    board.type(value.time.timeIntervalSince(start) >= 0.43 ? (alt ?? letter) : letter)
                }
            }
    }
}

struct CursorSpace: View {
    @ObservedObject var board: Board
    let regular: Color
    @GestureState private var down = false
    @State private var motion = CursorMotion()
    @State private var anchor: CGFloat = 0
    @State private var timer: Task<Void, Never>?

    var body: some View {
        Text(board.cursorMode ? "↔" : board.fa ? "فاصله" : board.language.name)
            .font(.subheadline).lineLimit(1).minimumScaleFactor(0.7)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(regular.opacity(down ? 0.65 : 1), in: RoundedRectangle(cornerRadius: 7))
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .updating($down) { _, value, _ in value = true }
                    .onChanged { value in
                        if timer == nil {
                            motion = CursorMotion()
                            anchor = 0
                            timer = Task { @MainActor in
                                try? await Task.sleep(nanoseconds: 270_000_000)
                                guard !Task.isCancelled else { return }
                                board.cursorMode = true
                                UISelectionFeedbackGenerator().selectionChanged()
                            }
                        }
                        if board.cursorMode {
                            let steps = motion.steps(
                                horizontal: value.translation.width - anchor, rtl: board.language.rtl)
                            board.moveCursor(steps)
                        } else {
                            anchor = value.translation.width
                        }
                    }
                    .onEnded { _ in
                        if !board.cursorMode { board.type(" ") }
                        reset()
                    }
            )
            .onChange(of: down) { _, active in if !active { reset() } }
            .onDisappear { reset() }
            .accessibilityLabel("فاصله، برای جابه‌جایی نشانگر نگه دارید")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { board.type(" ") }
            .accessibilityAdjustableAction { direction in board.moveCursor(direction == .increment ? 1 : -1) }
    }
    private func reset() {
        timer?.cancel()
        timer = nil
        board.cursorMode = false
    }
}
