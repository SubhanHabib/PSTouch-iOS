import SwiftUI
import RecompGamepadCore

public struct TouchController {
    private let separatePanel: Bool
    private let menuOnly: Bool
    private let inactive: Bool
    private let labels: [String: String]
    private let onInput: RGPInputHandler
    private let onMenu: () -> Void

    public init(separatePanel: Bool, menuOnly: Bool = false, inactive: Bool = false,
                labels: [String: String] = [:], onInput: @escaping RGPInputHandler,
                onMenu: @escaping () -> Void) {
        self.separatePanel = separatePanel
        self.menuOnly = menuOnly
        self.inactive = inactive
        self.labels = labels
        self.onInput = onInput
        self.onMenu = onMenu
    }

    @MainActor private func update(_ pad: RGPControllerView) {
        pad.onInput = onInput
        pad.onMenu = onMenu
        pad.separatePanel = separatePanel
        pad.menuOnly = menuOnly
        #if os(iOS)
        pad.buttonLabels = labels
        #endif
        if pad.isHidden != inactive {
            pad.resetTouches()
            pad.isHidden = inactive
        }
    }
}

#if os(iOS)
extension TouchController: UIViewRepresentable {
    public func makeUIView(context: Context) -> RGPControllerView { RGPControllerView(frame: .zero) }
    public func updateUIView(_ pad: RGPControllerView, context: Context) { update(pad) }
    public static func dismantleUIView(_ pad: RGPControllerView, coordinator: ()) { pad.resetTouches() }
}
#else
extension TouchController: NSViewRepresentable {
    public func makeNSView(context: Context) -> RGPControllerView { RGPControllerView(frame: .zero) }
    public func updateNSView(_ pad: RGPControllerView, context: Context) { update(pad) }
    public static func dismantleNSView(_ pad: RGPControllerView, coordinator: ()) { pad.resetTouches() }
}
#endif
