import Foundation
import RecompGamepadCore
import RecompLauncherUI

/// The menu rows for `GameSettings.shared`: the same settings in the launcher
/// (before a game) and in the pause menu (during a game). Observe `shared` in
/// the view that builds the rows so they redraw after a change.
///
/// ```swift
/// // Once, at launch:
/// let scale = GameSetting(key: "renderScale", title: "Render resolution",
///                         values: [1, 2, 3], labels: ["1×", "2×", "3×"], defaultValue: 2)
/// scale.didChange = { value, _ in renderer.scale = (value as? Int) ?? 2 }
/// GameSettings.shared.add(scale)
/// // Launcher settings:
/// rows += LauncherItem.settings(title: nil, inGame: false)
/// // Pause menu:
/// [.returnToGame { menu = false }] + LauncherItem.settings(title: gameID, inGame: true) + [.quitGame { ... }]
/// ```
public final class SettingsMenu: ObservableObject {
    public static let shared = SettingsMenu()
    private var observers: [NSObjectProtocol] = []

    private init() {
        for name in [Notification.Name.RGPGameSettingsDidChange, .RGPTouchLayoutDidChange] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.objectWillChange.send()
            })
        }
    }

    /// Rows for every visible setting. `title` is the game's id in its pause
    /// menu (for perGame settings) and nil in the launcher.
    public func rows(title: String?, inGame: Bool) -> [LauncherItem] {
        GameSettings.shared.rows(forTitle: title, inGame: inGame).compactMap { row in
            guard let id = row["id"] as? String, let name = row["title"] as? String else { return nil }
            return LauncherItem(id, name, detail: row["detail"] as? String ?? "",
                                icon: row["icon"] as? String ?? "slider.horizontal.3",
                                group: row["group"] as? String ?? "Graphics",
                                choices: row["values"] as? [String] ?? [],
                                chosen: (row["value"] as? NSNumber)?.intValue ?? -1,
                                choose: { [weak self] index in
                                    self?.objectWillChange.send()
                                    GameSettings.shared.choose(index, forRow: id, title: title, inGame: inGame)
                                }) { [weak self] in
                self?.objectWillChange.send()
                GameSettings.shared.selectNext(forRow: id, title: title, inGame: inGame)
            }
        }
    }
}

public extension LauncherItem {
    /// Every setting in `GameSettings.shared`, with the built-in touch controls
    /// and performance stats rows. See `SettingsMenu`. On iPhone and iPad the
    /// launcher also gets "Controller for Apple TV" (see `PhonePad`) when the
    /// app declares `_nfspad._udp` in NSBonjourServices.
    static func settings(title: String?, inGame: Bool) -> [LauncherItem] {
        var rows = SettingsMenu.shared.rows(title: title, inGame: inGame)
        #if os(iOS)
        if !inGame && PhonePad.isDeclared { rows.append(.phoneController) }
        #endif
        return rows
    }
}
