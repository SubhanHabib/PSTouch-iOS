import SwiftUI
import RecompGamepadCore

public struct TouchController {
    private let separatePanel: Bool
    private let menuOnly: Bool
    private let inactive: Bool
    private let labels: [String: String]
    private let layout: RGPTouchLayout
    private let title: String?
    private let sticks: Bool
    private let onInput: RGPInputHandler
    private let onMenu: () -> Void

    /// `layout` picks the arrangement (see `TouchLayouts`). `title` is the game's
    /// module id or serial, which picks the racing map. `sticks: false` hides
    /// both sticks with L3 and R3, for games on a digital pad.
    public init(separatePanel: Bool, menuOnly: Bool = false, inactive: Bool = false,
                labels: [String: String] = [:], layout: RGPTouchLayout = .playStation,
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
        pad.titleID = title
        pad.sticks = sticks
        pad.touchLayout = layout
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
