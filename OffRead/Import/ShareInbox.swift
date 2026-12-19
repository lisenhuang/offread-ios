import Foundation
import UniformTypeIdentifiers

struct ShareInbox: Sendable {
    static let groupID = "group.org.offread.OffRead"
    static let fileLimit = 128 * 1024 * 1024
    static let epub = UTType("org.idpf.epub-container")
        ?? UTType(importedAs: "org.idpf.epub-container", conformingTo: .data)
    static let markdown = UTType("net.daringfireball.markdown")
        ?? UTType(importedAs: "net.daringfireball.markdown", conformingTo: .plainText)
    static let documentTypes: [UTType] = [.pdf, epub, markdown, .rtf, .plainText]
    static let extensions = ["pdf", "epub", "md", "markdown", "rtf", "txt", "text"]

    let root: URL

    static func shared() throws -> ShareInbox {
        guard let group = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: groupID
        ) else { throw InboxError.unavailable }
        return ShareInbox(root: group.appendingPathComponent("Inbox", isDirectory: true))
    }

    // A directory rename publishes the entire share. Readers ignore unfinished copies.
    func stage() throws -> URL {
        let folder = root.appendingPathComponent(".\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    func publish(_ folder: URL) throws {
        let name = String(folder.lastPathComponent.dropFirst())
        try FileManager.default.moveItem(at: folder, to: root.appendingPathComponent(name))
    }

    static func saveText(_ text: String, in folder: URL) throws {
        guard text.contains(where: { !$0.isWhitespace }) else { throw ImportError.empty }
        let item = folder.appendingPathComponent("\(UUID().uuidString).snippet")
        try text.write(to: item, atomically: false, encoding: .utf8)
    }

    // Only a failed fetch should fall back to a link. Propagate disk and cancellation errors.
    static func saveLink(_ url: URL, in folder: URL,
                         fetch: @Sendable (URL) async throws -> Article = {
                             try await Article.fetch($0, forShare: true)
                         }) async throws -> Bool {
        let address = try Article.webURL(url.absoluteString)
        let page: Article
        do {
            page = try await fetch(address)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            try Task.checkCancellation()
            let item = folder.appendingPathComponent("\(UUID().uuidString).link")
            try Data(address.absoluteString.utf8).write(to: item)
            return false
        }
        try Task.checkCancellation()
        let item = folder.appendingPathComponent("\(UUID().uuidString).json")
        try JSONEncoder().encode(page).write(to: item)
        return true
    }

    // Run before the item provider's completion handler returns and invalidates its URL.
    static func copy(_ source: URL, suggestedName: String?, preferredExtension: String?,
                     into folder: URL) throws {
        guard source.isFileURL else { throw ImportError.unsupported }
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }
        let values = try source.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true else { throw ImportError.unsupported }
        guard let size = values.fileSize, size <= fileLimit else { throw ImportError.tooLarge }
        let name = (suggestedName ?? "") as NSString
        let suffix = preferredExtension ?? source.pathExtension.lowercased()
        guard extensions.contains(suffix) else { throw InboxError.unsupported }
        var stem = (name.lastPathComponent as NSString).deletingPathExtension
        if stem.isEmpty { stem = source.deletingPathExtension().lastPathComponent }
        if stem.isEmpty || stem.hasPrefix(".") { stem = "Document" }
        var target = folder.appendingPathComponent("\(stem).\(suffix)")
        var index = 1
        while FileManager.default.fileExists(atPath: target.path) {
            index += 1
            target = folder.appendingPathComponent("\(stem) \(index).\(suffix)")
        }
        try FileManager.default.copyItem(at: source, to: target)
    }

    func items() throws -> [URL] {
        let manager = FileManager.default
        try manager.createDirectory(at: root, withIntermediateDirectories: true)
        let batches = try manager.contentsOfDirectory(at: root, includingPropertiesForKeys: [.contentModificationDateKey])
        var items: [URL] = []
        for folder in batches {
            let name = folder.lastPathComponent
            if UUID(uuidString: name) != nil {
                items += try manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            } else if name.hasPrefix("."), UUID(uuidString: String(name.dropFirst())) != nil,
                      let modified = try? folder.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
                      modified.timeIntervalSinceNow < -86_400 {
                // The system can terminate the extension before it cleans up a cancelled share.
                try? manager.removeItem(at: folder)
            }
        }
        // A slow network retry must not hold up offline imports.
        return items.sorted { $0.pathExtension != "link" && $1.pathExtension == "link" }
    }

    static func remove(_ item: URL) throws {
        let manager = FileManager.default
        try manager.removeItem(at: item)
        let folder = item.deletingLastPathComponent()
        if try manager.contentsOfDirectory(atPath: folder.path).isEmpty {
            try manager.removeItem(at: folder)
        }
    }
}

enum InboxError: LocalizedError {
    case unavailable, unsupported

    var errorDescription: String? {
        switch self {
        case .unavailable: "OffRead cannot access its shared inbox. Check the App Group configuration."
        case .unsupported: "Share a web link, plain text, PDF, EPUB, TXT, Markdown or RTF document."
        }
    }
}
