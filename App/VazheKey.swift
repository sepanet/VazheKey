import SwiftUI
import Translation

@main
struct VazheKeyApp: App {
    @State private var prefs = Store.settings
    @State private var warning = false

    var body: some Scene {
        WindowGroup {
            TabView {
                NavigationStack { Workspace(prefs: prefs) }
                    .tabItem { Label("نوشتن", systemImage: "square.and.pencil") }
                NavigationStack { History() }
                    .tabItem { Label("کلیپ‌بورد", systemImage: "doc.on.clipboard") }
                NavigationStack { Setup(prefs: $prefs) }
                    .tabItem { Label("تنظیمات", systemImage: "gearshape") }
            }
            .environment(\.layoutDirection, .rightToLeft)
            .tint(.lagoon)
            .onChange(of: prefs) { _, value in warning = !Store.write(value, "settings") }
            .alert("تنظیمات ذخیره نشد", isPresented: $warning) {
                Button("باشه") {}
            } message: {
                Text("اتصال App Group برای هر دو هدف پروژه را بررسی کنید.")
            }
        }
    }
}

private struct Snapshot: Identifiable {
    let id = UUID()
    let text: String
    let range: Range<String.Index>
    var source: String { String(text[range]) }
}

private struct Workspace: View {
    let prefs: Preferences
    @StateObject private var voice = Voice()
    @State private var text = ""
    @State private var selection: TextSelection?
    @State private var pending: Snapshot?
    @State private var translation: Snapshot?
    @State private var translating = false
    @State private var notification = ""
    @State private var showGuide = false
    @State private var last = Store.voice
    @FocusState private var focused: Bool
    @Environment(\.scenePhase) private var phase

    private var snapshot: Snapshot {
        if let selection, case .selection(let range) = selection.indices, !range.isEmpty {
            return Snapshot(text: text, range: range)
        }
        return Snapshot(text: text, range: text.startIndex..<text.endIndex)
    }

    private func replace(_ item: Snapshot, with value: String) -> Bool {
        guard item.text == text else { return false }
        selection = nil
        text = item.text.replacingCharacters(in: item.range, with: value)
        return true
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                HStack {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("واژه‌کلید").font(.largeTitle.bold())
                        Label("پردازش محلی گفتار", systemImage: "lock.fill").font(.caption).foregroundStyle(
                            Color.mintKey)
                    }
                    Spacer()
                    Button {
                        showGuide = true
                    } label: {
                        Label("راه‌اندازی", systemImage: "keyboard").font(.subheadline.bold()).padding(11)
                            .background(.white.opacity(0.13), in: Capsule())
                    }
                }.padding(20).foregroundStyle(.white).background(Color.night, in: RoundedRectangle(cornerRadius: 24))
                VoiceCard(voice: voice, languages: prefs.languages)
                editor
                if !last.isEmpty {
                    HStack {
                        Text("یک متن در کیبورد آمادهٔ درج است.").font(.caption)
                        Spacer()
                        Button("حذف از کیبورد", role: .destructive) {
                            if Store.write("", "voice") { last = "" }
                        }.font(.caption.bold())
                    }.padding(.horizontal)
                }
                Text("پیش‌نویس با بستن کامل اپ از دست می‌رود. متن ارسالی تا حذف یا جایگزینی روی گوشی می‌ماند.")
                    .foregroundStyle(.secondary).font(.caption)
            }.padding()
        }
        .background(Color(.systemGroupedBackground))
        .scrollDismissesKeyboard(.interactively)
        .onChange(of: phase) { _, next in
            if next == .background && voice.phase == .recording { voice.togglePause() }
        }
        .onChange(of: voice.result) { _, value in
            if !value.isEmpty {
                selection = nil
                text += (text.isEmpty ? "" : "\n") + value
                voice.result = ""
                notification = ""
            }
        }
        .sheet(isPresented: $showGuide) { NavigationStack { Guide() } }
        .sheet(item: $pending) { item in
            EditPanel(
                source: item.source, prefs: prefs, canConnect: true,
                persian: Writing.rtl(item.source, fallback: true) && voice.language == "fa",
                apply: { replace(item, with: $0) }, close: { pending = nil }
            )
            .presentationDetents([.medium, .large])
        }
        .translationPresentation(isPresented: $translating, text: translation?.source ?? "") { value in
            if let translation, !replace(translation, with: value) { notification = "متن تغییر کرده است." }
        }
    }

    private var editor: some View {
        VStack(spacing: 12) {
            HStack {
                Text("ویرایشگر").font(.headline)
                Spacer()
                Text("\(text.count) نویسه").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                if focused { Button("تمام") { focused = false } }
            }
            TextEditor(text: $text, selection: $selection)
                .environment(\.layoutDirection, Writing.rtl(text, fallback: true) ? .rightToLeft : .leftToRight)
                .focused($focused).scrollContentBackground(.hidden).frame(minHeight: 150)
                .padding(6).background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
                .overlay(alignment: .topLeading) {
                    if text.isEmpty {
                        Text("بنویسید یا صدایتان را ضبط کنید…").foregroundStyle(.secondary).padding(13)
                            .allowsHitTesting(false)
                    }
                }
            HStack {
                Button {
                    pending = snapshot
                    focused = false
                } label: {
                    Label("ویرایش", systemImage: "sparkles")
                }
                Spacer()
                Button("ترجمهٔ اپل") {
                    translation = snapshot
                    focused = false
                    translating = true
                }
                Spacer()
                Button {
                    UIPasteboard.general.setItems(
                        [["public.utf8-plain-text": snapshot.source]],
                        options: [.localOnly: true])
                    notification = "کپی شد."
                } label: {
                    Label("کپی", systemImage: "doc.on.doc")
                }
            }.font(.subheadline).disabled(text.isEmpty)
            Button {
                let value = snapshot.source
                if Store.write(value, "voice") {
                    last = value
                    notification = "در کیبورد دکمهٔ موج صدا را بزنید."
                } else {
                    notification = "متن ذخیره نشد. App Group را بررسی کنید."
                }
            } label: {
                Label("ارسال به کیبورد", systemImage: "keyboard").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent).disabled(text.isEmpty)
            Text(notification.isEmpty ? "اگر چیزی انتخاب نکنید، عملیات روی تمام متن انجام می‌شود." : notification)
                .font(.caption).foregroundStyle(.secondary)
        }.padding(16).background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22))
    }
}

private struct History: View {
    @State private var clips = Store.clips
    @State private var message = ""
    @Environment(\.scenePhase) private var phase

    private func save(_ items: [Clip]) {
        if Store.write(items, "clips") {
            clips = items
            message = ""
        } else {
            message = "ذخیره انجام نشد."
        }
    }

    var body: some View {
        ShelfView(
            items: clips, notice: message,
            paste: {
                guard let text = UIPasteboard.general.string, !text.isEmpty, text.count <= 8000,
                    clips.filter(\.pinned).count < 30
                else {
                    message = "متن قابل افزودن نیست. حداکثر ۸۰۰۰ نویسه و ۳۰ مورد."
                    return
                }
                save(Shelf.adding(text, to: clips))
            }, save: save,
            insert: {
                UIPasteboard.general.setItems([["public.utf8-plain-text": $0]], options: [.localOnly: true])
                message = "کپی شد."
            }
        )
        .navigationTitle("کلیپ‌بورد")
        .onAppear { save(Store.clips) }
        .onChange(of: phase) { _, phase in if phase == .active { clips = Store.clips } }
    }
}
