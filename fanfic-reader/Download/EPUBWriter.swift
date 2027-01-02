import Foundation
import ReadiumZIPFoundation

enum EPUBWriter {
    /// Dismantles the html file into EPUB
    static func write(story: Story, to url: URL) async throws {
        try? FileManager.default.removeItem(at: url)
        let archive = try await Archive(url: url, accessMode: .create)

        func add(_ path: String, _ text: String, compress: Bool = true) async throws {
            let data = Data(text.utf8)
            try await archive.addEntry(
                with: path,
                type: .file,
                uncompressedSize: Int64(data.count),
                compressionMethod: compress ? .deflate : .none
            ) { (position: Int64, size: Int) -> Data in
                let start = Int(position)
                return data.subdata(in: start..<(start + size))
            }
        }
        
        let title = escape(story.title)
        let author = escape(story.author)
        let bookID = "urn:uuid:\(UUID().uuidString)"
        let modified = ISO8601DateFormatter().string(from: .now)

        // mimetype must come first and be stored uncompressed
        try await add("mimetype", "application/epub+zip", compress: false)

        try await add("META-INF/container.xml", """
        <?xml version="1.0" encoding="UTF-8"?>
        <container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
          <rootfiles>
            <rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/>
          </rootfiles>
        </container>
        """)

        try await add("OEBPS/style.css", """
        body { line-height: 1.5; margin: 5%; }
        h2 { text-align: center; margin: 1.5em 0; }
        p { margin: 0 0 0.8em 0; }
        """)

        var manifest = """
            <item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>
            <item id="css" href="style.css" media-type="text/css"/>

        """
        var spine = ""
        var tocItems = ""

        for (index, chapter) in story.chapters.enumerated() {
            let name = String(format: "chapter-%03d.xhtml", index + 1)
            let id = String(format: "ch%03d", index + 1)
            let chapterTitle = escape(chapter.title)

            try await add("OEBPS/\(name)", """
            <?xml version="1.0" encoding="UTF-8"?>
            <!DOCTYPE html>
            <html xmlns="http://www.w3.org/1999/xhtml" lang="en">
            <head>
              <meta charset="utf-8"/>
              <title>\(chapterTitle)</title>
              <link rel="stylesheet" type="text/css" href="style.css"/>
            </head>
            <body>
              <h2>\(chapterTitle)</h2>
            \(chapter.bodyXHTML)
            </body>
            </html>
            """)

            manifest += "    <item id=\"\(id)\" href=\"\(name)\" media-type=\"application/xhtml+xml\"/>\n"
            spine += "    <itemref idref=\"\(id)\"/>\n"
            tocItems += "      <li><a href=\"\(name)\">\(chapterTitle)</a></li>\n"
        }

        try await add("OEBPS/nav.xhtml", """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE html>
        <html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops" lang="en">
        <head><meta charset="utf-8"/><title>Contents</title></head>
        <body>
          <nav epub:type="toc" id="toc">
            <h1>Contents</h1>
            <ol>
        \(tocItems)    </ol>
          </nav>
        </body>
        </html>
        """)

        try await add("OEBPS/content.opf", """
        <?xml version="1.0" encoding="UTF-8"?>
        <package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="bookid">
          <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
            <dc:identifier id="bookid">\(bookID)</dc:identifier>
            <dc:title>\(title)</dc:title>
            <dc:creator>\(author)</dc:creator>
            <dc:language>en</dc:language>
            <meta property="dcterms:modified">\(modified)</meta>
          </metadata>
          <manifest>
        \(manifest)  </manifest>
          <spine>
        \(spine)  </spine>
        </package>
        """)
    }

    /// I think it takes all escape characters of the text and returns it in correct form for EPUB
    private static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }
}
