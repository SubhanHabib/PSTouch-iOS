// A controller-only preview: the touch controls over a blank picture, with no
// game. It shows each layout for screenshots and lets you try the controls.
// Tap Menu to switch layout. Settings come from the environment (simctl launch
// passes SIMCTL_CHILD_ variables):
//   TOUCH_LAYOUT   playstation, xbox or racing (default playstation)
//   TOUCH_TITLE    module id or serial for the racing map, e.g. BLES00175
//   TOUCH_STICKS   0 hides the sticks, as for a digital-pad PS1 game
//   TOUCH_PORTRAIT 1 holds the app in portrait (the separate controller panel)
//   TOUCH_STEERING stick, slider, wheel or arrows: the racing steering for every game
//   TOUCH_PHONEPAD 1 opens "Controller for Apple TV" (see Tools/PhonePadHarness for a TV)
import SwiftUI
import RecompGamepadUI
import RecompGamepadCore

private let env = ProcessInfo.processInfo.environment

final class Orientation: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        env["TOUCH_PORTRAIT"] == "1" ? .portrait : .landscape
    }
}

@main
struct TouchPreview: App {
    @UIApplicationDelegateAdaptor(Orientation.self) private var orientation
    init() {
        if let steering = env["TOUCH_STEERING"] { UserDefaults.standard.set(steering, forKey: RGPRacingSteeringKey) }
    }
    var body: some Scene { WindowGroup { PreviewScreen() } }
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
