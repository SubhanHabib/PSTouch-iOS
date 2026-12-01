import Foundation
import RecompGamepadCore
import RecompLauncherUI

/// The saved touch layout choice: one global default, plus an optional choice
/// for each game. Views that show the choice observe `shared` so they redraw
/// when it changes, from any screen.
public final class TouchLayouts: ObservableObject {
    public static let shared = TouchLayouts()
    private var observer: NSObjectProtocol?

    private init() {
        observer = NotificationCenter.default.addObserver(forName: .RGPTouchLayoutDidChange,
                                                          object: nil, queue: .main) { [weak self] _ in
            self?.objectWillChange.send()
        }
    }

    /// The layout a game uses: its own choice, or the default.
    public func layout(for title: String?) -> RGPTouchLayout { RGPTouchLayoutForTitle(title) }

    /// Menu text: "Racing", or "Default (PlayStation)" when the game follows the default.
    /// With no title, the default itself.
    public func detail(for title: String?) -> String { RGPTouchLayoutDetail(title) }

    /// The next choice. With a title: that game's Default, then the two other
    /// layouts. With nil: the default for every game.
    public func select(title: String?) {
        objectWillChange.send()
        RGPTouchLayoutMenuSelect(title)
    }
}

public extension LauncherItem {
    /// The "Touch controls" menu row. Pass nil in the launcher settings (the
    /// default for every game) and the game's module id or serial in its
    /// in-game menu (that game's own choice). Observe `TouchLayouts.shared` in
    /// the view that builds the rows so the row redraws after a change.
    static func touchControls(title: String?, group: String = "Game") -> LauncherItem {
        LauncherItem("touch", RGPTouchLayoutMenuTitle + ": " + RGPTouchLayoutDetail(title),
                     detail: RGPTouchLayoutMenuHint(title), icon: RGPTouchLayoutMenuIcon, group: group) {
            TouchLayouts.shared.select(title: title)
        }
    }
}
