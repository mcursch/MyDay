import SwiftUI

/// Color schemes, matching the website's. The choice is stored on this iPhone under `Theme.key`.
enum Theme: String, CaseIterable, Identifiable {
    case blossom, green, mono, blue, purple, orange, rose

    static let key = "theme"
    /// Used until another is chosen.
    static let standard = Theme.blossom
    var id: String { rawValue }

    private struct Palette {
        let title: String
        let tint: (light: UInt, dark: UInt)
        /// Newbie to World class, stepping away from the background.
        let ranks: (light: [UInt], dark: [UInt])
    }

    private var palette: Palette {
        switch self {
        case .blossom:
            Palette(title: "Blossom", tint: (0xA8447A, 0xF7B9D3),
                    ranks: ([0xF6C6DB, 0xE5A0C2, 0xCF7CA8, 0xAB5A88, 0x80416A, 0x502643],
                            [0x6B3F70, 0x8F5589, 0xB46CA3, 0xD68BBB, 0xF0B0D2, 0xFDE0EE]))
        case .green:
            Palette(title: "Green", tint: (0x1C7F4C, 0x6DC88F),
                    ranks: ([0xB6E1C3, 0x88C99E, 0x5EAF7D, 0x3B8D5D, 0x296944, 0x174229],
                            [0x26593B, 0x357950, 0x489A68, 0x68B986, 0x95D6AB, 0xD2F6DD]))
        case .mono:
            Palette(title: "Black & white", tint: (0x0B0B0B, 0xEEEEEE),
                    ranks: ([0xD4D4D4, 0xB7B7B7, 0x9B9B9B, 0x7A7A7A, 0x5B5B5B, 0x383838],
                            [0x4D4D4D, 0x696969, 0x868686, 0xA4A4A4, 0xC4C4C4, 0xEBEBEB]))
        case .blue:
            Palette(title: "Blue", tint: (0x2C6FAE, 0x73B6FA),
                    ranks: ([0xB7D8FB, 0x8BBCEF, 0x64A0DD, 0x437EB9, 0x305E8B, 0x1B3A58],
                            [0x2B5074, 0x3B6C9D, 0x4F8AC6, 0x6DA9E7, 0x97C9FD, 0xDEEDFE]))
        case .purple:
            Palette(title: "Purple", tint: (0x775AA6, 0xBD9FF2),
                    ranks: ([0xDACCF7, 0xC0ABE9, 0xA68BD5, 0x856AB2, 0x634E86, 0x3D3054],
                            [0x534370, 0x715C97, 0x9076BE, 0xAF95DF, 0xCDB7F6, 0xEEE7FE]))
        case .orange:
            Palette(title: "Orange", tint: (0x9D580C, 0xE99E5E),
                    ranks: ([0xF3CCAD, 0xE2AA7C, 0xCD8A51, 0xA9692E, 0x7F4D20, 0x502F10],
                            [0x6B421F, 0x905B2A, 0xB6753B, 0xD7935A, 0xF0B788, 0xFEE6D4]))
        case .rose:
            Palette(title: "Rose", tint: (0xA34A62, 0xF190A7),
                    ranks: ([0xF8C4CF, 0xE99FB0, 0xD47D92, 0xB05C71, 0x844454, 0x532833],
                            [0x6F3B47, 0x965061, 0xBD687D, 0xDF879B, 0xF7ACBC, 0xFEE3E8]))
        }
    }

    var title: String { palette.title }

    var tint: Color {
        let tint = palette.tint
        return Color(uiColor: UIColor { UIColor(Self.color($0.userInterfaceStyle == .dark ? tint.dark : tint.light)) })
    }

    func rank(_ level: Int, _ scheme: ColorScheme) -> Color {
        let shades = scheme == .dark ? palette.ranks.dark : palette.ranks.light
        return Self.color(shades[min(max(level, 0), shades.count - 1)])
    }

    private static func color(_ hex: UInt) -> Color {
        Color(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
    }
}
