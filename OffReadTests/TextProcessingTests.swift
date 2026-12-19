import Foundation
import SwiftData
import Testing
@testable import OffRead

struct TextProcessingTests {
    @Test func lineBreaksAndHyphenation() {
        let raw = " \tAn ex-\r\n ample   of   self-\nRespect.\r\n\r\n\r\nNext line. "
        #expect(TextProcessing.clean(raw) == "An example of self-\nRespect.\n\nNext line.")
        #expect(TextProcessing.clean("well-known\u{00ad} words") == "well-known words")
    }

    @Test func trimsRepeatedMarginsAndPreservesBodyNumbers() {
        let pages = ["Chapter\nFirst\n1974\n1", "Chapter\nSecond\n2", "Chapter\nThird\n3"]
        #expect(TextProcessing.pages(pages) == "First\n1974\n\nSecond\n\nThird")
        let repeated = ["One\nA\nFooter", "Two\nB\nFooter", "Three\nC\nFooter"]
        #expect(TextProcessing.pages(repeated) == "One\nA\n\nTwo\nB\n\nThree\nC")
        #expect(TextProcessing.pages(["1984\nA novel"]) == "1984\nA novel")
    }

    @Test func markdownFormatting() {
        let input = "# Heading\n\n- **Bold** and [a link](https://example.org)."
        #expect(TextProcessing.markdown(input) == "Heading\n\nBold and a link.")
    }

    @Test func articleCleanup() {
        let source = """
        <html><head><title>Fish &amp; Chips</title></head><body>
        <nav>Menu</nav><article><h1>Today</h1><script>alert(1)</script>
        <p>It&#39;s &#x41; &amp; B.</p><footer>Other news</footer></article></body></html>
        """
        let page = HTML.read(source, article: true)
        #expect(page.title == "Fish & Chips")
        #expect(page.text == "Today\n\nIt's A & B.")
    }

    @Test func separatesSentencesAndParagraphs() {
        let text = "One small step. Another step!\n\nHeading\n\nStart again."
        #expect(TextProcessing.sentences(text) == ["One small step.", "Another step!", "Heading", "Start again."])
        #expect(TextProcessing.sentences(" \r\n\t").isEmpty)
        #expect(throws: ImportError.self) {
            try Reading(title: "Empty", source: "Test", text: " ")
        }
    }

    @Test func boundsUnpunctuatedSpeechWithoutDroppingWords() {
        let text = Array(repeating: "listen", count: 500).joined(separator: " ")
        let chunks = TextProcessing.sentences(text)
        #expect(chunks.allSatisfy { !$0.isEmpty && $0.count <= 450 })
        #expect(chunks.joined(separator: " ") == text)
        let longWord = String(repeating: "x", count: 1000)
        #expect(TextProcessing.sentences(longWord).joined() == longWord)
    }

    @Test @MainActor func persistsSentenceOffsets() throws {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: Book.self, configurations: config)
        let reading = try Reading(title: "", source: "Test", text: "First.\n\nSecond.")
        let book = Book(reading)
        container.mainContext.insert(book)
        book.position = 1
        book.lastListened = Date()
        try container.mainContext.save()
        let context = ModelContext(container)
        let saved = try #require(context.fetch(FetchDescriptor<Book>()).first)
        #expect(saved.title == "First.")
        #expect(saved.progress == 0.5)
        #expect(saved.lastListened != nil)
        #expect(saved.transcript == "First.\nSecond.")
    }
}
