import Foundation
import ReadiumShared
import ReadiumStreamer

enum ReadiumLoader {
    struct LoadError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    static func open(_ fileURL: URL) async throws -> Publication {
        let httpClient = DefaultHTTPClient()
        let assetRetriever = AssetRetriever(httpClient: httpClient)
        let opener = PublicationOpener(
            parser: DefaultPublicationParser(
                httpClient: httpClient,
                assetRetriever: assetRetriever,
                pdfFactory: DefaultPDFDocumentFactory()
            )
        )
        guard let url = fileURL.anyURL.absoluteURL else {
            throw LoadError(message: "Invalid file URL")
        }
        switch await assetRetriever.retrieve(url: url) {
        case .failure(let error):
            throw LoadError(message: "Could not read file: \(error)")
        case .success(let asset):
            switch await opener.open(asset: asset, allowUserInteraction: false) {
            case .failure(let error):
                throw LoadError(message: "Could not open book: \(error)")
            case .success(let publication):
                return publication
            }
        }
    }
}
