import Foundation

// Build 44: i24 Sports Pro (paywall, gentle locks, Pro widgets, calendar sync). Own namespace "pro." so a short
// word ("Monthly", "Active") never changes another screen's wording. Row = [ar, tr, fr, es]; English is the word
// after the namespace. Shared by the app and the widget extension.

/// Whether Pro is active on this phone, as the app last read it from the App Store (StoreKit 2 entitlements).
/// The widget extension reads it to show or lock the Pro widgets.
public enum ProFlag {
    public static let key = "i24.pro.active"
    public static var isPro: Bool { AppGroup.defaults.bool(forKey: key) }
}

extension L {
    static let b44T: [String: [String]] = [
        "pro.i24 Sports Pro": ["i24 Sports Pro", "i24 Sports Pro", "i24 Sports Pro", "i24 Sports Pro"],
        "pro.PRO": ["PRO", "PRO", "PRO", "PRO"],
        "pro.Get more from every game": ["استفد أكثر من كل مباراة", "Her maçtan daha fazlasını al", "Profitez davantage de chaque match", "Saca más de cada partido"],
        "pro.Instant alerts are part of Pro": ["التنبيهات الفورية من مزايا Pro", "Anlık bildirimler Pro'ya dahil", "Les alertes instantanées font partie de Pro", "Las alertas al instante son parte de Pro"],
        "pro.Pin more than one game with Pro": ["ثبّت أكثر من مباراة مع Pro", "Pro ile birden fazla maçı sabitle", "Épinglez plusieurs matchs avec Pro", "Fija más de un partido con Pro"],
        "pro.This widget is part of Pro": ["هذه الأداة من مزايا Pro", "Bu widget Pro'ya dahil", "Ce widget fait partie de Pro", "Este widget es parte de Pro"],
        "pro.App icons are part of Pro": ["أيقونات التطبيق من مزايا Pro", "Uygulama simgeleri Pro'ya dahil", "Les icônes de l'app font partie de Pro", "Los iconos de la app son parte de Pro"],
        "pro.Head-to-head stats are part of Pro": ["إحصائيات المواجهات المباشرة من مزايا Pro", "Karşılıklı maç istatistikleri Pro'ya dahil", "Les stats des confrontations font partie de Pro", "Las estadísticas cara a cara son parte de Pro"],
        "pro.Calendar sync is part of Pro": ["مزامنة التقويم من مزايا Pro", "Takvim eşitleme Pro'ya dahil", "La synchro avec le Calendrier fait partie de Pro", "La sincronización con Calendario es parte de Pro"],
        "pro.Season recap cards are part of Pro": ["بطاقات ملخص الموسم من مزايا Pro", "Sezon özeti kartları Pro'ya dahil", "Les cartes récap font partie de Pro", "Las tarjetas de resumen son parte de Pro"],
        "pro.Instant alerts for every team and player": ["تنبيهات فورية لكل فريق ولاعب", "Her takım ve oyuncu için anlık bildirimler", "Alertes instantanées pour chaque équipe et joueur", "Alertas al instante de cada equipo y jugador"],
        "pro.Goals, cards, subs, VAR and line-ups the moment they happen": ["الأهداف والبطاقات والتبديلات والفار والتشكيلات لحظة حدوثها", "Goller, kartlar, oyuncu değişiklikleri, VAR ve kadrolar anında", "Buts, cartons, changements, VAR et compos dès qu'ils arrivent", "Goles, tarjetas, cambios, VAR y alineaciones al momento"],
        "pro.Several live games on the Lock Screen": ["عدة مباريات مباشرة على شاشة القفل", "Kilit ekranında birden fazla canlı maç", "Plusieurs matchs en direct sur l'écran verrouillé", "Varios partidos en directo en la pantalla bloqueada"],
        "pro.Live Activities and the Dynamic Island for more than one game": ["الأنشطة المباشرة والجزيرة التفاعلية لأكثر من مباراة", "Birden fazla maç için Canlı Etkinlikler ve Dynamic Island", "Activités en direct et Dynamic Island pour plusieurs matchs", "Actividades en vivo y Dynamic Island para más de un partido"],
        "pro.Pro widgets": ["أدوات Pro", "Pro widget'lar", "Widgets Pro", "Widgets Pro"],
        "pro.Large, team and StandBy widgets": ["أدوات كبيرة وأدوات الفريق ووضع الانتظار", "Büyük, takım ve Bekleme modu widget'ları", "Widgets grand format, équipe et En veille", "Widgets grandes, de equipo y de modo En espera"],
        "pro.Head-to-head stats": ["إحصائيات المواجهات المباشرة", "Karşılıklı maç istatistikleri", "Stats des confrontations", "Estadísticas cara a cara"],
        "pro.Every previous meeting between the two teams": ["كل المواجهات السابقة بين الفريقين", "İki takımın önceki tüm maçları", "Toutes les confrontations entre les deux équipes", "Todos los enfrentamientos previos entre los dos equipos"],
        "pro.App icons": ["أيقونات التطبيق", "Uygulama simgeleri", "Icônes de l'app", "Iconos de la app"],
        "pro.Pick your own app icon": ["اختر أيقونة التطبيق التي تعجبك", "Kendi uygulama simgeni seç", "Choisissez votre icône", "Elige tu icono de la app"],
        "pro.Fixtures in your Calendar": ["المباريات في تقويمك", "Fikstür takviminde", "Les matchs dans votre Calendrier", "Los partidos en tu Calendario"],
        "pro.Your teams' upcoming games added to Calendar": ["تُضاف مباريات فرقك القادمة إلى التقويم", "Takımlarının yaklaşan maçları Takvim'e eklenir", "Les prochains matchs de vos équipes ajoutés au Calendrier", "Los próximos partidos de tus equipos en Calendario"],
        "pro.Season recap cards": ["بطاقات ملخص الموسم", "Sezon özeti kartları", "Cartes récap de la saison", "Tarjetas de resumen de temporada"],
        "pro.Share your team's month in one picture": ["شارك شهر فريقك في صورة واحدة", "Takımının ayını tek resimde paylaş", "Partagez le mois de votre équipe en une image", "Comparte el mes de tu equipo en una imagen"],
        "pro.Family Sharing": ["المشاركة العائلية", "Aile Paylaşımı", "Partage familial", "En familia"],
        "pro.Up to five family members with one purchase": ["حتى خمسة من أفراد العائلة بعملية شراء واحدة", "Tek satın alımla beş aile üyesine kadar", "Jusqu'à cinq membres de la famille avec un seul achat", "Hasta cinco familiares con una sola compra"],
        "pro.Monthly": ["شهري", "Aylık", "Mensuel", "Mensual"],
        "pro.Yearly": ["سنوي", "Yıllık", "Annuel", "Anual"],
        "pro.Lifetime": ["مدى الحياة", "Ömür boyu", "À vie", "De por vida"],
        "pro.Save %d%%": ["وفّر %d%%", "%%%d tasarruf", "Économisez %d %%", "Ahorra un %d %%"],
        "pro.One payment": ["دفعة واحدة", "Tek ödeme", "Un seul paiement", "Un solo pago"],
        "pro.%@ per month": ["%@ شهرياً", "Aylık %@", "%@ par mois", "%@ al mes"],
        "pro.%@ per year": ["%@ سنوياً", "Yıllık %@", "%@ par an", "%@ al año"],
        "pro.Start 7-day free trial": ["ابدأ التجربة المجانية لـ 7 أيام", "7 günlük ücretsiz denemeyi başlat", "Commencer l'essai gratuit de 7 jours", "Empezar la prueba gratis de 7 días"],
        "pro.Subscribe": ["اشترك", "Abone ol", "S'abonner", "Suscribirse"],
        "pro.Buy once": ["اشترِ مرة واحدة", "Bir kez satın al", "Acheter une fois", "Comprar una vez"],
        "pro.7 days free, then %@ per year.": ["7 أيام مجاناً، ثم %@ سنوياً.", "7 gün ücretsiz, ardından yıllık %@.", "7 jours gratuits, puis %@ par an.", "7 días gratis y luego %@ al año."],
        "pro.7 days free, then %@ per month.": ["7 أيام مجاناً، ثم %@ شهرياً.", "7 gün ücretsiz, ardından aylık %@.", "7 jours gratuits, puis %@ par mois.", "7 días gratis y luego %@ al mes."],
        "pro.Renews at %@ per year until cancelled.": ["يتجدد بسعر %@ سنوياً حتى الإلغاء.", "İptal edilene kadar yıllık %@ olarak yenilenir.", "Renouvelé à %@ par an jusqu'à résiliation.", "Se renueva a %@ al año hasta que lo canceles."],
        "pro.Renews at %@ per month until cancelled.": ["يتجدد بسعر %@ شهرياً حتى الإلغاء.", "İptal edilene kadar aylık %@ olarak yenilenir.", "Renouvelé à %@ par mois jusqu'à résiliation.", "Se renueva a %@ al mes hasta que lo canceles."],
        "pro.%@ once. No subscription.": ["%@ مرة واحدة. بدون اشتراك.", "Bir kez %@. Abonelik yok.", "%@ une seule fois. Sans abonnement.", "%@ una sola vez. Sin suscripción."],
        "pro.Payment is charged to your Apple Account when you confirm the purchase, or when the free trial ends. Subscriptions renew automatically at the same price unless cancelled at least 24 hours before the end of the current period. Manage or cancel any time in your Apple Account settings. Lifetime is a one-time purchase.":
            ["يُخصم المبلغ من حساب Apple عند تأكيد الشراء أو عند انتهاء التجربة المجانية. تتجدد الاشتراكات تلقائياً بنفس السعر ما لم تُلغَ قبل 24 ساعة على الأقل من نهاية الفترة الحالية. يمكنك الإدارة أو الإلغاء في أي وقت من إعدادات حساب Apple. خيار مدى الحياة شراء لمرة واحدة.",
             "Ödeme, satın alımı onayladığında veya ücretsiz deneme bittiğinde Apple Hesabından alınır. Abonelikler, mevcut dönemin bitiminden en az 24 saat önce iptal edilmezse aynı fiyatla otomatik yenilenir. İstediğin zaman Apple Hesabı ayarlarından yönetebilir veya iptal edebilirsin. Ömür boyu tek seferlik bir satın alımdır.",
             "Le paiement est prélevé sur votre compte Apple à la confirmation de l'achat, ou à la fin de l'essai gratuit. L'abonnement est renouvelé automatiquement au même prix sauf résiliation au moins 24 heures avant la fin de la période en cours. Gérez-le ou résiliez-le à tout moment dans les réglages de votre compte Apple. L'option À vie est un achat unique.",
             "El pago se carga a tu cuenta de Apple al confirmar la compra o cuando termina la prueba gratis. La suscripción se renueva automáticamente al mismo precio salvo que la canceles al menos 24 horas antes del final del periodo actual. Puedes gestionarla o cancelarla cuando quieras en los ajustes de tu cuenta de Apple. De por vida es una compra única."],
        "pro.Restore purchases": ["استعادة المشتريات", "Satın alımları geri yükle", "Restaurer les achats", "Restaurar compras"],
        "pro.Manage subscription": ["إدارة الاشتراك", "Aboneliği yönet", "Gérer l'abonnement", "Gestionar suscripción"],
        "pro.Pro is active": ["Pro مفعّل", "Pro etkin", "Pro est actif", "Pro está activo"],
        "pro.Thank you for supporting i24 Sports.": ["شكراً لدعمك i24 Sports.", "i24 Sports'u desteklediğin için teşekkürler.", "Merci de soutenir i24 Sports.", "Gracias por apoyar i24 Sports."],
        "pro.Pro isn't available right now. Please try again later.": ["Pro غير متاح الآن. حاول مرة أخرى لاحقاً.", "Pro şu anda kullanılamıyor. Lütfen daha sonra tekrar dene.", "Pro n'est pas disponible pour le moment. Réessayez plus tard.", "Pro no está disponible ahora. Inténtalo más tarde."],
        "pro.Try again": ["حاول مرة أخرى", "Tekrar dene", "Réessayer", "Reintentar"],
        "pro.Waiting for approval. Pro turns on as soon as it's approved.": ["بانتظار الموافقة. سيُفعَّل Pro فور الموافقة.", "Onay bekleniyor. Onaylanınca Pro hemen açılır.", "En attente d'approbation. Pro s'active dès qu'il est approuvé.", "Esperando aprobación. Pro se activa en cuanto se apruebe."],
        "pro.The purchase didn't go through. Please try again.": ["لم تتم عملية الشراء. حاول مرة أخرى.", "Satın alma tamamlanamadı. Lütfen tekrar dene.", "L'achat n'a pas abouti. Réessayez.", "La compra no se completó. Inténtalo de nuevo."],
        "pro.The purchase could not be verified.": ["تعذّر التحقق من عملية الشراء.", "Satın alma doğrulanamadı.", "L'achat n'a pas pu être vérifié.", "No se pudo verificar la compra."],
        "pro.No purchases to restore on this Apple Account.": ["لا توجد مشتريات لاستعادتها على حساب Apple هذا.", "Bu Apple Hesabında geri yüklenecek satın alım yok.", "Aucun achat à restaurer sur ce compte Apple.", "No hay compras que restaurar en esta cuenta de Apple."],
        "pro.Free alerts: the final score of %@. Pro adds goals, cards, subs, VAR and line-ups for every team and player.": ["التنبيهات المجانية: النتيجة النهائية لـ %@. يضيف Pro الأهداف والبطاقات والتبديلات والفار والتشكيلات لكل فريق ولاعب.", "Ücretsiz bildirimler: %@ maç sonucu. Pro her takım ve oyuncu için goller, kartlar, değişiklikler, VAR ve kadroları ekler.", "Alertes gratuites : le score final de %@. Pro ajoute buts, cartons, changements, VAR et compos pour chaque équipe et joueur.", "Alertas gratis: el resultado final de %@. Pro añade goles, tarjetas, cambios, VAR y alineaciones de cada equipo y jugador."],
        "pro.Free alerts: the final score of your first team. Pro adds goals, cards, subs, VAR and line-ups for every team and player.": ["التنبيهات المجانية: النتيجة النهائية لفريقك الأول. يضيف Pro الأهداف والبطاقات والتبديلات والفار والتشكيلات لكل فريق ولاعب.", "Ücretsiz bildirimler: ilk takımının maç sonucu. Pro her takım ve oyuncu için goller, kartlar, değişiklikler, VAR ve kadroları ekler.", "Alertes gratuites : le score final de votre première équipe. Pro ajoute buts, cartons, changements, VAR et compos pour chaque équipe et joueur.", "Alertas gratis: el resultado final de tu primer equipo. Pro añade goles, tarjetas, cambios, VAR y alineaciones de cada equipo y jugador."],
        "pro.Unlock Pro": ["افتح Pro", "Pro'yu aç", "Débloquer Pro", "Desbloquear Pro"],
        "pro.Part of Pro": ["من مزايا Pro", "Pro'ya dahil", "Inclus dans Pro", "Incluido en Pro"],
        "pro.Unlock in the app": ["افتحها من التطبيق", "Uygulamadan aç", "Débloquez dans l'app", "Desbloquéalo en la app"],
        "pro.Active": ["مفعّل", "Etkin", "Actif", "Activo"],
        "pro.Try Pro free for 7 days": ["جرّب Pro مجاناً لمدة 7 أيام", "Pro'yu 7 gün ücretsiz dene", "Essayez Pro gratuitement pendant 7 jours", "Prueba Pro gratis 7 días"],
        "pro.Family Sharing included": ["تشمل المشاركة العائلية", "Aile Paylaşımı dahil", "Partage familial inclus", "Incluye En familia"],
    ]

    /// `pro.` + English from the b44 table in the app language; English (and any missing row) = the text itself.
    public static func pro(_ en: String) -> String {
        guard let row = b44T["pro." + en] else { return en }
        switch language.resolved {
        case .arabic: return row[0]
        case .turkish: return row[1]
        case .french: return row[2]
        case .spanish: return row[3]
        default: return en
        }
    }

    public static func proF(_ en: String, _ args: CVarArg...) -> String {
        String(format: pro(en), arguments: args)
    }
}
