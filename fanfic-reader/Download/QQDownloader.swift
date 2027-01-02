import Foundation
import SwiftSoup

// Self explanatory - struct with info about chapter of the story
struct Chapter: Identifiable {
    let id: String
    let title: String
    let bodyXHTML: String
}

// Also self explanatory - struct with info about story/book
struct Story {
    var title: String
    var author: String
    var baseURL: URL
    var chapters: [Chapter]
}

// Just some error handaling in specific way
enum QQError: LocalizedError {
    case badStatus(Int, URL)
    case noChapters

    var errorDescription: String? {
        switch self {
        case .badStatus(let code, let url): return "HTTP \(code) for \(url.absoluteString)"
        case .noChapters: return "No threadmarked chapters found. Are you logged in?"
        }
    }
}

struct QQDownloader {
    // MARK: Variables
    let headers: [String: String]
    let userAgent: String?
    var delaySeconds: Double = 1.5

    // MARK: Functions
    /// Downloads story from some link
    func download(threadBase: URL, progress: @escaping @MainActor (Int, Int) -> Void) async throws -> Story {
        // Story variables
        let firstURL = URL(string: threadBase.absoluteString + "reader/")!
        let firstDoc = try SwiftSoup.parse(try await fetch(firstURL))

        let title = (try? firstDoc.select("h1.p-title-value").first()?.text()) ?? nil
        var author = (try? firstDoc.select(".p-description a.username").first()?.text()) ?? nil
        let totalPages = pageCount(in: firstDoc)

        var chapters: [Chapter] = []
        var seen = Set<String>()

        // Extra function inside download function to get story's info
        func collect(from doc: Document) throws {
            for article in try doc.select("article.hasThreadmark") {
                let postID = try article.attr("data-content")
                guard !postID.isEmpty, seen.insert(postID).inserted else { continue }
                if author == nil { author = try? article.attr("data-author") }
                let chapterTitle = try article.select(".threadmarkLabel").first()?.text() ?? "Untitled"
                guard let wrapper = try article.select(".message-body .bbWrapper").first() else { continue }
                chapters.append(Chapter(id: postID, title: chapterTitle, bodyXHTML: try xhtml(from: wrapper, in: doc)))
            }
        }

        // Starts from page 1 and tries to collect everything
        await progress(1, totalPages)
        try collect(from: firstDoc)

        // if there several pages of threadmarks to get, start a loop from 2 to page count
        if totalPages > 1 {
            for page in 2...totalPages {
                try await Task.sleep(for: .seconds(delaySeconds))
                let url = URL(string: threadBase.absoluteString + "reader/page-\(page)")!
                let doc = try SwiftSoup.parse(try await fetch(url))
                await progress(page, totalPages)
                try collect(from: doc)
            }
        }

        guard !chapters.isEmpty else { throw QQError.noChapters }
        return Story(title: (title ?? "Untitled").trimmingCharacters(in: .whitespacesAndNewlines),
                     author: author ?? "Unknown",
                     baseURL: threadBase,
                     chapters: chapters)
    }

    /// Count chapters of the linked story
    func countChapters(threadBase: URL) async throws -> Int {
        let firstURL = URL(string: threadBase.absoluteString + "reader/")!
        let firstDoc = try SwiftSoup.parse(try await fetch(firstURL))
        let totalPages = pageCount(in: firstDoc)
        let perPage = try firstDoc.select("article.hasThreadmark").size()
        guard perPage > 0 else { throw QQError.noChapters }
        guard totalPages > 1 else { return perPage }

        try await Task.sleep(for: .seconds(delaySeconds))
        let lastURL = URL(string: threadBase.absoluteString + "reader/page-\(totalPages)")!
        let lastDoc = try SwiftSoup.parse(try await fetch(lastURL))
        let lastCount = try lastDoc.select("article.hasThreadmark").size()
        return (totalPages - 1) * perPage + lastCount
    }
    
    /// Not sure, but I think it is a simple fetch requst from web
    private func fetch(_ url: URL) async throws -> String {
        var request = URLRequest(url: url)
        request.allHTTPHeaderFields = headers
        if let userAgent { request.setValue(userAgent, forHTTPHeaderField: "User-Agent") }
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? -1
        guard status == 200 else { throw QQError.badStatus(status, url) }
        return String(decoding: data, as: UTF8.self)
    }

    /// Looks at how many pages there are for the story, I think
    private func pageCount(in doc: Document) -> Int {
        guard let text = try? doc.select(".pageNavSimple-el--current").first()?.text(),
              let range = text.range(of: #"of\s+(\d+)"#, options: .regularExpression),
              let number = Int(text[range].filter(\.isNumber))
        else { return 1 }
        return number
    }

    /// Takes in story's text then edits it to remove all but text with correct spacing
    private func xhtml(from wrapper: Element, in doc: Document) throws -> String {
        guard let el = wrapper.copy() as? Element else { return "" }

        try el.select("script, style, button, iframe, video, audio, .js-selectToQuoteEnd, .bbCodeBlock-expandLink, .bbCodeBlock-shrinkLink, .bbCodeSpoiler-button").remove()

        for img in try el.select("img") {
            if img.hasClass("smilie") {
                let alt = (try? img.attr("alt")) ?? ""
                try img.replaceWith(TextNode(alt, nil))
            } else {
                try img.remove()
            }
        }
        for link in try el.select("a") { try link.unwrap() }

        for element in try el.select("*") {
            for attribute in element.getAttributes()?.asList() ?? [] {
                try element.removeAttr(attribute.getKey())
            }
        }

        doc.outputSettings().syntax(syntax: .xml)
        return try paragraphs(from: el)
            .replacingOccurrences(of: "<br>", with: "<br/>")
            .replacingOccurrences(of: "<hr>", with: "<hr/>")
            .replacingOccurrences(of: "&nbsp;", with: "&#160;")
    }
    
    /// Takes in edited text and separates it into different paragraphs
    private func paragraphs(from container: Element) throws -> String {
        var out = ""
        var current = ""

        func flush() {
            let text = current.trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty { out += "<p>\(text)</p>\n" }
            current = ""
        }

        for node in container.getChildNodes() {
            if let element = node as? Element {
                switch element.tagName().lowercased() {
                case "br":
                    flush()
                case "div":
                    flush()
                    out += try paragraphs(from: element)
                case "blockquote":
                    flush()
                    out += "<blockquote>\n" + (try paragraphs(from: element)) + "</blockquote>\n"
                case "p", "ul", "ol", "table", "hr", "pre", "h1", "h2", "h3", "h4", "h5", "h6":
                    flush()
                    out += try element.outerHtml() + "\n"
                default:
                    current += try element.outerHtml()
                }
            } else if let text = node as? TextNode {
                current += try text.outerHtml()
            }
        }
        flush()
        return out
    }

} // End of QQDownloader
