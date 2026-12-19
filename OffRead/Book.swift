import Foundation
import SwiftData

@Model
final class Book {
    @Attribute(.unique) var id: UUID
    var title: String
    var source: String
    var added: Date
    var lastListened: Date?
    @Attribute(.externalStorage) private var textData: Data
    var sentenceCount: Int
    // A position equal to sentenceCount marks a finished document.
    var position: Int

    init(_ reading: Reading) {
        id = UUID()
        title = reading.title
        source = reading.source
        added = Date()
        textData = Data(reading.sentences.joined(separator: "\n").utf8)
        sentenceCount = reading.sentences.count
        position = 0
    }

    @MainActor
    static func insert(_ reading: Reading, into context: ModelContext, skipDuplicate: Bool = false) throws -> Book {
        let book = Book(reading)
        if skipDuplicate {
            // Compare the actual transcript so a repeated share preserves the original position.
            let count = reading.sentences.count
            let candidates = FetchDescriptor<Book>(predicate: #Predicate { $0.sentenceCount == count })
            if let existing = try context.fetch(candidates).first(where: { $0.textData == book.textData }) {
                return existing
            }
        }
        context.insert(book)
        do { try context.save() }
        catch {
            context.rollback()
            throw error
        }
        return book
    }

    var transcript: String { String(decoding: textData, as: UTF8.self) }

    var progress: Double {
        Double(position) / Double(max(1, sentenceCount))
    }
}
