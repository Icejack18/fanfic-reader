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
                .alert("Browse", isPresented: Binding(
                    get: { model.statusMessage != nil },
                    set: { if !$0 { model.statusMessage = nil } }
                )) {
                    Button("OK", role: .cancel) {}
                } message: {
                    Text(model.statusMessage ?? "")
                }
        }
    }
    
    private func saveToLibrary(_ story: Story) async {
        do {
            model.statusMessage = try await LibrarySaver.save(story, books: books, context: context)
        } catch {
            model.statusMessage = "Saving failed: \(error.localizedDescription)"
        }
    }

}
