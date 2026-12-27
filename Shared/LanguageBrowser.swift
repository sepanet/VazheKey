import SwiftUI

struct LanguageBrowser: View {
    @Binding var settings: WritingPreferences
    let catalog: [OutputLanguage]
    let close: () -> Void
    @State private var query = ""
    @State private var entering = false
    @State private var persian = true
    @Environment(\.colorScheme) private var scheme
    private var accent: Color { scheme == .dark ? .mintKey : .lagoon }

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 6) {
                Button(action: close) {
                    Image(systemName: "xmark").frame(width: 34, height: 34)
                        .background(Color.primary.opacity(0.06), in: Circle())
                }.accessibilityLabel("بستن زبان‌ها")
                HStack(spacing: 6) {
                    Button {
                        entering.toggle()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "magnifyingglass")
                            Text(query.isEmpty ? "جست‌وجوی زبان" : query)
                                .foregroundStyle(query.isEmpty ? Color.secondary : Color.primary)
                                .lineLimit(1).minimumScaleFactor(0.75)
                            Spacer(minLength: 0)
                        }.frame(height: 34).contentShape(Rectangle())
                    }
                    if !query.isEmpty {
                        Button {
                            query = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                        }.accessibilityLabel("پاک کردن جست‌وجو")
                    }
                }.padding(.horizontal, 10).background(Color.primary.opacity(0.07), in: Capsule())
                if entering {
                    Button("فهرست") { entering = false }.foregroundStyle(accent)
                } else {
                    Button {
                        select(.original)
                    } label: {
                        Text("زبان اصلی").font(.caption.bold()).lineLimit(1)
                            .foregroundStyle(accent).padding(.horizontal, 8).frame(height: 34)
                            .background(accent.opacity(settings.language.isEmpty ? 0.18 : 0.06), in: Capsule())
                    }.accessibilityHint("زبان نوشته را حفظ کن")
                }
            }
            if entering { input } else { list }
        }.font(.subheadline)
    }

    private func select(_ item: OutputLanguage) {
        settings.choose(item.id)
        close()
    }

    private var list: some View {
        let sections = settings.groups(catalog, search: query)
        return ScrollViewReader { reader in
            HStack(spacing: 3) {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        if sections.isEmpty { Text("زبانی با این نام پیدا نشد.").padding() }
                        ForEach(sections.indices, id: \.self) { i in
                            let group = sections[i]
                            Text(group.title).font(.caption.bold()).foregroundStyle(.secondary)
                                .padding(.horizontal, 9).frame(height: 26).id(group.title)
                            ForEach(group.languages) { item in
                                languageRow(item)
                            }
                        }
                    }
                }.scrollBounceBehavior(.basedOnSize)
                if sections.count > 6 {
                    ScrollView(showsIndicators: false) {
                        VStack(spacing: 0) {
                            ForEach(sections.indices, id: \.self) { index in
                                let title = sections[index].title
                                Button {
                                    reader.scrollTo(title, anchor: .top)
                                } label: {
                                    Text(title.count == 1 ? title : "•")
                                        .font(.caption2.bold()).frame(width: 22, height: 18)
                                        .contentShape(Rectangle())
                                }.accessibilityLabel(title)
                            }
                        }.foregroundStyle(accent)
                    }.frame(width: 22)
                }
            }.environment(\.layoutDirection, .leftToRight)
        }
    }

    private func languageRow(_ language: OutputLanguage) -> some View {
        let chosen = settings.language == language.id
        let pinned = settings.pins.contains(language.id)
        return HStack(spacing: 0) {
            Button {
                settings.pin(language.id)
            } label: {
                Image(systemName: pinned ? "pin.fill" : "pin")
                    .foregroundStyle(pinned ? accent : Color.secondary).frame(width: 42, height: 42)
                    .contentShape(Rectangle())
            }.accessibilityLabel((pinned ? "برداشتن سنجاق " : "سنجاق کردن ") + language.name)
            Button {
                select(language)
            } label: {
                HStack(spacing: 6) {
                    Text(language.english).fontWeight(chosen ? .semibold : .regular)
                    Spacer(minLength: 2)
                    if language.name != language.english {
                        Text(language.name).font(.caption).foregroundStyle(.secondary)
                    }
                    Image(systemName: "checkmark").font(.subheadline.bold()).foregroundStyle(accent)
                        .opacity(chosen ? 1 : 0)
                }.lineLimit(1).minimumScaleFactor(0.72).padding(.trailing, 10)
                    .frame(height: 42).contentShape(Rectangle())
            }.accessibilityAddTraits(chosen ? .isSelected : [])
        }
        .background(
            chosen ? accent.opacity(0.17) : Color.primary.opacity(0.045),
            in: RoundedRectangle(cornerRadius: 9)
        )
        .padding(.bottom, 2)
    }

    // A keyboard extension cannot present another keyboard over itself. These
    // search keys edit only the query, never the active app's text field.
    private var input: some View {
        let rows = persian ? ["ضصثقفغعهخحجچ", "شسیبلاتنمکگ", "ظطزرذدپوژآ"] : ["qwertyuiop", "asdfghjkl", "zxcvbnm"]
        let results = settings.groups(catalog, search: query).flatMap(\.languages)
        return VStack(spacing: 3) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    if results.isEmpty { Text("پیدا نشد").font(.caption) }
                    ForEach(Array(results.prefix(12))) { item in
                        Button {
                            select(item)
                        } label: {
                            Text(persian ? item.name : item.english).font(.caption.bold())
                                .padding(.horizontal, 8).frame(height: 29)
                                .background(accent.opacity(0.14), in: Capsule())
                        }
                    }
                }
            }
            VStack(spacing: 4) {
                ForEach(rows.indices, id: \.self) { i in
                    HStack(spacing: 3) {
                        if i == 2 { searchKey(persian ? "EN" : "فا") { persian.toggle() } }
                        ForEach(Array(rows[i]), id: \.self) { letter in
                            searchKey(String(letter)) { if query.count < 36 { query.append(letter) } }
                        }
                        if i == 2 {
                            searchKey("⌫") { if !query.isEmpty { query.removeLast() } }
                                .accessibilityLabel("حذف حرف")
                        }
                    }
                }
            }.environment(\.layoutDirection, .leftToRight)
        }
    }

    private func searchKey(_ title: String, tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            Text(title).lineLimit(1).minimumScaleFactor(0.6)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.primary.opacity(0.10), in: RoundedRectangle(cornerRadius: 6))
                .contentShape(Rectangle())
        }
    }
}
