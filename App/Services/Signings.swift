import SwiftUI

// MARK: - Build 18 (owner): new signings, every sport
//
// The relay (server/b18sign.js) keeps every player who joined a club in the last 30 days — soccer from the free
// transfer feed (fee, from club, contract end), NBA / WNBA / NFL / NHL / MLB from the league transactions (contract
// years / value / kind only when the text says so) — polls it every 15 min and tells connected phones when it
// changes. The phone only draws: a small "NEW" badge next to the player's name wherever he appears (roster,
// lineups, player page, search) and the club's own list on its team page. Tapping shows the details in place.
// A field the data does not carry is left out (never guessed).

struct Signing: Codable, Hashable, Identifiable {
    struct Club: Codable, Hashable { var id: String?; var name: String; var crest: URL? }
    /// "soccer" or the US league key.
    var s: String
    var n: String
    var pid: String?
    var pos: String?
    var d: String
    var to: Club
    var from: Club?
    var fee: Double?
    var free: Bool?
    var loan: Bool?
    var until: String?
    var years: Int?
    var term: String?
    var value: String?
    /// b37: a departure on a club's own list (the relay marks the club's players who left; the rest joined).
    var out: Bool?

    var id: String { s + "|" + n + "|" + (to.id ?? to.name) }
    /// The player's name. Build 18: a transaction line the relay could not cut ("Alex Carrillo on minor league
    /// contract") keeps only the name part.
    var name: String {
        if let r = n.range(of: #"\s+(on|to|from|for)\s+(a|an|the|minor|major|terms|rest|two|ten|10|seven|practice|waivers|reserve)\b.*$"#,
                           options: [.regularExpression, .caseInsensitive]) { return String(n[..<r.lowerBound]) }
        return n
    }
    var date: Date? { MCDate.parse(d) }
    var photo: URL? { pid.flatMap { $0.isEmpty ? nil : URL(string: "https://images.fotmob.com/image_resources/playerimages/\($0).png") } }
    var untilYear: Int? { until.flatMap { Int($0.prefix(4)) } }

    /// Fee line: loan / free / the fee / the contract value; nil when the data has none.
    var feeText: String? {
        if loan == true { return L.s("Loan") }
        if free == true { return L.s("Free") }
        if let f = fee, f > 0 { return Money.short(f) }
        if let v = value, !v.isEmpty { return v }
        return nil
    }

    /// Contract line: "Until 2029 · 3 years", "2-year contract", "Two-way contract"; nil when unknown.
    var contractText: String? {
        var parts: [String] = []
        if let y = untilYear {
            parts.append(L.f("Until %@", String(y)))
            if let start = date {
                let left = y - Calendar(identifier: .gregorian).component(.year, from: start)
                if left >= 1, loan != true { parts.append(left == 1 ? L.s("1 year") : L.f("%d years", left)) }
            }
        } else if let n = years, n > 0 {
            parts.append(n == 1 ? L.s("1-year contract") : L.f("%d-year contract", n))
        }
        if let t = term, let label = Self.termLabel(t) { parts.append(label) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    static func termLabel(_ t: String) -> String? {
        switch t {
        case "two-way": return L.s("Two-way contract")
        case "10-day", "ten-day": return L.s("10-day contract")
        case "seven-day": return L.s("7-day contract")
        case "rest-of-season", "rest-of-season hardship", "hardship": return L.s("Rest of season")
        case "minor league": return L.s("Minor league contract")
        case "practice squad": return L.s("Practice squad")
        case "active roster": return L.s("Active roster")
        case "waivers": return L.s("Claimed off waivers")
        default: return nil
        }
    }
}

@MainActor
@Observable
final class Signings {
    static let shared = Signings()
    private(set) var byName: [String: [Signing]] = [:]
    /// Bumped on every refresh, so an open team page reloads its own list too.
    private(set) var version = 0
    @ObservationIgnored private var loadedAt: Date?
    @ObservationIgnored private var loading = false
    @ObservationIgnored private let file = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("i20-signings.json")

    private struct Answer: Decodable { let items: [Signing] }

    /// Disk copy first (instant), then the relay at most every 15 min unless forced (the relay's push).
    func load(force: Bool = false) async {
        // Perf-rocket2: the disk read runs off the main actor — this type is @MainActor and load() is
        // called from view tasks (SearchIndex.warm reads its disk copy the same way). The decode stays
        // here: the file is a 30-day signings list, and Answer is not Sendable.
        if byName.isEmpty {
            let f = file
            if let d = await Task.detached(priority: .utility) { try? Data(contentsOf: f) }.value,
               let a = try? JSONDecoder().decode(Answer.self, from: d) { apply(a.items) }
        }
        guard !loading, force || Date().timeIntervalSince(loadedAt ?? .distantPast) > 900 else { return }
        loading = true; defer { loading = false }
        if LegalData.on { return }   // build 45: transfers have no legal free source
        var req = URLRequest(url: RelayClient.shared.base.appendingPathComponent("x/signings")); req.timeoutInterval = 15
        guard let (d, r) = try? await URLSession.shared.data(for: req), (r as? HTTPURLResponse)?.statusCode == 200,
              let a = try? JSONDecoder().decode(Answer.self, from: d) else { return }
        loadedAt = Date()
        // Perf-rocket3: the write runs off the main actor too (the whole 30-day list, every refresh).
        let f = file
        Task.detached(priority: .utility) { try? d.write(to: f, options: .atomic) }
        apply(a.items)
    }

    private func apply(_ items: [Signing]) {
        let cutoff = Date().addingTimeInterval(-30 * 86400)
        var m: [String: [Signing]] = [:]
        for s in items where (s.date ?? .distantPast) >= cutoff { m[SearchIndex.fold(s.name), default: []].append(s) }
        if m != byName { byName = m }
        version += 1
    }

    /// The player's signing when he joined a club in the last 30 days. Full-name match; a single-word name (or a
    /// clash) also needs the club to match, when one is given.
    func lookup(_ name: String, team: String? = nil) -> Signing? {
        guard !byName.isEmpty, let list = byName[SearchIndex.fold(name)], !list.isEmpty else { return nil }
        let single = !name.contains(" ")
        if let team, !team.isEmpty {
            if let hit = list.first(where: { Self.sameClub($0.to.name, team) }) { return hit }
            return nil
        }
        return single ? nil : list.first
    }

    static func sameClub(_ a: String, _ b: String) -> Bool {
        let x = SearchIndex.fold(a), y = SearchIndex.fold(b)
        if x.isEmpty || y.isEmpty { return false }
        if x == y || x.contains(y) || y.contains(x) { return true }
        let tx = Set(x.split(separator: " ").filter { $0.count >= 4 }), ty = Set(y.split(separator: " ").filter { $0.count >= 4 })
        return !tx.isDisjoint(with: ty)
    }

    /// Build 18 (review): the club's last answer (memory, then disk), drawn at once while the relay is asked again.
    @ObservationIgnored private var teamCache: [String: [Signing]] = [:]
    private func teamFile(_ k: String) -> URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("i20-sign-" + k.replacingOccurrences(of: "/", with: "_") + ".json")
    }
    func cachedTeam(_ leagueKey: String, teamId: String) async -> [Signing]? {
        let k = leagueKey + "#" + teamId
        if let hit = teamCache[k] { return hit }
        // Perf-rocket3: the disk read runs off the main actor (this type is @MainActor and the only caller
        // is a view task — the same fix load() got in perf-rocket2). The decode stays here; the file is
        // one club's 30-day list.
        let f = teamFile(k)
        guard let d = await Task.detached(priority: .utility) { try? Data(contentsOf: f) }.value,
              let list = try? JSONDecoder().decode([Signing].self, from: d) else { return nil }
        teamCache[k] = list
        return list
    }

    /// One club's signings (its team page) from the relay (6 s cap); the answer is kept for the next visit.
    func team(_ leagueKey: String, teamId: String, name: String) async -> [Signing]? {
        let list = await fetchTeam(leagueKey, teamId: teamId, name: name)
        if let list {
            let k = leagueKey + "#" + teamId
            teamCache[k] = list
            if let d = try? JSONEncoder().encode(list) { try? d.write(to: teamFile(k), options: .atomic) }
        }
        return list
    }

    private func fetchTeam(_ leagueKey: String, teamId: String, name: String) async -> [Signing]? {
        if LegalData.on { return nil }
        var c = URLComponents(url: RelayClient.shared.base.appendingPathComponent("x/signings/team"), resolvingAgainstBaseURL: false)!
        c.queryItems = [URLQueryItem(name: "league", value: leagueKey), URLQueryItem(name: "team", value: teamId), URLQueryItem(name: "name", value: name)]
        guard let url = c.url else { return nil }
        var req = URLRequest(url: url); req.timeoutInterval = 6
        guard let (d, r) = try? await URLSession.shared.data(for: req), (r as? HTTPURLResponse)?.statusCode == 200,
              let a = try? JSONDecoder().decode(Answer.self, from: d) else { return nil }
        return a.items.sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
    }
}

// MARK: - Views

/// The small "NEW" / "جديد" pill. Shows only for a player who joined in the last 30 days; tap = the details in a
/// small bubble next to it (no page, no sheet).
struct NewBadge: View {
    let name: String
    var team: String? = nil
    var size: CGFloat = 10
    @State private var show = false
    var body: some View {
        if let s = Signings.shared.lookup(name, team: team) {
            Text(L.s("NEW"))
                .font(.system(size: size, weight: .heavy)).foregroundStyle(Color.black)
                .padding(.horizontal, size * 0.5).padding(.vertical, size * 0.18)
                .background(Capsule().fill(DS.mint))
                .fixedSize()
                .padding(4).contentShape(Rectangle()).padding(-4)
                .highPriorityGesture(TapGesture().onEnded { Haptics.select(); show = true })
                .popover(isPresented: $show) {
                    SigningDetail(signing: s, showTitle: true)
                        .padding(16).frame(width: 290)
                        .presentationCompactAdaptation(.popover)
                        .appDirection()
                }
                .accessibilityLabel(L.s("New signing"))
                .accessibilityAddTraits(.isButton)
        }
    }
}

/// Date, from club (crest + name), fee and contract — each line only when the data has it.
struct SigningDetail: View {
    let signing: Signing
    var showTitle = false
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if showTitle {
                HStack(spacing: 6) {
                    Text(L.s("NEW")).font(.system(size: TypeScale.snap(12), weight: .heavy)).foregroundStyle(.black)
                        .padding(.horizontal, 6).padding(.vertical, 2).background(Capsule().fill(DS.mint))
                    Text(signing.name).font(.rounded(16, .heavy)).foregroundStyle(DS.pearl).lineLimit(1)
                }
            }
            line(L.s("Joined"), value: [signing.to.name, signing.date.map { GameText.shortDate($0) }].compactMap { $0 }.joined(separator: " · "), crest: signing.to.crest)
            if let f = signing.from, !f.name.isEmpty { line(L.s("From"), value: f.name, crest: f.crest) }
            if let fee = signing.feeText { line(L.s("Fee"), value: fee, crest: nil, gold: signing.loan != true && signing.free != true) }
            if let c = signing.contractText { line(L.s("Contract"), value: c, crest: nil) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func line(_ title: String, value: String, crest: URL?, gold: Bool = false) -> some View {
        HStack(spacing: 8) {
            Text(title).font(.system(size: TypeScale.snap(12), weight: .semibold)).foregroundStyle(DS.slate).frame(width: 64, alignment: .leading)
            if let crest { TeamLogo(url: crest, size: 18, fallbackText: "") }
            Text(value).font(.system(size: TypeScale.snap(14), weight: .semibold)).foregroundStyle(gold ? Theme.gold : DS.mist)
                .lineLimit(2).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }
}

/// A club's new signings (last 30 days) on its team page, every sport. Rows expand in place.
struct TeamSigningsCard: View {
    let leagueKey: String
    let teamId: String
    let teamName: String
    let color: Color
    @State private var items: [Signing]?
    @State private var open: String?
    /// b40: the first 10 moves, then "Show all".
    @State private var all = false
    @Environment(Router.self) private var router

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // b37 (owner IMG_9171: "every 6 months, not just one"): arrivals and departures of the last 6 months,
            // newest first (the relay's club list).
            V2CardHeader(symbol: "arrow.left.arrow.right", tint: DS.mint, title: L.s("Transfers"), trailing: L.s("Last 6 months"))
                .padding(.bottom, 4)
            if let items {
                if items.isEmpty {
                    Text(L.s("No transfers in the last 6 months")).font(.rounded(14, .medium)).foregroundStyle(Theme.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 8)
                } else {
                    let shown = all ? items : Array(items.prefix(10))
                    ForEach(shown) { s in
                        row(s)
                        if s.id != shown.last?.id { Rectangle().fill(Theme.hairline).frame(height: 1) }
                    }
                    if !all, items.count > 10 { ShowAllButton(more: items.count - 10) { all = true } }
                }
            } else {
                SkeletonCard(lines: 3)
            }
        }
        .card(padding: 14)
        .task(id: Signings.shared.version) {
            if items == nil, let cached = await Signings.shared.cachedTeam(leagueKey, teamId: teamId) { items = cached }
            if let list = await Signings.shared.team(leagueKey, teamId: teamId, name: teamName) { items = list }
            else if items == nil { items = [] }
        }
    }

    @Environment(DataStore.self) private var store
    /// US leagues: the signing carries no photo id, so the club's roster headshot (same name) is used.
    private func rosterPhoto(_ s: Signing) -> URL? {
        let k = SearchIndex.fold(s.name)
        return store.teamPage(leagueKey, teamId)?.roster.first { SearchIndex.fold($0.name) == k }?.headshotURL
    }

    private func row(_ s: Signing) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { withAnimation(Theme.ease) { open = open == s.id ? nil : s.id }; Haptics.select() } label: {
                HStack(spacing: 10) {
                    BoxHeadshot(url: s.photo ?? rosterPhoto(s), jersey: nil, color: color).scaleEffect(36 / 28).frame(width: 36, height: 36)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            I20Icon(s.out == true ? "arrow.up.right" : "arrow.down.left", size: 11, weight: .heavy)
                                .foregroundStyle(s.out == true ? DS.coral : DS.mint)
                            Text(s.name).font(.rounded(15, .bold)).foregroundStyle(DS.pearl).lineLimit(1)
                            if s.out != true, let d = s.date, d > Date().addingTimeInterval(-30 * 86400) {
                                Text(L.s("NEW")).font(.system(size: TypeScale.snap(12), weight: .heavy)).foregroundStyle(.black)
                                    .padding(.horizontal, 5).padding(.vertical, 1.5).background(Capsule().fill(DS.mint)).fixedSize()
                            }
                        }
                        HStack(spacing: 5) {
                            if let d = s.date { Text(d.formatted(.dateTime.month(.abbreviated).day().locale(L.language.locale))).font(.system(size: TypeScale.snap(12), weight: .semibold)).foregroundStyle(DS.slate).fixedSize() }
                            if let p = s.pos, !p.isEmpty { Text(p).font(.system(size: TypeScale.snap(12), weight: .semibold)).foregroundStyle(DS.slate) }
                            // b37: the other club — where he came from, or where he went.
                            if let o = s.out == true ? s.to : s.from, !o.name.isEmpty {
                                if let c = o.crest { TeamLogo(url: c, size: 14, fallbackText: "") }
                                Text(s.out == true ? L.f("to %@", o.name) : L.f("from %@", o.name)).font(.system(size: TypeScale.snap(12), weight: .medium)).foregroundStyle(DS.slate).lineLimit(1)
                            }
                        }
                    }
                    Spacer(minLength: 4)
                    if let fee = s.feeText {
                        Text(fee).font(.num(14, .heavy)).monospacedDigit().foregroundStyle(s.loan == true || s.free == true ? Theme.secondary : Theme.gold)
                    }
                    Image(systemName: open == s.id ? "chevron.up" : "chevron.down").font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.tertiary)
                }
                .frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(PressableRowStyle())
            if open == s.id {
                SigningDetail(signing: s)
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.05)))
                if s.s == "soccer", let pid = s.pid, !pid.isEmpty {
                    Button { router.push(PlayerRef(leagueKey: leagueKey, athleteId: "fm" + pid, name: s.name, fmId: pid, photo: s.photo)) } label: {
                        Text(L.s("Player profile")).font(.rounded(13, .heavy)).foregroundStyle(DS.mint)
                    }
                    .buttonStyle(.plain)
                }
                // b37: the other club opens its page (football clubs by their source id).
                if s.s == "soccer", let o = s.out == true ? s.to : s.from, let oid = o.id, !oid.isEmpty, !o.name.isEmpty {
                    Button { router.push(FMTeamRef(id: oid, name: o.name, crest: o.crest)) } label: {
                        HStack(spacing: 6) {
                            if let c = o.crest { TeamLogo(url: c, size: 16, fallbackText: "") }
                            Text(o.name).font(.rounded(13, .heavy)).foregroundStyle(DS.mint).lineLimit(1)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.vertical, 6)
    }
}

/// Fotmob club crest by club id.
enum FMCrest {
    static func url(_ id: String) -> URL? { URL(string: "https://images.fotmob.com/image_resources/logo/teamlogo/\(id).png") }
}
