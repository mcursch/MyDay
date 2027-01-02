import CoreText
import SwiftUI

/// The time of day sets the picture and the background colors: soft in the morning, bright by day, cherry pink at sunset, dark at night.
enum Scenery: String, CaseIterable, Identifiable {
    case auto, dawn, day, dusk, night

    static let key = "scene"
    var id: String { rawValue }
    var title: String { self == .auto ? "Match the time of day" : rawValue.capitalized }
    var symbol: String {
        switch self {
        case .auto: "clock"
        case .dawn: "sunrise"
        case .day: "sun.max"
        case .dusk: "sunset"
        case .night: "moon"
        }
    }

    /// The hour `auto` follows. The app's root view keeps the stored copy current.
    static let hourKey = "sceneHour"
    static var currentHour: Int {
        #if DEBUG
        if let clock = UserDefaults.standard.string(forKey: "clock").flatMap(Int.init) { return clock }
        #endif
        return Calendar.current.component(.hour, from: .now)
    }

    func colors(at hour: Int) -> SceneColors {
        switch self {
        case .dawn: .dawn
        case .day: .day
        case .dusk: .dusk
        case .night: .night
        case .auto:
            switch hour {
            case 5..<8: .dawn
            case 8..<17: .day
            case 17..<20: .dusk
            default: .night
            }
        }
    }
}

/// The pictures match the `data-scene` rules in MyDay/src/App.css.
struct SceneColors {
    var background, card, line: UInt
    let sky: [UInt], fuji: [UInt], water: [UInt], land: [UInt]
    let snow, far, wood, torii, petal, petalLit, orb: UInt
    var lamp: UInt = 0xFFDD8F
    let orbAt: CGPoint
    let stars, lamps, craters, clouds: Double
    /// Dark words on a pale background.
    var isLight = true

    static let night = SceneColors(background: 0x13123A, card: 0x232157, line: 0x3A3874, sky: [0x0B0D33, 0x2B2B78, 0x6F63B4], fuji: [0x8F8BE0, 0x34348A],
        water: [0x4A48A0, 0x15153F], land: [0x35466A, 0x161C3C], snow: 0xE5E3FF, far: 0x2F2F7A, wood: 0x1A1838, torii: 0xB0495A, petal: 0xE9B3D3, petalLit: 0xFFDCEC,
        orb: 0xFFF3CF, orbAt: CGPoint(x: 1010, y: 70), stars: 1, lamps: 1, craters: 0.14, clouds: 0.1, isLight: false)
    static let dawn = SceneColors(background: 0xFFE9DC, card: 0xFFF9F5, line: 0xF0CFBF, sky: [0x5B4A8C, 0xC882A8, 0xFFCFA6], fuji: [0xA88FC4, 0x6C5A98],
        water: [0xE7A9A5, 0x56467F], land: [0x6D7F7A, 0x33375A], snow: 0xFFF0EE, far: 0x8A6C9F, wood: 0x3B2A4C, torii: 0xCF5558, petal: 0xF5B4CB, petalLit: 0xFFE2EA,
        orb: 0xFFF0C9, orbAt: CGPoint(x: 1060, y: 250), stars: 0.25, lamps: 0.55, craters: 0, clouds: 0.4)
    static let day = SceneColors(background: 0xDDF0FC, card: 0xFFFFFF, line: 0xBFDCEE, sky: [0x3F8FD0, 0x86C2EA, 0xD9EEF8], fuji: [0x6F92C4, 0x47699F],
        water: [0x8FC8E6, 0x2C74A6], land: [0x86B978, 0x3F7A5D], snow: 0xFFFFFF, far: 0x7FA6C6, wood: 0x4B3A44, torii: 0xD9483F, petal: 0xF7B0CB, petalLit: 0xFFE0EC,
        orb: 0xFFF6CF, lamp: 0xFBE9C0, orbAt: CGPoint(x: 1030, y: 60), stars: 0, lamps: 0, craters: 0, clouds: 0.85)
    static let dusk = SceneColors(background: 0xFBC6D9, card: 0xFFF0F5, line: 0xEFA6C1, sky: [0x3A2561, 0xB3507C, 0xFFAE6E], fuji: [0x8A5A94, 0x4A346F],
        water: [0xE08A72, 0x3B2458], land: [0x5A5468, 0x271D3D], snow: 0xFFDCD2, far: 0x6E4379, wood: 0x2A1A35, torii: 0xC5473F, petal: 0xEBA0BD, petalLit: 0xFFD6DF,
        orb: 0xFFE2A6, orbAt: CGPoint(x: 1065, y: 262), stars: 0.3, lamps: 0.9, craters: 0, clouds: 0.3)
}

/// The colors chosen in Settings. A view that holds one is redrawn when they change.
@MainActor
struct Look: DynamicProperty {
    @AppStorage(Scenery.key) var scenery = Scenery.auto
    @AppStorage(Theme.key) var theme = Theme.standard
    @AppStorage(Scenery.hourKey) private var hour = Scenery.currentHour

    var scene: SceneColors {
        var colors = scenery.colors(at: hour)
        if theme == .mono { (colors.background, colors.card, colors.line) = colors.isLight ? (0xF0F0F0, 0xFFFFFF, 0xD6D6D6) : (0x000000, 0x151515, 0x2B2B2B) }
        return colors
    }
    var background: Color { Color(hex: scene.background) }
    var card: Color { Color(hex: scene.card) }
    var line: Color { Color(hex: scene.line) }
}

extension Color {
    /// Words and symbols on the accent color, which is deep on pale backgrounds and pale on dark ones.
    static let onTint = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: 0.11, green: 0.06, blue: 0.125, alpha: 1) : .white })

    init(hex: UInt) {
        self.init(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
    }
}

enum Serif {
    private static let name = "InstrumentSerif-Regular"

    /// Call once, before any view appears.
    @MainActor static func install() {
        if let url = Bundle.main.url(forResource: name, withExtension: "ttf") { CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil) }
        let bar = UINavigationBar.appearance()
        if let large = UIFont(name: name, size: 40), let small = UIFont(name: name, size: 22) {
            bar.largeTitleTextAttributes = [.font: UIFontMetrics(forTextStyle: .largeTitle).scaledFont(for: large, maximumPointSize: 56)]
            bar.titleTextAttributes = [.font: UIFontMetrics(forTextStyle: .headline).scaledFont(for: small, maximumPointSize: 30)]
        }
    }

    static func font(_ size: CGFloat, relativeTo style: Font.TextStyle = .title2) -> Font { .custom(name, size: size, relativeTo: style) }
}

/// A list on the scene's colors.
struct CozyList<Content: View>: View {
    private let look = Look()
    @ViewBuilder let content: Content

    var body: some View {
        List { Group { content }.listRowBackground(look.card).listRowSeparatorTint(look.line) }
            .scrollContentBackground(.hidden)
            .background(look.background.ignoresSafeArea())
    }
}

struct CozyForm<Content: View>: View {
    private let look = Look()
    @ViewBuilder let content: Content

    var body: some View {
        Form { Group { content }.listRowBackground(look.card).listRowSeparatorTint(look.line) }
            .scrollContentBackground(.hidden)
            .background(look.background.ignoresSafeArea())
    }
}

/// A rounded panel with a serif heading, outside lists.
struct Panel<Content: View, Accessory: View>: View {
    private let look = Look()
    let title: String
    var note: String?
    @ViewBuilder let accessory: Accessory
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(Serif.font(28)).accessibilityAddTraits(.isHeader)
                    if let note { Text(note).font(.footnote).foregroundStyle(.secondary) }
                }
                Spacer()
                accessory
            }
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(LinearGradient(colors: [look.card.mix(0.05), look.card], startPoint: .top, endPoint: .center), in: RoundedRectangle(cornerRadius: 22))
        .overlay { RoundedRectangle(cornerRadius: 22).stroke(look.line) }
    }
}

extension Panel where Accessory == EmptyView {
    init(title: String, note: String? = nil, @ViewBuilder content: () -> Content) {
        self.init(title: title, note: note, accessory: { EmptyView() }, content: content)
    }
}

private extension Color {
    /// Lightens by laying white over the color.
    func mix(_ white: Double) -> Color {
        let base = UIColor(self)
        var (r, g, b, a): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        base.getRed(&r, green: &g, blue: &b, alpha: &a)
        return Color(red: r + (1 - r) * white, green: g + (1 - g) * white, blue: b + (1 - b) * white)
    }
}
