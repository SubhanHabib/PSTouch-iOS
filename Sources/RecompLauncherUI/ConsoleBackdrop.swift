import SwiftUI

struct ConsoleBackdrop: View {
    var body: some View {
        Canvas { c, size in
            let w = size.width, h = size.height
            let bounds = CGRect(origin: .zero, size: size)
            c.fill(Path(bounds), with: .linearGradient(Gradient(colors: [.init(white: 0.92), .init(white: 0.63)]),
                   startPoint: .zero, endPoint: CGPoint(x: w, y: h)))
            for i in 0..<36 {
                let y = h * CGFloat(i)/35
                var seam = Path()
                seam.move(to: CGPoint(x: 0, y: y))
                seam.addQuadCurve(to: CGPoint(x: w, y: y - h*0.15),
                          control: CGPoint(x: w*0.6, y: y + sin(Double(i)*0.6)*18))
                c.stroke(seam, with: .color(.white.opacity(0.15)), lineWidth: 2)
            }
        }.ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
    }
}
