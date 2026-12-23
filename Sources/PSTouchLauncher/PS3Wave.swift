import MetalKit
import SwiftUI

/// The moving ribbon behind the PS3 menu, worked out on the GPU from sines and noise.
struct PS3Wave: View {
    let running: Bool
    var body: some View {
        ZStack {
            // Shown until the GPU has its program, and where there is no GPU.
            LinearGradient(stops: [.init(color: .black, location: 0.45), .init(color: Color(hex: 0x6a0d00), location: 1)],
                           startPoint: .top, endPoint: .bottom)
            WaveView(running: running)
        }.accessibilityHidden(true).allowsHitTesting(false)
    }
}

#if os(macOS)
private typealias WaveRepresentable = NSViewRepresentable
#else
private typealias WaveRepresentable = UIViewRepresentable
#endif

private struct WaveView: WaveRepresentable {
    let running: Bool
    func make() -> WaveSurface { WaveSurface(frame: .zero, device: MTLCreateSystemDefaultDevice()) }
    #if os(macOS)
    func makeNSView(context: Context) -> WaveSurface { make() }
    func updateNSView(_ view: WaveSurface, context: Context) { view.running = running }
    #else
    func makeUIView(context: Context) -> WaveSurface { make() }
    func updateUIView(_ view: WaveSurface, context: Context) { view.running = running }
    #endif
}

private final class WaveSurface: MTKView, MTKViewDelegate {
    var running = false { didSet { apply() } }
    private var painter: WavePainter?
    private var clock: Float = 12, last = 0.0

    override init(frame: CGRect, device: MTLDevice?) {
        super.init(frame: frame, device: device)
        colorPixelFormat = .bgra8Unorm
        preferredFramesPerSecond = 30        // slow, soft shapes: this spares the battery
        autoResizeDrawable = false
        framebufferOnly = true
        enableSetNeedsDisplay = true
        isPaused = true
        isHidden = true
        delegate = self
        guard let device else { return }
        WavePainter.make(device, colorPixelFormat) { [weak self] painter in
            self?.painter = painter
            self?.isHidden = painter == nil
            self?.apply()
        }
    }
    @available(*, unavailable) required init(coder: NSCoder) { fatalError() }

    private func apply() {
        let on = running && painter != nil && window != nil     // a menu taken off the screen costs nothing
        isPaused = !on
        enableSetNeedsDisplay = !on
        last = CACurrentMediaTime()
        if !on { redraw() }
    }
    #if os(macOS)
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); apply() }
    #else
    override func didMoveToWindow() { super.didMoveToWindow(); apply() }
    #endif
    private func redraw() {
        #if os(macOS)
        needsDisplay = true
        #else
        setNeedsDisplay()
        #endif
    }
    private func fit(_ scale: CGFloat) {
        // Soft shapes do not need every pixel of a phone's screen.
        let k = min(scale, 2) * 0.75
        let size = CGSize(width: max(1, (bounds.width * k).rounded()), height: max(1, (bounds.height * k).rounded()))
        if drawableSize != size { drawableSize = size; if isPaused { redraw() } }
    }
    #if os(macOS)
    override func layout() { super.layout(); fit(window?.backingScaleFactor ?? 2) }
    #else
    override func layoutSubviews() { super.layoutSubviews(); fit(traitCollection.displayScale) }
    #endif

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}
    func draw(in view: MTKView) {
        let now = CACurrentMediaTime()
        if running { clock += Float(min(0.1, now - last)) }
        last = now
        guard let painter, let pass = currentRenderPassDescriptor, let drawable = currentDrawable,
              let commands = painter.queue.makeCommandBuffer() else { return }
        painter.paint(commands, pass, drawableSize, clock)
        commands.present(drawable)
        commands.commit()
    }
}

/// The GPU program, built from the source below when the app runs: no build step for any host.
final class WavePainter {
    let queue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState

    private init(_ queue: MTLCommandQueue, _ pipeline: MTLRenderPipelineState) { self.queue = queue; self.pipeline = pipeline }

    /// Builds off the main thread; `done` runs on it, with nil if the GPU cannot take the program.
    static func make(_ device: MTLDevice, _ format: MTLPixelFormat, _ done: @escaping (WavePainter?) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let painter = try? build(device, format)
            DispatchQueue.main.async { done(painter) }
        }
    }
    static func build(_ device: MTLDevice, _ format: MTLPixelFormat) throws -> WavePainter? {
        let library = try device.makeLibrary(source: source, options: nil)
        let description = MTLRenderPipelineDescriptor()
        description.vertexFunction = library.makeFunction(name: "waveVertex")
        description.fragmentFunction = library.makeFunction(name: "waveFragment")
        description.colorAttachments[0].pixelFormat = format
        let pipeline = try device.makeRenderPipelineState(descriptor: description)
        return device.makeCommandQueue().map { WavePainter($0, pipeline) }
    }

    func paint(_ commands: MTLCommandBuffer, _ pass: MTLRenderPassDescriptor, _ size: CGSize, _ clock: Float) {
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return }
        var values = SIMD4<Float>(Float(size.width), Float(size.height), clock, 0)
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentBytes(&values, length: MemoryLayout<SIMD4<Float>>.size, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
    }

    private static let source = """
    #include <metal_stdlib>
    using namespace metal;

    vertex float4 waveVertex(uint i [[vertex_id]]) {
        return float4(i == 1 ? 3. : -1., i == 2 ? 3. : -1., 0., 1.);
    }

    static float noise(float2 p) { p = fract(p * float2(123.34, 345.45)); p += dot(p, p + 34.345); return fract(p.x * p.y); }
    // smoothstep that also takes its edges the other way round
    static float ramp(float a, float b, float x) { float t = saturate((x - a) / (b - a)); return t * t * (3. - 2. * t); }

    // The line the ribbon follows: high on the left, low right of the middle.
    static float spine(float x, float time) {
        float d = .04 * sin(time * .16), left = max(.12 + d - x, 0.) * 6.;
        return .405 + .150 * ramp(.16 + d, .72 + d, x) + .035 * left * left - .012 * ramp(.75, 1., x) + .008 * sin(7. * x - time * .21);
    }
    // How far its folds spread: wide on the left, pinched right of the middle, open again at the end.
    static float spread(float x, float time) {
        float d = x - .66 - .05 * sin(time * .13); float open = max(x - .72, 0.);
        return .011 + .24 * d * d * (1. - .1 * x) + .42 * open * open; }
    // Small lights: one per cell, drifting, some brighter than others.
    static float sparks(float2 p, float cells, float seed, float time) {
        p.x -= time * .004 * (1. + seed); p.y += .006 * sin(time * .2 + p.x * 9. + seed);
        float2 g = p * cells, id = floor(g), f = fract(g) - .5;
        float h = noise(id + seed), k = noise(id * 1.7 + seed + 9.);
        float2 at = (float2(noise(id + 3.1 + seed), noise(id + 7.7 + seed)) - .5) * .8;
        float r = mix(.045, .11, k * k * k) * cells / 40.;
        return step(.40, h) * ramp(r, 0., length(f - at)) * (.35 + .65 * k) * (.55 + .45 * sin(time * (.6 + k) + h * 40.));
    }

    fragment float4 waveFragment(float4 at [[position]], constant float4 &values [[buffer(0)]]) {
        float2 size = values.xy, px = at.xy; float time = values.z;
        // A 16:9 picture that always covers the screen, centred, whatever its shape.
        float unit = max(size.x / 16., size.y / 9.);
        float2 uv = (px - .5 * size) / (unit * float2(16., 9.)) + .5;
        float x = uv.x, y = uv.y, line = spine(x, time), wide = spread(x, time);

        // The floor: black, then deep red, warmest in the lower right corner.
        float down = ramp(.50, 1.08, y + .07 * (x - .5));
        float3 color = float3(.44, .002, 0.) * down * (.35 + .65 * down);
        color += float3(.12, .045, .004) * ramp(.75, .05, distance(uv * float2(1., 1.25), float2(.80, 1.42)));

        // Nine thin sheets, each between two slow curves. Light gathers along the folds.
        float light = 0., veil = 0.;
        for (int i = 0; i < 9; i++) {
            float n = float(i);
            float a = sin(3.1 * x + n * 1.9 + time * (.10 + .013 * n)) + .35 * sin(6.3 * x - n + time * .17);
            float b = sin(2.6 * x + n * 2.7 + 1.3 - time * (.08 + .011 * n)) + .35 * sin(5.2 * x + n * 1.4 - time * .12);
            float top = line + wide * a, end = line + wide * b;
            float low = min(top, end), high = max(top, end), soft = .0016 + .02 * wide;
            float inside = ramp(low - soft, low + soft, y) * ramp(high + soft, high - soft, y);
            float across = saturate((y - low) / max(high - low, .002));
            float thin = .022 / (.020 + (high - low));
            light += inside * (.074 + .10 * pow(across, 5.) + .05 * pow(1. - across, 7.)) * (.75 + thin);
            light += .042 * exp(-abs(y - end) / (.0016 + .012 * wide)) * ramp(.0, .3, abs(b));
            veil += inside;
        }
        // One faint outer sheet, in the colour of the floor.
        float outer = line - .035 - .07 * ramp(.2, .5, x) * ramp(1.25, .5, x) + .01 * sin(4. * x + time * .1);
        float haze = ramp(outer - .004, outer + .05, y) * ramp(line + .03, line - .02, y) * ramp(.12, .45, x);
        color += float3(.075, .012, .011) * haze;
        float3 silk = mix(float3(.80, .78, .76), float3(.94, .81, .78), ramp(.05, .6, x));
        color = color * (1. - .28 * min(veil / 9., 1.)) + silk * min(light * mix(1., 1.12, ramp(.45, .75, x)), .80);

        // Dust, thickest close to the ribbon.
        float near = exp(-abs(y - line) * 9.) * (1.25 - .6 * x);
        float2 square = float2(uv.x * 16. / 9., uv.y);
        float dust = sparks(square, 26., 1., time) * near + sparks(square, 44., 5., time) * near * 1.2 + sparks(square + .37, 13., 11., time) * .22;
        color += float3(1., .94, .88) * 1.35 * dust * ramp(.02, .2, y + near);
        color += (noise(px) - .5) / 255.;   // hides steps in the dark parts
        return float4(color, 1.);
    }
    """
}
