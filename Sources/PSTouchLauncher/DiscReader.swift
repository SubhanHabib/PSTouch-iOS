import Foundation

/// Reads files straight out of a PS1 or PS2 disc image, without unpacking it.
/// Plain images hold 2048 bytes a sector; a .bin holds 2352, with the data after a header.
final class DiscReader {
    struct File { let sector: Int, size: Int }
    private let handle: FileHandle
    private let stride: Int, skip: Int
    private(set) var files: [String: File] = [:]

    init?(_ url: URL) {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        let head = (try? handle.read(upToCount: 16)) ?? Data()
        let raw = head.count == 16 && [UInt8](head.prefix(12)) == [0] + [UInt8](repeating: 0xff, count: 10) + [0]
        self.handle = handle
        stride = raw ? 2352 : 2048
        skip = raw ? (head[15] == 2 ? 24 : 16) : 0
        let volume = read(16, 2048)
        guard volume.count == 2048, volume[1..<6].elementsEqual("CD001".utf8) else { return nil }
        walk(File(sector: volume.int32(158), size: volume.int32(166)), "", 0)
    }
    deinit { try? handle.close() }

    /// Fewer bytes than asked for means the image ends early.
    func read(_ sector: Int, _ size: Int) -> [UInt8] {
        guard sector >= 0, size > 0, size <= 64 << 20 else { return [] }
        let count = (size + 2047) / 2048
        guard (try? handle.seek(toOffset: UInt64(sector) * UInt64(stride))) != nil,
              let data = try? handle.read(upToCount: count * stride) else { return [] }
        let bytes = [UInt8](data)
        guard stride != 2048 else { return Array(bytes.prefix(size)) }
        var out = [UInt8](); out.reserveCapacity(count * 2048)
        for i in 0..<count {
            let from = i * stride + skip
            guard from + 2048 <= bytes.count else { break }
            out += bytes[from..<from + 2048]
        }
        return Array(out.prefix(size))
    }
    func read(_ file: File) -> [UInt8] { read(file.sector, file.size) }

    private func walk(_ folder: File, _ path: String, _ depth: Int) {
        let list = read(folder.sector, min(folder.size, 1 << 20))
        var at = 0
        while at < list.count, files.count < 20_000 {
            let length = Int(list[at])
            guard length >= 34, at + length <= list.count else { at = (at / 2048 + 1) * 2048; continue }
            let letters = Int(list[at + 32])
            defer { at += length }
            guard letters > 1, 33 + letters <= length else { continue }     // 0 and 1 are this folder and its parent
            let name = path + String(decoding: list[at + 33..<at + 33 + letters], as: UTF8.self).split(separator: ";")[0].uppercased()
            let file = File(sector: list.int32(at + 2), size: list.int32(at + 10))
            if list[at + 25] & 2 == 0 { files[name] = file } else if depth < 8 { walk(file, name + "/", depth + 1) }
        }
    }
}

extension Array where Element == UInt8 {
    /// Little-endian numbers. Reading past the end gives 0, so a damaged file cannot crash the app.
    func int16(_ at: Int) -> Int { at >= 0 && at + 2 <= count ? Int(self[at]) | Int(self[at + 1]) << 8 : 0 }
    func int32(_ at: Int) -> Int { int16(at) | int16(at + 2) << 16 }
}
