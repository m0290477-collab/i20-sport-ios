import SwiftUI

// MARK: - Build 34: a football player's individual awards on his page
//
// Shown only when the sources list at least one award for him (by ESPN id, else by a name that is one player only).
// One row per award: the real trophy photo (or the neutral placeholder), the award, how many times, and the years.

struct PlayerAwardsCard: View {
    let espn: String?
    let name: String
    @State private var wins: [AwardWin] = []

    private var rows: [AwardGroup] {
        var order: [String] = [], by: [String: [AwardWin]] = [:], meta: [String: AwardMeta] = [:]
        for w in wins {
            if by[w.award.id] == nil { order.append(w.award.id); meta[w.award.id] = w.award }
            by[w.award.id, default: []].append(w)
        }
        return order.compactMap { id in meta[id].map { AwardGroup(award: $0, wins: by[id] ?? []) } }
            .sorted { AwardsStore.shared.rank($0.award.id) < AwardsStore.shared.rank($1.award.id) }   // owner: prestige order
    }

    var body: some View {
        Group {
            if !wins.isEmpty {
                VStack(alignment: .leading, spacing: 10.5) {
                    HStack(alignment: .firstTextBaseline, spacing: 9) {
                        Text(L.s("Individual awards")).font(.serif(20, .bold)).foregroundStyle(AwardsLook.foil)
                        Spacer(minLength: 6)
                        Text(L.f("%d awards", wins.count)).font(.num(13, .semibold)).foregroundStyle(DS.mist)
                    }
                    VStack(spacing: 0) {
                        ForEach(Array(rows.enumerated()), id: \.element.id) { i, g in
                            if i > 0 { Rectangle().fill(DS.separator).frame(height: 1).padding(.leading, 60) }
                            PlayerAwardRow(group: g)
                        }
                    }
                }
                .padding(14.5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .glassCard(radius: 23.5)
                .overlay(RoundedRectangle(cornerRadius: 23.5, style: .continuous).strokeBorder(AwardsLook.gold.opacity(0.3), lineWidth: 1))
                .transition(.opacity)
            }
        }
        .task(id: (espn ?? "") + "|" + name) {
            let w = await AwardsStore.shared.awards(espn: espn, name: name)
            withAnimation(DS.Motion.move) { wins = w }
        }
    }
}

struct PlayerAwardRow: View {
    let group: AwardGroup
    var body: some View {
        HStack(spacing: 11) {
            TrophyPhoto(url: group.award.trophy, side: 46, radius: 11)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(group.award.title).font(.serif(15, .semibold)).foregroundStyle(DS.pearl).lineLimit(2)
                    if group.wins.count > 1 {
                        Text("×\(group.wins.count)").font(.num(13, .bold)).foregroundStyle(AwardsLook.gold)
                    }
                }
                Text(group.wins.map(\.when).joined(separator: " · "))
                    .font(.num(12, .medium)).foregroundStyle(DS.mist).lineLimit(3)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 8)
    }
}
