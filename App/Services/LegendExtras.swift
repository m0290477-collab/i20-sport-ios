import Foundation

/// Editorial extras for legends: widely documented nicknames, positions, signature moments (year + one
/// line) and rivalry context. Only facts that are well established; anything not listed stays hidden.
enum LegendExtras {
    struct Moment: Hashable { let year: Int; let en: String; let ar: String; var t: [String: String]? = nil; var text: String { L.tx(en, ar, t) } }

    static let epithet: [String: (en: String, ar: String)] = [
        "messi": ("La Pulga", "البرغوث"), "ronaldo": ("CR7", "CR7"), "pele": ("O Rei", "الملك"),
        "maradona": ("El Pibe de Oro", "الفتى الذهبي"), "jordan": ("His Airness", "صاحب السمو الطائر"),
        "lebron": ("King James", "الملك جيمس"), "kareem": ("Cap", "كاب"), "brady": ("TB12", "TB12"),
        "manning": ("The Sheriff", "الشريف"), "gretzky": ("The Great One", "العظيم"), "ovechkin": ("The Great Eight", "الثمانية العظيم"),
        "ruth": ("The Bambino", "البامبينو"), "ohtani": ("Shotime", "شوتايم"), "jones": ("Bones", "بونز"), "silva": ("The Spider", "العنكبوت"),
        "khabib": ("The Eagle", "النسر"), "ali": ("The Greatest", "الأعظم"), "tyson": ("Iron Mike", "مايك الحديدي"),
        "mayweather": ("Money", "ماني"), "schumacher": ("Schumi", "شومي"), "djokovic": ("Nole", "نولي"), "nadal": ("King of Clay", "ملك الملاعب الترابية"),
        "nicklaus": ("The Golden Bear", "الدب الذهبي"), "zidane": ("Zizou", "زيزو"), "r9": ("O Fenômeno", "الظاهرة"),
        "kobe": ("Black Mamba", "المامبا السوداء"), "curry": ("Chef Curry", "الشيف كاري"), "pacquiao": ("PacMan", "باك مان"),
        "usyk": ("The Cat", "القط"), "senna": ("Magic", "السحر"), "prost": ("The Professor", "البروفيسور"),
        "bolt": ("Lightning Bolt", "البرق"), "lewis": ("King Carl", "الملك كارل"), "phelps": ("The Baltimore Bullet", "رصاصة بالتيمور"),
        "tendulkar": ("The Little Master", "المعلّم الصغير"),
    ]

    static let position: [String: (en: String, ar: String)] = [
        "messi": ("Forward", "مهاجم"), "ronaldo": ("Forward", "مهاجم"), "pele": ("Forward", "مهاجم"), "maradona": ("Attacking midfielder", "صانع ألعاب"),
        "zidane": ("Attacking midfielder", "صانع ألعاب"), "cruyff": ("Forward", "مهاجم"), "r9": ("Striker", "رأس حربة"),
        "jordan": ("Shooting guard", "مدافع مسدّد"), "kobe": ("Shooting guard", "مدافع مسدّد"), "lebron": ("Forward", "جناح"),
        "kareem": ("Center", "لاعب ارتكاز"), "curry": ("Point guard", "صانع ألعاب"), "brady": ("Quarterback", "ظهير رباعي"),
        "manning": ("Quarterback", "ظهير رباعي"), "mahomes": ("Quarterback", "ظهير رباعي"), "rice": ("Wide receiver", "مستقبل"),
        "gretzky": ("Center", "لاعب وسط"), "ovechkin": ("Left wing", "جناح أيسر"), "ruth": ("Outfielder · Pitcher", "لاعب ميدان · رامٍ"),
        "ohtani": ("Two-way player", "ضارب ورامٍ"),
    ]

    static let moments: [String: [Moment]] = [
        "messi": [
            .init(year: 2005, en: "First league goal for Barcelona, aged 17", ar: "أول هدف في الدوري مع برشلونة بعمر 17"),
            .init(year: 2012, en: "91 goals in a calendar year, a world record", ar: "91 هدفاً في سنة واحدة، رقم قياسي عالمي"),
            .init(year: 2015, en: "Second treble with Barcelona", ar: "الثلاثية الثانية مع برشلونة"),
            .init(year: 2021, en: "Copa América, his first senior title with Argentina", ar: "كوبا أمريكا، أول لقب كبير مع الأرجنتين"),
            .init(year: 2022, en: "World Cup champion in Qatar, player of the tournament", ar: "بطل كأس العالم في قطر وأفضل لاعب في البطولة"),
            .init(year: 2023, en: "Record eighth Ballon d'Or", ar: "الكرة الذهبية الثامنة، رقم قياسي"),
        ],
        "ronaldo": [
            .init(year: 2003, en: "Joins Manchester United from Sporting CP", ar: "ينتقل من سبورتينغ إلى مانشستر يونايتد"),
            .init(year: 2008, en: "Champions League and first Ballon d'Or", ar: "دوري الأبطال وأول كرة ذهبية"),
            .init(year: 2014, en: "Scores in the final as Real Madrid win their tenth European Cup", ar: "يسجّل في النهائي ويحرز ريال مدريد لقبه الأوروبي العاشر"),
            .init(year: 2016, en: "European champion with Portugal", ar: "بطل أوروبا مع البرتغال"),
            .init(year: 2017, en: "Back-to-back Champions League titles", ar: "دوري الأبطال للمرة الثانية توالياً"),
            .init(year: 2021, en: "Becomes the top scorer in men's international football", ar: "يصبح الهداف التاريخي للمنتخبات (رجال)"),
        ],
        "jordan": [
            .init(year: 1982, en: "Hits the winning shot in the NCAA final for North Carolina", ar: "يسجّل رمية الفوز في نهائي الجامعات مع نورث كارولاينا"),
            .init(year: 1984, en: "Drafted third overall by the Chicago Bulls", ar: "يختاره شيكاغو بولز ثالثاً في الدرافت"),
            .init(year: 1988, en: "MVP and Defensive Player of the Year in one season", ar: "أفضل لاعب وأفضل مدافع في موسم واحد"),
            .init(year: 1991, en: "First NBA championship", ar: "أول بطولة NBA"),
            .init(year: 1993, en: "Completes the first three-peat", ar: "يكمل الثلاثية الأولى المتتالية"),
            .init(year: 1998, en: "The game-winner in Utah seals a sixth title", ar: "رمية الفوز في يوتا تحسم اللقب السادس"),
        ],
        "gretzky": [
            .init(year: 1979, en: "Enters the NHL with the Edmonton Oilers", ar: "يدخل NHL مع إدمونتون أويلرز"),
            .init(year: 1982, en: "92 goals in one season, still the record", ar: "92 هدفاً في موسم واحد، ما زال رقماً قياسياً"),
            .init(year: 1984, en: "First Stanley Cup", ar: "أول كأس ستانلي"),
            .init(year: 1988, en: "Traded to the Los Angeles Kings", ar: "ينتقل إلى لوس أنجلوس كينغز"),
            .init(year: 1994, en: "Passes Gordie Howe as the NHL's top goalscorer", ar: "يتجاوز غوردي هاو كهدّاف NHL التاريخي"),
            .init(year: 1999, en: "Retires; No. 99 is later retired across the league", ar: "يعتزل، ثم يُحجب الرقم 99 في الدوري كله"),
        ],
        "pele": [
            .init(year: 1958, en: "World Cup winner at 17, two goals in the final", ar: "بطل العالم بعمر 17 بهدفين في النهائي"),
            .init(year: 1962, en: "Second World Cup", ar: "كأس العالم الثانية"),
            .init(year: 1969, en: "Scores his 1,000th goal at the Maracanã", ar: "يسجّل هدفه الألف في الماراكانا"),
            .init(year: 1970, en: "Third World Cup, scores in the final", ar: "كأس العالم الثالثة ويسجّل في النهائي"),
            .init(year: 1975, en: "Joins the New York Cosmos", ar: "ينضم إلى نيويورك كوزموس"),
        ],
        "maradona": [
            .init(year: 1982, en: "Joins Barcelona", ar: "ينضم إلى برشلونة"),
            .init(year: 1986, en: "World Cup champion, the solo goal against England", ar: "بطل العالم وهدفه الفردي ضد إنجلترا"),
            .init(year: 1987, en: "Napoli's first Serie A title", ar: "أول دوري إيطالي في تاريخ نابولي"),
            .init(year: 1990, en: "Second Scudetto; World Cup final with Argentina", ar: "الدوري الثاني ونهائي كأس العالم مع الأرجنتين"),
        ],
        "lebron": [
            .init(year: 2003, en: "First pick of the draft by Cleveland", ar: "الاختيار الأول في الدرافت مع كليفلاند"),
            .init(year: 2012, en: "First NBA title, with Miami", ar: "أول لقب NBA مع ميامي"),
            .init(year: 2016, en: "Leads Cleveland back from 3–1 down in the Finals", ar: "يقود كليفلاند للعودة من 3–1 في النهائي"),
            .init(year: 2020, en: "Fourth title, with the Lakers", ar: "اللقب الرابع مع ليكرز"),
            .init(year: 2023, en: "Becomes the NBA's all-time leading scorer", ar: "يصبح الهداف التاريخي لـ NBA"),
            .init(year: 2024, en: "First player to 40,000 points", ar: "أول لاعب يصل إلى 40 ألف نقطة"),
        ],
        "kobe": [
            .init(year: 1996, en: "Drafted 13th and traded to the Lakers", ar: "يُختار 13 ويُنقل إلى ليكرز"),
            .init(year: 2002, en: "Completes a three-peat with the Lakers", ar: "يكمل الثلاثية المتتالية مع ليكرز"),
            .init(year: 2006, en: "Scores 81 points against Toronto", ar: "يسجّل 81 نقطة ضد تورونتو"),
            .init(year: 2010, en: "Fifth NBA title", ar: "اللقب الخامس"),
            .init(year: 2016, en: "60 points in his final game", ar: "60 نقطة في مباراته الأخيرة"),
        ],
        "brady": [
            .init(year: 2000, en: "Drafted with the 199th pick", ar: "يُختار في المركز 199 بالدرافت"),
            .init(year: 2002, en: "First Super Bowl title", ar: "أول لقب سوبر بول"),
            .init(year: 2017, en: "Comeback from 28–3 down to win the Super Bowl", ar: "عودة من 28–3 للفوز بالسوبر بول"),
            .init(year: 2021, en: "Seventh Super Bowl, with Tampa Bay", ar: "السوبر بول السابع مع تامبا باي"),
        ],
        "ali": [
            .init(year: 1960, en: "Olympic gold in Rome", ar: "ذهبية أولمبية في روما"),
            .init(year: 1964, en: "Beats Sonny Liston for the heavyweight title", ar: "يهزم سوني ليستون ويحرز لقب الوزن الثقيل"),
            .init(year: 1974, en: "Rumble in the Jungle: beats George Foreman", ar: "معركة الأدغال: يهزم جورج فورمان"),
            .init(year: 1975, en: "Thrilla in Manila against Joe Frazier", ar: "إثارة مانيلا ضد جو فريزر"),
            .init(year: 1978, en: "Wins the heavyweight title for a third time", ar: "يحرز لقب الوزن الثقيل للمرة الثالثة"),
        ],
        "bolt": [
            .init(year: 2008, en: "100 m and 200 m world records in Beijing", ar: "رقمان عالميان في 100 و200 متر في بكين"),
            .init(year: 2009, en: "9.58 and 19.19 in Berlin, still the world records", ar: "9.58 و19.19 في برلين، ما زالا الرقمين العالميين"),
            .init(year: 2012, en: "Repeats the sprint double in London", ar: "يكرر ثنائية السرعة في لندن"),
            .init(year: 2016, en: "Third straight Olympic sprint double", ar: "ثنائية السرعة الأولمبية الثالثة توالياً"),
        ],
        "federer": [
            .init(year: 2003, en: "First Grand Slam title at Wimbledon", ar: "أول لقب كبير في ويمبلدون"),
            .init(year: 2012, en: "Seventh Wimbledon title", ar: "لقب ويمبلدون السابع"),
            .init(year: 2017, en: "Australian Open title after six months out", ar: "لقب أستراليا المفتوحة بعد غياب ستة أشهر"),
        ],
        "djokovic": [
            .init(year: 2008, en: "First Grand Slam at the Australian Open", ar: "أول لقب كبير في أستراليا المفتوحة"),
            .init(year: 2011, en: "Three Grand Slams in one season", ar: "ثلاثة ألقاب كبرى في موسم واحد"),
            .init(year: 2023, en: "24th Grand Slam title at the US Open", ar: "اللقب الكبير الرابع والعشرون في أمريكا المفتوحة"),
            .init(year: 2024, en: "Olympic gold in Paris", ar: "ذهبية أولمبية في باريس"),
        ],
        "nadal": [
            .init(year: 2005, en: "Wins Roland-Garros on his debut", ar: "يحرز رولان غاروس في أول مشاركة"),
            .init(year: 2008, en: "Beats Federer in the Wimbledon final", ar: "يهزم فيدرر في نهائي ويمبلدون"),
            .init(year: 2022, en: "14th Roland-Garros title", ar: "لقب رولان غاروس الرابع عشر"),
        ],
        "woods": [
            .init(year: 1997, en: "Wins the Masters by 12 shots for his first major", ar: "يحرز الماسترز بفارق 12 ضربة كأول لقب كبير"),
            .init(year: 2001, en: "Holds all four major titles at once", ar: "يحمل الألقاب الكبرى الأربعة في وقت واحد"),
            .init(year: 2019, en: "Fifth Masters title", ar: "لقب الماسترز الخامس"),
        ],
        "hamilton": [
            .init(year: 2008, en: "First Formula 1 world title", ar: "أول لقب عالمي في الفورمولا 1"),
            .init(year: 2020, en: "Seventh world title, equal with Schumacher", ar: "اللقب العالمي السابع، معادلاً شوماخر"),
        ],
        "schumacher": [
            .init(year: 1994, en: "First Formula 1 world title", ar: "أول لقب عالمي في الفورمولا 1"),
            .init(year: 2004, en: "Seventh world title", ar: "اللقب العالمي السابع"),
        ],
        "senna": [
            .init(year: 1988, en: "First world title with McLaren", ar: "أول لقب عالمي مع ماكلارين"),
            .init(year: 1991, en: "Third world title", ar: "اللقب العالمي الثالث"),
        ],
    ]

    /// One-line context for each head-to-head.
    static let rivalry: [String: (en: String, ar: String)] = [
        "messi-ronaldo": ("Two decades at the top, the debate that defined modern football", "عقدان في القمة، الجدل الذي صنع كرة القدم الحديثة"),
        "pele-maradona": ("The two kings of South American football", "ملكا كرة أمريكا الجنوبية"),
        "jordan-lebron": ("The greatest-of-all-time argument in basketball", "جدل الأعظم في تاريخ كرة السلة"),
        "lebron-kareem": ("The scoring record, then and now", "رقم النقاط التاريخي بين جيلين"),
        "brady-manning": ("The quarterback duel of the 2000s and 2010s", "صراع الظهير الرباعي في العقدين الأخيرين"),
        "gretzky-ovechkin": ("The NHL goals record across two eras", "رقم أهداف NHL بين حقبتين"),
        "ruth-ohtani": ("Hitting and pitching, a century apart", "الضرب والرمي بفارق قرن"),
        "jones-silva": ("Two of the most dominant champions in UFC history", "اثنان من أكثر أبطال UFC هيمنة"),
        "ali-tyson": ("Heavyweight icons of the 1960s–70s and 1980s", "أيقونتا الوزن الثقيل في حقبتين"),
        "hamilton-schumacher": ("Seven world titles each", "سبعة ألقاب عالمية لكل منهما"),
        "djokovic-federer": ("A rivalry that rewrote the Grand Slam record", "تنافس أعاد كتابة رقم الألقاب الكبرى"),
        "woods-nicklaus": ("The chase for the most majors", "مطاردة أكبر عدد من الألقاب الكبرى"),
        "jordan-kobe": ("Two shooting guards, eleven titles", "مدافعان مسدّدان و11 لقباً"),
        "mayweather-pacquiao": ("The pound-for-pound kings of their era", "ملكا الوزن مقابل الوزن في حقبتهما"),
        "senna-prost": ("Team-mates, then the fiercest rivals in F1", "زميلان ثم أشرس خصمين في الفورمولا 1"),
        "bolt-lewis": ("Olympic sprint and jump greats", "عظيما السرعة والوثب الأولمبيان"),
        "zidane-cruyff": ("Two playmakers who shaped European football", "صانعا ألعاب شكّلا كرة أوروبا"),
        "brady-mahomes": ("The old king and the new one", "الملك القديم والملك الجديد"),
    ]

    static let flagCode: [String: String] = [
        "Argentina": "arg", "Brazil": "bra", "Canada": "can", "France": "fra", "Germany": "ger", "India": "ind", "Jamaica": "jam",
        "Japan": "jpn", "Mexico": "mex", "Netherlands": "ned", "Philippines": "phi", "Portugal": "por", "Russia": "rus", "Serbia": "srb",
        "Spain": "esp", "Switzerland": "sui", "Ukraine": "ukr", "United Kingdom": "gbr", "United States": "usa",
    ]

    static func flagURL(_ country: String) -> URL? {
        flagCode[country].flatMap { URL(string: "https://a.espncdn.com/i/teamlogos/countries/500/\($0).png") }
    }
}

extension Legend {
    var epithet: String? {
        if let e = LegendExtras.epithet[id] { return L.isArabic ? e.ar : e.en }
        if L.isArabic { return nicknameAr }
        return nicknameEn.map { L.tx($0, $0, nicknameT) }
    }
    var positionText: String? {
        if let e = LegendExtras.position[id] { return L.isArabic ? e.ar : e.en }
        if L.isArabic { return positionAr }
        return positionEn.map { L.tx($0, $0, positionT) }
    }
    var moments: [LegendExtras.Moment] { LegendExtras.moments[id] ?? (signatureMoments ?? []).map { .init(year: $0.year, en: $0.en, ar: $0.ar, t: $0.t) } }
    var flagURL: URL? { LegendExtras.flagURL(country) ?? flagCode.flatMap { URL(string: "https://a.espncdn.com/i/teamlogos/countries/500/\($0).png") } }
    var countryName: String { L.tx(country, countryAr, countryT) }

    /// Career span from the career path ("1956–1977"; active careers end with "–").
    var era: (start: Int, end: Int?)? {
        let years = career.flatMap { step -> [Int] in
            step.years.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }.filter { $0 > 1850 && $0 < 2100 }
        }
        guard let lo = years.min() else { return nil }
        let active = status == "active" || career.contains { $0.years.hasSuffix("–") }
        return (lo, active ? nil : years.max())
    }
    var eraText: String? {
        guard let e = era else { return nil }
        return e.end.map { "\(e.start)–\($0)" } ?? "\(e.start)–"
    }
    var debutDecade: Int? { era.map { ($0.start / 10) * 10 } }

    /// Club/team path without national teams, merged when a team repeats consecutively.
    var clubPath: [CareerStep] {
        let nations = Set(LegendExtras.flagCode.keys).union(["England", "Scotland", "Wales", "Brazil", "Argentina", country])
        return career.filter { !nations.contains($0.team) }
    }
    var mainTeams: [String] {
        var seen = Set<String>(); var out: [String] = []
        for c in clubPath where !c.team.hasSuffix(" B") && !c.team.hasSuffix(" C") && seen.insert(c.team).inserted { out.append(c.team) }
        return Array(out.prefix(3))
    }
}

/// Our own trophy illustrations, matched to a title by its name.
enum TrophyArt {
    static func image(for name: String, sport: String) -> String {
        let n = name.lowercased()
        if n.contains("world cup") && sport == "soccer" { return "trophy_worldcup" }
        // Build 30: cricket / rugby — our own generic cup for their world cups, medal for halls of fame, golden ball
        // for the player-of-the-year style awards, continental art for European club cups, league art for leagues.
        if sport == "cricket" || sport == "rugby" {
            if n.contains("hall of fame") || n.contains("knight") || n.contains("commonwealth") { return "trophy_medal" }
            if n.contains("of the year") || n.contains("of the century") || n.contains("of the decade") || n.contains("player of the tournament") { return "trophy_goldenball" }
            if n.contains("heineken") || n.contains("champions cup") { return "trophy_continental" }
            if n.contains("super rugby") || n.contains("top 14") || n.contains("premier league") || n.contains("pro12") || n.contains("county") { return "trophy_league" }
            return "trophy_cup"
        }
        if n.contains("olympic") { return "trophy_medal" }
        if n.contains("stanley") { return "trophy_hockeycup" }
        if n.contains("super bowl") { return "trophy_footballtrophy" }
        if n.contains("ballon") || n.contains("golden ball") || n.contains("player of the year") || n.contains("the best") { return "trophy_goldenball" }
        if n.contains("golden shoe") || n.contains("golden boot") || n.contains("top scorer") || n.contains("pichichi") || n.contains("scoring title") || n.contains("art ross") { return "trophy_boot" }
        if n.contains("mvp") || n.contains("most valuable") || n.contains("hart") || n.contains("conn smythe") || n.contains("cy young") || n.contains("rookie") { return "trophy_mvp" }
        if n.contains("champions league") || n.contains("libertadores") || n.contains("european cup") || n.contains("club world") || n.contains("intercontinental") { return "trophy_continental" }
        if sport == "tennis" || sport == "golf" || n.contains("grand slam") || n.contains("major") || n.contains("wimbledon") || n.contains("open") || n.contains("masters") { return "trophy_slam" }
        if sport == "racing" || n.contains("drivers") || n.contains("world championship") && sport == "racing" { return "trophy_laurel" }
        if sport == "boxing" || sport == "mma" || n.contains("belt") || n.contains("title defen") || n.contains("ufc") { return "trophy_belt" }
        if sport == "basketball" || sport == "baseball" || n.contains("nba") || n.contains("world series") || n.contains("ring") { return "trophy_ring" }
        if n.contains("league") || n.contains("liga") || n.contains("serie a") || n.contains("bundesliga") || n.contains("ligue") || n.contains("eredivisie") || n.contains("division") || n.contains("brasileir") || n.contains("primera") { return "trophy_league" }
        if n.contains("world cup") { return "trophy_worldcup" }
        return "trophy_cup"
    }
}
