import SwiftUI
import RecompGamepadCore

/// Supplies the game's available area and puts the controls in their own panel when split.
public struct GameControllerSurface<Picture: View, Controls: View>: View {
    private let picture: () -> Picture
    private let controls: (Bool) -> Controls

    public init(@ViewBuilder picture: @escaping () -> Picture,
                @ViewBuilder controls: @escaping (Bool) -> Controls) {
        self.picture = picture
        self.controls = controls
    }

    public var body: some View {
        #if os(iOS)
        GeometryReader { proxy in
            let bounds = CGRect(origin: .zero, size: proxy.size)
            let layout = RGPLayoutForBounds(bounds, horizontalDivision(in: proxy))
            ZStack(alignment: .topLeading) {
                Color.black
                picture().frame(width: layout.game.width, height: layout.game.height)
                ZStack {
                    if layout.separate { Color(white: 0.065) }
                    controls(layout.separate)
                }
                .frame(width: layout.controls.width, height: layout.controls.height)
                .offset(y: layout.controls.minY)
            }
        }
        .ignoresSafeArea()
        #else
        ZStack { Color.black; picture(); controls(false) }
        #endif
    }

    #if os(iOS)
    private func horizontalDivision(in proxy: GeometryProxy) -> CGRect {
        if #available(iOS 27.1, *) {
            return proxy.reservedRegions(kind: .division).map(\.frame)
                .first(where: { $0.width > $0.height }) ?? .null
        }
        return .null
    }
    #endif
}
