import SwiftUI

struct ChapterEntry: Identifiable {
    let id: Int
    let title: String
}

struct ChapterListView: View {
    let entries: [ChapterEntry]
    let currentIndex: Int?
    let onSelect: (Int) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                List(entries) { entry in
                    Button {
                        onSelect(entry.id)
                        dismiss()
                    } label: {
                        HStack {
                            Text(entry.title)
                                .foregroundStyle(entry.id == currentIndex ? Color.accentColor : Color.primary)
                            Spacer()
                            if entry.id == currentIndex {
                                Image(systemName: "book.fill").foregroundStyle(Color.accentColor)
                            }
                        }
                    }
                }
                .onAppear {
                    if let currentIndex {
                        DispatchQueue.main.async { proxy.scrollTo(currentIndex, anchor: .center) }
                    }
                }
            }
            .navigationTitle("Chapters")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } }
            }
        }
    }
}
