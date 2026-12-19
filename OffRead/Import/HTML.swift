import Foundation

enum HTML {
    // Extract text without loading scripts, stylesheets, images or embedded frames.
    static func read(_ html: String, article: Bool) -> (title: String, text: String) {
        let stripped = html.sub(#"(?s)<!--.*?-->"#, "")
            .sub(#"(?is)<(script|style|noscript|svg|iframe|template)\b[^>]*>.*?</\1\s*>"#, "")
        let title = capture("title", in: stripped) ?? capture("h1", in: stripped) ?? ""
        var body = capture("body", in: stripped) ?? stripped.sub(#"(?is)<head\b[^>]*>.*?</head>"#, "")
        if article {
            body = capture("article", in: body) ?? capture("main", in: body) ?? body
            body = body.sub(#"(?is)<(aside|nav|footer|form)\b[^>]*>.*?</\1\s*>"#, "")
        }
        return (TextProcessing.clean(plain(title)), TextProcessing.clean(plain(body)))
    }

    private static func capture(_ tag: String, in text: String) -> String? {
        let pattern = "(?is)<\(tag)\\b[^>]*>(.*?)</\(tag)\\s*>"
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[range])
    }

    private static func plain(_ markup: String) -> String {
        let text = markup.sub(#"\s+"#, " ")
            .sub(#"(?i)</?(?:p|div|section|article|h[1-6]|li|blockquote|br|tr|hr|pre)\b[^>]*>"#, "\n\n")
            .sub(#"<[!/?a-zA-Z][^>]*>"#, "")
        let names = [
            "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ",
            "ndash": "–", "mdash": "—", "hellip": "…", "lsquo": "‘", "rsquo": "’",
            "ldquo": "“", "rdquo": "”", "shy": "", "copy": "©", "bull": "•",
            "eacute": "é", "uuml": "ü", "ouml": "ö", "auml": "ä", "thinsp": " "
        ]
        guard let regex = try? NSRegularExpression(pattern: #"&(#(?:[xX][\da-fA-F]+|\d+)|[a-zA-Z]+);"#)
        else { return text }
        var output = ""
        var start = text.startIndex
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let range = Range(match.range, in: text),
                  let key = Range(match.range(at: 1), in: text) else { continue }
            let token = String(text[key])
            output += text[start..<range.lowerBound]
            if token.hasPrefix("#") {
                let hex = token.lowercased().hasPrefix("#x")
                if let number = UInt32(token.dropFirst(hex ? 2 : 1), radix: hex ? 16 : 10),
                   let scalar = UnicodeScalar(number) {
                    output.unicodeScalars.append(scalar)
                }
            } else {
                output += names[token] ?? String(text[range])
            }
            start = range.upperBound
        }
        output += text[start...]
        return output
    }
}
