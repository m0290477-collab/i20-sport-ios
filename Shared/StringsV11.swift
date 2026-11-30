import Foundation

extension L {
    /// Build 10 (part 3): people pages, Home H3, C5 menu, Transfers, Predict, Quiz, Legends, smart alerts, widgets.
    static let ar11: [String: String] = [
        // Player profile (P2)
        "%@ chances created": "%@ فرص صنعها", "%@ clean sheets": "%@ مباريات بشباك نظيفة",
        "%@ fewer goals than his chances suggest": "سجّل %@ أهداف أقل مما توحي به فرصه",
        "%@ more goals than his chances suggest": "سجّل %@ أهداف أكثر مما توحي به فرصه",
        "%@ foot": "القدم %@", "%@ games": "%@ مباريات", "%@ goals and %@ assists": "%@ أهداف و%@ تمريرات حاسمة",
        "%@ saves": "%@ تصديات",
        "%d against": "%d ضده", "%d assists": "%d تمريرات حاسمة", "%d min": "%d دقيقة",
        "%d · born %@": "%d · مواليد %@", "1 assist": "تمريرة حاسمة واحدة", "1 goal": "هدف واحد", "1 title": "لقب واحد",
        "A": "خ", "H": "د", "Average for the position": "معدل المركز", "Estimated value": "القيمة التقديرية",
        "Form · last %d ratings": "المستوى · آخر %d تقييمات", "Goal · %d": "هدف · %d",
        "How he compares": "مقارنته بغيره",
        "Kept out about %@ more goals than expected": "منع نحو %@ أهداف أكثر من المتوقع",
        "Let in about %@ more goals than expected": "استقبل نحو %@ أهداف أكثر من المتوقع",
        "Last %d games: %d conceded": "آخر %d مباريات: استقبل %d",
        "Last %d games: %d goals, %d assists": "آخر %d مباريات: %d أهداف، %d تمريرات حاسمة",
        "Opens the team": "يفتح الفريق",
        "Passes reach a team-mate %@%% of the time": "تصل تمريراته لزميله بنسبة %@%%",
        "Peak €%@m · %@": "الأعلى %@ مليون € · %@", "Saved · %d": "تصدّى · %d",
        "Scoring as expected (xG %@)": "يسجّل كما هو متوقع (الأهداف المتوقعة %@)",
        "Season story": "قصة الموسم", "Seasons": "المواسم", "Shots he faced": "التسديدات التي واجهها",
        "Stops %@%% of shots on target": "يتصدّى لـ %@%% من التسديدات على المرمى",
        "Strengths & weak spots": "نقاط القوة والضعف",
        "Wins %@%% of his duels": "يكسب %@%% من التحاماته",
        "best night %@ vs %@": "أفضل ليلة %@ ضد %@", "better than %d%%": "أفضل من %d%%",
        "top %d%%": "أعلى %d%%", "bottom %d%%": "أدنى %d%%", "top 10%": "أعلى 10%", "top 25%": "أعلى 25%",
        "bottom 10%": "أدنى 10%", "bottom 25%": "أدنى 25%", "caps": "مباريات دولية",
        "contract to %@": "العقد حتى %@", "games": "مباريات", "now": "الآن", "today": "اليوم",
        "oldest → newest": "الأقدم ← الأحدث", "on the bench": "على الدكة", "vs": "ضد",
        "where they crossed the line": "أين عبرت الكرة الخط", "€%@m now": "%@ مليون € الآن",
        // Coach / referee / stadium
        "%@ points per game": "%@ نقطة لكل مباراة", "%@ score first": "%@ يسجّل أولاً",
        "%@ · %d games": "%@ · %d مباريات", "%d games · %d%% won": "%d مباريات · فاز بـ %d%%",
        "%d league games": "%d مباريات في الدوري", "About average with cards": "قريب من المعدل في البطاقات",
        "Adding up this season's games…": "نجمع مباريات هذا الموسم…", "All referees · %d games": "كل الحكام · %d مباريات",
        "Attendance · %d%% full": "الحضور · ممتلئ %d%%", "Away win": "فوز الضيف", "Home win": "فوز صاحب الأرض",
        "Drawn": "تعادل", "Won": "فاز", "Lost": "خسر", "Wins": "انتصارات", "Losses": "هزائم",
        "Games here": "مباريات هنا", "Home of %@": "ملعب %@", "Humidity": "الرطوبة", "Temperature": "الحرارة",
        "League average": "معدل الدوري", "Managerial career": "المسيرة التدريبية",
        "No more details yet": "لا توجد تفاصيل أخرى بعد", "Opened": "الافتتاح",
        "Per game vs the league": "لكل مباراة مقارنة بالدوري", "Quick to show cards": "سريع في إشهار البطاقات",
        "Recent games": "آخر المباريات", "Record here": "السجل هنا", "Results in his games": "النتائج في مبارياته",
        "Shows fewer cards than most": "يُشهر بطاقات أقل من أغلب الحكام", "This season": "هذا الموسم",
        "Weather at kick-off": "الطقس عند الانطلاق", "cards shown": "بطاقات مُشهرة",
        // People kit
        "Away": "خارج الأرض", "Game page not available": "صفحة المباراة غير متوفرة",
        "Team page not available yet": "صفحة الفريق غير متوفرة بعد",
        // Home H3 / cards
        "%@ · %@ pts": "%@ · %@ نقطة", "%d LIVE": "%d مباشر", "Add": "إضافة", "Last:": "الأخيرة:",
        "Race": "السباق", "Running order": "الترتيب الحالي", "Starting": "تبدأ", "Starting grid": "خط الانطلاق",
        "Opens the league": "يفتح الدوري", "at": "في", "day": "يوم", "days": "أيام", "in %d min": "بعد %d دقيقة",
        "pen": "ركلة جزاء",
        // Live clock
        "OT": "وقت إضافي",
        // Menu / root / search
        "Follow your teams": "تابع فرقك", "Live · %d games": "مباشر · %d مباريات", "Live · 1 game": "مباشر · مباراة واحدة",
        "Teams, players, leagues": "فرق، لاعبون، دوريات", "Your leagues": "دورياتك",
        "Alerts": "التنبيهات", "Calendar": "التقويم", "Customize": "تخصيص", "Menu, %@": "القائمة، %@",
        "My Players": "لاعبيّ", "Widget": "الأداة", "Widgets": "الأدوات",
        // Screens (main sections)
        "%d great rivalries": "%d من أكبر المنافسات",
        "Follow players to see their games, goals and ratings here.": "تابع لاعبين لترى مبارياتهم وأهدافهم وتقييماتهم هنا.",
        "For the Lock Screen: touch and hold the Lock Screen, tap Customize, then tap the widget area.": "لشاشة القفل: المس مطولاً شاشة القفل، اضغط تخصيص، ثم اضغط منطقة الأدوات.",
        "League table": "جدول الدوري", "My Team": "فريقي",
        "Next game with a countdown, live score when it is on.": "المباراة القادمة مع عدّ تنازلي، والنتيجة مباشرة وقت اللعب.",
        "Pick My Team, Today or League table, choose a size, and tap Add Widget.": "اختر فريقي أو اليوم أو جدول الدوري، حدّد الحجم، ثم اضغط إضافة الأداة.",
        "Played today": "لُعبت اليوم", "Scores on your Home Screen and Lock Screen.": "النتائج على الشاشة الرئيسية وشاشة القفل.",
        "Tap Edit, then Add Widget, and search for i20 Sport.": "اضغط تعديل، ثم إضافة أداة، وابحث عن i20 Sport.",
        "The top of your league's table.": "صدارة جدول دوريك.",
        "Today's live scores from the leagues you follow.": "نتائج اليوم المباشرة من الدوريات التي تتابعها.",
        "Touch and hold an empty spot on your Home Screen until the apps jiggle.": "المس مطولاً مكاناً فارغاً في الشاشة الرئيسية حتى تهتز التطبيقات.",
        // Highlights / goals & assists
        // Leaders
        "Top assists": "صنّاع الأهداف", "Top scorers": "الهدافون", "assists": "تمريرات حاسمة", "goals": "أهداف",
        "in %d games": "في %d مباريات",
        // Transfers
        "Fee": "الرسوم",
        // Predict
        "Exact scores": "نتائج دقيقة", "Locks in %@": "يُغلق بعد %@", "Next games · %d of %d picked": "المباريات القادمة · اخترت %d من %d",
        "Picked this week": "توقعات هذا الأسبوع", "v": "ضد", "Exact score 3 pts · result 1": "النتيجة الدقيقة 3 نقاط · الفائز 1",
        // Legends / quiz
        "%d points · %@": "%d نقطة · %@", "%dh %dm left": "باقي %d س %d د", "10 questions": "10 أسئلة",
        "7 days in a row": "7 أيام متتالية", "All four modes": "الأنماط الأربعة", "Badges": "الشارات",
        "Best %d/10": "الأفضل %d/10", "Daily 10": "تحدي الـ 10 اليومي", "Legend judge": "حكم الأساطير",
        "Legends of %d sports · a new challenge every day": "أساطير %d رياضة · تحدٍّ جديد كل يوم",
        "New best": "رقم جديد", "No legends here yet. Try another region.": "لا أساطير هنا بعد. جرّب منطقة أخرى.",
        "Perfect 10": "عشرة من عشرة", "Ranked by: %@": "الترتيب حسب: %@", "Streak %d days": "سلسلة %d أيام",
        "Today's challenge: %@": "تحدي اليوم: %@", "World": "العالم", "Your answers": "إجاباتك",
        // Smart alerts
        "%@ – %@ in 10 minutes": "%@ – %@ بعد 10 دقائق", "10 minutes before kick-off": "قبل الانطلاق بـ 10 دقائق",
        "A reminder for each of your teams' games": "تذكير لكل مباراة من مباريات فرقك",
        "About an hour before your teams play": "قبل مباريات فرقك بساعة تقريباً", "Lineups are out": "التشكيلات صدرت",
        "Smart alerts": "تنبيهات ذكية",
        // Game / scoreboard
        "Game %d of %d": "المباراة %d من %d", "Alerts for this league": "تنبيهات هذا الدوري", "Offline": "غير متصل",
        "Updated %d h ago": "تحدّث قبل %d س", "Updated %d min ago": "تحدّث قبل %d دقيقة", "Weak connection": "اتصال ضعيف",
        "showing saved scores": "نعرض النتائج المحفوظة",
        // My XI (L1)
        "%@ squad": "تشكيلة %@", "%@ squad · drag players onto the pitch": "تشكيلة %@ · اسحب اللاعبين إلى الملعب",
        "Blank": "فارغة", "Kit": "القميص", "Make captain": "اجعله القائد", "Other team": "فريق آخر",
        "Out · %@": "غائب · %@", "Pick a team to fill the tray": "اختر فريقاً لتملأ القائمة",
        "Ratings = season average · red + = injured, can't be picked": "التقييم = معدل الموسم · + الأحمر = مصاب، لا يمكن اختياره",
        "Share card": "بطاقة المشاركة", "GK": "حارس", "DEF": "دفاع", "MID": "وسط", "FWD": "هجوم",
    ]
}
