import Foundation

enum EPUB {
    static func read(_ data: Data) throws -> (title: String, text: String) {
        var archive = try ZIPArchive(data)
        let container = try Metadata.parse(archive.read("META-INF/container.xml"))
        guard let path = container.package else { throw ImportError.invalidBook }
        let package = try resolve(path, relativeTo: "")
        let book = try Metadata.parse(archive.read(package))
        guard !book.spine.isEmpty else { throw ImportError.invalidBook }
        var protectedPaths = Set<String>()
        let encryption = "META-INF/encryption.xml"
        if archive.contains(encryption) {
            // EPUB can obfuscate only embedded fonts, which we never need to read.
            let metadata = try Metadata.parse(archive.read(encryption))
            for reference in metadata.cipherReferences {
                protectedPaths.insert(try resolve(reference, relativeTo: ""))
            }
        }
        var chapters: [String] = []
        for id in book.spine {
            try Task.checkCancellation()
            guard let item = book.manifest[id] else { throw ImportError.invalidBook }
            guard item.type == "application/xhtml+xml" || item.type == "text/html" else { continue }
            let name = try resolve(item.href, relativeTo: package)
            guard !protectedPaths.contains(name) else { throw ImportError.locked }
            let markup = try TextProcessing.decode(archive.read(name))
            chapters.append(HTML.read(markup, article: false).text)
        }
        return (book.title, chapters.joined(separator: "\n\n"))
    }

    static func resolve(_ href: String, relativeTo package: String) throws -> String {
        let raw = href.prefix(while: { $0 != "#" && $0 != "?" })
        guard let path = String(raw).removingPercentEncoding, !path.hasPrefix("/") else {
            throw ImportError.invalidBook
        }
        var parts = package.split(separator: "/").dropLast().map(String.init)
        for part in path.split(separator: "/") {
            if part == ".." {
                guard parts.popLast() != nil else { throw ImportError.invalidBook }
            } else if part != "." {
                parts.append(String(part))
            }
        }
        return parts.joined(separator: "/")
    }

    private final class Metadata: NSObject, XMLParserDelegate {
        var package: String?
        var manifest: [String: (href: String, type: String)] = [:]
        var spine: [String] = []
        var cipherReferences: [String] = []
        var title = ""
        private var inTitle = false

        static func parse(_ data: Data) throws -> Metadata {
            let result = Metadata()
            let parser = XMLParser(data: data)
            parser.shouldProcessNamespaces = true
            parser.shouldResolveExternalEntities = false
            parser.delegate = result
            guard parser.parse() else { throw ImportError.invalidBook }
            return result
        }

        func parser(_ parser: XMLParser, didStartElement elementName: String,
                    namespaceURI: String?, qualifiedName qName: String?,
                    attributes attrs: [String: String] = [:]) {
            switch elementName {
            case "rootfile" where package == nil:
                package = attrs["full-path"]
            case "item":
                if let id = attrs["id"], let href = attrs["href"] {
                    manifest[id] = (href, attrs["media-type"] ?? "application/xhtml+xml")
                }
            case "itemref":
                if let id = attrs["idref"], attrs["linear"] != "no" { spine.append(id) }
            case "CipherReference":
                if let uri = attrs["URI"] { cipherReferences.append(uri) }
            case "title" where title.isEmpty:
                inTitle = true
            default:
                break
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            if inTitle { title += string }
        }

        func parser(_ parser: XMLParser, didEndElement elementName: String,
                    namespaceURI: String?, qualifiedName qName: String?) {
            if elementName == "title" { inTitle = false }
        }
    }
}
