import Foundation

/// In-app localisation (English + Arabic). Kept in code so the in-app language switch works
/// instantly without restarting, and the widget extension shares the same table.
/// `L.s("Today")` returns the Arabic string when the app language resolves to Arabic.
public enum L {
    nonisolated(unsafe) public static var language: AppLanguage = UserPrefs.load().language.resolved

    public static var isArabic: Bool { language.resolved == .arabic }

    public static func s(_ key: String) -> String {
        guard isArabic else { return key }
        return ar[key] ?? key
    }

    /// Format with arguments: L.f("%d games", 3)
    public static func f(_ key: String, _ args: CVarArg...) -> String {
        String(format: s(key), locale: language.locale, arguments: args)
    }

    static let ar: [String: String] = [
        // Navigation
        "Home": "الرئيسية", "My Teams": "فرقي", "Search": "بحث", "Edit": "تعديل", "Settings": "الإعدادات",
        "Legends": "الأساطير", "Done": "تم", "Close": "إغلاق", "Back": "رجوع", "Account": "الحساب",
        "Offseason": "خارج الموسم",
        // Day control
        "Yesterday": "أمس", "Today": "اليوم", "Upcoming": "القادمة",
        "No Events Today": "لا توجد مباريات اليوم", "No Events Yesterday": "لا توجد مباريات أمس",
        "No Upcoming Events": "لا توجد مباريات قادمة",
        "%@ Returns Next Season": "%@ يعود الموسم القادم",
        "Follow Your Teams": "تابع فرقك",
        "Keep up with stats, scores, and more for your favorite teams.": "تابع النتائج والإحصائيات وأكثر لفرقك المفضلة.",
        "Choose Teams": "اختر الفرق",
        "Edit or Add Favorites": "عدّل أو أضف المفضلة",
        // Onboarding
        "Welcome to i20 Sport": "أهلاً بك في i20 سبورت",
        "Real-time scores, stats, lineups and legends for the teams you care about most.": "نتائج مباشرة وإحصائيات وتشكيلات وأساطير للفرق التي تهمك.",
        "Continue": "متابعة", "Get Started": "ابدأ",
        "Choose the teams and leagues you want to follow.": "اختر الفرق والدوريات التي تريد متابعتها.",
        "Featured Games": "مباريات مميزة",
        "Customize Your Sports": "خصّص رياضاتك",
        "Edit this list anytime. Drag to reorder.": "عدّل هذه القائمة في أي وقت. اسحب لإعادة الترتيب.",
        "My Leagues": "دورياتي", "More to Follow": "المزيد للمتابعة", "Teams": "الفرق", "Leagues": "الدوريات",
        "Teams, Leagues, and More": "فرق ودوريات والمزيد",
        // Game
        "Final": "انتهت", "Live": "مباشر", "Half": "استراحة", "Postponed": "مؤجلة", "Starting Soon": "تبدأ قريباً",
        "Stats": "إحصائيات", "Play-By-Play": "لحظة بلحظة", "Lineup": "التشكيلة", "Table": "الترتيب",
        "Series": "السلسلة", "Box Score": "النتيجة التفصيلية", "Results": "النتائج", "Schedule": "الجدول",
        "Standings": "الترتيب", "Bracket": "شجرة البطولة",
        "All Plays": "كل اللقطات", "Key Plays": "أبرز اللقطات",
        "Team Stats": "إحصائيات الفريقين", "Betting Odds": "احتمالات المراهنات",
        "Moneyline": "الفوز المباشر", "Spread": "الفارق", "Total": "المجموع", "Draw": "تعادل",
        "Odds provided by %@ via ESPN": "الاحتمالات مقدّمة من %@ عبر ESPN",
        "Starting Lineup": "التشكيلة الأساسية", "Bench": "الاحتياط", "Subs": "التبديلات",
        "Starters": "الأساسيون", "Previous Matches": "المباريات السابقة",
        "Tap to reveal": "اضغط للإظهار", "Score hidden": "النتيجة مخفية",
        "Follow": "متابعة", "Following": "متابَع", "Share": "مشاركة",
        "Live Activity": "النشاط المباشر", "Stop Live Activity": "إيقاف النشاط المباشر",
        "Watch on %@": "شاهد على %@",
        "No lineup yet": "لم تُعلن التشكيلة بعد", "No plays yet": "لا توجد لقطات بعد",
        "No stats yet": "لا توجد إحصائيات بعد",
        // Team page
        "Roster": "قائمة اللاعبين", "Position": "المركز", "Age": "العمر",
        "Spoiler Mode": "وضع منع الحرق", "Hide scores for this team": "أخفِ نتائج هذا الفريق",
        // Settings
        "Show Betting Odds": "إظهار احتمالات المراهنات", "Odds Type": "نوع الاحتمالات",
        "American": "أمريكي", "Decimal": "عشري", "Fractional": "كسري",
        "Language": "اللغة", "System": "النظام", "English": "English", "Arabic": "العربية",
        "Hide All Scores": "إخفاء كل النتائج",
        "Scores stay hidden until you tap them. Widgets and Live Activities show “–”.": "تبقى النتائج مخفية حتى تضغط عليها. الأدوات والأنشطة المباشرة تعرض «–».",
        "Live Activities": "الأنشطة المباشرة",
        "Start automatically for these teams and leagues.": "تبدأ تلقائياً لهذه الفرق والدوريات.",
        "Goal Haptics": "اهتزاز عند الهدف",
        "A tap on your wrist… well, your phone, when someone scores while you watch.": "اهتزاز خفيف عندما يُسجَّل هدف أثناء مشاهدتك.",
        "Support": "الدعم", "Privacy Policy": "سياسة الخصوصية", "Data Sources": "مصادر البيانات",
        "Scores and stats: ESPN public data. Legends: Wikipedia, Wikidata, Wikimedia Commons, NHL and MLB public APIs.": "النتائج والإحصائيات: بيانات ESPN العامة. الأساطير: ويكيبيديا وويكي بيانات وويكيميديا كومنز وواجهات NHL وMLB العامة.",
        "Version": "الإصدار",
        // Search
        "Browse Sports": "تصفح الرياضات", "Games": "المباريات", "No results": "لا نتائج",
        // Legends
        "Head to Head": "وجهاً لوجه", "All Legends": "كل الأساطير", "Profile": "الملف",
        "Career": "المسيرة", "Titles": "الألقاب", "Records": "الأرقام القياسية", "Key Numbers": "أرقام رئيسية",
        "Born": "الميلاد", "Died": "الوفاة", "age %d": "العمر %d", "as of %@": "حتى %@",
        "Live pair": "ثنائي مباشر", "Sources": "المصادر", "Photo": "الصورة",
        "Disputed": "مختلف عليه", "Documented snapshot": "لقطة موثّقة",
        "Updated live from %@": "يُحدَّث مباشرة من %@",
        "Edge": "الأفضلية",
        // Extras
        "Win Probability": "احتمال الفوز", "30-second catch-up": "ملخص في 30 ثانية", "%d lead changes": "تغيّر المتصدر %d مرات",
        "Possession": "الاستحواذ", "What-if": "ماذا لو", "Simulate results": "حاكِ النتائج", "Reset": "إعادة",
        "Remaining games": "المباريات المتبقية", "Projected table": "الترتيب المتوقع", "Win": "فوز", "Loss": "خسارة",
        "Is %@ playing today?": "هل يلعب %@ اليوم؟", "%@ plays today at %@ vs %@.": "%@ يلعب اليوم الساعة %@ ضد %@.",
        "%@ doesn't play today. Next: %@ vs %@, %@.": "%@ لا يلعب اليوم. المباراة القادمة: %@ ضد %@، %@.",
        "No upcoming game found for %@.": "لم يتم العثور على مباراة قادمة لـ %@.",
        "%@: %@ %@ – %@ %@ (%@).": "%@: %@ %@ – %@ %@ (%@).",
        "Goal!": "هدف!", "Offline — showing saved scores": "غير متصل — عرض النتائج المحفوظة",
        "Add fixtures to Calendar": "أضف المباريات إلى التقويم", "Added %d games to Calendar": "أُضيفت %d مباريات إلى التقويم",
        "Goal alerts": "تنبيهات الأهداف", "Next match": "المباراة القادمة", "Kick-off": "الانطلاق",
        "Compare": "مقارنة", "Legends Quiz": "اختبار الأساطير", "On this day": "في مثل هذا اليوم", "Timeline": "الخط الزمني",
        "Who has more: %@?": "من لديه أكثر: %@؟", "Who has fewer: %@?": "من لديه أقل: %@؟", "Play again": "العب مجدداً",
        "%@ is born": "ولادة %@", "%@ dies": "وفاة %@", "Credits & Licenses": "الحقوق والتراخيص",
        "Legend photos are used under their free licences. Tap a credit to view the licence.": "تُستخدم صور الأساطير وفق تراخيصها الحرة. اضغط على أي حق لعرض الترخيص.",
        "Facts": "الأحداث", "H2H": "المواجهات", "Commentary": "التعليق", "Match momentum": "زخم المباراة", "Shot map": "خريطة التسديدات",
        "Top stats": "أبرز الإحصائيات", "Who will win?": "من سيفوز؟", "%d votes": "%d صوت", "Clips": "مقاطع", "Injured and suspended": "المصابون والموقوفون",
        "Injured": "مصاب", "Suspended": "موقوف", "Predicted lineup": "التشكيلة المتوقعة", "Goal": "هدف", "Own goal": "هدف عكسي",
        "Missed penalty": "ركلة جزاء ضائعة", "Saved penalty": "ركلة جزاء متصدى لها", "Assist": "تمريرة حاسمة", "Substitution": "تبديل",
        "Yellow card": "بطاقة صفراء", "Red card": "بطاقة حمراء", "Second yellow": "إنذار ثانٍ", "GOAL": "هدف", "TOUCHDOWN": "تاتش داون",
        "FIELD GOAL": "هدف ميداني", "BUCKET": "سلة", "RUN": "نقطة", "MOMENT": "لحظة", "Replay": "إعادة", "Share video": "شارك الفيديو",
        "Make video": "اصنع فيديو", "Stats recap": "ملخص الإحصائيات", "Stream delay": "تأخير البث", "Goal just happened on my TV": "الهدف حصل الآن على شاشتي",
        "Time Machine": "آلة الزمن", "Pause": "إيقاف", "Play": "تشغيل", "Watch Party": "حفلة المشاهدة", "Leave": "مغادرة", "Start": "ابدأ",
        "Code": "الرمز", "Join": "انضم", "While You Slept": "بينما كنت نائماً", "No games for your teams overnight.": "لا مباريات لفرقك الليلة الماضية.",
        "Return": "العودة", "Season": "الموسم", "Last games": "آخر المباريات", "Splits": "التقسيمات", "Awards": "الجوائز",
        "Compare with…": "قارن مع…", "Birthplace": "مكان الميلاد", "Nationality": "الجنسية", "Height": "الطول", "Weight": "الوزن",
        "Foot / hand": "القدم / اليد", "Experience": "الخبرة", "Draft": "الاختيار", "Debut": "الظهور الأول", "Change": "تغيير", "Search players": "ابحث عن لاعبين",
        "Wake-up time": "وقت الاستيقاظ",
        "LIVE": "مباشر",
        // Widgets
        "Scores": "النتائج", "No games": "لا توجد مباريات", "Next": "التالي",
        // Redesign 2026-11-28
        "Plays": "اللقطات",
        "Reorder": "ترتيب",
        "No teams found": "لا توجد فرق",
        "Star the leagues and teams you follow. Drag to set the order on Home. Tap any row to see its teams.": "ضع نجمة على الدوريات والفرق التي تتابعها. اسحب لترتيبها في الرئيسية. اضغط أي صف لرؤية فرقه.",
        "Welcome to": "أهلاً بك في",
        "Fast, simple scores for the teams and leagues you love. No news. No noise.": "نتائج سريعة وبسيطة للفرق والدوريات التي تحبها. بلا أخبار. بلا ضجيج.",
        "Real-time scores": "نتائج لحظية",
        "Live clock, scorers and stats in seconds.": "الوقت المباشر والهدافون والإحصائيات خلال ثوانٍ.",
        "Your games on the Lock Screen and Dynamic Island.": "مبارياتك على شاشة القفل والجزيرة التفاعلية.",
        "Spoiler mode": "وضع إخفاء النتائج",
        "Hide scores until you choose to see them.": "أخفِ النتائج حتى تختار رؤيتها.",
        "All-time greats, head-to-head, exact numbers.": "عظماء كل العصور، مواجهات مباشرة، أرقام دقيقة.",
        "No account needed. Your teams and settings stay on this iPhone.": "لا حاجة لحساب. فرقك وإعداداتك تبقى على هذا الآيفون.",
        "A firm tap when someone scores in the game you are watching.": "اهتزاز واضح عند تسجيل هدف في المباراة التي تشاهدها.",
        "Basketball": "كرة السلة",
        "Football": "كرة القدم الأمريكية",
        "Hockey": "الهوكي",
        "Baseball": "البيسبول",
        "Racing": "السباقات",
        "Tennis": "التنس",
        "injury": "إصابة",
        "Golf": "الغولف",
        "MMA": "الفنون القتالية",
        // Team stat labels
        "Fouls": "الأخطاء",
        "Yellow Cards": "البطاقات الصفراء",
        "Red Cards": "البطاقات الحمراء",
        "Offsides": "التسلل",
        "Corner Kicks": "الركنيات",
        "Saves": "التصديات",
        "Shots": "التسديدات",
        "Shots on Goal": "تسديدات على المرمى",
        "On Goal": "على المرمى",
        "Shots on Target": "تسديدات على المرمى",
        "Passes": "التمريرات",
        "Accurate Passes": "تمريرات صحيحة",
        "Pass Completion %": "دقة التمرير %",
        "Tackles": "الافتكاك",
        "Crosses": "العرضيات",
        "Clearances": "الإبعادات",
        "Interceptions": "الاعتراضات",
        "Blocked Shots": "تسديدات مصدودة",
        "Field Goal %": "نسبة التسديد %",
        "Three Point %": "نسبة الثلاثيات %",
        "Free Throw %": "نسبة الرميات الحرة %",
        "Rebounds": "المتابعات",
        "Assists": "التمريرات الحاسمة",
        "Steals": "الاستخلاص",
        "Blocks": "الصد",
        "Turnovers": "الكرات المفقودة",
        "Points in Paint": "نقاط داخل المنطقة",
        "Fast Break Points": "نقاط الهجمات المرتدة",
        "Largest Lead": "أكبر فارق",
    ]
}
