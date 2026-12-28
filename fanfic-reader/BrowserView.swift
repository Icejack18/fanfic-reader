import SwiftUI
import SwiftData

struct BrowserView: View {
    @Environment(\.modelContext) private var context
    @Query private var books: [Book]
    @ObservedObject var model: BrowserModel

    var body: some View {
        NavigationStack {
            WebViewContainer(webView: model.webView)
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle("Browse")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItemGroup(placement: .topBarLeading) {
                        Button("Back", systemImage: "chevron.left") { model.goBack() }
                            .disabled(!model.canGoBack)
                        Button("Home", systemImage: "house") { model.goHome() }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        if model.isLoading {
                            ProgressView()
                        } else if model.threadBaseURL != nil {
                            Button("Download", systemImage: "arrow.down.circle") {
                                Task {
                                    if let story = await model.downloadStory() {
                                        await saveToLibrary(story)
                                    }
                                }
                            }
                        }
                    }
                }
                .overlay(alignment: .bottom) { if let text = model.progressText { Text(text).padding().background(.thinMaterial, in: Capsule()) } }
                .alert("Reader test", isPresented: Binding(
                    get: { model.testResult != nil },
                    set: { if !$0 { model.testResult = nil } }
                )) {
                    Button("OK", role: .cancel) {}
                } message: {
                    Text(model.testResult ?? "")
                }
        }
    }
    
    private func saveToLibrary(_ story: Story) async {
        do {
            let source = story.baseURL.absoluteString
            let existing = books.first { $0.sourceURL == source }
            let fileName = existing?.fileName ?? "\(UUID().uuidString).epub"
            try await EPUBWriter.write(story: story, to: Book.libraryFolder.appendingPathComponent(fileName))

            if let existing {
                existing.title = story.title
                existing.author = story.author
                existing.chapterCount = story.chapters.count
                model.testResult = "Updated “\(story.title)”: \(story.chapters.count) chapters."
            } else {
                let book = Book(title: story.title, author: story.author, fileName: fileName)
                book.sourceURL = source
                book.chapterCount = story.chapters.count
                context.insert(book)
                model.testResult = "Added “\(story.title)”: \(story.chapters.count) chapters."
            }
        } catch {
            model.testResult = "Saving failed: \(error.localizedDescription)"
        }
    }

}
