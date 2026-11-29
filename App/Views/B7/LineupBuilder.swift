import SwiftUI

/// Lineup Builder: pick a formation, pre-fill from one of your teams, swap players, share as an image.
struct LineupBuilderView: View {
    @Environment(DataStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    struct Slot: Identifiable, Hashable { let id: Int; let x: Double; let y: Double; let role: Character }   // y: 0 own goal … 1 attack
    struct Pick: Hashable { var name: String; var number: String }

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
        .onChange(of: picks) { _, _ in render() }
        .onChange(of: formation) { _, _ in render() }
        .onChange(of: title) { _, _ in render() }
        .onAppear {
            render()
            #if DEBUG
            if UserDefaults.standard.bool(forKey: "builderteam"), let t = soccerTeams.first { pickTeam(t) }
            #endif
        }
        .preferredColorScheme(.dark)
        .fontDesign(.rounded)
    }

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
            if let m = match { used.insert(m.id); out[s.id] = Pick(name: m.name, number: m.jersey ?? "") }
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
        let board = BuilderBoard(slots: Self.formations[formation] ?? [], picks: picks, color: color, title: displayTitle, formation: formation, logo: nil, forExport: true) { _ in }
            .frame(width: 390).padding(16).background(Color.black)
            .environment(\.layoutDirection, .leftToRight)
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
                                    Circle().fill(p == nil ? Color.white.opacity(0.12) : color)
                                    Circle().strokeBorder(.white.opacity(p == nil ? 0.35 : 0.9), style: StrokeStyle(lineWidth: 2, dash: p == nil ? [4, 3] : []))
                                    if let p { Text(p.number.isEmpty ? String(p.name.prefix(1)) : p.number).font(.rounded(15, .heavy)).foregroundStyle(.white) }
                                    else { Image(systemName: "plus").font(.system(size: 14, weight: .heavy)).foregroundStyle(.white.opacity(0.7)) }
                                }
                                .frame(width: 40, height: 40)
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
    @State private var number = ""
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                SheetHeader(title: L.s("Choose a player"), trailing: AnyView(CircleIconButton(systemImage: "xmark", size: 36) { dismiss() }))
                HStack(spacing: 8) {
                    StyledField(placeholder: L.s("Player name"), text: $typed)
                    StyledField(placeholder: "#", text: $number).frame(width: 70).keyboardType(.numberPad)
                }
                Button {
                    let n = typed.trimmingCharacters(in: .whitespaces); guard !n.isEmpty else { return }
                    onPick(LineupBuilderView.Pick(name: n, number: String(number.prefix(2)))); dismiss()
                } label: { PrimaryLabel(title: L.s("Use this name")) }
                .buttonStyle(.plain)
                if current != nil {
                    Button { onPick(nil); dismiss() } label: {
                        Text(L.s("Empty this spot")).font(.rounded(15, .heavy)).frame(maxWidth: .infinity).frame(height: 44).background(Capsule().fill(Color.white.opacity(0.1)))
                    }
                    .buttonStyle(.plain)
                }
                if !roster.isEmpty {
                    Text(L.s("Squad")).font(.rounded(18, .heavy)).padding(.top, 6)
                    ForEach(roster) { p in
                        Button { onPick(LineupBuilderView.Pick(name: p.name, number: p.jersey ?? "")); dismiss() } label: {
                            HStack(spacing: 10) {
                                Text(p.jersey ?? "–").font(.rounded(15, .heavy)).monospacedDigit().frame(width: 34, height: 34).background(Circle().fill(color.opacity(0.6)))
                                Text(p.name).font(.rounded(16, .semibold)).lineLimit(1)
                                Spacer()
                                Text(p.position ?? "").font(.rounded(12, .bold)).foregroundStyle(Theme.tertiary)
                            }
                            .frame(minHeight: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(PressableRowStyle())
                    }
                }
            }
            .padding(.horizontal, 14).padding(.bottom, 30)
        }
        .background(Color(white: 0.07).ignoresSafeArea())
        .preferredColorScheme(.dark)
        .fontDesign(.rounded)
    }
}
