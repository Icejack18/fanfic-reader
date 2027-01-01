import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct LibraryView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Book.dateAdded, order: .reverse) private var books: [Book]
    
    @ObservedObject var browser: BrowserModel
    @State private var isChecking = false
    @State private var pendingUpdates: [Book] = []
    @State private var updateMessage: String?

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
                            }.contextMenu {
                                Button("Re-download", systemImage: "arrow.clockwise") { redownload(book) }
                                ShareLink(item: EPUBExport(sourceURL: book.fileURL, title: book.title),
                                          preview: SharePreview(book.title)) {
                                    Label("Export EPUB", systemImage: "square.and.arrow.up")
                                }
                            }
                        }
                        .onDelete(perform: delete)
                    }
                }
            }
            .navigationTitle("Library")
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if isImporting || isChecking {
                        ProgressView()
                    } else {
                        Button("Check for updates", systemImage: "arrow.triangle.2.circlepath") {
                            checkForUpdates()
                        }
                        Button("Import", systemImage: "plus") { showImporter = true }
                    }
                }
            }
            .task { backfillCovers() }
            .alert("Updates", isPresented: Binding(
                get: { updateMessage != nil },
                set: { if !$0 { updateMessage = nil } }
            )) {
                if !pendingUpdates.isEmpty {
                    Button("Update all") { applyUpdates() }
                    Button("Later", role: .cancel) { pendingUpdates = [] }
                } else {
                    Button("OK", role: .cancel) {}
                }
            } message: {
                Text(updateMessage ?? "")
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
    
    private func backfillCovers() {
        for book in books where book.coverFileName == nil && book.sourceURL != nil {
            book.coverFileName = CoverGenerator.makeCover(title: book.title, author: book.author)
        }
    }

    private func redownload(_ book: Book) {
        guard let source = book.sourceURL, let base = URL(string: source) else { return }
        isChecking = true
        Task {
            if let story = await browser.downloadStory(from: base) {
                _ = try? await LibrarySaver.save(story, books: books, context: context)
                updateMessage = "Rebuilt “\(story.title)”."
            } else {
                updateMessage = "Re-download failed. Are you logged in on the Browse tab?"
            }
            isChecking = false
        }
    }
    
    private func checkForUpdates() {
        isChecking = true
        Task {
            var found: [(book: Book, newCount: Int)] = []
            var failed = 0
            for book in books {
                guard let source = book.sourceURL, let base = URL(string: source) else { continue }
                do {
                    let remote = try await browser.remoteChapterCount(for: base)
                    if remote > book.chapterCount { found.append((book, remote)) }
                } catch { failed += 1 }
                try? await Task.sleep(for: .seconds(2))
            }
            isChecking = false
            pendingUpdates = found.map(\.book)
            if found.isEmpty {
                updateMessage = failed == 0
                    ? "Everything is up to date."
                    : "No updates found. \(failed) check(s) failed. Are you logged in on the Browse tab?"
            } else {
                let lines = found.map { "\($0.book.title): +\($0.newCount - $0.book.chapterCount)" }
                updateMessage = lines.joined(separator: "\n")
            }
        }
    }

    private func applyUpdates() {
        let targets = pendingUpdates
        pendingUpdates = []
        isChecking = true
        Task {
            for book in targets {
                guard let source = book.sourceURL, let base = URL(string: source),
                      let story = await browser.downloadStory(from: base) else { continue }
                _ = try? await LibrarySaver.save(story, books: books, context: context)
            }
            isChecking = false
            updateMessage = "Updates finished."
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
                if book.chapterCount > 0 {
                    Text(book.currentChapter > 0
                         ? "Chapter \(book.currentChapter) of \(book.chapterCount)"
                         : "\(book.chapterCount) chapters")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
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
