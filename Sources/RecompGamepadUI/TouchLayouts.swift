import Foundation
import RecompGamepadCore

/// The saved touch layout choice: one global default, plus an optional choice
/// for each game. Views that show the choice observe `shared` so they redraw
/// when it changes, from any screen.
public final class TouchLayouts: ObservableObject {
    public static let shared = TouchLayouts()
    private var observer: NSObjectProtocol?

    private init() {
        observer = NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification,
                                                          object: nil, queue: .main) { [weak self] _ in
            self?.objectWillChange.send()
        }
    }

    /// The layout a game uses: its own choice, or the default.
    public func layout(for title: String?) -> RGPTouchLayout { RGPTouchLayoutForTitle(title) }

    /// Menu text: "Racing", or "Default (PlayStation)" when the game follows the default.
    /// With no title, the default itself.
    public func detail(for title: String?) -> String { RGPTouchLayoutDetail(title) }

    /// The game's next choice: Default, then the two other layouts.
    public func cycle(title: String) {
        objectWillChange.send()
        _ = RGPCycleTouchLayoutChoice(title)
    }

    /// The default for every game without its own choice.
    public func cycleDefault() {
        objectWillChange.send()
        _ = RGPCycleTouchLayoutDefault()
    }
}
