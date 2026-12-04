import Metal
import SwiftUI
import RecompGamepadCore

/// Small performance text (fps, frame times, CPU, memory, heat) in the top-left
/// corner, inside the safe area. It fills the space it is given and lets every
/// touch through, so use it as an overlay:
///
///     .overlay { if showStats { PerformanceStats() } }
///
/// The host reports frames with `countWhenShown`, `gameFrame` and `gpuTime`,
/// and may set a last line with `setDetail`.
public struct PerformanceStats {
    public init() {}

    /// The UserDefaults key for the on/off switch (a Bool), for `@AppStorage`.
    public static let settingKey: String = RGPPerformanceStatsKey
    /// A new picture reached the screen.
    public static func frameShown() { RGPPerfFrameShown() }
    /// Call before presenting: counts the drawable once it is on screen (at once
    /// on the simulator). Does nothing while the stats are hidden.
    public static func countWhenShown(_ drawable: MTLDrawable) { RGPPerfCountWhenShown(drawable) }
    /// The game finished one frame (or field). `drawn` is false for a skipped frame.
    public static func gameFrame(drawn: Bool = true) { RGPPerfGameFrame(drawn) }
    /// GPU time of one frame's command buffer, in seconds.
    public static func gpuTime(_ seconds: Double) { RGPPerfGPUTime(seconds) }
    /// The last line, for example the render and output size.
    public static func setDetail(_ text: String) { RGPPerfSetDetail(text) }
}

#if os(iOS) || os(tvOS)
public final class PerformanceStatsHost: UIView {
    private let stats = RGPStatsView(frame: .zero)
    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        addSubview(stats)
    }
    required init?(coder: NSCoder) { nil }
    public override func safeAreaInsetsDidChange() { super.safeAreaInsetsDidChange(); setNeedsLayout() }
    public override func layoutSubviews() {
        super.layoutSubviews()
        stats.frame.origin = CGPoint(x: safeAreaInsets.left + 6, y: safeAreaInsets.top + 6)
    }
}

extension PerformanceStats: UIViewRepresentable {
    public func makeUIView(context: Context) -> PerformanceStatsHost { PerformanceStatsHost(frame: .zero) }
    public func updateUIView(_ view: PerformanceStatsHost, context: Context) {}
}
#elseif os(macOS)
public final class PerformanceStatsHost: NSView {
    private let stats = RGPStatsView(frame: .zero)
    override init(frame: NSRect) {
        super.init(frame: frame)
        addSubview(stats)
    }
    required init?(coder: NSCoder) { nil }
    public override var isFlipped: Bool { true }
    public override func hitTest(_ point: NSPoint) -> NSView? { nil }
    public override func layout() {
        super.layout()
        stats.frame.origin = CGPoint(x: safeAreaInsets.left + 6, y: safeAreaInsets.top + 6)
    }
}

extension PerformanceStats: NSViewRepresentable {
    public func makeNSView(context: Context) -> PerformanceStatsHost { PerformanceStatsHost(frame: .zero) }
    public func updateNSView(_ view: PerformanceStatsHost, context: Context) {}
}
#endif
