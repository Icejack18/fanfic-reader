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
    
    private struct SkipTarget {
        let context: String
        let before: String
        let highlight: String
        let selection: Locator
        let attempt: Int
        var skipsLeft: Int
    }
    private var skipTarget: SkipTarget?
    private static let margins: [Double] = [0.05, 0.15, 0.35]

    private enum SkipDecision {
        case play
        case skip
        case restart(Locator, Int)
    }

    private func skipDecision(for utterance: PublicationSpeechSynthesizer.Utterance) -> SkipDecision {
        guard var target = skipTarget else { return .play }

        let text = Self.collapse(utterance.text).trimmingCharacters(in: .whitespaces)
        let position = target.before.count

        if !text.isEmpty, let range = target.context.range(of: text) {
            let upper = target.context.distance(from: target.context.startIndex, to: range.upperBound)
            if upper > position { skipTarget = nil; return .play }
        } else {
            let tail = String(target.before.suffix(12))
            if text.contains(tail + target.highlight) { skipTarget = nil; return .play }
        }

        let crossedChapter = utterance.locator.href.string != target.selection.href.string
        if crossedChapter || target.skipsLeft <= 0 {
            skipTarget = nil
            if target.attempt + 1 < Self.margins.count {
                return .restart(target.selection, target.attempt + 1)
            }
            return .play
        }

        target.skipsLeft -= 1
        skipTarget = target
        return .skip
    }

    func speak(from selection: Locator) {
        begin(selection, attempt: 0)
    }

    private func begin(_ selection: Locator, attempt: Int) {
        let before = Self.collapse(selection.text.before ?? "")
        let highlight = Self.collapse(selection.text.highlight ?? "")
        let after = Self.collapse(selection.text.after ?? "")

        skipTarget = highlight.isEmpty ? nil : SkipTarget(
            context: before + highlight + after,
            before: before,
            highlight: highlight,
            selection: selection,
            attempt: attempt,
            skipsLeft: 40
        )

        var start = selection
        if let progression = selection.locations.progression {
            let margin = Self.margins[min(attempt, Self.margins.count - 1)]
            start = selection.copy(locations: { $0.progression = max(0, progression - margin) })
        }

        synthesizer?.stop()
        synthesizer?.start(from: start)
    }

    static func collapse(_ text: String) -> String {
        text.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
    }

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
                    var config = EPUBNavigatorViewController.Configuration(
                        preferences: EPUBPreferences(scroll: true)
                    )
                    config.editingActions = [
                        EditingAction(title: "Read from here",
                                      action: #selector(ReaderContainerViewController.readFromHere(_:)))
                    ]
                    let nav = try EPUBNavigatorViewController(
                        publication: publication,
                        initialLocation: saved,
                        config: config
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
            guard let current = currentLocator else { return }
            skipTarget = nil
            let chapterStart = current.copy(
                locations: {
                    $0.progression = 0
                    $0.totalProgression = nil
                    $0.position = nil
                },
                text: { $0 = Locator.Text() }
            )
            synthesizer?.start(from: chapterStart)
        case .playing, .paused:
            synthesizer?.pauseOrResume()
        }
    }

    func stopSpeech() {
        synthesizer?.stop()
        navigator?.apply(decorations: [], in: "tts")
        nowPlaying.clearInfo()
        skipTarget = nil
    }
    
    func shutdown() {
        stopSpeech()
        nowPlaying.deactivate()
    }
    
    var isTTSActive: Bool {
        if case .stopped = ttsState { return false }
        return true
    }

    func skipNext() { synthesizer?.next() }
    func skipPrevious() { synthesizer?.previous() }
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
        
        if case .playing = state {
            switch skipDecision(for: utterance) {
            case .play:
                break
            case .skip:
                Task { @MainActor in self.synthesizer?.next() }
                return
            case .restart(let selection, let attempt):
                Task { @MainActor in self.begin(selection, attempt: attempt) }
                return
            }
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

final class ReaderContainerViewController: UIViewController {
    let navigator: EPUBNavigatorViewController
    var onReadFromHere: ((Locator) -> Void)?

    init(navigator: EPUBNavigatorViewController) {
        self.navigator = navigator
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        addChild(navigator)
        navigator.view.frame = view.bounds
        navigator.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(navigator.view)
        navigator.didMove(toParent: self)
    }

    @objc func readFromHere(_ sender: Any?) {
        guard let selection = navigator.currentSelection else { return }
        navigator.clearSelection()
        onReadFromHere?(selection.locator)
    }
}

struct NavigatorWrapper: UIViewControllerRepresentable {
    let navigator: EPUBNavigatorViewController
    let onReadFromHere: (Locator) -> Void

    func makeUIViewController(context: Context) -> ReaderContainerViewController {
        let vc = ReaderContainerViewController(navigator: navigator)
        vc.onReadFromHere = onReadFromHere
        return vc
    }

    func updateUIViewController(_ vc: ReaderContainerViewController, context: Context) {}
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

struct TTSControlBar: View {
    @ObservedObject var model: ReaderModel

    var body: some View {
        HStack(spacing: 24) {
            Button { model.skipPrevious() } label: { Image(systemName: "backward.fill") }
            Button { Task { await model.toggleSpeech() } } label: {
                Image(systemName: model.isSpeaking ? "pause.fill" : "play.fill")
                    .font(.title2)
            }
            Button { model.skipNext() } label: { Image(systemName: "forward.fill") }
            Button { model.stopSpeech() } label: { Image(systemName: "stop.fill") }
        }
        .font(.title3)
        .padding(.horizontal, 24)
        .padding(.vertical, 14)
        .background(.regularMaterial, in: Capsule())
        .shadow(radius: 4)
    }
}
