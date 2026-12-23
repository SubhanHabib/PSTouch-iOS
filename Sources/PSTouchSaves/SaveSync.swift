import Foundation
#if canImport(UIKit)
import UIKit
#endif

// Cross-device saves for the NFS ports. Before a game starts, `prepare` brings in newer saves from another
// device; while it runs and when it stops, `push` sends this device's saves out. Saves go to every store this
// build can use: iCloud (CloudKit) when the build is signed for it, and a folder the player picked in the
// Files app (iCloud Drive or any other provider) on iPhone, iPad and Mac.
//
// Resuming means "from the last in-game save": the game's own save files move, not a snapshot of memory.

@objc public enum PSTouchSaveSyncKind: Int {
    case upToDate, uploaded, restored, conflict, offline, off, failed
}

@objc public final class PSTouchSaveSyncResult: NSObject {
    @objc public let kind: PSTouchSaveSyncKind
    @objc public let message: String
    @objc public let otherDevice: String?
    @objc public let otherDate: Date?
    @objc public let localDate: Date?
    init(_ kind: PSTouchSaveSyncKind, _ message: String, otherDevice: String? = nil, otherDate: Date? = nil, localDate: Date? = nil) {
        self.kind = kind; self.message = message; self.otherDevice = otherDevice; self.otherDate = otherDate; self.localDate = localDate
    }
}

@objc public final class PSTouchSaveSync: NSObject {
    @objc public static let shared = PSTouchSaveSync()

    private let defaults: UserDefaults
    private let worker = Worker()
    private var timers: [String: Timer] = [:]
    private var watched: [String: URL] = [:]
    private var backgroundObserver: NSObjectProtocol?
    var storesOverride: [SaveStore]?   // tests

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    // MARK: Settings the launcher shows

    @objc public var cloudAvailable: Bool { CloudAccess.container != nil }
    @objc public var folderName: String? { FolderStore(defaults: defaults)?.name }
    @objc public var isOn: Bool { !stores().isEmpty }

    // Remembers a folder the player picked (UIDocumentPickerViewController with UTType.folder, asCopy: false).
    @objc public func useFolder(_ url: URL) throws {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        #if os(macOS)
        let data = try (try? url.bookmarkData(options: .withSecurityScope)) ?? url.bookmarkData()  // plain when not sandboxed
        #else
        let data = try url.bookmarkData()
        #endif
        defaults.set(data, forKey: FolderStore.bookmarkKey)
    }
    @objc public func forgetFolder() { defaults.removeObject(forKey: FolderStore.bookmarkKey) }

    func stores() -> [SaveStore] {
        if let storesOverride { return storesOverride }
        // Maintainer test: RECOMP_SAVE_TEST_FOLDER=<name> syncs with Documents/<name> instead of the picked folder.
        if let name = ProcessInfo.processInfo.environment["RECOMP_SAVE_TEST_FOLDER"], !name.isEmpty,
           let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
            let folder = docs.appendingPathComponent(name)
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            return [FolderStore(folder: folder)]
        }
        let all: [SaveStore?] = [CloudStore(container: CloudAccess.container), FolderStore(defaults: defaults)]
        return all.compactMap { $0 }
    }

    // MARK: Before a game starts

    // Call before the game opens its saves. Never while it is running: a restore replaces the folder.
    @objc public func prepare(slot: String, directory: URL, completion: @escaping (PSTouchSaveSyncResult) -> Void) {
        let stores = stores()
        Task {
            let result = await worker.run { await self.reconcile(slot, directory, stores, keepThisDevice: nil) }
            await MainActor.run { completion(result) }
        }
    }

    // After a conflict: the player chose which device's saves to keep. The other copy stays in "Save backups".
    @objc public func resolve(slot: String, directory: URL, keepThisDevice: Bool, completion: @escaping (PSTouchSaveSyncResult) -> Void) {
        let stores = stores()
        Task {
            let result = await worker.run { await self.reconcile(slot, directory, stores, keepThisDevice: keepThisDevice) }
            await MainActor.run { completion(result) }
        }
    }

    // MARK: While and after a game runs

    // Sends this device's saves out if they changed since the last sync. Cheap when nothing changed (one hash).
    @objc public func push(slot: String, directory: URL) { push(slot: slot, directory: directory, settled: 0) }

    // `settled`: skip this round if a save file changed in the last N seconds (the game may be mid-write).
    func push(slot: String, directory: URL, settled: TimeInterval) {
        let stores = stores()
        guard !stores.isEmpty else { return }
        #if canImport(UIKit) && !os(watchOS)
        var task = UIBackgroundTaskIdentifier.invalid
        task = UIApplication.shared.beginBackgroundTask(withName: "save sync") { UIApplication.shared.endBackgroundTask(task) }
        #endif
        Task {
            _ = await pushNow(slot: slot, directory: directory, settled: settled, stores: stores)
            #if canImport(UIKit) && !os(watchOS)
            await MainActor.run { UIApplication.shared.endBackgroundTask(task) }
            #endif
        }
    }

    func pushNow(slot: String, directory: URL, settled: TimeInterval = 0, stores: [SaveStore]? = nil) async -> PSTouchSaveSyncResult {
        let stores = stores ?? self.stores()
        return await worker.run {
            if settled > 0, let last = self.latestChange(in: directory), Date().timeIntervalSince(last) < settled {
                return PSTouchSaveSyncResult(.upToDate, "Saves still being written")
            }
            let r = await self.upload(slot, directory, stores, onlyIfChanged: true)
            if r.kind != .upToDate { NSLog("PSTouchSaves %@: %@", slot, r.message) }
            return r
        }
    }

    // Pushes every `seconds` while a game runs, so a crash or a dead battery loses little.
    @objc public func watch(slot: String, directory: URL, every seconds: TimeInterval = 90) {
        DispatchQueue.main.async { [self] in
            timers[slot]?.invalidate()
            timers[slot] = Timer.scheduledTimer(withTimeInterval: seconds, repeats: true) { [weak self] _ in
                self?.push(slot: slot, directory: directory, settled: 5)
            }
            watched[slot] = directory
            #if canImport(UIKit)
            if backgroundObserver == nil {
                backgroundObserver = NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
                    guard let self else { return }
                    for (slot, directory) in self.watched { self.push(slot: slot, directory: directory, settled: 2) }
                }
            }
            #endif
        }
    }
    @objc public func stopWatching(slot: String, directory: URL) {
        DispatchQueue.main.async { self.timers.removeValue(forKey: slot)?.invalidate(); self.watched.removeValue(forKey: slot) }
        push(slot: slot, directory: directory)
    }

    // MARK: The work

    private func syncedKey(_ slot: String) -> String { "RecompSaves.synced.\(slot)" }  // old name kept: no false "which saves?" prompts

    static var deviceName: String {
        #if canImport(UIKit)
        return UIDevice.current.model
        #else
        return Host.current().localizedName ?? "Mac"
        #endif
    }

    private func upload(_ slot: String, _ directory: URL, _ stores: [SaveStore], onlyIfChanged: Bool) async -> PSTouchSaveSyncResult {
        do {
            let hash = try SaveArchive.contentHash(of: directory)
            if hash.isEmpty { return PSTouchSaveSyncResult(.upToDate, "No saves yet") }
            if onlyIfChanged {
                let base = defaults.string(forKey: syncedKey(slot))
                if base == hash { return PSTouchSaveSyncResult(.upToDate, "Saves already synced") }
                // Another device saved since this one last synced (this game started offline, say): never write
                // over its saves from inside a game. The next start finds both changed and asks the player.
                for store in stores {
                    let found: SaveManifest?
                    do { found = try await withTimeout(10) { try await store.manifest(for: slot) } } catch { continue }
                    guard let other = found, other.hash != base, other.hash != hash else { continue }
                    return PSTouchSaveSyncResult(.conflict, "Saves not sent: \(other.device) has newer saves. You'll be asked which to keep next time.",
                                                otherDevice: other.device, otherDate: other.modified)
                }
            }
            let archive = FileManager.default.temporaryDirectory.appendingPathComponent("\(slot)-\(UUID().uuidString).nfssave")
            defer { try? FileManager.default.removeItem(at: archive) }
            try SaveArchive.pack(directory, to: archive)
            let bytes = (try? archive.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            let manifest = SaveManifest(hash: hash, modified: Date(), device: Self.deviceName, bytes: bytes)
            var sent: [String] = [], failed: [String] = []
            for store in stores {
                do { try await withTimeout(60) { try await store.upload(slot, archive: archive, manifest: manifest) }; sent.append(store.name) }
                catch { failed.append("\(store.name): \(error.localizedDescription)") }
            }
            if sent.isEmpty { return PSTouchSaveSyncResult(.offline, "Saves not sent. " + failed.joined(separator: "; ")) }
            defaults.set(hash, forKey: syncedKey(slot))
            return PSTouchSaveSyncResult(.uploaded, "Saves sent to " + sent.joined(separator: " and "))
        } catch {
            return PSTouchSaveSyncResult(.failed, "Saves not sent: \(error.localizedDescription)")
        }
    }

    private func reconcile(_ slot: String, _ directory: URL, _ stores: [SaveStore], keepThisDevice: Bool?) async -> PSTouchSaveSyncResult {
        if stores.isEmpty { return PSTouchSaveSyncResult(.off, "Save sync is off") }
        let local: String
        do { local = try SaveArchive.contentHash(of: directory) }
        catch { return PSTouchSaveSyncResult(.failed, "Cannot read this device's saves: \(error.localizedDescription)") }
        let base = defaults.string(forKey: syncedKey(slot))

        // The newest copy any store holds. Stores that cannot be reached are skipped, not fatal.
        var newest: (SaveStore, SaveManifest)?, reached = 0
        for store in stores {
            let found: SaveManifest?
            do { found = try await withTimeout(10, { try await store.manifest(for: slot) }) } catch { continue }
            reached += 1
            guard let m = found else { continue }
            if newest == nil || m.modified > newest!.1.modified { newest = (store, m) }
        }
        if reached == 0 { return PSTouchSaveSyncResult(.offline, "Could not reach iCloud or the save folder; playing with this device's saves") }

        guard let (store, remote) = newest else {
            return local.isEmpty ? PSTouchSaveSyncResult(.upToDate, "No saves yet") : await upload(slot, directory, stores, onlyIfChanged: false)
        }
        if remote.hash == local {
            defaults.set(local, forKey: syncedKey(slot))
            return PSTouchSaveSyncResult(.upToDate, "Saves match \(remote.device)")
        }
        let localChanged = !local.isEmpty && local != base
        let remoteChanged = remote.hash != base
        let takeRemote: Bool
        switch (keepThisDevice, localChanged, remoteChanged) {
        case (.some(let keep), _, _): takeRemote = !keep
        case (nil, false, _): takeRemote = true                 // nothing new here
        case (nil, true, false): takeRemote = false             // only this device moved on
        case (nil, true, true):
            return PSTouchSaveSyncResult(.conflict, "Both this device and \(remote.device) have new saves",
                                        otherDevice: remote.device, otherDate: remote.modified, localDate: latestChange(in: directory))
        }
        if !takeRemote { return await upload(slot, directory, stores, onlyIfChanged: false) }

        let archive = FileManager.default.temporaryDirectory.appendingPathComponent("\(slot)-in-\(UUID().uuidString).nfssave")
        defer { try? FileManager.default.removeItem(at: archive) }
        do {
            guard let got = try await withTimeout(120, { try await store.download(slot, to: archive) }) else {
                return PSTouchSaveSyncResult(.failed, "\(store.name) lost the saves while downloading")
            }
            try SaveArchive.restore(archive, into: directory)
            let now = try SaveArchive.contentHash(of: directory)
            guard now == got.hash else { return PSTouchSaveSyncResult(.failed, "Downloaded saves did not match; kept a backup") }
            defaults.set(now, forKey: syncedKey(slot))
            // Bring the other stores level, so iCloud and the folder hold the same copy.
            for other in stores where other.name != store.name {
                if (try? await withTimeout(10, { try await other.manifest(for: slot) }))?.hash != now {
                    try? await withTimeout(60) { try await other.upload(slot, archive: archive, manifest: got) }
                }
            }
            return PSTouchSaveSyncResult(.restored, "Saves from \(got.device)", otherDevice: got.device, otherDate: got.modified)
        } catch {
            return PSTouchSaveSyncResult(.failed, "Could not bring in saves from \(remote.device): \(error.localizedDescription)")
        }
    }

    func latestChange(in directory: URL) -> Date? {
        guard let walk = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: [.contentModificationDateKey]) else { return nil }
        var latest: Date?
        for case let url as URL in walk {
            if let d = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate, d > (latest ?? .distantPast) { latest = d }
        }
        return latest
    }
}

// One sync at a time, in order, so a push never races a restore. (An actor alone would interleave at awaits.)
actor Worker {
    private var tail: Task<Void, Never>?
    func run<T: Sendable>(_ work: @escaping @Sendable () async -> T) async -> T {
        let previous = tail
        let task = Task { () -> T in _ = await previous?.value; return await work() }
        tail = Task { _ = await task.value }
        return await task.value
    }
}

struct TimedOut: LocalizedError { var errorDescription: String? { "timed out" } }

func withTimeout<T>(_ seconds: Double, _ work: @escaping () async throws -> T) async throws -> T {
    try await withThrowingTaskGroup(of: T.self) { group in
        group.addTask { try await work() }
        group.addTask { try await Task.sleep(nanoseconds: UInt64(seconds * 1e9)); throw TimedOut() }
        defer { group.cancelAll() }
        return try await group.next()!
    }
}
