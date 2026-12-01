import SwiftUI

// MARK: - Build 30: the head coach on a club's own page
//
// Owner rule: every club, player, coach and referee shown opens its own page by source id; rows without an id are
// plain text. On a football club's page the coach comes from our relay's club record (/pp/team?id=<free-data team
// id>, the same id space as the coach page), so the row opens the coach page by that id. No id → plain text. When the
// relay has no coach for the club the row is simply not shown (the stale coach in the scoreboard's roster data is
// never used).

@MainActor enum TeamCoachStore {
    struct Coach: Hashable { let id: String?; let name: String }
    /// free-data team id → coach (nil = asked, none)
    static var cache: [String: Coach?] = [:]
    private static var inflight: [String: Task<Coach?, Never>] = [:]

    static func coach(teamId: String) async -> Coach? {
        if let c = cache[teamId] { return c }
        if let t = inflight[teamId] { return await t.value }
        let t = Task { @MainActor () -> Coach? in
            guard let j = await PP.get("pp/team", ["id": teamId]) else { return nil }
            let n = (j["coach"]["name"].string ?? "").trimmingCharacters(in: .whitespaces)
            guard !n.isEmpty else { return nil }
            let id = j["coach"]["id"].string.flatMap { $0.isEmpty ? nil : $0 }
            return Coach(id: id, name: n)
        }
        inflight[teamId] = t
        let c = await t.value
        inflight[teamId] = nil
        cache[teamId] = .some(c)
        return c
    }
}

/// One coach row: opens the coach page by source id, plain text without one.
struct TeamCoachRow: View {
    let coach: TeamCoachStore.Coach
    let teamName: String
    let teamLogo: URL?
    let colorHex: String?

    var body: some View {
        if let id = coach.id, !id.isEmpty, id.allSatisfy(\.isNumber) {
            NavigationLink(value: InfoRef.coach(MCCoach(id: id, name: coach.name, age: nil, country: nil), team: teamName, teamLogo: teamLogo, colorHex: colorHex)) {
                row(photo: URL(string: "https://images.fotmob.com/image_resources/playerimages/\(id).png"), chevron: true)
            }
            .buttonStyle(PressableRowStyle())
        } else {
            row(photo: nil, chevron: false)
        }
    }

    private func row(photo: URL?, chevron: Bool) -> some View {
        HStack(spacing: 10.5) {
            PPFace(urls: [photo].compactMap { $0 }, name: coach.name, size: 36)
            VStack(alignment: .leading, spacing: 1) {
                Text(L.s("Head coach")).font(.rounded(12, .semibold)).foregroundStyle(Theme.tertiary)
                Text(coach.name).font(.rounded(16, .bold)).lineLimit(1)
            }
            Spacer()
            if chevron {
                Image(systemName: L.isRTL ? "chevron.left" : "chevron.right").font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.tertiary)
            }
        }
        .contentShape(Rectangle())
        .card()
        .accessibilityElement(children: .combine)
    }
}
