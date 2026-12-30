import SwiftUI
import SwiftData
import Combine
import ReadiumShared
import ReadiumStreamer
import ReadiumNavigator
import WebKit

struct ReaderView: View {
    let book: Book
    @Environment(\.modelContext) private var context
    @StateObject private var model = ReaderModel()
    @State private var showBookmarks = false
    @State private var showSpeech = false
    @State private var showAddNote = false
    @State private var noteText = ""
    @State private var showChapters = false

    var body: some View {
        Group {
            if let navigator = model.navigator {
                NavigatorWrapper(navigator: navigator) { locator in
                    model.speak(from: locator)
                }
                .ignoresSafeArea(edges: .bottom)
            } else if let error = model.errorMessage {
                ContentUnavailableView("Error", systemImage: "exclamationmark.triangle",
                                       description: Text(error))
            } else {
                ProgressView("Opening…")
            }
        }
        .overlay(alignment: .bottom) {
            if model.isTTSActive {
                TTSControlBar(model: model)
                    .padding(.bottom, 10)
            }
        }
        .overlay(alignment: .bottomLeading) {
            if book.chapterCount > 0, let number = model.chapterIndex {
                Text("\(number)/\(book.chapterCount) ch.")
                    .font(.caption.weight(.medium))
                    .monospacedDigit()
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(.ultraThinMaterial, in: Capsule())
                    .padding(.leading, 12)
                    .padding(.bottom, 10)
                    .allowsHitTesting(false)
            }
        }
        .overlay(alignment: .trailing) {
            if model.navigator != nil {
                ChapterScrubber(progress: model.chapterProgress) { value in
                    model.seek(toProgression: value)
                }
                .padding(.top, 12)
                .padding(.bottom, 60)
            }
        }
        .navigationTitle(book.title)
        .toolbar(.hidden, for: .tabBar)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if !model.isTTSActive {
                    Button("Listen", systemImage: "play.fill") {
                        Task { await model.toggleSpeech() }
                    }
                }
                Button("Speech settings", systemImage: "speaker.wave.2") { showSpeech = true }
                Button("Add bookmark", systemImage: "bookmark") {
                    noteText = ""
                    showAddNote = true
                }
                Button("Bookmarks", systemImage: "list.bullet") { showBookmarks = true }
                Button("Chapters", systemImage: "list.number") { showChapters = true }
            }
        }
        .alert("New bookmark", isPresented: $showAddNote) {
            TextField("Note (optional)", text: $noteText)
            Button("Save") { addBookmark() }
            Button("Cancel", role: .cancel) {}
        }
        .sheet(isPresented: $showBookmarks) {
            BookmarksView(book: book) { locator in
                showBookmarks = false
                Task { _ = await model.navigator?.go(to: locator) }
            }
        }
        .sheet(isPresented: $showSpeech) { SpeechSettingsView(model: model) }
        .sheet(isPresented: $showChapters) {
            ChapterListView(
                entries: model.chapterEntries(),
                currentIndex: model.chapterIndex.map { $0 - 1 },
                onSelect: { model.goToChapter(at: $0) }
            )
        }
        .onAppear { model.startTrackingScroll() }
        .task { await model.open(book: book) }
        .onDisappear { model.shutdown() }
    }

    private func addBookmark() {
        guard let locator = model.currentLocator else { return }
        let bookmark = Bookmark(
            locatorJSON: (try? locator.jsonString()) ?? "",
            chapter: locator.title ?? "Untitled",
            note: noteText
        )
        bookmark.book = book
        context.insert(bookmark)
    }
}
