import XCTest
import PSTouchLauncher

final class GameFilesTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("GameFilesTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: root) }

    private func file(_ path: String, bytes: Int = 4096) throws {
        let url = root.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 7, count: bytes).write(to: url)
    }

    private func exists(_ path: String) -> Bool { FileManager.default.fileExists(atPath: root.appendingPathComponent(path).path) }

    func testSizeCountsEveryFileAndSkipsMissing() throws {
        try file("GAME/PS3_GAME/USRDIR/a.bin", bytes: 100_000)
        try file("GAME/PS3_GAME/USRDIR/b.bin", bytes: 50_000)
        let size = GameFiles.size([root.appendingPathComponent("GAME"), root.appendingPathComponent("missing")])
        XCTAssertGreaterThanOrEqual(size, 150_000)
        XCTAssertLessThan(size, 150_000 + 64 * 1024)
    }

    func testRemoveKeepsSaves() throws {
        try file("BLES00682/PS3_GAME/USRDIR/disc.bin")
        try file("UserData/BLES00682/game/BLES00682_INSTALL/data.bin")
        try file("UserData/BLES00682/home/00000001/savedata/SAVE0/SYS.DAT")
        try file("UserData/BLES00682/home/00000001/trophy.dat")
        try file("UserData/BLUS30016/home/00000001/savedata/OTHER/SYS.DAT")
        try GameFiles.remove([root.appendingPathComponent("BLES00682"), root.appendingPathComponent("UserData/BLES00682")],
                             keeping: [root.appendingPathComponent("UserData/BLES00682/home/00000001/savedata")])
        XCTAssertFalse(exists("BLES00682"))
        XCTAssertFalse(exists("UserData/BLES00682/game"))
        XCTAssertFalse(exists("UserData/BLES00682/home/00000001/trophy.dat"))
        XCTAssertTrue(exists("UserData/BLES00682/home/00000001/savedata/SAVE0/SYS.DAT"))
        XCTAssertTrue(exists("UserData/BLUS30016/home/00000001/savedata/OTHER/SYS.DAT"))
    }

    func testRemoveMissingFolderIsFine() throws {
        XCTAssertNoThrow(try GameFiles.remove([root.appendingPathComponent("nothing")]))
    }

    func testRemoveLeavesSymlinkTargets() throws {
        // A Mac test library links disc files from a read-only drive: delete the link, never the target.
        try file("disc/real.bin")
        try FileManager.default.createDirectory(at: root.appendingPathComponent("GAME"), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("GAME/real.bin"),
                                                   withDestinationURL: root.appendingPathComponent("disc/real.bin"))
        try GameFiles.remove([root.appendingPathComponent("GAME")])
        XCTAssertFalse(exists("GAME"))
        XCTAssertTrue(exists("disc/real.bin"))
    }
}

final class GameFilesLinkTests: XCTestCase {
    func testLinkedFolderHoldingKeptPathIsNotEntered() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("GameFilesLinks-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: root) }
        let outside = root.appendingPathComponent("outside/savedata")
        try fm.createDirectory(at: outside, withIntermediateDirectories: true)
        try Data([1]).write(to: outside.appendingPathComponent("other.bin"))
        let game = root.appendingPathComponent("GAME")
        try fm.createDirectory(at: game, withIntermediateDirectories: true)
        try fm.createSymbolicLink(at: game.appendingPathComponent("home"), withDestinationURL: root.appendingPathComponent("outside"))
        try GameFiles.remove([game], keeping: [game.appendingPathComponent("home/savedata/keep.bin")])
        XCTAssertTrue(fm.fileExists(atPath: outside.appendingPathComponent("other.bin").path))
        XCTAssertFalse(fm.fileExists(atPath: game.appendingPathComponent("home").path))
    }
}
