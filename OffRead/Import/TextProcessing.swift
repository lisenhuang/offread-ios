import Foundation
import NaturalLanguage

struct Reading: Sendable {
    let title: String
    let source: String
    let sentences: [String]

    init(title: String, source: String, text: String) throws {
        let parts = TextProcessing.sentences(text)
        guard let first = parts.first else { throw ImportError.empty }
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        self.title = name.isEmpty ? String(first.prefix(80)) : name
        self.source = source
        sentences = parts
    }
}

enum ImportError: LocalizedError {
    case empty, unsupported, locked, invalidBook, tooLarge, badURL, fetch, encoding

    var errorDescription: String? {
        switch self {
        case .empty: "No readable text found. For printed or image-only pages, try Scan pages."
        case .unsupported: "Choose a PDF, DRM-free EPUB, TXT, Markdown, RTF or HTML file."
        case .locked: "This document is locked or encrypted. Choose an unprotected copy."
        case .invalidBook: "This EPUB is damaged or uses an unsupported archive format."
        case .tooLarge: "This document is too large. Try importing a smaller section."
        case .badURL: "Enter a complete web address, including https://."
        case .fetch: "Could not retrieve a readable page. Try pasting the article text."
        case .encoding: "Could not decode the text. Try saving the file as UTF-8."
        }
    }
}

enum TextProcessing {
    static func decode(_ data: Data) throws -> String {
        if data.starts(with: [0xff, 0xfe]) || data.starts(with: [0xfe, 0xff]),
           let value = String(data: data, encoding: .utf16) { return value }
        for encoding in [String.Encoding.utf8, .windowsCP1252, .isoLatin1] {
            if let value = String(data: data, encoding: encoding) {
                return value.replacingOccurrences(of: "\u{feff}", with: "")
            }
        }
        throw ImportError.encoding
    }

    static func clean(_ text: String) -> String {
        text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .sub(#"(\p{L})[-\u00ad][ \t]*\n[ \t]*(?=\p{Ll})"#, "$1")
            .replacingOccurrences(of: "\u{00ad}", with: "")
            .sub(#"[^\S\n]+"#, " ")
            .sub(#" *\n *"#, "\n")
            .sub(#"\n{3,}"#, "\n\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func pages(_ input: [String]) -> String {
        let pages = input.map { page in
            clean(page).components(separatedBy: "\n")
        }
        // Limit guesses to short margin lines repeated on most substantial pages.
        let substantial = pages.filter { $0.count >= 3 }
        func repeated(_ edges: [String]) -> Set<String> {
            let groups = Dictionary(grouping: edges, by: { $0 })
            return Set(groups.compactMap { line, matches in
                line.count < 90 && matches.count >= 3 && matches.count * 2 > substantial.count
                    ? line : nil
            })
        }
        let heads = repeated(substantial.compactMap(\.first))
        let tails = repeated(substantial.compactMap(\.last))
        return pages.map { lines in
            var body = lines[...]
            if lines.count >= 3 {
                if let first = body.first, heads.contains(first) { body = body.dropFirst() }
                if let last = body.last, tails.contains(last) { body = body.dropLast() }
            }
            if pages.count > 1 {
                if body.count > 1, let first = body.first, isPageNumber(first) { body = body.dropFirst() }
                if body.count > 1, let last = body.last, isPageNumber(last) { body = body.dropLast() }
            }
            return body.joined(separator: "\n")
        }.joined(separator: "\n\n")
    }

    private static func isPageNumber(_ line: String) -> Bool {
        (1...3).contains(line.count) && line.allSatisfy(\.isNumber)
    }

    static func markdown(_ text: String) -> String {
        text.sub(#"(?m)^[ \t]*(?:\x60{3,}|~{3,})[^\n]*"#, "")
            .sub(#"(?m)^[ \t]*(?:[-*_][ \t]*){3,}$"#, "")
            .sub(#"(?m)^[ \t]*(?:#{1,6}|>+|[-*+]|\d+[.)])[ \t]+"#, "")
            .sub(#"!?\[([^\]]*)\]\([^)]+\)"#, "$1")
            .sub(#"(\*{1,3}|_{1,3}|~~|\x60)([^\n]+?)\1"#, "$2")
    }

    static func sentences(_ text: String) -> [String] {
        let tokenizer = NLTokenizer(unit: .sentence)
        var result: [String] = []
        for paragraph in clean(text).components(separatedBy: "\n\n") {
            let line = paragraph.replacingOccurrences(of: "\n", with: " ")
            tokenizer.string = line
            for range in tokenizer.tokens(for: line.startIndex..<line.endIndex) {
                var rest = line[range].trimmingCharacters(in: .whitespaces)[...]
                // Bound utterances even for unpunctuated transcripts and long URLs.
                while !rest.isEmpty {
                    let prefix = rest.prefix(450)
                    let end = prefix.endIndex == rest.endIndex ? rest.endIndex
                        : prefix.lastIndex(of: " ") ?? prefix.endIndex
                    result.append(String(rest[..<end]))
                    rest = rest[end...].drop(while: \.isWhitespace)
                }
            }
        }
        return result
    }
}

extension String {
    func sub(_ pattern: String, _ replacement: String) -> String {
        replacingOccurrences(of: pattern, with: replacement, options: .regularExpression)
    }
}
