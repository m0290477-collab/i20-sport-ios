import SwiftUI

/// Transfer Center: completed, official moves only (no rumours, no news text).
struct TransferMove: Identifiable, Hashable {
    var id: String { playerId + (date?.timeIntervalSince1970.description ?? "") + toId }
    let playerId: String; let name: String; let position: String?; let date: Date?
    let fromId: String; let fromName: String; let fromColor: String?
    let toId: String; let toName: String; let toColor: String?
    let fee: Double?; let feeKind: String?; let loan: Bool; let marketValue: Double?

    static func crest(_ id: String) -> URL? { URL(string: "https://images.fotmob.com/image_resources/logo/teamlogo/\(id).png") }
    var feeText: String {
        if loan { return L.s("Loan") }
        if feeKind == "free transfer" { return L.s("Free") }
        if let f = fee, f > 0 { return Money.short(f) }
        return L.s("Undisclosed")
    }
}

@MainActor
@Observable
final class TransferStore {
    static let shared = TransferStore()
    private(set) var moves: [TransferMove] = []
    private(set) var loadedAt: Date?
    private(set) var failed = false

    func load() async {
        if let at = loadedAt, Date().timeIntervalSince(at) < 900, !moves.isEmpty { return }
        var all: [TransferMove] = []
        for page in 1...3 {
            guard let j = await RelayClient.shared.get("transfers", ["page": "\(page)"]) else { break }
            all += j["transfers"].array.map { t in
                TransferMove(playerId: t["playerId"].string ?? "", name: t["name"].string ?? "", position: t["position"].string,
                             date: t["date"].string.flatMap { MCDate.parse($0) },
                             fromId: t["from"]["id"].string ?? "", fromName: t["from"]["name"].string ?? "", fromColor: t["from"]["color"].string,
                             toId: t["to"]["id"].string ?? "", toName: t["to"]["name"].string ?? "", toColor: t["to"]["color"].string,
                             fee: t["fee"].double, feeKind: t["feeKind"].string, loan: t["loan"].bool ?? false, marketValue: t["marketValue"].double)
            }
        }
        failed = all.isEmpty && moves.isEmpty
        if !all.isEmpty {
            var seen = Set<String>()
            moves = all.filter { seen.insert($0.id).inserted }
            loadedAt = Date()
        }
    }
}

/// Build 10: position codes of the transfer feed ("CB") as plain names, in the app's language.
enum TransferPos {
    static let names: [String: String] = ["GK": "Goalkeeper", "CB": "Centre-back", "RB": "Right-back", "LB": "Left-back", "RWB": "Right wing-back",
        "LWB": "Left wing-back", "DM": "Defensive midfielder", "CM": "Central midfielder", "AM": "Attacking midfielder", "RM": "Right midfielder",
        "LM": "Left midfielder", "RW": "Right winger", "LW": "Left winger", "ST": "Striker", "CF": "Centre-forward", "SS": "Second striker"]
    static func full(_ code: String) -> String { L.s(names[code.uppercased()] ?? code) }
}

struct TransferCenterView: View {
    enum Filter: Hashable { case all, myTeams, biggest, loans }
    @State private var filter: Filter = .all
    @State private var query = ""
    @Environment(DataStore.self) private var data
    @Environment(Router.self) private var router
    private var store: TransferStore { TransferStore.shared }
    static func fold(_ s: String) -> String { s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil) }

    private var week: [TransferMove] { store.moves.filter { ($0.date ?? .distantPast) > Date().addingTimeInterval(-7 * 86400) } }

    private var shown: [TransferMove] {
        var m = store.moves
        if !query.isEmpty {
            let q = Self.fold(query)
            m = m.filter { Self.fold($0.name).contains(q) || Self.fold($0.fromName).contains(q) || Self.fold($0.toName).contains(q) }
        }
        switch filter {
        case .all: return m.sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
        case .myTeams:
            let mine = Set(data.prefs.followedTeams.map { Self.fold($0.name) })
            return m.filter { mine.contains(Self.fold($0.fromName)) || mine.contains(Self.fold($0.toName)) }
        case .biggest: return m.filter { !$0.loan && ($0.fee ?? 0) > 0 }.sorted { ($0.fee ?? 0) > ($1.fee ?? 0) }
        case .loans: return m.filter(\.loan)
        }
    }

    // Build 10 (approved T1): biggest move of the week up top, quick filters, club balance, then the latest moves.
    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                SheetHeader(title: L.s("Transfer Center"), subtitle: subtitle, info: .transfers)
                filters
                if store.moves.isEmpty && !store.failed {
                    SkeletonCard(lines: 6)
                } else if store.failed {
                    OfflineCard { Task { await store.load() } }.card()
                } else {
                    if filter == .all, query.isEmpty, let big = week.filter({ !$0.loan && ($0.fee ?? 0) > 0 }).max(by: { ($0.fee ?? 0) < ($1.fee ?? 0) }) { hero(big) }
                    if filter == .all, query.isEmpty { balance }
                    Text(L.s("Latest")).font(.rounded(13, .heavy)).foregroundStyle(Theme.secondary).padding(.horizontal, 6).padding(.top, 4)
                    // Build 17 (device: Transfers open / scroll hangs ~140 ms): the list is worked out once per render
                    // (it was filtered + sorted again for every row's divider check), and rows build as they scroll in.
                    let list = Array(shown.prefix(60))
                    if list.isEmpty {
                        EmptyCard(title: filter == .myTeams ? L.s("No moves for your teams yet") : L.s("Nothing matches")).card()
                    } else {
                        let lastId = list.last?.id
                        LazyVStack(spacing: 0) {
                            ForEach(list) { m in
                                Button { open(m) } label: { TransferRow(move: m) }.buttonStyle(PressableRowStyle())
                                if m.id != lastId { Rectangle().fill(Theme.hairline).frame(height: 1) }
                            }
                        }
                        .padding(.horizontal, 14).padding(.vertical, 4)
                        .glassCard(radius: 26)
                    }
                    HStack(spacing: 8) {
                        I20Icon("magnifyingglass", size: 15, weight: .bold).foregroundStyle(Theme.tertiary)
                        TextField(L.s("Player or club"), text: $query).font(.rounded(16, .semibold)).textInputAutocapitalization(.never).autocorrectionDisabled()
                        if !query.isEmpty { Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.tertiary) }.buttonStyle(.plain) }
                    }
                    .padding(.horizontal, 14).frame(height: 46)
                    .i20Glass(Capsule())
                }
            }
            .padding(.horizontal, 12).padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.immediately)
        .background(MainAwareBase())
        .task { await store.load() }
    }

    private var subtitle: String {
        let fees = week.compactMap { $0.loan ? nil : $0.fee }.reduce(0, +)
        return L.f("Completed moves only · %d this week · %@ in fees", week.count, Money.short(fees))
    }

    private var filters: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip(.all, L.s("All"), nil)
                chip(.myTeams, L.s("My teams"), "star.fill")
                chip(.biggest, L.s("Biggest fees"), "arrow.up.right")
                chip(.loans, L.s("Loans"), "arrow.triangle.2.circlepath")
            }
            .padding(.horizontal, 2)
        }
    }

    private func chip(_ f: Filter, _ t: String, _ icon: String?) -> some View {
        Button { withAnimation(Theme.ease) { filter = f }; Haptics.select() } label: {
            HStack(spacing: 6) {
                if let icon { I20Icon(icon, size: 12, weight: .bold) }
                Text(t).font(.rounded(15, .bold))
            }
            .foregroundStyle(filter == f ? Color.black : Color.white)
            .padding(.horizontal, 14).frame(height: 38)
            .background(Capsule().fill(filter == f ? Color.white : Color.clear))
            .i20Glass(Capsule(), interactive: true)
        }
        .buttonStyle(.plain)
    }

    private func hero(_ m: TransferMove) -> some View {
        let to = Color(hex: m.toColor?.replacingOccurrences(of: "#", with: "") ?? "", fallback: DS.emerald)
        let from = Color(hex: m.fromColor?.replacingOccurrences(of: "#", with: "") ?? "", fallback: DS.s3)
        return Button { open(m) } label: {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 6) {
                    Circle().fill(Theme.live).frame(width: 7, height: 7)
                    Text(L.s("Biggest move this week")).font(.rounded(13, .heavy)).foregroundStyle(Theme.live)
                    Spacer()
                    if let d = m.date { Text(d.formatted(.dateTime.day().month(.abbreviated).locale(L.language.locale))).font(.rounded(13, .bold)).foregroundStyle(Theme.secondary) }
                }
                HStack(alignment: .center) {
                    club(m.fromId, m.fromName)
                    Spacer()
                    VStack(spacing: 4) {
                        PPFace(urls: CentrePhoto.url(m.playerId).map { [$0] } ?? [], name: m.name, size: 78, ring: .white.opacity(0.6))
                        Text(m.name).font(.rounded(21, .heavy)).lineLimit(1).minimumScaleFactor(0.7)
                        if let p = m.position { Text(TransferPos.full(p)).font(.rounded(13, .semibold)).foregroundStyle(Theme.secondary) }
                    }
                    Spacer()
                    club(m.toId, m.toName)
                }
                .environment(\.layoutDirection, .leftToRight)
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(L.s("Fee")).font(.rounded(12, .semibold)).foregroundStyle(Theme.secondary)
                        Text(m.feeText).font(.num(34, .heavy))
                    }
                    Spacer()
                    if let v = m.marketValue, v > 0 {
                        VStack(alignment: .trailing, spacing: 0) {
                            Text(L.s("Market value")).font(.rounded(12, .semibold)).foregroundStyle(Theme.secondary)
                            Text(Money.short(v)).font(.num(20, .heavy))
                        }
                    }
                }
                if let v = m.marketValue, v > 0, let f = m.fee, f > 0 {
                    let r = f / v
                    VStack(alignment: .leading, spacing: 4) {
                        GeometryReader { g in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.white.opacity(0.12))
                                Capsule().fill(r <= 1 ? Color(red: 0.3, green: 0.88, blue: 0.55) : Theme.gold).frame(width: g.size.width * min(1, r / max(1, r)))
                            }
                        }
                        .frame(height: 8)
                        .environment(\.layoutDirection, .leftToRight)
                        Text(r < 0.9 ? L.f("%d%% of value · a bargain", Int(r * 100)) : r > 1.1 ? L.f("%d%% of value · a premium", Int(r * 100)) : L.s("About market value"))
                            .font(.rounded(13, .semibold)).foregroundStyle(Theme.secondary)
                    }
                }
            }
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 28, style: .continuous).fill(LinearGradient(colors: [from.opacity(0.45), to.opacity(0.45)], startPoint: .leading, endPoint: .trailing)))
            .glassCard(radius: 28)
        }
        .buttonStyle(PressableRowStyle())
    }

    private func club(_ id: String, _ name: String) -> some View {
        VStack(spacing: 6) {
            TeamLogo(url: TransferMove.crest(id), size: 46, fallbackText: String(name.prefix(3)).uppercased())
            Text(TeamNames.arabic(id: id) ?? name).font(.rounded(13, .bold)).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(width: 92)
        .contentShape(Rectangle())
        .highPriorityGesture(TapGesture().onEnded { Links.team(name, leagueKey: nil, store: data, router: router) })
        .accessibilityAddTraits(.isButton)
        .accessibilityHint(L.s("Opens the team"))
    }

    /// Club balance over the last 7 days: fees in (sold) minus fees out (bought), biggest swings first.
    private struct Net { var name: String; var value: Double; var inN: Int; var outN: Int }
    private var clubNet: [(key: String, value: Net)] {
        var net: [String: Net] = [:]
        for m in week where !m.loan {
            let f = m.fee ?? 0
            var a = net[m.fromId] ?? Net(name: TeamNames.arabic(id: m.fromId) ?? m.fromName, value: 0, inN: 0, outN: 0); a.value += f; a.outN += 1; net[m.fromId] = a
            var b = net[m.toId] ?? Net(name: TeamNames.arabic(id: m.toId) ?? m.toName, value: 0, inN: 0, outN: 0); b.value -= f; b.inN += 1; net[m.toId] = b
        }
        return Array(net.filter { $0.value.value != 0 }.sorted { abs($0.value.value) > abs($1.value.value) }.prefix(6))
    }

    @ViewBuilder private var balance: some View {
        let top = clubNet
        if !top.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(L.s("Club balance · 7 days")).font(.rounded(13, .heavy)).foregroundStyle(Theme.secondary)
                    Spacer()
                    Text(L.s("Fees in − fees out")).font(.rounded(12, .semibold)).foregroundStyle(Theme.tertiary)
                }
                .padding(.horizontal, 6)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Array(top), id: \.key) { id, v in
                            Button { Links.team(v.name, leagueKey: nil, store: data, router: router) } label: {
                                HStack(spacing: 8) {
                                    TeamLogo(url: TransferMove.crest(id), size: 28, fallbackText: "")
                                    VStack(alignment: .leading, spacing: 0) {
                                        Text((v.value > 0 ? "+" : "−") + Money.short(abs(v.value))).font(.num(16, .heavy))
                                            .foregroundStyle(v.value > 0 ? Color(red: 0.3, green: 0.88, blue: 0.55) : Color(red: 1, green: 0.45, blue: 0.4))
                                        Text(L.f("%@ · %d in · %d out", v.name, v.inN, v.outN)).font(.rounded(11, .semibold)).foregroundStyle(Theme.secondary).lineLimit(1)
                                    }
                                }
                                .padding(.horizontal, 12).frame(height: 54)
                                .glassCard(radius: 18)
                            }
                            .buttonStyle(PressableRowStyle())
                        }
                    }
                    .padding(.horizontal, 2)
                }
            }
        }
    }

    private func open(_ m: TransferMove) {
        Haptics.tap()
        router.push(PlayerRef(leagueKey: "soccer/fm", athleteId: "fm" + m.playerId, name: m.name, fmId: m.playerId))
    }
}

struct TransferRow: View {
    let move: TransferMove
    @Environment(DataStore.self) private var store
    @Environment(Router.self) private var router
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                CachedImage(urls: CentrePhoto.url(move.playerId).map { [$0] } ?? [], contentMode: .fill, fillAlignment: .top) {
                    Monogram(name: move.name, size: 46, tint: Color(hex: move.toColor?.replacingOccurrences(of: "#", with: "") ?? "00D084"))
                }
                .frame(width: 46, height: 46)
                .background(Circle().fill(Color.white.opacity(0.08)))
                .clipShape(Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(move.name).font(.rounded(17, .heavy)).lineLimit(1)
                    Text([move.position.map(TransferPos.full), move.date?.formatted(.dateTime.day().month(.abbreviated).locale(L.language.locale))].compactMap { $0 }.joined(separator: " · "))
                        .font(.rounded(13, .semibold)).foregroundStyle(Theme.secondary)
                }
                Spacer(minLength: 6)
                Text(move.feeText).font(.num(16, .heavy)).monospacedDigit()
                    .foregroundStyle(move.loan ? Color(red: 0.55, green: 0.7, blue: 1) : move.feeKind == "free transfer" ? Theme.secondary : Theme.gold)
                    .padding(.horizontal, 10).frame(height: 30)
                    .background(Capsule().fill(Color.white.opacity(0.07)))
            }
            HStack(spacing: 8) {
                club(move.fromId, move.fromName)
                I20Icon("arrow.right", size: 13, weight: .heavy).foregroundStyle(Theme.brand)
                club(move.toId, move.toName)
                Spacer(minLength: 0)
            }
            .environment(\.layoutDirection, .leftToRight)
        }
        .padding(.vertical, 10)
    }
    private func club(_ id: String, _ name: String) -> some View {
        HStack(spacing: 6) {
            TeamLogo(url: TransferMove.crest(id), size: 22, fallbackText: String(name.prefix(3)).uppercased())
            Text(TeamNames.arabic(id: id) ?? name).font(.rounded(14, .bold)).lineLimit(1).minimumScaleFactor(0.75)
        }
        .padding(.horizontal, 8).frame(height: 32)
        .background(Capsule().fill(Color.white.opacity(0.06)))
        .contentShape(Capsule())
        .highPriorityGesture(TapGesture().onEnded { Links.team(name, leagueKey: nil, store: store, router: router) })
        .accessibilityAddTraits(.isButton)
        .accessibilityHint(L.s("Opens the team"))
    }
}
