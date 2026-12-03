import Foundation

// Build 45: legal data layer. Own namespace "legal." so the words never change another screen's wording.
// Row = [ar, tr, fr, es]; English is the word after the namespace. Shared by the app and the widget extension.
extension L {
    static let b45T: [String: [String]] = [
        "legal.Not available yet": ["غير متوفر حالياً", "Henüz mevcut değil", "Pas encore disponible", "Aún no disponible"],
        "legal.This section will return when its data is available.": ["سيعود هذا القسم عند توفر بياناته.", "Bu bölüm verisi olduğunda geri gelecek.", "Cette section reviendra dès que ses données seront disponibles.", "Esta sección volverá cuando sus datos estén disponibles."],
        "legal.Line-ups": ["التشكيلات", "Kadrolar", "Compositions", "Alineaciones"],
        "legal.Box score": ["إحصائيات المباراة", "Kutu skor", "Feuille de match", "Estadísticas del partido"],
        "legal.Player stats": ["إحصائيات اللاعبين", "Oyuncu istatistikleri", "Stats des joueurs", "Estadísticas de jugadores"],
        "legal.Plays and commentary": ["مجريات المباراة والتعليق", "Maç akışı ve anlatım", "Actions et commentaires", "Jugadas y comentarios"],
        "legal.Cards and substitutions": ["البطاقات والتبديلات", "Kartlar ve oyuncu değişiklikleri", "Cartons et changements", "Tarjetas y cambios"],
        "legal.Games": ["المباريات", "Maçlar", "Matchs", "Partidos"],
        "legal.Standings": ["الترتيب", "Puan durumu", "Classement", "Clasificación"],
        "legal.Head-to-head": ["المواجهات المباشرة", "Karşılıklı maçlar", "Confrontations", "Cara a cara"],
        "legal.Injuries": ["الإصابات", "Sakatlıklar", "Blessures", "Lesiones"],
        "legal.Squad": ["التشكيلة", "Kadro", "Effectif", "Plantilla"],
        "legal.Team stats": ["إحصائيات الفريق", "Takım istatistikleri", "Stats de l'équipe", "Estadísticas del equipo"],
        "legal.Match data": ["بيانات المباراة", "Maç verileri", "Données du match", "Datos del partido"],
        "legal.Data": ["البيانات", "Veriler", "Données", "Datos"],
        "legal.Player photos": ["صور اللاعبين", "Oyuncu fotoğrafları", "Photos des joueurs", "Fotos de jugadores"],
        "legal.Photos from Wikimedia Commons. Each photo's author and licence:": ["الصور من ويكيميديا كومنز. صاحب كل صورة ورخصتها:", "Fotoğraflar Wikimedia Commons'tan. Her fotoğrafın yazarı ve lisansı:", "Photos de Wikimedia Commons. Auteur et licence de chaque photo :", "Fotos de Wikimedia Commons. Autor y licencia de cada foto:"],
        "legal.No player photos shown yet.": ["لم تُعرض صور لاعبين بعد.", "Henüz oyuncu fotoğrafı gösterilmedi.", "Aucune photo de joueur affichée pour l'instant.", "Aún no se ha mostrado ninguna foto de jugador."],
        "legal.Player facts from Wikidata (CC0).": ["معلومات اللاعبين من ويكي بيانات (CC0).", "Oyuncu bilgileri Wikidata'dan (CC0).", "Infos des joueurs : Wikidata (CC0).", "Datos de jugadores de Wikidata (CC0)."],
        "legal.Born": ["الميلاد", "Doğum", "Né le", "Nacimiento"],
        "legal.Height": ["الطول", "Boy", "Taille", "Altura"],
        "legal.Position": ["المركز", "Mevki", "Poste", "Posición"],
        "legal.Nationality": ["الجنسية", "Uyruk", "Nationalité", "Nacionalidad"],
        "legal.Career": ["المسيرة", "Kariyer", "Carrière", "Trayectoria"],
        "legal.Honours": ["الألقاب", "Başarılar", "Palmarès", "Palmarés"],
        "legal.Photo": ["الصورة", "Fotoğraf", "Photo", "Foto"],
        "legal.Coach": ["المدرب", "Teknik direktör", "Entraîneur", "Entrenador"],
        "legal.Founded": ["التأسيس", "Kuruluş", "Fondé en", "Fundado"],
        "legal.Stadium": ["الملعب", "Stadyum", "Stade", "Estadio"],
        "legal.Results": ["النتائج", "Sonuçlar", "Résultats", "Resultados"],
        "legal.Fixtures": ["المباريات القادمة", "Fikstür", "Calendrier", "Próximos partidos"],
    ]

    /// Build 45 strings ("legal." namespace).
    public static func legal(_ en: String) -> String {
        guard let row = b45T["legal." + en] else { return en }
        switch language.resolved {
        case .arabic: return row[0]
        case .turkish: return row[1]
        case .french: return row[2]
        case .spanish: return row[3]
        default: return en
        }
    }
}
