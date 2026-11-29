import XCTest
import RecompGamepadCore

final class ControlsTests: XCTestCase {
    func testPortraitFoldAndOverlay() {
        let portrait = CGRect(x: 0, y: 0, width: 402, height: 874)
        let flat = RGPLayoutForBounds(portrait, .null)
        XCTAssertTrue(flat.separate)
        XCTAssertEqual(flat.game.maxY, 437)
        XCTAssertEqual(flat.controls.minY, 437)

        let wide = CGRect(x: 10, y: 5, width: 951, height: 669)
        let fold = RGPLayoutForBounds(wide, CGRect(x: 10, y: 320, width: 951, height: 40))
        XCTAssertTrue(fold.separate)
        XCTAssertEqual(fold.game.maxY, 320)
        XCTAssertEqual(fold.controls.minY, 360)
        XCTAssertEqual(fold.controls.maxY, wide.maxY)

        let book = RGPLayoutForBounds(wide, CGRect(x: 435, y: 5, width: 20, height: 669))
        XCTAssertFalse(book.separate)
        XCTAssertEqual(book.controls, wide)
        XCTAssertEqual(book.game, wide)
    }

    func testConsoleInputFormats() {
        let expected: [UInt16] = [0x4000, 0x8000, 1, 8, 0x10, 0x40, 0x80, 0x20,
                                  0x2000, 0x1000, 0x400, 0x800, 0x100, 0x200, 2, 4]
        for (bit, mask) in expected.enumerated() {
            XCTAssertEqual(RGPPlayStationButtons(1 << bit), mask)
        }
        XCTAssertEqual(RGPPlayStationButtons(0x41), 0x4080) // Cross + Left
        XCTAssertEqual(RGPPlayStationButtons(0xffff), 0xffff)
        XCTAssertEqual(RGPPlayStationAxis(.min), 0)
        XCTAssertEqual(RGPPlayStationAxis(0), 128)
        XCTAssertEqual(RGPPlayStationAxis(.max), 255)
    }
}
