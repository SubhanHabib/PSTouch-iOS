import XCTest
import RecompGamepadCore

private let phone = CGSize(width: 874, height: 402)       // iPhone landscape overlay
private let portrait = CGSize(width: 402, height: 437)    // iPhone portrait panel
private let fold = CGSize(width: 669, height: 456)        // folded iPhone Duo panel
private let tablet = CGSize(width: 820, height: 590)      // iPad portrait panel

private let classicNames = ["Triangle", "Circle", "Cross", "Square", "Up", "Right", "Down", "Left",
                            "L1", "L2", "R1", "R2", "Select", "Start", "L3", "R3", "Menu"]
private let racingNames = ["Gas", "Brake", "Handbrake", "Nitro", "Camera", "Look back", "Gear up", "Gear down",
                           "Extra", "Pause", "Accept", "Back", "Up", "Right", "Down", "Left", "Menu"]

private func makePad(_ layout: RGPTouchLayout, _ size: CGSize, separate: Bool = false,
                     title: String? = nil, sticks: Bool = true) -> RGPControllerView {
    let pad = RGPControllerView(frame: CGRect(origin: .zero, size: size))
    pad.separatePanel = separate
    pad.titleID = title
    pad.sticks = sticks
    pad.touchLayout = layout
    pad.layout()
    return pad
}

private func mid(_ rect: CGRect) -> CGPoint { CGPoint(x: rect.midX, y: rect.midY) }

private func circle(_ rect: CGRect, clears other: CGRect) -> Bool {
    let c = mid(rect), r = rect.width / 2
    let x = min(max(c.x, other.minX), other.maxX), y = min(max(c.y, other.minY), other.maxY)
    return hypot(c.x - x, c.y - y) >= r - 0.5
}

final class TouchLayoutGeometryTests: XCTestCase {
    /// The PlayStation layout keeps the positions it had before layouts existed.
    func testPlayStationIsUnchanged() {
        let pad = makePad(.playStation, phone)
        XCTAssertEqual(mid(pad.frame(ofControl: "Cross")), CGPoint(x: 786, y: 360))
        XCTAssertEqual(mid(pad.frame(ofControl: "L1")), CGPoint(x: 46, y: 27))
        XCTAssertEqual(mid(pad.frame(ofControl: "Up")), CGPoint(x: 76, y: 84))
        XCTAssertEqual(mid(pad.frame(ofControl: "Left")), CGPoint(x: 44, y: 116))
        XCTAssertEqual(mid(pad.frame(ofControl: "L3")), CGPoint(x: 188, y: 378))
        XCTAssertEqual(mid(pad.frame(ofControl: "R3")), CGPoint(x: 572, y: 378))
        XCTAssertEqual(mid(pad.frame(ofControl: "Menu")), CGPoint(x: 437, y: 56))
        XCTAssertEqual(mid(pad.frame(ofControl: "LeftStick")), CGPoint(x: 118, y: 332))
        XCTAssertEqual(mid(pad.frame(ofControl: "RightStick")), CGPoint(x: 642, y: 332))
        XCTAssertTrue(pad.frame(ofControl: "Gas").isNull)

        let panel = makePad(.playStation, portrait, separate: true)
        XCTAssertEqual(panel.frame(ofControl: "Left").midX, 50, accuracy: 1)
        XCTAssertEqual(panel.frame(ofControl: "Cross").midX, 308, accuracy: 1)
    }

    /// Xbox-style swaps the left stick and D-pad and brings the right stick in
    /// under the face buttons. Everything else stays where PlayStation has it.
    func testXboxMovesOnlySticksAndDPad() {
        for (size, separate) in [(phone, false), (portrait, true), (fold, true), (tablet, true)] {
            let ps = makePad(.playStation, size, separate: separate)
            let xbox = makePad(.xbox, size, separate: separate)
            for name in ["Triangle", "Circle", "Cross", "Square", "L1", "L2", "R1", "R2", "Select", "Start", "Menu"] {
                XCTAssertEqual(xbox.frame(ofControl: name), ps.frame(ofControl: name), "\(name) at \(size)")
            }
            let stick = xbox.frame(ofControl: "LeftStick"), up = xbox.frame(ofControl: "Up")
            let right = xbox.frame(ofControl: "RightStick"), face = xbox.frame(ofControl: "Square")
            XCTAssertLessThan(stick.midY, up.midY, "left stick above the D-pad at \(size)")
            XCTAssertEqual(stick.midX, ps.frame(ofControl: "Up").midX, accuracy: 0.1 * size.width,
                           "left stick where the D-pad was at \(size)")
            XCTAssertGreaterThan(up.midY, ps.frame(ofControl: "Up").midY, "D-pad lower at \(size)")
            XCTAssertLessThan(right.midX, xbox.frame(ofControl: "Cross").midX, "right stick left of the face buttons at \(size)")
            XCTAssertGreaterThan(right.midX, face.minX - right.width, "right stick next to the face buttons at \(size)")
            XCTAssertGreaterThan(right.midY, face.midY, "right stick below the face buttons at \(size)")
        }
    }

    func testRacingPedalsAndSteering() {
        for (size, separate) in [(phone, false), (portrait, true), (fold, true), (tablet, true)] {
            let pad = makePad(.racing, size, separate: separate, title: "SLES_535.59")
            let gas = pad.frame(ofControl: "Gas"), brake = pad.frame(ofControl: "Brake")
            let steering = pad.frame(ofControl: "Steering")
            XCTAssertFalse(gas.isNull)
            XCTAssertGreaterThan(gas.midX, size.width / 2, "gas on the right at \(size)")
            XCTAssertGreaterThan(gas.minX, brake.maxX, "gas right of brake at \(size)")
            XCTAssertGreaterThan(gas.height, brake.height)
            XCTAssertGreaterThan(gas.width, 60, "a large pedal at \(size)")
            XCTAssertEqual(gas.maxY, brake.maxY, accuracy: 0.5)
            XCTAssertLessThan(steering.midX, size.width / 2, "steering on the left at \(size)")
            XCTAssertGreaterThan(steering.width, 3 * steering.height, "steering is horizontal at \(size)")
            XCTAssertGreaterThan(steering.midY, size.height * 0.75, "steering low at \(size)")
            for name in ["Triangle", "Square", "L1", "R2", "L3", "R3", "Select", "LeftStick", "RightStick"] {
                XCTAssertTrue(pad.frame(ofControl: name).isNull, "\(name) has no place in Racing")
            }
        }
    }

    func testRacingShowsOnlyTheGamesControls() {
        // Hot Pursuit 2010 has no gears in its default scheme.
        let hp = makePad(.racing, phone, title: "BLES00950")
        XCTAssertTrue(hp.frame(ofControl: "Gear up").isNull)
        XCTAssertFalse(hp.frame(ofControl: "Nitro").isNull)
        // An unknown title still gets pedals, steering and pause.
        let other = makePad(.racing, phone, title: "SLUS_999.99")
        for name in ["Gas", "Brake", "Pause", "Steering", "Menu"] {
            XCTAssertFalse(other.frame(ofControl: name).isNull, name)
        }
    }

    func testNoSticksForDigitalPads() {
        for layout in [RGPTouchLayout.playStation, .xbox] {
            let pad = makePad(layout, phone, sticks: false)
            for name in ["LeftStick", "RightStick", "L3", "R3"] {
                XCTAssertTrue(pad.frame(ofControl: name).isNull, "\(name) in layout \(layout.rawValue)")
            }
            XCTAssertFalse(pad.frame(ofControl: "Up").isNull)
        }
    }

    /// Every control fits on screen and no two overlap, in every layout and size.
    func testNothingOverlaps() {
        let sizes: [(CGSize, Bool)] = [(phone, false), (CGSize(width: 1194, height: 834), false),
                                       (CGSize(width: 667, height: 375), false),
                                       (portrait, true), (fold, true), (tablet, true)]
        let titles: [String?] = [nil, "high-stakes", "SLUS_203.62", "SLES_535.59", "BLES00175", "BLES01894"]
        for (size, separate) in sizes {
            for layout in [RGPTouchLayout.playStation, .xbox, .racing] {
                for title in layout == .racing ? titles : [nil] {
                    let pad = makePad(layout, size, separate: separate, title: title)
                    let bounds = CGRect(origin: .zero, size: size)
                    let names = layout == .racing ? racingNames : classicNames
                    let rects = names.map { ($0, pad.frame(ofControl: $0)) }.filter { !$0.1.isNull }
                    let where_ = "layout \(layout.rawValue) \(title ?? "-") at \(size)"
                    for (name, rect) in rects {
                        XCTAssertTrue(bounds.contains(rect), "\(name) off screen, \(where_)")
                    }
                    for i in rects.indices {
                        for j in rects.indices where j > i {
                            let overlap = rects[i].1.intersection(rects[j].1)
                            // The panel's diamonds have always touched by under a point.
                            XCTAssertTrue(overlap.isNull || overlap.width < 1 || overlap.height < 1,
                                          "\(rects[i].0) overlaps \(rects[j].0), \(where_)")
                        }
                    }
                    let sticks = ["LeftStick", "RightStick"].map { pad.frame(ofControl: $0) }.filter { !$0.isNull }
                    for stick in sticks {
                        XCTAssertTrue(bounds.contains(stick), "stick off screen, \(where_)")
                        for (name, rect) in rects {
                            XCTAssertTrue(circle(stick, clears: rect), "stick covers \(name), \(where_)")
                        }
                    }
                    let steering = pad.frame(ofControl: "Steering")
                    if !steering.isNull {
                        XCTAssertTrue(bounds.contains(steering), "steering off screen, \(where_)")
                        for (name, rect) in rects {
                            XCTAssertTrue(steering.intersection(rect).isNull, "steering covers \(name), \(where_)")
                        }
                    }
                }
            }
        }
    }
}

final class RacingMapTests: XCTestCase {
    private func map(_ title: String?) -> RGPRacingMap { RGPRacingMapForTitle(title).pointee }
    private func button(_ title: String?, _ control: RGPRacingControl) -> UInt16 {
        RGPRacingButton(RGPRacingMapForTitle(title), control)
    }

    func testEveryGameHasTheEssentials() {
        var count: UInt = 0
        let maps = RGPRacingMaps(&count)
        XCTAssertGreaterThanOrEqual(count, 12)
        var seen = Set<String>()
        for i in 0..<Int(count) {
            let entry = maps[i]
            let title = String(cString: entry.title)
            XCTAssertTrue(seen.insert(title).inserted, "\(title) listed twice")
            let ptr = maps + i
            for control in [RGPRacingControl.gas, .brake, .pause, .accept, .back] {
                XCTAssertNotEqual(RGPRacingButton(ptr, control), 0, "\(title) control \(control.rawValue)")
            }
            XCTAssertNotEqual(RGPRacingButton(ptr, .gas), RGPRacingButton(ptr, .brake), title)
            // Driving controls never share a button; a menu button may double as one.
            let driving: [RGPRacingControl] = [.gas, .brake, .handbrake, .nitro, .camera, .lookBack, .gearUp, .gearDown, .extra]
            let used = driving.map { RGPRacingButton(ptr, $0) }.filter { $0 != 0 }
            XCTAssertEqual(Set(used).count, used.count, "\(title) maps two driving controls to one button")
            if RGPRacingButton(ptr, .extra) != 0 { XCTAssertNotNil(entry.extraLabel, "\(title) extra has no label") }
        }
        for title in ["high-stakes", "SLUS_203.62", "SLES_519.67", "SLES_527.25", "SLES_535.59",
                      "BLES00175", "BLUS30016", "BLES00449", "BLES00682", "BLES00950", "BLES01660", "BLES01894"] {
            XCTAssertTrue(seen.contains(title), "\(title) has no row")
        }
    }

    /// PS1 and PS2 NFS games drive on the face buttons; the PS3 games use the triggers.
    func testGasIsNotAlwaysR2() {
        let cross = RGPButton.cross.rawValue, square = RGPButton.square.rawValue
        XCTAssertEqual(button("high-stakes", .gas), cross)
        XCTAssertEqual(button("high-stakes", .brake), square)
        for ps2 in ["SLUS_203.62", "SLES_519.67", "SLES_527.25", "SLES_535.59"] {
            XCTAssertEqual(button(ps2, .gas), cross, ps2)
            XCTAssertEqual(button(ps2, .brake), square, ps2)
        }
        for ps3 in ["BLES00175", "BLUS30016", "BLES00449", "BLES00682", "BLES00950", "BLES01660", "BLES01894"] {
            XCTAssertEqual(button(ps3, .gas), RGPButton.R2.rawValue, ps3)
            XCTAssertEqual(button(ps3, .brake), RGPButton.L2.rawValue, ps3)
        }
    }

    func testTitleMatching() {
        XCTAssertEqual(String(cString: map("SLES-53559").name), String(cString: map("SLES_535.59").name))
        XCTAssertEqual(String(cString: map("bles00175").title), "BLES00175")
        XCTAssertEqual(String(cString: map("unknown").name), "Generic")
        XCTAssertEqual(String(cString: map(nil).name), "Generic")
        XCTAssertEqual(map(nil).steering, .dPad)
        XCTAssertEqual(map("high-stakes").steering, .stick)
    }

    func testLabels() {
        let hs = RGPRacingMapForTitle("high-stakes")
        XCTAssertEqual(RGPRacingControlLabel(hs, .gas), "GAS")
        XCTAssertEqual(RGPRacingControlLabel(hs, .accept), "✕")
        let generic = RGPRacingMapForTitle(nil)
        XCTAssertEqual(RGPRacingControlLabel(generic, .extra), "EXTRA")
    }
}

final class TouchLayoutSettingsTests: XCTestCase {
    private let title = "RGPTest-\(UUID().uuidString)"
    private var savedDefault: Any?

    override func setUp() {
        savedDefault = UserDefaults.standard.object(forKey: RGPTouchLayoutKey)
        UserDefaults.standard.removeObject(forKey: RGPTouchLayoutKey)
    }

    override func tearDown() {
        UserDefaults.standard.removeObject(forKey: RGPTouchLayoutTitleKey(title))
        UserDefaults.standard.set(savedDefault, forKey: RGPTouchLayoutKey)
    }

    func testDefaultIsPlayStation() {
        XCTAssertEqual(RGPTouchLayoutDefault(), .playStation)
        XCTAssertEqual(RGPTouchLayoutForTitle(title), .playStation)
        XCTAssertEqual(RGPTouchLayoutForTitle(nil), .playStation)
        XCTAssertEqual(RGPTouchLayoutChoice(title), -1)
        XCTAssertEqual(RGPTouchLayoutDetail(title), "Default (PlayStation)")
        XCTAssertEqual(RGPTouchLayoutDetail(nil), "PlayStation")
    }

    func testPerGameChoiceOverridesDefault() {
        RGPSetTouchLayoutDefault(.xbox)
        XCTAssertEqual(RGPTouchLayoutForTitle(title), .xbox)
        RGPSetTouchLayoutChoice(title, RGPTouchLayout.racing.rawValue)
        XCTAssertEqual(RGPTouchLayoutForTitle(title), .racing)
        XCTAssertEqual(RGPTouchLayoutForTitle("another game"), .xbox)
        XCTAssertEqual(UserDefaults.standard.string(forKey: "RGPTouchLayout.\(title)"), "racing")
        XCTAssertEqual(UserDefaults.standard.string(forKey: RGPTouchLayoutKey), "xbox")
        RGPSetTouchLayoutChoice(title, -1)
        XCTAssertEqual(RGPTouchLayoutForTitle(title), .xbox)
    }

    func testCycling() {
        // Per game: Default, then the two layouts that differ from the default.
        XCTAssertEqual(RGPCycleTouchLayoutChoice(title), RGPTouchLayout.xbox.rawValue)
        XCTAssertEqual(RGPTouchLayoutDetail(title), "Xbox-style")
        XCTAssertEqual(RGPCycleTouchLayoutChoice(title), RGPTouchLayout.racing.rawValue)
        XCTAssertEqual(RGPTouchLayoutDetail(title), "Racing")
        XCTAssertEqual(RGPCycleTouchLayoutChoice(title), -1)
        // The global default goes round all three.
        XCTAssertEqual(RGPCycleTouchLayoutDefault(), .xbox)
        XCTAssertEqual(RGPCycleTouchLayoutDefault(), .racing)
        XCTAssertEqual(RGPCycleTouchLayoutChoice(title), RGPTouchLayout.playStation.rawValue)
        XCTAssertEqual(RGPCycleTouchLayoutDefault(), .playStation)
    }

    func testBadValuesFallBack() {
        UserDefaults.standard.set("gamecube", forKey: RGPTouchLayoutKey)
        UserDefaults.standard.set(3, forKey: RGPTouchLayoutTitleKey(title))
        XCTAssertEqual(RGPTouchLayoutForTitle(title), .playStation)
    }

    /// The host only names the game; the controller follows the menus.
    func testControllerFollowsTheSavedChoice() {
        let pad = RGPControllerView(frame: CGRect(origin: .zero, size: phone))
        pad.followSavedLayout(forTitle: title)
        XCTAssertTrue(pad.followsSavedLayout)
        XCTAssertEqual(pad.titleID, title)
        XCTAssertEqual(pad.touchLayout, .playStation)
        RGPTouchLayoutMenuSelect(nil)            // launcher settings: default becomes Xbox-style
        XCTAssertEqual(pad.touchLayout, .xbox)
        RGPTouchLayoutMenuSelect(title)          // game menu: this game's own choice
        XCTAssertEqual(pad.touchLayout, .playStation)
        RGPTouchLayoutMenuSelect(title)
        XCTAssertEqual(pad.touchLayout, .racing)
        RGPSetTouchLayoutChoice("another game", RGPTouchLayout.xbox.rawValue)
        XCTAssertEqual(pad.touchLayout, .racing)
        UserDefaults.standard.removeObject(forKey: RGPTouchLayoutTitleKey("another game"))
        // Setting a layout directly stops following.
        pad.touchLayout = .xbox
        XCTAssertFalse(pad.followsSavedLayout)
        RGPTouchLayoutMenuSelect(title)
        XCTAssertEqual(pad.touchLayout, .xbox)
    }

    func testMenuRowText() {
        XCTAssertEqual(RGPTouchLayoutMenuTitle, "Touch controls")
        XCTAssertNotEqual(RGPTouchLayoutMenuHint(nil), RGPTouchLayoutMenuHint(title))
    }
}
