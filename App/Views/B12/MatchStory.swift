import SwiftUI
#if canImport(FoundationModels)
import FoundationModels
#endif

// MARK: - AI match story (build 12)
//
// Three short lines about a finished game, written ON THE PHONE by Apple's on-device model (iOS 26 Foundation
// Models) from our own match data only: score, scorers, cards, a few stats. In the app language. Cached per game
// (memory + disk). Not a chat. Phones without the model (or without the app language) never see the card.

@MainActor
enum MatchStory {
    private static var memory: [String: [String]] = [:]
    private static var running: Set<String> = []
    private static let file: URL = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("i20-stories.json")
    private static var disk: [String: [String]] = {
        guard let d = try? Data(contentsOf: file), let m = try? JSONDecoder().decode([String: [String]].self, from: d) else { return [:] }
        return m
    }()

    /// Model on this phone, ready, and speaking the app language. Read from a value checked once in the background
    /// (`checkModel()`, a few seconds after launch): asking the system on the main thread costs a frame or more.
    static var available: Bool {
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "storydemo") { return true }
        #endif
        return L.isArabic ? modelArabic : modelEnglish
    }
    private(set) static var modelOn = false
    private(set) static var modelEnglish = false
    private(set) static var modelArabic = false

    /// Called once after launch (and on return to the foreground): checks the on-device model off the main thread.
    nonisolated static func checkModel() {
        Task.detached(priority: .utility) {
            var on = false, en = false, ar = false
            #if canImport(FoundationModels)
            if #available(iOS 26.0, *) {
                let m = SystemLanguageModel.default
                if case .available = m.availability {
                    on = true
                    en = m.supportsLocale(Locale(identifier: "en"))
                    ar = m.supportsLocale(Locale(identifier: "ar"))
                }
            }
            #endif
            let (o, e, a) = (on, en, ar)
            await MainActor.run { modelOn = o; modelEnglish = e; modelArabic = a }
        }
    }

    private static func key(_ g: Game) -> String { g.id + "|" + (L.isArabic ? "ar" : "en") + "|" + (g.leftSide?.score ?? "") + "-" + (g.rightSide?.score ?? "") }

    static func cached(_ g: Game) -> [String]? { memory[key(g)] ?? disk[key(g)] }

    /// Facts handed to the model (and the only numbers it may use).
    static func facts(_ g: Game, detail: GameDetail?, mc: MatchCenterData?) -> [String] {
        guard let l = g.leftSide, let r = g.rightSide else { return [] }
        var out: [String] = []
        let league = LeagueCatalog.league(g.leagueKey)?.name(.english) ?? ""
        out.append("Final score: \(l.name) \(l.score ?? "0") – \(r.score ?? "0") \(r.name)" + (league.isEmpty ? "" : " (\(league))") + ".")
        if let m = mc, !m.events.isEmpty {
            let home = g.home?.name ?? "", away = g.away?.name ?? ""
            for e in m.events where e.type == "Goal" {
                let who = e.player ?? "?"
                out.append("Goal \(e.clock) \(e.isHome ? home : away): \(who)" + (e.penalty ? " (penalty)" : "") + (e.ownGoal ? " (own goal)" : "")
                           + (e.assist.map { ", assist \($0)" } ?? "") + ".")
            }
            for e in m.events where e.card != nil {
                out.append("\(e.isRed ? "Red" : "Yellow") card \(e.clock) \(e.isHome ? home : away): \(e.player ?? "?").")
            }
            for s in m.topStats.prefix(5) { out.append("\(s.title): \(home) \(s.home), \(away) \(s.away).") }
        } else if let d = detail {
            for c in [l, r] { if let s = d.scorers[c.id], !s.isEmpty { out.append("Scorers \(c.name): " + s.joined(separator: ", ") + ".") } }
            for p in d.plays.filter(\.isScoring).suffix(8) where !p.text.isEmpty { out.append("Scoring play: \(p.text)") }
            for s in d.teamStats.prefix(5) { out.append("\(s.label): \(g.home?.name ?? "") \(s.home), \(g.away?.name ?? "") \(s.away).") }
        }
        return out
    }

    /// Every number in the story must appear in the facts (no invented minutes, scores or stats).
    static func grounded(_ lines: [String], facts: [String]) -> Bool {
        let src = facts.joined(separator: " ")
        let western = { (s: String) -> String in
            String(s.map { ch in
                if let v = ch.unicodeScalars.first?.value, (0x0660...0x0669).contains(v) { return Character(String(v - 0x0660)) }
                return ch
            })
        }
        let nums = lines.flatMap { western($0).components(separatedBy: CharacterSet.decimalDigits.inverted).filter { !$0.isEmpty } }
        return nums.allSatisfy { src.contains($0) }
    }

    static func generate(_ g: Game, detail: GameDetail?, mc: MatchCenterData?) async -> [String]? {
        let k = key(g)
        if let c = cached(g) { return c }
        guard available, !running.contains(k) else { return nil }
        let f = facts(g, detail: detail, mc: mc)
        guard f.count >= 2 else { return nil }
        #if DEBUG
        // Screenshot workflow only (CI simulators have no on-device model): the card's layout with the fact lines.
        if UserDefaults.standard.bool(forKey: "storydemo") { return Array(f.prefix(3)) }
        #endif
        running.insert(k); defer { running.remove(k) }
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            let lang = L.isArabic ? "Modern Standard Arabic" : "English"
            let session = LanguageModelSession(instructions: """
            You write a three-line summary of a finished game for a sports scores app. Use ONLY the facts given. \
            Never invent players, minutes, quotes, injuries or numbers. No betting talk. Write in \(lang). \
            Exactly three lines, each one plain sentence of at most 18 words, no bullets, no numbering, no title.
            """)
            for attempt in 0..<2 {
                do {
                    let r = try await session.respond(to: "Facts:\n" + f.joined(separator: "\n"), options: GenerationOptions(temperature: attempt == 0 ? 0.3 : 0.1))
                    let lines = r.content.split(whereSeparator: \.isNewline)
                        .map { String($0).replacingOccurrences(of: #"^\s*(?:[-•*·]|\d{1,2}[.)])\s*"#, with: "", options: .regularExpression) }
                        .map { $0.trimmingCharacters(in: .whitespaces) }
                        .filter { $0.count > 8 }
                    guard lines.count >= 3 else { continue }
                    let three = Array(lines.prefix(3))
                    guard three.allSatisfy({ $0.count < 220 }), grounded(three, facts: f) else { continue }
                    memory[k] = three
                    disk[k] = three
                    if disk.count > 300 { disk = Dictionary(uniqueKeysWithValues: disk.suffix(200).map { ($0.key, $0.value) }) }
                    if let d = try? JSONEncoder().encode(disk) { try? d.write(to: file, options: .atomic) }
                    return three
                } catch { return nil }
            }
        }
        #endif
        return nil
    }
}

/// Shown at the top of Summary for finished games. Build 18 (owner): the story when this phone's on-device model
/// writes one, otherwise the 30-second catch-up — never both.
struct MatchStoryCard: View {
    let game: Game
    let detail: GameDetail?
    let mc: MatchCenterData?
    @State private var lines: [String]?
    @State private var failed = false
    @Environment(\.i20PageCurrent) private var pageCurrent

    var body: some View {
        if game.state == .post, MatchStory.available, !failed { story }
        else if game.state == .post, let d = detail { CatchUpCard(game: game, detail: d) }
    }

    @ViewBuilder private var story: some View {
        VStack(alignment: .leading, spacing: 8) {
            V2CardHeader(symbol: "sparkles", tint: DS.lilac, title: L.s("The story"), trailing: L.s("Written on this phone"))
            if let lines {
                VStack(alignment: .leading, spacing: 5.5) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { _, l in
                        HStack(alignment: .firstTextBaseline, spacing: 7) {
                            Circle().fill(DS.lilac).frame(width: 4, height: 4)
                            Text(l).font(.rounded(15.5, .medium)).foregroundStyle(DS.pearl).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 6.5) {
                    ForEach(0..<3, id: \.self) { i in
                        RoundedRectangle(cornerRadius: 4).fill(Color.white.opacity(0.08)).frame(height: 9.5)
                            .frame(maxWidth: i == 2 ? 180 : .infinity, alignment: .leading)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(tint: DS.lilac.opacity(0.35))
        .task(id: game.id + (game.leftSide?.score ?? "") + (game.rightSide?.score ?? "") + "\(pageCurrent)") {
            if let c = MatchStory.cached(game) { lines = c; return }
            // Build 14 (audit / heat): only on the page on show, after it has settled for 2 s, never when hot.
            guard pageCurrent else { return }
            if Heat.constrained { failed = true; return }
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            if let t = await MatchStory.generate(game, detail: detail, mc: mc) { lines = t } else if lines == nil { failed = true }
        }
    }
}
