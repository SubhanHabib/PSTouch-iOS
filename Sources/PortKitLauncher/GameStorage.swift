import Foundation
import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// One game's files on this device, for the launcher's "Storage" rows.
///
/// `folders` are removed when the player deletes the game. Paths in `keep` (inside those
/// folders) survive the delete, so a game's saves stay when its disc data goes.
/// A host should also list folders the current build can no longer play (`playable: false`):
/// a build that drops a title must not leave its gigabytes hidden on the device.
public struct StoredGame: Identifiable, Sendable {
    public let id: String
    public let title: String
    public let folders: [URL]
    public let keep: [URL]
    public let playable: Bool
    /// The game's saves survive the delete (in `keep`, or stored outside `folders`).
    public let savesKept: Bool

    public init(id: String, title: String, folders: [URL], keep: [URL] = [], playable: Bool = true, savesKept: Bool? = nil) {
        self.id = id
        self.title = title
        self.folders = folders
        self.keep = keep
        self.playable = playable
        self.savesKept = savesKept ?? !keep.isEmpty
    }
}

/// The file work behind the Storage rows, with no UI, so tests and tools can call it.
public enum GameFiles {
    /// Bytes on disk (allocated size) under `urls`. Missing items count as 0.
    public static func size(_ urls: [URL]) -> Int64 {
        let keys: [URLResourceKey] = [.totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .isRegularFileKey]
        var total: Int64 = 0
        let fm = FileManager.default
        for url in urls {
            var directory: ObjCBool = false
            guard fm.fileExists(atPath: url.path, isDirectory: &directory) else { continue }
            if !directory.boolValue {
                total += bytes(url, keys)
                continue
            }
            guard let walk = fm.enumerator(at: url, includingPropertiesForKeys: keys, options: [],
                                           errorHandler: { _, _ in true }) else { continue }
            for case let item as URL in walk { total += bytes(item, keys) }
        }
        return total
    }

    private static func bytes(_ url: URL, _ keys: [URLResourceKey]) -> Int64 {
        guard let values = try? url.resourceValues(forKeys: Set(keys)), values.isRegularFile == true else { return 0 }
        return Int64(values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? 0)
    }

    /// Removes `folders`, except the items in `keep` (and the folders that lead to them).
    public static func remove(_ folders: [URL], keeping keep: [URL] = []) throws {
        let kept = keep.map { $0.standardizedFileURL.path }
        for folder in folders { try remove(folder, kept) }
    }

    // Paths are compared as given (not through symlinks): a link is removed, never what it points at.
    private static func remove(_ url: URL, _ kept: [String]) throws {
        let fm = FileManager.default
        let path = url.standardizedFileURL.path
        guard let type = try? fm.attributesOfItem(atPath: path)[.type] as? FileAttributeType else { return }
        if kept.contains(path) { return }
        guard type == .typeDirectory, kept.contains(where: { $0.hasPrefix(path + "/") }) else {
            try fm.removeItem(atPath: path)
            return
        }
        for child in try fm.contentsOfDirectory(atPath: path) {
            try remove(URL(fileURLWithPath: path).appendingPathComponent(child), kept)
        }
    }

    /// "12.3 GB", in the system's file-size style.
    public static func text(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    /// Space left for new games on the volume that holds `url`.
    public static func free(at url: URL) -> Int64? {
        #if os(tvOS)
        guard let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityKey]),
              let free = values.volumeAvailableCapacity else { return nil }
        return Int64(free)
        #else
        guard let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]) else { return nil }
        return values.volumeAvailableCapacityForImportantUsage
        #endif
    }
}

/// "Storage" rows in the launcher: every game on the device, its size, and a Delete button
/// that asks first. Shared by the PS1, PS2 and PS3 apps.
///
/// ```swift
/// @ObservedObject private var storage = GameStorage.shared   // redraws when sizes arrive
/// rows += storage.rows(for: games, freeSpaceAt: libraryRoot) { _ in library.refresh() }
/// ```
@MainActor
public final class GameStorage: ObservableObject {
    public static let shared = GameStorage()
    /// Called after a size arrives or a delete ends (for hosts that do not observe the object).
    public var changed: (() -> Void)?

    private var sizes: [String: Int64] = [:]
    private var measuring = Set<String>()
    private var deleting = Set<String>()
    private var games: [String: StoredGame] = [:]
    private var deleted: ((StoredGame) -> Void)?
    private var freeSpace: (url: URL, bytes: Int64?)?

    public static let group = "Storage"
    public static let rowPrefix = "storage:"

    private init() {}

    private func key(_ game: StoredGame) -> String { game.folders.map(\.path).joined(separator: "|") }

    /// One row per game (largest first once sizes are known), then free space.
    /// `deleted` runs on the main thread after a game's files are gone: reload the library there.
    public func rows(for list: [StoredGame], freeSpaceAt root: URL? = nil,
                     deleted: @escaping (StoredGame) -> Void) -> [LauncherItem] {
        self.deleted = deleted
        games = Dictionary(list.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for game in list { measure(game) }
        if let root { measureFree(root) }
        let ordered = list.sorted { (sizes[key($0)] ?? 0) > (sizes[key($1)] ?? 0) }
        var rows = ordered.map { game -> LauncherItem in
            let id = Self.rowPrefix + game.id
            return LauncherItem(id, "Delete " + game.title, detail: detail(game), icon: "trash",
                                group: Self.group) { [weak self] in self?.confirmDelete(id) }
        }
        if rows.isEmpty {
            rows.append(LauncherItem(Self.rowPrefix + "none", "No games on this device", detail: "Imported games show here with their size.",
                                     icon: "internaldrive", group: Self.group))
        }
        if let free = freeSpace?.bytes {
            rows.append(LauncherItem(Self.rowPrefix + "free", "Free space", detail: GameFiles.text(free) + " left on this device",
                                     icon: "internaldrive", group: Self.group))
        }
        return rows
    }

    private func detail(_ game: StoredGame) -> String {
        let k = key(game)
        var parts: [String] = []
        if deleting.contains(game.id) { parts.append("Deleting…") }
        else if let size = sizes[k] { parts.append(GameFiles.text(size)) }
        else { parts.append("Checking size…") }
        if !game.playable { parts.append("Not playable in this version") }
        if game.savesKept { parts.append("Saves are kept") }
        return parts.joined(separator: " · ")
    }

    private func measure(_ game: StoredGame) {
        let k = key(game)
        guard sizes[k] == nil, measuring.insert(k).inserted else { return }
        let folders = game.folders
        DispatchQueue.global(qos: .utility).async {
            let bytes = GameFiles.size(folders)
            DispatchQueue.main.async {
                self.measuring.remove(k)
                self.sizes[k] = bytes
                self.notify()
            }
        }
    }

    private func measureFree(_ root: URL) {
        if freeSpace?.url == root, freeSpace?.bytes != nil { return }
        freeSpace = (root, nil)
        DispatchQueue.global(qos: .utility).async {
            let bytes = GameFiles.free(at: root)
            DispatchQueue.main.async {
                self.freeSpace = (root, bytes)
                self.notify()
            }
        }
    }

    private func notify() {
        objectWillChange.send()
        changed?()
    }

    /// Forget cached sizes (call after an import changes a game's folder).
    public func refresh() {
        sizes.removeAll()
        freeSpace = nil
        notify()
    }

    /// Handles a row id from `rows(for:)`. Returns false for ids that are not Storage rows.
    @discardableResult
    public func handle(_ rowID: String) -> Bool {
        guard rowID.hasPrefix(Self.rowPrefix) else { return false }
        confirmDelete(rowID)
        return true
    }

    private func confirmDelete(_ rowID: String) {
        guard let game = games[String(rowID.dropFirst(Self.rowPrefix.count))], !deleting.contains(game.id) else { return }
        let size = sizes[key(game)].map { GameFiles.text($0) }
        var message = size.map { "This frees \($0)." } ?? "This removes the game's files."
        message += !game.savesKept ? " You can import the disc again later." : " Your saves stay. You can import the disc again later."
        Self.ask(title: "Delete \(game.title)?", message: message, confirm: "Delete") { [weak self] yes in
            if yes { self?.delete(game) }
        }
    }

    private func delete(_ game: StoredGame) {
        deleting.insert(game.id)
        notify()
        let folders = game.folders, keep = game.keep
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try GameFiles.remove(folders, keeping: keep) }
            DispatchQueue.main.async {
                self.deleting.remove(game.id)
                self.sizes[self.key(game)] = nil
                self.freeSpace = nil
                if case .failure(let error) = result {
                    Self.ask(title: "Could not delete \(game.title)", message: error.localizedDescription, confirm: nil) { _ in }
                }
                self.deleted?(game)
                self.notify()
            }
        }
    }

    /// A system alert over whatever is on screen. `confirm` nil shows only OK.
    private static func ask(title: String, message: String, confirm: String?, answer: @escaping (Bool) -> Void) {
        #if canImport(UIKit)
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        if let confirm {
            alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in answer(false) })
            alert.addAction(UIAlertAction(title: confirm, style: .destructive) { _ in answer(true) })
        } else {
            alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in answer(false) })
        }
        guard let top = topController() else { answer(false); return }
        top.present(alert, animated: true)
        #elseif canImport(AppKit)
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        if let confirm {
            alert.alertStyle = .warning
            let button = alert.addButton(withTitle: confirm)
            button.hasDestructiveAction = true
            alert.addButton(withTitle: "Cancel")
        }
        if let window = NSApp.keyWindow ?? NSApp.mainWindow {
            alert.beginSheetModal(for: window) { answer(confirm != nil && $0 == .alertFirstButtonReturn) }
        } else {
            answer(confirm != nil && alert.runModal() == .alertFirstButtonReturn)
        }
        #endif
    }

    #if canImport(UIKit)
    private static func topController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let windows = scenes.flatMap(\.windows)
        var top = (windows.first(where: \.isKeyWindow) ?? windows.first)?.rootViewController
        while let next = top?.presentedViewController, !next.isBeingDismissed { top = next }
        return top
    }
    #endif
}

// The Objective-C++ PS3 port uses the same rows through this C ABI (see PortKitLauncher.h).
// Each game is a dictionary: id, title, folders (paths), keep (paths, optional), playable and savesKept (optional NSNumber BOOLs).
@MainActor @_cdecl("RGPStorageRows")
public func storageRows(_ list: NSArray, _ freeSpaceRoot: NSString?) -> NSArray {
    let games = list.compactMap { $0 as? NSDictionary }.compactMap { entry -> StoredGame? in
        guard let id = entry["id"] as? String, let title = entry["title"] as? String else { return nil }
        let paths = { (key: String) in (entry[key] as? [String] ?? []).map { URL(fileURLWithPath: $0) } }
        return StoredGame(id: id, title: title, folders: paths("folders"), keep: paths("keep"),
                          playable: (entry["playable"] as? NSNumber)?.boolValue ?? true,
                          savesKept: (entry["savesKept"] as? NSNumber)?.boolValue)
    }
    let root = freeSpaceRoot.map { URL(fileURLWithPath: $0 as String, isDirectory: true) }
    let rows = GameStorage.shared.rows(for: games, freeSpaceAt: root) { _ in GameStorage.shared.changed?() }
    return rows.map { item -> NSDictionary in
        ["id": item.id, "title": item.title, "detail": item.detail, "group": item.group, "icon": item.icon,
         "enabled": item.action != nil]
    } as NSArray
}

/// Runs a Storage row (asks, then deletes). Returns false for other ids.
@MainActor @_cdecl("RGPStorageHandle")
public func storageHandle(_ rowID: NSString) -> Bool {
    GameStorage.shared.handle(rowID as String)
}

/// `changed` runs on the main thread when a size arrives or a delete ends: rebuild the rows then.
@MainActor @_cdecl("RGPStorageSetObserver")
public func storageSetObserver(_ changed: (@convention(block) () -> Void)?) {
    GameStorage.shared.changed = changed
}
