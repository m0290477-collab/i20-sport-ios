import SwiftUI

/// b37 (owner IMG_9167: Match info uneven, tall empty tiles, wrong surface on an NBA game, no venue name): one Match
/// info card for every sport. A short venue photo (16:7) with the venue name + city over a gradient at the bottom
/// (or a plain venue line when there is no photo), then small chips (icon · label · value) for only the fields the
/// source gives — no grid, no empty slots — then the officials as a list, role on the right. The soccer match-centre
/// card and the ESPN game-info card both feed this.
struct InfoChip: Identifiable {
    var id: String { label }
    let icon: String
    let label: String
    let value: String
}

struct InfoOfficial: Identifiable {
    var id: String { (role ?? "") + "|" + name }
    let name: String
    let role: String?
    /// Opens the referee page (only when the source gave the referee's own record).
    var link: InfoRef? = nil
}

struct MatchInfoV3: View {
    var photo: URL? = nil
    var venue: String? = nil
    var city: String? = nil
    var venueLink: InfoRef? = nil
    let chips: [InfoChip]
    var officialsTitle: String = L.s("Officials")
    var officials: [InfoOfficial] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 10.5) {
            V2CardHeader(symbol: "info.circle.fill", tint: Theme.secondary, title: L.s("Match info"))
            venueBlock
            if !chips.isEmpty {
                FlowRow(spacing: 6) {
                    ForEach(chips) { chip($0) }
                }
            }
            if !officials.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    Text(officialsTitle).font(.rounded(12, .heavy)).foregroundStyle(Theme.tertiary).textCase(.uppercase)
                        .padding(.bottom, 4)
                    ForEach(officials) { o in
                        if let l = o.link {
                            NavigationLink(value: l) { officialRow(o, linked: true).contentShape(Rectangle()) }.buttonStyle(PressableRowStyle())
                        } else { officialRow(o, linked: false) }
                    }
                }
                .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    @ViewBuilder private var venueBlock: some View {
        let name = venue?.trimmingCharacters(in: .whitespaces) ?? ""
        let place = city?.trimmingCharacters(in: .whitespaces) ?? ""
        if let photo {
            Color.white.opacity(0.06)
                .aspectRatio(16.0 / 7.0, contentMode: .fit)
                .frame(maxWidth: .infinity)
                .overlay { CachedImage(urls: [photo], contentMode: .fill) { Color.white.opacity(0.06) } }
                .overlay(alignment: .bottomLeading) {
                    if !name.isEmpty || !place.isEmpty {
                        ZStack(alignment: .bottomLeading) {
                            LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .top, endPoint: .bottom)
                            VStack(alignment: .leading, spacing: 0) {
                                if !name.isEmpty { Text(name).font(.rounded(15, .heavy)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.75) }
                                if !place.isEmpty { Text(place).font(.rounded(12, .semibold)).foregroundStyle(.white.opacity(0.78)).lineLimit(1) }
                            }
                            .padding(.horizontal, 10.5).padding(.bottom, 8)
                        }
                        .frame(height: 64)
                        .frame(maxWidth: .infinity, alignment: .bottomLeading)
                        .allowsHitTesting(false)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 14.5, style: .continuous))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel([name, place].filter { !$0.isEmpty }.joined(separator: ", "))
        } else if !name.isEmpty {
            let line = HStack(spacing: 8) {
                I20Icon("mappin.and.ellipse", size: 13, weight: .bold).foregroundStyle(DS.mint)
                    .frame(width: 27, height: 27).background(Circle().fill(DS.mint.opacity(0.16)))
                VStack(alignment: .leading, spacing: 0) {
                    Text(name).font(.rounded(15, .bold)).foregroundStyle(DS.pearl).lineLimit(1).minimumScaleFactor(0.8)
                    if !place.isEmpty { Text(place).font(.rounded(12, .medium)).foregroundStyle(Theme.secondary).lineLimit(1) }
                }
                Spacer(minLength: 0)
                if venueLink != nil { I20Icon("chevron.right", size: 11, weight: .bold).foregroundStyle(Theme.tertiary).flipsForRightToLeftLayoutDirection(true) }
            }
            if let v = venueLink {
                NavigationLink(value: v) { line.contentShape(Rectangle()) }.buttonStyle(PressableRowStyle())
            } else { line }
        }
    }

    private func chip(_ c: InfoChip) -> some View {
        HStack(spacing: 5) {
            I20Icon(c.icon, size: 11, weight: .bold).foregroundStyle(Theme.secondary)
            Text(c.label).font(.rounded(12, .semibold)).foregroundStyle(Theme.tertiary).lineLimit(1)
            Text(c.value).font(.rounded(13, .bold)).foregroundStyle(DS.pearl).lineLimit(1).monospacedDigit()
        }
        .padding(.horizontal, 9.5).frame(height: 29)
        .frame(maxWidth: 330)
        .fixedSize(horizontal: false, vertical: true)
        .background(Capsule().fill(Color.white.opacity(0.07)))
        .accessibilityElement(children: .combine)
    }

    private func officialRow(_ o: InfoOfficial, linked: Bool) -> some View {
        HStack(spacing: 8) {
            Text(o.name).font(.rounded(14.5, .bold)).foregroundStyle(DS.pearl).lineLimit(1).minimumScaleFactor(0.8)
            if linked { I20Icon("chevron.right", size: 10, weight: .bold).foregroundStyle(Theme.tertiary).flipsForRightToLeftLayoutDirection(true) }
            Spacer(minLength: 6)
            if let r = o.role, !r.isEmpty { Text(r).font(.rounded(12, .medium)).foregroundStyle(Theme.tertiary).lineLimit(1) }
        }
        .frame(minHeight: 32)
    }
}
