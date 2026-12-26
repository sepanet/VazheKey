import SwiftUI

struct ShelfView: View {
    let items: [Clip]
    let notice: String
    let paste: () -> Void
    let save: ([Clip]) -> Void
    let insert: (String) -> Void

    var body: some View {
        VStack {
            HStack {
                Button(action: paste) { Label("افزودن از کلیپ‌بورد", systemImage: "plus.circle.fill") }
                Spacer()
                Button("پاک‌کردن موقت‌ها") { save(items.filter(\.pinned)) }.disabled(items.isEmpty)
            }.font(.subheadline.bold()).padding(.top, 5)
            if !notice.isEmpty { Text(notice).font(.caption).foregroundStyle(.red) }
            ScrollView {
                if items.isEmpty {
                    Text(
                        "هنوز چیزی ذخیره نکرده‌اید. متن‌ها پس از یک ساعت از فهرست خارج می‌شوند، مگر اینکه آن‌ها را سنجاق کنید."
                    )
                    .font(.callout).foregroundStyle(.secondary).padding()
                }
                LazyVStack {
                    ForEach(items) { item in
                        HStack(spacing: 16) {
                            Button {
                                insert(item.text)
                            } label: {
                                Text(item.text).lineLimit(2).multilineTextAlignment(.leading)
                                    .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                            }
                            Button {
                                var updated = items
                                if let index = updated.firstIndex(where: { $0.id == item.id }) {
                                    updated[index].pinned.toggle()
                                    save(Shelf.visible(updated))
                                }
                            } label: {
                                Image(systemName: item.pinned ? "pin.fill" : "pin")
                            }
                            .accessibilityLabel(item.pinned ? "برداشتن سنجاق" : "سنجاق")
                            Button {
                                save(items.filter { $0.id != item.id })
                            } label: {
                                Image(systemName: "trash").foregroundStyle(.red)
                            }.accessibilityLabel("حذف")
                        }.padding(9).background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
                    }
                }
            }
        }.padding(.horizontal, 12).environment(\.layoutDirection, .rightToLeft)
    }
}
