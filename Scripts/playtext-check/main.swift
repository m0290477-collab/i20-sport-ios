import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// Mirrors PlaysTab (GameDetailView.swift) pipeline for soccer: noise → fillPeriods → key filter → clean → dedupe → groups → line.
func clean(_ plays: [Play]) -> [Play] {
    var seen = Set<String>()
    return Array(plays.filter { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty && seen.insert($0.id).inserted }.prefix(120))
}
func groups(_ plays: [Play]) -> [(Int, [Play])] {
    var order: [Int] = []; var map: [Int: [Play]] = [:]
    for p in plays { let k = p.period ?? 0; if map[k] == nil { order.append(k) }; map[k, default: []].append(p) }
    return order.map { ($0, map[$0] ?? []) }
}
func periodTitle(_ n: Int) -> String { switch n { case 1: return L.s("1st Half"); case 2: return L.s("2nd Half"); case 3, 4: return L.s("Extra Time"); case 5: return L.s("Penalties"); default: return L.s("Match") } }

@main struct Main {
    static func main() async throws {
        let args = CommandLine.arguments
        let league = args.count > 1 ? args[1] : "eng.1", event = args.count > 2 ? args[2] : "401879226"
        let d = try await ESPNClient.shared.summary(league, eventId: event, base: nil)
        let g = d.game
        var failures = 0
        for lang in [AppLanguage.english, .arabic] {
            L.language = lang
            print("\n===== \(g.away?.name ?? "") at \(g.home?.name ?? "") · \(lang) · raw plays \(d.plays.count) =====")
            for keyOnly in [false, true] {
                let base = PlayText.fillPeriods(d.plays.filter { !PlayText.isNoise($0) })
                let list = keyOnly ? base.filter { PlayText.isKeyMoment($0, subs: true) || [.halfTime, .fullTime].contains(PlayText.kind($0)) } : base
                let shown = PlayText.dedupe(clean(list), game: g)
                print("--- \(keyOnly ? "Key Plays" : "All Plays") (\(shown.count) rows)")
                var tags = Set<String>()
                for (per, ps) in groups(shown) {
                    print("[\(periodTitle(per))]")
                    if per == 0 { print("  !! FAIL: plays left in the Match section"); failures += 1 }
                    for p in ps {
                        let k = PlayText.kind(p), l = PlayText.line(p, game: g), gl = PlayText.glyph(k, text: p.text)
                        let minor = PlayText.isMinor(p) ? " (minor)" : ""
                        print(String(format: "  %-7@ %@:%@ | %@%@%@%@%@", p.clock as NSString, (gl.event ? "ev" : "ic") as NSString, gl.name as NSString, l.title as NSString,
                                     (l.player.map { " | " + $0 } ?? "") as NSString, (l.detail.map { " | " + $0 } ?? "") as NSString, (l.score.map { " | score " + $0 } ?? "") as NSString, minor as NSString))
                        if l.title.trimmingCharacters(in: .whitespaces).isEmpty { print("  !! FAIL empty title"); failures += 1 }
                        if l.player == nil && l.detail == nil && !PlayText.isFlow(k) && l.score == nil && (!L.isArabic || k == .other) { print("  !! FAIL bare row"); failures += 1 }
                        let t = "\(k)|\(p.clock)|\(l.player ?? l.detail ?? "")"
                        if !tags.insert(t).inserted { print("  !! FAIL duplicate \(t)"); failures += 1 }
                    }
                }
            }
            // Summary fallback (KeyMomentsCard)
            let km = Array(PlayText.dedupe(clean(d.plays.filter { PlayText.isKeyMoment($0) }), game: g).reversed())
            print("--- Key moments card (\(km.count))")
            for p in km { let l = PlayText.line(p, game: g); print("  \(p.clock) \(l.title)\(l.score.map { " " + $0 } ?? "") \(l.player ?? "") \(l.detail ?? "")"); if l.title.isEmpty { failures += 1 } }
        }
        print("\nFAILURES: \(failures)")
        exit(failures == 0 ? 0 : 1)
    }
}
