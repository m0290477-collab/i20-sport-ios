import SwiftUI
#if canImport(FoundationModels)
import FoundationModels
#endif

/// "Key angle" before kick-off: built from the facts on the page (form, head-to-head, table, missing players).
/// When the phone has an on-device language model available, it rewrites those facts into two short lines;
/// otherwise (older phones, model off or busy, Arabic) the template sentence is shown. Nothing leaves the phone.
@MainActor
enum KeyAngle {
    private static var cache: [String: String] = [:]

    struct Facts { var lines: [String]; var headline: String }

    static func facts(_ g: Game, mc: MatchCenterData?, detail: GameDetail?) -> Facts? {
        guard let h = g.home, let a = g.away else { return nil }
        var lines: [String] = []
        var scored: [(Double, String)] = []
        if let f = mc?.form, f.count == 2 {
            let hw = f[0].prefix(5).filter { $0.result == "W" }.count, aw = f[1].prefix(5).filter { $0.result == "W" }.count
            let hl = f[0].prefix(5).filter { $0.result == "L" }.count, al = f[1].prefix(5).filter { $0.result == "L" }.count
            lines.append(L.f("%@ won %d of their last 5, %@ won %d.", h.shortName, hw, a.shortName, aw))
            let gap = Double(abs(hw - aw))
            if gap >= 2 {
                let (better, worse) = hw > aw ? (h.shortName, a.shortName) : (a.shortName, h.shortName)
                scored.append((gap, L.f("%@ arrive in far better form than %@.", better, worse)))
            }
            if hl >= 3 { scored.append((Double(hl), L.f("%@ have lost %d of their last 5.", h.shortName, hl))) }
            if al >= 3 { scored.append((Double(al), L.f("%@ have lost %d of their last 5.", a.shortName, al))) }
        }
        if let r = mc?.h2h, r.count == 3, r.reduce(0, +) >= 3 {
            lines.append(L.f("All-time: %@ %d wins, %d draws, %@ %d wins.", h.shortName, r[0], r[1], a.shortName, r[2]))
            let total = Double(r.reduce(0, +))
            if Double(max(r[0], r[2])) / total >= 0.6 {
                let leader = r[0] > r[2] ? h.shortName : a.shortName
                scored.append((2.5, L.f("History is on %@'s side: %d of %d meetings won.", leader, max(r[0], r[2]), Int(total))))
            }
        }
        let hc = CentreStore.shared.team(g.leagueKey, h.name), ac = CentreStore.shared.team(g.leagueKey, a.name)
        if let hp = hc?.tablePos, let ap = ac?.tablePos {
            lines.append(L.f("Table: %@ %@, %@ %@.", h.shortName, ordinal(hp), a.shortName, ordinal(ap)))
            if abs(hp - ap) >= 8 { scored.append((Double(abs(hp - ap)) / 4, L.f("%@ vs %@ in the table: a big gap on paper.", ordinal(min(hp, ap)), ordinal(max(hp, ap))))) }
        }
        let hm = mc?.home?.unavailable.count ?? 0, am = mc?.away?.unavailable.count ?? 0
        if hm + am > 0 {
            lines.append(L.f("Missing: %@ %d, %@ %d.", h.shortName, hm, a.shortName, am))
            if abs(hm - am) >= 3 { scored.append((Double(abs(hm - am)) / 1.5, L.f("%@ are without %d players.", hm > am ? h.shortName : a.shortName, max(hm, am)))) }
        }
        if let s = hc?.topScorerName, let n = hc?.topScorerGoals, n > 0 { lines.append(L.f("%@ top scorer: %@ (%d).", h.shortName, s, n)) }
        if let s = ac?.topScorerName, let n = ac?.topScorerGoals, n > 0 { lines.append(L.f("%@ top scorer: %@ (%d).", a.shortName, s, n)) }
        guard !lines.isEmpty else { return nil }
        let head = scored.max { $0.0 < $1.0 }?.1 ?? lines[0]
        return Facts(lines: lines, headline: head)
    }

    static func ordinal(_ n: Int) -> String {
        if L.isArabic { return L.f("No. %d", n) }
        let s = (11...13).contains(n % 100) ? "th" : [1: "st", 2: "nd", 3: "rd"][n % 10] ?? "th"
        return "\(n)\(s)"
    }

    static var modelAvailable: Bool {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            if case .available = SystemLanguageModel.default.availability { return true }
        }
        #endif
        return false
    }

    /// Two short lines from the on-device model, or nil (template stays).
    static func rewrite(_ id: String, _ f: Facts) async -> String? {
        if let c = cache[id] { return c }
        guard !L.isArabic, modelAvailable else { return nil }
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            let session = LanguageModelSession(instructions: """
            You write a two-sentence pre-match angle for a sports scores app. Use ONLY the facts given. \
            Do not invent players, injuries, quotes or numbers. No betting advice. Plain, confident English, under 45 words.
            """)
            do {
                let r = try await session.respond(to: "Facts:\n" + f.lines.joined(separator: "\n"))
                let t = r.content.trimmingCharacters(in: .whitespacesAndNewlines)
                guard t.count > 20, t.count < 400 else { return nil }
                cache[id] = t
                return t
            } catch { return nil }
        }
        #endif
        return nil
    }
}

struct KeyAngleCard: View {
    let game: Game
    let mc: MatchCenterData?
    let detail: GameDetail?
    @State private var smart: String?
    @Environment(\.i20PageCurrent) private var pageCurrent
    var body: some View {
        if let f = KeyAngle.facts(game, mc: mc, detail: detail) {
            VStack(alignment: .leading, spacing: 9) {
                V2CardHeader(symbol: "sparkle", tint: Color(red: 0.55, green: 0.5, blue: 1), title: L.s("Key angle"),
                             trailing: smart != nil ? L.s("Written on this phone") : nil)
                Text(smart ?? f.headline).font(.rounded(18, .bold)).fixedSize(horizontal: false, vertical: true)
                    .contentTransition(.opacity)
                VStack(alignment: .leading, spacing: 4.5) {
                    ForEach(Array(f.lines.prefix(4).enumerated()), id: \.offset) { _, l in
                        HStack(alignment: .firstTextBaseline, spacing: 7.5) {
                            Circle().fill(Color(red: 0.55, green: 0.5, blue: 1)).frame(width: 4.5, height: 4.5)
                            Text(l).font(.rounded(14, .medium)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card(tint: Color(red: 0.55, green: 0.5, blue: 1).opacity(0.5))
            .task(id: "\(f.lines.count)|\(pageCurrent)") {
                guard pageCurrent, !Heat.constrained else { return }
                try? await Task.sleep(for: .seconds(2))
                guard !Task.isCancelled else { return }
                if let t = await KeyAngle.rewrite(game.id + "|\(f.lines.count)", f) { withAnimation(Theme.ease) { smart = t } }
            }
        }
    }
}
