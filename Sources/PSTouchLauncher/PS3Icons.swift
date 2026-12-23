import SwiftUI

/// The PS3 menu's icons: our own drawings, as code, so they stay sharp at any size.
struct PS3Icon: View {
    enum Name: String { case user, settings, photo, music, video, games, display, update }
    let name: Name

    var body: some View {
        Canvas { context, size in
            let box = name == .games ? CGRect(x: 4, y: 5.5, width: 88, height: 88) : CGRect(x: 0, y: 0, width: 96, height: 96)
            let scale = min(size.width / box.width, size.height / box.height)
            context.translateBy(x: (size.width - box.width * scale) / 2, y: (size.height - box.height * scale) / 2)
            context.scaleBy(x: scale, y: scale)
            context.translateBy(x: -box.minX, y: -box.minY)
            context.drawLayer { Self.draw(name, in: &$0) }
        }.accessibilityHidden(true)
    }

    static let ink = Color(red: 220 / 255, green: 220 / 255, blue: 225 / 255)

    private static func draw(_ name: Name, in c: inout GraphicsContext) {
        func fill(_ path: Path) { c.blendMode = .normal; c.fill(path, with: .color(ink)) }
        func cut(_ path: Path) { c.blendMode = .destinationOut; c.fill(path, with: .color(.black)) }
        func line(_ path: Path, _ width: CGFloat, cap: CGLineCap = .round, _ color: Color = ink) {
            c.blendMode = .normal
            c.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: cap, lineJoin: .round))
        }
        func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> Path {
            Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: r, style: .circular)
        }
        func oval(_ x: CGFloat, _ y: CGFloat, _ rx: CGFloat, _ ry: CGFloat? = nil, turned: Double = 0) -> Path {
            let ry = ry ?? rx
            let path = Path(ellipseIn: CGRect(x: -rx, y: -ry, width: rx * 2, height: ry * 2))
            return path.applying(CGAffineTransform(translationX: x, y: y).rotated(by: turned * .pi / 180))
        }
        func shade(_ path: Path, _ top: UInt32, _ bottom: UInt32, _ y0: CGFloat, _ y1: CGFloat) {
            c.blendMode = .normal
            c.fill(path, with: .linearGradient(Gradient(colors: [Color(hex: top), Color(hex: bottom)]),
                                               startPoint: CGPoint(x: 0, y: y0), endPoint: CGPoint(x: 0, y: y1)))
        }

        switch name {
        case .user:
            shade(box(17, 17, 62, 62, 13), 0xc9cad0, 0x92949c, 17, 79)
            line(Path(svg: "M27 19.5h42"), 1.5, .white.opacity(0.5))
            let dark = Color(hex: 0x33353d)
            c.fill(oval(37, 41, 4.2, 5), with: .color(dark)); c.fill(oval(59, 41, 4.2, 5), with: .color(dark))
            line(Path(svg: "M34 57c4 6.5 8.5 9 14 9s10-2.5 14-9"), 4.6, dark)
        case .settings:
            fill(box(6, 27, 84, 56, 8))
            c.blendMode = .destinationOut
            c.stroke(Path(svg: "M4 45c14 9 28 11 44 11s30-2 44-11"), with: .color(.black), lineWidth: 3.4)
            cut(box(25, 46, 13, 16, 3)); cut(box(58, 46, 13, 16, 3))
            fill(box(28.4, 49.4, 6.2, 9.2, 1.4)); fill(box(61.4, 49.4, 6.2, 9.2, 1.4))
            line(Path(svg: "M32 27v-6c0-4 2.5-6.5 6.5-6.5h19c4 0 6.5 2.5 6.5 6.5v6"), 6)
        case .photo:
            fill(Path(svg: "M13 24h17l5-9c1-1.7 2.5-2.5 4.5-2.5h17c2 0 3.5.8 4.5 2.5l5 9h17c5 0 8 3 8 8v42c0 5-3 8-8 8H13c-5 0-8-3-8-8V32c0-5 3-8 8-8z"))
            cut(oval(48, 52, 23)); fill(oval(48, 52, 18.5)); cut(oval(48, 52, 13.5)); fill(oval(48, 52, 10))
            cut(oval(77, 35, 3))
        case .music:
            fill(Path(svg: "M34 20 80 11v14L34 34z"))
            line(Path(svg: "M36.7 20v52M77.3 12v51"), 5.5, cap: .butt)
            fill(oval(28, 73, 12, 9.5, turned: -20)); fill(oval(68.5, 64, 12, 9.5, turned: -20))
        case .video:
            line(Path(svg: "M10 9.5h76v77H10zM24 9.5v77M72 9.5v77"), 3.4)
            for y in stride(from: 20.5, through: 75.5, by: 11) { line(Path(svg: "M11 \(y)h12M73 \(y)h12"), 3.2) }
            line(Path(svg: "M39.5 35.5v25L60 48z"), 4)
        case .games:
            fill(Path(svg: "M19 21c2-3 12-3 14-.5l1.5 1.5h27L63 20.5c2-2.5 12-2.5 14 .5 8 3 12 14 13.5 30C92 66 91 79 83 79c-7 0-10.5-7-14.5-15.5C67.5 61.5 66 61 64 61H32c-2 0-3.5.5-4.5 2.5C23.5 72 20 79 13 79 5 79 4 66 5.5 51 7 35 11 24 19 21z"))
            cut(oval(35, 51, 5.6)); cut(oval(61, 51, 5.6))
            cut(Path(svg: "M18.5 35h4.2v-4.2h4.6v4.2h4.2v4.6h-4.2v4.2h-4.6v-4.2h-4.2z"))
            for (x, y) in [(71, 30.5), (71, 43.5), (64.5, 37), (77.5, 37)] { cut(oval(x, y, 2.9)) }
        case .display:
            shade(box(13, 18, 70, 48, 6.5), 0xe4e4e9, 0xb4b5bb, 18, 66)
            line(Path(svg: "M33 76h30"), 6.5)
        case .update:
            var arcs = Path()
            arcs.addArc(center: CGPoint(x: 48, y: 48), radius: 31.5, startAngle: .degrees(-174.5), endAngle: .degrees(-38.2), clockwise: false)
            arcs.move(to: CGPoint(x: 48 + 31.5 * cos(5.5 * .pi / 180), y: 48 + 31.5 * sin(5.5 * .pi / 180)))
            arcs.addArc(center: CGPoint(x: 48, y: 48), radius: 31.5, startAngle: .degrees(5.5), endAngle: .degrees(141.8), clockwise: false)
            line(arcs, 5.5)
            line(Path(svg: "M75.5 14v15.5H60M20.5 82V66.5H36"), 5.5)
        }
    }
}

extension Color {
    init(hex: UInt32, _ opacity: Double = 1) {
        self.init(.sRGB, red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255,
                  blue: Double(hex & 255) / 255, opacity: opacity)
    }
}

extension Path {
    /// The part of SVG's path language the menus' drawings use: M L H V C S Z, absolute and relative.
    init(svg: String) {
        self.init()
        var numbers: [CGFloat] = [], command: Character = "M", text = ""
        var at = CGPoint.zero, start = CGPoint.zero, handle = CGPoint.zero
        func number() { if let n = Double(text) { numbers.append(CGFloat(n)) }; text = "" }
        func run(_ path: inout Path) {
            let relative = command.isLowercase, kind = Character(command.uppercased())
            let size = ["M": 2, "L": 2, "H": 1, "V": 1, "C": 6, "S": 4][kind] ?? 0
            if kind == "Z" { path.closeSubpath(); at = start; handle = at; return }
            var first = true
            while size > 0, numbers.count >= size {
                let n = Array(numbers.prefix(size)); numbers.removeFirst(size)
                let from = relative ? at : .zero
                func point(_ i: Int) -> CGPoint { CGPoint(x: from.x + n[i], y: from.y + n[i + 1]) }
                switch kind {
                case "M": at = point(0); if first { path.move(to: at); start = at } else { path.addLine(to: at) }; handle = at
                case "L": at = point(0); path.addLine(to: at); handle = at
                case "H": at.x = from.x + n[0]; path.addLine(to: at); handle = at
                case "V": at.y = from.y + n[0]; path.addLine(to: at); handle = at
                case "C":
                    let end = point(4); handle = point(2)
                    path.addCurve(to: end, control1: point(0), control2: handle); at = end
                default:
                    let end = point(2), mirror = CGPoint(x: 2 * at.x - handle.x, y: 2 * at.y - handle.y); handle = point(0)
                    path.addCurve(to: end, control1: mirror, control2: handle); at = end
                }
                first = false
            }
            numbers = []
        }
        for (i, letter) in svg.enumerated() {
            if letter.isLetter { number(); if i > 0 { run(&self) }; command = letter }
            else if letter == " " || letter == "," { number() }
            else if letter == "-" || (letter == "." && text.contains(".")) { number(); text = String(letter) }
            else { text.append(letter) }
        }
        number(); run(&self)
    }
}
