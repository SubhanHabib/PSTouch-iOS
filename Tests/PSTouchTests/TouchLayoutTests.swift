import XCTest
import PSTouchCore

private let phone = CGSize(width: 874, height: 402)       // iPhone landscape overlay
private let portrait = CGSize(width: 402, height: 437)    // iPhone portrait panel
private let fold = CGSize(width: 669, height: 456)        // folded iPhone Duo panel
private let tablet = CGSize(width: 820, height: 590)      // iPad portrait panel

private let classicNames = ["Triangle", "Circle", "Cross", "Square", "Up", "Right", "Down", "Left",
                            "L1", "L2", "R1", "R2", "Select", "Start", "L3", "R3", "Menu"]
private let racingNames = ["Gas", "Brake", "Handbrake", "Nitro", "Camera", "Look back", "Gear up", "Gear down",
                           "Extra", "Accept", "Back", "Up", "Right", "Down", "Left", "Select", "Start", "Menu"]
private let steeringStyles = ["stick", "slider", "wheel", "arrows"]

/// Runs body with a racing setting saved for every game, then clears it.
private func withRacing(_ key: String, _ value: Any, _ body: () -> Void) {
    UserDefaults.standard.set(value, forKey: key)
    defer { UserDefaults.standard.removeObject(forKey: key) }
    body()
}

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
    /// Where the PlayStation layout puts its controls on a phone.
    func testPlayStationPositions() {
        let pad = makePad(.playStation, phone)
        XCTAssertEqual(mid(pad.frame(ofControl: "Cross")), CGPoint(x: 786, y: 360))
        XCTAssertEqual(mid(pad.frame(ofControl: "L1")), CGPoint(x: 66, y: 32))
        XCTAssertEqual(pad.frame(ofControl: "Left").minX, pad.frame(ofControl: "L1").minX, accuracy: 0.5)
        XCTAssertEqual(pad.frame(ofControl: "Right").maxX, pad.frame(ofControl: "L1").maxX, accuracy: 0.5)
        XCTAssertEqual(mid(pad.frame(ofControl: "L3")), CGPoint(x: 188, y: 378))
        XCTAssertEqual(mid(pad.frame(ofControl: "R3")), CGPoint(x: 572, y: 378))
        XCTAssertEqual(mid(pad.frame(ofControl: "Menu")), CGPoint(x: 437, y: 24))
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

    /// L1 over L2 and R1 over R2: equal keys in the top corners, the D-pad or stick below them.
    func testShouldersAreStacked() {
        for (size, separate) in [(phone, false), (portrait, true), (fold, true), (tablet, true), (tablet, false),
                                 (CGSize(width: 466, height: 309), true), (CGSize(width: 951, height: 669), false)] {
            for layout in [RGPTouchLayout.playStation, .xbox] {
                let pad = makePad(layout, size, separate: separate)
                for (upper, lower, under) in [("L1", "L2", layout == .xbox ? "LeftStick" : "Up"), ("R1", "R2", "Triangle")] {
                    let a = pad.frame(ofControl: upper), b = pad.frame(ofControl: lower)
                    XCTAssertEqual(a.minX, b.minX, accuracy: 0.5, "\(upper) at \(size)")
                    XCTAssertEqual(a.size, b.size, "\(upper) at \(size)")
                    XCTAssertGreaterThan(b.minY, a.maxY, "\(lower) under \(upper) at \(size)")
                    XCTAssertGreaterThan(a.width, 2 * a.height, "a wide key at \(size)")
                    XCTAssertGreaterThan(pad.frame(ofControl: under).minY, b.maxY, "\(under) at \(size)")
                }
            }
        }
    }

    /// Select, the menu and Start are three equal buttons in one row, clear of the shoulders.
    func testSelectMenuStartShareOneRow() {
        for (size, separate) in [(phone, false), (portrait, true), (fold, true), (tablet, true), (tablet, false)] {
            for layout in [RGPTouchLayout.playStation, .xbox] {
                let pad = makePad(layout, size, separate: separate)
                let select = pad.frame(ofControl: "Select"), menu = pad.frame(ofControl: "Menu")
                let start = pad.frame(ofControl: "Start")
                XCTAssertEqual(menu.midX, size.width / 2, accuracy: 1, "\(size)")
                XCTAssertEqual(select.midY, menu.midY, accuracy: 0.5, "\(size)")
                XCTAssertEqual(start.midY, menu.midY, accuracy: 0.5, "\(size)")
                XCTAssertEqual(select.size.width, menu.size.width, accuracy: 0.5)
                XCTAssertEqual(start.size.width, menu.size.width, accuracy: 0.5)
                XCTAssertEqual(menu.width, menu.height, accuracy: 0.5, "bare icons, as in Racing, at \(size)")
                XCTAssertLessThan(select.maxX, menu.minX)
                XCTAssertGreaterThan(start.minX, menu.maxX)
                for name in ["L1", "L2", "R1", "R2"] {
                    let shoulder = pad.frame(ofControl: name)
                    for button in [select, menu, start] {
                        XCTAssertFalse(button.intersects(shoulder), "\(name) at \(size)")
                    }
                }
            }
        }
    }

    /// An iPad is held at its sides: buttons stay thumb-sized, and the shoulders
    /// come down to the hands. Select, Start and Menu stay at the top.
    func testTabletControlsStayInReach() {
        for size in [CGSize(width: 1133, height: 744), CGSize(width: 1194, height: 834), CGSize(width: 1376, height: 1032)] {
            for layout in [RGPTouchLayout.playStation, .xbox] {
                let pad = makePad(layout, size)
                let cross = pad.frame(ofControl: "Cross")
                XCTAssertEqual(cross.width, 58, accuracy: 0.5, "\(size)")
                XCTAssertLessThan(cross.maxY - pad.frame(ofControl: "R1").minY, 560, "R1 near the face buttons at \(size)")
                XCTAssertLessThan(pad.frame(ofControl: "Menu").maxY, 100, "menu at the top at \(size)")
                XCTAssertGreaterThan(size.height - cross.maxY, 40, "lifted off the bottom edge at \(size)")
            }
            let racing = makePad(.racing, size, title: "BLES00175")
            XCTAssertLessThan(racing.frame(ofControl: "Gas").maxY - racing.frame(ofControl: "Gear up").minY, 560, "\(size)")
            XCTAssertLessThan(racing.frame(ofControl: "Menu").maxY, 90)
        }
        let panel = makePad(.playStation, CGSize(width: 1032, height: 700), separate: true)
        XCTAssertLessThan(panel.frame(ofControl: "Right").maxX, 290, "D-pad by the left hand")
        XCTAssertGreaterThan(panel.frame(ofControl: "Square").minX, 1032 - 290, "face buttons by the right hand")
    }

    /// iPhone Duo. Upright inside: the game on the top half, controls on the bottom
    /// half. Sideways inside: the iPad's controls over the game. Outside: as an iPhone.
    func testFoldableScreens() {
        let upright = RGPLayoutForBounds(CGRect(x: 0, y: 0, width: 669, height: 951), .null)
        XCTAssertTrue(upright.separate)
        XCTAssertEqual(upright.game, CGRect(x: 0, y: 0, width: 669, height: 475.5))
        XCTAssertEqual(upright.controls, CGRect(x: 0, y: 475.5, width: 669, height: 475.5))
        let sideways = CGSize(width: 951, height: 669)
        // The fold line runs down the middle here and must not split the screen.
        for fold in [CGRect.null, CGRect(x: 465, y: 0, width: 21, height: 669)] {
            let layout = RGPLayoutForBounds(CGRect(origin: .zero, size: sideways), fold)
            XCTAssertFalse(layout.separate)
            XCTAssertEqual(layout.game.size, sideways)
        }
        for layout in [RGPTouchLayout.playStation, .xbox] {
            let pad = makePad(layout, sideways)
            let cross = pad.frame(ofControl: "Cross")
            XCTAssertGreaterThan(cross.width, 55, "iPad-size buttons")
            XCTAssertGreaterThan(sideways.height - cross.maxY, 40, "lifted off the bottom edge, as on an iPad")
            XCTAssertGreaterThan(pad.frame(ofControl: "L1").minY, 40, "shoulders by the hands, as on an iPad")
        }
        XCTAssertTrue(RGPLayoutForBounds(CGRect(x: 0, y: 0, width: 466, height: 678), .null).separate)
        let outer = makePad(.playStation, CGSize(width: 678, height: 466))
        XCTAssertLessThan(outer.frame(ofControl: "Cross").width, 41, "iPhone-size buttons")
        XCTAssertLessThan(outer.frame(ofControl: "L1").minY, 20, "shoulders in the top corners, as on an iPhone")
    }

    /// iPad and foldable: the two hands mirror each other, every column has straight
    /// edges, and the margins to the side and bottom edges match.
    func testLargeScreensAreMirroredAndAligned() {
        let cases: [(CGSize, Bool)] = [(CGSize(width: 1210, height: 834), false), (CGSize(width: 951, height: 669), false),
                                       (CGSize(width: 669, height: 475.5), true), (CGSize(width: 466, height: 309), true)]
        for (size, separate) in cases {
            let pad = makePad(.playStation, size, separate: separate)
            for (left, right) in [("L1", "R1"), ("L2", "R2"), ("Left", "Circle"), ("Right", "Square"), ("Up", "Triangle"),
                                  ("Down", "Cross"), ("LeftStick", "RightStick"), ("L3", "R3")] {
                let a = pad.frame(ofControl: left), b = pad.frame(ofControl: right)
                XCTAssertEqual(a.minX, size.width - b.maxX, accuracy: 0.5, "\(left) mirrors \(right) at \(size)")
                XCTAssertEqual(a.midY, b.midY, accuracy: 0.5, "\(left) level with \(right) at \(size)")
                XCTAssertEqual(a.width, b.width, accuracy: 0.5)
            }
            let l1 = pad.frame(ofControl: "L1"), stick = pad.frame(ofControl: "LeftStick")
            XCTAssertEqual(l1.minX, pad.frame(ofControl: "Left").minX, accuracy: 0.5, "one left edge at \(size)")
            XCTAssertEqual(pad.frame(ofControl: "L2").maxX, pad.frame(ofControl: "Right").maxX, accuracy: 0.5)
            XCTAssertEqual(stick.midX, pad.frame(ofControl: "Up").midX, accuracy: 0.5, "stick under the D-pad at \(size)")
            XCTAssertGreaterThanOrEqual(size.height - stick.maxY, l1.minX - 0.5, "bottom margin at \(size)")
            XCTAssertLessThan(size.height - stick.maxY, 100, "\(size)")
            if size.width < 600 { continue }
            let racing = makePad(.racing, size, separate: separate, title: "BLES00682")
            let steering = racing.frame(ofControl: "Steering"), gas = racing.frame(ofControl: "Gas")
            XCTAssertEqual(steering.minX, size.width - gas.maxX, accuracy: 3, "\(size)")
            XCTAssertEqual(steering.maxY, gas.maxY, accuracy: 3, "\(size)")
            XCTAssertEqual(steering.midX, racing.frame(ofControl: "Up").midX, accuracy: 0.5, "\(size)")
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
            XCTAssertGreaterThan(gas.height, 1.5 * brake.height, "the accelerator is the long pedal at \(size)")
            XCTAssertGreaterThan(gas.width, 55, "a large pedal at \(size)")
            XCTAssertEqual(gas.maxY, brake.maxY, accuracy: 0.5)
            XCTAssertLessThan(steering.midX, size.width / 2, "steering on the left at \(size)")
            XCTAssertEqual(steering.width, steering.height, accuracy: 0.5, "the stick is the default at \(size)")
            XCTAssertGreaterThan(steering.maxY, size.height * 0.85, "steering low at \(size)")
            for name in ["Triangle", "Square", "L1", "R2", "L3", "R3", "Pause", "LeftStick", "RightStick"] {
                XCTAssertTrue(pad.frame(ofControl: name).isNull, "\(name) has no place in Racing")
            }
            // Select, the menu and Start: top middle, in that order.
            let select = pad.frame(ofControl: "Select"), menu = pad.frame(ofControl: "Menu")
            let start = pad.frame(ofControl: "Start")
            XCTAssertEqual(menu.midX, size.width / 2, accuracy: 1, "menu in the middle at \(size)")
            XCTAssertLessThan(select.maxX, menu.minX + 1)
            XCTAssertGreaterThan(start.minX, menu.maxX - 1)
            XCTAssertEqual(select.midY, menu.midY, accuracy: 0.5)
            XCTAssertEqual(start.midY, menu.midY, accuracy: 0.5)
            XCTAssertLessThan(menu.maxY, size.height * 0.25, "top middle at \(size)")
        }
    }

    func testEachSteeringStyle() {
        for (size, separate) in [(phone, false), (fold, true)] {
            var frames: [String: CGRect] = [:]
            for style in steeringStyles {
                withRacing(RGPRacingSteeringKey, style) {
                    let pad = makePad(.racing, size, separate: separate, title: "BLES00682")
                    frames[style] = pad.frame(ofControl: "Steering")
                    let arrows = ["Steer left", "Steer right"].map { pad.frame(ofControl: $0) }
                    XCTAssertEqual(arrows.allSatisfy { !$0.isNull }, style == "arrows", "\(style) at \(size)")
                }
            }
            XCTAssertGreaterThan(frames["slider"]!.width, 3 * frames["slider"]!.height, "slider is horizontal at \(size)")
            XCTAssertEqual(frames["wheel"]!.width, frames["wheel"]!.height, accuracy: 0.5)
            XCTAssertGreaterThan(frames["arrows"]!.width, 1.5 * frames["arrows"]!.height, "arrows side by side at \(size)")
        }
    }

    /// Shape buttons are on the right, as on a real controller.
    func testShapeButtonsNeverOnTheLeft() {
        let shapes = RGPButton.cross.rawValue | RGPButton.circle.rawValue | RGPButton.square.rawValue
            | RGPButton.triangle.rawValue
        let controls: [(String, RGPRacingControl)] = [
            ("Gas", .gas), ("Brake", .brake), ("Handbrake", .handbrake), ("Nitro", .nitro), ("Camera", .camera),
            ("Look back", .lookBack), ("Gear up", .gearUp), ("Gear down", .gearDown), ("Extra", .extra),
            ("Accept", .accept), ("Back", .back),
        ]
        let titles: [String?] = [nil, "high-stakes", "SLUS_203.62", "SLES_535.59", "BLES00175", "BLES00682", "BLES01894"]
        for (size, separate) in [(phone, false), (portrait, true), (fold, true)] {
            for title in titles {
                // Gear down on Triangle must leave the top-left corner too.
                withRacing("\(RGPRacingButtonKey(.gearDown)).\(title ?? "")", "triangle") {
                    let pad = makePad(.racing, size, separate: separate, title: title)
                    for (name, control) in controls {
                        let rect = pad.frame(ofControl: name)
                        if rect.isNull || RGPRacingButtonForTitle(RGPRacingMapForTitle(title), title, control) & shapes == 0 {
                            continue
                        }
                        XCTAssertGreaterThan(rect.minX, size.width / 2, "\(name) on the left, \(title ?? "-") at \(size)")
                    }
                }
            }
        }
    }

    /// The player can move a control to any button, or take it off the screen.
    func testRemapping() {
        let title = "BLES00175"
        withRacing("\(RGPRacingButtonKey(.gas)).\(title)", "r1") {
            XCTAssertEqual(RGPRacingButtonForTitle(RGPRacingMapForTitle(title), title, .gas), RGPButton.R1.rawValue)
            XCTAssertEqual(RGPRacingButtonForTitle(RGPRacingMapForTitle("BLES00682"), "BLES00682", .gas),
                           RGPButton.R2.rawValue, "another game keeps its own")
        }
        withRacing("\(RGPRacingButtonKey(.nitro)).\(title)", "off") {
            XCTAssertTrue(makePad(.racing, phone, title: title).frame(ofControl: "Nitro").isNull)
        }
        withRacing("\(RGPRacingButtonKey(.pause)).\(title)", "cross") {
            XCTAssertEqual(RGPRacingButtonForTitle(RGPRacingMapForTitle(title), title, .pause), RGPButton.start.rawValue,
                           "pause always follows the game")
        }
        XCTAssertEqual(RGPButtonTag(RGPButton.R2.rawValue), "R2")
        XCTAssertEqual(RGPButtonTag(RGPButton.cross.rawValue), "✕")
    }

    func testRacingShowsOnlyTheGamesControls() {
        // Hot Pursuit 2010 has no gears in its default scheme.
        let hp = makePad(.racing, phone, title: "BLES00950")
        XCTAssertTrue(hp.frame(ofControl: "Gear up").isNull)
        XCTAssertFalse(hp.frame(ofControl: "Nitro").isNull)
        // An unknown title still gets pedals, steering, Select and Start.
        let other = makePad(.racing, phone, title: "SLUS_999.99")
        for name in ["Gas", "Brake", "Select", "Start", "Steering", "Menu"] {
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
                                       (CGSize(width: 1133, height: 744), false), (CGSize(width: 1376, height: 1032), false),
                                       (CGSize(width: 1032, height: 700), true),
                                       (CGSize(width: 667, height: 375), false),
                                       (portrait, true), (fold, true), (tablet, true),
                                       (CGSize(width: 951, height: 669), false), (CGSize(width: 669, height: 475.5), true),
                                       (CGSize(width: 466, height: 339), true), (CGSize(width: 466, height: 309), true),
                                       (CGSize(width: 678, height: 466), false)]
        let titles: [String?] = [nil, "high-stakes", "SLUS_203.62", "SLES_535.59", "BLES00175", "BLES01894"]
        var racing: [(String, Any)] = steeringStyles.map { (RGPRacingSteeringKey, $0) }
        racing += [(RGPRacingSizeKey, 115), (RGPRacingSizeKey, 90)]
        for (size, separate) in sizes {
            for layout in [RGPTouchLayout.playStation, .xbox, .racing] {
                let cases: [(String?, (String, Any))] = layout == .racing
                    ? titles.flatMap { t in racing.map { (t, $0) } } : [(nil, (RGPRacingTagsKey, true))]
                for (title, setting) in cases {
                    UserDefaults.standard.set(setting.1, forKey: setting.0)
                    defer { UserDefaults.standard.removeObject(forKey: setting.0) }
                    let pad = makePad(layout, size, separate: separate, title: title)
                    let bounds = CGRect(origin: .zero, size: size)
                    let names = layout == .racing ? racingNames : classicNames
                    let rects = names.map { ($0, pad.frame(ofControl: $0)) }.filter { !$0.1.isNull }
                    let where_ = "layout \(layout.rawValue) \(title ?? "-") \(setting.0)=\(setting.1) at \(size)"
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
