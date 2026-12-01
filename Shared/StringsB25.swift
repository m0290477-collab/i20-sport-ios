import Foundation

// Build 25: strings added in build 25, one row per key with all four translations (English is the key).
// Looked up before the older tables, so a key here may also exist there without a duplicate-key trap.
extension L {
    /// key → [ar, tr, fr, es]
    static let b25T: [String: [String]] = [
        "Halftime": ["استراحة بين الشوطين", "Devre arası", "Mi-temps", "Descanso"],
        "Delayed": ["متأخرة", "Ertelendi", "Retardé", "Retrasado"],
        "Suspended": ["معلّقة", "Askıya alındı", "Suspendu", "Suspendido"],
        "End of %@": ["نهاية %@", "%@ sonu", "Fin du %@", "Fin del %@"],
        "Official timeout": ["وقت مستقطع رسمي", "Resmi mola", "Temps mort officiel", "Tiempo muerto oficial"],
        "Timeout": ["وقت مستقطع", "Mola", "Temps mort", "Tiempo muerto"],
        "Timeout · %@": ["وقت مستقطع · %@", "Mola · %@", "Temps mort · %@", "Tiempo muerto · %@"],
        "Timeouts left %d – %d": ["الأوقات المستقطعة المتبقية %d – %d", "Kalan mola %d – %d", "Temps morts restants %d – %d", "Tiempos muertos restantes %d – %d"],
        "Top scorers so far: %@, %@": ["الهدافون حتى الآن: %@، %@", "Şu ana kadar en skorerler: %@, %@", "Meilleurs marqueurs jusqu'ici : %@, %@", "Máximos anotadores hasta ahora: %@, %@"],
        "Ranking: %@": ["التصنيف: %@", "Sıralama: %@", "Classement : %@", "Clasificación: %@"],
        "Stats: %@": ["الإحصاءات: %@", "İstatistik: %@", "Stats : %@", "Estadísticas: %@"],
        "Men": ["الرجال", "Erkekler", "Hommes", "Hombres"],
        "Women": ["السيدات", "Kadınlar", "Femmes", "Mujeres"],
        "Legends": ["الأساطير", "Efsaneler", "Légendes", "Leyendas"],
        "%@ legends": ["أساطير %@", "%@ efsaneleri", "Légendes · %@", "Leyendas · %@"],
        "Selected, no order: %@": ["مختارون دون ترتيب: %@", "Sırasız seçim: %@", "Sélection sans ordre : %@", "Selección sin orden: %@"],
        "Top %d": ["أفضل %d", "İlk %d", "Top %d", "Top %d"],
        "Tied": ["متعادل", "Berabere", "Ex æquo", "Empatado"],
    ]

    static func b25(_ key: String) -> String? {
        guard let row = b25T[key] else { return nil }
        switch language.resolved {
        case .arabic: return row[0]
        case .turkish: return row[1]
        case .french: return row[2]
        case .spanish: return row[3]
        default: return nil
        }
    }
}
