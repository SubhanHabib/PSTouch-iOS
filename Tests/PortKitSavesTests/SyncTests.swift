import XCTest
@testable import PortKitSaves

// Two devices sharing one save folder (stands in for an iCloud Drive folder).
final class SyncTests: XCTestCase {
    var root: URL!
    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("PortKitSavesTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root.appendingPathComponent("shared"), withIntermediateDirectories: true)
    }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: root) }

    func device(_ name: String) -> (PortKitSaveSync, URL) {
        let defaults = UserDefaults(suiteName: "PortKitSavesTests.\(name).\(UUID().uuidString)")!
        let sync = PortKitSaveSync(defaults: defaults)
        sync.storesOverride = [FolderStore(folder: root.appendingPathComponent("shared"))]
        return (sync, root.appendingPathComponent("\(name)/MemoryCards/carbon"))
    }
    func write(_ dir: URL, _ text: String, file: String = "card.ps2") throws {
        let url = dir.appendingPathComponent(file)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }
    func read(_ dir: URL, file: String = "card.ps2") -> String? { try? String(contentsOf: dir.appendingPathComponent(file)) }
    func prepare(_ s: PortKitSaveSync, _ dir: URL, keep: Bool? = nil) -> PortKitSaveSyncResult {
        let e = expectation(description: "sync"); var out: PortKitSaveSyncResult!
        if let keep { s.resolve(slot: "ps2.carbon", directory: dir, keepThisDevice: keep) { out = $0; e.fulfill() } }
        else { s.prepare(slot: "ps2.carbon", directory: dir) { out = $0; e.fulfill() } }
        wait(for: [e], timeout: 30); return out
    }

    func testResumeOnAnotherDeviceAndConflicts() throws {
        let (a, dirA) = device("iPad"), (b, dirB) = device("AppleTV")
        try write(dirA, "career 10%"); try write(dirA, "4242", file: "card.ps2.lock")
        XCTAssertEqual(prepare(a, dirA).kind, .uploaded)            // first sync sends A's saves
        XCTAssertEqual(prepare(b, dirB).kind, .restored)            // a fresh device takes them
        XCTAssertEqual(read(dirB), "career 10%")
        XCTAssertNil(read(dirB, file: "card.ps2.lock"))                // lock files stay on their device
        XCTAssertEqual(prepare(b, dirB).kind, .upToDate)

        try write(dirB, "career 20%")                               // play on B
        XCTAssertEqual(prepare(b, dirB).kind, .uploaded)
        XCTAssertEqual(prepare(a, dirA).kind, .restored)            // A resumes from B
        XCTAssertEqual(read(dirA, file: "card.ps2.lock"), "4242")      // and keeps its own lock
        XCTAssertEqual(read(dirA), "career 20%")
        let backups = dirA.deletingLastPathComponent().appendingPathComponent("Save backups/carbon")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: backups.path).count, 1)

        try write(dirA, "career 30% on A"); try write(dirB, "career 25% on B")
        XCTAssertEqual(prepare(a, dirA).kind, .uploaded)            // A sends first
        let clash = prepare(b, dirB)
        XCTAssertEqual(clash.kind, .conflict)                       // B changed too: ask the player
        XCTAssertEqual(read(dirB), "career 25% on B")               // nothing replaced before they answer
        XCTAssertEqual(prepare(b, dirB, keep: false).kind, .restored)
        XCTAssertEqual(read(dirB), "career 30% on A")
    }

    // A game that started offline must not write over saves another device made meanwhile.
    func testPushNeverOverwritesNewerSaves() async throws {
        let (a, dirA) = device("iPhone"), (b, dirB) = device("iPad")
        try write(dirA, "career 10%")
        XCTAssertEqual(prepare(a, dirA).kind, .uploaded)
        XCTAssertEqual(prepare(b, dirB).kind, .restored)
        try write(dirB, "career 40% on B")
        let sent = await b.pushNow(slot: "ps2.carbon", directory: dirB)
        XCTAssertEqual(sent.kind, .uploaded)                        // B saves in-game and sends
        try write(dirA, "career 15% on A")                          // A played without syncing first
        let blocked = await a.pushNow(slot: "ps2.carbon", directory: dirA)
        XCTAssertEqual(blocked.kind, .conflict)
        XCTAssertEqual(prepare(b, dirB).kind, .upToDate)            // B's saves are still the ones in the store
        XCTAssertEqual(prepare(a, dirA).kind, .conflict)            // and A is asked next time
        let again = await b.pushNow(slot: "ps2.carbon", directory: dirB)
        XCTAssertEqual(again.kind, .upToDate)
    }

    func testFolderSaves() throws {
        let (a, dirA) = device("iPhone")
        try write(dirA, "slot 1", file: "BLUS30036-SAVE0/SYS-DATA")
        try write(dirA, "slot 2", file: "BLUS30036-SAVE1/SYS-DATA")
        XCTAssertEqual(prepare(a, dirA).kind, .uploaded)
        let (b, dirB) = device("iPad")
        XCTAssertEqual(prepare(b, dirB).kind, .restored)
        XCTAssertEqual(read(dirB, file: "BLUS30036-SAVE1/SYS-DATA"), "slot 2")
        XCTAssertEqual(try SaveArchive.contentHash(of: dirA), try SaveArchive.contentHash(of: dirB))
    }
}
