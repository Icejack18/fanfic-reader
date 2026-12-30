import SwiftUI
import Combine
import ReadiumShared
import ReadiumStreamer
import ReadiumNavigator
import WebKit

@MainActor
final class ReaderModel: ObservableObject {
    @Published var navigator: EPUBNavigatorViewController?
    @Published var errorMessage: String?
    @Published var ttsState: PublicationSpeechSynthesizer.State = .stopped
    @Published var chapterIndex: Int?
    @Published var chapterProgress: Double = 0
    @Published var chapterLinks: [ReadiumShared.Link] = []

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
                chapterLinks = publication.readingOrder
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

    func chapterEntries() -> [ChapterEntry] {
        chapterLinks.enumerated().map { index, link in
            let saved = (book?.chapterTitles.indices.contains(index) == true) ? book?.chapterTitles[index] : nil
            let title = (saved?.isEmpty == false ? saved : nil) ?? link.title ?? "Chapter \(index + 1)"
            return ChapterEntry(id: index, title: title)
        }
    }

    func goToChapter(at index: Int) {
        guard let navigator, chapterLinks.indices.contains(index) else { return }
        stopSpeech()
        let link = chapterLinks[index]
        Task { _ = await navigator.go(to: link) }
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
        stopTrackingScroll()
        stopSpeech()
        nowPlaying.deactivate()
    }
    
    var isTTSActive: Bool {
        if case .stopped = ttsState { return false }
        return true
    }

    func skipNext() { synthesizer?.next() }
    func skipPrevious() { synthesizer?.previous() }
    
    private var progressTimer: Timer?

    func startTrackingScroll() {
        progressTimer?.invalidate()
        let timer = Timer(timeInterval: 0.02, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.pollScroll() }
        }
        RunLoop.main.add(timer, forMode: .common)
        progressTimer = timer
    }

    func stopTrackingScroll() {
        progressTimer?.invalidate()
        progressTimer = nil
    }

    private func pollScroll() {
        guard let root = navigator?.view, let web = Self.visibleWebView(in: root) else { return }
        let (top, range) = Self.scrollRange(of: web.scrollView)
        guard range > 1 else { return }
        let value = min(max((web.scrollView.contentOffset.y - top) / range, 0), 1)
        if abs(value - chapterProgress) > 0.002 { chapterProgress = value }
    }

    func seek(toProgression value: Double) {
        guard let root = navigator?.view, let web = Self.visibleWebView(in: root) else { return }
        let scroll = web.scrollView
        let (top, range) = Self.scrollRange(of: scroll)
        guard range > 1 else { return }
        scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: top + value * range), animated: false)
        chapterProgress = value
    }

    private static func scrollRange(of scroll: UIScrollView) -> (top: CGFloat, range: CGFloat) {
        let top = -scroll.adjustedContentInset.top
        let bottom = scroll.contentSize.height - scroll.bounds.height + scroll.adjustedContentInset.bottom
        return (top, bottom - top)
    }

    private static func visibleWebView(in root: UIView) -> WKWebView? {
        var found: WKWebView?
        func walk(_ view: UIView) {
            if let web = view as? WKWebView, let window = web.window, !web.isHidden, web.alpha > 0.01 {
                let frame = web.convert(web.bounds, to: nil)
                let center = CGPoint(x: window.bounds.midX, y: window.bounds.midY)
                if frame.contains(center) { found = web }
            }
            view.subviews.forEach(walk)
        }
        walk(root)
        return found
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
