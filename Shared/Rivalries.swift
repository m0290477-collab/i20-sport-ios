import Foundation
import SwiftUI

// MARK: - Build 20 (owner 11:23): Clásico / derby gold treatment
//
// A curated list of the great rivalries across sports, each with its own name in English and Arabic. A match
// between the two clubs gets the champagne treatment everywhere (Home row, game header, Live Activity); every
// other match is unchanged. Matching is by team name (either order), so it works for any feed.

public struct Rivalry: Hashable, Sendable {
    public let en: String
    public let ar: String
    let a: [String]
    let b: [String]
    let sport: String

    public var name: String { L.isArabic ? ar : en }

    /// Champagne palette (tasteful gold).
    public static let gold = Color(red: 0.914, green: 0.812, blue: 0.584)       // E9CF95
    public static let goldDeep = Color(red: 0.72, green: 0.58, blue: 0.33)
    public static let goldLight = Color(red: 0.98, green: 0.92, blue: 0.76)

    static let all: [Rivalry] = [
        // Football
        .init(en: "El Clásico", ar: "الكلاسيكو", a: ["real madrid"], b: ["barcelona"], sport: "soccer"),
        .init(en: "Madrid Derby", ar: "ديربي مدريد", a: ["real madrid"], b: ["atletico", "atlético"], sport: "soccer"),
        .init(en: "Seville Derby", ar: "ديربي إشبيلية", a: ["sevilla"], b: ["real betis", "betis"], sport: "soccer"),
        .init(en: "Basque Derby", ar: "ديربي الباسك", a: ["athletic club", "athletic bilbao"], b: ["real sociedad"], sport: "soccer"),
        .init(en: "Manchester Derby", ar: "ديربي مانشستر", a: ["manchester united", "man united", "man utd"], b: ["manchester city", "man city"], sport: "soccer"),
        .init(en: "North London Derby", ar: "ديربي شمال لندن", a: ["arsenal"], b: ["tottenham"], sport: "soccer"),
        .init(en: "Merseyside Derby", ar: "ديربي ميرسيسايد", a: ["liverpool"], b: ["everton"], sport: "soccer"),
        .init(en: "North West Derby", ar: "ديربي الشمال الغربي", a: ["liverpool"], b: ["manchester united", "man united", "man utd"], sport: "soccer"),
        .init(en: "Der Klassiker", ar: "الكلاسيكو الألماني", a: ["bayern"], b: ["dortmund"], sport: "soccer"),
        .init(en: "Revierderby", ar: "ديربي الرور", a: ["dortmund"], b: ["schalke"], sport: "soccer"),
        .init(en: "Derby d'Italia", ar: "ديربي إيطاليا", a: ["inter", "internazionale"], b: ["juventus"], sport: "soccer"),
        .init(en: "Derby della Madonnina", ar: "ديربي ميلانو", a: ["inter", "internazionale", "inter milan"], b: ["ac milan"], sport: "soccer"),
        .init(en: "Derby della Capitale", ar: "ديربي روما", a: ["roma"], b: ["lazio"], sport: "soccer"),
        .init(en: "Derby della Mole", ar: "ديربي تورينو", a: ["juventus"], b: ["torino"], sport: "soccer"),
        .init(en: "Le Classique", ar: "الكلاسيكو الفرنسي", a: ["paris saint-germain", "psg", "paris sg"], b: ["marseille"], sport: "soccer"),
        .init(en: "De Klassieker", ar: "الكلاسيكو الهولندي", a: ["ajax"], b: ["feyenoord"], sport: "soccer"),
        .init(en: "O Clássico", ar: "الكلاسيكو البرتغالي", a: ["benfica"], b: ["porto"], sport: "soccer"),
        .init(en: "Lisbon Derby", ar: "ديربي لشبونة", a: ["benfica"], b: ["sporting"], sport: "soccer"),
        .init(en: "Old Firm", ar: "الأولد فيرم", a: ["celtic"], b: ["rangers"], sport: "soccer"),
        .init(en: "Superclásico", ar: "السوبر كلاسيكو", a: ["boca juniors"], b: ["river plate"], sport: "soccer"),
        .init(en: "Intercontinental Derby", ar: "ديربي إسطنبول", a: ["galatasaray"], b: ["fenerbahce", "fenerbahçe"], sport: "soccer"),
        .init(en: "Riyadh Derby", ar: "ديربي الرياض", a: ["al hilal", "al-hilal"], b: ["al nassr", "al-nassr"], sport: "soccer"),
        .init(en: "Cairo Derby", ar: "ديربي القاهرة", a: ["al ahly"], b: ["zamalek"], sport: "soccer"),
        .init(en: "El Tráfico", ar: "ديربي لوس أنجلوس", a: ["la galaxy", "los angeles galaxy"], b: ["lafc", "los angeles fc"], sport: "soccer"),
        // Basketball
        .init(en: "Lakers–Celtics", ar: "ليكرز وسلتكس", a: ["lakers"], b: ["celtics"], sport: "basketball"),
        .init(en: "Bulls–Pistons", ar: "بولز وبيستونز", a: ["bulls"], b: ["pistons"], sport: "basketball"),
        .init(en: "Knicks–Celtics", ar: "نيكس وسلتكس", a: ["knicks"], b: ["celtics"], sport: "basketball"),
        .init(en: "Battle of LA", ar: "معركة لوس أنجلوس", a: ["lakers"], b: ["clippers"], sport: "basketball"),
        // American football
        .init(en: "Bears–Packers", ar: "بيرز وباكرز", a: ["bears"], b: ["packers"], sport: "football"),
        .init(en: "Cowboys–Eagles", ar: "كاوبويز وإيغلز", a: ["cowboys"], b: ["eagles"], sport: "football"),
        .init(en: "Steelers–Ravens", ar: "ستيلرز ورايفنز", a: ["steelers"], b: ["ravens"], sport: "football"),
        .init(en: "Chiefs–Raiders", ar: "تشيفس ورايدرز", a: ["chiefs"], b: ["raiders"], sport: "football"),
        // Baseball
        .init(en: "Yankees–Red Sox", ar: "يانكيز وريد سوكس", a: ["yankees"], b: ["red sox"], sport: "baseball"),
        .init(en: "Dodgers–Giants", ar: "دودجرز وجاينتس", a: ["dodgers"], b: ["giants"], sport: "baseball"),
        .init(en: "Cubs–Cardinals", ar: "كابز وكاردينالز", a: ["cubs"], b: ["cardinals"], sport: "baseball"),
        // Hockey
        .init(en: "Canadiens–Maple Leafs", ar: "كنديانز وميبل ليفز", a: ["canadiens"], b: ["maple leafs"], sport: "hockey"),
        .init(en: "Battle of Alberta", ar: "معركة ألبرتا", a: ["oilers"], b: ["flames"], sport: "hockey"),
        .init(en: "Bruins–Canadiens", ar: "بروينز وكنديانز", a: ["bruins"], b: ["canadiens"], sport: "hockey"),
        .init(en: "Rangers–Islanders", ar: "رينجرز وآيلاندرز", a: ["new york rangers"], b: ["islanders"], sport: "hockey"),
    ]

    private static func norm(_ s: String) -> String {
        s.lowercased().folding(options: [.diacriticInsensitive], locale: nil)
    }

    private static func hit(_ name: String, _ keys: [String]) -> Bool {
        let n = " " + norm(name) + " "
        return keys.contains { k in
            let kk = norm(k)
            // Whole-word match ("inter" must not match "internacional" unless listed; "milan" not "inter milan").
            return n.contains(" " + kk + " ")
        }
    }

    /// The rivalry between two team names, if any. `sport` is the league key's sport ("soccer", "basketball" …).
    public static func find(_ x: String, _ y: String, sport: String) -> Rivalry? {
        guard !x.isEmpty, !y.isEmpty else { return nil }
        for r in all where r.sport == sport {
            // "milan" alone must not be the Inter side of the Madonnina.
            if (hit(x, r.a) && hit(y, r.b) && !hit(x, r.b)) || (hit(y, r.a) && hit(x, r.b) && !hit(y, r.b)) { return r }
        }
        return nil
    }

    public static func of(_ g: Game) -> Rivalry? {
        guard g.competitors.count == 2 else { return nil }
        let sport = String(g.leagueKey.split(separator: "/").first ?? "")
        return find(g.competitors[0].name, g.competitors[1].name, sport: sport)
    }
}

extension View {
    /// Champagne keyline + soft sheen for a rivalry; nothing for any other match.
    @ViewBuilder func rivalryGold(_ r: Rivalry?, radius: CGFloat, shimmer: Bool = true) -> some View {
        if let r {
            self.overlay {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(LinearGradient(colors: [Rivalry.goldLight.opacity(0.9), Rivalry.gold.opacity(0.55), Rivalry.goldDeep.opacity(0.8)],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .background {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(LinearGradient(colors: [Rivalry.gold.opacity(0.16), Rivalry.goldDeep.opacity(0.05)], startPoint: .top, endPoint: .bottom))
            }
            .overlay { if shimmer { GoldShimmer(radius: radius) } }
            .accessibilityLabel(r.name)
        } else {
            self
        }
    }
}

/// One slow champagne glint across the card (every few seconds; none with Reduce Motion).
struct GoldShimmer: View {
    let radius: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var x: CGFloat = -1
    var body: some View {
        if reduceMotion { EmptyView() } else {
            GeometryReader { g in
                LinearGradient(colors: [.clear, Rivalry.goldLight.opacity(0.22), .clear], startPoint: .leading, endPoint: .trailing)
                    .frame(width: g.size.width * 0.35)
                    .rotationEffect(.degrees(18))
                    .offset(x: x * g.size.width * 1.4)
            }
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .allowsHitTesting(false)
            .onAppear {
                withAnimation(.easeInOut(duration: 2.4).delay(0.6).repeatForever(autoreverses: false).delay(3)) { x = 1 }
            }
        }
    }
}

/// "EL CLÁSICO" chip in champagne.
struct RivalryChip: View {
    let rivalry: Rivalry
    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "crown.fill").font(.system(size: 7, weight: .bold))
            Text(rivalry.name).font(.system(size: 8.5, weight: .heavy)).tracking(L.isArabic ? 0 : 0.6)
                .textCase(L.isArabic ? nil : .uppercase).lineLimit(1)
        }
        .foregroundStyle(Color(red: 0.16, green: 0.12, blue: 0.05))
        .padding(.horizontal, 6).frame(height: 14)
        .background(Capsule().fill(LinearGradient(colors: [Rivalry.goldLight, Rivalry.gold, Rivalry.goldDeep], startPoint: .top, endPoint: .bottom)))
    }
}
