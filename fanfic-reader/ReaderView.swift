import SwiftUI
import SwiftData
import Combine
import ReadiumShared
import ReadiumStreamer
import ReadiumNavigator

@MainActor
final class ReaderModel: ObservableObject {
    @Published var navigator: EPUBNavigatorViewController?
    @Published var errorMessage: String?
    @Published var ttsState: PublicationSpeechSynthesizer.State = .stopped
    @Published var chapterIndex: Int?

    @Published var rate: Double = UserDefaults.standard.object(forKey: "ttsRate") as? Double ?? 1.0 {
        didSet {
            UserDefaults.standard.set(rate, forKey: "ttsRate")
            synthesizer?.config.speed = rate
        }
    }

    @Published var voiceID: String? = UserDefaults.standard.string(forKey: "ttsVoice") {
        didSet {
            UserDefaults.standard.set(voiceID, forKey: "ttsVoice")
            applyVoice()
        }
    }

    private var synthesizer: PublicationSpeechSynthesizer?
    private var lastUtteranceText: String?
    var currentLocator: Locator?
    private var book: Book?
    private let nowPlaying = NowPlayingController()

    var isSpeaking: Bool {
        if case .playing = ttsState { return true }
        return false
    }

    var availableVoices: [TTSVoice] {
        (synthesizer?.availableVoices ?? [])
            .filter { $0.language.code.bcp47.hasPrefix("en") }
            .sorted { $0.name < $1.name }
    }

    private func applyVoice() {
        guard let synthesizer else { return }
        guard let id = voiceID,
              let voice = synthesizer.availableVoices.first(where: { $0.id.rawValue == id })
        else {
            synthesizer.config.voices = [:]
            return
        }
        synthesizer.config.voices = [voice.language.removingRegion(): voice.id]
    }
    
    static func chapterNumber(from href: String) -> Int? {
        guard let range = href.range(of: #"chapter-(\d+)\.xhtml"#, options: .regularExpression)
        else { return nil }
        return Int(href[range].filter(\.isNumber))
    }
    
    func open(book: Book) async {
        self.book = book
        let httpClient = DefaultHTTPClient()
        let assetRetriever = AssetRetriever(httpClient: httpClient)
        let opener = PublicationOpener(
            parser: DefaultPublicationParser(
                httpClient: httpClient,
                assetRetriever: assetRetriever,
                pdfFactory: DefaultPDFDocumentFactory()
            )
        )

        guard let url = book.fileURL.anyURL.absoluteURL else {
            errorMessage = "Invalid file URL"
            return
        }

        switch await assetRetriever.retrieve(url: url) {
        case .failure(let error):
            errorMessage = "Could not read file: \(error)"
        case .success(let asset):
            switch await opener.open(asset: asset, allowUserInteraction: false) {
            case .failure(let error):
                errorMessage = "Could not open book: \(error)"
            case .success(let publication):
                do {
                    let saved = book.lastLocation.flatMap { try? Locator(jsonString: $0) }
                    let nav = try EPUBNavigatorViewController(
                        publication: publication,
                        initialLocation: saved,
                        config: .init(preferences: EPUBPreferences(scroll: true)),
                    )
                    nav.delegate = self

                    synthesizer = PublicationSpeechSynthesizer(publication: publication)
                    synthesizer?.delegate = self
                    synthesizer?.config.speed = rate
                    applyVoice()
                    nowPlaying.activate(
                        actions: .init(
                            play: { [weak self] in
                                guard let self, !self.isSpeaking else { return }
                                Task { await self.toggleSpeech() }
                            },
                            pause: { [weak self] in
                                guard let self, self.isSpeaking else { return }
                                self.synthesizer?.pauseOrResume()
                            },
                            toggle: { [weak self] in
                                guard let self else { return }
                                Task { await self.toggleSpeech() }
                            },
                            next: { [weak self] in self?.synthesizer?.next() },
                            previous: { [weak self] in self?.synthesizer?.previous() }
                        ),
                        bookTitle: book.title,
                        cover: book.coverURL.flatMap { UIImage(contentsOfFile: $0.path) }
                    )

                    navigator = nav
                } catch {
                    errorMessage = "Could not start reader: \(error)"
                }
            }
        }
    }

    func toggleSpeech() async {
        switch ttsState {
        case .stopped:
            if let json = book?.audioLocation, let saved = try? Locator(jsonString: json) {
                await navigator?.go(to: saved)
                synthesizer?.start(from: saved)
            } else {
                let start = await navigator?.firstVisibleElementLocator()
                synthesizer?.start(from: start)
            }
        case .playing, .paused:
            synthesizer?.pauseOrResume()
        }
    }

    func stopSpeech() {
        synthesizer?.stop()
        navigator?.apply(decorations: [], in: "tts")
        nowPlaying.clearInfo()
    }
    
    func shutdown() {
        stopSpeech()
        nowPlaying.deactivate()
    }
}

extension ReaderModel: EPUBNavigatorDelegate {
    func navigator(_ navigator: Navigator, locationDidChange locator: Locator) {
        currentLocator = locator
        book?.lastLocation = try? locator.jsonString()
        book?.progress = locator.locations.totalProgression ?? 0
        if let number = Self.chapterNumber(from: locator.href.string) {
            chapterIndex = number
            book?.currentChapter = number
        }
    }

    func navigator(_ navigator: Navigator, presentError error: NavigatorError) {
        errorMessage = "\(error)"
    }
}

extension ReaderModel: PublicationSpeechSynthesizerDelegate {
    func publicationSpeechSynthesizer(_ synthesizer: PublicationSpeechSynthesizer,
                                      stateDidChange state: PublicationSpeechSynthesizer.State) {
        ttsState = state

        let utterance: PublicationSpeechSynthesizer.Utterance?
        switch state {
        case .stopped: utterance = nil
        case .playing(let u, range: _): utterance = u
        case .paused(let u): utterance = u
        }

        guard let utterance else {
            navigator?.apply(decorations: [], in: "tts")
            lastUtteranceText = nil
            nowPlaying.clearInfo()
            return
        }

        book?.audioLocation = try? utterance.locator.jsonString()
        nowPlaying.update(chapter: utterance.locator.title, isPlaying: isSpeaking)

        navigator?.apply(
            decorations: [Decoration(id: "tts", locator: utterance.locator,
                                     style: .highlight(tint: .yellow))],
            in: "tts"
        )

        if utterance.text != lastUtteranceText {
            lastUtteranceText = utterance.text
            Task {
                _ = await navigator?.go(to: utterance.locator)
                _ = await navigator?.evaluateJavaScript("window.scrollBy(0, -window.innerHeight * 0.3);")
            }
        }
    }

    func publicationSpeechSynthesizer(_ synthesizer: PublicationSpeechSynthesizer,
                                      utterance: PublicationSpeechSynthesizer.Utterance,
                                      didFailWithError error: PublicationSpeechSynthesizer.Error) {
        errorMessage = "Speech error: \(error)"
    }
}

struct NavigatorWrapper: UIViewControllerRepresentable {
    let navigator: EPUBNavigatorViewController
    func makeUIViewController(context: Context) -> EPUBNavigatorViewController { navigator }
    func updateUIViewController(_ vc: EPUBNavigatorViewController, context: Context) {}
}

struct ReaderView: View {
    let book: Book
    @Environment(\.modelContext) private var context
    @StateObject private var model = ReaderModel()
    @State private var showBookmarks = false
    @State private var showSpeech = false
    @State private var showAddNote = false
    @State private var noteText = ""

    var body: some View {
        Group {
            if let navigator = model.navigator {
                NavigatorWrapper(navigator: navigator).ignoresSafeArea(edges: .bottom)
            } else if let error = model.errorMessage {
                ContentUnavailableView("Error", systemImage: "exclamationmark.triangle",
                                       description: Text(error))
            } else {
                ProgressView("Opening…")
            }
        }
        .overlay(alignment: .bottom) {
            if book.chapterCount > 0, let number = model.chapterIndex {
                Text("Chapter \(number) of \(book.chapterCount)")
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .background(.ultraThinMaterial, in: Capsule())
                    .padding(.bottom, 10)
                    .allowsHitTesting(false)
            }
        }
        .navigationTitle(book.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button(model.isSpeaking ? "Pause" : "Listen",
                       systemImage: model.isSpeaking ? "pause.fill" : "play.fill") {
                    Task { await model.toggleSpeech() }
                }
                Button("Stop", systemImage: "stop.fill") { model.stopSpeech() }
                Button("Speech settings", systemImage: "speaker.wave.2") { showSpeech = true }
                Button("Add bookmark", systemImage: "bookmark") {
                    noteText = ""
                    showAddNote = true
                }
                Button("Bookmarks", systemImage: "list.bullet") { showBookmarks = true }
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

struct BookmarksView: View {
    let book: Book
    let onSelect: (Locator) -> Void
    @Environment(\.modelContext) private var context

    var body: some View {
        NavigationStack {
            List {
                ForEach(book.bookmarks.sorted { $0.dateAdded > $1.dateAdded }) { bookmark in
                    Button {
                        if let locator = try? Locator(jsonString: bookmark.locatorJSON) {
                            onSelect(locator)
                        }
                    } label: {
                        VStack(alignment: .leading) {
                            Text(bookmark.chapter).font(.headline)
                            if !bookmark.note.isEmpty {
                                Text(bookmark.note).font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .tint(.primary)
                }
                .onDelete { offsets in
                    let sorted = book.bookmarks.sorted { $0.dateAdded > $1.dateAdded }
                    for i in offsets { context.delete(sorted[i]) }
                }
            }
            .navigationTitle("Bookmarks")
            .overlay {
                if book.bookmarks.isEmpty {
                    ContentUnavailableView("No bookmarks", systemImage: "bookmark")
                }
            }
        }
    }
}

struct SpeechSettingsView: View {
    @ObservedObject var model: ReaderModel

    var body: some View {
        NavigationStack {
            Form {
                Section("Speed") {
                    Slider(value: $model.rate, in: 0.5...2.5, step: 0.1)
                    Text(String(format: "%.1fx", model.rate))
                }
                Section("Voice") {
                    Picker("Voice", selection: $model.voiceID) {
                        Text("Default").tag(String?.none)
                        ForEach(model.availableVoices, id: \.id.rawValue) { voice in
                            Text(voice.name).tag(Optional(voice.id.rawValue))
                        }
                    }
                    .pickerStyle(.inline)
                }
            }
            .navigationTitle("Speech")
        }
        .presentationDetents([.medium])
    }
}
