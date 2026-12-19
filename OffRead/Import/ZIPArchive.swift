import Compression
import Foundation

/// Single-disk ZIP32. Only extract entries requested by the EPUB spine, in memory.
struct ZIPArchive {
    private struct Entry {
        let offset: Int
        let method: Int
        let compressedSize: Int
        let size: Int
        let crc: Int
        let encrypted: Bool
    }

    private let data: Data
    private var entries: [String: Entry] = [:]
    private var remaining = 64 * 1024 * 1024

    init(_ bytes: Data) throws {
        data = Data(bytes)
        guard data.count >= 22 else { throw ImportError.invalidBook }
        let last = data.count - 22
        var end = last
        while end >= max(0, last - 65535) {
            if try data.u32(end) == 0x06054b50, try data.u16(end + 20) == last - end { break }
            end -= 1
        }
        guard end >= max(0, last - 65535), try data.u32(end + 4) == 0 else {
            throw ImportError.invalidBook
        }
        let count = try data.u16(end + 10)
        var index = try data.u32(end + 16)
        guard count < 65535, try data.u16(end + 8) == count,
              try index + data.u32(end + 12) == end else { throw ImportError.invalidBook }

        for _ in 0..<count {
            guard index + 46 <= end, try data.u32(index) == 0x02014b50 else {
                throw ImportError.invalidBook
            }
            let nameEnd = try index + 46 + data.u16(index + 28)
            let next = try nameEnd + data.u16(index + 30) + data.u16(index + 32)
            guard next <= end,
                  let name = String(data: data[(index + 46)..<nameEnd], encoding: .utf8),
                  entries[name] == nil else { throw ImportError.invalidBook }
            entries[name] = try Entry(
                offset: data.u32(index + 42), method: data.u16(index + 10),
                compressedSize: data.u32(index + 20), size: data.u32(index + 24),
                crc: data.u32(index + 16), encrypted: data.u16(index + 8) & 1 != 0
            )
            index = next
        }
        guard index == end else { throw ImportError.invalidBook }
    }

    func contains(_ name: String) -> Bool { entries[name] != nil }

    mutating func read(_ name: String) throws -> Data {
        guard let entry = entries[name] else { throw ImportError.invalidBook }
        guard !entry.encrypted else { throw ImportError.locked }
        guard entry.size <= remaining, entry.size <= 16 * 1024 * 1024 else {
            throw ImportError.tooLarge
        }
        let offset = entry.offset
        guard try data.u32(offset) == 0x04034b50,
              try data.u16(offset + 8) == entry.method else { throw ImportError.invalidBook }
        let nameEnd = try offset + 30 + data.u16(offset + 26)
        let start = try nameEnd + data.u16(offset + 28)
        let end = start + entry.compressedSize
        guard end <= data.count,
              String(data: data[(offset + 30)..<nameEnd], encoding: .utf8) == name else {
            throw ImportError.invalidBook
        }
        remaining -= entry.size
        let packed = data.subdata(in: start..<end)
        let result: Data
        switch entry.method {
        case 0:
            result = packed
        case 8:
            guard !packed.isEmpty else { throw ImportError.invalidBook }
            // COMPRESSION_ZLIB consumes raw DEFLATE. One spare byte detects overflow.
            var output = Data(count: entry.size + 1)
            let written = output.withUnsafeMutableBytes { (dst: UnsafeMutableRawBufferPointer) in
                packed.withUnsafeBytes { (src: UnsafeRawBufferPointer) in
                    compression_decode_buffer(
                        dst.bindMemory(to: UInt8.self).baseAddress!, dst.count,
                        src.bindMemory(to: UInt8.self).baseAddress!, src.count,
                        nil, COMPRESSION_ZLIB
                    )
                }
            }
            guard written == entry.size else { throw ImportError.invalidBook }
            output.count = written
            result = output
        default:
            throw ImportError.invalidBook
        }
        guard result.count == entry.size, Self.checksum(result) == entry.crc else {
            throw ImportError.invalidBook
        }
        return result
    }

    private static let table: [UInt32] = (0..<256).map { value in
        var crc = UInt32(value)
        for _ in 0..<8 {
            crc = (crc >> 1) ^ (crc & 1 == 0 ? 0 : 0xedb88320)
        }
        return crc
    }

    static func checksum(_ bytes: Data) -> Int {
        var crc = UInt32.max
        for byte in bytes {
            crc = table[Int((crc ^ UInt32(byte)) & 255)] ^ (crc >> 8)
        }
        return Int(~crc)
    }
}

private extension Data {
    func u16(_ offset: Int) throws -> Int {
        guard offset >= 0, offset + 2 <= count else { throw ImportError.invalidBook }
        return Int(self[offset]) | (Int(self[offset + 1]) << 8)
    }

    func u32(_ offset: Int) throws -> Int {
        try u16(offset) | (u16(offset + 2) << 16)
    }
}
