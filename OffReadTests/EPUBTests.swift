import Foundation
import Testing
@testable import OffRead

struct EPUBTests {
    @Test func storedAndDeflatedEntries() throws {
        let plain = Data("Hello, world!".utf8)
        // Raw DEFLATE fixture with CRC-32 0xebe6c6e6.
        let packed = Data([243, 72, 205, 201, 201, 215, 81, 40, 207, 47, 202, 73, 81, 4, 0])
        #expect(ZIPArchive.checksum(plain) == 0xebe6c6e6)
        let archive = makeZIP([("plain", plain, nil), ("packed", plain, packed)])
        var zip = try ZIPArchive(archive)
        let stored = try zip.read("plain")
        let inflated = try zip.read("packed")
        #expect(stored == plain)
        #expect(inflated == plain)
        #expect(throws: ImportError.self) { try zip.read("missing") }
    }

    @Test func corruptAndTruncatedEntries() throws {
        let archive = makeZIP([("a", Data("text".utf8), nil)])
        var damaged = archive
        damaged[31] ^= 1
        var zip = try ZIPArchive(damaged)
        #expect(throws: ImportError.self) { try zip.read("a") }
        for length in [0, 21, archive.count - 1] {
            #expect(throws: ImportError.self) { try ZIPArchive(archive.prefix(length)) }
        }
    }

    @Test func relativePaths() throws {
        let path = try EPUB.resolve("../Text/One%20Two.xhtml#section", relativeTo: "OPS/meta/book.opf")
        #expect(path == "OPS/Text/One Two.xhtml")
        #expect(throws: ImportError.self) { try EPUB.resolve("../../outside", relativeTo: "OPS/a.opf") }
    }

    @Test func spineOrderAndNamespaces() throws {
        let container = """
        <container xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
          <rootfiles><rootfile full-path="OPS/package.opf"/></rootfiles>
        </container>
        """
        let package = """
        <package xmlns="http://www.idpf.org/2007/opf" xmlns:dc="http://purl.org/dc/elements/1.1/">
          <metadata><dc:title>Off &amp; Away</dc:title></metadata>
          <manifest>
            <item id="b" href="b.xhtml" media-type="application/xhtml+xml"/>
            <item id="a" href="a%20one.xhtml" media-type="application/xhtml+xml"/>
          </manifest>
          <spine><itemref idref="a"/><itemref idref="b"/><itemref idref="a" linear="no"/></spine>
        </package>
        """
        let entries: [(String, Data, Data?)] = [
            ("META-INF/container.xml", Data(container.utf8), nil),
            ("OPS/package.opf", Data(package.utf8), nil),
            ("OPS/b.xhtml", Data("<body><p>Second.</p></body>".utf8), nil),
            ("OPS/a one.xhtml", Data("<body><p>First.</p></body>".utf8), nil)
        ]
        let book = try EPUB.read(makeZIP(entries))
        #expect(book.title == "Off & Away")
        #expect(book.text == "First.\n\nSecond.")

        func protectedBook(_ path: String) -> Data {
            let xml = "<encryption><CipherReference URI=\"\(path)\"/></encryption>"
            return makeZIP(entries + [("META-INF/encryption.xml", Data(xml.utf8), nil)])
        }
        let withFonts = try EPUB.read(protectedBook("OPS/typeface.otf"))
        #expect(withFonts.text == book.text)
        #expect(throws: ImportError.self) { try EPUB.read(protectedBook("OPS/a%20one.xhtml")) }
    }

    // Build small ZIP32 fixtures without a bundled archive or a test dependency.
    private func makeZIP(_ entries: [(String, Data, Data?)]) -> Data {
        var files = Data()
        var directory = Data()
        for (path, plain, packed) in entries {
            let name = Data(path.utf8)
            let payload = packed ?? plain
            let offset = files.count
            var common = Data()
            common.word(20)
            common.word(0)
            common.word(packed == nil ? 0 : 8)
            common.long(0)
            common.long(ZIPArchive.checksum(plain))
            common.long(payload.count)
            common.long(plain.count)
            common.word(name.count)
            common.word(0)
            files.long(0x04034b50)
            files.append(common)
            files.append(name)
            files.append(payload)
            directory.long(0x02014b50)
            directory.word(20)
            directory.append(common)
            directory.append(Data(repeating: 0, count: 10))
            directory.long(offset)
            directory.append(name)
        }
        let start = files.count
        files.append(directory)
        files.long(0x06054b50)
        files.long(0)
        files.word(entries.count)
        files.word(entries.count)
        files.long(directory.count)
        files.long(start)
        files.word(0)
        return files
    }
}

private extension Data {
    mutating func word(_ value: Int) {
        append(UInt8(truncatingIfNeeded: value))
        append(UInt8(truncatingIfNeeded: value >> 8))
    }

    mutating func long(_ value: Int) {
        word(value)
        word(value >> 16)
    }
}
