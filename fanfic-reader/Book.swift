import Foundation
import SwiftData

@Model
final class Book {
    var title: String
    var author: String
    var fileName: String
    var dateAdded: Date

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

