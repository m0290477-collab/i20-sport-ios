import Foundation

extension L {
    /// Build 10: play-by-play type labels (every row has a label; match-flow rows carry the score).
    static let ar10: [String: String] = [
        "2nd half kick-off": "انطلاق الشوط الثاني",
        "Extra time begins": "بداية الوقت الإضافي", "Extra time 2nd half": "الشوط الثاني من الوقت الإضافي",
        "Penalty shootout": "ركلات الترجيح", "Half time": "نهاية الشوط الأول",
        "End of 2nd half": "نهاية الشوط الثاني", "End of extra time": "نهاية الوقت الإضافي",
        "End of shootout": "نهاية ركلات الترجيح", "Full time": "نهاية المباراة",
        "Added time": "وقت بدل ضائع", "Conceded by": "تسبّب بها",
        "Injury stoppage": "توقف للإصابة", "Stoppage": "توقف اللعب", "Injury": "إصابة",
        "Shot saved": "تسديدة تصدّى لها الحارس", "Shot off target": "تسديدة خارج المرمى",
        "Shot blocked": "تسديدة مصدودة", "Hit the woodwork": "ارتطمت بالقائم",
        "Handball": "لمسة يد", "Play event": "لقطة", "Dribble": "مراوغة", "Match event": "حدث في المباراة",
        "Bad foul": "خطأ عنيف", "Dangerous play": "لعب خطير", "Time wasting": "إضاعة الوقت",
        "Dissent": "اعتراض", "Simulation": "تمثيل السقوط",
        // Raw feed type texts that can still reach a title
        "End Regular Time": "نهاية الوقت الأصلي", "Start 2nd Half": "انطلاق الشوط الثاني",
        "Take On": "مراوغة", "Corner Awarded": "ركنية",
        "Shot Blocked": "تسديدة مصدودة", "Shot Hit Woodwork": "ارتطمت بالقائم", "Start Delay": "توقف اللعب",
    ]
}
