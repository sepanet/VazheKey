import SwiftUI

struct Actions: View {
    @ObservedObject var board: Board

    var body: some View {
        if let action = board.editAction, !board.source.isEmpty {
            EditPanel(
                source: board.source, prefs: board.prefs, canConnect: board.full, persian: board.fa,
                initial: action, inserting: board.insertingEdit, apply: board.replace, close: { board.open(.keys) }
            )
            .id(board.editSession)
        } else {
            ScrollView {
                VStack(spacing: 10) {
                    if board.source.isEmpty {
                        Text(
                            board.editAction == nil
                                ? "متن انتخاب‌شده‌ای به کیبورد نرسیده. یک ابزار و سپس متن را انتخاب کنید."
                                : "متن را انتخاب کنید یا آن را کپی و از کلیپ‌بورد وارد کنید."
                        )
                        .font(.caption).foregroundStyle(.secondary)
                    } else {
                        Text(board.source).lineLimit(2).font(.caption)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .environment(
                                \.layoutDirection,
                                Writing.rtl(board.source, fallback: true) ? .rightToLeft : .leftToRight)
                    }
                    HStack(spacing: 4) {
                        ForEach(EditAction.allCases, id: \.self) { action in
                            Button {
                                if !board.clipboardSource { board.captureSelection() }
                                board.editAction = action
                            } label: {
                                VStack(spacing: 6) {
                                    Image(systemName: icon(action)).font(.title3)
                                    Text(action.rawValue).font(.caption).lineLimit(1).minimumScaleFactor(0.7)
                                }.frame(maxWidth: .infinity).padding(.vertical, 9)
                                    .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 12).stroke(
                                            board.editAction == action ? Color.lagoon : .clear, lineWidth: 2))
                            }
                        }
                    }
                    if board.source.isEmpty {
                        HStack {
                            Button("خواندن انتخاب") { board.captureSelection() }
                            Spacer()
                            Button {
                                board.captureSelection(clipboard: true)
                            } label: {
                                Label("از کلیپ‌بورد", systemImage: "doc.on.clipboard")
                            }
                        }.font(.subheadline).buttonStyle(.bordered)
                        if !board.notice.isEmpty { Text(board.notice).foregroundStyle(.red).font(.caption) }
                    }
                }.padding(.horizontal, 9)
            }.environment(\.layoutDirection, .rightToLeft)
        }
    }

    private func icon(_ action: EditAction) -> String {
        switch action {
        case .fix: return "checkmark.circle"
        case .translate: return "globe"
        case .short: return "arrow.down.right.and.arrow.up.left"
        case .formal: return "briefcase"
        case .tidy: return "wand.and.stars"
        }
    }
}
