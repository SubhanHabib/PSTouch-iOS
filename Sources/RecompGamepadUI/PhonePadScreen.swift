#if os(iOS)
import SwiftUI
import UIKit
import RecompGamepadCore
import RecompLauncherUI

public extension PhonePad {
    /// Shows the touch controller full screen and sends it to the Apple TV.
    @MainActor static func presentController() {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
                .first(where: { $0.activationState == .foregroundActive }),
              var top = scene.keyWindow?.rootViewController else { return }
        while let next = top.presentedViewController { top = next }
        let host = PhonePadHost(rootView: AnyView(EmptyView()))
        host.rootView = AnyView(PhonePadScreen { [weak host] in host?.dismiss(animated: true) })
        host.modalPresentationStyle = .fullScreen
        top.present(host, animated: true)
    }
}

public extension PhonePad {
    /// True when Info.plist lists `_nfspad._udp` in NSBonjourServices. Without it
    /// iOS won't browse for the TV, so the launcher leaves the row out.
    static var isDeclared: Bool {
        (Bundle.main.object(forInfoDictionaryKey: "NSBonjourServices") as? [String])?.contains(serviceType) ?? false
    }
}

public extension LauncherItem {
    /// "Controller for Apple TV", for the launcher's Controls on iPhone and iPad.
    static var phoneController: LauncherItem {
        LauncherItem("phone-controller", "Controller for Apple TV", detail: "Use this phone as the pad",
                     icon: "appletv", group: "Controls") { Task { @MainActor in PhonePad.presentController() } }
    }
}

/// Keeps the home indicator and edge swipes out of the way while driving.
private final class PhonePadHost: UIHostingController<AnyView> {
    override var prefersHomeIndicatorAutoHidden: Bool { true }
    override var preferredScreenEdgesDeferringSystemGestures: UIRectEdge { .all }
    override var prefersStatusBarHidden: Bool { true }
}

private final class PhonePadModel: ObservableObject {
    let sender = PhonePadSender()
    @Published var status = "Looking for Apple TV…"
    @Published var title: String?

    func start() {
        sender.onChange = { [weak self] state, stats, title in
            guard let self else { return }
            switch state {
            case .searching: self.status = "Looking for Apple TV…"
            case .connecting(let tv): self.status = "Connecting to \(tv)…"
            case .connected(let tv):
                let trip = stats.echoed == 0 ? "" : String(format: " · %.0f ms", stats.median)
                let lost = stats.lost == 0 ? "" : " · \(stats.lost) lost"
                let via = PhonePad.Link.allCases.filter(stats.links.contains).map(\.label).joined(separator: " + ")
                self.status = tv + " · " + via + trip + lost
            }
            let game = title.isEmpty ? nil : title
            if game != self.title { self.title = game }
        }
        sender.start()
    }

    func stop() { sender.stop() }
}

private struct PhonePadScreen: View {
    let close: () -> Void
    @StateObject private var model = PhonePadModel()
    @State private var asking = false

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.black
            PhonePadControls(title: model.title, sender: model.sender) { asking = true }
            Text(model.status)
                .font(.caption.monospacedDigit())
                .foregroundStyle(.white.opacity(0.55))
                .padding(.bottom, 12)
                .allowsHitTesting(false)
        }
        .ignoresSafeArea()
        .confirmationDialog("Controller for Apple TV", isPresented: $asking, titleVisibility: .visible) {
            Button("Stop Controller", role: .destructive, action: close)
        }
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            model.start()
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            model.stop()
        }
    }
}

/// The game's touch controller, sent to the TV instead of a local game.
/// The TV names the game on screen, so its saved layout and racing buttons follow.
private struct PhonePadControls: UIViewRepresentable {
    let title: String?
    let sender: PhonePadSender
    let menu: () -> Void

    func makeUIView(context: Context) -> RGPControllerView {
        let pad = RGPControllerView(frame: .zero)
        pad.onInput = { [sender] buttons, lx, ly, rx, ry in sender.update(buttons: buttons, axes: [lx, ly, rx, ry]) }
        pad.onPressure = { [sender] pressure in sender.update(l2: pressure[12], r2: pressure[13]) }
        return pad
    }

    func updateUIView(_ pad: RGPControllerView, context: Context) {
        pad.onMenu = menu
        pad.separatePanel = false
        pad.sticks = true
        pad.menuOnly = false
        if !pad.followsSavedLayout || pad.titleID != title { pad.followSavedLayout(forTitle: title) }
    }

    static func dismantleUIView(_ pad: RGPControllerView, coordinator: ()) { pad.resetTouches() }
}
#endif
