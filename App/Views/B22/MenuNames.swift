import SwiftUI

// MARK: - Build 22 short menu names (owner IMG_9016, 15:24)
//
// Every league gets a short name for tight places (the Home menu rows, the header pill). The full name is always
// tried first; the short one is only the fallback when the full one does not fit the fixed row / pill width. The
// Customize screen keeps the full names. Leagues without an entry fall back to the ESPN abbreviation (`shortEn`)
// in English and to the full Arabic name (then the label truncates with an ellipsis).

extension LeagueDef {
    /// (English, Arabic) short names for names that run long in a menu row.
    static let menuShort: [String: (String, String)] = [
        "soccer/afc.champions": ("AFC Champions", "أبطال آسيا للنخبة"),
        "soccer/afc.cup": ("AFC Champions 2", "أبطال آسيا 2"),
        "basketball/mens-college-basketball": ("NCAA Basketball", "سلة الجامعات"),
        "basketball/womens-college-basketball": ("NCAA W Basketball", "سلة الجامعات (س)"),
        "basketball/fiba": ("FIBA World Cup", "مونديال السلة"),
        "basketball/nbl": ("NBL", "السلة الأسترالية"),
        "basketball/nba": ("NBA", "NBA"),
        "basketball/wnba": ("WNBA", "WNBA"),
        "football/nfl": ("NFL", "NFL"),
        "football/ufl": ("UFL", "UFL"),
        "football/college-football": ("College Football", "الكرة الجامعية"),
        "soccer/fm.519": ("Egyptian League", "الدوري المصري"),
        "soccer/fm.529": ("Kuwait League", "الدوري الكويتي"),
        "soccer/fm.516": ("Algerian Ligue 1", "الدوري الجزائري"),
        "soccer/fm.544": ("Tunisian Ligue 1", "الدوري التونسي"),
        "soccer/fm.530": ("Botola Pro", "البطولة المغربية"),
        "soccer/fm.538": ("UAE Pro League", "دوري أدنوك"),
        "soccer/ksa.kings.cup": ("King's Cup", "كأس الملك"),
        "soccer/caf.champions": ("CAF Champions", "أبطال أفريقيا"),
        "soccer/caf.nations": ("AFCON", "أمم أفريقيا"),
        "soccer/fifa.worldq.afc": ("WC Qualifiers Asia", "تصفيات آسيا"),
        "soccer/fifa.worldq.uefa": ("WC Qualifiers Europe", "تصفيات أوروبا"),
        "soccer/uefa.europa.conf": ("Conference League", "دوري المؤتمر"),
        "soccer/uefa.nations": ("Nations League", "دوري الأمم"),
        "soccer/uefa.super_cup": ("UEFA Super Cup", "السوبر الأوروبي"),
        "soccer/fifa.friendly": ("Friendlies", "مباريات ودية"),
        "soccer/eng.2": ("Championship", "البطولة الإنجليزية"),
        "soccer/eng.3": ("League One", "الدرجة الأولى الإنجليزية"),
        "soccer/eng.fa": ("FA Cup", "كأس الاتحاد"),
        "soccer/eng.league_cup": ("Carabao Cup", "كأس الرابطة"),
        "soccer/esp.2": ("LaLiga 2", "الإسباني الثاني"),
        "soccer/ita.2": ("Serie B", "الإيطالي الثاني"),
        "soccer/ger.2": ("2. Bundesliga", "الألماني الثاني"),
        "soccer/fra.2": ("Ligue 2", "الفرنسي الثاني"),
        "soccer/rus.1": ("Russian League", "الدوري الروسي"),
        "soccer/uefa.wchampions": ("Women's UCL", "أبطال أوروبا (س)"),
        "soccer/eng.w.1": ("WSL", "الإنجليزي للسيدات"),
        "soccer/conmebol.sudamericana": ("Sudamericana", "سود أمريكانا"),
        "soccer/concacaf.champions": ("Concacaf Champions", "أبطال كونكاكاف"),
        "soccer/usa.nwsl": ("NWSL", "NWSL"),
        "soccer/usa.open": ("U.S. Open Cup", "كأس أمريكا المفتوحة"),
        "soccer/mex.2": ("Expansión MX", "التوسع المكسيكي"),
        "soccer/rsa.1": ("South African PSL", "الدوري الجنوب أفريقي"),
        "soccer/fifa.wwc": ("Women's World Cup", "مونديال السيدات"),
        "soccer/sco.1": ("Scottish Prem", "الدوري الاسكتلندي"),
        "racing/nascar-secondary": ("NASCAR Xfinity", "ناسكار إكسفينيتي"),
        "golf/lpga": ("LPGA Tour", "LPGA"),
        "mma/pfl": ("PFL", "PFL"),
        "cricket/21284": ("Women's Big Bash", "بيغ باش للسيدات"),
        "cricket/20921": ("ILT20", "ILT20"),
        "cricket/8044": ("Big Bash", "بيغ باش"),
        "rugby/244293": ("Rugby Championship", "بطولة الرغبي"),
        "rugby/267979": ("Premiership Rugby", "رغبي إنجلترا"),
        "rugby/270557": ("United Rugby", "الرغبي المتحدة"),
        "rugby/289234": ("Rugby Tests", "الرغبي الدولية"),
        "rugby-league/3": ("NRL", "NRL"),
        "australian-football/afl": ("AFL", "AFL"),
        "lacrosse/pll": ("Premier Lacrosse", "اللاكروس الممتاز"),
        "lacrosse/nll": ("NLL", "NLL"),
        "volleyball/mens-college-volleyball": ("NCAA Volleyball", "طائرة الجامعات"),
        "volleyball/womens-college-volleyball": ("NCAA W Volleyball", "طائرة الجامعات (س)"),
    ]

    /// Build 24 (owner): the header pill's own short names for the big competitions; others use the menu short name.
    static let pillShort: [String: (String, String)] = [
        "soccer/eng.1": ("PL", "الإنجليزي"), "soccer/esp.1": ("LaLiga", "الليغا"), "soccer/uefa.champions": ("UCL", "الأبطال"),
        "soccer/ita.1": ("Serie A", "الإيطالي"), "soccer/ger.1": ("Bundesliga", "البوندسليغا"), "soccer/fra.1": ("Ligue 1", "الفرنسي"),
        "soccer/uefa.europa": ("UEL", "الدوري الأوروبي"), "soccer/uefa.europa.conf": ("UECL", "دوري المؤتمر"),
        "soccer/usa.1": ("MLS", "MLS"), "soccer/ksa.1": ("Saudi Pro", "الدوري السعودي"), "soccer/eng.2": ("Championship", "التشامبيونشيب"),
        "soccer/fifa.world": ("World Cup", "كأس العالم"), "soccer/afc.champions": ("ACL Elite", "أبطال آسيا"),
        "soccer/conmebol.libertadores": ("Libertadores", "ليبرتادوريس"), "soccer/ned.1": ("Eredivisie", "الهولندي"), "soccer/por.1": ("Liga Portugal", "البرتغالي"),
    ]
    func pillName(_ lang: AppLanguage) -> String {
        if let m = Self.pillShort[key] { return lang == .arabic ? m.1 : m.0 }
        return menuName(lang)
    }

    /// The short name for a menu row or the pill (fallback when the full name does not fit).
    func menuName(_ lang: AppLanguage) -> String {
        if let m = Self.menuShort[key] { return lang == .arabic ? m.1 : m.0 }
        if lang == .arabic { return nameAr }
        // ESPN abbreviation fallback ("Saudi Pro League" -> "SPL"); keep the full name when it is already short.
        return nameEn.count <= 14 ? nameEn : shortEn
    }
}

/// One line of text: the full name when it fits the width it is given, else the short name, which scales down to
/// 80 % and then ends in an ellipsis. The width is the caller's (fixed); nothing here sizes the container.
struct FitName: View {
    let full: String
    let short: String
    var font: Font = .system(size: TypeScale.snap(17), weight: .semibold)
    var body: some View {
        ViewThatFits(in: .horizontal) {
            Text(full).font(font).lineLimit(1).fixedSize(horizontal: true, vertical: false)
            Text(short == full ? full : short).font(font).lineLimit(1).minimumScaleFactor(0.8).truncationMode(.tail)
        }
    }
}

/// Header pill sizing (owner IMG_9012): the pill hugs its label and grows / shrinks with it; it is only capped (and
/// the label truncates) past `cap`. A plain `.frame(maxWidth:)` would stretch the pill to its cap, so this layout
/// proposes the child's own ideal width clamped to the cap.
struct HugCapLayout: Layout {
    let cap: CGFloat
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let v = subviews.first else { return .zero }
        let ideal = v.sizeThatFits(.unspecified)
        let w = min(ideal.width, cap, proposal.width ?? .infinity)
        // The child may answer narrower than offered (the short name won): hug that, never the cap.
        let s = v.sizeThatFits(ProposedViewSize(width: w, height: proposal.height))
        return CGSize(width: min(w, s.width), height: max(s.height, ideal.height))
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: bounds.height))
    }
}

/// Build 22 top bar of the Home menu (approved mock v4): one glass capsule with six monochrome white SF Symbols,
/// evenly spaced, 44-pt tap targets, no colours / glow / labels. VoiceOver reads each name; a long press shows it.
struct MenuIconBar: View {
    struct Item: Identifiable {
        let id: String
        let symbol: String
        let label: String
        let selected: Bool
        let action: () -> Void
    }
    let items: [Item]
    @State private var tip: String?
    @State private var tipTask: Task<Void, Never>?

    var body: some View {
        HStack(spacing: 0) {
            ForEach(items) { it in
                Image(systemName: it.symbol)
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .frame(minWidth: 44)
                    .contentShape(Rectangle())
                    .gesture(
                        LongPressGesture(minimumDuration: 0.45)
                            .onEnded { _ in show(it.label) }
                            .exclusively(before: TapGesture().onEnded { it.action() })
                    )
                    .accessibilityElement()
                    .accessibilityLabel(it.label)
                    .accessibilityAddTraits(it.selected ? [.isButton, .isSelected] : .isButton)
                    .accessibilityAction { it.action() }
            }
        }
        .padding(.horizontal, 6)
        .frame(height: 52)
        .background(Capsule(style: .continuous).fill(Color.white.opacity(0.10)))
        .overlay(Capsule(style: .continuous).strokeBorder(Color.white.opacity(0.14), lineWidth: 0.75).allowsHitTesting(false))
        .overlay(alignment: .bottom) {
            if let tip {
                Text(tip).font(.system(size: TypeScale.snap(13), weight: .semibold)).foregroundStyle(.white)
                    .lineLimit(1)
                    .padding(.horizontal, 10).frame(height: 26)
                    .background(Capsule().fill(Color.black.opacity(0.55)))
                    .offset(y: 30)
                    .transition(.opacity)
                    .allowsHitTesting(false)
            }
        }
        .zIndex(2)
    }

    private func show(_ label: String) {
        tipTask?.cancel()
        withAnimation(.easeOut(duration: 0.15)) { tip = label }
        tipTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.4))
            if !Task.isCancelled { withAnimation(.easeOut(duration: 0.2)) { tip = nil } }
        }
    }
}
