import GameController
import SwiftUI

/// What a pad, a keyboard or the Apple TV remote can ask of a menu.
enum MenuKey: Int, CaseIterable { case left, right, up, down, enter, back, extra }

/// A drag over a menu, from a finger or a trackpad. `end` is where the momentum would carry it.
struct MenuDrag {
    var start: CGPoint
    var move: CGSize
    var end: CGSize
    /// A quick flick sideways, whatever its length.
    var flicked: Bool { abs(end.width - move.width) > 75 && (end.width - move.width) * move.width > 0 }
}

extension View {
    /// Sends the pad's, keyboard's and remote's buttons to `send`. `leaves` is true when Back has
    /// nothing to do here, so that the Apple TV's Menu button goes to the Home Screen.
    func menuInput(leaves: Bool = false, _ send: @escaping (MenuKey) -> Void) -> some View {
        modifier(MenuInput(leaves: leaves, send: send))
    }

    /// Follows a finger anywhere on the view, and two fingers on a trackpad.
    /// Buttons below still take taps, but not the end of a drag.
    func menuDrag(enabled: Bool = true, changed: @escaping (MenuDrag) -> Void,
                  ended: @escaping (MenuDrag) -> Void, cancelled: @escaping () -> Void) -> some View {
        modifier(MenuDragging(enabled: enabled, changed: changed, ended: ended, cancelled: cancelled))
    }
}

/// A light tap as the cursor moves, as in the system's own pickers.
@MainActor func menuTick() {
    #if os(iOS)
    UISelectionFeedbackGenerator().selectionChanged()
    #endif
}

private struct MenuInput: ViewModifier {
    let leaves: Bool
    let send: (MenuKey) -> Void
    @State private var held = ~0            // buttons already down when the menu opens do nothing
    @State private var repeats = 0          // ticks since a direction went down
    #if os(tvOS)
    @FocusState private var focused: Bool
    #endif

    func body(content: Content) -> some View {
        #if os(tvOS)
        // The remote and every pad arrive here as focus moves.
        content.focusable().focused($focused).onAppear { focused = true }
            .onMoveCommand { way in
                switch way {
                case .left: send(.left)
                case .right: send(.right)
                case .up: send(.up)
                case .down: send(.down)
                @unknown default: break
                }
            }
            .onTapGesture { send(.enter) }
            .onPlayPauseCommand { send(.extra) }
            .onExitCommand(perform: leaves ? nil : { send(.back) })
        #else
        content
            .background { keyboard }
            .onReceive(Timer.publish(every: 0.08, on: .main, in: .common).autoconnect()) { _ in poll() }
        #endif
    }

    #if !os(tvOS)
    private var keyboard: some View {
        ZStack {
            key(.leftArrow, .left); key(.rightArrow, .right); key(.upArrow, .up); key(.downArrow, .down)
            key(.return, .enter); key(.escape, .back)
        }.opacity(0).allowsHitTesting(false).accessibilityHidden(true)
    }
    private func key(_ key: KeyEquivalent, _ sends: MenuKey) -> some View {
        Button("") { send(sends) }.keyboardShortcut(key, modifiers: [])
    }

    private func poll() {
        guard let pad = GCController.controllers().first(where: { $0.extendedGamepad != nil })?.extendedGamepad
        else { held = ~0; return }
        let stick = pad.leftThumbstick
        let sideways = abs(stick.xAxis.value) > abs(stick.yAxis.value)
        let down = [pad.dpad.left.isPressed || (sideways && stick.xAxis.value < -0.6),
                    pad.dpad.right.isPressed || (sideways && stick.xAxis.value > 0.6),
                    pad.dpad.up.isPressed || (!sideways && stick.yAxis.value > 0.6),
                    pad.dpad.down.isPressed || (!sideways && stick.yAxis.value < -0.6),
                    pad.buttonA.isPressed, pad.buttonB.isPressed, pad.buttonY.isPressed]
        let mask = down.enumerated().reduce(0) { $1.element ? $0 | (1 << $1.offset) : $0 }
        var fresh = mask & ~held
        // A direction kept down moves on by itself, after a short wait.
        repeats = mask != 0 && mask == held ? repeats + 1 : 0
        if repeats > 5, repeats % 2 == 0 { fresh |= mask & 0b1111 }
        held = mask
        for key in MenuKey.allCases where fresh & (1 << key.rawValue) != 0 { send(key) }
    }
    #endif
}

private struct MenuDragging: ViewModifier {
    let enabled: Bool
    let changed: (MenuDrag) -> Void
    let ended: (MenuDrag) -> Void
    let cancelled: () -> Void
    #if !os(tvOS)
    @GestureState private var down = false
    #endif

    func body(content: Content) -> some View {
        #if os(tvOS)
        content
        #else
        content.contentShape(Rectangle())
            .highPriorityGesture(DragGesture(minimumDistance: 8, coordinateSpace: .global)
                .updating($down) { _, state, _ in state = true }
                .onChanged { changed(MenuDrag($0)) }
                .onEnded { ended(MenuDrag($0)) }, including: enabled ? .all : .subviews)
            // A call or a system gesture can take the finger away: settle as if it had not moved.
            .onChange(of: down) { if !$0 { DispatchQueue.main.async(execute: cancelled) } }
            .background { TrackpadDrag(enabled: enabled, changed: changed, ended: ended) }
        #endif
    }
}

#if !os(tvOS)
private extension MenuDrag {
    init(_ drag: DragGesture.Value) {
        self.init(start: drag.startLocation, move: drag.translation, end: drag.predictedEndTranslation)
    }
}
#endif

#if os(iOS)
import UIKit

/// Two fingers on an iPad's trackpad, or a mouse wheel: SwiftUI's drags leave these out.
private struct TrackpadDrag: UIViewRepresentable {
    let enabled: Bool
    let changed: (MenuDrag) -> Void
    let ended: (MenuDrag) -> Void

    final class Catcher: UIView {
        var drag: TrackpadDrag?
        private lazy var pan: UIPanGestureRecognizer = {
            let pan = UIPanGestureRecognizer(target: self, action: #selector(panned))
            pan.allowedScrollTypesMask = .all
            pan.allowedTouchTypes = []          // fingers on the screen are the SwiftUI gesture's
            return pan
        }()
        override func willMove(toWindow window: UIWindow?) {
            pan.view?.removeGestureRecognizer(pan)
            window?.addGestureRecognizer(pan)
        }
        @objc private func panned() {
            guard let drag, drag.enabled else { return }
            let move = pan.translation(in: self), speed = pan.velocity(in: self)
            let value = MenuDrag(start: CGPoint(x: bounds.midX, y: bounds.midY), move: CGSize(width: move.x, height: move.y),
                                 end: CGSize(width: move.x + speed.x / 4, height: move.y + speed.y / 4))
            if pan.state == .changed { drag.changed(value) }
            else if pan.state != .began { drag.ended(value) }
        }
    }
    func makeUIView(context: Context) -> Catcher { let view = Catcher(); view.isUserInteractionEnabled = false; return view }
    func updateUIView(_ view: Catcher, context: Context) { view.drag = self }
}
#elseif os(macOS)
import AppKit

/// Two fingers on the Mac's trackpad, or a mouse wheel.
private struct TrackpadDrag: NSViewRepresentable {
    let enabled: Bool
    let changed: (MenuDrag) -> Void
    let ended: (MenuDrag) -> Void

    final class Catcher: NSView {
        var drag: TrackpadDrag?
        private var monitor: Any?
        private var move = CGSize.zero, last = CGSize.zero
        override func viewDidMoveToWindow() {
            if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                self?.scrolled(event) == true ? nil : event
            }
        }
        private func scrolled(_ event: NSEvent) -> Bool {
            guard let drag, drag.enabled, event.window === window else { return false }
            let step = CGSize(width: event.scrollingDeltaX, height: event.scrollingDeltaY)
            var value: MenuDrag {
                MenuDrag(start: CGPoint(x: bounds.midX, y: bounds.midY), move: move,
                         end: CGSize(width: move.width + last.width * 12, height: move.height + last.height * 12))
            }
            if event.phase.contains(.began) { move = .zero; last = .zero }
            if event.phase.contains(.ended) || event.phase.contains(.cancelled) { drag.ended(value) }
            else if !event.phase.isEmpty {
                move.width += step.width; move.height += step.height; last = step
                drag.changed(value)
            } else if event.momentumPhase.isEmpty, step.height != 0 {   // a wheel with notches: one row each
                move = CGSize(width: 0, height: step.height > 0 ? 40 : -40); last = move
                drag.ended(value)
            }
            return true
        }
        deinit { if let monitor { NSEvent.removeMonitor(monitor) } }
    }
    func makeNSView(context: Context) -> Catcher { Catcher() }
    func updateNSView(_ view: Catcher, context: Context) { view.drag = self }
}
#endif
