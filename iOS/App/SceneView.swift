import SwiftUI

/// A lake below Mount Fuji, drawn in a 1600 x 520 box. MyDay/src/components/Scene.tsx holds the same picture.
struct SceneView: View {
    let colors: SceneColors
    /// 0–1: how much of the day's habits are done. More trees bloom as it grows.
    let bloom: Double
    /// Room above the picture for words, filled with sky.
    var sky: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Canvas { context, size in Self.draw(&context, size, sky, colors, bloom) }
            TimelineView(.animation(minimumInterval: 1 / 15, paused: reduceMotion)) { timeline in
                Canvas { context, size in
                    Self.drift(&context, size, sky, colors, reduceMotion ? nil : timeline.date.timeIntervalSinceReferenceDate)
                }
            }
        }
        .background(Color(hex: colors.sky[0]))
        .accessibilityHidden(true)
    }

    /// Centered and resting on the bottom edge. Narrow screens show the middle.
    private static func place(_ context: inout GraphicsContext, _ size: CGSize, _ sky: CGFloat) {
        let scale = max(size.width / 1600, (size.height - sky) / 520)
        context.translateBy(x: size.width / 2 - 800 * scale, y: size.height - 520 * scale)
        context.scaleBy(x: scale, y: scale)
    }

    private static func vertical(_ colors: [UInt], _ top: CGFloat, _ bottom: CGFloat) -> GraphicsContext.Shading {
        .linearGradient(Gradient(colors: colors.map { Color(hex: $0) }), startPoint: CGPoint(x: 0, y: top), endPoint: CGPoint(x: 0, y: bottom))
    }

    private static func circle(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> Path { Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)) }

    private static func glow(_ color: UInt, _ opacity: Double, _ center: CGPoint, _ radius: CGFloat) -> GraphicsContext.Shading {
        .radialGradient(Gradient(colors: [Color(hex: color).opacity(opacity), Color(hex: color).opacity(opacity * 0.35), .clear]), center: center, startRadius: 0, endRadius: radius)
    }

    private static func draw(_ context: inout GraphicsContext, _ size: CGSize, _ sky: CGFloat, _ c: SceneColors, _ bloom: Double) {
        place(&context, size, sky)
        func fill(_ path: Path, _ color: UInt, _ opacity: Double = 1) { context.fill(path, with: .color(Color(hex: color).opacity(opacity))) }

        context.fill(Path(CGRect(x: 0, y: 0, width: 1600, height: 360)), with: vertical(c.sky, 0, 360))
        context.fill(circle(c.orbAt.x, c.orbAt.y, 120), with: glow(c.orb, 0.5, c.orbAt, 120))
        fill(circle(c.orbAt.x, c.orbAt.y, 31), c.orb)
        for (x, y, r) in [(-9.0, -8.0, 6.0), (10, 5, 8), (-7, 13, 4)] { fill(circle(c.orbAt.x + x, c.orbAt.y + y, r), 0x6B5F9A, c.craters) }
        fill(Art.clouds, 0xFFFFFF, c.clouds)
        fill(Art.far, c.far)
        context.fill(Art.fuji, with: vertical(c.fuji, 77, 352))
        context.drawLayer { layer in
            layer.clip(to: Art.fuji)
            layer.fill(Art.snow, with: .color(Color(hex: c.snow).opacity(0.82)))
        }
        context.fill(Path(CGRect(x: 0, y: 350, width: 1600, height: 170)), with: vertical(c.water, 350, 520))
        fill(Art.reflection, c.fuji[0], 0.28)
        for n in 0..<26 {
            let x = 380 + Art.scatter(n, 9) * 860, y = 362 + Art.scatter(n, 10) * 100
            context.stroke(Path { $0.move(to: CGPoint(x: x, y: y)); $0.addLine(to: CGPoint(x: x + 20 + Art.scatter(n, 11) * 60, y: y)) }, with: .color(.white.opacity(0.2)), lineWidth: 1.6)
        }
        fill(Art.boat, c.wood)
        fill(circle(1011, 367, 3), c.lamp)
        fill(Art.torii, c.torii)
        for shore in Art.shores { context.fill(shore, with: vertical(c.land, 366, 520)) }
        fill(Art.bridge, c.torii)
        fill(Art.pagoda, c.wood)
        fill(Art.pagodaWindows, c.lamp)
        fill(Art.house, c.wood)
        fill(Art.houseWindows, c.lamp)
        fill(Art.roof, c.wood)
        context.fill(Art.roof, with: .color(.white.opacity(0.2)))
        for (n, tree) in Art.trees.enumerated() {
            var copy = context
            copy.translateBy(x: tree.x, y: tree.y)
            copy.scaleBy(x: tree.size, y: tree.size)
            TreeArt.draw(&copy, c, bloom * Double(Art.trees.count) - Double(n))
        }
        for (x, y) in Art.lanterns {
            fill(Art.lantern.offsetBy(dx: x, dy: y), c.wood)
            fill(Art.lanternWindow.offsetBy(dx: x, dy: y), c.lamp)
        }
        for deer in Art.deer { fill(deer.body, 0xB58562); context.stroke(deer.antlers, with: .color(Color(hex: 0xB58562)), lineWidth: 1.5) }
    }

    /// The moving parts: stars, lantern light and petals. A nil time keeps them still.
    private static func drift(_ context: inout GraphicsContext, _ size: CGSize, _ sky: CGFloat, _ c: SceneColors, _ time: Double?) {
        if c.stars > 0 {
            // Stars also fill the sky above the picture, but stay out of the mountain.
            for n in 0..<46 {
                let x = Art.scatter(n, 1) * size.width, y = Art.scatter(n, 2) * (sky + (size.height - sky) * 0.3)
                if y > sky, abs(x - size.width / 2) < size.width * 0.34 { continue }
                if sky > 0, y > 14, y < sky + 12 { continue } // Dots between the words look like punctuation.
                let twinkle = time.map { 0.62 + 0.38 * sin($0 * 1.2 + Double(n) * 2.1) } ?? 1
                context.fill(circle(x, y, 0.5 + Art.scatter(n, 3) * 0.9), with: .color(.white.opacity(c.stars * twinkle)))
            }
        }
        place(&context, size, sky)
        for (n, lantern) in Art.lanterns.enumerated() where c.lamps > 0 {
            let center = CGPoint(x: lantern.0, y: lantern.1 - 15)
            let flicker = time.map { 0.88 + 0.12 * sin($0 * 1.6 + Double(n)) } ?? 1
            context.fill(circle(center.x, center.y, 46), with: glow(0xFFCF7D, 0.65 * c.lamps * flicker, center, 46))
        }
        guard let time else { return }
        for n in 0..<14 {
            let length = 13 + Art.scatter(n, 8) * 9
            let t = (time / length + Art.scatter(n, 7)).truncatingRemainder(dividingBy: 1)
            var copy = context
            copy.translateBy(x: 500 + Art.scatter(n, 5) * 760 - 190 * t, y: 250 + Art.scatter(n, 6) * 120 + 190 * t)
            copy.rotate(by: .degrees(300 * t))
            copy.fill(Path(ellipseIn: CGRect(x: -3.6, y: -2, width: 7.2, height: 4)), with: .color(Color(hex: c.petalLit).opacity(0.85 * min(1, 8 * t, 6 * (1 - t)))))
        }
    }
}

enum TreeArt {
    private static let bark = Art.path("M-5 0C-3-14-7-22-3-32L-25-47M-3-30L0-60M-2-27L26-48M5 0C4-12 2-20 2-30")
    private static let tufts: [(x: CGFloat, y: CGFloat, r: CGFloat)] = [(0, -58, 27), (-27, -46, 21), (27, -47, 22), (-13, -69, 19), (15, -70, 18), (-42, -37, 13), (43, -37, 13)]

    /// Stands on the origin, about 90 tall.
    static func draw(_ context: inout GraphicsContext, _ c: SceneColors, _ bloom: Double) {
        func circle(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ color: UInt, _ opacity: Double = 1) {
            context.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)), with: .color(Color(hex: color).opacity(opacity)))
        }
        let style = StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round)
        context.stroke(bark, with: .color(Color(hex: c.wood)), style: style)
        context.stroke(bark, with: .color(Color(hex: 0xC98F8F).opacity(0.25)), style: style)
        for tuft in tufts { circle(tuft.x * 0.85, tuft.y * 0.9, 2.4, c.petal) }
        for (n, tuft) in tufts.enumerated() {
            let size = min(1, max(0, bloom * Double(tufts.count) - Double(n)))
            guard size > 0 else { continue }
            circle(tuft.x, tuft.y, tuft.r * size, c.petal)
            circle(tuft.x - tuft.r * 0.25, tuft.y - tuft.r * 0.3, tuft.r * 0.6 * size, c.petalLit, 0.6)
        }
    }
}

/// A habit's own tree, which grows its blossom when `bloom` is animated.
struct TreeView: View, @preconcurrency Animatable {
    let colors: SceneColors
    var bloom: Double
    var animatableData: Double { get { bloom } set { bloom = newValue } }

    var body: some View {
        Canvas { context, size in
            let scale = min(size.width / 116, size.height / 102)
            context.translateBy(x: size.width / 2, y: size.height - 8 * scale)
            context.scaleBy(x: scale, y: scale)
            context.fill(Path(ellipseIn: CGRect(x: -34, y: -4, width: 68, height: 10)), with: .color(Color(hex: 0x8FCF9A).opacity(0.55)))
            TreeArt.draw(&context, colors, bloom)
        }
        .accessibilityHidden(true)
    }
}

private enum Art {
    static func scatter(_ n: Int, _ seed: Double) -> Double {
        let value = sin(Double(n) * 127.1 + seed * 311.7) * 43758.5453
        return value - value.rounded(.down)
    }

    /// Reads the SVG commands used here: M, L, H, V, Q, C and Z, absolute or relative.
    static func path(_ text: String) -> Path {
        var path = Path(), at = CGPoint.zero, start = CGPoint.zero, command: Character = "M"
        let scanner = Scanner(string: text)
        while !scanner.isAtEnd {
            if let next = scanner.scanCharacters(from: .letters)?.last { command = next }
            let base = command.isLowercase ? at : .zero
            func number() -> CGFloat { scanner.scanDouble().map { CGFloat($0) } ?? 0 }
            func point() -> CGPoint { let x = number(); return CGPoint(x: base.x + x, y: base.y + number()) }
            switch command.lowercased() {
            case "m": at = point(); start = at; path.move(to: at); command = command == "m" ? "l" : "L"
            case "l": at = point(); path.addLine(to: at)
            case "h": at.x = base.x + number(); path.addLine(to: at)
            case "v": at.y = base.y + number(); path.addLine(to: at)
            case "q": let control = point(); at = point(); path.addQuadCurve(to: at, control: control)
            case "c": let first = point(), second = point(); at = point(); path.addCurve(to: at, control1: first, control2: second)
            case "z": path.closeSubpath(); at = start
            default: return path
            }
        }
        return path
    }

    static let clouds = path("M90 205q40-26 78-8 34-30 78-4 42-10 62 16H60q6-8 30-4ZM1130 150q34-20 62-6 34-24 70 0 36-6 54 14h-214q4-10 28-8Z")
    static let far = path("M0 352V322q110-34 230-16 120-40 250-4 140-26 260 6h240q140-30 260-4 130-32 220-4 80-16 140 2v50Z")
    static let fuji = path("M285 352C470 312 610 205 724 84q12-11 26-7 14 6 27 0 15-7 27 1 14 6 25 0 15-5 27 7c114 120 262 227 450 267Z")
    static let snow = path("M560 60h490v118l-40-12-30 22-24-32-26 56-22-50-26 74-24-60-20 34-24-46-26 82-26-76-22 44-24-58-28 48-22-40-34 30Z")
    static let reflection = path("M420 352h770q-150 34-250 62-130 34-240 0-110-32-280-62Z")
    static let boat = path("M0 0h62q-8 12-20 12H18Q6 12 0 0ZM20-14h22V0H20Z").offsetBy(dx: 980, dy: 374)
    static let torii = path("M-54-76q54 12 108 0l5-9q-59 12-118 0ZM-44-54h88v7h-88ZM-36-70h8l-3 76h-9ZM28-70h8l4 76h-9ZM-4-68h8v16h-8Z").offsetBy(dx: 750, dy: 404)
    static let shores = [path("M0 384q120-26 236 2 150 2 236 36 120 20 196 66 20 18 14 32H0Z"),
                         path("M1600 366q-120-8-206 20-160 4-252 38-116 20-196 64-20 18-14 32h668Z")]
    static let bridge: Path = {
        var all = path("M618 500q182-84 364 0v12q-182-76-364 0ZM618 478q182-84 364 0v4q-182-84-364 0Z")
        for x: CGFloat in [640, 690, 745, 800, 855, 910, 960] {
            let step = (x - 800) / 182
            all.addRect(CGRect(x: x - 2.5, y: 434 + step * step * 42, width: 5, height: 28))
        }
        return all
    }()

    private static func floors(_ draw: (inout Path, CGFloat, CGFloat) -> Void) -> Path {
        var all = Path()
        for n in 0..<5 { draw(&all, 38 - CGFloat(n) * 5, 392 - CGFloat(n) * 29) }
        return all
    }
    static let pagoda: Path = {
        var all = floors { all, w, y in
            all.addRect(CGRect(x: 1452 - w, y: y - 20, width: 2 * w - 24, height: 20))
            all.addPath(path("M\(1435 - w) \(y - 17)q12-3 18-12h\(2 * w - 26)q6 9 18 12Z"))
        }
        all.addRect(CGRect(x: 1439, y: 216, width: 2, height: 28))
        return all
    }()
    static let pagodaWindows = floors { all, w, y in all.addRect(CGRect(x: 1458 - w, y: y - 14, width: 2 * w - 36, height: 10)) }
    static let house = path("M-64 0h128v-36H-64Z").offsetBy(dx: 1448, dy: 470)
    static let houseWindows = path("M-52-5h32v-24h-32ZM-14-5h28v-24h-28ZM20-5h32v-24H20Z").offsetBy(dx: 1448, dy: 470)
    static let roof = path("M-84-32q22-6 34-28H50q12 22 34 28Z").offsetBy(dx: 1448, dy: 470)
    static let lantern = path("M-5 0h10l-2-9h-6ZM-9-21h18l-5-7h-8Z")
    static let lanternWindow = Path(CGRect(x: -5.5, y: -21, width: 11, height: 12))
    /// In the order they bloom, from the middle outwards.
    static let trees: [(x: CGFloat, y: CGFloat, size: CGFloat)] = [(560, 448, 1), (1040, 446, 1), (410, 430, 0.9), (1190, 428, 0.95), (255, 428, 1.1), (1320, 424, 0.8), (110, 436, 1.05), (1545, 408, 0.8)]
    static let lanterns: [(CGFloat, CGFloat)] = [(330, 462), (505, 474), (625, 482), (975, 482), (1110, 470), (1260, 462), (180, 470)]
    static let deer: [(body: Path, antlers: Path)] = [CGAffineTransform(translationX: 372, y: 486), CGAffineTransform(a: -0.9, b: 0, c: 0, d: 0.9, tx: 1216, ty: 492)].map {
        (path("M0 0v-14l-7-13-7 1 2-5 8-3 8 13h17q7 1 7 8v13h-3l-1-10h-16l-1 10h-3l-1-10-2 10Z").applying($0), path("M-5-33l-3-9M-6-37l-5-3M-3-33l4-9M-1-37l5-2").applying($0))
    }
}
