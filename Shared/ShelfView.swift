import SwiftUI
import UIKit

struct ShelfView: View {
    let items: [Clip]
    let notice: String
    let canRead: Bool
    var keyboard = true
    let save: ([Clip]) -> Void
    let insert: (String) -> Void

    @State private var current: String?
    @State private var visible = false
    @State private var lastChange: Int?
    @State private var problem = ""
    @Environment(\.scenePhase) private var phase

    var body: some View {
        VStack(spacing: 6) {
            HStack {
                Label(keyboard ? "برای درج لمس کنید" : "برای کپی لمس کنید", systemImage: "doc.on.clipboard")
                Spacer()
                if items.contains(where: { !$0.pinned }) {
                    Button("پاک‌کردن موقت‌ها") { save(items.filter(\.pinned)) }
                }
            }.font(.caption.bold()).padding(.top, 3)
            if !notice.isEmpty { Text(notice).font(.caption).foregroundStyle(.secondary) }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 6) {
                    if !canRead {
                        Text("نمایش آخرین کپی از کیبورد به Allow Full Access نیاز دارد.").font(.caption)
                    } else if let current {
                        Label("آخرین کپی", systemImage: "clock").font(.caption.bold()).foregroundStyle(.secondary)
                        clipRow(current, saved: items.first(where: { $0.text == current }), latest: true)
                    } else if problem.isEmpty {
                        Text("متنی در کلیپ‌بورد نیست.").font(.caption).foregroundStyle(.secondary)
                    }
                    if !problem.isEmpty {
                        HStack {
                            Text(problem).font(.caption).foregroundStyle(.secondary)
                            if current == nil && canRead {
                                PasteButton(payloadType: String.self) { values in
                                    show(values.first)
                                }.controlSize(.small)
                            }
                        }
                    }
                    let others = items.filter { $0.text != current }
                    if !others.isEmpty {
                        Text("ذخیره‌شده‌ها").font(.caption.bold()).foregroundStyle(.secondary)
                        ForEach(others) { item in
                            clipRow(item.text, saved: item, latest: false)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 12).environment(\.layoutDirection, .rightToLeft)
        .onAppear {
            visible = true
            readCurrent()
        }
        .onDisappear {
            visible = false
            clearPreview()
        }
        .onChange(of: canRead) { _, allowed in
            if allowed { readCurrent() } else { clearPreview() }
        }
        .onChange(of: phase) { _, value in
            if value == .active { readCurrent() }
            if value == .background { clearPreview() }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIPasteboard.changedNotification)) { _ in
            readCurrent()
        }
    }

    private func clipRow(_ text: String, saved: Clip?, latest: Bool) -> some View {
        HStack(spacing: 9) {
            Button {
                insert(text)
            } label: {
                Text(text).lineLimit(latest ? 3 : 2).multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                    .environment(\.layoutDirection, Writing.rtl(text, fallback: true) ? .rightToLeft : .leftToRight)
            }
            if canRead {
                Button {
                    if let saved {
                        var updated = items
                        if let index = updated.firstIndex(where: { $0.id == saved.id }) {
                            updated[index].pinned.toggle()
                            save(Shelf.visible(updated))
                        }
                    } else if let pinned = Shelf.pinning(text, to: items) {
                        save(pinned)
                    } else {
                        problem = "برای سنجاق کردن، ابتدا یکی از ۳۰ سنجاق را بردارید."
                    }
                } label: {
                    Image(systemName: saved?.pinned == true ? "pin.fill" : "pin")
                        .frame(width: 34, height: 36)
                }.accessibilityLabel(saved?.pinned == true ? "برداشتن سنجاق" : "سنجاق و ذخیره")
                if let saved {
                    Button {
                        save(items.filter { $0.id != saved.id })
                    } label: {
                        Image(systemName: "trash").foregroundStyle(.red).frame(width: 34, height: 36)
                    }.accessibilityLabel("حذف از ذخیره‌شده‌ها")
                }
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(
            latest ? Color.lagoon.opacity(0.14) : Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 10)
        )
        .buttonStyle(.plain)
    }

    private func clearPreview() {
        current = nil
        lastChange = nil
        problem = ""
    }

    // Only the visible shelf reads the pasteboard. Previewing a copy does
    // not write it into shared storage or to a typing history.
    private func readCurrent() {
        guard visible, canRead, keyboard || phase != .background else { return }
        let pasteboard = UIPasteboard.general
        guard lastChange != pasteboard.changeCount else { return }
        lastChange = pasteboard.changeCount
        current = nil
        problem = ""
        if pasteboard.hasStrings { show(pasteboard.string) }
    }

    private func show(_ value: String?) {
        guard visible, canRead else { return }
        current = Shelf.preview(value)
        problem = ""
        if value == nil {
            problem = "اجازهٔ جای‌گذاری را بررسی کنید."
        } else if let value, value.count > 8000 {
            problem = "سقف هر متن ۸۰۰۰ نویسه است."
        }
    }
}
