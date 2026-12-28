import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct LibraryView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Book.dateAdded, order: .reverse) private var books: [Book]

    @State private var showImporter = false
    @State private var isImporting = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Group {
                if books.isEmpty {
                    ContentUnavailableView(
                        "No books yet",
                        systemImage: "books.vertical",
                        description: Text("Tap + to import an EPUB.")
                    )
                } else {
                    List {
                        ForEach(books) { book in
                            NavigationLink {
                                ReaderView(book: book)
                            } label: {
                                BookRow(book: book)
                            }
                        }
                        .onDelete(perform: delete)
                    }
                }
            }
            .navigationTitle("Library")
            .toolbar {
                if isImporting {
                    ProgressView()
                } else {
                    Button("Import", systemImage: "plus") { showImporter = true }
                }
            }
            .fileImporter(
                isPresented: $showImporter,
                allowedContentTypes: [UTType.epub],
                allowsMultipleSelection: true
            ) { result in
                handleImport(result)
            }
            .alert("Import failed", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }

    private func handleImport(_ result: Result<[URL], Error>) {
        switch result {
        case .failure(let error):
            errorMessage = error.localizedDescription
        case .success(let urls):
            isImporting = true
            Task {
                for url in urls {
                    await importOne(url)
                }
                isImporting = false
            }
        }
    }

    private func importOne(_ url: URL) async {
        let accessed = url.startAccessingSecurityScopedResource()
        let uniqueName = "\(UUID().uuidString).epub"
        let destination = Book.libraryFolder.appendingPathComponent(uniqueName)
        do {
            try FileManager.default.copyItem(at: url, to: destination)
        } catch {
            if accessed { url.stopAccessingSecurityScopedResource() }
            errorMessage = error.localizedDescription
            return
        }
        if accessed { url.stopAccessingSecurityScopedResource() }

        let meta = await MetadataExtractor.extract(from: destination)
        let fallbackTitle = url.deletingPathExtension().lastPathComponent
        let title = (meta.title?.isEmpty == false) ? meta.title! : fallbackTitle

        let book = Book(title: title, author: meta.author ?? "Unknown", fileName: uniqueName)
        book.coverFileName = meta.coverFileName
        context.insert(book)
    }

    private func delete(at offsets: IndexSet) {
        for index in offsets {
            let book = books[index]
            try? FileManager.default.removeItem(at: book.fileURL)
            if let cover = book.coverURL { try? FileManager.default.removeItem(at: cover) }
            context.delete(book)
        }
    }
}

struct BookRow: View {
    let book: Book

    var body: some View {
        HStack(spacing: 12) {
            cover
                .frame(width: 48, height: 72)
                .clipShape(RoundedRectangle(cornerRadius: 4))

            VStack(alignment: .leading, spacing: 2) {
                Text(book.title).font(.headline).lineLimit(2)
                Text(book.author).font(.subheadline).foregroundStyle(.secondary)
                if book.progress > 0 {
                    ProgressView(value: book.progress)
                    Text("\(Int(book.progress * 100))%")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    @ViewBuilder
    private var cover: some View {
        if let url = book.coverURL, let image = UIImage(contentsOfFile: url.path) {
            Image(uiImage: image).resizable().scaledToFill()
        } else {
            ZStack {
                Rectangle().fill(.quaternary)
                Image(systemName: "book.closed").foregroundStyle(.secondary)
            }
        }
    }
}
