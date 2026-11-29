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

struct TransferCenterView: View {
    @Environment(\.dismiss) private var dismiss
    enum Sort: Hashable { case latest, biggest, loans }
    @State private var sort: Sort = .latest
    @State private var query = ""
    private var store: TransferStore { TransferStore.shared }
    static func fold(_ s: String) -> String { s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil) }

    private var shown: [TransferMove] {
        var m = store.moves
        if !query.isEmpty {
            let q = Self.fold(query)
            m = m.filter { (t: TransferMove) -> Bool in
                Self.fold(t.name).contains(q) || Self.fold(t.fromName).contains(q) || Self.fold(t.toName).contains(q)
            }
        }
        switch sort {
        case .latest: return m.sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
        case .biggest:
            let paid: [TransferMove] = m.filter { (t: TransferMove) -> Bool in !t.loan && (t.fee ?? 0) > 0 }
            return paid.sorted { (a: TransferMove, b: TransferMove) -> Bool in (a.fee ?? 0) > (b.fee ?? 0) }
        case .loans: return m.filter(\.loan)
        }
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                SheetHeader(title: L.s("Transfer Center"), subtitle: L.s("Completed moves only. No rumours."),
                            trailing: AnyView(CircleIconButton(systemImage: "xmark", size: 40) { dismiss() }))
                Segmented(items: [Sort.latest, .biggest, .loans], selection: $sort) {
                    switch $0 { case .latest: L.s("Latest"); case .biggest: L.s("Biggest fees"); case .loans: L.s("Loans") }
                }
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").font(.system(size: 15, weight: .bold)).foregroundStyle(Theme.tertiary)
                    TextField(L.s("Player or club"), text: $query).font(.rounded(16, .semibold)).textInputAutocapitalization(.never).autocorrectionDisabled()
                    if !query.isEmpty { Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.tertiary) }.buttonStyle(.plain) }
                }
                .padding(.horizontal, 14).frame(height: 46)
                .background(Capsule().fill(Color.white.opacity(0.08)))
                if store.moves.isEmpty && !store.failed {
                    SkeletonCard(lines: 6)
                } else if store.failed {
                    OfflineCard { Task { await store.load() } }.card()
                } else if shown.isEmpty {
                    EmptyCard(title: L.s("Nothing matches")).card()
                } else {
                    VStack(spacing: 0) {
                        ForEach(shown) { m in
                            TransferRow(move: m)
                            if m.id != shown.last?.id { Rectangle().fill(Theme.hairline).frame(height: 1) }
                        }
                    }
                    .card(padding: 12, tint: Theme.brand.opacity(0.5))
                }
            }
            .padding(.horizontal, 12).padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.immediately)
        .background(Theme.base.ignoresSafeArea())
        .task { await store.load() }
        .preferredColorScheme(.dark)
        .fontDesign(.rounded)
    }
}

struct TransferRow: View {
    let move: TransferMove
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
                    Text([move.position, move.date?.formatted(.dateTime.day().month(.abbreviated).locale(L.language.locale))].compactMap { $0 }.joined(separator: " · "))
                        .font(.rounded(13, .semibold)).foregroundStyle(Theme.secondary)
                }
                Spacer(minLength: 6)
                Text(move.feeText).font(.rounded(16, .heavy)).monospacedDigit()
                    .foregroundStyle(move.loan ? Color(red: 0.55, green: 0.7, blue: 1) : move.feeKind == "free transfer" ? Theme.secondary : Theme.gold)
                    .padding(.horizontal, 10).frame(height: 30)
                    .background(Capsule().fill(Color.white.opacity(0.07)))
            }
            HStack(spacing: 8) {
                club(move.fromId, move.fromName)
                Image(systemName: "arrow.right").font(.system(size: 13, weight: .heavy)).foregroundStyle(Theme.brand)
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
            Text(name).font(.rounded(14, .bold)).lineLimit(1).minimumScaleFactor(0.75)
        }
        .padding(.horizontal, 8).frame(height: 32)
        .background(Capsule().fill(Color.white.opacity(0.06)))
    }
}
