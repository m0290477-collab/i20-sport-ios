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
        // b41 videos + live
        "Goal videos": ["فيديوهات الأهداف", "Gol videoları", "Vidéos des buts", "Vídeos de goles"],
        "A clip of each goal and the full highlights of your teams' games": ["مقطع لكل هدف وملخص كامل لمباريات فرقك", "Takımlarının maçlarında her golün videosu ve maç özeti", "Une vidéo de chaque but et le résumé complet des matchs de tes équipes", "Un vídeo de cada gol y el resumen completo de los partidos de tus equipos"],
        "Latest clip": ["آخر مقطع", "Son video", "Dernière vidéo", "Último vídeo"],
        "Full highlights": ["الملخص الكامل", "Maç özeti", "Résumé complet", "Resumen completo"],
        "Goal video": ["فيديو الهدف", "Gol videosu", "Vidéo du but", "Vídeo del gol"],
        "Play goal video": ["شغّل فيديو الهدف", "Gol videosunu oynat", "Lire la vidéo du but", "Reproducir vídeo del gol"],
        "Play": ["تشغيل", "Oynat", "Lire", "Reproducir"],
        "More clips": ["مقاطع أخرى", "Diğer videolar", "Autres vidéos", "Más vídeos"],
        "Updating live": ["يتحدّث مباشرة", "Canlı güncelleniyor", "Mise à jour en direct", "Actualizando en vivo"],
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
