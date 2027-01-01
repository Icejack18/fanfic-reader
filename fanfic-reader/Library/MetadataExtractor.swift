import UIKit
import ReadiumShared
import ReadiumStreamer

struct ImportedMetadata {
    var title: String?
    var author: String?
    var coverFileName: String?
}

enum MetadataExtractor {
    static func extract(from fileURL: URL) async -> ImportedMetadata {
        var result = ImportedMetadata()

        guard let publication = try? await ReadiumLoader.open(fileURL) else { return result }

        result.title = publication.metadata.title

        let names = publication.metadata.authors.map { $0.name }
        if !names.isEmpty { result.author = names.joined(separator: ", ") }

        if case .success(let maybeImage) = await publication.coverFitting(maxSize: CGSize(width: 600, height: 900)),
           let image = maybeImage,
           let data = image.jpegData(compressionQuality: 0.8) {
            let name = "\(UUID().uuidString).jpg"
            let target = Book.coversFolder.appendingPathComponent(name)
            if (try? data.write(to: target)) != nil {
                result.coverFileName = name
            }
        }

        return result
    }
}
