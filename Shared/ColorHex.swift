import SwiftUI

// MARK: - Colours

public extension Color {
    init(hex: String?, fallback: Color = .gray) {
        guard var s = hex?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { self = fallback; return }
        while s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let v = UInt64(s, radix: 16) else { self = fallback; return }
        self = Color(.sRGB,
                     red: Double((v >> 16) & 0xFF) / 255,
                     green: Double((v >> 8) & 0xFF) / 255,
                     blue: Double(v & 0xFF) / 255,
                     opacity: 1)
    }
}


public extension AppLanguage {
    var layoutDirection: LayoutDirection { resolved == .arabic ? .rightToLeft : .leftToRight }
}
