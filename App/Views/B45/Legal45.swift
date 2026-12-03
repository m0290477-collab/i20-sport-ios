import SwiftUI

// MARK: - Build 45: legal data layer views
//
// One empty state for every section whose data no longer exists (line-ups, box scores, player stats, plays and
// commentary, cards / subs, injuries, NHL games …): the section stays where it was and says "Not available yet" in
// the app language — never fake or placeholder data. The player page reads Wikidata (CC0) facts and a Wikimedia
// Commons photo with its author + licence; club honours come from Wikidata. No outside links anywhere.

/// The shared "Not available yet" card (all five languages).
struct NotAvailableCard: View {
    var title: String? = nil
    var body: some View {
        VStack(spacing: 7) {
            I20Icon("clock", size: 17, weight: .semibold).foregroundStyle(Theme.tertiary)
            if let title { Text(title).font(.rounded(15, .semibold)).foregroundStyle(Theme.secondary).multilineTextAlignment(.center) }
            Text(L.legal("Not available yet")).font(.rounded(18, .bold)).multilineTextAlignment(.center)
            Text(L.legal("This section will return when its data is available."))
                .font(.rounded(13, .medium)).foregroundStyle(Theme.tertiary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 18)
        .card()
        .accessibilityElement(children: .combine)
    }
}

// MARK: Player page (Wikidata + Commons)

struct LegalPlayerFacts {
    var name: String
    var description: String?
    var birthDate: String?
    var birthPlace: String?
    var heightM: Double?
    var positions: [String]
    var citizenship: [String]
    var teams: [(name: String, from: String?, to: String?)]
    var awards: [(award: String, year: String?)]
    var photo: URL?
    var credit: LegalData.PhotoCredit?
    /// Build 46: from the source row when the page was opened by its id (club, role, shirt).
    var team: String?
    var position: String?
    var number: String?

    init?(_ j: J, fallbackName: String) {
        guard j.exists, j["error"].string == nil else { return nil }
        name = j["name"].string ?? fallbackName
        description = j["description"].string
        birthDate = j["birthDate"].string
        birthPlace = j["birthPlace"].string
        heightM = j["heightM"].double
        positions = j["positions"].array.compactMap(\.string)
        citizenship = j["citizenship"].array.compactMap(\.string)
        teams = j["teams"].array.compactMap { t in t["name"].string.map { ($0, t["from"].string, t["to"].string) } }
        awards = j["awards"].array.compactMap { a in a["award"].string.map { ($0, a["year"].string) } }
        photo = j["photo"].url
        team = j["team"].string
        position = j["position"].string
        number = j["number"].string
        let c = j["photoCredit"]
        if let p = photo, c.exists {
            credit = LegalData.PhotoCredit(file: c["file"].string ?? p.lastPathComponent, author: c["author"].string ?? "",
                                           licence: c["licence"].string ?? "", subject: name)
        }
    }
}

@MainActor enum LegalPlayerCache {
    static var items: [String: LegalPlayerFacts] = [:]
}

struct LegalPlayerPage: View {
    let ref: PlayerRef
    @State private var facts: LegalPlayerFacts?
    @State private var loaded = false

    init(ref: PlayerRef) {
        self.ref = ref
        _facts = State(initialValue: LegalPlayerCache.items[ref.id])
        _loaded = State(initialValue: LegalPlayerCache.items[ref.id] != nil)
    }

    private var tint: Color { ref.tint ?? Color(white: 0.16) }
    private var name: String { facts?.name ?? ref.name }

    var body: some View {
        ScrollView {
            VStack(spacing: 12.5) {
                hero
                if let f = facts {
                    factsCard(f)
                    if !f.teams.isEmpty { careerCard(f) }
                    if !f.awards.isEmpty { honoursCard(f) }
                } else if !loaded {
                    SkeletonCard(lines: 4)
                }
                NotAvailableCard(title: L.legal("Player stats"))
            }
            .padding(.horizontal, 10.5).padding(.top, 50.5).padding(.bottom, 36)
        }
        .scrollIndicators(.hidden)
        .background(ScreenBackground(tint: tint).ignoresSafeArea())
        .pageChrome(title: name)
        .task { await load() }
    }

    private func load() async {
        guard facts == nil else { return }
        var j: J?
        // Build 46: a player from the legal index opens by his source id (squad / roster facts + Wikidata when found).
        if LegalData.isLegalId(ref.athleteId) {
            j = await RelayClient.shared.get("x/legal/player", ["id": ref.athleteId], timeout: 25)
            if j?["error"].string != nil { j = nil }
        }
        if j == nil {
            var q = ["name": ref.name]
            if let t = ref.team, !t.isEmpty { q["team"] = t }
            j = await RelayClient.shared.get("x/legal/wiki/player", q, timeout: 25)
        }
        if let j, let f = LegalPlayerFacts(j, fallbackName: ref.name) {
            if let c = f.credit { LegalData.noteCredit(c) }
            LegalPlayerCache.items[ref.id] = f
            facts = f
        }
        loaded = true
    }

    private var hero: some View {
        VStack(spacing: 9) {
            PlayerDot(urls: [facts?.photo].compactMap { $0 }, number: ref.shirt ?? facts?.number ?? "", color: tint, size: 104, name: name)
            Text(name).font(.rounded(24, .heavy)).multilineTextAlignment(.center)
            if let t = ref.team ?? facts?.team, !t.isEmpty {
                HStack(spacing: 6) {
                    TeamLogo(url: ref.teamLogo, size: 18, fallbackText: String(t.prefix(3)).uppercased())
                    Text(t).font(.rounded(14, .semibold)).foregroundStyle(Theme.secondary)
                }
            }
            // Owner rule: no source names on normal screens — the photo's author + licence are on Settings → Photo credits.
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
    }

    private func row(_ k: String, _ v: String?) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(k).font(.rounded(14, .medium)).foregroundStyle(Theme.tertiary)
            Spacer(minLength: 10)
            Text(v ?? "–").font(.rounded(15, .semibold)).multilineTextAlignment(.trailing)
        }
        .padding(.vertical, 5)
    }

    private func factsCard(_ f: LegalPlayerFacts) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if let p = ref.position ?? f.position ?? f.positions.first { row(L.legal("Position"), p.capitalized) }
            row(L.legal("Born"), [f.birthDate.map(Self.date), f.birthPlace].compactMap { $0 }.joined(separator: " · ").nilIfEmpty)
            if let h = f.heightM { row(L.legal("Height"), String(format: "%.2f m", h)) }
            if !f.citizenship.isEmpty { row(L.legal("Nationality"), f.citizenship.prefix(2).joined(separator: ", ")) }
        }
        .card()
    }

    private func careerCard(_ f: LegalPlayerFacts) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L.legal("Career")).cardTitle().padding(.bottom, 4)
            ForEach(Array(f.teams.reversed().prefix(12).enumerated()), id: \.offset) { _, t in
                HStack {
                    Text(t.name).font(.rounded(15, .semibold)).lineLimit(1)   // plain text: no source id for these clubs
                    Spacer(minLength: 8)
                    Text([t.from, t.to ?? (t.from != nil ? "…" : nil)].compactMap { $0 }.joined(separator: " – "))
                        .font(.rounded(13, .medium)).foregroundStyle(Theme.tertiary).monospacedDigit()
                }
                .padding(.vertical, 3)
            }
        }
        .card()
    }

    private func honoursCard(_ f: LegalPlayerFacts) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L.legal("Honours")).cardTitle().padding(.bottom, 4)
            ForEach(Array(f.awards.reversed().prefix(20).enumerated()), id: \.offset) { _, a in
                HStack(alignment: .firstTextBaseline) {
                    I20Icon("trophy.fill", size: 12, weight: .bold).foregroundStyle(DS.mint)
                    Text(a.award).font(.rounded(14, .semibold)).lineLimit(2)
                    Spacer(minLength: 8)
                    if let y = a.year { Text(y).font(.rounded(13, .medium)).foregroundStyle(Theme.tertiary).monospacedDigit() }
                }
                .padding(.vertical, 3)
            }
        }
        .card()
    }

    static func date(_ s: String) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(identifier: "UTC"); f.dateFormat = "yyyy-MM-dd"
        guard let d = f.date(from: String(s.prefix(10))) else { return s }
        let o = DateFormatter(); o.locale = L.language.locale; o.timeZone = TimeZone(identifier: "UTC"); o.dateStyle = .long
        return o.string(from: d)
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}

// MARK: Club honours (Wikidata season winners)

@MainActor enum LegalTeamCache { static var items: [String: J] = [:] }

struct LegalTeamTrophies: View {
    let teamName: String
    let color: Color
    @State private var j: J?
    @State private var loaded = false
    var body: some View {
        Group {
            let rows = (j?["trophies"].array ?? []).filter { ($0["count"].int ?? 0) > 0 && !($0["competition"].string ?? "").isEmpty }
            if !rows.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L.legal("Honours")).cardTitle().padding(.bottom, 4)
                    ForEach(Array(rows.prefix(16).enumerated()), id: \.offset) { _, r in
                        HStack(alignment: .firstTextBaseline) {
                            Text("×\(r["count"].int ?? 0)").font(.rounded(15, .heavy)).foregroundStyle(DS.mint).monospacedDigit()
                                .frame(minWidth: 34, alignment: .leading)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(r["competition"].string ?? "").font(.rounded(15, .semibold)).lineLimit(2)
                                let ys = r["years"].array.compactMap(\.string)
                                if !ys.isEmpty { Text(ys.suffix(8).joined(separator: " · ")).font(.rounded(12, .medium)).foregroundStyle(Theme.tertiary).lineLimit(2) }
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, 4)
                    }
                }
                .card()
            } else if loaded {
                NotAvailableCard(title: L.legal("Honours"))
            } else { SkeletonCard(lines: 4) }
        }
        .task {
            if let c = LegalTeamCache.items[teamName] { j = c; loaded = true; return }
            let r = await RelayClient.shared.get("x/legal/wiki/team", ["name": teamName], timeout: 25)
            if let r, r["error"].string == nil { LegalTeamCache.items[teamName] = r; j = r }
            loaded = true
        }
    }
}

// MARK: Credits (Settings → Credits): the licence-required football-data line + every Commons photo shown

struct LegalCreditsSection: View {
    @State private var credits: [LegalData.PhotoCredit] = []
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L.legal("Data")).cardTitle()
            Text(LegalData.footballDataAttribution).font(.rounded(14, .medium)).foregroundStyle(Theme.secondary)
            Text(L.legal("Player facts from Wikidata (CC0).")).font(.rounded(14, .medium)).foregroundStyle(Theme.secondary)
            Divider().overlay(Theme.hairline)
            Text(L.legal("Player photos")).cardTitle()
            Text(L.legal("Photos from Wikimedia Commons. Each photo's author and licence:")).font(.rounded(13, .medium)).foregroundStyle(Theme.tertiary)
            ForEach(TrophyPhotos.credits) { c in
                VStack(alignment: .leading, spacing: 1) {
                    Text(c.title).font(.rounded(14, .semibold))
                    Text("\(c.author) · \(c.license)").font(.rounded(12, .medium)).foregroundStyle(Theme.secondary)
                }
            }
            if credits.isEmpty {
                Text(L.legal("No player photos shown yet.")).font(.rounded(13, .medium)).foregroundStyle(Theme.tertiary)
            } else {
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(credits, id: \.file) { c in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(c.subject).font(.rounded(14, .semibold))
                            Text("\(c.author) · \(c.licence)").font(.rounded(12, .medium)).foregroundStyle(Theme.secondary)
                            Text(c.file).font(.rounded(11, .regular)).foregroundStyle(Theme.tertiary).lineLimit(2)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
        .onAppear { credits = LegalData.photoCredits }
    }
}

/// Settings → Photo credits (build 45): an in-app page (pushed, no sheet, no outside link).
struct LegalCreditsRoute: Hashable {}

struct LegalCreditsPage: View {
    var body: some View {
        ScrollView {
            VStack(spacing: 12.5) {
                LegalCreditsSection()
                // Legends / older pictures: the full list on our own site (in-app browser, as before).
                Button {
                    Haptics.select()
                    if let u = URL(string: "https://i24i.com/credits" + (L.isArabic ? "?lang=ar" : "")) { InAppBrowser.open(u) }
                } label: {
                    HStack {
                        Text(L.s("Photo credits")).font(.rounded(15, .semibold))
                        Spacer()
                        I20Icon("chevron.forward", size: 13, weight: .bold).foregroundStyle(Theme.tertiary)
                    }
                    .card()
                }
                .buttonStyle(PressableRowStyle())
            }
            .padding(.horizontal, 10.5).padding(.top, 50.5).padding(.bottom, 36)
        }
        .scrollIndicators(.hidden)
        .background(Theme.base.ignoresSafeArea())
        .pageChrome(title: L.s("Photo credits"))
    }
}
