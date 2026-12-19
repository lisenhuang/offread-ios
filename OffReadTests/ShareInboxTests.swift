import Foundation
import SwiftData
import Testing
@testable import OffRead

struct ShareInboxTests {
    private let inbox = ShareInbox(root: FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true))

    @Test func articleIsReadableOfflineOnlyAfterPublication() async throws {
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        let folder = try inbox.stage()
        let url = try Article.webURL("https://example.org/story")
        let saved = try await ShareInbox.saveLink(url, in: folder) { _ in
            Article(title: "News", source: "Web · example.org", text: "First.\n\nSecond.")
        }
        #expect(saved)
        #expect(try inbox.items().isEmpty)
        try inbox.publish(folder)
        let item = try #require(try inbox.items().first)
        #expect(item.pathExtension == "json")
        let reading = try await DocumentImporter.shared(item)
        #expect(reading.title == "News")
        #expect(reading.source == "Web · example.org")
        #expect(reading.sentences == ["First.", "Second."])
        try ShareInbox.remove(item)
        #expect(try FileManager.default.contentsOfDirectory(atPath: inbox.root.path).isEmpty)
    }

    @Test func copiesProviderFilesBeforeTheyDisappear() async throws {
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        let folder = try inbox.stage()
        let temporary = inbox.root.appendingPathComponent("temporary")
        try Data("## Heading\n\n**Read** this.".utf8).write(to: temporary)
        for _ in 0..<2 {
            try ShareInbox.copy(temporary, suggestedName: "../Notes.md", preferredExtension: "md", into: folder)
        }
        try FileManager.default.removeItem(at: temporary)
        try inbox.publish(folder)
        let items = try inbox.items()
        #expect(items.map(\.lastPathComponent).sorted() == ["Notes 2.md", "Notes.md"])
        for item in items {
            let reading = try await DocumentImporter.shared(item)
            #expect(reading.sentences == ["Heading", "Read this."])
        }
    }

    @Test @MainActor func repeatedSharesKeepPositionAndDistinctContent() async throws {
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        let container = try ModelContainer(for: Book.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        let importer = InboxImporter()
        let original = try Book.insert(Reading(title: "Original", source: "TXT", text: "One.\n\nTwo."), into: context)
        original.position = 1
        try context.save()
        let folder = try inbox.stage()
        for text in ["One.\n\nTwo.", "One.\n\nThree.", "One.\n\nThree."] {
            try ShareInbox.saveText(text, in: folder)
        }
        try inbox.publish(folder)
        try await importer.drain(inbox, into: context)
        let saved = ModelContext(container)
        let books = try saved.fetch(FetchDescriptor<Book>())
        #expect(books.count == 2)
        #expect(books.first { $0.id == original.id }?.position == 1)
        #expect(books.contains { $0.source == "Shared text" && $0.transcript == "One.\nThree." })
        #expect(try inbox.items().isEmpty)
    }

    @Test @MainActor func failedLinkRetriesWithoutBlockingText() async throws {
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        let container = try ModelContainer(for: Book.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        let importer = InboxImporter()
        let folder = try inbox.stage()
        let url = try Article.webURL("https://example.org/story?chapter=3")
        let saved = try await ShareInbox.saveLink(url, in: folder) { _ in throw ImportError.empty }
        #expect(!saved)
        try ShareInbox.saveText("Ready.", in: folder)
        try inbox.publish(folder)
        try await importer.drain(inbox, into: context) { item in
            if item.pathExtension == "link" { throw URLError(.notConnectedToInternet) }
            return try await DocumentImporter.shared(item)
        }
        #expect(try context.fetchCount(FetchDescriptor<Book>()) == 1)
        #expect(importer.failures.count == 1)
        let pending = try #require(try inbox.items().first)
        #expect(try String(contentsOf: pending, encoding: .utf8) == url.absoluteString)
        try await importer.drain(inbox, into: context) { _ in
            try Reading(title: "News", source: "Web · example.org", text: "Back online.")
        }
        #expect(importer.failures.isEmpty)
        #expect(try context.fetchCount(FetchDescriptor<Book>()) == 2)
        #expect(try inbox.items().isEmpty)
    }

    @Test func cancelledFetchLeavesNoDeferredURL() async throws {
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        let folder = try inbox.stage()
        let url = try Article.webURL("https://example.org/story")
        do {
            _ = try await ShareInbox.saveLink(url, in: folder) { _ in throw CancellationError() }
            Issue.record("A cancelled download should not save a link.")
        } catch is CancellationError {}
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
    }

    @Test @MainActor func malformedItemCanBeDiscarded() async throws {
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        let folder = try inbox.stage()
        try Data("invalid".utf8).write(to: folder.appendingPathComponent("article.json"))
        try ShareInbox.saveText("A readable item.", in: folder)
        try inbox.publish(folder)
        let container = try ModelContainer(for: Book.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let importer = InboxImporter()
        try await importer.drain(inbox, into: container.mainContext)
        #expect(try container.mainContext.fetchCount(FetchDescriptor<Book>()) == 1)
        let failure = try #require(importer.failures.first)
        try importer.discard(failure)
        #expect(importer.failures.isEmpty)
        #expect(try inbox.items().isEmpty)
    }

    @Test func rejectsUnsupportedContent() throws {
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        let folder = try inbox.stage()
        #expect(throws: ImportError.self) { try Article.webURL("file:///private/file") }
        #expect(throws: ImportError.self) {
            try ShareInbox.saveText("  \n", in: folder)
        }
        let source = inbox.root.appendingPathComponent("image.png")
        try Data().write(to: source)
        #expect(throws: InboxError.self) {
            try ShareInbox.copy(source, suggestedName: nil, preferredExtension: nil, into: folder)
        }
    }
}
