import CoreGraphics
import Foundation
import ImageIO

/// The game's own picture, read from the player's own disc and redrawn in the menu's style.
/// Everything happens on the device; the app ships no game art.
///
/// The menus do this for every row that has a `disc`. Nil means the disc has no picture we can read: the menu then shows its own icon and the game's name.
public enum DiscArt {
    private static let version = 1                      // raise this when a style changes, to redraw the kept pictures

    /// Makes the icon the first time, then keeps it in the app's caches.
    public static func icon(_ generation: ConsoleGeneration, id: String, disc: URL) async -> CGImage? {
        await Task.detached(priority: .utility) {
            let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("DiscArt")
            let name = id.map { $0.isLetter || $0.isNumber || $0 == "-" ? $0 : "_" }
            let kept = folder.appendingPathComponent("ps\(generation.rawValue)-\(String(name))-\(version).png")
            if let image = load(kept) { return image }
            guard let image = picture(on: disc).flatMap({ styled($0, for: generation) }) else { return nil }
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            if let file = CGImageDestinationCreateWithURL(kept as CFURL, "public.png" as CFString, 1, nil) {
                CGImageDestinationAddImage(file, image, nil); CGImageDestinationFinalize(file)
            }
            return image
        }.value
    }

    /// The picture as the disc holds it. `disc` is an image file (.iso, .cso, .bin), an unpacked PS3 game, or a
    /// folder with a disc in it: an image, or a .cue and its tracks.
    public static func picture(on disc: URL) -> CGImage? {
        var folder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: disc.path, isDirectory: &folder) else { return nil }
        if folder.boolValue {
            if let icon = ["PS3_GAME/ICON0.PNG", "ICON0.PNG"].lazy.compactMap({ load(disc.appendingPathComponent($0)) }).first { return icon }
            return image(in: disc).flatMap { picture(on: $0) }
        }
        guard let reader = DiscReader(disc) else { return nil }
        return playStation2(reader) ?? playStation1(reader)
    }

    /// The disc image in a folder. A .cue names its tracks in order, and the first one holds the files.
    static func image(in folder: URL) -> URL? {
        let files = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? [])
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        if let cue = files.first(where: { $0.pathExtension.lowercased() == "cue" }), let data = try? Data(contentsOf: cue, options: .mappedIfSafe), data.count < 256 << 10,
           let line = String(decoding: data, as: UTF8.self).components(separatedBy: .newlines).first(where: { $0.uppercased().contains("FILE \"") }) {
            let name = line.components(separatedBy: "\"")[1]
            return files.first { $0.lastPathComponent.lowercased() == name.lowercased() }   // only a file beside the .cue
        }
        return files.first { ["iso", "cso"].contains($0.pathExtension.lowercased()) }
    }

    private static func load(_ url: URL) -> CGImage? {
        CGImageSourceCreateWithURL(url as CFURL, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
    }
}

// MARK: - The three styles

extension DiscArt {
    public static func styled(_ picture: CGImage, for generation: ConsoleGeneration) -> CGImage? {
        switch generation {
        case .ps1: return block(picture)
        case .ps2: return label(picture)
        case .ps3: return silver(picture)
        }
    }

    /// PS3: the silver of the menu's icons. A logo keeps its own outline; a photo becomes a plate with round corners.
    private static func silver(_ picture: CGImage) -> CGImage? {
        guard var canvas = Canvas(fitting: picture, longest: 480) else { return nil }
        let tone = canvas.tones(), logo = canvas.isLogo
        for y in 0..<canvas.height {
            for x in 0..<canvas.width {
                let at = y * canvas.width + x
                let light = logo ? 0.78 + 0.22 * tone[at] : 0.07 + 0.93 * tone[at]
                let shade = light * (1 - 0.12 * Double(y) / Double(canvas.height))
                canvas.set(at, 0.863 * shade, 0.863 * shade, 0.882 * shade,
                           canvas.alpha(at) * (logo ? 1 : canvas.corner(x, y, Double(canvas.height) * 0.09)))
            }
        }
        return canvas.image
    }

    /// PS2: printed on a disc, in the menu's cold blue light.
    private static func label(_ picture: CGImage) -> CGImage? {
        let size = 320
        guard let whole = Canvas(fitting: picture, longest: 640), let source = whole.isLogo ? Canvas(fitting: whole.trimmed(picture), longest: 640) : whole,
              let blank = Canvas(width: size, height: size, draw: { _ in }) else { return nil }
        var canvas = blank
        let tone = source.tones(), logo = whole.isLogo
        // A logo fits across the disc, above the hole; a picture covers it.
        let radius = Double(size) / 2 - 1
        let scale = logo ? max(Double(source.width) / (radius * 1.46), Double(source.height) / (radius * 0.5)) : min(Double(source.width), Double(source.height)) / (radius * 2)
        for y in 0..<size {
            for x in 0..<size {
                let dx = Double(x) + 0.5 - Double(size) / 2, dy = Double(y) + 0.5 - Double(size) / 2
                let from = (dx * dx + dy * dy).squareRoot(), part = from / radius
                func edge(_ at: Double) -> Double { min(max(from - at * radius + 0.5, 0), 1) }
                // Light falls on a disc in two opposite fans.
                let fan = pow(abs(cos(atan2(dy, dx) - 0.9)), 14)
                var (r, g, b) = (0.13 + 0.22 * fan, 0.19 + 0.28 * fan, 0.36 + 0.34 * fan)
                let u = Int(dx * scale + Double(source.width) / 2)
                let v = Int((dy + (logo ? radius * 0.52 : 0)) * scale + Double(source.height) / 2)
                if u >= 0, v >= 0, u < source.width, v < source.height, part > 0.30 {
                    let at = v * source.width + u, a = source.alpha(at), light = logo ? 0.7 + 0.3 * tone[at] : tone[at]
                    let own = source.colour(at)
                    // Mostly blue light, with a little of the picture's own colour left in.
                    let blue = (0.05 + 0.80 * light, 0.07 + 0.86 * light, 0.17 + 0.83 * light)
                    let k = a * (logo ? 1 : 0.94), keep = 0.28
                    r += (blue.0 * (1 - keep) + own.0 * keep + 0.10 * fan - r) * k
                    g += (blue.1 * (1 - keep) + own.1 * keep + 0.12 * fan - g) * k
                    b += (blue.2 * (1 - keep) + own.2 * keep + 0.16 * fan - b) * k
                }
                let ring = part < 0.30 ? 0.55 : 1, rim = 1 - 0.35 * max(0, (part - 0.93) / 0.07)
                if part < 0.30 { (r, g, b) = (0.35 + 0.35 * fan, 0.40 + 0.35 * fan, 0.52 + 0.35 * fan) }
                canvas.set(y * size + x, r * rim, g * rim, b * rim, edge(0.13) * (1 - edge(1)) * ring)
            }
        }
        return canvas.image
    }

    /// PS1: a memory card picture, 48 blocks across in 16 colours.
    private static func block(_ picture: CGImage) -> CGImage? {
        let size = 48, side = Double(size)
        // These pictures were 512 wide but shown 4:3. Squeezed a little more, so a title is not cut off at the sides.
        let shape = picture.width > picture.height * 3 / 2 ? 1.08 : Double(picture.width) / Double(picture.height)
        guard var canvas = Canvas(width: size, height: size, draw: { context in
            context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1)); context.fill(CGRect(x: 0, y: 0, width: side, height: side))
            let wide = side * max(shape, 1), high = side * max(1 / shape, 1)
            context.draw(picture, in: CGRect(x: (side - wide) / 2, y: (side - high) / 2, width: wide, height: high))
        }) else { return nil }
        var pixels = (0..<size * size).map { canvas.colour($0) }
        let low = pixels.map { min($0.0, $0.1, $0.2) }.min() ?? 0, high = pixels.map { max($0.0, $0.1, $0.2) }.max() ?? 1
        let gain = 1 / max(high - low, 0.2)
        pixels = pixels.map { (($0.0 - low) * gain, ($0.1 - low) * gain, ($0.2 - low) * gain) }
        let colours = palette(pixels)
        let grid: [Double] = [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5]
        for at in pixels.indices {
            let nudge = (grid[(at / size % 4) * 4 + at % 4] / 15 - 0.5) * 0.05, p = pixels[at]
            let near = colours.min { distance($0, (p.0 + nudge, p.1 + nudge, p.2 + nudge)) < distance($1, (p.0 + nudge, p.1 + nudge, p.2 + nudge)) }!
            canvas.set(at, near.0, near.1, near.2, 1)
        }
        return canvas.enlarged(4)
    }

    private typealias Colour = (Double, Double, Double)
    private static func distance(_ a: Colour, _ b: Colour) -> Double {
        (a.0 - b.0) * (a.0 - b.0) + (a.1 - b.1) * (a.1 - b.1) + (a.2 - b.2) * (a.2 - b.2)
    }
    /// Sixteen colours: keep halving the box with the widest spread, in the PS1's 5 bits a channel.
    private static func palette(_ pixels: [Colour]) -> [Colour] {
        func spread(_ box: [Colour], _ part: (Colour) -> Double) -> Double { let all = box.map(part); return all.max()! - all.min()! }
        let parts: [(Colour) -> Double] = [{ $0.0 }, { $0.1 }, { $0.2 }]
        func widest(_ box: [Colour]) -> Double { parts.map { spread(box, $0) }.max()! }
        var boxes = [pixels]
        while boxes.count < 16 {
            let i = boxes.indices.max { widest(boxes[$0]) * Double(boxes[$0].count).squareRoot() < widest(boxes[$1]) * Double(boxes[$1].count).squareRoot() }!
            guard boxes[i].count > 1 else { break }
            let part = parts.max { spread(boxes[i], $0) < spread(boxes[i], $1) }!
            let sorted = boxes[i].sorted { part($0) < part($1) }
            boxes[i] = Array(sorted[..<(sorted.count / 2)]); boxes.append(Array(sorted[(sorted.count / 2)...]))
        }
        func five(_ value: Double) -> Double { (value * 31).rounded() / 31 }
        return boxes.map { box in
            let n = Double(box.count)
            return (five(box.reduce(0) { $0 + $1.0 } / n), five(box.reduce(0) { $0 + $1.1 } / n), five(box.reduce(0) { $0 + $1.2 } / n))
        }
    }
}

/// Pixels to work on, 0...1 a channel.
private struct Canvas {
    let width: Int, height: Int
    private var bytes: [UInt8]
    private static let space = CGColorSpace(name: CGColorSpace.sRGB)!

    init?(width: Int, height: Int, draw: (CGContext) -> Void) {
        self.width = width; self.height = height
        bytes = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = bytes.withUnsafeMutableBytes { memory -> Bool in
            guard let context = CGContext(data: memory.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                          space: Self.space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.interpolationQuality = .high
            draw(context)
            return true
        }
        if !drawn { return nil }
    }
    init?(fitting picture: CGImage, longest: Int) {
        guard picture.width > 0, picture.height > 0 else { return nil }
        let scale = Double(longest) / Double(max(picture.width, picture.height))
        let w = max(1, Int(Double(picture.width) * scale)), h = max(1, Int(Double(picture.height) * scale))
        self.init(width: w, height: h) { $0.draw(picture, in: CGRect(x: 0, y: 0, width: w, height: h)) }
    }

    func alpha(_ at: Int) -> Double { Double(bytes[at * 4 + 3]) / 255 }
    func colour(_ at: Int) -> (Double, Double, Double) {
        let a = Double(bytes[at * 4 + 3])
        return a < 1 ? (0, 0, 0) : (min(1, Double(bytes[at * 4]) / a), min(1, Double(bytes[at * 4 + 1]) / a), min(1, Double(bytes[at * 4 + 2]) / a))
    }
    mutating func set(_ at: Int, _ r: Double, _ g: Double, _ b: Double, _ a: Double) {
        func byte(_ value: Double) -> UInt8 { UInt8(min(max(value, 0), 1) * 255) }
        bytes[at * 4] = byte(min(r, 1) * a); bytes[at * 4 + 1] = byte(min(g, 1) * a); bytes[at * 4 + 2] = byte(min(b, 1) * a); bytes[at * 4 + 3] = byte(a)
    }

    /// A picture cut out around its letters, not a full frame.
    var isLogo: Bool { (0..<width * height).reduce(0) { $0 + (alpha($1) < 0.1 ? 1 : 0) } > width * height / 5 }

    /// Without the empty space around a logo. Its soft glow does not count.
    func trimmed(_ picture: CGImage) -> CGImage {
        let seen = (0..<width * height).filter { alpha($0) > 0.5 }
        guard let top = seen.first, let bottom = seen.last, let left = seen.map({ $0 % width }).min(), let right = seen.map({ $0 % width }).max() else { return picture }
        let scale = Double(picture.width) / Double(width)
        return picture.cropping(to: CGRect(x: Double(left) * scale, y: Double(top / width) * scale, width: Double(right - left + 1) * scale,
                                           height: Double(bottom / width - top / width + 1) * scale).insetBy(dx: -4, dy: -4).integral) ?? picture
    }

    /// Light and dark, stretched to the full range. Strong colours count as light, so a red title still reads.
    func tones() -> [Double] {
        let light = (0..<width * height).map { at -> Double in
            let (r, g, b) = colour(at)
            return max(0.30 * r + 0.55 * g + 0.15 * b, 0.62 * max(r, g, b))
        }
        let seen = light.indices.filter { alpha($0) > 0.5 }.map { light[$0] }.sorted()
        guard let first = seen.first else { return light }
        let low = min(seen[seen.count * 4 / 100], first + 0.3), high = seen[seen.count * 96 / 100]
        return light.map { let t = min(max(($0 - low) / max(high - low, 0.2), 0), 1); return t * t * (3 - 2 * t) }
    }

    func corner(_ x: Int, _ y: Int, _ radius: Double) -> Double {
        let w = Double(width) / 2, h = Double(height) / 2
        let dx = max(abs(Double(x) + 0.5 - w) - w + radius, 0), dy = max(abs(Double(y) + 0.5 - h) - h + radius, 0)
        return min(max(radius - (dx * dx + dy * dy).squareRoot() + 0.5, 0), 1)
    }

    func enlarged(_ times: Int) -> CGImage? {
        guard let image else { return nil }
        return Canvas(width: width * times, height: height * times) {
            $0.interpolationQuality = .none
            $0.draw(image, in: CGRect(x: 0, y: 0, width: width * times, height: height * times))
        }?.image
    }
    var image: CGImage? {
        CGDataProvider(data: Data(bytes) as CFData).flatMap {
            CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: Self.space,
                    bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: $0, decode: nil,
                    shouldInterpolate: true, intent: .defaultIntent)
        }
    }
}

// MARK: - Finding the picture on the disc

extension DiscArt {
    private static func make(_ width: Int, _ height: Int, _ pixel: (Int) -> (UInt8, UInt8, UInt8, UInt8)) -> CGImage? {
        guard width > 0, height > 0, width <= 2048, height <= 2048 else { return nil }
        var bytes = [UInt8](); bytes.reserveCapacity(width * height * 4)
        for at in 0..<width * height { let (r, g, b, a) = pixel(at); bytes += [r, g, b, a] }
        return CGDataProvider(data: Data(bytes) as CFData).flatMap {
            CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
                    provider: $0, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        }
    }

    // PS1. The title screen is a bank of EA shapes (*TITLE.PSH) or, in the last games, plain TIM pictures.

    static func playStation1(_ disc: DiscReader) -> CGImage? {
        let names = disc.files.keys.sorted()
        // The first game has a second title screen for Japan.
        for name in names.filter({ $0.hasSuffix("TITLE.PSH") }).sorted(by: { !$0.contains("JTITLE") && $1.contains("JTITLE") }) {
            if let image = shapes(disc.read(disc.files[name]!)) { return image }
        }
        let pictures = names.filter { $0.hasSuffix(".TIM") && $0.contains("LOADING/") }
        let first = pictures.filter { $0.contains("DEBUT") } + pictures.filter { !$0.contains("LEGAL") }
        return first.lazy.compactMap { tim(disc.read(disc.files[$0]!)) }.first { $0.width >= 256 }
    }

    /// The largest picture in the bank, with the English title pieces laid on it where the game puts them.
    static func shapes(_ packed: [UInt8]) -> CGImage? {
        let bank = unpack(packed)
        guard bank.starts(with: Array("SHPP".utf8)) else { return nil }
        var found: [(name: String, image: CGImage, x: Int, y: Int)] = []
        for i in 0..<min(bank.int32(8), 64) {
            let entry = 16 + i * 8
            guard entry + 8 <= bank.count else { break }
            let name = String(decoding: bank[entry..<entry + 4], as: UTF8.self)
            var at = bank.int32(entry + 4), kind = -1, w = 0, h = 0, x = 0, y = 0, data: [UInt8] = [], colours: [Int] = []
            for _ in 0..<16 {
                guard at > 0, at + 16 <= bank.count else { break }
                let next = bank.int32(at) >> 8, type = Int(bank[at])
                if (0x40...0x43).contains(type & 0x7f) {
                    kind = type & 3; w = bank.int16(at + 4) & 0xfff; h = bank.int16(at + 6) & 0xfff
                    x = bank.int16(at + 8); y = bank.int16(at + 10)
                    data = Array(bank[(at + 16)...])
                    if type & 0x80 != 0 { data = unpack(data) }
                } else if type == 0x23 { colours = (0..<bank.int16(at + 4)).map { bank.int16(at + 16 + $0 * 2) } }
                if next == 0 { break }
                at += next
            }
            if kind >= 0, let image = pixels(kind, w, h, data, colours) { found.append((name, image, x, y)) }
        }
        guard let back = found.max(by: { $0.image.width * $0.image.height < $1.image.width * $1.image.height }), back.image.width >= 256 else { return nil }
        let title = found.filter { ["thee", "need", "forr", "sped"].contains($0.name) && $0.image.width < back.image.width }
        guard !title.isEmpty, let context = CGContext(data: nil, width: back.image.width, height: back.image.height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return back.image }
        context.draw(back.image, in: CGRect(x: 0, y: 0, width: back.image.width, height: back.image.height))
        for piece in title {
            context.draw(piece.image, in: CGRect(x: piece.x - back.x, y: back.image.height - (piece.y - back.y) - piece.image.height, width: piece.image.width, height: piece.image.height))
        }
        return context.makeImage()
    }

    static func tim(_ file: [UInt8]) -> CGImage? {
        guard file.count > 20, file.int32(0) == 0x10 else { return nil }
        let flags = file.int32(4), kind = flags & 3
        var at = 8, colours: [Int] = []
        if flags & 8 != 0 {
            let length = file.int32(8)
            guard length >= 12, length < file.count else { return nil }
            colours = (0..<(length - 12) / 2).map { file.int16(20 + $0 * 2) }; at += length
        }
        guard at + 12 < file.count else { return nil }
        return pixels(kind, file.int16(at + 8) * 16 / [4, 8, 16, 24][kind], file.int16(at + 10), Array(file[(at + 12)...]), colours)
    }

    /// 4, 8, 16 or 24 bits a pixel, rows padded to two bytes. Colour 0 is see-through.
    private static func pixels(_ kind: Int, _ w: Int, _ h: Int, _ data: [UInt8], _ colours: [Int]) -> CGImage? {
        let row = ((w * [4, 8, 16, 24][kind] + 15) / 16) * 2
        guard w > 0, h > 0, data.count >= row * h else { return nil }
        func colour(_ v: Int) -> (UInt8, UInt8, UInt8, UInt8) {
            func five(_ part: Int) -> UInt8 { UInt8((part & 31) * 255 / 31) }
            return (five(v), five(v >> 5), five(v >> 10), v == 0 ? 0 : 255)
        }
        return make(w, h) { at in
            let x = at % w, line = at / w * row
            if kind == 3 { return (data[line + x * 3], data[line + x * 3 + 1], data[line + x * 3 + 2], 255) }
            if kind == 2 { return colour(data.int16(line + x * 2)) }
            let index = kind == 1 ? Int(data[line + x]) : Int(data[line + x / 2]) >> (4 * (x & 1)) & 15
            return colour(index < colours.count ? colours[index] : 0)
        }
    }

    /// EA's packing (10 FB). Anything else comes back as it is.
    static func unpack(_ data: [UInt8]) -> [UInt8] {
        guard data.count > 8, data[1] == 0xfb, data[0] & 0xfe == 0x10 else { return data }
        var at = data[0] & 1 != 0 ? 5 : 2
        let size = Int(data[at]) << 16 | Int(data[at + 1]) << 8 | Int(data[at + 2]); at += 3
        var out = [UInt8](); out.reserveCapacity(size)
        while at + 4 <= data.count, out.count < size {
            let c = Int(data[at]), b1 = Int(data[at + 1]), b2 = Int(data[at + 2]), b3 = Int(data[at + 3])
            var plain = c & 3, copy = 0, back = 0
            switch c {
            case ..<0x80: copy = (c >> 2 & 7) + 3; back = (c & 0x60) << 3 + b1 + 1; at += 2
            case ..<0xc0: plain = b1 >> 6; copy = (c & 63) + 4; back = (b1 & 63) << 8 + b2 + 1; at += 3
            case ..<0xe0: copy = (c & 12) << 6 + b3 + 5; back = (c & 16) << 12 + b1 << 8 + b2 + 1; at += 4
            case ..<0xfc: plain = (c & 31 + 1) * 4; at += 1
            default: at += 1
            }
            guard at + plain <= data.count else { break }
            out += data[at..<at + plain]; at += plain
            guard back <= out.count else { break }
            for _ in 0..<copy { out.append(out[out.count - back]) }
            if c >= 0xfc { break }
        }
        return out
    }

    // PS2. The later games keep their logo in a pack of textures the game loads first.

    static func playStation2(_ disc: DiscReader) -> CGImage? {
        guard let list = disc.files.first(where: { $0.key.hasSuffix("ZDIR.BIN") })?.value else { return nil }
        // The archives are ZZDATA0.BIN and on, or 00PADFIL.BIN, 01MOVIES.BIN and on.
        let archives = disc.files.keys.filter {
            let name = $0.split(separator: "/").last ?? ""
            return name.hasSuffix(".BIN") && (name.hasPrefix("ZZDATA") || name.prefix(2).allSatisfy(\.isNumber))
        }.sorted()
        let table = disc.read(list)
        for at in stride(from: 0, to: table.count - 23, by: 24) where table.int32(at) == 0x9a06_e062 {  // Global\UniqueBootTextures.tpk
            let archive = table.int32(at + 4), size = table.int32(at + 16)
            guard archives.indices.contains(archive), size < 8 << 20 else { return nil }
            return logo(disc.read(disc.files[archives[archive]]!.sector + table.int32(at + 8), size))
        }
        return nil
    }

    static func logo(_ pack: [UInt8]) -> CGImage? {
        var lists: [(Int, Int)] = [], pictures: [Int] = []
        func walk(_ from: Int, _ end: Int, _ depth: Int) {
            var at = from
            while at + 8 <= end {
                let kind = pack.int32(at), size = pack.int32(at + 4)
                guard at + 8 + size <= end else { return }
                if kind & 0x8000_0000 != 0, depth < 8 { walk(at + 8, at + 8 + size, depth + 1) }
                if kind == 0x3331_0004 { lists.append((at + 8, at + 8 + size)) }
                if kind == 0x3332_0002 { pictures.append((at + 8 + 127) & ~127) }
                at += 8 + size
            }
        }
        walk(0, pack.count, 0)
        for ((from, end), base) in zip(lists, pictures) {
            var at = from
            while at + 89 < end {
                let letters = Int(pack[at + 88])
                guard at + 89 + letters <= end else { break }
                let name = String(decoding: pack[at + 89..<at + 89 + letters].prefix { $0 != 0 }, as: UTF8.self)
                if name.hasSuffix("_LOGO"), pack.int16(at + 40) >= 256,
                   let image = texture(pack, base + pack.int32(at + 20), base + pack.int32(at + 24), pack.int32(at + 28), pack.int16(at + 40), pack.int16(at + 42)) {
                    return image
                }
                at += 89 + letters
            }
        }
        return nil
    }

    /// The PS2 stores 8-bit and 4-bit textures in the order its video memory likes; this puts the pixels back in rows.
    private static func texture(_ pack: [UInt8], _ data: Int, _ colours: Int, _ size: Int, _ w: Int, _ h: Int) -> CGImage? {
        let four = size == w * h / 2
        guard w > 0, h > 0, four || size == w * h, data >= 0, colours >= 0, data + size <= pack.count,
              colours + (four ? 64 : 1024) <= pack.count else { return nil }
        return make(w, h) { at in
            let x = at % w, y = at / w
            let block = (y & ~15) * w + (x & ~15) * 2, shift = ((y + 2) >> 2 & 1) * 4
            let column = ((((y & ~3) >> 1) + (y & 1)) & 7) * w * 2 + ((x + shift) & 7) * 4
            let from = block + column + (y >> 1 & 1) + (x >> 2 & 2)
            guard from < w * h else { return (0, 0, 0, 0) }
            var index = four ? Int(pack[data + from / 2]) >> (4 * (from & 1)) & 15 : Int(pack[data + from])
            if !four { index = index & ~0x18 | (index & 8) << 1 | (index & 16) >> 1 }
            let c = colours + index * 4
            return (pack[c], pack[c + 1], pack[c + 2], UInt8(min(255, Int(pack[c + 3]) * 2)))
        }
    }
}
