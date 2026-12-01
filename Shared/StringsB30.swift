import Foundation

// Build 30: strings added in build 30 (live pitch, onboarding alert types), one row per key with all four
// translations (English is the key). Looked up first, so a key here may also exist in an older table.
extension L {
    /// key → [ar, tr, fr, es]
    static let b30T: [String: [String]] = [
        // Live pitch
        "Attacking momentum": ["الزخم الهجومي", "Hücum momentumu", "Dynamique offensive", "Impulso ofensivo"],
        "Built from live momentum, shots and match events. Not player tracking.":
            ["مبنية من الزخم المباشر والتسديدات وأحداث المباراة، وليست تتبعاً للاعبين.",
             "Canlı momentum, şutlar ve maç olaylarından oluşturulur. Oyuncu takibi değildir.",
             "Construit à partir de la dynamique en direct, des tirs et des faits de match. Pas de suivi des joueurs.",
             "Hecho con el impulso en directo, los tiros y los hechos del partido. No es seguimiento de jugadores."],
        "Key events": ["الأحداث الأبرز", "Önemli anlar", "Faits marquants", "Momentos clave"],
        "Opens the live pitch": ["يفتح الملعب المباشر", "Canlı sahayı açar", "Ouvre le terrain en direct", "Abre el campo en directo"],
        "Partial data": ["بيانات جزئية", "Kısmi veri", "Données partielles", "Datos parciales"],
        "Partial data: this match only sends %@ so far. Not player tracking.":
            ["بيانات جزئية: هذه المباراة ترسل %@ فقط حتى الآن، وليست تتبعاً للاعبين.",
             "Kısmi veri: bu maç şimdilik yalnızca %@ gönderiyor. Oyuncu takibi değildir.",
             "Données partielles : ce match n'envoie pour l'instant que %@. Pas de suivi des joueurs.",
             "Datos parciales: este partido solo envía %@ por ahora. No es seguimiento de jugadores."],
        "momentum": ["الزخم", "momentum", "la dynamique", "el impulso"],
        "shots": ["التسديدات", "şutlar", "les tirs", "los tiros"],
        "events": ["الأحداث", "olaylar", "les faits de match", "los hechos del partido"],
        "Pressure zone": ["منطقة الضغط", "Baskı bölgesi", "Zone de pression", "Zona de presión"],
        "Shots %d (%d on target)": ["التسديدات %d (%d على المرمى)", "Şut %d (%d isabetli)", "Tirs %d (%d cadrés)", "Tiros %d (%d a puerta)"],
        "Shots %d – %d": ["التسديدات %d – %d", "Şutlar %d – %d", "Tirs %d – %d", "Tiros %d – %d"],
        // Onboarding → Notifications (alert types)
        "Alerts you get": ["التنبيهات التي تصلك", "Aldığın bildirimler", "Vos alertes", "Tus alertas"],
        "Line-ups": ["التشكيلات", "Kadrolar", "Compositions", "Alineaciones"],
        "Scorer, minute and score": ["الهدّاف والدقيقة والنتيجة", "Golcü, dakika ve skor", "Buteur, minute et score", "Goleador, minuto y marcador"],
        "The final score": ["النتيجة النهائية", "Maç sonucu", "Le score final", "El resultado final"],
        "Alerts use your phone's standard notification sound.":
            ["تستخدم التنبيهات صوت الإشعارات العادي في هاتفك.", "Bildirimler telefonunun standart bildirim sesini kullanır.",
             "Les alertes utilisent le son de notification standard de votre téléphone.", "Las alertas usan el sonido de notificación estándar de tu teléfono."],
    ]

    static func b30(_ key: String) -> String? {
        guard let row = b30T[key] else { return nil }
        switch language.resolved {
        case .arabic: return row[0]
        case .turkish: return row[1]
        case .french: return row[2]
        case .spanish: return row[3]
        default: return nil
        }
    }
}
