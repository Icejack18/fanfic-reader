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

        let httpClient = DefaultHTTPClient()
        let assetRetriever = AssetRetriever(httpClient: httpClient)
        let opener = PublicationOpener(
            parser: DefaultPublicationParser(
                httpClient: httpClient,
                assetRetriever: assetRetriever,
                pdfFactory: DefaultPDFDocumentFactory()
            )
        )

        guard let url = fileURL.anyURL.absoluteURL,
              case .success(let asset) = await assetRetriever.retrieve(url: url),
              case .success(let publication) = await opener.open(asset: asset, allowUserInteraction: false)
        else { return result }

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
