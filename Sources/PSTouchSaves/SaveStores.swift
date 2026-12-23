import Foundation
import CloudKit

// What another device last uploaded for one game.
public struct SaveManifest: Codable, Equatable {
    public var hash: String
    public var modified: Date
    public var device: String
    public var bytes: Int
}

protocol SaveStore {
    var name: String { get }
    func manifest(for slot: String) async throws -> SaveManifest?
    // Copies the archive into `destination` and returns its manifest, or nil when the store has nothing.
    func download(_ slot: String, to destination: URL) async throws -> SaveManifest?
    func upload(_ slot: String, archive: URL, manifest: SaveManifest) async throws
}

// MARK: - iCloud (CloudKit private database)

// Only builds signed by a team that owns the container can use CloudKit. A player who sideloads the IPA with
// their own Apple ID re-signs it without that entitlement, and touching CKContainer then raises an exception,
// so check the signing profile first and stay off CloudKit when it does not grant the container.
enum CloudAccess {
    static var container: String? {
        guard let id = Bundle.main.object(forInfoDictionaryKey: "PSTouchCloudKitContainer") as? String, !id.isEmpty else { return nil }
        #if targetEnvironment(simulator)
        return nil
        #else
        let bundle = Bundle.main.bundleURL
        let profile = [bundle.appendingPathComponent("embedded.mobileprovision"),
                       bundle.appendingPathComponent("Contents/embedded.provisionprofile")]
            .first { FileManager.default.fileExists(atPath: $0.path) }
        guard let profile else { return id }   // App Store and TestFlight builds carry no profile
        guard let data = try? Data(contentsOf: profile),
              let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex),
              let plist = try? PropertyListSerialization.propertyList(from: data[start.lowerBound..<end.upperBound], format: nil) as? [String: Any],
              let rights = plist["Entitlements"] as? [String: Any],
              let services = rights["com.apple.developer.icloud-services"] as? [String], services.contains("CloudKit"),
              let containers = rights["com.apple.developer.icloud-container-identifiers"] as? [String],
              containers.contains(id) else { return nil }
        return id
        #endif
    }
}

final class CloudStore: SaveStore {
    let name = "iCloud"
    private let db: CKDatabase
    init?(container: String?) {
        guard let container else { return nil }
        db = CKContainer(identifier: container).privateCloudDatabase
    }
    private func id(_ slot: String) -> CKRecord.ID { CKRecord.ID(recordName: "save." + slot) }

    private func record(_ slot: String, keys: [String]?) async throws -> CKRecord? {
        do {
            let found = try await db.records(for: [id(slot)], desiredKeys: keys)
            return try found[id(slot)]?.get()
        } catch let error as CKError where error.code == .unknownItem { return nil }
    }
    private static func manifest(_ r: CKRecord) -> SaveManifest? {
        guard let hash = r["hash"] as? String, let modified = r["modified"] as? Date else { return nil }
        return SaveManifest(hash: hash, modified: modified, device: r["device"] as? String ?? "another device",
                            bytes: (r["bytes"] as? Int) ?? 0)
    }
    func manifest(for slot: String) async throws -> SaveManifest? {
        try await record(slot, keys: ["hash", "modified", "device", "bytes"]).flatMap(Self.manifest)
    }
    func download(_ slot: String, to destination: URL) async throws -> SaveManifest? {
        guard let r = try await record(slot, keys: nil), let m = Self.manifest(r),
              let asset = r["archive"] as? CKAsset, let file = asset.fileURL else { return nil }
        try? FileManager.default.removeItem(at: destination)
        try FileManager.default.copyItem(at: file, to: destination)
        return m
    }
    func upload(_ slot: String, archive: URL, manifest m: SaveManifest) async throws {
        let r = try await record(slot, keys: []) ?? CKRecord(recordType: "SaveSlot", recordID: id(slot))
        r["archive"] = CKAsset(fileURL: archive)
        r["hash"] = m.hash; r["modified"] = m.modified; r["device"] = m.device; r["bytes"] = m.bytes
        _ = try await db.modifyRecords(saving: [r], deleting: [], savePolicy: .changedKeys)
    }
}

// MARK: - A folder the player picked in the Files app (iPhone, iPad, Mac)

// Works for every sideloaded build, free Apple IDs included: no entitlement, just a security-scoped
// bookmark. Picking a folder in iCloud Drive syncs it through iCloud; Google Drive, Dropbox or OneDrive work too.
final class FolderStore: SaveStore {
    let name: String
    private let folder: URL
    static let bookmarkKey = "RecompSaves.folderBookmark"  // old package name kept: players keep their picked folder

    init?(defaults: UserDefaults = .standard) {
        guard let bookmark = defaults.data(forKey: Self.bookmarkKey) else { return nil }
        var stale = false
        #if os(macOS)
        let scope: URL.BookmarkResolutionOptions = .withSecurityScope, freshScope: URL.BookmarkCreationOptions = .withSecurityScope
        #else
        let scope: URL.BookmarkResolutionOptions = [], freshScope: URL.BookmarkCreationOptions = []
        #endif
        guard let url = (try? URL(resolvingBookmarkData: bookmark, options: scope, relativeTo: nil, bookmarkDataIsStale: &stale))
                ?? (try? URL(resolvingBookmarkData: bookmark, options: [], relativeTo: nil, bookmarkDataIsStale: &stale)) else { return nil }
        if stale, url.startAccessingSecurityScopedResource() {
            defer { url.stopAccessingSecurityScopedResource() }
            if let fresh = (try? url.bookmarkData(options: freshScope)) ?? (try? url.bookmarkData()) { defaults.set(fresh, forKey: Self.bookmarkKey) }
        }
        folder = url; name = url.lastPathComponent
    }
    init(folder: URL) { self.folder = folder; name = folder.lastPathComponent }

    private func access<T>(_ work: () throws -> T) throws -> T {
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        return try work()
    }
    private func coordinated<T>(reading url: URL, _ work: (URL) throws -> T) throws -> T {
        var outer: NSError?; var result: Result<T, Error>?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &outer) { url in result = Result { try work(url) } }
        if let outer { throw outer }
        return try result!.get()
    }
    private func coordinated(writing url: URL, _ work: (URL) throws -> Void) throws {
        var outer: NSError?; var failure: Error?
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &outer) { url in
            do { try work(url) } catch { failure = error }
        }
        if let error = outer ?? failure { throw error }
    }
    private func files(_ slot: String) -> (URL, URL) {
        (folder.appendingPathComponent("\(slot).nfssave"), folder.appendingPathComponent("\(slot).json"))
    }

    func manifest(for slot: String) async throws -> SaveManifest? {
        let (_, json) = files(slot)
        return try access {
            guard FileManager.default.fileExists(atPath: json.path) ||
                  FileManager.default.fileExists(atPath: json.deletingLastPathComponent().appendingPathComponent(".\(json.lastPathComponent).icloud").path) else { return nil }
            return try coordinated(reading: json) { try JSONDecoder.saves.decode(SaveManifest.self, from: Data(contentsOf: $0)) }
        }
    }
    func download(_ slot: String, to destination: URL) async throws -> SaveManifest? {
        guard let m = try await manifest(for: slot) else { return nil }
        let (archive, _) = files(slot)
        try access {
            try coordinated(reading: archive) { url in
                try? FileManager.default.removeItem(at: destination)
                try FileManager.default.copyItem(at: url, to: destination)
            }
        }
        return m
    }
    func upload(_ slot: String, archive: URL, manifest m: SaveManifest) async throws {
        let (target, json) = files(slot)
        try access {
            try coordinated(writing: target) { url in
                try? FileManager.default.removeItem(at: url)
                try FileManager.default.copyItem(at: archive, to: url)
            }
            try coordinated(writing: json) { try JSONEncoder.saves.encode(m).write(to: $0, options: .atomic) }
        }
    }
}

extension JSONEncoder { static var saves: JSONEncoder { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = [.prettyPrinted, .sortedKeys]; return e } }
extension JSONDecoder { static var saves: JSONDecoder { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d } }
