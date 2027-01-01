import SwiftUI
import UniformTypeIdentifiers

struct EPUBExport: Transferable {
    let sourceURL: URL
    let title: String

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .epub) { item in
            let illegal = CharacterSet(charactersIn: "/\\:?*\"<>|")
            let safeTitle = item.title.components(separatedBy: illegal).joined(separator: "-")
            let temp = FileManager.default.temporaryDirectory
                .appendingPathComponent("\(safeTitle).epub")
            try? FileManager.default.removeItem(at: temp)
            try FileManager.default.copyItem(at: item.sourceURL, to: temp)
            return SentTransferredFile(temp)
        }
    }
}
