// A controller-only preview: the touch controls over a blank picture, with no
// game. It shows each layout for screenshots and lets you try the controls.
// Tap Menu to switch layout. Settings come from the environment (simctl launch
// passes SIMCTL_CHILD_ variables):
//   TOUCH_LAYOUT   playstation, xbox or racing (default playstation)
//   TOUCH_TITLE    module id or serial for the racing map, e.g. BLES00175
//   TOUCH_STICKS   0 hides the sticks, as for a digital-pad PS1 game
//   TOUCH_PORTRAIT 1 holds the app in portrait (the separate controller panel)
//   TOUCH_STEERING stick, slider, wheel or arrows: the racing steering for every game
//   PREVIEW_MENU   ps1, ps2 or ps3 shows that console's menu with made-up rows instead
//   PREVIEW_PAUSE  1 shows the menu that opens over a game
//   TOUCH_PHONEPAD 1 opens "Controller for Apple TV" (see Tools/PhonePadHarness for a TV)
import SwiftUI
import PSTouchUI
import PSTouchCore
import PSTouchLauncher

private let env = ProcessInfo.processInfo.environment

final class Orientation: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        env["PREVIEW_MENU"] != nil ? .all : env["TOUCH_PORTRAIT"] == "1" ? .portrait : .landscape
    }
}

@main
struct TouchPreview: App {
    @UIApplicationDelegateAdaptor(Orientation.self) private var orientation
    init() {
        if let steering = env["TOUCH_STEERING"] { UserDefaults.standard.set(steering, forKey: RGPRacingSteeringKey) }
    }
    var body: some Scene {
        WindowGroup {
            switch env["PREVIEW_MENU"] {
            case "ps1": MenuPreview(console: .ps1)
            case "ps2": MenuPreview(console: .ps2)
            case "ps3": MenuPreview(console: .ps3)
            default: PreviewScreen()
            }
        }
    }
}

struct PreviewScreen: View {
    @State private var layout: RGPTouchLayout = {
        switch env["TOUCH_LAYOUT"] {
        case "xbox": return .xbox
        case "racing": return .racing
        default: return .playStation
        }
    }()
    @State private var input = "No input"
    private let title = env["TOUCH_TITLE"]
    private let sticks = env["TOUCH_STICKS"] != "0"

    private var caption: String {
        var text = RGPTouchLayoutName(layout)
        if layout == .racing { text += " · " + String(cString: RGPRacingMapForTitle(title).pointee.name) }
        if !sticks { text += " · no sticks" }
        return text
    }

    var body: some View {
        GameControllerSurface {
            ZStack {
                LinearGradient(colors: [Color(white: 0.22), Color(white: 0.1)], startPoint: .top, endPoint: .bottom)
                VStack(spacing: 6) {
                    Text("Touch controls preview").font(.headline)
                    Text(caption).font(.subheadline)
                    Text("No game running").font(.caption).opacity(0.7)
                    Text(input).font(.caption.monospacedDigit()).opacity(0.7)
                }.foregroundStyle(.white)
            }
            .aspectRatio(4.0 / 3.0, contentMode: .fit)
        } controls: { separate in
            TouchController(separatePanel: separate, layout: layout, title: title, sticks: sticks,
                            onInput: { buttons, lx, ly, rx, ry in
                let text = String(format: "buttons %04x  L %d,%d  R %d,%d", buttons, lx, ly, rx, ry)
                DispatchQueue.main.async { input = text }
            }) {
                layout = RGPTouchLayout(rawValue: (layout.rawValue + 1) % Int(RGPTouchLayoutCount)) ?? .playStation
            }
        }
        .ignoresSafeArea()
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .task {
            guard env["TOUCH_PHONEPAD"] == "1" else { return }
            try? await Task.sleep(nanoseconds: 500_000_000)
            PhonePad.presentController()
        }
    }
}

/// A console's menu with sample games and settings that really change.
struct MenuPreview: View {
    let console: ConsoleGeneration
    @State private var chosen: [String: Int] = ["scale": 1, "fx": 1, "layout": 2]
    @State private var message = ""
    private let pause = env["PREVIEW_PAUSE"] == "1"

    private var games: [String] {
        switch console {
        case .ps1: return ["Need for Speed", "Need for Speed II", "Need for Speed III: Hot Pursuit", "Need for Speed: High Stakes", "Need for Speed: Porsche"]
        case .ps2: return ["Need for Speed: Hot Pursuit 2", "Need for Speed: Underground", "Need for Speed: Underground 2", "Need for Speed: Most Wanted"]
        case .ps3: return ["Need for Speed: Hot Pursuit", "Need for Speed: Most Wanted", "Need for Speed: The Run"]
        }
    }

    private func setting(_ id: String, _ title: String, _ group: String, _ icon: String, _ values: [String]) -> LauncherItem {
        let now = chosen[id] ?? 0
        return LauncherItem(id, title, detail: values[now], icon: icon, group: group, choices: values, chosen: now,
                            choose: { chosen[id] = $0 }, action: { chosen[id] = (now + 1) % values.count })
    }

    private var rows: [LauncherItem] {
        let settings = [
            setting("scale", "Render resolution", "Graphics", "display", ["Original", "2x", "3x", "4x"]),
            setting("fx", "MetalFX", "Graphics", "sparkles", ["Off", "Spatial"]),
            setting("stats", "Performance stats", "Graphics", "speedometer", ["Off", "On"]),
            setting("layout", "Touch controls", "Controls", "gamecontroller", ["PlayStation", "Xbox-style", "Racing"]),
            setting("steering", "Steering", "Controls", "steeringwheel", ["Stick", "Slider", "Wheel", "Arrows"]),
        ]
        if pause {
            return [.returnToGame { message = "Return to game" }, .quitGame { message = "Quit game" }] + settings
        }
        return games.enumerated().map { i, name in
            LauncherItem("game-\(i)", "Play \(name)", detail: "Ready to play", playable: true) { message = "Play \(name)" }
        } + [LauncherItem("import", "Import a game", icon: "plus.circle") { message = "Import" }] + settings + [
            LauncherItem("sync-saves", "Sync saves", detail: "iCloud", icon: "arrow.triangle.2.circlepath", group: "System") {},
            LauncherItem("storage-0", "Delete \(games[0])", detail: "1.2 GB", icon: "trash", group: "Storage") {},
            LauncherItem("storage-free", "Free space", detail: "84 GB left on this device", icon: "internaldrive", group: "Storage"),
        ]
    }

    var body: some View {
        ConsoleLauncher(console, title: pause ? games[1] : "", items: rows, message: message, menu: pause)
    }
}
