import SwiftUI

// MARK: - Build 10: section & league palettes
//
// Every main screen has its own colour: the background glows with it (cross-fading when the section changes),
// glass is tinted with it and the selected segment / pill takes its accent. League palettes are our own colours
// read off each league's brand (approved mockups i20-menu 12–15); other leagues derive theirs from the catalogue colour.

struct Palette: Equatable {
    let id: String
    /// Brand hue (top-left glow), second brand hue (top-right glow), deep page colour, text-safe accent.
    let glow: String, glow2: String, base: String, accent: String

    var glowColor: Color { Color(hex: glow) }
    var glow2Color: Color { Color(hex: glow2) }
    var baseColor: Color { Color(hex: base) }
    var accentColor: Color { Color(hex: accent) }

    static let home = Palette(id: "home", glow: "0B7A4E", glow2: "0E5E43", base: "0B1512", accent: "4BE3A8")
    static let moments = Palette(id: "moments", glow: "7A2B2B", glow2: "4A2A6B", base: "150D10", accent: "FF8A80")
    static let legends = Palette(id: "legends", glow: "6B5320", glow2: "3A2E14", base: "14110A", accent: "E9CF95")
    static let play = Palette(id: "play", glow: "1F4E8C", glow2: "3B2D7A", base: "0A1020", accent: "7CC4FF")
    static let predict = Palette(id: "predict", glow: "4A3B9A", glow2: "2A2370", base: "0E0C1E", accent: "B8A9FF")
    static let quiz = Palette(id: "quiz", glow: "7A6020", glow2: "4A3410", base: "15110A", accent: "FFCF4A")
    static let search = Palette(id: "search", glow: "1E4A5A", glow2: "0E3A3A", base: "0B1214", accent: "7CC4FF")
    static let neutral = Palette(id: "neutral", glow: "1C2A30", glow2: "16222A", base: "0C1013", accent: "4BE3A8")

    /// Signature league palettes (app league key → palette).
    private static let leagues: [String: Palette] = {
        let rows: [(String, String, String, String, String)] = [
            ("soccer/eng.1", "5B1F8F", "E1306C", "1A0A2B", "C9A6FF"),
            ("soccer/esp.1", "D7263D", "FF7A59", "260A0E", "FF9A8A"),
            ("soccer/ita.1", "1F5FD1", "22C3E6", "08142E", "8FB8FF"),
            ("soccer/ger.1", "D20515", "7A0A12", "22070A", "FF8A8F"),
            ("soccer/fra.1", "16336E", "CDEB3A", "070F22", "DDF27A"),
            ("soccer/uefa.champions", "1B3A9A", "6C8CFF", "050B24", "A9BCFF"),
            ("soccer/uefa.europa", "F26522", "7A2E0B", "1F0D04", "FFB27E"),
            ("soccer/uefa.europa.conf", "13A04A", "B5F23A", "04180C", "9BEFA8"),
            ("soccer/uefa.wchampions", "2D3FBF", "B04BD1", "0C0A26", "C9B4FF"),
            ("soccer/ksa.1", "0E8F5B", "C7A44A", "041A11", "8FE6C0"),
            ("soccer/fm.524", "0B7A3E", "C8102E", "04170C", "8FE3B0"),
            ("soccer/usa.1", "1E2F6B", "B3122E", "080D20", "9EB2F0"),
            ("soccer/ned.1", "E5562A", "1B3B8C", "1C0B05", "FFAE8C"),
            ("soccer/por.1", "0E2C6B", "E5C14A", "060E22", "F0D98A"),
            ("soccer/jpn.1", "C8102E", "1C1C1C", "1E080B", "FF8C99"),
            ("basketball/nba", "1D428A", "C8102E", "08112A", "9DB6F0"),
            ("basketball/wnba", "E4572E", "3B1D0E", "1E0C05", "FFB08F"),
            ("football/nfl", "013369", "D50A0A", "040E1F", "90AEE0"),
            ("hockey/nhl", "5E6A71", "C9CED6", "0E1114", "D7DCE2"),
            ("baseball/mlb", "0E3A7A", "D62B3C", "050F22", "9CB8EB"),
            ("racing/f1", "E10600", "2A2A33", "1A0504", "FF8A80"),
            ("mma/ufc", "B00000", "4A4A4A", "160606", "FF8A8A"),
        ]
        var m: [String: Palette] = [:]
        for r in rows { m[r.0] = Palette(id: r.0, glow: r.1, glow2: r.2, base: r.3, accent: r.4) }
        return m
    }()

    static func league(_ key: String) -> Palette {
        if let p = leagues[key] { return p }
        let hex = LeagueCatalog.league(key)?.colorHex ?? "1C2A30"
        return Palette(id: key, glow: hex, glow2: HexMix.mix(hex, "FFFFFF", 0.25), base: HexMix.mix(hex, "0C1013", 0.86),
                       accent: HexMix.mix(hex, "FFFFFF", 0.55))
    }
}

enum HexMix {
    private static func rgb(_ h: String) -> (Double, Double, Double) {
        var s = h; while s.hasPrefix("#") { s.removeFirst() }
        let v = UInt64(s, radix: 16) ?? 0
        return (Double((v >> 16) & 0xFF), Double((v >> 8) & 0xFF), Double(v & 0xFF))
    }
    /// `a` mixed towards `b` by `t` (0 = a, 1 = b), as a 6-digit hex.
    static func mix(_ a: String, _ b: String, _ t: Double) -> String {
        let x = rgb(a), y = rgb(b)
        func c(_ p: Double, _ q: Double) -> Int { Int((p + (q - p) * t).rounded()).clamped(0, 255) }
        return String(format: "%02X%02X%02X", c(x.0, y.0), c(x.1, y.1), c(x.2, y.2))
    }
}

private extension Int {
    func clamped(_ lo: Int, _ hi: Int) -> Int { Swift.min(Swift.max(self, lo), hi) }
}

/// Full-screen backdrop in a palette: two soft glows from the top corners over a deep vertical wash.
/// A new palette cross-fades in over 0.35 s (Reduce Motion: instant).
struct SectionBackdrop: View {
    let palette: Palette
    var body: some View {
        ZStack {
            DS.night
            layer(palette)
                .id(palette.id)
                .transition(.opacity)
        }
        .animation(UIAccessibility.isReduceMotionEnabled ? nil : .easeInOut(duration: B24Legacy.on ? 0.35 : 0.18), value: palette.id)
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    @ViewBuilder private func layer(_ p: Palette) -> some View {
        if B24Legacy.on { legacyLayer(p) } else { subtleLayer(p) }
    }

    /// Build 24 (owner: the whole background floods with each league's colour): a calm, mostly-night page with a
    /// soft top glow of the section colour; one gradient + one glow, cheap to cross-fade.
    private func subtleLayer(_ p: Palette) -> some View {
        ZStack {
            LinearGradient(colors: [Color(hex: HexMix.mix("0C1013", p.glow, 0.22)), Color(hex: HexMix.mix("0C1013", p.base, 0.55)), DS.night],
                           startPoint: .top, endPoint: .center)
            RadialGradient(colors: [p.glowColor.opacity(0.30), p.glowColor.opacity(0.0)],
                           center: UnitPoint(x: 0.15, y: 0), startRadius: 0, endRadius: 420)
        }
        .drawingGroup()
    }

    private func legacyLayer(_ p: Palette) -> some View {
        ZStack {
            LinearGradient(colors: [Color(hex: HexMix.mix(p.base, p.glow, 0.25)), p.baseColor, Color(hex: HexMix.mix(p.base, "0C1013", 0.4))],
                           startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [p.glowColor.opacity(0.85), p.glowColor.opacity(0.0)],
                           center: UnitPoint(x: 0, y: 0), startRadius: 0, endRadius: 520)
            RadialGradient(colors: [p.glow2Color.opacity(0.45), p.glow2Color.opacity(0.0)],
                           center: UnitPoint(x: 1, y: 0.18), startRadius: 0, endRadius: 380)
        }
        .drawingGroup()
    }
}
