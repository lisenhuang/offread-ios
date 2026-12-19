import Foundation

// Keep paragraph boundaries until the app tokenizes the article for playback.
struct Article: Codable, Sendable {
    let title: String
    let source: String
    let text: String

    static func webURL(_ address: String) throws -> URL {
        guard let url = URL(string: address.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.host?.isEmpty == false, ["https", "http"].contains(url.scheme?.lowercased() ?? "")
        else { throw ImportError.badURL }
        return url
    }

    static func fetch(_ url: URL, forShare: Bool = false) async throws -> Article {
        let address = try webURL(url.absoluteString)
        let configuration = URLSessionConfiguration.ephemeral
        if forShare { configuration.timeoutIntervalForResource = 12 }
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        let (bytes, response) = try await session.bytes(from: address)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
              ["text/html", "application/xhtml+xml", "text/plain"].contains(http.mimeType ?? "")
        else { throw ImportError.fetch }
        var data = Data()
        let limit = (forShare ? 2 : 8) * 1024 * 1024
        guard http.expectedContentLength <= Int64(limit) else { throw ImportError.tooLarge }
        for try await byte in bytes {
            guard data.count < limit else { throw ImportError.tooLarge }
            data.append(byte)
        }
        try Task.checkCancellation()
        let raw = try TextProcessing.decode(data)
        let host = address.host ?? ""
        let page = http.mimeType == "text/plain"
            ? (title: host, text: TextProcessing.clean(raw))
            : HTML.read(raw, article: true)
        guard !page.text.isEmpty else { throw ImportError.empty }
        return Article(title: page.title, source: "Web · \(host)", text: page.text)
    }
}
