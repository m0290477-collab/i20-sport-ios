import Foundation

// Build 24 (owner): Privacy Policy and Terms of Use in Turkish, French and Spanish,
// translated from PolicyView.privacyEn / termsEn (same sections, same meaning).
extension PolicyView {
    static func privacy(_ l: AppLanguage) -> [(String, String)] {
        switch l.resolved {
        case .arabic: privacyAr
        case .turkish: privacyTr
        case .french: privacyFr
        case .spanish: privacyEs
        default: privacyEn
        }
    }
    static func terms(_ l: AppLanguage) -> [(String, String)] {
        switch l.resolved {
        case .arabic: termsAr
        case .turkish: termsTr
        case .french: termsFr
        case .spanish: termsEs
        default: termsEn
        }
    }

    static let privacyTr: [(String, String)] = [
        ("Biz kimiz", "i24 Sports, telefonlar için bir spor skorları uygulamasıdır. Bu politika, uygulamanın ve kendi sunucumuzun neleri işlediğini ve neleri asla yapmadığını açıklar."),
        ("Hesap yok", "Hiçbir zaman hesap oluşturmaz veya oturum açmazsın. Uygulama adını, e-postanı, telefon numaranı veya konumunu asla sormaz."),
        ("Telefonunda kalanlar", "Takip ettiğin takımlar ve ligler, dil, spoiler ayarları, bildirim tercihleri, bilgi yarışması puanları ve uygulama simgesi seçimin yalnızca telefonunda, uygulamanın içinde saklanır."),
        ("Sunucumuzun aldıkları", "Bildirimleri açarsan uygulama kendi sunucumuza anonim bir anlık bildirim kodu (telefonun bildirim hizmetinden gelen ve bu uygulamaya bildirim iletmemizi sağlayan rastgele bir kod) ve neler için bildirim istediğini gönderir: takımlar, ligler veya maçlar, olay türleri, sesler ve sessiz saatler. Bir skoru Kilit Ekranı'na sabitlersen o maçın Canlı Etkinlik kodu da aynı şekilde gönderilir. Telefon başına bir kez kullanılan özellikler (taraftar puanları ve an tepkileri) ve skor tahminlerini saklamak için rastgele bir kurulum kimliği kullanılır. Bunların hiçbiri seni tanımlamaz."),
        ("Ne kadar saklanır", "Maç bildirimleri maç bitince otomatik olarak silinir. Diğer bildirim tercihleri sen kapatana, uygulamayı silene ya da bildirim hizmeti kodun artık geçerli olmadığını söyleyene kadar saklanır; o noktada kaldırılır."),
        ("Skorlar ve istatistikler", "Skorlar, istatistikler ve görseller herkese açık spor veri hizmetlerinden alınır. Bu istekler kişisel bilgi içermez."),
        ("Reklam yok, takip yok", "i24 Sports reklam göstermez, analiz veya takip SDK'sı kullanmaz, seni uygulamalar ya da web siteleri arasında izlemez ve verileri asla reklamcılara veya veri simsarlarına satmaz ya da paylaşmaz."),
        ("Çocuklar", "Uygulama her yaşa uygundur ve bilerek kimseden kişisel bilgi toplamaz."),
        ("Seçimlerin", "Bildirimleri Ayarlar → Bildirimler'den kapat ya da tek bir aboneliği kaydırarak kaldır. Uygulamayı silmek telefonunda saklanan her şeyi kaldırır; sunucumuzdaki kodlar çalışmaz hâle gelir ve silinir."),
        ("Değişiklikler", "Bu politika değişirse yeni sürüm, yeni yürürlük tarihiyle uygulamada görünür."),
        ("İletişim", "Gizlilikle ilgili sorular: support@i24i.com"),
    ]
    static let termsTr: [(String, String)] = [
        ("i24 Sports'u kullanmak", "i24 Sports kişisel ve ticari olmayan kullanım için ücretsizdir. Uygulamayı kullanarak bu koşulları kabul etmiş olursun."),
        ("Yalnızca bilgi amaçlı", "Skorlar, istatistikler ve diğer rakamlar bilgi ve eğlence amacıyla gösterilir. Gecikmeli veya hatalı olabilirler. Hiçbir mali karar için bunlara güvenme."),
        ("Bahis ve para yok", "Uygulamada bahis, ödeme veya ödül yoktur. Bilgi yarışması ve tahmin oyunları yalnızca eğlence içindir."),
        ("Adil kullanım", "Uygulamayı veya sunucumuzu kötüye kullanma; örneğin otomatik veri kazıma, aşırı yük bindirme veya diğer kullanıcılara müdahale etme."),
        ("İçerik ve markalar", "Takım adları, armalar ve turnuva adları sahiplerine aittir ve yalnızca takımları ve turnuvaları tanımlamak için kullanılır. Efsane fotoğrafları ücretsiz lisanslarıyla kullanılır ve Emeği geçenler ve lisanslar bölümünde belirtilir. Kupa çizimleri kendi genel tasarımlarımızdır."),
        ("Garanti yok", "Uygulama olduğu gibi, hiçbir garanti olmaksızın sunulur. Yasaların izin verdiği ölçüde, kullanımından doğan kayıplardan sorumlu değiliz."),
        ("Değişiklikler", "Uygulamayı ve bu koşulları güncelleyebiliriz. Güncel sürüm her zaman uygulamada bulunur."),
        ("İletişim", "support@i24i.com"),
    ]

    static let privacyFr: [(String, String)] = [
        ("Qui nous sommes", "i24 Sports est une application de scores sportifs pour téléphone. Cette politique explique ce que l'app et notre propre serveur traitent, et ce qu'ils ne font jamais."),
        ("Aucun compte", "Tu ne crées jamais de compte et ne te connectes jamais. L'app ne demande jamais ton nom, ton e-mail, ton numéro de téléphone ni ta position."),
        ("Ce qui reste sur ton téléphone", "Tes équipes et ligues suivies, ta langue, tes réglages anti-spoiler, tes choix d'alertes, tes scores de quiz et l'icône choisie sont stockés uniquement sur ton téléphone, dans l'app."),
        ("Ce que reçoit notre serveur", "Si tu actives les alertes, l'app envoie à notre propre serveur un jeton push anonyme (un code aléatoire du service de notifications du téléphone qui nous permet d'envoyer une notification à cette app), avec ce pour quoi tu veux être alerté : équipes, ligues ou matchs, types d'événements, sons et heures calmes. Si tu épingles un score sur l'écran verrouillé, un jeton d'Activité en direct pour ce match est envoyé de la même façon. Un identifiant d'installation aléatoire sert aux fonctions limitées à un téléphone (notes des supporters, réactions) et à conserver tes pronostics. Rien de tout cela ne t'identifie."),
        ("Durée de conservation", "Les alertes de match sont supprimées automatiquement après la fin du match. Les autres choix d'alertes sont conservés jusqu'à ce que tu les désactives, que tu supprimes l'app ou que le service push nous indique que le jeton n'est plus valide ; il est alors supprimé."),
        ("Scores et statistiques", "Les scores, statistiques et images proviennent de services publics de données sportives. Ces requêtes ne contiennent aucune information personnelle."),
        ("Ni pub, ni pistage", "i24 Sports n'affiche aucune publicité, n'utilise aucun SDK d'analyse ou de pistage, ne te suit pas entre apps ou sites web et ne vend ni ne partage jamais de données avec des annonceurs ou des courtiers en données."),
        ("Enfants", "L'app convient à tous les âges et ne collecte sciemment aucune information personnelle auprès de quiconque."),
        ("Tes choix", "Désactive les alertes dans Réglages → Notifications, ou supprime un abonnement en le balayant. Supprimer l'app efface tout ce qui est stocké sur ton téléphone ; les jetons sur notre serveur cessent de fonctionner et sont supprimés."),
        ("Modifications", "Si cette politique change, la nouvelle version apparaîtra dans l'app avec une nouvelle date d'effet."),
        ("Contact", "Questions sur la confidentialité : support@i24i.com"),
    ]
    static let termsFr: [(String, String)] = [
        ("Utiliser i24 Sports", "i24 Sports est gratuit pour un usage personnel et non commercial. En utilisant l'app, tu acceptes ces conditions."),
        ("À titre d'information", "Les scores, statistiques et autres chiffres sont affichés à titre d'information et de divertissement. Ils peuvent être retardés ou inexacts. Ne t'en sers pas pour une décision financière."),
        ("Ni paris ni argent", "L'app ne propose ni paris, ni paiements, ni prix. Le quiz et les pronostics sont uniquement pour le plaisir."),
        ("Usage loyal", "N'utilise pas l'app ou notre serveur de façon abusive, par exemple par extraction automatisée, surcharge ou en gênant d'autres utilisateurs."),
        ("Contenus et marques", "Les noms d'équipes, écussons et noms de compétitions appartiennent à leurs propriétaires et ne servent qu'à identifier équipes et compétitions. Les photos des légendes sont utilisées sous licence libre, créditées dans Crédits et licences. Les illustrations de trophées sont nos propres dessins génériques."),
        ("Aucune garantie", "L'app est fournie telle quelle, sans garantie d'aucune sorte. Dans les limites permises par la loi, nous ne sommes pas responsables des pertes liées à son utilisation."),
        ("Modifications", "Nous pouvons mettre à jour l'app et ces conditions. La version en vigueur est toujours disponible dans l'app."),
        ("Contact", "support@i24i.com"),
    ]

    static let privacyEs: [(String, String)] = [
        ("Quiénes somos", "i24 Sports es una app de resultados deportivos para teléfonos. Esta política explica qué gestionan la app y nuestro propio servidor, y qué no hacen nunca."),
        ("Sin cuenta", "Nunca creas una cuenta ni inicias sesión. La app nunca te pide tu nombre, correo, número de teléfono ni ubicación."),
        ("Lo que se queda en tu teléfono", "Tus equipos y ligas seguidos, el idioma, los ajustes sin spoilers, las alertas elegidas, las puntuaciones del quiz y el icono elegido se guardan solo en tu teléfono, dentro de la app."),
        ("Lo que recibe nuestro servidor", "Si activas las alertas, la app envía a nuestro propio servidor un token push anónimo (un código aleatorio del servicio de notificaciones del teléfono que nos permite enviar una notificación a esta app), junto con aquello sobre lo que quieres recibir avisos: equipos, ligas o partidos, tipos de evento, sonidos y horas de silencio. Si fijas un resultado en la pantalla bloqueada, se envía igual un token de Actividad en vivo de ese partido. Un identificador de instalación aleatorio se usa para funciones de una por teléfono (valoraciones y reacciones) y para guardar tus pronósticos. Nada de esto te identifica."),
        ("Cuánto tiempo se guarda", "Las alertas de un partido se borran automáticamente al terminar. Las demás preferencias se guardan hasta que las desactives, borres la app o el servicio push nos indique que el token ya no es válido; en ese momento se elimina."),
        ("Resultados y estadísticas", "Los resultados, estadísticas e imágenes se obtienen de servicios públicos de datos deportivos. Estas solicitudes no contienen información personal."),
        ("Sin anuncios ni rastreo", "i24 Sports no muestra anuncios, no usa SDK de analítica ni de rastreo, no te sigue entre apps o webs y nunca vende ni comparte datos con anunciantes o intermediarios de datos."),
        ("Menores", "La app es apta para todas las edades y no recoge a sabiendas información personal de nadie."),
        ("Tus opciones", "Desactiva las alertas en Ajustes → Notificaciones o quita una suscripción deslizándola. Borrar la app elimina todo lo guardado en tu teléfono; los tokens en nuestro servidor dejan de funcionar y se eliminan."),
        ("Cambios", "Si esta política cambia, la nueva versión aparecerá en la app con una nueva fecha de entrada en vigor."),
        ("Contacto", "Preguntas sobre privacidad: support@i24i.com"),
    ]
    static let termsEs: [(String, String)] = [
        ("Usar i24 Sports", "i24 Sports es gratis para uso personal y no comercial. Al usar la app aceptas estas condiciones."),
        ("Solo informativo", "Los resultados, estadísticas y demás cifras se muestran con fines informativos y de entretenimiento. Pueden llegar con retraso o contener errores. No te bases en ellos para ninguna decisión financiera."),
        ("Sin apuestas ni dinero", "La app no tiene apuestas, pagos ni premios. El quiz y los pronósticos son solo para divertirse."),
        ("Uso justo", "No hagas un mal uso de la app ni de nuestro servidor, por ejemplo con extracción automatizada, sobrecargándolo o interfiriendo con otros usuarios."),
        ("Contenido y marcas", "Los nombres de equipos, escudos y nombres de competiciones pertenecen a sus dueños y solo se usan para identificar equipos y competiciones. Las fotos de leyendas se usan bajo licencias libres, acreditadas en Créditos y licencias. Las ilustraciones de trofeos son diseños genéricos propios."),
        ("Sin garantía", "La app se ofrece tal cual, sin garantías de ningún tipo. En la medida en que lo permita la ley, no somos responsables de las pérdidas derivadas de su uso."),
        ("Cambios", "Podemos actualizar la app y estas condiciones. La versión vigente siempre está disponible en la app."),
        ("Contacto", "support@i24i.com"),
    ]

}
