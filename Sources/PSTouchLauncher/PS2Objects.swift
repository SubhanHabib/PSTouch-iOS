import SwiftUI
import simd

// The things that float in the PS2's menus: the orbit, the crystal wheel, glass cubes, discs and
// the towers of the opening. Their shapes, colours and timing follow ps2ui by t1mdurden (MIT, see
// THIRD_PARTY_NOTICES.md), drawn here with Canvas.

enum PS2 {
    static let ink = Color(hex: 0xececf0), ink2 = Color(hex: 0xa9a9b1), ink3 = Color(hex: 0x6d6d73)
    static let title = Color(hex: 0xe0e84a), focus = Color(hex: 0x4fc3f0)
    static let cross = Color(hex: 0x8197ec), circle = Color(hex: 0xe8505e)
    static let triangle = Color(hex: 0x3fc48e), square = Color(hex: 0xef8ad9)
    static let glass = Color(red: 200 / 255, green: 225 / 255, blue: 1).opacity(0.12)
    static let lit = Color(red: 90 / 255, green: 170 / 255, blue: 1).opacity(0.4)

    static func font(_ size: CGFloat) -> Font { .custom("HelveticaNeue-Medium", fixedSize: size) }
}

/// Redraws its content on every frame while it runs. `time` counts seconds.
struct PS2Frames<Content: View>: View {
    var running: Bool
    @ViewBuilder let content: (Double) -> Content
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: !running)) { frame in
            content(frame.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 100_000))
        }
    }
}

/// Turns about the screen's axes: x to the right, y down, z towards the eye.
struct PS2Turn {
    var m = matrix_identity_double3x3
    init() {}
    private init(_ m: double3x3) { self.m = m }
    static func x(_ degrees: Double) -> PS2Turn {
        let c = cos(degrees * .pi / 180), s = sin(degrees * .pi / 180)
        return PS2Turn(double3x3(rows: [[1, 0, 0], [0, c, -s], [0, s, c]]))
    }
    static func y(_ degrees: Double) -> PS2Turn {
        let c = cos(degrees * .pi / 180), s = sin(degrees * .pi / 180)
        return PS2Turn(double3x3(rows: [[c, 0, s], [0, 1, 0], [-s, 0, c]]))
    }
    static func z(_ degrees: Double) -> PS2Turn {
        let c = cos(degrees * .pi / 180), s = sin(degrees * .pi / 180)
        return PS2Turn(double3x3(rows: [[c, -s, 0], [s, c, 0], [0, 0, 1]]))
    }
    static func * (a: PS2Turn, b: PS2Turn) -> PS2Turn { PS2Turn(a.m * b.m) }

    /// Where a point lands on the screen, seen from `eye` points away.
    func place(_ p: SIMD3<Double>, eye: Double, centre: CGPoint) -> CGPoint {
        let q = m * p, k = eye / max(eye - q.z, 1)
        return CGPoint(x: centre.x + q.x * k, y: centre.y + q.y * k)
    }
}

private extension Path {
    init(corners: [CGPoint]) { self.init(); addLines(corners); closeSubpath() }
}
private func middle(_ a: CGPoint, _ b: CGPoint, _ t: CGFloat = 0.5) -> CGPoint {
    CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
}
/// CSS's ease-out-expo, near enough.
private func arrive(_ t: Double) -> Double { t <= 0 ? 0 : t >= 1 ? 1 : 1 - pow(2, -9 * t) * (1 - t) }
/// A value that runs through `stops`, given as (time, value).
private func along(_ t: Double, _ stops: [(Double, Double)]) -> Double {
    guard let first = stops.first, let last = stops.last, t > first.0 else { return stops.first?.1 ?? 0 }
    guard t < last.0 else { return last.1 }
    let i = stops.lastIndex { $0.0 <= t } ?? 0, a = stops[i], b = stops[i + 1]
    return a.1 + (b.1 - a.1) * (t - a.0) / max(b.0 - a.0, 0.0001)
}

// MARK: the main menu's mark

/// Lights that run on tilted loops around a ball nobody sees, each with a fading tail.
struct PS2Orbit: View {
    var running = true
    private static let loops: [(x: Double, y: Double, z: Double, lap: Double, lights: [Double])] = [
        (74, 12, 0, 1, [0, -38]), (66, -40, 58, 1.3, [0]), (16, 76, 8, 0.85, [0, -46]),
        (56, 50, -42, 1.6, [0]), (82, -8, 120, 1.15, [0, -30]), (38, -64, -100, 1.9, [0])]

    var body: some View {
        PS2Frames(running: running) { time in
            Canvas { context, size in Self.draw(context, size, time) }
        }.padding(-20).accessibilityHidden(true)     // room for the glow
    }

    private static func draw(_ context: GraphicsContext, _ size: CGSize, _ time: Double) {
        let d = min(size.width, size.height) - 40, r = d / 2, centre = CGPoint(x: size.width / 2, y: size.height / 2)
        let ball = PS2Turn.y(time / 24 * 360)
        var lights = Path(), halos = Path()
        for loop in loops {
            let turn = ball * .z(loop.z) * .x(loop.x) * .y(loop.y)
            let head = time / (6 * loop.lap) * 360
            func at(_ degrees: Double) -> CGPoint {
                let a = degrees * .pi / 180
                return turn.place([sin(a) * r, -cos(a) * r, 0], eye: 520 * max(1, d / 180), centre: centre)
            }
            context.stroke(Path(corners: stride(from: 0, to: 360, by: 6).map { at(Double($0)) }),
                           with: .color(Color(red: 0.47, green: 0.78, blue: 1).opacity(0.17)), lineWidth: 1)
            for step in 0..<24 {
                let t = Double(step) / 24, alpha = t < 0.37 ? t * 0.22 : 0.08 + (t - 0.37) / 0.63 * 0.47
                var tail = Path()
                tail.move(to: at(head - 144 * (1 - t))); tail.addLine(to: at(head - 144 * (1 - t) + 6.4))
                context.stroke(tail, with: .color(Color(red: 0.59, green: 0.84, blue: 1).opacity(alpha)), lineWidth: 2)
            }
            for light in loop.lights {
                let p = at(head + light), dot = d * 0.033
                lights.addEllipse(in: CGRect(x: p.x - dot, y: p.y - dot, width: dot * 2, height: dot * 2))
                halos.addEllipse(in: CGRect(x: p.x - dot * 1.5, y: p.y - dot * 1.5, width: dot * 3, height: dot * 3))
            }
        }
        context.drawLayer { glow in
            glow.addFilter(.blur(radius: d * 0.045))
            glow.fill(halos, with: .color(Color(red: 0.27, green: 0.63, blue: 1).opacity(0.9)))
        }
        context.drawLayer { glow in
            glow.addFilter(.blur(radius: d * 0.012))
            glow.fill(lights, with: .color(Color(hex: 0xc9ecff)))
        }
        context.fill(lights, with: .color(Color(hex: 0xf4fbff)))
    }
}

// MARK: glass

/// A clear cube. `turn` gives how it lies.
enum PS2Glass {
    private static let faces: [[SIMD3<Double>]] = [
        [[-1, -1, 1], [1, -1, 1], [1, 1, 1], [-1, 1, 1]], [[1, -1, -1], [-1, -1, -1], [-1, 1, -1], [1, 1, -1]],
        [[1, -1, 1], [1, -1, -1], [1, 1, -1], [1, 1, 1]], [[-1, -1, -1], [-1, -1, 1], [-1, 1, 1], [-1, 1, -1]],
        [[-1, -1, -1], [1, -1, -1], [1, -1, 1], [-1, -1, 1]], [[-1, 1, 1], [1, 1, 1], [1, 1, -1], [-1, 1, -1]]]

    static func cube(_ context: GraphicsContext, at centre: CGPoint, edge: Double, turn: PS2Turn, tint: Color = PS2.glass) {
        let order = faces.enumerated().map { i, face in (i, face, (turn.m * (face[0] + face[2])).z) }.sorted { $0.2 < $1.2 }
        for (i, face, _) in order {
            let p = face.map { turn.place($0 * edge / 2, eye: 900, centre: centre) }, shape = Path(corners: p)
            // The upper side is frosted.
            context.fill(shape, with: .color(i == 4 ? Color(red: 0.9, green: 0.925, blue: 0.96).opacity(0.32) : tint))
            context.fill(shape, with: .linearGradient(Gradient(colors: [.white.opacity(0.28), .white.opacity(0)]),
                                                      startPoint: p[0], endPoint: middle(p[0], p[2], 0.55)))
            let heart = middle(p[0], p[2])
            context.fill(shape, with: .radialGradient(Gradient(stops: [
                .init(color: .clear, location: 0.55), .init(color: Color(red: 0.67, green: 0.84, blue: 1).opacity(0.2), location: 1)]),
                center: heart, startRadius: 0, endRadius: edge * 0.68))
            context.stroke(shape, with: .color(Color(red: 0.92, green: 0.96, blue: 1).opacity(0.55)), lineWidth: 1)
        }
    }
}

/// One cube that turns about its upright axis, for a tile.
struct PS2Cube: View {
    let edge: CGFloat
    var tint = PS2.glass
    var running = true
    var dim = false
    var body: some View {
        PS2Frames(running: running) { time in
            Canvas { context, size in
                context.opacity = dim ? 0.6 : 1
                PS2Glass.cube(context, at: CGPoint(x: size.width / 2, y: size.height / 2), edge: edge,
                              turn: .x(-24) * .y(-36 + (running ? time / 16 * 360 : 0)), tint: tint)
            }
        }.frame(width: edge * 1.8, height: edge * 1.8).accessibilityHidden(true)
    }
}

/// System Configuration's crystal wheel: twelve rods around a ring of lights, with cubes about them.
struct PS2Wheel: View, Animatable {
    var hue: Double
    /// The cube that is lit, one for each row the cursor can be on.
    var lit: Int?
    var opened: Date?               // when the rods burst out; nil draws them already out
    var running = true
    nonisolated var animatableData: Double { get { hue } set { hue = newValue } }
    private static let rods = [0.42, 0.3, 0.38, 0.27, 0.44, 0.33, 0.4, 0.29, 0.45, 0.31, 0.37, 0.28]
    private static let cubes: [(x: Double, y: Double, edge: Double, lap: Double)] =
        [(0.12, 0.18, 0.15, 34), (0.74, 0.08, 0.11, 38), (0.02, 0.74, 0.13, 31), (0.82, 0.72, 0.17, 40), (0.5, 0.46, 0.1, 36)]

    var body: some View {
        PS2Frames(running: running) { time in
            Canvas { context, size in
                draw(context, size, time, since: opened.map { Date.now.timeIntervalSince($0) } ?? 10)
            }
        }.padding(-60).allowsHitTesting(false).accessibilityHidden(true)
    }

    private func glass(_ saturation: Double, _ light: Double, _ alpha: Double) -> Color {
        let s = saturation / 100, l = light / 100, v = l + s * min(l, 1 - l)
        return Color(hue: hue / 360, saturation: v == 0 ? 0 : 2 * (1 - l / v), brightness: v, opacity: alpha)
    }

    private func draw(_ context: GraphicsContext, _ size: CGSize, _ time: Double, since: Double) {
        let d = min(size.width, size.height) - 120, centre = CGPoint(x: size.width / 2, y: size.height / 2)
        let wheel = PS2Turn.x(34) * .y(-16)
        func at(_ x: Double, _ y: Double, _ turn: PS2Turn) -> CGPoint { turn.place([x, y, 0], eye: 900, centre: centre) }
        var edges = Path()
        for (i, length) in Self.rods.enumerated() {
            let turn = wheel * .z(Double(i) * 30 + 180), w = d * 0.062 / 2, near = d * 0.12
            let far = near + d * length * arrive((since - 0.24 - Double(i) * 0.018) / 0.76)
            guard far > near else { continue }
            let p = [at(-w, near, turn), at(w, near, turn), at(w, far, turn), at(-w, far, turn)], shape = Path(corners: p)
            let left = middle(p[0], p[3]), right = middle(p[1], p[2])
            var rod = context
            rod.opacity = min(1, 0.55 + length)
            edges.addPath(shape)
            rod.fill(shape, with: .linearGradient(Gradient(stops: [
                .init(color: glass(80, 62, 0.22), location: 0), .init(color: glass(95, 86, 0.7), location: 0.38),
                .init(color: glass(85, 66, 0.42), location: 0.55), .init(color: glass(75, 48, 0.16), location: 1)]),
                startPoint: left, endPoint: right))
            // Every few seconds a facet catches the light.
            let glint = ((time + Double(i) * 0.27) / 3.2).truncatingRemainder(dividingBy: 1)
            if running, glint > 0.55 {
                let across = (glint - 0.55) / 0.45 * 2.2 - 1.1
                rod.fill(shape, with: .linearGradient(Gradient(colors: [.white.opacity(0), .white.opacity(0.55), .white.opacity(0)]),
                                                      startPoint: middle(left, right, across), endPoint: middle(left, right, across + 1)))
            }
            rod.stroke(shape, with: .color(glass(90, 85, 0.35)), lineWidth: 1)
        }
        context.drawLayer { glow in
            glow.addFilter(.blur(radius: d * 0.014))
            glow.stroke(edges, with: .color(glass(95, 65, 0.35)), lineWidth: d * 0.012)
        }
        let ring = 1.6 - 0.6 * arrive(since / 0.52)
        var lights = Path()
        for i in 0..<8 {
            let p = at(0, -d * 0.09 * ring, wheel * .z(Double(i) * 45 + 22)), r = d * 0.013
            lights.addEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2))
        }
        context.drawLayer { glow in
            glow.addFilter(.blur(radius: d * 0.015))
            glow.fill(lights, with: .color(glass(95, 75, 0.9)))
        }
        context.fill(lights, with: .color(Color(hex: 0xf2fbff)))
        for (i, cube) in Self.cubes.enumerated() {
            let edge = d * cube.edge, turned = (time + Double(i) * 7) / cube.lap * 360
            PS2Glass.cube(context, at: CGPoint(x: centre.x + (cube.x - 0.5) * d + edge / 2, y: centre.y + (cube.y - 0.5) * d + edge / 2),
                          edge: edge, turn: .x(turned - 24) * .y(turned - 36) * .z(turned), tint: i == lit ? PS2.lit : PS2.glass)
        }
    }
}

// MARK: discs

/// The underside of a disc, or the player's own disc art. It turns while it is chosen.
struct PS2Disc: View {
    let size: CGFloat
    var art: CGImage?
    var spinning = false
    var dim = false
    private static let silver = [0xc9a14a, 0xe8b27a, 0x9fb2c4, 0xd8dde3, 0xcaa070, 0xe0a15d, 0x8fa6c9, 0xd6dbe2, 0xc9a14a].map { Color(hex: $0) }

    var body: some View {
        Group {
            if let art {                    // a printed label stays readable: only its light moves
                PS2Frames(running: spinning) { time in
                    Image(decorative: art, scale: 1).resizable().interpolation(.high).scaledToFit()
                        .overlay { if spinning { sheen(time) } }
                        .overlay { if dim { Color.black.opacity(0.38).mask { ring } } }
                }
            } else {
                PS2Frames(running: spinning) { time in face.rotationEffect(.degrees(spinning ? time / 1.1 * 360 : 0)) }
                    .overlay { flare }
                    .overlay { Circle().strokeBorder(.white.opacity(0.35), lineWidth: 1) }
                    .overlay { if dim { Color.black.opacity(0.38) } }
                    .mask { ring }
            }
        }
        .frame(width: size, height: size)
        .background { Circle().fill(.black.opacity(0.45)).blur(radius: size * 0.05).offset(y: size * 0.05).mask { ring.scaleEffect(1.3) } }
        .accessibilityHidden(true)
    }
    private var ring: some View { Circle().inset(by: size * 0.211).stroke(lineWidth: size * 0.422) }
    private var face: some View {
        ZStack {
            Circle().fill(AngularGradient(colors: Self.silver, center: .center, angle: .degrees(20 - 90)))
            // The hub: clear ring, black ring, bright rim.
            Circle().inset(by: size * 0.281).stroke(Color(hex: 0xc9ccd6), lineWidth: size * 0.009)
            Circle().inset(by: size * 0.355).stroke(Color(hex: 0x0b0b0e), lineWidth: size * 0.14)
            Circle().inset(by: size * 0.407).stroke(Color(hex: 0x8b8d93), lineWidth: size * 0.028)
        }
    }
    private var flare: some View {
        let warm = Color(red: 1, green: 0.47, blue: 0.16).opacity(0.5)
        return LinearGradient(stops: [.init(color: .clear, location: 0.44), .init(color: warm, location: 0.49),
                                      .init(color: Color(red: 1, green: 0.96, blue: 0.86).opacity(0.75), location: 0.5),
                                      .init(color: warm, location: 0.51), .init(color: .clear, location: 0.56)],
                              startPoint: .leading, endPoint: .trailing).blendMode(.screen)
    }
    private func sheen(_ time: Double) -> some View {
        let clear = Color.white.opacity(0), bright = Color.white.opacity(0.22)
        return AngularGradient(colors: [clear, bright, clear, clear, clear, bright, clear, clear, clear], center: .center, angle: .degrees(time / 5 * 360))
            .mask { ring }.blendMode(.screen)
    }
}

// MARK: the opening

/// Blue space, towers of light, four comets in the pad's colours, then black. `BootScreen.length` seconds.
struct PS2Boot: View {
    static let length = 4.8
    var started: Date
    var fixed: Double?              // draws one moment, for pictures
    private static let towers: [Double] = (1...9).map { (n: Int) -> Double in
        let wave: Double = sin(Double(n) * 2.4)
        return 0.32 + (wave * 0.5 + 0.5) * 0.66
    }
    private static func chance(_ seed: Int) -> Double { let x = sin(Double(seed) * 12.9898) * 43758.5453; return x - floor(x) }

    var body: some View {
        TimelineView(.animation(paused: fixed != nil)) { frame in
            let t = fixed ?? frame.date.timeIntervalSince(started)
            GeometryReader { geo in
                let u = min(geo.size.width / 640, geo.size.height / 400)
                ZStack {
                    Canvas { context, size in Self.draw(context, size, u, t) }
                        .scaleEffect(along(t, [(0, 1), (3.65, 1.1), (4.8, 1.55)]), anchor: UnitPoint(x: 0.5, y: 0.62))
                    Text("Sony Computer Entertainment").textCase(.uppercase).font(.custom("HelveticaNeue", fixedSize: 17 * u)).tracking(5.4 * u)
                        .lineLimit(1).fixedSize().foregroundStyle(Color(hex: 0xf2f7ff)).shadow(color: Color(red: 0.59, green: 0.76, blue: 1).opacity(0.55), radius: 4 * u)
                        .opacity(along(t, [(1.34, 0), (1.92, 1), (3.26, 1), (3.84, 0)]))
                    Color.black.opacity(along(t, [(0, 1), (0.38, 0), (3.94, 0), (4.65, 1)]))
                }.frame(width: geo.size.width, height: geo.size.height)
            }
        }
        .background(Color(hex: 0x000814)).clipped()
    }

    private static func draw(_ context: GraphicsContext, _ size: CGSize, _ u: CGFloat, _ t: Double) {
        let w = size.width, h = size.height
        var ground = context
        ground.translateBy(x: w / 2, y: h * 1.18); ground.scaleBy(x: w * 1.2, y: h * 0.8)
        ground.fill(Path(CGRect(x: -2, y: -3, width: 4, height: 4)), with: .radialGradient(Gradient(stops: [
            .init(color: Color(hex: 0x1e5ddb), location: 0), .init(color: Color(hex: 0x0044a0), location: 0.26),
            .init(color: Color(hex: 0x002b5c), location: 0.48), .init(color: Color(hex: 0x001428), location: 0.74),
            .init(color: Color(hex: 0x000814), location: 1)]), center: .zero, startRadius: 0, endRadius: 1))
        for i in 0..<22 {                   // glass that drifts up
            let edge = 6 + chance(i + 1) * 22, lap = 14 + chance(i + 21) * 16
            let part = ((t + chance(i + 13) * 14) / lap).truncatingRemainder(dividingBy: 1)
            var piece = context
            piece.opacity = 0.1 + chance(i + 41) * 0.35
            piece.translateBy(x: chance(i + 7) * w + (chance(i + 31) - 0.5) * 60 * part, y: h + 40 - part * h * 1.1)
            piece.rotate(by: .degrees(part * 220))
            let box = Path(CGRect(x: -edge / 2, y: -edge / 2, width: edge, height: edge))
            piece.fill(box, with: .color(PS2.glass))
            piece.fill(box, with: .linearGradient(Gradient(colors: [.white.opacity(0.32), .white.opacity(0)]),
                                                  startPoint: CGPoint(x: -edge / 2, y: -edge / 2), endPoint: .zero))
            piece.stroke(box, with: .color(Color(red: 0.92, green: 0.96, blue: 1).opacity(0.55)), lineWidth: 1)
        }
        let foot = h * 0.86, gap = 25 * u
        for (i, tall) in towers.enumerated() {
            let height = h * 0.56 * tall * arrive((t - 0.3 - Double(i) * 0.09) / 2.6)
            guard height > 1 else { continue }
            let tower = Path(CGRect(x: w / 2 + (Double(i) - 4) * gap - 3.5 * u, y: foot - height, width: 7 * u, height: height))
            let light = Gradient(stops: [.init(color: Color(red: 0.47, green: 0.69, blue: 1).opacity(0), location: 0), .init(color: Color(hex: 0x1e5ddb), location: 0.4),
                                         .init(color: Color(hex: 0x5cc9fb), location: 0.86), .init(color: Color(hex: 0xe6f4ff), location: 1)])
            let fill = GraphicsContext.Shading.linearGradient(light, startPoint: CGPoint(x: 0, y: foot), endPoint: CGPoint(x: 0, y: foot - height))
            context.drawLayer { glow in glow.addFilter(.blur(radius: 9 * u)); glow.fill(tower, with: fill) }
            context.fill(tower, with: fill)
        }
        for (i, comet) in [(0.22, PS2.cross), (0.38, PS2.triangle), (0.54, PS2.circle), (0.46, PS2.square)].enumerated() {
            let part = (t - 0.2 - Double(i) * 0.3) / 2.8
            guard part > 0, part < 1 else { continue }
            let go = arrive(part), x = -0.1 * w + go * 1.2 * w, y = comet.0 * h - 40 * go, r = 1.5 * u * (1 - 0.4 * go) + 1
            var star = context
            star.opacity = min(1, part * 10) * (1 - max(0, part - 0.1) / 0.9)
            var tail = Path(); tail.move(to: CGPoint(x: x, y: y)); tail.addLine(to: CGPoint(x: x - 90 * u * (1 - go), y: y + 3 * (1 - go)))
            star.stroke(tail, with: .linearGradient(Gradient(colors: [comet.1, comet.1.opacity(0)]), startPoint: CGPoint(x: x, y: y),
                                                    endPoint: CGPoint(x: x - 90 * u * (1 - go) - 1, y: y)), lineWidth: r)
            let dot = Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
            star.drawLayer { glow in glow.addFilter(.blur(radius: 5)); glow.fill(Path(ellipseIn: CGRect(x: x - r * 3, y: y - r * 3, width: r * 6, height: r * 6)), with: .color(comet.1)) }
            star.fill(dot, with: .color(comet.1))
        }
    }
}

// MARK: the pad's buttons

/// A button's sign as the console prints it: a thin outline in the button's own colour.
struct PS2Glyph: View {
    enum Name { case cross, circle, triangle }
    let name: Name
    var body: some View {
        let path: Path, color: Color
        switch name {
        case .cross: path = Path { $0.move(to: CGPoint(x: 3.6, y: 3.6)); $0.addLine(to: CGPoint(x: 12.4, y: 12.4))
            $0.move(to: CGPoint(x: 12.4, y: 3.6)); $0.addLine(to: CGPoint(x: 3.6, y: 12.4)) }; color = PS2.cross
        case .circle: path = Path(ellipseIn: CGRect(x: 2.6, y: 2.6, width: 10.8, height: 10.8)); color = PS2.circle
        case .triangle: path = Path { $0.move(to: CGPoint(x: 8, y: 2.9)); $0.addLine(to: CGPoint(x: 13.5, y: 12.3))
            $0.addLine(to: CGPoint(x: 2.5, y: 12.3)); $0.closeSubpath() }; color = PS2.triangle
        }
        return Canvas { context, size in
            context.scaleBy(x: size.width / 16, y: size.height / 16)
            context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 1.7, lineCap: .round, lineJoin: .round))
        }
    }
}
