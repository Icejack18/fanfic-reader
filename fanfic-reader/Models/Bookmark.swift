import Foundation
import SwiftData

@Model
final class Bookmark {
    var locatorJSON: String
    var chapter: String
    var note: String
    var dateAdded: Date
    var book: Book?

    init(locatorJSON: String, chapter: String, note: String = "", dateAdded: Date = .now) {
        self.locatorJSON = locatorJSON
        self.chapter = chapter
        self.note = note
        self.dateAdded = dateAdded
    }
}
