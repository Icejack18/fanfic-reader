import Foundation
import SwiftData

@Model
final class Book {
    var title: String
    var author: String
    var fileName: String
    var dateAdded: Date
    var lastLocation: String? = nil
    var progress: Double = 0
    var audioLocation: String? = nil
    
    @Relationship(deleteRule: .cascade, inverse: \Bookmark.book)
    var bookmarks: [Bookmark] = []
    
    var chapterTitles: [String] = []
    
    var coverFileName: String? = nil

    var sourceURL: String? = nil
    var chapterCount: Int = 0
    var currentChapter: Int = 0
    
    var coverURL: URL? {
        coverFileName.map { Book.coversFolder.appendingPathComponent($0) }
    }

    static var coversFolder: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let folder = docs.appendingPathComponent("Covers", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    init(title: String, author: String = "Unknown", fileName: String, dateAdded: Date = .now) {
        self.title = title
        self.author = author
        self.fileName = fileName
        self.dateAdded = dateAdded
    }

    var fileURL: URL {
        Book.libraryFolder.appendingPathComponent(fileName)
    }

    static var libraryFolder: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let folder = docs.appendingPathComponent("Books", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }
}

