import SwiftUI
import WebKit
import Combine

// Not sure what it does
@MainActor
final class BrowserModel: NSObject, ObservableObject, WKNavigationDelegate {
    // MARK: Variables
    // No idea what it is (Prebuild browser view? class?)
    let webView: WKWebView

    @Published var currentURL: URL?
    @Published var canGoBack = false
    @Published var isLoading = false
    @Published var statusMessage: String?

    @Published var progressText: String?
    
    private static let home = URL(string: "https://forum.questionablequesting.com/")!

    // MARK: Functions
    /// Constructor
    override init() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        webView = WKWebView(frame: .zero, configuration: config)
        super.init()
        webView.navigationDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.load(URLRequest(url: Self.home))
    }

    /// Creates an instance of QQDownloader
    private func makeDownloader() async -> QQDownloader {
        let cookies = await webView.configuration.websiteDataStore.httpCookieStore.allCookies()
        let userAgent = (try? await webView.evaluateJavaScript("navigator.userAgent")) as? String
        return QQDownloader(headers: HTTPCookie.requestHeaderFields(with: cookies), userAgent: userAgent)
    }

    /// return chapter count of the linked story
    func remoteChapterCount(for base: URL) async throws -> Int {
        let downloader = await makeDownloader()
        return try await downloader.countChapters(threadBase: base)
    }

    /// Try to download the linked story
    func downloadStory(from base: URL? = nil) async -> Story? {
        // Checks if the link is valid
        guard let base = base ?? threadBaseURL else {
            statusMessage = "Open a story thread first."
            return nil
        }
        let downloader = await makeDownloader()
        do {
            // Tries to download the story and tracks progress with text
            let story = try await downloader.download(threadBase: base) { page, total in
                self.progressText = "Downloading page \(page) of \(total)…"
            }
            progressText = nil
            return story
        }
        catch {
            progressText = nil
            statusMessage = "Download failed: \(error.localizedDescription)"
            return nil
        }
    }

    // MARK: Navigation delegate
    // Some idea what this section is, but only guesses (webpage loading)
    
    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        isLoading = true
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        isLoading = false
        currentURL = webView.url
        canGoBack = webView.canGoBack
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        isLoading = false
    }

    // MARK: Controls

    func goBack() { webView.goBack() }
    func goHome() { webView.load(URLRequest(url: Self.home)) }

    /// Base URL of the story thread currently open, e.g. .../threads/some-story.35654/
    var threadBaseURL: URL? {
        guard let url = currentURL?.absoluteString,
              let range = url.range(of: #"^https://forum\.questionablequesting\.com/threads/[^/]+\.\d+/"#, options: .regularExpression)
        else { return nil }
        return URL(string: String(url[range]))
    }

}

// Class that opens safari like web view
struct WebViewContainer: UIViewRepresentable {
    let webView: WKWebView
    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
