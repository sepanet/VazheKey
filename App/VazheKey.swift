import SwiftUI

@main
struct VazheKeyApp: App {
    @State private var prefs = Store.settings
    @State private var warning = false
    @StateObject private var voice = Voice()
    @AppStorage("introCompleted") private var introCompleted = false
    @State private var showIntro = false
    @State private var tab = 0
    @Environment(\.scenePhase) private var lifecycle

    var body: some Scene {
        WindowGroup {
            TabView(selection: $tab) {
                NavigationStack { Workspace(prefs: $prefs, voice: voice) }
                    .tabItem { Label("نوشتن", systemImage: "square.and.pencil") }.tag(0)
                NavigationStack { History(active: tab == 1) }
                    .tabItem { Label("کلیپ‌بورد", systemImage: "doc.on.clipboard") }.tag(1)
                NavigationStack { Setup(prefs: $prefs) }
                    .tabItem { Label("تنظیمات", systemImage: "gearshape") }.tag(2)
            }
            .environment(\.layoutDirection, .rightToLeft)
            .environment(\.locale, Locale(identifier: "fa_IR"))
            .environmentObject(voice)
            .multilineTextAlignment(.leading)
            .tint(.lagoon)
            .onAppear { if !introCompleted { showIntro = true } }
            .fullScreenCover(isPresented: $showIntro) {
                Introduction {
                    introCompleted = true
                    showIntro = false
                }
            }
            .task(id: lifecycle) {
                guard lifecycle == .active else { return }
                while !Task.isCancelled {
                    if voice.takeRequest(prefs) {
                        tab = 0
                        if voice.ready || prefs.speechServer != nil { showIntro = false }
                    }
                    try? await Task.sleep(nanoseconds: 400_000_000)
                }
            }
            .onChange(of: lifecycle) { _, next in
                if next == .background { voice.didEnterBackground() }
            }
            .onReceive(
                NotificationCenter.default.publisher(for: UIApplication.protectedDataWillBecomeUnavailableNotification)
            ) { _ in
                if voice.mic != nil { voice.shutDown("با قفل شدن گوشی دیکته خاموش شد.") }
            }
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
    @Binding var prefs: Preferences
    @ObservedObject var voice: Voice
    @State private var text = ""
    @State private var selection: NSRange?
    @State private var forceRTL: Bool?
    @State private var tools = false
    @State private var showClips = false
    @State private var loadedDraft = false
    @State private var changes = EditHistory<WorkspaceChange>()
    @State private var notification = ""
    @State private var showGuide = false
    @State private var last = Store.voice
    @State private var focused = false

    private var snapshot: Snapshot {
        if let selection, let range = Range(selection, in: text), !range.isEmpty {
            return Snapshot(text: text, range: range)
        }
        return Snapshot(text: text, range: text.startIndex..<text.endIndex)
    }

    private func replace(_ item: Snapshot, with value: String) -> Bool {
        guard item.text == text else { return false }
        selection = nil
        let output = item.text.replacingCharacters(in: item.range, with: value)
        if changes.next(.undo)?.after != text { changes = EditHistory() }
        changes.record(WorkspaceChange(before: text, after: output))
        text = output
        saveDraft()
        return true
    }

    private func edit(_ request: EditingPlan) async throws {
        let origin = snapshot
        let mode = tools
        let output = try await request.process(
            origin.source, allowed: true, persian: Writing.rtl(origin.source, fallback: true) && voice.language == "fa")
        try Task.checkCancellation()
        guard mode == tools, text == origin.text, snapshot.range == origin.range,
            replace(origin, with: output)
        else { throw FieldFailure.changed }
    }

    private func replay(_ step: EditStep) async throws {
        guard let change = changes.next(step), text == (step == .undo ? change.after : change.before)
        else { throw FieldFailure.changed }
        selection = nil
        text = step == .undo ? change.before : change.after
        changes.commit(step)
        saveDraft()
    }

    private func saveDraft() {
        do {
            try EditFiles.local?.saveWorkspace(WorkspaceEdits(changes: changes))
            notification = ""
        } catch { notification = FieldFailure.storage.localizedDescription }
    }

    private func clearHistory() throws {
        try EditFiles.local?.saveWorkspace(nil)
        changes = EditHistory()
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                HStack {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("VazheKey").font(.largeTitle.bold())
                        Label(
                            prefs.speechServer == nil ? "گفتار آفلاین" : "گفتار آنلاین",
                            systemImage: prefs.speechServer == nil ? "lock.fill" : "network"
                        ).font(.caption).foregroundStyle(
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
                VoiceCard(voice: voice, prefs: $prefs)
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
                Text("نسخه‌های ویرایش‌شده با AI روی گوشی می‌مانند. با تغییر دستی نوشته، این تاریخچه پاک می‌شود.")
                    .foregroundStyle(.secondary).font(.caption)
            }.padding()
        }
        .background(Color(.systemGroupedBackground))
        .scrollDismissesKeyboard(.interactively)
        .onChange(of: voice.result) { _, value in
            if !value.isEmpty {
                selection = nil
                text += (text.isEmpty ? "" : "\n") + value
                voice.result = ""
                notification = ""
            }
        }
        .sheet(isPresented: $showGuide) { NavigationStack { Guide() } }
        .sheet(isPresented: $showClips) { NavigationStack { History(active: true) } }
        .onAppear {
            guard !loadedDraft else { return }
            loadedDraft = true
            if text.isEmpty, let saved = EditFiles.local?.workspace {
                changes = saved.changes
                text = saved.text
            }
        }
        .onChange(of: text) { _, value in
            if changes.canUndo || changes.canRedo, WorkspaceEdits(changes: changes).text != value {
                do { try clearHistory() } catch { notification = FieldFailure.storage.localizedDescription }
            }
        }
    }

    private var editor: some View {
        VStack(spacing: 12) {
            HStack {
                Text("ویرایشگر").font(.headline)
                Spacer()
                Text("\(text.count) نویسه").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                Menu {
                    Button("تشخیص خودکار") { forceRTL = nil }
                    Button("راست‌چین") { forceRTL = true }
                    Button("چپ‌چین") { forceRTL = false }
                } label: {
                    Image(
                        systemName: (forceRTL ?? Writing.rtl(text, fallback: true))
                            ? "text.alignright" : "text.alignleft")
                }
                .accessibilityLabel("جهت نوشتن")
                if focused { Button("تمام") { focused = false } }
            }
            WritingPad(text: $text, selection: $selection, focused: $focused, forceRTL: forceRTL)
                .frame(height: 182)
                .padding(6).background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
                .overlay(alignment: .topLeading) {
                    if text.isEmpty {
                        Text("بنویسید یا صدایتان را ضبط کنید…").foregroundStyle(.secondary).padding(13)
                            .allowsHitTesting(false)
                    }
                }
            HStack {
                Button {
                    tools.toggle()
                    focused = false
                } label: {
                    Label("AI", systemImage: "sparkles")
                }
                Spacer()
                Button {
                    UIPasteboard.general.setItems(
                        [["public.utf8-plain-text": snapshot.source]],
                        options: [.localOnly: true])
                    notification = "کپی شد."
                } label: {
                    Label("کپی", systemImage: "doc.on.doc")
                }.disabled(text.isEmpty)
            }.font(.subheadline)
            if tools {
                WritingTools(
                    prefs: prefs, sample: snapshot.source,
                    selected: !snapshot.range.isEmpty && (selection?.length ?? 0) > 0,
                    canConnect: true, canUndo: changes.next(.undo)?.after == text,
                    canRedo: changes.next(.redo)?.before == text,
                    clipboard: { showClips = true }, clearHistory: clearHistory,
                    run: edit, history: replay
                ).frame(height: 240)
            }
            Button {
                let value = snapshot.source
                if Store.write(value, "voice") {
                    last = value
                    notification = "در کیبورد دکمهٔ میکروفون را بزنید."
                } else {
                    notification = "متن ذخیره نشد. App Group را بررسی کنید."
                }
            } label: {
                Label("ارسال به کیبورد", systemImage: "keyboard").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent).disabled(text.isEmpty)
            HelpTip(
                "راهنمای ویرایشگر",
                "AI را باز کنید، زبان و سبک را انتخاب کنید و «اعمال» یا یکی از ابزارها را بزنید. با لمس ابزار، متن انتخابی یا کل نوشته مستقیماً تغییر می‌کند. با دو پیکان تغییر را برگردانید یا دوباره اعمال کنید. دکمهٔ چینش، جهت نوشتن را به‌صورت خودکار، فارسی یا لاتین تنظیم می‌کند. با «ارسال به کیبورد» می‌توانید نوشته را از پنل میکروفون در هر برنامه درج کنید."
            )
            Text(notification.isEmpty ? "اگر چیزی انتخاب نکنید، عملیات روی تمام متن انجام می‌شود." : notification)
                .font(.caption).foregroundStyle(.secondary)
        }.padding(16).background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22))
    }
}

private struct History: View {
    let active: Bool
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
        VStack {
            HelpTip(
                "راهنمای کلیپ‌بورد",
                "با بازکردن این صفحه، آخرین متن کپی‌شده را می‌بینید. تنها در صورت سنجاق کردن، برنامه آن را نگه می‌دارد. روی متن بزنید تا کپی شود. در کیبورد، لمس متن آن را درج می‌کند. حذف از فهرست ذخیره‌شده‌ها کلیپ‌بورد آیفون را پاک نمی‌کند."
            ).padding(.horizontal)
            ShelfView(
                items: clips, notice: message, canRead: active, keyboard: false, save: save,
                insert: {
                    UIPasteboard.general.setItems([["public.utf8-plain-text": $0]], options: [.localOnly: true])
                    message = "کپی شد."
                }
            )
        }
        .navigationTitle("کلیپ‌بورد")
        .onAppear { clips = Store.clips }
        .onChange(of: phase) { _, phase in if phase == .active { clips = Store.clips } }
    }
}
