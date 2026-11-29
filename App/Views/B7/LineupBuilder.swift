import SwiftUI

/// Lineup Builder: pick a formation, pre-fill from one of your teams, swap players, share as an image.
struct LineupBuilderView: View {
    @Environment(DataStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    struct Slot: Identifiable, Hashable { let id: Int; let x: Double; let y: Double; let role: Character }   // y: 0 own goal … 1 attack
    struct Pick: Hashable {
        var name: String; var number: String
        /// Photo-service id (search / squad results) or a direct headshot URL (followed team's roster).
        var photoId: String? = nil; var photoURL: URL? = nil
        var urls: [URL] {
            var u: [URL] = []
            if let id = photoId, let x = URL(string: "https://images.fotmob.com/image_resources/playerimages/\(id).png") { u.append(x) }
            if let p = photoURL { u.append(p) }
            return u
        }
    }

    static let formations: [String: [Slot]] = {
        func line(_ y: Double, _ n: Int, _ role: Character, start: Int) -> [Slot] {
            (0..<n).map { i in Slot(id: start + i, x: Double(i + 1) / Double(n + 1), y: y, role: role) }
        }
        func make(_ rows: [(Double, Int, Character)]) -> [Slot] {
            var out = [Slot(id: 0, x: 0.5, y: 0.06, role: "G")]
            for r in rows { out += line(r.0, r.1, r.2, start: out.count) }
            return out
        }
        return [
            "4-3-3": make([(0.27, 4, "D"), (0.52, 3, "M"), (0.8, 3, "F")]),
            "4-4-2": make([(0.27, 4, "D"), (0.52, 4, "M"), (0.8, 2, "F")]),
            "4-2-3-1": make([(0.25, 4, "D"), (0.43, 2, "M"), (0.62, 3, "M"), (0.84, 1, "F")]),
            "3-5-2": make([(0.25, 3, "D"), (0.52, 5, "M"), (0.8, 2, "F")]),
            "3-4-3": make([(0.25, 3, "D"), (0.5, 4, "M"), (0.8, 3, "F")]),
            "5-3-2": make([(0.25, 5, "D"), (0.52, 3, "M"), (0.8, 2, "F")]),
            "4-1-4-1": make([(0.24, 4, "D"), (0.4, 1, "M"), (0.6, 4, "M"), (0.84, 1, "F")]),
        ]
    }()
    static let order = ["4-3-3", "4-4-2", "4-2-3-1", "3-5-2", "3-4-3", "5-3-2", "4-1-4-1"]

    @State private var formation = "4-3-3"
    @State private var title = ""
    @State private var team: FollowedTeam?
    @State private var picks: [Int: Pick] = [:]
    @State private var editing: Slot?
    @State private var rendered: UIImage?

    private var soccerTeams: [FollowedTeam] { store.prefs.followedTeams.filter { $0.leagueKey.hasPrefix("soccer/") } }
    private var color: Color { Color(hex: team?.colorHex ?? "00D084") }
    private var roster: [RosterPlayer] { team.flatMap { store.teamPage($0.leagueKey, $0.teamId)?.roster } ?? [] }

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                SheetHeader(title: L.s("Lineup Builder"), trailing: AnyView(CircleIconButton(systemImage: "xmark", size: 40) { dismiss() }))
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(Self.order, id: \.self) { f in
                            Button { withAnimation(Theme.ease) { formation = f; autofill() }; Haptics.select() } label: {
                                Text(f).font(.rounded(15, .heavy)).monospacedDigit().padding(.horizontal, 14).frame(height: 36)
                                    .foregroundStyle(formation == f ? Color.black : .white)
                                    .background(Capsule().fill(formation == f ? Color.white : Color.white.opacity(0.08)))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .environment(\.layoutDirection, .leftToRight)
                if !soccerTeams.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(soccerTeams) { t in
                                Button { pickTeam(t) } label: {
                                    HStack(spacing: 6) {
                                        TeamLogo(url: t.logoURL, size: 22, fallbackText: t.abbreviation)
                                        Text(t.abbreviation).font(.rounded(14, .heavy))
                                    }
                                    .padding(.horizontal, 12).frame(height: 36)
                                    .background(Capsule().fill(team?.id == t.id ? Color(hex: t.colorHex).opacity(0.6) : Color.white.opacity(0.08)))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                StyledField(placeholder: L.s("Title (optional)"), text: $title)
                BuilderBoard(slots: Self.formations[formation] ?? [], picks: picks, color: color, title: displayTitle, formation: formation, logo: nil) { editing = $0 }
                HStack(spacing: 8) {
                    Button { withAnimation(Theme.ease) { picks = [:] } } label: {
                        Text(L.s("Clear")).font(.rounded(15, .heavy)).frame(maxWidth: .infinity).frame(height: 46).background(Capsule().fill(Color.white.opacity(0.1)))
                    }
                    .buttonStyle(.plain)
                    if let img = rendered {
                        ShareLink(item: Image(uiImage: img), preview: SharePreview(displayTitle, image: Image(uiImage: img))) {
                            Label(L.s("Share image"), systemImage: "square.and.arrow.up").font(.rounded(15, .heavy)).foregroundStyle(.black)
                                .frame(maxWidth: .infinity).frame(height: 46).background(Capsule().fill(Theme.brand))
                        }
                    }
                }
                Text(L.s("Tap a spot to choose or type a player.")).font(.rounded(13, .medium)).foregroundStyle(Theme.tertiary)
            }
            .padding(.horizontal, 12).padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
        .background(Theme.base.ignoresSafeArea())
        .sheet(item: $editing) { s in
            SlotPicker(slot: s, roster: roster, current: picks[s.id], color: color) { p in picks[s.id] = p }
                .presentationDetents([.medium, .large])
        }
        #if DEBUG
        .sheet(isPresented: $showExport) {
            if let img = rendered { ScrollView { Image(uiImage: img).resizable().scaledToFit().padding() }.background(Color.black) }
        }
        #endif
        .onChange(of: picks) { _, _ in render() }
        .onChange(of: formation) { _, _ in render() }
        .onChange(of: title) { _, _ in render() }
        .onAppear {
            render()
            #if DEBUG
            if UserDefaults.standard.bool(forKey: "builderteam"), let t = soccerTeams.first { pickTeam(t) }
            if let n = UserDefaults.standard.string(forKey: "builderdemo") { Task { await demoFill(n) } }
            if UserDefaults.standard.string(forKey: "builderq") != nil || UserDefaults.standard.string(forKey: "builderteamname") != nil {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { editing = Self.formations[formation]?.last }
            }
            if UserDefaults.standard.bool(forKey: "buildershare") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 14) { showExport = true }
            }
            #endif
        }
        .preferredColorScheme(.dark)
        .fontDesign(.rounded)
    }

    #if DEBUG
    @State private var showExport = false
    /// Screenshot hook: fills the XI from a club's squad (photo ids), so the pitch and the share image show photos.
    private func demoFill(_ name: String) async {
        guard let j = await RelayClient.shared.get("squad", ["name": name]) else { return }
        var pool: [Character: [J]] = [:]
        for g in j["groups"].array {
            let r: Character = g["key"].string == "keeper" ? "G" : g["key"].string == "defender" ? "D" : g["key"].string == "forward" ? "F" : "M"
            pool[r, default: []] += g["players"].array
        }
        var out: [Int: Pick] = [:]
        for s in Self.formations[formation] ?? [] {
            guard var list = pool[s.role], !list.isEmpty else { continue }
            let p = list.removeFirst(); pool[s.role] = list
            out[s.id] = Pick(name: p["name"].string ?? "", number: p["number"].string ?? "", photoId: p["id"].string)
        }
        picks = out
    }
    #endif

    private var displayTitle: String { title.isEmpty ? (team.map { L.f("%@ · my XI", $0.name) } ?? L.s("My XI")) : title }

    private func pickTeam(_ t: FollowedTeam) {
        Haptics.select()
        team = t
        Task {
            await store.loadTeamPage(t.leagueKey, teamId: t.teamId)
            withAnimation(Theme.ease) { autofill() }
        }
    }

    /// Fills each slot with the first unused roster player of that role (keeper, defenders, midfielders, forwards).
    private func autofill() {
        guard !roster.isEmpty else { return }
        var used = Set<String>(); var out: [Int: Pick] = [:]
        for s in Self.formations[formation] ?? [] {
            let match = roster.first { p in !used.contains(p.id) && role(p) == s.role } ?? roster.first { !used.contains($0.id) && role($0) != "G" }
            if let m = match { used.insert(m.id); out[s.id] = Pick(name: m.name, number: m.jersey ?? "", photoURL: m.headshotURL) }
        }
        picks = out
    }
    private func role(_ p: RosterPlayer) -> Character {
        let s = (p.position ?? "").uppercased()
        if s.hasPrefix("G") { return "G" }
        if s.hasPrefix("D") || s.contains("BACK") { return "D" }
        if s.hasPrefix("F") || s.contains("FORWARD") || s.contains("STRIKER") || s.contains("WING") { return "F" }
        return "M"
    }

    @MainActor private func render() {
        renderNow()
        // Photos must be in memory for the image renderer: load them, then render again.
        let urls = picks.values.flatMap(\.urls)
        guard !urls.isEmpty else { return }
        Task {
            await withTaskGroup(of: Void.self) { g in for u in urls { g.addTask { _ = await ImageCache.shared.image(u) } } }
            renderNow()
        }
    }

    @MainActor private func renderNow() {
        let board = BuilderBoard(slots: Self.formations[formation] ?? [], picks: picks, color: color, title: displayTitle, formation: formation, logo: nil, forExport: true) { _ in }
            .frame(width: 390).padding(16).background(Color.black)
            .environment(\.layoutDirection, .leftToRight)
            .environment(\.colorScheme, .dark)          // the renderer has no window: names were drawn in black
            .foregroundStyle(.white)
        let r = ImageRenderer(content: board)
        r.scale = 3
        rendered = r.uiImage
    }
}

struct BuilderBoard: View {
    let slots: [LineupBuilderView.Slot]
    let picks: [Int: LineupBuilderView.Pick]
    let color: Color
    let title: String
    let formation: String
    let logo: URL?
    var forExport = false
    let onTap: (LineupBuilderView.Slot) -> Void

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.rounded(19, .heavy)).lineLimit(1).minimumScaleFactor(0.7)
                    Text(formation).font(.rounded(13, .heavy)).foregroundStyle(Theme.secondary)
                }
                Spacer()
                if forExport { Image("BrandMark").resizable().scaledToFit().frame(height: 22) }
            }
            GeometryReader { geo in
                ZStack {
                    RoundedRectangle(cornerRadius: 18).fill(LinearGradient(colors: [Color(red: 0.10, green: 0.36, blue: 0.20), Color(red: 0.07, green: 0.28, blue: 0.16)], startPoint: .top, endPoint: .bottom))
                    PitchMarkings().stroke(Color.white.opacity(0.22), lineWidth: 1.2)
                    ForEach(slots) { s in
                        let p = picks[s.id]
                        Button { onTap(s) } label: {
                            VStack(spacing: 3) {
                                ZStack {
                                    if let p {
                                        // Player photo (number disc only when no photo exists).
                                        PlayerDot(urls: p.urls, number: p.number, color: color, size: 44, name: p.name)
                                            .background(Circle().fill(Color.white.opacity(0.9)))
                                        Circle().strokeBorder(.white.opacity(0.9), lineWidth: 2)
                                    } else {
                                        Circle().fill(Color.white.opacity(0.12))
                                        Circle().strokeBorder(.white.opacity(0.35), style: StrokeStyle(lineWidth: 2, dash: [4, 3]))
                                        Image(systemName: "plus").font(.system(size: 14, weight: .heavy)).foregroundStyle(.white.opacity(0.7))
                                    }
                                }
                                .frame(width: 44, height: 44)
                                .overlay(alignment: .bottomTrailing) {
                                    if let p, !p.number.isEmpty, !p.urls.isEmpty {
                                        Text(p.number).font(.rounded(9, .black)).monospacedDigit().foregroundStyle(.white)
                                            .padding(.horizontal, 4).frame(minWidth: 16, minHeight: 16)
                                            .background(Capsule().fill(color)).overlay(Capsule().strokeBorder(.white, lineWidth: 1))
                                            .offset(x: 4, y: 2)
                                    }
                                }
                                Text(p.map { $0.name.split(separator: " ").last.map(String.init) ?? $0.name } ?? String(s.role))
                                    .font(.rounded(11, .heavy)).lineLimit(1).minimumScaleFactor(0.7).frame(width: 76)
                                    .padding(.horizontal, 4).padding(.vertical, 2)
                                    .background(Capsule().fill(.black.opacity(0.45)))
                            }
                        }
                        .buttonStyle(.plain)
                        .position(x: s.x * geo.size.width, y: (1 - s.y) * (geo.size.height - 56) + 28)
                    }
                }
            }
            .frame(height: 470)
            if forExport {
                Text("i20 Sport").font(.rounded(11, .heavy)).foregroundStyle(Theme.tertiary).frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .environment(\.layoutDirection, .leftToRight)
    }
}

struct SlotPicker: View {
    let slot: LineupBuilderView.Slot
    let roster: [RosterPlayer]
    let current: LineupBuilderView.Pick?
    let color: Color
    let onPick: (LineupBuilderView.Pick?) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var typed = ""
    @State private var results: [PlayerHit] = []
    @State private var searching = false
    @State private var searched = ""
    @State private var showTeams = false
    @FocusState private var focused: Bool

    struct PlayerHit: Identifiable, Hashable {
        let id: String; let name: String; let teamId: String?; let team: String?; let pos: String?; let number: String?; let flag: String?
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    SheetHeader(title: L.s("Choose a player"), trailing: AnyView(CircleIconButton(systemImage: "xmark", size: 36) { dismiss() }))
                    HStack(spacing: 10) {
                        Image(systemName: "magnifyingglass").font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.secondary)
                        TextField(L.s("Search any player"), text: $typed)
                            .font(.rounded(17, .semibold)).autocorrectionDisabled().textInputAutocapitalization(.words)
                            .focused($focused).submitLabel(.search)
                        if searching { ProgressView().controlSize(.small).tint(.white) }
                        else if !typed.isEmpty { Button { typed = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.tertiary) }.buttonStyle(.plain) }
                    }
                    .padding(.horizontal, 14).frame(height: 48)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.08)))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.1)))

                    Button { showTeams = true } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "shield.lefthalf.filled").font(.system(size: 15, weight: .bold)).foregroundStyle(Theme.brand)
                                .frame(width: 34, height: 34).background(Circle().fill(Theme.brand.opacity(0.15)))
                            Text(L.s("From a team")).font(.rounded(16, .bold))
                            Spacer()
                            Image(systemName: "chevron.forward").font(.system(size: 13, weight: .heavy)).foregroundStyle(Theme.tertiary)
                        }
                        .frame(minHeight: 48).contentShape(Rectangle())
                    }
                    .buttonStyle(PressableRowStyle())

                    let q = typed.trimmingCharacters(in: .whitespaces)
                    if q.count >= 2 {
                        if !results.isEmpty {
                            ForEach(results) { r in
                                Button { pick(r) } label: { hitRow(r) }.buttonStyle(PressableRowStyle())
                                Rectangle().fill(Theme.hairline).frame(height: 1).padding(.leading, 56)
                            }
                        } else if !searching, searched == q {
                            Text(L.s("No players found")).font(.rounded(14, .semibold)).foregroundStyle(Theme.secondary).padding(.vertical, 8)
                        }
                        // Fallback only when nothing matched.
                        if results.isEmpty, !searching, searched == q {
                            Button {
                                onPick(LineupBuilderView.Pick(name: q, number: "")); dismiss()
                            } label: { PrimaryLabel(title: L.f("Use “%@”", q)) }
                            .buttonStyle(.plain)
                        }
                    } else if !roster.isEmpty {
                        Text(L.s("Squad")).font(.rounded(18, .heavy)).padding(.top, 6)
                        ForEach(roster) { p in
                            Button { onPick(LineupBuilderView.Pick(name: p.name, number: p.jersey ?? "", photoURL: p.headshotURL)); dismiss() } label: {
                                HStack(spacing: 10) {
                                    PlayerFaceAsync(name: p.name, number: p.jersey ?? "", color: color, size: 38, espn: p.headshotURL)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(p.name).font(.rounded(16, .semibold)).lineLimit(1)
                                        Text([p.jersey.map { "#" + $0 }, p.position].compactMap { $0 }.joined(separator: " · "))
                                            .font(.rounded(12, .bold)).foregroundStyle(Theme.tertiary)
                                    }
                                    Spacer()
                                }
                                .frame(minHeight: 48).contentShape(Rectangle())
                            }
                            .buttonStyle(PressableRowStyle())
                        }
                    }
                    if current != nil {
                        Button { onPick(nil); dismiss() } label: {
                            Text(L.s("Empty this spot")).font(.rounded(15, .heavy)).frame(maxWidth: .infinity).frame(height: 44).background(Capsule().fill(Color.white.opacity(0.1)))
                        }
                        .buttonStyle(.plain).padding(.top, 8)
                    }
                }
                .padding(.horizontal, 14).padding(.bottom, 30)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color(white: 0.07).ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(isPresented: $showTeams) {
                TeamSquadPicker(color: color) { p in onPick(p); dismiss() }
            }
            .task(id: typed) { await search() }
            .onAppear {
                #if DEBUG
                if let q = UserDefaults.standard.string(forKey: "builderq") { typed = q; return }
                #endif
                focused = true
            }
        }
        .preferredColorScheme(.dark)
        .fontDesign(.rounded)
    }

    private func hitRow(_ r: PlayerHit) -> some View {
        HStack(spacing: 12) {
            PlayerDot(urls: URL(string: "https://images.fotmob.com/image_resources/playerimages/\(r.id).png").map { [$0] } ?? [],
                      number: r.number ?? "", color: color, size: 44, name: r.name)
                .background(Circle().fill(Color.white.opacity(0.9)))
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(r.name).font(.rounded(16, .bold)).lineLimit(1)
                    if let f = r.flag { Text(f).font(.system(size: 14)) }
                }
                HStack(spacing: 5) {
                    if let t = r.teamId { TeamLogo(url: TransferMove.crest(t), size: 16, fallbackText: "") }
                    Text([r.team, r.pos.map(SlotPicker.position)].compactMap { $0 }.joined(separator: " · "))
                        .font(.rounded(12, .semibold)).foregroundStyle(Theme.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            if let n = r.number { Text("#" + n).font(.rounded(14, .heavy)).monospacedDigit().foregroundStyle(Theme.tertiary) }
        }
        .frame(minHeight: 56).contentShape(Rectangle())
    }

    static func position(_ p: String) -> String {
        switch p { case "keeper": L.s("Keeper"); case "defender": L.s("Defender"); case "midfielder": L.s("Midfielder"); case "forward": L.s("Forward"); default: p.capitalized }
    }

    private func pick(_ r: PlayerHit) {
        Haptics.select()
        onPick(LineupBuilderView.Pick(name: r.name, number: r.number ?? "", photoId: r.id))
        dismiss()
    }

    /// Debounced (300 ms) search from 2 characters; a newer keystroke cancels the older request.
    private func search() async {
        let q = typed.trimmingCharacters(in: .whitespaces)
        guard q.count >= 2 else { results = []; searched = ""; return }
        try? await Task.sleep(for: .milliseconds(300))
        guard !Task.isCancelled else { return }
        searching = true
        let j = await RelayClient.shared.get("players/search", ["q": q])
        guard !Task.isCancelled else { return }
        results = j?["players"].array.compactMap { x in
            guard let id = x["id"].string, let n = x["name"].string else { return nil }
            return PlayerHit(id: id, name: n, teamId: x["teamId"].string, team: x["team"].string, pos: x["pos"].string, number: x["number"].string, flag: x["flag"].string)
        } ?? []
        searched = q
        searching = false
    }
}

/// "From a team": search any club, then its squad grouped by position, with photos.
struct TeamSquadPicker: View {
    let color: Color
    let onPick: (LineupBuilderView.Pick) -> Void
    @Environment(DataStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var q = ""
    struct TeamHit: Identifiable { let id: String; let name: String; let league: String? }
    struct SquadGroup { let key: String; let players: [J] }
    struct Squad { let name: String; let groups: [SquadGroup] }
    @State private var teams: [TeamHit] = []
    @State private var squad: Squad?
    @State private var loading = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    CircleIconButton(systemImage: "chevron.backward", size: 36) { if squad != nil { squad = nil } else { dismiss() } }
                    Text(squad?.name ?? L.s("From a team")).font(.rounded(20, .heavy)).lineLimit(1)
                    Spacer()
                    if loading { ProgressView().tint(.white) }
                }
                .padding(.top, 10)
                if let sq = squad {
                    ForEach(sq.groups, id: \.key) { g in
                        Text(SlotPicker.position(g.key)).font(.rounded(15, .heavy)).foregroundStyle(Theme.secondary).padding(.top, 8)
                        ForEach(Array(g.players.enumerated()), id: \.offset) { _, p in
                            let id = p["id"].string ?? ""
                            let name = p["name"].string ?? ""
                            Button { onPick(LineupBuilderView.Pick(name: name, number: p["number"].string ?? "", photoId: id)) } label: {
                                HStack(spacing: 12) {
                                    PlayerDot(urls: URL(string: "https://images.fotmob.com/image_resources/playerimages/\(id).png").map { [$0] } ?? [],
                                              number: p["number"].string ?? "", color: color, size: 40, name: name)
                                        .background(Circle().fill(Color.white.opacity(0.9)))
                                    Text(name).font(.rounded(16, .semibold)).lineLimit(1)
                                    if let f = p["flag"].string { Text(f).font(.system(size: 14)) }
                                    Spacer()
                                    if let n = p["number"].string { Text("#" + n).font(.rounded(14, .heavy)).monospacedDigit().foregroundStyle(Theme.tertiary) }
                                }
                                .frame(minHeight: 50).contentShape(Rectangle())
                            }
                            .buttonStyle(PressableRowStyle())
                        }
                    }
                } else {
                    StyledField(placeholder: L.s("Search any team"), text: $q)
                    let mine = store.prefs.followedTeams.filter { $0.leagueKey.hasPrefix("soccer/") }
                    if q.count < 2, !mine.isEmpty {
                        Text(L.s("Your teams")).font(.rounded(15, .heavy)).foregroundStyle(Theme.secondary).padding(.top, 6)
                        ForEach(mine) { t in
                            Button { Task { await open(name: t.name) } } label: {
                                HStack(spacing: 12) { TeamLogo(url: t.logoURL, size: 30, fallbackText: t.abbreviation); Text(t.name).font(.rounded(16, .bold)); Spacer() }
                                    .frame(minHeight: 48).contentShape(Rectangle())
                            }
                            .buttonStyle(PressableRowStyle())
                        }
                    }
                    ForEach(teams) { t in
                        Button { Task { await open(id: t.id) } } label: {
                            HStack(spacing: 12) {
                                TeamLogo(url: TransferMove.crest(t.id), size: 30, fallbackText: String(t.name.prefix(3)))
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(t.name).font(.rounded(16, .bold)).lineLimit(1)
                                    if let l = t.league { Text(l).font(.rounded(12, .semibold)).foregroundStyle(Theme.tertiary) }
                                }
                                Spacer()
                            }
                            .frame(minHeight: 48).contentShape(Rectangle())
                        }
                        .buttonStyle(PressableRowStyle())
                    }
                }
            }
            .padding(.horizontal, 14).padding(.bottom, 30)
        }
        .background(Color(white: 0.07).ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .task(id: q) {
            guard q.count >= 2 else { teams = []; return }
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            let j = await RelayClient.shared.get("teams/search", ["q": q])
            teams = j?["teams"].array.compactMap { x in x["id"].string.map { TeamHit(id: $0, name: x["name"].string ?? "", league: x["league"].string) } } ?? []
        }
        .task {
            #if DEBUG
            if let n = UserDefaults.standard.string(forKey: "builderteamname") { await open(name: n) }
            #endif
        }
    }

    private func open(id: String? = nil, name: String? = nil) async {
        loading = true; defer { loading = false }
        var params: [String: String] = [:]
        if let id { params["team"] = id }
        if let name { params["name"] = name }
        guard let j = await RelayClient.shared.get("squad", params) else { return }
        let groups = j["groups"].array.map { SquadGroup(key: $0["key"].string ?? "", players: $0["players"].array) }
        squad = Squad(name: j["team"]["name"].string ?? name ?? "", groups: groups)
    }
}
