import Compression
import CoreGraphics
import ImageIO
import XCTest
@testable import PSTouchLauncher

/// Every byte here is made up by the test: no game files.
final class DiscArtTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("DiscArtTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: root) }

    private func word(_ value: Int) -> [UInt8] { [UInt8(value & 255), UInt8(value >> 8 & 255)] }
    private func long(_ value: Int) -> [UInt8] { word(value & 0xffff) + word(value >> 16) }

    /// A 16-bit TIM: left half red, right half blue.
    private func tim(_ w: Int, _ h: Int) -> [UInt8] {
        long(0x10) + long(2) + long(12 + w * h * 2) + word(0) + word(0) + word(w) + word(h)
            + (0..<w * h).flatMap { word($0 % w < w / 2 ? 31 : 31 << 10) }
    }

    /// The smallest disc image the reader accepts: a root folder with one file, or one file in one folder.
    private func image(_ folder: String?, _ name: String, _ data: [UInt8], raw: Bool = false) -> [UInt8] {
        func entry(_ name: [UInt8], _ sector: Int, _ size: Int, folder: Bool) -> [UInt8] {
            var out = [UInt8](repeating: 0, count: 33) + name
            if out.count % 2 == 1 { out.append(0) }
            out[0] = UInt8(out.count); out[25] = folder ? 2 : 0; out[32] = UInt8(name.count)
            out.replaceSubrange(2..<6, with: long(sector)); out.replaceSubrange(10..<14, with: long(size))
            return out
        }
        func sector(_ bytes: [UInt8]) -> [UInt8] { bytes + [UInt8](repeating: 0, count: 2048 - bytes.count) }
        let dots = entry([0], 17, 2048, folder: true) + entry([1], 17, 2048, folder: true)
        let file = entry(Array("\(name);1".utf8), 19, data.count, folder: false)
        var volume = [UInt8](repeating: 0, count: 2048)
        volume[0] = 1; volume.replaceSubrange(1..<6, with: Array("CD001".utf8))
        volume.replaceSubrange(156..<190, with: entry([0], 17, 2048, folder: true))
        var disc = [UInt8](repeating: 0, count: 16 * 2048) + volume
        disc += sector(dots + (folder.map { entry(Array($0.utf8), 18, 2048, folder: true) } ?? file))
        disc += sector(folder == nil ? [] : dots + file)
        disc += data + [UInt8](repeating: 0, count: (2048 - data.count % 2048) % 2048)
        guard raw else { return disc }
        let head: [UInt8] = [0] + [UInt8](repeating: 0xff, count: 10) + [0, 0, 2, 0, 2] + [UInt8](repeating: 0, count: 8)
        return stride(from: 0, to: disc.count, by: 2048).flatMap { head + disc[$0..<$0 + 2048] + [UInt8](repeating: 0, count: 280) }
    }

    private func save(_ bytes: [UInt8], _ name: String) throws -> URL {
        let url = root.appendingPathComponent(name)
        try Data(bytes).write(to: url)
        return url
    }

    func testReadsAFileInAFolderFromBothKindsOfImage() throws {
        let data = (0..<5000).map { UInt8($0 % 251) }
        for raw in [false, true] {
            let reader = try XCTUnwrap(DiscReader(save(image("LOADING", "A.TIM", data, raw: raw), "disc-\(raw)")))
            XCTAssertEqual(Array(reader.files.keys), ["LOADING/A.TIM"])
            XCTAssertEqual(reader.read(try XCTUnwrap(reader.files["LOADING/A.TIM"])), data)
        }
    }

    func testReadsAPS1TitlePictureAndStylesIt() throws {
        let disc = try save(image("LOADING", "DEBUT.TIM", tim(256, 16)), "ps1.iso")
        let picture = try XCTUnwrap(DiscArt.picture(on: disc))
        XCTAssertEqual([picture.width, picture.height], [256, 16])
        for generation in [ConsoleGeneration.ps1, .ps2, .ps3] { XCTAssertNotNil(DiscArt.styled(picture, for: generation)) }
    }

    func testReadsThePictureInAPS3Folder() throws {
        let picture = try XCTUnwrap(DiscArt.tim(tim(320, 176)))
        let folder = root.appendingPathComponent("PS3_GAME")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = try XCTUnwrap(CGImageDestinationCreateWithURL(folder.appendingPathComponent("ICON0.PNG") as CFURL, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(file, picture, nil)
        XCTAssertTrue(CGImageDestinationFinalize(file))
        XCTAssertEqual(DiscArt.picture(on: root)?.width, 320)
    }

    /// A .cso of `disc`: 4096-byte blocks, starts counted in 16s. Every third block is stored as it is.
    private func packed(_ disc: [UInt8]) -> [UInt8] {
        let block = 4096, count = (disc.count + block - 1) / block
        var starts: [Int] = [], body: [UInt8] = [], at = (24 + (count + 1) * 4 + 15) / 16 * 16
        let lead = [UInt8](repeating: 0, count: at - 24 - (count + 1) * 4)
        for i in 0..<count {
            let plain = Array(disc[i * block..<min(disc.count, (i + 1) * block)])
            var data = [UInt8](repeating: 0, count: block * 2)
            data.removeLast(data.count - compression_encode_buffer(&data, data.count, plain, plain.count, nil, COMPRESSION_ZLIB))
            let stored = i % 3 == 2
            if stored { data = plain }
            starts.append(at / 16 | (stored ? 1 << 31 : 0))
            data += [UInt8](repeating: 0, count: (16 - data.count % 16) % 16)
            body += data; at += data.count
        }
        starts.append(at / 16)
        return Array("CISO".utf8) + long(24) + long(disc.count) + long(0) + long(block) + [1, 4, 0, 0] + starts.flatMap(long) + lead + body
    }

    func testReadsACompressedImage() throws {
        let data = (0..<50_000).map { UInt8($0 * $0 % 251) }, whole = packed(image("LOADING", "A.TIM", data))
        let reader = try XCTUnwrap(DiscReader(save(whole, "disc.cso")))
        XCTAssertEqual(reader.read(try XCTUnwrap(reader.files["LOADING/A.TIM"])), data)
        XCTAssertNotNil(DiscArt.picture(on: try save(packed(image("LOADING", "DEBUT.TIM", tim(256, 16))), "art.cso")))
        for cut in stride(from: 0, to: whole.count, by: 997) { _ = DiscReader(try save(Array(whole.prefix(cut)), "cut.cso")) }
        for at in 4..<120 { var broken = whole; broken[at] ^= 0xff; _ = DiscArt.picture(on: try save(broken, "broken.cso")) }
    }

    func testFindsTheDiscInItsFolder() throws {
        XCTAssertNil(DiscArt.image(in: root))
        let track = try save(image("LOADING", "DEBUT.TIM", tim(256, 16), raw: true), "Game (Track 1).bin")
        _ = try save([1], "A (Track 2).bin")
        _ = try save(Array("FILE \"game (track 1).BIN\" BINARY\r\n  TRACK 01 MODE2/2352\r\nFILE \"A (Track 2).bin\" BINARY\r\n".utf8), "Game.cue")
        XCTAssertEqual(DiscArt.image(in: root)?.lastPathComponent, track.lastPathComponent)
        XCTAssertNotNil(DiscArt.picture(on: root))
        _ = try save(Array("FILE \"../secret.bin\" BINARY".utf8), "Game.cue")
        XCTAssertNil(DiscArt.image(in: root))
        try FileManager.default.removeItem(at: root.appendingPathComponent("Game.cue"))
        let disc = try save(image("LOADING", "DEBUT.TIM", tim(256, 16)), "disc.iso")
        XCTAssertEqual(DiscArt.image(in: root)?.lastPathComponent, disc.lastPathComponent)
    }

    @MainActor func testAMenuRowGetsItsDiscsPicture() async throws {
        let disc = try save(image("LOADING", "DEBUT.TIM", tim(256, 16)), "disc.iso")
        let id = "test-\(UUID().uuidString)"
        let menu = ConsoleLauncher(.ps3, items: [LauncherItem(id, "Play").picture(from: disc), LauncherItem("import", "Import")])
        XCTAssertNil(menu.items[0].artwork)         // being read
        for _ in 0..<200 where menu.items[0].artwork == nil { try await Task.sleep(nanoseconds: 20_000_000) }
        XCTAssertNotNil(menu.items[0].artwork)
        XCTAssertNil(menu.items[1].artwork)
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("DiscArt")
        for file in try FileManager.default.contentsOfDirectory(at: caches, includingPropertiesForKeys: nil) where file.lastPathComponent.contains(id) {
            try FileManager.default.removeItem(at: file)
        }
    }

    func testDiscsWithoutAPictureGiveNil() throws {
        XCTAssertNil(DiscArt.picture(on: root))
        XCTAssertNil(DiscArt.picture(on: root.appendingPathComponent("missing.iso")))
        XCTAssertNil(DiscArt.picture(on: try save([UInt8](repeating: 7, count: 60_000), "noise.iso")))
        XCTAssertNil(DiscArt.picture(on: try save(image(nil, "README.TXT", [1, 2, 3]), "plain.iso")))
    }

    /// Cut short or scrambled files must come back nil or wrong-looking, never crash.
    func testDamagedFilesDoNotCrash() throws {
        var seed: UInt64 = 1
        func next(_ below: Int) -> Int { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Int(seed >> 33) % below }
        let whole = tim(256, 4), disc = image("LOADING", "DEBUT.TIM", whole)
        for cut in stride(from: 0, to: whole.count, by: 97) { _ = DiscArt.tim(Array(whole.prefix(cut))) }
        for round in 0..<400 {
            var file = whole, noise = (0..<200).map { _ in UInt8(next(256)) }
            for _ in 0..<4 { file[next(20)] = UInt8(next(256)) }
            _ = DiscArt.tim(file)
            noise.replaceSubrange(0..<2, with: [0x10, 0xfb]); _ = DiscArt.unpack(noise)
            noise.replaceSubrange(0..<12, with: Array("SHPP".utf8) + long(0) + long(3))
            noise.replaceSubrange(20..<24, with: long(next(200))); _ = DiscArt.shapes(noise)
            _ = DiscArt.logo(noise)
            guard round < 60 else { continue }
            var broken = disc
            for _ in 0..<6 { broken[16 * 2048 + next(3 * 2048)] = UInt8(next(256)) }
            _ = DiscArt.picture(on: try save(broken, "broken.iso"))
        }
    }

    func testUnpacksEAPacking() {
        // Two plain bytes, then four copied from two back, then the end mark.
        XCTAssertEqual(DiscArt.unpack([0x10, 0xfb, 0, 0, 6, 0x06, 0x01, 65, 66, 0xfc, 0, 0, 0]), Array("ABABAB".utf8))
        XCTAssertEqual(DiscArt.unpack([1, 2, 3]), [1, 2, 3])
    }
}
