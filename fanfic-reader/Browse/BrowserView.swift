import SwiftUI
import SwiftData

struct BrowserView: View {
    // MARK: Variables
    @Environment(\.modelContext) private var context
    @Query private var books: [Book]
    @ObservedObject var model: BrowserModel

    // MARK: Functions
    /// Content of how everything looks like
    var body: some View {
        // Just a name for this group? like a container?
        NavigationStack {
            WebViewContainer(webView: model.webView)    // Creates instence of the struct (look for in BrowserModel.swift)
                .ignoresSafeArea(edges: .bottom)        // No idea what it does
                .navigationTitle("Browse")              // Sets title of the screen as "Browse"
                .navigationBarTitleDisplayMode(.inline) // Some kind of display setting, so it is on the same line as buttons/top panel? (toolbar, I think)
                .toolbar {                              // Top panel/bar of the screen
                    // Back and home buttons in top left corner
                    ToolbarItemGroup(placement: .topBarLeading) {
                        Button("Back", systemImage: "chevron.left") { model.goBack() }.disabled(!model.canGoBack) // Disabled, if there is no prev page
                        Button("Home", systemImage: "house") { model.goHome() } // Return to home page of the QQ site
                    }
                    // if story is opened, create a button in top right corner or show a progress loading if it is downloading
                    ToolbarItem(placement: .topBarTrailing) {
                        if model.isLoading { ProgressView() }
                        else if model.threadBaseURL != nil {
                            Button("Download", systemImage: "arrow.down.circle") { // if pressed do this task:
                                // Downloads a story (waits for result? something async related) and saves it to library
                                Task { if let story = await model.downloadStory() { await saveToLibrary(story) } }
                            }
                        }
                    } // End of ToolbarItem
                } // End of the .toolbar
                // Overlay (capsule + text) for story's downloading progress
                .overlay(alignment: .bottom) { if let text = model.progressText { Text(text).padding().background(.thinMaterial, in: Capsule()) } }
                // A pop up after download
                .alert("Download status", isPresented: Binding(
                    get: { model.statusMessage != nil },
                    set: { if !$0 { model.statusMessage = nil } }
                )) {
                    Button("OK", role: .cancel) {}
                } message: {
                    Text(model.statusMessage ?? "")
                }
        } // End of the NavigationStack
    } // End of the var body: some View
    
    /// Saves story to the library
    private func saveToLibrary(_ story: Story) async {
        do { model.statusMessage = try await LibrarySaver.save(story, books: books, context: context) }
        catch { model.statusMessage = "Saving failed: \(error.localizedDescription)" }
    }

} // End of struct BrowserView
