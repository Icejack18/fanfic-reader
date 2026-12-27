import SwiftUI
import SwiftData

@main
struct FanficReader: App {
    var body: some Scene {
        WindowGroup {
            LibraryView()
        }
        .modelContainer(for: Book.self)
    }
}
