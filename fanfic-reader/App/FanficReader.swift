import SwiftUI
import SwiftData
import AVFoundation

@main
struct FanficReader: App {
    @StateObject private var browser = BrowserModel()

    /// Constructor, used automatically when building the app
    init() {
        // No idea what it does, some settings for in-built TTS, I think
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
        try? AVAudioSession.sharedInstance().setActive(true)
    }

    /// Content of the app
    var body: some Scene {
        // No idea what it does, just a container with a name?
        WindowGroup {
            // Small menu at the bottom of the screen?
            TabView {
                LibraryView(browser: browser).tabItem { Label("Library", systemImage: "books.vertical") }
                BrowserView(model: browser).tabItem { Label("Browse", systemImage: "safari") }
            }
            // No idea what it does
        }.modelContainer(for: Book.self)
    }
} // End of struct FanficReader
