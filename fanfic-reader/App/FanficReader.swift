import SwiftUI
import SwiftData
import AVFoundation

@main
struct FanficReader: App {
    @StateObject private var browser = BrowserModel()

    init() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
        try? AVAudioSession.sharedInstance().setActive(true)
    }

    var body: some Scene {
        WindowGroup {
            TabView {
                LibraryView(browser: browser)
                    .tabItem { Label("Library", systemImage: "books.vertical") }
                BrowserView(model: browser)
                    .tabItem { Label("Browse", systemImage: "safari") }
            }
        }
        .modelContainer(for: Book.self)
    }
}
