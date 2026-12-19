import Foundation
import PDFKit
import UIKit
import UniformTypeIdentifiers
import Vision

enum DocumentImporter {
    static let types = ShareInbox.documentTypes + [UTType.html]

    private static func contents(of url: URL) throws -> Data {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let limit = ShareInbox.fileLimit
        var coordinationError: NSError?
        var result: Result<Data, Error> = .failure(ImportError.empty)
        let coordinator = NSFileCoordinator(filePresenter: nil)
        coordinator.coordinate(readingItemAt: url, error: &coordinationError) { local in
            result = Result {
                let size = try local.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                guard size <= limit else { throw ImportError.tooLarge }
                let bytes = try Data(contentsOf: local)
                guard bytes.count <= limit else { throw ImportError.tooLarge }
                return bytes
            }
        }
        if let coordinationError { throw coordinationError }
        return try result.get()
    }

    static func file(_ url: URL) throws -> Reading {
        guard url.isFileURL else { throw ImportError.unsupported }
        let data = try contents(of: url)
        var title = url.deletingPathExtension().lastPathComponent
        let ext = url.pathExtension.lowercased()
        let text: String
        switch ext {
        case "pdf":
            guard let pdf = PDFDocument(data: data) else { throw ImportError.empty }
            guard !pdf.isLocked else { throw ImportError.locked }
            var pages: [String] = []
            for index in 0..<pdf.pageCount {
                try Task.checkCancellation()
                pages.append(autoreleasepool { pdf.page(at: index)?.string ?? "" })
            }
            text = TextProcessing.pages(pages)
        case "epub":
            let book = try EPUB.read(data)
            if !book.title.isEmpty { title = book.title }
            text = book.text
        case "md", "markdown":
            text = try TextProcessing.markdown(TextProcessing.decode(data))
        case "rtf":
            text = try NSAttributedString(
                data: data, options: [.documentType: NSAttributedString.DocumentType.rtf],
                documentAttributes: nil
            ).string
        case "txt", "text":
            text = try TextProcessing.decode(data)
        case "html", "htm", "xhtml":
            text = try HTML.read(TextProcessing.decode(data), article: false).text
        default:
            throw ImportError.unsupported
        }
        return try Reading(title: title, source: ext.uppercased(), text: text)
    }

    static func article(_ address: String) async throws -> Reading {
        let page = try await Article.fetch(Article.webURL(address))
        return try Reading(title: page.title, source: page.source, text: page.text)
    }

    static func shared(_ item: URL) async throws -> Reading {
        switch item.pathExtension {
        case "link":
            return try await article(String(contentsOf: item, encoding: .utf8))
        case "snippet":
            let text = try String(contentsOf: item, encoding: .utf8)
            return try Reading(title: "", source: "Shared text", text: text)
        case "json":
            let page = try JSONDecoder().decode(Article.self, from: Data(contentsOf: item))
            return try Reading(title: page.title, source: page.source, text: page.text)
        default:
            return try file(item)
        }
    }

    static func scan(_ images: [Data]) throws -> Reading {
        var pages: [String] = []
        for data in images {
            try Task.checkCancellation()
            let text = try autoreleasepool {
                let request = VNRecognizeTextRequest()
                request.recognitionLevel = .accurate
                request.usesLanguageCorrection = true
                request.automaticallyDetectsLanguage = true
                try VNImageRequestHandler(data: data, options: [:]).perform([request])
                return request.results?.compactMap { $0.topCandidates(1).first?.string }
                    .joined(separator: "\n") ?? ""
            }
            pages.append(text)
        }
        return try Reading(title: "", source: "Scan", text: TextProcessing.pages(pages))
    }

    static func sample() throws -> Reading {
        guard let url = Bundle.main.url(forResource: "Sample", withExtension: "txt") else {
            throw ImportError.empty
        }
        return try Reading(title: "Down the Rabbit-Hole", source: "Sample · Lewis Carroll",
                           text: String(contentsOf: url, encoding: .utf8))
    }
}
