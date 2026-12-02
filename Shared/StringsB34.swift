import Foundation

// Build 34: strings added in build 34 (Awards section, day loading line), one row per key with all four
// translations (English is the key). Looked up first, before the older tables.
extension L {
    /// key → [ar, tr, fr, es]
    static let b34T: [String: [String]] = [
        "Loading": ["جارٍ التحميل", "Yükleniyor", "Chargement", "Cargando"],
        "Awards": ["الجوائز", "Ödüller", "Récompenses", "Premios"],
        "Every year's winners · football": ["الفائزون في كل عام · كرة القدم", "Her yılın kazananları · futbol", "Les lauréats de chaque année · football", "Los ganadores de cada año · fútbol"],
        "Every year's winners and each player's individual awards.": ["الفائزون في كل عام وجوائز كل لاعب الفردية.", "Her yılın kazananları ve her oyuncunun bireysel ödülleri.", "Les lauréats de chaque année et les récompenses individuelles de chaque joueur.", "Los ganadores de cada año y los premios individuales de cada jugador."],
        "Global awards": ["الجوائز العالمية", "Küresel ödüller", "Récompenses mondiales", "Premios mundiales"],
        "National-team tournaments": ["بطولات المنتخبات", "Milli takım turnuvaları", "Tournois des sélections", "Torneos de selecciones"],
        "Leagues": ["الدوريات", "Ligler", "Championnats", "Ligas"],
        "Individual awards": ["الجوائز الفردية", "Bireysel ödüller", "Récompenses individuelles", "Premios individuales"],
        "%d awards": ["%d جائزة", "%d ödül", "%d récompenses", "%d premios"],
        "Award of the year": ["جائزة العام", "Yılın ödülü", "Récompense de l'année", "Premio del año"],
        "Sources: Wikipedia and Wikidata. Photos: Wikimedia Commons, free licences.": ["المصادر: ويكيبيديا وويكي بيانات. الصور: ويكيميديا كومنز بتراخيص حرة.", "Kaynaklar: Wikipedia ve Wikidata. Fotoğraflar: Wikimedia Commons, ücretsiz lisanslar.", "Sources : Wikipédia et Wikidata. Photos : Wikimedia Commons, licences libres.", "Fuentes: Wikipedia y Wikidata. Fotos: Wikimedia Commons, licencias libres."],
        "Awards could not load": ["تعذّر تحميل الجوائز", "Ödüller yüklenemedi", "Impossible de charger les récompenses", "No se pudieron cargar los premios"],
        "No awards for this year yet": ["لا جوائز لهذا العام بعد", "Bu yıl için henüz ödül yok", "Pas encore de récompenses cette année", "Aún no hay premios este año"],
        "Try again": ["حاول مجدداً", "Tekrar dene", "Réessayer", "Reintentar"],
        "Opens the player": ["يفتح صفحة اللاعب", "Oyuncuyu açar", "Ouvre le joueur", "Abre el jugador"],
        "My XI is here too.": ["تشكيلتي هنا أيضاً.", "İlk 11'im de burada.", "Mon XI est aussi là.", "Mi once también está aquí."],
        "Ballon d'Or": ["الكرة الذهبية", "Ballon d'Or", "Ballon d'Or", "Balón de Oro"],
        "Ballon d'Or Féminin": ["الكرة الذهبية للسيدات", "Kadınlar Ballon d'Or", "Ballon d'Or féminin", "Balón de Oro femenino"],
        "The Best FIFA Men's Player": ["جائزة الأفضل من فيفا للاعبين", "The Best FIFA Erkek Oyuncu", "The Best FIFA joueur", "The Best FIFA jugador"],
        "The Best FIFA Women's Player": ["جائزة الأفضل من فيفا للاعبات", "The Best FIFA Kadın Oyuncu", "The Best FIFA joueuse", "The Best FIFA jugadora"],
        "European Golden Shoe": ["الحذاء الذهبي الأوروبي", "Avrupa Altın Ayakkabı", "Soulier d'or européen", "Bota de Oro europea"],
        "UEFA Men's Player of the Year": ["أفضل لاعب في أوروبا من يويفا", "UEFA Yılın Erkek Futbolcusu", "Joueur UEFA de l'année", "Jugador del Año de la UEFA"],
        "UEFA Women's Player of the Year": ["أفضل لاعبة في أوروبا من يويفا", "UEFA Yılın Kadın Futbolcusu", "Joueuse UEFA de l'année", "Jugadora del Año de la UEFA"],
        "Golden Boy": ["الفتى الذهبي", "Golden Boy", "Golden Boy", "Golden Boy"],
        "Kopa Trophy": ["جائزة كوبا", "Kopa Ödülü", "Trophée Kopa", "Trofeo Kopa"],
        "Yashin Trophy": ["جائزة ياشين", "Yaşin Ödülü", "Trophée Yachine", "Trofeo Yashin"],
        "Gerd Müller Trophy": ["جائزة غيرد مولر", "Gerd Müller Ödülü", "Trophée Gerd Müller", "Trofeo Gerd Müller"],
        "FIFA Puskás Award": ["جائزة بوشكاش من فيفا", "FIFA Puskás Ödülü", "Prix Puskás de la FIFA", "Premio Puskás de la FIFA"],
        "World Cup Golden Ball": ["الكرة الذهبية لكأس العالم", "Dünya Kupası Altın Top", "Ballon d'or de la Coupe du monde", "Balón de Oro del Mundial"],
        "World Cup Golden Boot": ["الحذاء الذهبي لكأس العالم", "Dünya Kupası Altın Ayakkabı", "Soulier d'or de la Coupe du monde", "Bota de Oro del Mundial"],
        "World Cup Golden Glove": ["القفاز الذهبي لكأس العالم", "Dünya Kupası Altın Eldiven", "Gant d'or de la Coupe du monde", "Guante de Oro del Mundial"],
        "World Cup Best Young Player": ["أفضل لاعب شاب في كأس العالم", "Dünya Kupası En İyi Genç Oyuncu", "Meilleur jeune joueur de la Coupe du monde", "Mejor Jugador Joven del Mundial"],
        "Euro Player of the Tournament": ["أفضل لاعب في بطولة أوروبا", "Avrupa Şampiyonası Turnuvanın Oyuncusu", "Joueur du tournoi de l'Euro", "Jugador del Torneo de la Eurocopa"],
        "Euro Golden Boot": ["هداف بطولة أوروبا", "Avrupa Şampiyonası Gol Kralı", "Soulier d'or de l'Euro", "Bota de Oro de la Eurocopa"],
        "Copa América Best Player": ["أفضل لاعب في كوبا أمريكا", "Copa América En İyi Oyuncu", "Meilleur joueur de la Copa América", "Mejor Jugador de la Copa América"],
        "Copa América Top Scorer": ["هداف كوبا أمريكا", "Copa América Gol Kralı", "Meilleur buteur de la Copa América", "Máximo Goleador de la Copa América"],
        "AFCON Best Player": ["أفضل لاعب في كأس أمم أفريقيا", "Afrika Uluslar Kupası En İyi Oyuncu", "Meilleur joueur de la CAN", "Mejor Jugador de la Copa Africana"],
        "AFCON Top Scorer": ["هداف كأس أمم أفريقيا", "Afrika Uluslar Kupası Gol Kralı", "Meilleur buteur de la CAN", "Máximo Goleador de la Copa Africana"],
        "Asian Cup Most Valuable Player": ["أفضل لاعب في كأس آسيا", "Asya Kupası En Değerli Oyuncu", "Meilleur joueur de la Coupe d'Asie", "Jugador Más Valioso de la Copa Asiática"],
        "Asian Cup Top Scorer": ["هداف كأس آسيا", "Asya Kupası Gol Kralı", "Meilleur buteur de la Coupe d'Asie", "Máximo Goleador de la Copa Asiática"],
        "Premier League Player of the Season": ["أفضل لاعب في موسم الدوري الإنجليزي", "Premier Lig Sezonun Oyuncusu", "Joueur de la saison de Premier League", "Jugador de la Temporada de la Premier League"],
        "Premier League Golden Boot": ["الحذاء الذهبي للدوري الإنجليزي", "Premier Lig Altın Ayakkabı", "Soulier d'or de Premier League", "Bota de Oro de la Premier League"],
        "LaLiga Player of the Season": ["أفضل لاعب في موسم الدوري الإسباني", "LaLiga Sezonun Oyuncusu", "Joueur de la saison de LaLiga", "Mejor Jugador de LaLiga"],
        "Pichichi Trophy": ["جائزة بيتشيتشي", "Pichichi Ödülü", "Trophée Pichichi", "Trofeo Pichichi"],
        "Serie A Most Valuable Player": ["أفضل لاعب في الدوري الإيطالي", "Serie A En Değerli Oyuncu", "MVP de la Serie A", "MVP de la Serie A"],
        "Capocannoniere": ["هداف الدوري الإيطالي", "Serie A Gol Kralı", "Capocannoniere", "Capocannoniere"],
        "Bundesliga Player of the Season": ["أفضل لاعب في موسم الدوري الألماني", "Bundesliga Sezonun Oyuncusu", "Joueur de la saison de Bundesliga", "Jugador de la Temporada de la Bundesliga"],
        "Torjägerkanone": ["هداف الدوري الألماني", "Bundesliga Gol Kralı", "Torjägerkanone", "Torjägerkanone"],
        "Ligue 1 Player of the Year": ["أفضل لاعب في الدوري الفرنسي", "Ligue 1 Yılın Oyuncusu", "Meilleur joueur de Ligue 1", "Mejor Jugador de la Ligue 1"],
        "Ligue 1 Top Scorer": ["هداف الدوري الفرنسي", "Ligue 1 Gol Kralı", "Meilleur buteur de Ligue 1", "Máximo Goleador de la Ligue 1"],
        "Bola de Prata": ["هداف الدوري البرتغالي", "Portekiz Ligi Gol Kralı", "Bola de Prata", "Bola de Prata"],
        "Süper Lig Top Scorer": ["هداف الدوري التركي", "Süper Lig Gol Kralı", "Meilleur buteur de Süper Lig", "Máximo Goleador de la Süper Lig"],
        "Saudi Pro League Top Scorer": ["هداف دوري روشن السعودي", "Suudi Pro Lig Gol Kralı", "Meilleur buteur de la Saudi Pro League", "Máximo Goleador de la Liga Saudí"],
        "MLS Most Valuable Player": ["أفضل لاعب في الدوري الأمريكي", "MLS En Değerli Oyuncu", "MVP de la MLS", "MVP de la MLS"],
        "MLS Golden Boot": ["هداف الدوري الأمريكي", "MLS Altın Ayakkabı", "Soulier d'or de la MLS", "Bota de Oro de la MLS"],
    ]

    static func b34(_ key: String) -> String? {
        guard let row = b34T[key] else { return nil }
        switch language.resolved {
        case .arabic: return row[0]
        case .turkish: return row[1]
        case .french: return row[2]
        case .spanish: return row[3]
        default: return nil
        }
    }
}
