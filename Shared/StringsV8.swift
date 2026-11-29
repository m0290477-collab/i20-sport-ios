import Foundation

extension L {
    /// Design v3 "Soft Night": tab bar, Home greeting, Moments feed, Play, leagues sheet, Apple names removed.
    static let ar8: [String: String] = [
        "Scores": "النتائج", "Moments": "اللحظات",
        "No goal details for this match": "لا توجد تفاصيل للأهداف في هذه المباراة", "Only the final score is available for this game.": "النتيجة النهائية فقط متاحة لهذه المباراة.",
        "1 game later today": "مباراة واحدة لاحقاً اليوم", "%d games later today": "%d مباريات لاحقاً اليوم", "Legends": "الأساطير",
        "Good morning": "صباح الخير", "Good afternoon": "مساء الخير", "Good evening": "مساء الخير",
        "1 game live now": "مباراة واحدة مباشرة الآن", "%d games live now": "%d مباريات مباشرة الآن",
        "1 more today": "وواحدة أخرى اليوم", "%d more today": "و%d أخرى اليوم",
        "Live now": "مباشر الآن", "Show all games": "إظهار كل المباريات",
        "%d legends · %d sports · %d great rivalries": "%d أسطورة · %d رياضة · %d منافسة كبرى",
        "All leagues": "كل الدوريات", "Following": "متابَعة", "Reorder": "ترتيب", "Search leagues": "ابحث عن دوري",
        "Unfollow": "إلغاء المتابعة", "My XI": "تشكيلتي",
        "For you": "لك", "Big plays": "لقطات كبيرة",
        "Goals, red cards and big plays from today's games appear here as cards you can react to.": "الأهداف والبطاقات الحمراء واللقطات الكبيرة من مباريات اليوم تظهر هنا كبطاقات يمكنك التفاعل معها.",
        "Just for fun · no money": "للمتعة فقط · بلا مال", "Build & share": "ابنِ وشارك", "Done deals": "صفقات منجزة",
        "Halo (default)": "هالة (افتراضي)",
        "Summary": "الملخص", "Lineups": "التشكيلات", "Replay": "إعادة",
        "Live pin": "التثبيت المباشر", "Live pin too": "مع التثبيت المباشر",
        "Lock Screen score": "النتيجة على شاشة القفل", "Your games live on the Lock Screen.": "مبارياتك مباشرة على شاشة القفل.",
        "Score on the Lock Screen and at the top of the screen": "النتيجة على شاشة القفل وأعلى الشاشة",
        "No alerts in these hours. Pinned scores keep updating silently.": "لا تنبيهات في هذه الساعات. تستمر النتائج المثبتة بالتحديث بصمت.",
        "The Live pin starts by itself about an hour before your team plays": "يبدأ التثبيت المباشر تلقائياً قبل مباراة فريقك بساعة تقريباً",
        "If you turn on alerts or pin a score to the Lock Screen, an anonymous device token is used only to deliver them.": "عند تفعيل التنبيهات أو تثبيت نتيجة على شاشة القفل يُستخدم رمز جهاز مجهول لإيصالها فقط.",
        "Hall of Fame": "قاعة المشاهير",
    ]
}

extension L {
    /// Injury return text from the match data ("Back in training", "Late December 2026") in the app language.
    public static func returnText(_ raw: String) -> String {
        guard isArabic else { return raw }
        let fixed: [String: String] = [
            "Back in training": "عاد إلى التدريبات", "Doubtful": "مشاركته مستبعدة", "Out for season": "غائب حتى نهاية الموسم",
            "Unknown": "غير معروف", "Out for the season": "غائب حتى نهاية الموسم", "Few weeks": "بضعة أسابيع",
            "Coming soon": "قريباً", "Late fitness test": "اختبار لياقة أخير", "Uncertain": "غير مؤكد",
        ]
        if let f = fixed[raw] { return f }
        let parts = raw.split(separator: " ").map(String.init)
        let when = ["Early": "أوائل", "Mid": "منتصف", "Late": "أواخر"]
        let months = ["January": "يناير", "February": "فبراير", "March": "مارس", "April": "أبريل", "May": "مايو", "June": "يونيو",
                      "July": "يوليو", "August": "أغسطس", "September": "سبتمبر", "October": "أكتوبر", "November": "نوفمبر", "December": "ديسمبر"]
        if parts.count >= 2, let w = when[parts[0]], let m = months[parts[1]] {
            return ([w, m] + parts.dropFirst(2)).joined(separator: " ")
        }
        if let m = months[parts.first ?? ""] { return ([m] + parts.dropFirst()).joined(separator: " ") }
        return s(raw)
    }
}

