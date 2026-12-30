import SwiftUI
import WebKit
import Combine

@MainActor
final class BrowserModel: NSObject, ObservableObject, WKNavigationDelegate {
    let webView: WKWebView

    @Published var currentURL: URL?
    @Published var canGoBack = false
    @Published var isLoading = false
    @Published var statusMessage: String?

    @Published var progressText: String?
    
    private static let home = URL(string: "https://forum.questionablequesting.com/")!

    override init() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        webView = WKWebView(frame: .zero, configuration: config)
        super.init()
        webView.navigationDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.load(URLRequest(url: Self.home))
    }

    private func makeDownloader() async -> QQDownloader {
        let cookies = await webView.configuration.websiteDataStore.httpCookieStore.allCookies()
        let userAgent = (try? await webView.evaluateJavaScript("navigator.userAgent")) as? String
        return QQDownloader(headers: HTTPCookie.requestHeaderFields(with: cookies),
                            userAgent: userAgent)
    }

    func remoteChapterCount(for base: URL) async throws -> Int {
        let downloader = await makeDownloader()
        return try await downloader.countChapters(threadBase: base)
    }

    func downloadStory(from base: URL? = nil) async -> Story? {
        guard let base = base ?? threadBaseURL else {
            statusMessage = "Open a story thread first."
            return nil
        }
        let downloader = await makeDownloader()
        do {
            let story = try await downloader.download(threadBase: base) { page, total in
                self.progressText = "Downloading page \(page) of \(total)…"
            }
            progressText = nil
            return story
        } catch {
            progressText = nil
            statusMessage = "Download failed: \(error.localizedDescription)"
            return nil
        }
    }

    // MARK: Navigation delegate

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
              let range = url.range(of: #"^https://forum\.questionablequesting\.com/threads/[^/]+\.\d+/"#,
                                    options: .regularExpression)
        else { return nil }
        return URL(string: String(url[range]))
    }

}

struct WebViewContainer: UIViewRepresentable {
    let webView: WKWebView
    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
