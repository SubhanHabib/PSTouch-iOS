import XCTest
import RecompGamepadCore

final class GameSettingsTests: XCTestCase {
    private let settings = GameSettings.shared
    private let game = "SLUS-TEST"
    private var changes: [(String, Any?)] = []
    private var savedStats: Any?

    override func setUp() {
        savedStats = UserDefaults.standard.object(forKey: RGPPerformanceStatsKey)
        UserDefaults.standard.removeObject(forKey: RGPPerformanceStatsKey)
        let scale = GameSetting(key: "test.scale", title: "Render resolution",
                                values: [1, 2, 3], labels: ["1×", "2×", "3×"], defaultValue: 2)
        scale.note = { _, title in title == nil ? "after the app restarts" : nil }
        scale.didChange = { [unowned self] value, title in changes.append(("scale", value)) }
        settings.add(scale)
        let filter = GameSetting(key: "test.filter", title: "Filter",
                                 values: ["sharp", "smooth"], labels: ["Sharp", "Smooth"], defaultValue: "sharp")
        filter.perGame = true
        filter.group = "Picture"
        settings.add(filter)
        let hidden = GameSetting(key: "test.hidden", title: "Hidden", values: [false, true],
                                 labels: ["Off", "On"], defaultValue: false)
        hidden.visible = { title in title != nil }
        hidden.inGame = true
        settings.add(hidden)
        let launcherOnly = GameSetting(key: "test.launcher", title: "Launcher only", values: ["a"],
                                       labels: ["A"], defaultValue: "a")
        launcherOnly.inGame = false
        launcherOnly.group = "Picture"
        settings.add(launcherOnly)
    }

    override func tearDown() {
        for key in ["test.scale", "test.filter", "test.hidden", "test.launcher"] {
            settings.removeSetting(forKey: key)
            UserDefaults.standard.removeObject(forKey: key)
        }
        UserDefaults.standard.removeObject(forKey: "test.filter.\(game)")
        UserDefaults.standard.set(savedStats, forKey: RGPPerformanceStatsKey)
    }

    private func ids(_ rows: [[String: Any]]) -> [String] { rows.compactMap { $0["id"] as? String } }
    private func row(_ id: String, _ title: String?, inGame: Bool) -> [String: Any] {
        settings.rows(forTitle: title, inGame: inGame).first { $0["id"] as? String == id } ?? [:]
    }

    func testRowsInGroupOrderWithBuiltInsLast() {
        let launcher = ids(settings.rows(forTitle: nil, inGame: false))
        // Graphics (host, then built-in stats), then Picture. "Hidden" needs a game.
        XCTAssertEqual(launcher.filter { $0.hasPrefix("test.") || $0 == RGPPerformanceStatsKey },
                       ["test.scale", RGPPerformanceStatsKey, "test.filter", "test.launcher"])
        let inGame = ids(settings.rows(forTitle: game, inGame: true))
        XCTAssertEqual(inGame.filter { $0.hasPrefix("test.") || $0 == RGPPerformanceStatsKey },
                       ["test.scale", "test.hidden", RGPPerformanceStatsKey, "test.filter"])
    }

    func testValuesKeepTheirTypes() {
        XCTAssertEqual(settings.value(forKey: "test.scale", title: nil) as? Int, 2)
        settings.selectNext(forRow: "test.scale", title: nil, inGame: false)
        XCTAssertEqual(UserDefaults.standard.integer(forKey: "test.scale"), 3)
        XCTAssertEqual(changes.last?.1 as? Int, 3)
        settings.selectNext(forRow: "test.scale", title: game, inGame: true)
        XCTAssertEqual(UserDefaults.standard.integer(forKey: "test.scale"), 1, "not perGame: one value for every game")
        XCTAssertEqual(row("test.scale", nil, inGame: false)["detail"] as? String, "1× · after the app restarts")
        XCTAssertEqual(row("test.scale", game, inGame: true)["detail"] as? String, "1×")
    }

    func testStatsReadTheSharedBool() {
        XCTAssertEqual(row(RGPPerformanceStatsKey, nil, inGame: false)["detail"] as? String, "Off")
        UserDefaults.standard.set(true, forKey: RGPPerformanceStatsKey)   // as @AppStorage saves it
        XCTAssertEqual(row(RGPPerformanceStatsKey, game, inGame: true)["value"] as? Int, 1)
        settings.selectNext(forRow: RGPPerformanceStatsKey, title: game, inGame: true)
        XCTAssertEqual(UserDefaults.standard.object(forKey: RGPPerformanceStatsKey) as? Bool, false)
    }

    func testPerGameChoice() {
        XCTAssertEqual(settings.label(forKey: "test.filter", title: game), "Default (Sharp)")
        let inGame = row("test.filter", game, inGame: true)
        XCTAssertEqual(inGame["values"] as? [String], ["Default (Sharp)", "Sharp", "Smooth"])
        XCTAssertEqual(inGame["value"] as? Int, 0)
        // Default, then each value that differs from the default.
        settings.selectNext(forRow: "test.filter", title: game, inGame: true)
        XCTAssertEqual(settings.value(forKey: "test.filter", title: game) as? String, "smooth")
        XCTAssertNil(UserDefaults.standard.object(forKey: "test.filter"), "the launcher value is untouched")
        settings.selectNext(forRow: "test.filter", title: game, inGame: true)
        XCTAssertNil(UserDefaults.standard.object(forKey: "test.filter.\(game)"))
        // Picking from the list; index 0 goes back to Default.
        settings.choose(1, forRow: "test.filter", title: game, inGame: true)
        XCTAssertEqual(UserDefaults.standard.string(forKey: "test.filter.\(game)"), "sharp")
        XCTAssertEqual(row("test.filter", game, inGame: true)["value"] as? Int, 1)
        settings.choose(0, forRow: "test.filter", title: game, inGame: true)
        XCTAssertNil(UserDefaults.standard.object(forKey: "test.filter.\(game)"))
        // The launcher row sets the default that games follow.
        settings.selectNext(forRow: "test.filter", title: nil, inGame: false)
        XCTAssertEqual(settings.label(forKey: "test.filter", title: game), "Default (Smooth)")
        XCTAssertEqual(row("test.filter", nil, inGame: false)["values"] as? [String], ["Sharp", "Smooth"])
    }

    func testActionStrings() {
        XCTAssertTrue(settings.handleAction("test.scale=0", title: nil, inGame: false))
        XCTAssertEqual(UserDefaults.standard.integer(forKey: "test.scale"), 1)
        XCTAssertTrue(settings.handleAction("test.scale", title: nil, inGame: false))
        XCTAssertEqual(UserDefaults.standard.integer(forKey: "test.scale"), 2)
        XCTAssertFalse(settings.handleAction("resume", title: game, inGame: true))
        XCTAssertFalse(settings.handleAction("test.scale=9", title: nil, inGame: false))
    }

    func testBadSavedValueFallsBack() {
        UserDefaults.standard.set(7, forKey: "test.scale")
        XCTAssertEqual(settings.value(forKey: "test.scale", title: nil) as? Int, 2)
        XCTAssertEqual(settings.label(forKey: "test.scale", title: nil), "2×")
    }

    func testNotification() {
        let seen = expectation(forNotification: .RGPGameSettingsDidChange, object: nil) { note in
            note.userInfo?[RGPGameSettingKeyInfo] as? String == "test.filter"
                && note.userInfo?[RGPGameSettingTitleInfo] as? String == self.game
        }
        settings.selectNext(forRow: "test.filter", title: game, inGame: true)
        wait(for: [seen], timeout: 1)
    }
}
