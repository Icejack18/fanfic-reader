import SwiftUI
import SwiftData
import ReadiumShared

struct BookmarksView: View {
    let book: Book
    let onSelect: (Locator) -> Void
    @Environment(\.modelContext) private var context

    var body: some View {
        NavigationStack {
            List {
                ForEach(book.bookmarks.sorted { $0.dateAdded > $1.dateAdded }) { bookmark in
                    Button {
                        if let locator = try? Locator(jsonString: bookmark.locatorJSON) {
                            onSelect(locator)
                        }
                    } label: {
                        VStack(alignment: .leading) {
                            Text(bookmark.chapter).font(.headline)
                            if !bookmark.note.isEmpty {
                                Text(bookmark.note).font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .tint(.primary)
                }
                .onDelete { offsets in
                    let sorted = book.bookmarks.sorted { $0.dateAdded > $1.dateAdded }
                    for i in offsets { context.delete(sorted[i]) }
                }
            }
            .navigationTitle("Bookmarks")
            .overlay {
                if book.bookmarks.isEmpty {
                    ContentUnavailableView("No bookmarks", systemImage: "bookmark")
                }
            }
        }
    }
}
