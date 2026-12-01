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
    nonisolated private static let file: URL = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("i20-stories.json")
    /// Perf-rocket4: the persisted store used to be a lazy static read + decoded on the main thread at the first
    /// story lookup, and every generated story re-encoded and wrote the whole file on the main actor. The launch
    /// warm-up in `checkModel()` now loads it off-main a few seconds after launch; the synchronous fallback here
    /// keeps the exact old behaviour if a story is asked for before that. Writes run on a serial queue, in
    /// generation order, off the main actor.
    private static var diskCache: [String: [String]]?
    nonisolated private static let diskQueue = DispatchQueue(label: "i20.stories.disk", qos: .utility)
    nonisolated private static func loadDisk() -> [String: [String]] {
        guard let d = try? Data(contentsOf: file), let m = try? JSONDecoder().decode([String: [String]].self, from: d) else { return [:] }
        return m
    }
    private static func diskStore() -> [String: [String]] {
        if let d = diskCache { return d }
        let d = loadDisk()
        diskCache = d
        return d
    }
    private static func persistDisk(_ snapshot: [String: [String]]) {
        diskQueue.async {
            if let d = try? JSONEncoder().encode(snapshot) { try? d.write(to: file, options: .atomic) }
        }
    }

    /// Model on this phone, ready, and speaking the app language. Read from a value checked once in the background
    /// (`checkModel()`, a few seconds after launch): asking the system on the main thread costs a frame or more.
    static var available: Bool {
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "storydemo") { return true }
        #endif
        // Build 24: the on-device model writes English and Arabic only; other languages use the template story.
        switch L.language.resolved { case .arabic: return modelArabic; case .english: return modelEnglish; default: return false }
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
            // Perf-rocket4: warm the persisted story store in the same off-main pass, so the first story lookup
            // never reads or decodes the file on the main thread. Never clobbers a store already loaded.
            let stored = Self.loadDisk()
            await MainActor.run { modelOn = o; modelEnglish = e; modelArabic = a; if diskCache == nil { diskCache = stored } }
        }
    }

    private static func key(_ g: Game) -> String { g.id + "|" + L.code + "|" + (g.leftSide?.score ?? "") + "-" + (g.rightSide?.score ?? "") }

    static func cached(_ g: Game) -> [String]? { memory[key(g)] ?? diskStore()[key(g)] }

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

    /// Build 20 (owner 11:04: the story took too long): an instant story written from the match data itself, in the
    /// app language, shown at once while (and unless) the on-device model writes its own.
    static func template(_ g: Game, detail: GameDetail?, mc: MatchCenterData?) -> [String]? {
        guard let l = g.leftSide, let r = g.rightSide, let ls = Int(l.score ?? ""), let rs = Int(r.score ?? "") else { return nil }
        let ar = L.isArabic
        let (w, lo, ws, los) = ls >= rs ? (l, r, ls, rs) : (r, l, rs, ls)
        let score = "\u{2066}\(ws)–\(los)\u{2069}"
        var out: [String] = []
        if ls == rs {
            out.append(ar ? "تعادل \(l.displayName) و\(r.displayName) \u{2066}\(ls)–\(rs)\u{2069}." : "\(l.displayName) and \(r.displayName) drew \(ls)–\(rs).")
        } else if ws - los >= 3 {
            out.append(ar ? "فوز كبير لـ\(w.displayName) على \(lo.displayName) \(score)." : "\(w.displayName) swept past \(lo.displayName) \(ws)–\(los).")
        } else {
            out.append(ar ? "فاز \(w.displayName) على \(lo.displayName) \(score)." : "\(w.displayName) beat \(lo.displayName) \(ws)–\(los).")
        }
        if let m = mc, !m.events.isEmpty {
            let goals = m.events.filter { $0.type == "Goal" }.map { e in "\(e.player ?? "?") \(e.clock)" + (e.penalty ? (ar ? " (ج)" : " (pen)") : "") + (e.ownGoal ? (ar ? " (ذاتي)" : " (og)") : "") }
            if !goals.isEmpty { out.append((ar ? "الأهداف: " : "Goals: ") + goals.prefix(6).joined(separator: ", ") + ".") }
            let reds = m.events.filter { $0.card != nil && $0.isRed }.compactMap(\.player)
            if !reds.isEmpty { out.append((ar ? "بطاقة حمراء: " : "Sent off: ") + reds.joined(separator: ", ") + ".") }
            else if let st = m.topStats.first {
                out.append("\(st.title): \(g.home?.displayShort ?? "") \(st.home) · \(g.away?.displayShort ?? "") \(st.away).")
            }
        } else if let d = detail {
            for c in [w, lo] { if let sc = d.scorers[c.id], !sc.isEmpty { out.append("\(c.displayShort): " + sc.prefix(4).joined(separator: ", ") + ".") } }
            if out.count < 3, let st = d.teamStats.first {
                out.append("\(st.label): \(g.home?.displayShort ?? "") \(st.home) · \(g.away?.displayShort ?? "") \(st.away).")
            }
        }
        return Array(out.prefix(3))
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
                    var d = diskStore()
                    d[k] = three
                    if d.count > 300 { d = Dictionary(uniqueKeysWithValues: d.suffix(200).map { ($0.key, $0.value) }) }
                    diskCache = d
                    persistDisk(d)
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
        // Build 20: the instant written-from-data story for every finished game (the model's version swaps in when
        // it is ready within ~3 s, or next time from the cache); the catch-up only when there is nothing to write.
        if game.state == .post, (lines ?? MatchStory.cached(game) ?? MatchStory.template(game, detail: detail, mc: mc)) != nil { story }
        else if game.state == .post, let d = detail { CatchUpCard(game: game, detail: d) }
    }

    @ViewBuilder private var story: some View {
        let shown = lines ?? MatchStory.cached(game) ?? MatchStory.template(game, detail: detail, mc: mc) ?? []
        VStack(alignment: .leading, spacing: 9) {
            V2CardHeader(symbol: "sparkles", tint: DS.lilac, title: L.s("The story"))
            VStack(alignment: .leading, spacing: 6.0) {
                ForEach(Array(shown.enumerated()), id: \.offset) { _, l in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Circle().fill(DS.lilac).frame(width: 4.5, height: 4.5)
                        Text(l).font(.rounded(15.5, .medium)).foregroundStyle(DS.pearl).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .id(shown.joined())
            .transition(.opacity)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(tint: DS.lilac.opacity(0.35))
        .animation(.easeInOut(duration: 0.35), value: shown)
        .task(id: game.id + (game.leftSide?.score ?? "") + (game.rightSide?.score ?? "") + "\(pageCurrent)") {
            if let c = MatchStory.cached(game) { lines = c; return }
            guard pageCurrent, MatchStory.available, !Heat.constrained else { return }
            // The model keeps writing in the background (cached for next time); it replaces the instant story only
            // if it is done within 3 s.
            let g = game, d = detail, m = mc
            let job = Task { await MatchStory.generate(g, detail: d, mc: m) }
            let started = Date()
            while Date().timeIntervalSince(started) < 3 {
                try? await Task.sleep(for: .milliseconds(150))
                if Task.isCancelled { return }
                if let c = MatchStory.cached(game) { lines = c; return }
            }
            _ = job
        }
    }
}
