import Foundation

// Build 41: rich notifications (long-press actions) and the in-app article page. key (English) → [ar, tr, fr, es].
extension L {
    static let b41T: [String: [String]] = [
        "Open game": ["افتح المباراة", "Maçı aç", "Ouvrir le match", "Abrir partido"],
        "Mute this game": ["كتم هذه المباراة", "Bu maçı sessize al", "Couper ce match", "Silenciar este partido"],
        "Full story": ["القصة كاملة", "Haberin tamamı", "Article complet", "Noticia completa"],
        "From your teams": ["من فرقك", "Takımlarından", "De tes équipes", "De tus equipos"],
        "From your leagues": ["من دورياتك", "Liglerinden", "De tes ligues", "De tus ligas"],
        "Assist: %@": ["تمريرة حاسمة: %@", "Asist: %@", "Passe déc. : %@", "Asistencia: %@"],
        "%d own goals": ["%d أهداف عكسية", "%d kendi kalesine gol", "%d buts contre son camp", "%d goles en propia puerta"],
        "Cards": ["البطاقات", "Kartlar", "Cartons", "Tarjetas"],
        "Subbed off": ["خرج بديلاً", "Oyundan çıktı", "Remplacé", "Sustituido"],
        "Related news": ["أخبار ذات صلة", "İlgili haberler", "À lire aussi", "Noticias relacionadas"],
    ]
    static func b41(_ key: String) -> String? {
        guard let row = b41T[key] else { return nil }
        switch language.resolved {
        case .arabic: return row[0]
        case .turkish: return row[1]
        case .french: return row[2]
        case .spanish: return row[3]
        default: return nil
        }
    }
}
