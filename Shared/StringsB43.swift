import Foundation

// Build 43: labels of the new Trophy cabinet (tc.*) and the US transaction cards (mv.*), each in its own namespace so a
// short word ("League", "In", "Trade") never changes another screen's wording. Row = [ar, tr, fr, es]; English is the
// word after the namespace.
extension L {
    static let b43T: [String: [String]] = [
        "tc.Continental": ["قارية", "Kıtasal", "Continental", "Continental"],
        "tc.League": ["الدوري", "Lig", "Championnat", "Liga"],
        "tc.Cups": ["الكؤوس", "Kupalar", "Coupes", "Copas"],
        "tc.International": ["دولية", "Uluslararası", "International", "Internacional"],
        "tc.Individual awards": ["جوائز فردية", "Bireysel ödüller", "Distinctions individuelles", "Premios individuales"],
        "tc.Show all (%d)": ["عرض الكل (%d)", "Tümünü göster (%d)", "Tout afficher (%d)", "Ver todo (%d)"],
        "mv.Signed": ["تعاقد", "İmzaladı", "Signé", "Firmado"],
        "mv.Re-signed": ["تجديد", "Yeniden imzaladı", "Prolongé", "Renovado"],
        "mv.Extension": ["تمديد عقد", "Sözleşme uzatma", "Prolongation", "Extensión"],
        "mv.10-day": ["عقد 10 أيام", "10 günlük", "Contrat 10 jours", "Contrato de 10 días"],
        "mv.Two-way": ["عقد ثنائي", "İki yönlü", "Contrat two-way", "Contrato dual"],
        "mv.Waived": ["استغناء", "Serbest bırakıldı", "Placé en waivers", "Cortado"],
        "mv.Released": ["إنهاء عقد", "Sözleşmesi feshedildi", "Libéré", "Liberado"],
        "mv.Trade": ["صفقة تبادل", "Takas", "Échange", "Traspaso"],
        "mv.Claimed": ["ضم من الاستغناء", "Listeden alındı", "Réclamé", "Reclamado"],
        "mv.Injured list": ["قائمة المصابين", "Sakatlar listesi", "Liste des blessés", "Lista de lesionados"],
        "mv.Activated": ["عودة للقائمة", "Aktif edildi", "Activé", "Activado"],
        "mv.Assigned": ["إرسال للرديف", "Alt takıma gönderildi", "Assigné", "Asignado"],
        "mv.Recalled": ["استدعاء", "Geri çağrıldı", "Rappelé", "Convocado"],
        "mv.Suspended": ["إيقاف", "Ceza aldı", "Suspendu", "Suspendido"],
        "mv.Retired": ["اعتزال", "Emekli oldu", "Retraité", "Retirado"],
        "mv.Roster move": ["تغيير في القائمة", "Kadro hamlesi", "Mouvement d'effectif", "Movimiento de plantilla"],
        "mv.In": ["قادم", "Gelen", "Arrivée", "Llega"],
        "mv.Out": ["مغادر", "Giden", "Départ", "Sale"],
    ]

    /// `ns` + `word` from the b43 table in the app language; English (and any missing row) = the word itself.
    static func b43(_ ns: String, _ word: String) -> String {
        guard let row = b43T[ns + word] else { return word }
        switch language.resolved {
        case .arabic: return row[0]
        case .turkish: return row[1]
        case .french: return row[2]
        case .spanish: return row[3]
        default: return word
        }
    }

    static func b43f(_ ns: String, _ format: String, _ n: Int) -> String {
        String(format: b43(ns, format), n)
    }
}
