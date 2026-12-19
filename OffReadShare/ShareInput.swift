import Foundation
import UniformTypeIdentifiers

// Keep providers on the main actor. Only values and copied files leave their callbacks.
@MainActor
struct ShareInput {
    private enum Kind {
        case document(UTType, String)
        case item(UTType)
    }

    private let provider: NSItemProvider
    private let kind: Kind

    init?(_ provider: NSItemProvider) {
        self.provider = provider
        func offers(_ type: UTType) -> Bool {
            provider.hasItemConformingToTypeIdentifier(type.identifier)
        }

        // A file URL also conforms to public.url, and Markdown can conform to plain text.
        if offers(.pdf) { kind = .document(.pdf, "pdf") }
        else if offers(ShareInbox.epub) { kind = .document(ShareInbox.epub, "epub") }
        else if offers(ShareInbox.markdown) { kind = .document(ShareInbox.markdown, "md") }
        else if offers(.rtf) { kind = .document(.rtf, "rtf") }
        else if offers(.fileURL) { kind = .item(.fileURL) }
        else if offers(.url) { kind = .item(.url) }
        else if offers(.plainText) {
            let suffix = ((provider.suggestedName ?? "") as NSString).pathExtension.lowercased()
            if ["txt", "text", "md", "markdown"].contains(suffix) {
                kind = .document(.plainText, suffix)
            } else {
                kind = .item(.plainText)
            }
        } else { return nil }
    }

    var isText: Bool {
        if case .item(let type) = kind { return type == .plainText }
        return false
    }

    var isLink: Bool {
        if case .item(let type) = kind { return type == .url }
        return false
    }

    // Return a web URL for asynchronous extraction. Other items are saved in the callback.
    func stage(in folder: URL) async throws -> URL? {
        let name = provider.suggestedName
        return try await withCheckedThrowingContinuation { continuation in
            switch kind {
            case .document(let type, let suffix):
                provider.loadFileRepresentation(forTypeIdentifier: type.identifier) { @Sendable url, error in
                    do {
                        if let error { throw error }
                        guard let url else { throw InboxError.unsupported }
                        try ShareInbox.copy(url, suggestedName: name, preferredExtension: suffix, into: folder)
                        continuation.resume(returning: nil)
                    } catch { continuation.resume(throwing: error) }
                }
            case .item(let type):
                provider.loadItem(forTypeIdentifier: type.identifier, options: nil) { @Sendable item, error in
                    do {
                        if let error { throw error }
                        let link = try Self.save(item, type: type, name: name, folder: folder)
                        continuation.resume(returning: link)
                    } catch { continuation.resume(throwing: error) }
                }
            }
        }
    }

    // NSItemProvider can vend Foundation objects, bytes or a temporary file for the same type.
    private nonisolated static func save(_ item: Any?, type: UTType, name: String?, folder: URL) throws -> URL? {
        if type == .plainText {
            if let url = item as? URL {
                try ShareInbox.copy(url, suggestedName: name, preferredExtension: "txt", into: folder)
            } else if let string = item as? String {
                try ShareInbox.saveText(string, in: folder)
            } else if let data = item as? Data {
                try ShareInbox.saveText(TextProcessing.decode(data), in: folder)
            } else { throw InboxError.unsupported }
            return nil
        }

        let url: URL?
        if let data = item as? Data {
            url = URL(dataRepresentation: data, relativeTo: nil)
        } else if let string = item as? String {
            url = URL(string: string)
        } else {
            url = item as? URL
        }
        guard let url else { throw InboxError.unsupported }
        if url.isFileURL {
            try ShareInbox.copy(url, suggestedName: name, preferredExtension: nil, into: folder)
            return nil
        }
        return try Article.webURL(url.absoluteString)
    }
}
