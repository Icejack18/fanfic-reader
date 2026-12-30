import Foundation
import SwiftData

@MainActor
enum LibrarySaver {
    static func save(_ story: Story, books: [Book], context: ModelContext) async throws -> String {
        let source = story.baseURL.absoluteString
        let existing = books.first { $0.sourceURL == source }
        let fileName = existing?.fileName ?? "\(UUID().uuidString).epub"
        try await EPUBWriter.write(story: story,
                                   to: Book.libraryFolder.appendingPathComponent(fileName))

        if let existing {
            existing.title = story.title
            existing.author = story.author
            existing.chapterCount = story.chapters.count
            existing.chapterTitles = story.chapters.map(\.title)
            if existing.coverFileName == nil {
                existing.coverFileName = CoverGenerator.makeCover(title: story.title, author: story.author)
            }
            return "Updated “\(story.title)”: \(story.chapters.count) chapters."
        } else {
            let book = Book(title: story.title, author: story.author, fileName: fileName)
            book.sourceURL = source
            book.chapterCount = story.chapters.count
            book.chapterTitles = story.chapters.map(\.title)
            book.coverFileName = CoverGenerator.makeCover(title: story.title, author: story.author)
            context.insert(book)
            return "Added “\(story.title)”: \(story.chapters.count) chapters."
        }
    }
}
