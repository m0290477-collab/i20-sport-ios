import SwiftUI

/// One player of the squad tray (relay /squad: photo id, number, season rating, goals, age, injury).
struct XIPlayer: Identifiable, Hashable {
    let id: String; let name: String; let number: String; let role: Character
    let rating: Double?; let goals: Int; let age: Int?; let injured: Bool; let back: String?
    var photo: URL? { URL(string: "https://images.fotmob.com/image_resources/playerimages/\(id).png") }
}

/// My XI (approved L1): a club squad template, formation cards, a summary (age · rating · goals · kit), the pitch
/// with photo tokens (season rating, captain), and an inline squad tray to drag or tap players onto the pitch.
struct LineupBuilderView: View {
    @Environment(DataStore.self) private var store

    struct Slot: Identifiable, Hashable { let id: Int; let x: Double; let y: Double; let role: Character }   // y: 0 own goal … 1 attack
    struct Pick: Hashable {
        var name: String; var number: String
        /// Photo-service id (search / squad results) or a direct headshot URL (followed team's roster).
        var photoId: String? = nil; var photoURL: URL? = nil
        var rating: Double? = nil; var age: Int? = nil; var goals: Int? = nil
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
            var out = [Slot(id: 0, x: 0.5, y: 0.04, role: "G")]
            for r in rows { out += line(r.0, r.1, r.2, start: out.count) }
            return out
        }
        return [
            "4-3-3": make([(0.29, 4, "D"), (0.56, 3, "M"), (0.86, 3, "F")]),
            "4-4-2": make([(0.29, 4, "D"), (0.56, 4, "M"), (0.86, 2, "F")]),
            "4-2-3-1": make([(0.27, 4, "D"), (0.46, 2, "M"), (0.67, 3, "M"), (0.9, 1, "F")]),
            "3-5-2": make([(0.27, 3, "D"), (0.56, 5, "M"), (0.86, 2, "F")]),
            "3-4-3": make([(0.27, 3, "D"), (0.54, 4, "M"), (0.86, 3, "F")]),
            "5-3-2": make([(0.27, 5, "D"), (0.56, 3, "M"), (0.86, 2, "F")]),
            "4-1-4-1": make([(0.26, 4, "D"), (0.44, 1, "M"), (0.65, 4, "M"), (0.9, 1, "F")]),
        ]
    }()
    static let order = ["4-3-3", "4-2-3-1", "4-4-2", "3-5-2", "5-3-2", "3-4-3", "4-1-4-1"]
    static let kits: [String] = ["F3F6F5", "1B2A4A", "00D084", "111417", "7A2B8F", "C8102E"]

    enum Template: Hashable { case team(String), other, blank }

    @State private var formation = "4-3-3"
    @State private var template: Template = .blank
    @State private var squadName = ""
    @State private var squad: [XIPlayer] = []
    @State private var loadingSquad = false
    @State private var picks: [Int: Pick] = [:]
    @State private var captain: Int?
    @State private var kit = "F3F6F5"
    @State private var group: Character = "M"
    @State private var editing: Slot?
    @State private var rendered: UIImage?

    private var soccerTeams: [FollowedTeam] { store.prefs.followedTeams.filter { $0.leagueKey.hasPrefix("soccer/") } }
    private var kitColor: Color { Color(hex: kit) }
    private var slots: [Slot] { Self.formations[formation] ?? [] }
    private var pickedIds: Set<String> { Set(picks.values.compactMap(\.photoId)) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10.5) {
                MainTitle(title: L.s("My XI"), glyph: "builder", tint: DS.mint, subtitle: subtitle, tip: .builder,
                          trailing: AnyView(shareButton))
                    .padding(.horizontal, 3.5)
                templates
                formationsRow
                summary
                BuilderBoard(slots: slots, picks: picks, color: kitColor, title: displayTitle, formation: formation, logo: nil,
                             captain: captain, onTap: { editing = $0 }, onDrop: { id, slot in place(id, at: slot) },
                             onCaptain: { captain = $0; Haptics.select() })
                tray
                Text(L.s("Ratings = season average · red + = injured, can't be picked"))
                    .font(.system(size: TypeScale.snap(12), weight: .medium)).foregroundStyle(DS.slate).padding(.horizontal, 5.5)
            }
            .padding(.horizontal, 10.5).padding(.bottom, 36)
        }
        .scrollIndicators(.hidden)
        .background(MainAwareBase())
        // Picking a player for a spot: an inline bottom drawer (pull down to close, no X, no sheet).
        .onChange(of: editing?.id) { _, id in
            guard id != nil, let s = editing else { return }
            editing = nil
            let cur = picks[s.id], c = kitColor
            DrawerCenter.shared.present(height: 0.8) { SlotPicker(slot: s, roster: [], current: cur, color: c) { p in picks[s.id] = p } }
        }
        #if DEBUG
        .sheet(isPresented: $showExport) { Group {
            if let img = rendered { ScrollView { Image(uiImage: img).resizable().scaledToFit().padding() }.background(Color.black) }
        }.appDirection() }
        #endif
        .onChange(of: picks) { _, _ in render() }
        .onChange(of: formation) { _, _ in render() }
        .onChange(of: kit) { _, _ in render() }
        .onChange(of: captain) { _, _ in render() }
        .task {
            #if DEBUG
            if let n = UserDefaults.standard.string(forKey: "builderdemo") {
                let t = soccerTeams.first { $0.name == n }
                await loadSquad(name: n, template: t.map { .team($0.id) } ?? .other); return
            }
            if UserDefaults.standard.string(forKey: "builderq") != nil || UserDefaults.standard.string(forKey: "builderteamname") != nil {
                try? await Task.sleep(for: .seconds(1)); editing = slots.last; return
            }
            #endif
            if picks.isEmpty, let t = soccerTeams.first { await loadSquad(name: t.name, template: .team(t.id)) }
            render()
        }
        #if DEBUG
        .onAppear {
            if UserDefaults.standard.bool(forKey: "buildershare") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 14) { showExport = true }
            }
        }
        #endif
    }

    #if DEBUG
    @State private var showExport = false
    #endif

    private var subtitle: String {
        squadName.isEmpty ? L.s("Tap a spot to choose or type a player.") : L.f("%@ squad · drag players onto the pitch", TeamNames.display(squadName))
    }
    private var displayTitle: String { squadName.isEmpty ? L.s("My XI") : L.f("%@ · my XI", squadName) }

    // MARK: Header pieces

    @ViewBuilder private var shareButton: some View {
        if let img = rendered, !picks.isEmpty {
            ShareLink(item: Image(uiImage: img), preview: SharePreview(displayTitle, image: Image(uiImage: img))) {
                HStack(spacing: 5.5) { Glyph(name: "share", size: 14.5); Text(L.s("Share")).font(.system(size: 13.5, weight: .bold)) }
                    .foregroundStyle(Color(hex: "04281B"))
                    .padding(.horizontal, 12.5).frame(height: 32.5)
                    .background(Capsule().fill(DS.emerald))
            }
        }
    }

    private var templates: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7.5) {
                ForEach(soccerTeams) { t in
                    templateChip(selected: template == .team(t.id)) {
                        Task { await loadSquad(name: t.name, template: .team(t.id)) }
                    } label: {
                        TeamLogo(url: t.logoURL, size: 18, fallbackText: t.abbreviation)
                        Text(t.displayName)
                    }
                }
                templateChip(selected: template == .other) {
                    DrawerCenter.shared.present(height: 0.8) {
                        SquadTeamDrawer { id, name in Task { await loadSquad(id: id, name: name, template: .other) } }
                    }
                } label: { Glyph(name: "search", size: 13.5); Text(template == .other && !squadName.isEmpty ? squadName : L.s("Other team")) }
                templateChip(selected: template == .blank && picks.isEmpty) {
                    withAnimation(DS.Motion.move) { template = .blank; picks = [:]; captain = nil; squad = []; squadName = "" }
                } label: { Glyph(name: "plus", size: 13.5); Text(L.s("Blank")) }
            }
            .padding(.horizontal, 2)
        }
    }

    private func templateChip<V: View>(selected: Bool, action: @escaping () -> Void, @ViewBuilder label: () -> V) -> some View {
        Button { Haptics.select(); action() } label: {
            HStack(spacing: 7.5) { label() }
                .font(.system(size: TypeScale.snap(13.5), weight: .semibold)).lineLimit(1)
                .foregroundStyle(selected ? Color(hex: "0C1013") : DS.pearl)
                .padding(.horizontal, 12.5).frame(height: 36)
                .background(Capsule().fill(selected ? DS.pearl : Color.clear))
                .i20Glass(Capsule())
        }
        .buttonStyle(.plain)
    }

    private var formationsRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7.5) {
                ForEach(Self.order, id: \.self) { f in
                    Button { Haptics.select(); withAnimation(DS.Motion.move) { let old = slots; formation = f; refit(from: old) } } label: {
                        VStack(spacing: 4.5) {
                            FormationMini(slots: Self.formations[f] ?? [], on: formation == f)
                            Text(f).font(.num(13, .heavy)).monospacedDigit().foregroundStyle(formation == f ? DS.mint : DS.mist)
                        }
                        .frame(width: 66.5, height: 59.5)
                        .background(RoundedRectangle(cornerRadius: 16.5, style: .continuous).fill(formation == f ? DS.emerald.opacity(0.14) : Color.white.opacity(0.05)))
                        .overlay(RoundedRectangle(cornerRadius: 16.5, style: .continuous)
                            .strokeBorder(formation == f ? DS.mint.opacity(0.55) : DS.hairline, lineWidth: formation == f ? 1.5 : 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(f)
                    .accessibilityAddTraits(formation == f ? .isSelected : [])
                }
            }
            .padding(.horizontal, 2)
        }
        .environment(\.layoutDirection, .leftToRight)
    }

    private var summary: some View {
        let ps = Array(picks.values)
        let ages = ps.compactMap(\.age), rs = ps.compactMap(\.rating)
        let avgAge = ages.isEmpty ? "–" : String(format: "%.1f", Double(ages.reduce(0, +)) / Double(ages.count))
        let avgR = rs.isEmpty ? "–" : String(format: "%.2f", rs.reduce(0, +) / Double(rs.count))
        let goals = ps.compactMap(\.goals).reduce(0, +)
        return HStack(spacing: 0) {
            stat(avgAge, L.s("Avg age"), DS.pearl)
            divider
            stat(avgR, L.s("Avg rating"), rs.isEmpty ? DS.pearl : Color(hex: "9BE38A"))
            divider
            stat(ps.contains { $0.goals != nil } ? "\(goals)" : "–", L.s("Goals"), DS.pearl)
            divider
            VStack(alignment: .leading, spacing: 4.5) {
                Text(L.s("Kit")).font(.system(size: TypeScale.snap(12), weight: .semibold)).foregroundStyle(DS.slate)
                HStack(spacing: 5.5) {
                    ForEach(Self.kits, id: \.self) { k in
                        Button { Haptics.select(); withAnimation(DS.Motion.tap) { kit = k } } label: {
                            Circle().fill(Color(hex: k)).frame(width: 18, height: 18)
                                .overlay(Circle().strokeBorder(Color.white.opacity(0.18), lineWidth: 1))
                                .padding(2.0)
                                .overlay(Circle().strokeBorder(kit == k ? DS.mint : .clear, lineWidth: 1.5))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(L.s("Kit"))
                    }
                }
            }
        }
        .padding(.leading, 12.5).padding(.trailing, 7.5).frame(height: 55.5)
        .glassCard(radius: 18)
    }

    private func stat(_ v: String, _ l: String, _ c: Color) -> some View {
        VStack(alignment: .leading, spacing: 3.0) {
            Text(v).font(.num(19, .heavy)).monospacedDigit().foregroundStyle(c)
            Text(l).font(.system(size: TypeScale.snap(12), weight: .semibold)).foregroundStyle(DS.slate).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    private var divider: some View { Rectangle().fill(DS.separator).frame(width: 1, height: 25.5).padding(.horizontal, 5.5) }

    // MARK: Squad tray (inline, no sheet)

    private var tray: some View {
        VStack(alignment: .leading, spacing: 10.5) {
            HStack(spacing: 9) {
                Text(squadName.isEmpty ? L.s("Squad") : L.f("%@ squad", TeamNames.display(squadName)))
                    .font(.system(size: TypeScale.snap(14.5), weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 6)
                HStack(spacing: 0) {
                    ForEach([("G", "GK"), ("D", "DEF"), ("M", "MID"), ("F", "FWD")], id: \.0) { r, t in
                        Button { Haptics.select(); withAnimation(DS.Motion.tap) { group = Character(r) } } label: {
                            Text(L.s(t)).font(.system(size: TypeScale.snap(12), weight: .semibold))
                                .foregroundStyle(group == Character(r) ? DS.pearl : DS.mist)
                                .frame(width: 39.5, height: 25.5)
                                .background(Capsule().fill(group == Character(r) ? DS.s3 : .clear))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(2)
                .background(Capsule().fill(Color.black.opacity(0.22)))
                .overlay(Capsule().strokeBorder(DS.hairline))
                .environment(\.layoutDirection, .leftToRight)
            }
            if loadingSquad && squad.isEmpty {
                HStack(spacing: 10.5) { ForEach(0..<4, id: \.self) { _ in Circle().fill(Color.white.opacity(0.06)).frame(width: 45, height: 45) } }
                    .frame(height: 82.5)
            } else if squad.isEmpty {
                Button {
                    DrawerCenter.shared.present(height: 0.8) {
                        SquadTeamDrawer { id, name in Task { await loadSquad(id: id, name: name, template: .other) } }
                    }
                } label: {
                    HStack(spacing: 9) {
                        Glyph(name: "search", size: 14.5).foregroundStyle(DS.mint)
                        Text(L.s("Pick a team to fill the tray")).font(.system(size: TypeScale.snap(13.5), weight: .semibold))
                        Spacer()
                        Glyph(name: "chev", size: 12.0).foregroundStyle(DS.slate).flipsForRightToLeftLayoutDirection(true)
                    }
                    .frame(height: 45).contentShape(Rectangle())
                }
                .buttonStyle(PressableRowStyle())
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 7.5) {
                        ForEach(squad.filter { $0.role == group }) { p in trayPlayer(p) }
                        shareTile
                    }
                    .padding(.horizontal, 2).padding(.top, 2)
                }
            }
        }
        .padding(.horizontal, 14.5).padding(.vertical, 12.5)
        .glassCard(radius: 23.5)
    }

    private func trayPlayer(_ p: XIPlayer) -> some View {
        let used = pickedIds.contains(p.id)
        return Button { tapTray(p) } label: {
            VStack(spacing: 3.5) {
                PPFace(urls: p.photo.map { [$0] } ?? [], name: p.name, size: 45)
                    .overlay(alignment: .topTrailing) {
                        if p.injured {
                            Text("+").font(.system(size: TypeScale.snap(12.0), weight: .black)).foregroundStyle(.white)
                                .frame(width: 16.5, height: 16.5).background(Circle().fill(DS.coral))
                                .overlay(Circle().strokeBorder(DS.s2, lineWidth: 2)).offset(x: 3.5, y: -2)
                        }
                    }
                Text(BuilderBoard.shortName(p.name)).font(.system(size: TypeScale.snap(12), weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                Text(p.injured ? (p.back.map { L.f("Out · %@", L.returnText($0)) } ?? L.s("Out")) :
                        [p.number.isEmpty ? nil : "#" + p.number, p.rating.map { String(format: "%.2f", $0) }].compactMap { $0 }.joined(separator: " · "))
                    .font(.system(size: TypeScale.snap(12), weight: .semibold)).monospacedDigit()
                    .foregroundStyle(p.injured ? Color(hex: "FF7A70") : DS.slate).lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(width: 63)
            .opacity(used ? 0.3 : 1)
        }
        .buttonStyle(.plain)
        .disabled(p.injured)
        .draggable(p.id) {
            PPFace(urls: p.photo.map { [$0] } ?? [], name: p.name, size: 48.5, ring: DS.mint)
        }
        .accessibilityLabel(p.name)
    }

    @ViewBuilder private var shareTile: some View {
        if let img = rendered, !picks.isEmpty {
            ShareLink(item: Image(uiImage: img), preview: SharePreview(displayTitle, image: Image(uiImage: img))) {
                VStack(alignment: .leading, spacing: 3.5) {
                    Image(uiImage: img).resizable().scaledToFill().frame(width: 55.5, height: 55.5).clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 7.5, style: .continuous))
                    Text(L.s("Share card")).font(.system(size: 12, weight: .bold)).foregroundStyle(DS.mist).lineLimit(1).minimumScaleFactor(0.8)
                }
                .padding(5.5)
                .frame(width: 68.5, height: 86.5)
                .background(RoundedRectangle(cornerRadius: 12.5, style: .continuous)
                    .fill(LinearGradient(colors: [Color(hex: "164A33"), DS.night], startPoint: .topLeading, endPoint: .bottomTrailing)))
                .overlay(RoundedRectangle(cornerRadius: 12.5, style: .continuous).strokeBorder(Color.white.opacity(0.12)))
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: Squad + picks

    private func loadSquad(id: String? = nil, name: String, template t: Template) async {
        loadingSquad = true; defer { loadingSquad = false }
        template = t
        var params: [String: String] = [:]
        if let id, !id.isEmpty { params["team"] = id } else { params["name"] = name }
        guard let j = await RelayClient.shared.get("squad", params) else { return }
        var out: [XIPlayer] = []
        for g in j["groups"].array {
            let r: Character = g["key"].string == "keeper" ? "G" : g["key"].string == "defender" ? "D" : g["key"].string == "forward" ? "F" : "M"
            for p in g["players"].array {
                guard let pid = p["id"].string, let n = p["name"].string else { continue }
                out.append(XIPlayer(id: pid, name: n, number: p["number"].string ?? "", role: r, rating: p["rating"].double,
                                       goals: p["goals"].int ?? 0, age: p["age"].int, injured: p["injured"].bool ?? false, back: p["back"].string))
            }
        }
        // pop-order (2026-12-01): the tray presents stars first (the payload's squad order otherwise).
        out = PlayerRank.starsFirst(out, name: \.name)
        withAnimation(DS.Motion.move) {
            squad = out
            squadName = j["team"]["name"].string ?? name
            if let c = j["team"]["color"].string?.replacingOccurrences(of: "#", with: ""), c.count == 6 {
                kit = c.uppercased() == "FFFFFF" ? "F3F6F5" : c
            }
            autofill()
        }
    }

    /// Fill the empty slots of `out` from the squad: highest season rating per role, injured players left out.
    private func fillEmpty(_ out: inout [Int: Pick]) {
        guard !squad.isEmpty else { return }
        var used = Set(out.values.compactMap(\.photoId))
        let fit = squad.filter { !$0.injured }.sorted { ($0.rating ?? 0) > ($1.rating ?? 0) }
        for s in slots where out[s.id] == nil {
            if let m = fit.first(where: { !used.contains($0.id) && $0.role == s.role }) ?? fit.first(where: { !used.contains($0.id) && $0.role != "G" && s.role != "G" }) {
                used.insert(m.id); out[s.id] = pick(m)
            }
        }
    }

    /// Best XI for the formation: highest season rating per role, injured players left out.
    private func autofill() {
        guard !squad.isEmpty else { return }
        var out: [Int: Pick] = [:]
        fillEmpty(&out)
        picks = out
        captain = out.max { ($0.value.rating ?? 0) < ($1.value.rating ?? 0) }?.key
        group = slots.first { out[$0.id] == nil }?.role ?? "M"
    }

    /// A new formation keeps the chosen players where their role still fits.
    private func refit(from oldSlots: [Slot]) {
        guard !picks.isEmpty else { return }
        let captainPick = captain.flatMap { picks[$0] }
        // Tag each pick with a role — the squad's role when the player is in the squad, else the role of
        // the slot it held — and with its old position, so it can land on the closest fitting new slot.
        var tagged: [(pick: Pick, role: Character, x: Double, y: Double)] = []
        var covered = Set<Int>()
        for s in oldSlots {
            guard let p = picks[s.id] else { continue }
            covered.insert(s.id)
            let role = p.photoId.flatMap { id in squad.first { $0.id == id }?.role } ?? s.role
            tagged.append((p, role, s.x, s.y))
        }
        for (k, p) in picks where !covered.contains(k) {
            tagged.append((p, p.photoId.flatMap { id in squad.first { $0.id == id }?.role } ?? "M", 0.5, 0.56))
        }
        tagged.sort { ($0.pick.rating ?? 0) > ($1.pick.rating ?? 0) }
        func adjacent(_ a: Character, _ b: Character) -> Bool {
            let lines: [Character] = ["D", "M", "F"]
            guard let i = lines.firstIndex(of: a), let j = lines.firstIndex(of: b) else { return false }
            return abs(i - j) == 1
        }
        var out: [Int: Pick] = [:]
        for t in tagged {
            let empty = slots.filter { out[$0.id] == nil }
            let sameLine = empty.filter { $0.role == t.role }
            let pool = sameLine.isEmpty ? empty.filter { adjacent(t.role, $0.role) } : sameLine   // the keeper line stays closed both ways
            if let best = pool.min(by: { hypot($0.x - t.x, $0.y - t.y) < hypot($1.x - t.x, $1.y - t.y) }) { out[best.id] = t.pick }
        }
        // Picks that fit nowhere simply leave `picks`: a squad player is back in the tray (pickedIds
        // derives from picks), never deleted. Empty slots then fill from the squad as in autofill().
        fillEmpty(&out)
        picks = out
        if let cp = captainPick, let k = out.first(where: { $0.value == cp })?.key { captain = k }
        else { captain = out.max { ($0.value.rating ?? 0) < ($1.value.rating ?? 0) }?.key }
        group = slots.first { out[$0.id] == nil }?.role ?? "M"
    }

    private func pick(_ p: XIPlayer) -> Pick {
        Pick(name: p.name, number: p.number, photoId: p.id, rating: p.rating, age: p.age, goals: p.goals)
    }

    private func tapTray(_ p: XIPlayer) {
        guard !p.injured else { return }
        Haptics.select()
        if let k = picks.first(where: { $0.value.photoId == p.id })?.key {
            withAnimation(DS.Motion.move) { picks[k] = nil; if captain == k { captain = nil } }
            return
        }
        let target = slots.first { $0.role == p.role && picks[$0.id] == nil }
            ?? slots.first { picks[$0.id] == nil && $0.role != "G" && p.role != "G" }
            ?? slots.filter { $0.role == p.role }.min { (picks[$0.id]?.rating ?? 0) < (picks[$1.id]?.rating ?? 0) }
        if let t = target { withAnimation(DS.Motion.move) { picks[t.id] = pick(p) } }
    }

    private func place(_ id: String, at slot: Slot) -> Bool {
        guard let p = squad.first(where: { $0.id == id }), !p.injured else { return false }
        Haptics.select()
        withAnimation(DS.Motion.move) {
            if let k = picks.first(where: { $0.value.photoId == id })?.key { picks[k] = picks[slot.id] }   // swap places
            picks[slot.id] = pick(p)
        }
        return true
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
        let board = BuilderBoard(slots: slots, picks: picks, color: kitColor, title: displayTitle, formation: formation, logo: nil,
                                 forExport: true, captain: captain, onTap: { _ in })
            .frame(width: 351).padding(14.5).background(DS.night)
            .environment(\.layoutDirection, .leftToRight)
            .environment(\.colorScheme, .dark)          // the renderer has no window: names were drawn in black
            .foregroundStyle(.white)
        let r = ImageRenderer(content: board)
        r.scale = 3
        rendered = r.uiImage
    }
}

/// Formation card diagram (dots per line, attack on top).
struct FormationMini: View {
    let slots: [LineupBuilderView.Slot]
    let on: Bool
    var body: some View {
        let c = on ? DS.mint : DS.mist
        ZStack {
            RoundedRectangle(cornerRadius: 4.5).strokeBorder(c.opacity(0.35), lineWidth: 1)
            GeometryReader { g in
                ForEach(slots) { s in
                    Circle().fill(c).frame(width: 4.0, height: 4.0)
                        .position(x: s.x * g.size.width, y: (1 - s.y) * (g.size.height - 8) + 4)
                }
            }
        }
        .frame(width: 39.5, height: 27)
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
    var captain: Int? = nil
    let onTap: (LineupBuilderView.Slot) -> Void
    var onDrop: ((String, LineupBuilderView.Slot) -> Bool)? = nil
    var onCaptain: ((Int) -> Void)? = nil

    /// "Vinícius Júnior" → "Vinícius Jr", "Jude Bellingham" → "Bellingham", "Rodrygo" → "Rodrygo".
    static func shortName(_ n: String) -> String {
        let w = n.split(separator: " ").map(String.init)
        guard w.count > 1, let last = w.last else { return n }
        if ["Jr", "Jr.", "Júnior", "Junior"].contains(last) { return w[0] + " Jr" }
        return last
    }

    private static func badge(_ r: Double) -> Color {
        r >= 7.5 ? Color(hex: "4BE3A8") : r >= 7 ? Color(hex: "9BE38A") : r >= 6.5 ? Color(hex: "E3E38A") : Color(hex: "FFB36B")
    }

    var body: some View {
        VStack(spacing: 9) {
            if forExport {
                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(title).font(.system(size: TypeScale.snap(17), weight: .bold)).lineLimit(1).minimumScaleFactor(0.7)
                        Text(formation).font(.num(13, .heavy)).foregroundStyle(DS.mist)
                    }
                    Spacer()
                    Wordmark(size: 18)
                }
            }
            GeometryReader { geo in
                ZStack {
                    RoundedRectangle(cornerRadius: 21.5, style: .continuous)
                        .fill(LinearGradient(colors: [Color(hex: "143C29"), Color(hex: "0F3020")], startPoint: .top, endPoint: .bottom))
                    PitchStripes().fill(Color.white.opacity(0.025)).clipShape(RoundedRectangle(cornerRadius: 21.5, style: .continuous))
                    RadialGradient(colors: [DS.mint.opacity(0.10), .clear], center: UnitPoint(x: 0.5, y: 0.4), startRadius: 10, endRadius: 260)
                    PitchMarkings().stroke(Color.white.opacity(0.16), lineWidth: 1.5)
                    RoundedRectangle(cornerRadius: 21.5, style: .continuous).strokeBorder(Color.white.opacity(0.08))
                    ForEach(slots) { s in
                        token(s)
                            .position(x: s.x * geo.size.width, y: (1 - s.y) * (geo.size.height - 70) + 36)
                    }
                }
            }
            .frame(height: 378)
        }
        .environment(\.layoutDirection, .leftToRight)
    }

    @ViewBuilder private func token(_ s: LineupBuilderView.Slot) -> some View {
        let p = picks[s.id]
        let face = VStack(spacing: 3.5) {
            ZStack {
                if let p {
                    PPFace(urls: p.urls, name: p.name, size: 43.5, ring: color)
                        .overlay(Circle().strokeBorder(color, lineWidth: 2.5))
                } else {
                    Circle().fill(DS.mint.opacity(0.12))
                    Circle().strokeBorder(DS.mint.opacity(0.7), style: StrokeStyle(lineWidth: 2, dash: [4, 3]))
                    Glyph(name: "plus", size: 13.5).foregroundStyle(DS.mint)
                }
            }
            .frame(width: 43.5, height: 43.5)
            .overlay(alignment: .topTrailing) {
                if let r = p?.rating {
                    Text(String(format: "%.1f", r)).font(.num(11.5, .heavy)).monospacedDigit().foregroundStyle(Color(hex: "04281B"))
                        .padding(.horizontal, 4.5).frame(height: 17)
                        .background(Capsule().fill(Self.badge(r)))
                        .offset(x: 10.5, y: -5.5)
                }
            }
            .overlay(alignment: .bottomLeading) {
                if p != nil, captain == s.id {
                    Text("C").font(.system(size: TypeScale.snap(12), weight: .black)).foregroundStyle(Color(hex: "2A1E00"))
                        .frame(width: 18, height: 18).background(Circle().fill(DS.amber))
                        .overlay(Circle().strokeBorder(Color(hex: "103322"), lineWidth: 2))
                        .offset(x: -7.5, y: 2)
                }
            }
            Text(p.map { Self.shortName($0.name) } ?? L.s(String(s.role) == "G" ? "GK" : String(s.role) == "D" ? "DEF" : String(s.role) == "M" ? "MID" : "FWD"))
                .font(.system(size: TypeScale.snap(12), weight: .semibold)).lineLimit(1).minimumScaleFactor(0.75)
                .foregroundStyle(p == nil ? DS.mint : DS.pearl)
                .padding(.horizontal, 6.0).frame(height: 18).frame(maxWidth: 77.5)
                .background(Capsule().fill(Color(hex: "060E0A").opacity(0.78)))
        }
        if forExport {
            face
        } else {
            Button { onTap(s) } label: { face }
                .buttonStyle(.plain)
                .contextMenu {
                    if p != nil, let onCaptain {
                        Button { onCaptain(s.id) } label: { Label(L.s("Make captain"), systemImage: "c.circle") }
                    }
                }
                .dropDestination(for: String.self) { items, _ in
                    guard let id = items.first, let onDrop else { return false }
                    return onDrop(id, s)
                }
                .accessibilityLabel(p?.name ?? L.s("Choose a player"))
        }
    }
}

/// Faint horizontal mowing stripes for the pitch.
struct PitchStripes: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path(); let h = r.height / 10
        for i in stride(from: 0, to: 10, by: 2) { p.addRect(CGRect(x: r.minX, y: r.minY + CGFloat(i) * h, width: r.width, height: h)) }
        return p
    }
}

/// "Other team": search any club (on-device index first, then the relay), or one of your teams.
struct SquadTeamDrawer: View {
    let onPick: (String, String) -> Void
    @Environment(DataStore.self) private var store
    @Environment(\.i20DrawerClose) private var close
    @State private var q = ""
    @State private var hits: [TeamSquadPicker.TeamHit] = []
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 7.5) {
                DrawerTitle(title: L.s("Other team")).padding(.horizontal, -18)
                StyledField(placeholder: L.s("Search any team"), text: $q)
                let list: [TeamSquadPicker.TeamHit] = q.count < 2
                    ? store.prefs.followedTeams.filter { $0.leagueKey.hasPrefix("soccer/") }.map { .init(id: "", name: $0.name, league: nil) }
                    : hits
                ForEach(Array(list.enumerated()), id: \.offset) { _, t in
                    Button { onPick(t.id, t.name); close() } label: {
                        HStack(spacing: 10.5) {
                            if t.id.isEmpty { Glyph(name: "star_on", size: 16.5).foregroundStyle(DS.champagne).frame(width: 27) }
                            else { TeamLogo(url: FMCrest.url(t.id), size: 27, fallbackText: String(t.name.prefix(3))) }
                            VStack(alignment: .leading, spacing: 1) {
                                Text(t.name).font(.system(size: TypeScale.snap(14.5), weight: .semibold)).lineLimit(1)
                                if let l = t.league { Text(l).font(.system(size: TypeScale.snap(12), weight: .medium)).foregroundStyle(DS.slate) }
                            }
                            Spacer()
                        }
                        .frame(minHeight: 45).contentShape(Rectangle())
                    }
                    .buttonStyle(PressableRowStyle())
                }
            }
            .padding(.horizontal, 12.5).padding(.bottom, 27)
        }
        .task(id: q) {
            guard q.count >= 2 else { hits = []; return }
            SearchIndex.shared.warm()
            let local = SearchIndex.shared.searchTeams(q).map { TeamSquadPicker.TeamHit(id: $0.id, name: $0.name, league: $0.league) }
            if !local.isEmpty { hits = local }
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            let j = await RelayClient.shared.get("teams/search", ["q": q], timeout: 3)
            guard !Task.isCancelled else { return }
            let seen = Set(local.map(\.id))
            hits = local + (j?["teams"].array.compactMap { x in x["id"].string.flatMap { seen.contains($0) ? nil : TeamSquadPicker.TeamHit(id: $0, name: x["name"].string ?? "", league: x["league"].string) } } ?? [])
        }
    }
}

struct SlotPicker: View {
    let slot: LineupBuilderView.Slot
    let roster: [RosterPlayer]
    let current: LineupBuilderView.Pick?
    let color: Color
    let onPick: (LineupBuilderView.Pick?) -> Void
    @Environment(\.i20DrawerClose) private var dismiss
    @State private var typed = ""
    @State private var query = PlayerQuery()
    @State private var showTeams = false
    @FocusState private var focused: Bool

    typealias PlayerHit = PlayerQuery.Hit
    private var results: [PlayerHit] { query.hits }
    private var searching: Bool { query.pending }
    private var searched: String { query.settled }

    var body: some View {
        if showTeams {
            TeamSquadPicker(color: color, onBack: { showTeams = false }) { p in onPick(p); dismiss() }
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 9) {
                    DrawerTitle(title: L.s("Choose a player")).padding(.horizontal, -18)
                    HStack(spacing: 9) {
                        I20Icon("magnifyingglass", size: 14.5, weight: .semibold).foregroundStyle(Theme.secondary)
                        TextField(L.s("Search any player"), text: $typed)
                            .font(.rounded(17, .semibold)).autocorrectionDisabled().textInputAutocapitalization(.words)
                            .focused($focused).submitLabel(.search)
                        if searching { ProgressView().controlSize(.small).tint(.white) }
                        else if !typed.isEmpty { Button { typed = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.tertiary) }.buttonStyle(.plain) }
                    }
                    .padding(.horizontal, 12.5).frame(height: 43.5)
                    .background(RoundedRectangle(cornerRadius: 12.5, style: .continuous).fill(Color.white.opacity(0.08)))
                    .overlay(RoundedRectangle(cornerRadius: 12.5, style: .continuous).strokeBorder(Color.white.opacity(0.1)))

                    Button { showTeams = true } label: {
                        HStack(spacing: 9) {
                            I20Icon("shield.lefthalf.filled", size: 13.5, weight: .bold).foregroundStyle(Theme.brand)
                                .frame(width: 30.5, height: 30.5).background(Circle().fill(Theme.brand.opacity(0.15)))
                            Text(L.s("From a team")).font(.rounded(16, .bold))
                            Spacer()
                            I20Icon("chevron.forward", size: 12.0, weight: .heavy).foregroundStyle(Theme.tertiary)
                        }
                        .frame(minHeight: 43.5).contentShape(Rectangle())
                    }
                    .buttonStyle(PressableRowStyle())

                    let q = typed.trimmingCharacters(in: .whitespaces)
                    if q.count >= 2 {
                        if !results.isEmpty {
                            ForEach(results) { r in
                                Button { pick(r) } label: { hitRow(r) }.buttonStyle(PressableRowStyle())
                                Rectangle().fill(Theme.hairline).frame(height: 1).padding(.leading, 50.5)
                            }
                        } else if searching {
                            ForEach(0..<3, id: \.self) { _ in SkeletonRow() }
                        } else if searched == q {
                            Text(L.s("No players found")).font(.rounded(14, .semibold)).foregroundStyle(Theme.secondary).padding(.vertical, 7.5)
                        }
                        // Fallback only when nothing matched.
                        if results.isEmpty, !searching, searched == q {
                            Button {
                                onPick(LineupBuilderView.Pick(name: q, number: "")); dismiss()
                            } label: { PrimaryLabel(title: L.f("Use “%@”", q)) }
                            .buttonStyle(.plain)
                        }
                    } else if !roster.isEmpty {
                        Text(L.s("Squad")).font(.rounded(18, .heavy)).padding(.top, 5.5)
                        ForEach(roster) { p in
                            Button { onPick(LineupBuilderView.Pick(name: p.name, number: p.jersey ?? "", photoURL: p.headshotURL)); dismiss() } label: {
                                HStack(spacing: 9) {
                                    PlayerFaceAsync(name: p.name, number: p.jersey ?? "", color: color, size: 34.5, espn: p.headshotURL)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(p.name).font(.rounded(16, .semibold)).lineLimit(1)
                                        Text([p.jersey.map { "#" + $0 }, p.position].compactMap { $0 }.joined(separator: " · "))
                                            .font(.rounded(12, .bold)).foregroundStyle(Theme.tertiary)
                                    }
                                    Spacer()
                                }
                                .frame(minHeight: 43.5).contentShape(Rectangle())
                            }
                            .buttonStyle(PressableRowStyle())
                        }
                    }
                    if current != nil {
                        Button { onPick(nil); dismiss() } label: {
                            Text(L.s("Empty this spot")).font(.rounded(15, .heavy)).frame(maxWidth: .infinity).frame(height: 39.5).background(Capsule().fill(Color.white.opacity(0.1)))
                        }
                        .buttonStyle(.plain).padding(.top, 7.5)
                    }
                }
                .padding(.horizontal, 12.5).padding(.bottom, 27)
            }
            .scrollDismissesKeyboard(.interactively)
            .task(id: typed) { await query.run(typed, timeout: 3) }   // local index at once, relay ≤3 s, never an endless spinner
            .onAppear {
                #if DEBUG
                if let q = UserDefaults.standard.string(forKey: "builderq") { typed = q; return }
                #endif
                focused = true
            }
        }
    }

    private func hitRow(_ r: PlayerHit) -> some View {
        HStack(spacing: 10.5) {
            PlayerDot(urls: URL(string: "https://images.fotmob.com/image_resources/playerimages/\(r.id).png").map { [$0] } ?? [],
                      number: r.number ?? "", color: color, size: 39.5, name: r.name)
                .background(Circle().fill(Color.white.opacity(0.9)))
            VStack(alignment: .leading, spacing: 3.0) {
                HStack(spacing: 5.5) {
                    Text(r.name).font(.rounded(16, .bold)).lineLimit(1)
                    if let f = r.flag { Text(f).font(.system(size: TypeScale.snap(12))) }
                }
                HStack(spacing: 4.5) {
                    if let t = r.teamId { TeamLogo(url: FMCrest.url(t), size: 14.5, fallbackText: "") }
                    Text([r.team, r.pos.map(SlotPicker.position)].compactMap { $0 }.joined(separator: " · "))
                        .font(.rounded(12, .semibold)).foregroundStyle(Theme.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            if let n = r.number { Text("#" + n).font(.num(14, .heavy)).monospacedDigit().foregroundStyle(Theme.tertiary) }
        }
        .frame(minHeight: 50.5).contentShape(Rectangle())
    }

    static func position(_ p: String) -> String {
        switch p { case "keeper": L.s("Keeper"); case "defender": L.s("Defender"); case "midfielder": L.s("Midfielder"); case "forward": L.s("Forward"); default: p.capitalized }
    }

    private func pick(_ r: PlayerHit) {
        Haptics.select()
        onPick(LineupBuilderView.Pick(name: r.name, number: r.number ?? "", photoId: r.id))
        dismiss()
    }

}

/// "From a team": search any club, then its squad grouped by position, with photos.
struct TeamSquadPicker: View {
    let color: Color
    var onBack: () -> Void = {}
    let onPick: (LineupBuilderView.Pick) -> Void
    @Environment(DataStore.self) private var store
    @State private var q = ""
    struct TeamHit: Identifiable { let id: String; let name: String; let league: String? }
    struct SquadGroup { let key: String; let players: [J] }
    struct Squad { let name: String; let groups: [SquadGroup] }
    @State private var teams: [TeamHit] = []
    @State private var squad: Squad?
    @State private var loading = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 9) {
                HStack {
                    CircleIconButton(systemImage: "chevron.backward", size: 32.5) { if squad != nil { squad = nil } else { onBack() } }
                    Text(squad?.name ?? L.s("From a team")).font(.rounded(20, .heavy)).lineLimit(1)
                    Spacer()
                    if loading { ProgressView().tint(.white) }
                }
                .padding(.top, 9)
                if let sq = squad {
                    ForEach(sq.groups, id: \.key) { g in
                        Text(SlotPicker.position(g.key)).font(.rounded(15, .heavy)).foregroundStyle(Theme.secondary).padding(.top, 7.5)
                        ForEach(Array(g.players.enumerated()), id: \.offset) { _, p in
                            let id = p["id"].string ?? ""
                            let name = p["name"].string ?? ""
                            Button { onPick(LineupBuilderView.Pick(name: name, number: p["number"].string ?? "", photoId: id)) } label: {
                                HStack(spacing: 10.5) {
                                    PlayerDot(urls: URL(string: "https://images.fotmob.com/image_resources/playerimages/\(id).png").map { [$0] } ?? [],
                                              number: p["number"].string ?? "", color: color, size: 36, name: name)
                                        .background(Circle().fill(Color.white.opacity(0.9)))
                                    Text(name).font(.rounded(16, .semibold)).lineLimit(1)
                                    if let f = p["flag"].string { Text(f).font(.system(size: TypeScale.snap(12))) }
                                    Spacer()
                                    if let n = p["number"].string { Text("#" + n).font(.num(14, .heavy)).monospacedDigit().foregroundStyle(Theme.tertiary) }
                                }
                                .frame(minHeight: 45).contentShape(Rectangle())
                            }
                            .buttonStyle(PressableRowStyle())
                        }
                    }
                } else {
                    StyledField(placeholder: L.s("Search any team"), text: $q)
                    let mine = store.prefs.followedTeams.filter { $0.leagueKey.hasPrefix("soccer/") }
                    if q.count < 2, !mine.isEmpty {
                        Text(L.s("Your teams")).font(.rounded(15, .heavy)).foregroundStyle(Theme.secondary).padding(.top, 5.5)
                        ForEach(mine) { t in
                            Button { Task { await open(name: t.name) } } label: {
                                HStack(spacing: 10.5) { TeamLogo(url: t.logoURL, size: 27, fallbackText: t.abbreviation); Text(t.name).font(.rounded(16, .bold)); Spacer() }
                                    .frame(minHeight: 43.5).contentShape(Rectangle())
                            }
                            .buttonStyle(PressableRowStyle())
                        }
                    }
                    ForEach(teams) { t in
                        Button { Task { await open(id: t.id) } } label: {
                            HStack(spacing: 10.5) {
                                TeamLogo(url: FMCrest.url(t.id), size: 27, fallbackText: String(t.name.prefix(3)))
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(t.name).font(.rounded(16, .bold)).lineLimit(1)
                                    if let l = t.league { Text(l).font(.rounded(12, .semibold)).foregroundStyle(Theme.tertiary) }
                                }
                                Spacer()
                            }
                            .frame(minHeight: 43.5).contentShape(Rectangle())
                        }
                        .buttonStyle(PressableRowStyle())
                    }
                }
            }
            .padding(.horizontal, 12.5).padding(.bottom, 27)
        }
        .background(DS.night.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .task(id: q) {
            guard q.count >= 2 else { teams = []; return }
            // Build 9: on-device team index answers on every keystroke; the relay only adds clubs it does not have.
            SearchIndex.shared.warm()
            let local = SearchIndex.shared.searchTeams(q).map { TeamHit(id: $0.id, name: $0.name, league: $0.league) }
            if !local.isEmpty { teams = local }
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            loading = true
            let j = await RelayClient.shared.get("teams/search", ["q": q], timeout: 3)
            guard !Task.isCancelled else { return }
            loading = false
            let seen = Set(local.map(\.id))
            teams = local + (j?["teams"].array.compactMap { x in x["id"].string.flatMap { seen.contains($0) ? nil : TeamHit(id: $0, name: x["name"].string ?? "", league: x["league"].string) } } ?? [])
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
        // pop-order (2026-12-01): stars first inside each position group, as in the tray.
        let groups = j["groups"].array.map { SquadGroup(key: $0["key"].string ?? "", players: PlayerRank.starsFirst($0["players"].array) { $0["name"].string ?? "" }) }
        squad = Squad(name: j["team"]["name"].string ?? name ?? "", groups: groups)
    }
}
