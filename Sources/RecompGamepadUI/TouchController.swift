import SwiftUI
import RecompGamepadCore

public struct TouchController {
    private let separatePanel: Bool
    private let menuOnly: Bool
    private let inactive: Bool
    private let labels: [String: String]
    private let layout: RGPTouchLayout?
    private let title: String?
    private let sticks: Bool
    private let onInput: RGPInputHandler
    private let onMenu: () -> Void

    /// `title` is the game's module id or serial. The controller shows the
    /// player's saved layout for it and that game's racing buttons, and follows
    /// changes made in the menus. `layout` forces one arrangement instead.
    /// `sticks: false` hides both sticks with L3 and R3, for games on a digital pad.
    public init(separatePanel: Bool, menuOnly: Bool = false, inactive: Bool = false,
                labels: [String: String] = [:], layout: RGPTouchLayout? = nil,
                title: String? = nil, sticks: Bool = true, onInput: @escaping RGPInputHandler,
                onMenu: @escaping () -> Void) {
        self.separatePanel = separatePanel
        self.menuOnly = menuOnly
        self.inactive = inactive
        self.labels = labels
        self.layout = layout
        self.title = title
        self.sticks = sticks
        self.onInput = onInput
        self.onMenu = onMenu
    }

    @MainActor private func update(_ pad: RGPControllerView) {
        pad.onInput = onInput
        pad.onMenu = onMenu
        pad.separatePanel = separatePanel
        if let layout {
            pad.titleID = title
            pad.touchLayout = layout
        } else {
            pad.followSavedLayout(forTitle: title)
        }
        pad.sticks = sticks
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

#if os(iOS) || os(tvOS)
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
