import Foundation
import CryptoKit
import AppleArchive
import System

// One game's saves (a folder: PS1 card folder, PS2 MemoryCards/<id>, PS3 hdd0 savedata) packed into a
// single LZFSE Apple Archive, plus a content hash so two devices can tell whether they hold the same saves.
enum SaveArchive {
    struct Failure: Error, CustomStringConvertible { let description: String }

    // SHA-256 over every regular file's relative path, size and bytes, in path order. Timestamps are left out
    // on purpose: copying a save to another device must not make it look different.
    // Never synced: lock files (they name a process on this device), hidden files, Finder litter.
    static func ignored(_ name: String) -> Bool { name.hasPrefix(".") || name.hasSuffix(".lock") || name == "Thumbs.db" }

    static func contentHash(of directory: URL) throws -> String {
        let fm = FileManager.default
        guard fm.fileExists(atPath: directory.path) else { return "" }
        var files: [(String, URL)] = []
        let root = directory.standardizedFileURL.path
        if let walk = fm.enumerator(at: directory, includingPropertiesForKeys: [.isRegularFileKey]) {
            for case let url as URL in walk where !ignored(url.lastPathComponent)
                && (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true {
                let path = url.standardizedFileURL.path
                files.append((String(path.dropFirst(root.count)), url))
            }
        }
        if files.isEmpty { return "" }
        var hash = SHA256()
        for (relative, url) in files.sorted(by: { $0.0 < $1.0 }) {
            let data = try Data(contentsOf: url, options: .mappedIfSafe)
            hash.update(data: Data(relative.utf8)); hash.update(data: Data([0]))
            withUnsafeBytes(of: UInt64(data.count).littleEndian) { hash.update(bufferPointer: $0) }
            hash.update(data: data)
        }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }

    static func pack(_ directory: URL, to archive: URL) throws {
        try? FileManager.default.removeItem(at: archive)
        guard let file = ArchiveByteStream.fileStream(path: FilePath(archive.path), mode: .writeOnly,
                                                      options: [.create, .truncate], permissions: FilePermissions(rawValue: 0o644)),
              let compress = ArchiveByteStream.compressionStream(using: .lzfse, writingTo: file),
              let encode = ArchiveStream.encodeStream(writingTo: compress),
              let keys = ArchiveHeader.FieldKeySet("TYP,PAT,LNK,DAT,MOD,MTM") else {
            throw Failure(description: "cannot open \(archive.lastPathComponent) for writing")
        }
        defer { try? encode.close(); try? compress.close(); try? file.close() }
        try encode.writeDirectoryContents(archiveFrom: FilePath(directory.path), keySet: keys) { message, path, _ in
            message == .searchExclude && ignored(path.lastComponent?.string ?? "") ? .skip : .ok
        }
    }

    // Unpacks next to the destination first, then swaps it in, keeping the replaced saves as a backup
    // (the newest 3 per game), so a bad copy never leaves the player with nothing.
    static func restore(_ archive: URL, into directory: URL) throws {
        let fm = FileManager.default
        let parent = directory.deletingLastPathComponent()
        try fm.createDirectory(at: parent, withIntermediateDirectories: true)
        let staging = parent.appendingPathComponent(".\(directory.lastPathComponent).incoming")
        try? fm.removeItem(at: staging)
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        do {
            guard let file = ArchiveByteStream.fileStream(path: FilePath(archive.path), mode: .readOnly,
                                                          options: [], permissions: FilePermissions(rawValue: 0o644)),
                  let decompress = ArchiveByteStream.decompressionStream(readingFrom: file),
                  let decode = ArchiveStream.decodeStream(readingFrom: decompress),
                  let extract = ArchiveStream.extractStream(extractingTo: FilePath(staging.path),
                                                            flags: [.ignoreOperationNotPermitted]) else {
                throw Failure(description: "cannot open \(archive.lastPathComponent)")
            }
            defer { try? extract.close(); try? decode.close(); try? decompress.close(); try? file.close() }
            _ = try ArchiveStream.process(readingFrom: decode, writingTo: extract)
        } catch { try? fm.removeItem(at: staging); throw error }

        if fm.fileExists(atPath: directory.path) {
            // Lock files belong to this device: carry them over so a restore never drops a live one.
            let root = directory.standardizedFileURL.path
            if let walk = fm.enumerator(at: directory, includingPropertiesForKeys: [.isRegularFileKey]) {
                for case let url as URL in walk where url.lastPathComponent.hasSuffix(".lock") {
                    let target = staging.appendingPathComponent(String(url.standardizedFileURL.path.dropFirst(root.count)))
                    try? fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                    if !fm.fileExists(atPath: target.path) { try? fm.copyItem(at: url, to: target) }
                }
            }
            let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
            let backups = parent.appendingPathComponent("Save backups/\(directory.lastPathComponent)")
            try fm.createDirectory(at: backups, withIntermediateDirectories: true)
            try fm.moveItem(at: directory, to: backups.appendingPathComponent(stamp))
            let old = (try? fm.contentsOfDirectory(at: backups, includingPropertiesForKeys: nil)) ?? []
            for url in old.sorted(by: { $0.lastPathComponent > $1.lastPathComponent }).dropFirst(3) { try? fm.removeItem(at: url) }
        }
        try fm.moveItem(at: staging, to: directory)
    }
}
