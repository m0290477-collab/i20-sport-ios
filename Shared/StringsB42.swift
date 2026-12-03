import Foundation

// Build 42: injuries, leaders, insights, standings headers, split layout, clips. key (English) → [ar, tr, fr, es].
extension L {
    static let b42T: [String: [String]] = [
        // counted nouns (Plural)
        "%d apps": ["%d مباراة", "%d maç", "%d matchs", "%d partidos"],
        "1 app": ["مباراة واحدة", "1 maç", "1 match", "1 partido"],
        // injuries (Injuries42.swift)
        "Back ~%@": ["يعود ~%@", "Dönüş ~%@", "Retour ~%@", "Vuelve ~%@"],
        "Back: %@": ["العودة: %@", "Dönüş: %@", "Retour : %@", "Vuelta: %@"],
        "Injured reserve": ["قائمة الإصابات الطويلة", "Sakatlar listesi", "Liste des blessés", "Lista de lesionados"],
        "Out for season": ["غائب حتى نهاية الموسم", "Sezonu kapattı", "Forfait pour la saison", "Baja para la temporada"],
        "Day-to-day": ["يُقيَّم يومياً", "Günlük takip", "Au jour le jour", "Día a día"],
        "Probable": ["مرجّح مشاركته", "Muhtemel", "Probable", "Probable"],
        "Will miss this game": ["سيغيب عن هذه المباراة", "Bu maçı kaçıracak", "Manquera ce match", "Se perderá este partido"],
        "Long-term list, misses several games": ["قائمة طويلة الأمد، يغيب عدة مباريات", "Uzun süreli liste, birkaç maç yok", "Liste longue durée, manque plusieurs matchs", "Lista de larga duración, se pierde varios partidos"],
        "Misses the rest of the season": ["يغيب بقية الموسم", "Sezonun geri kalanında yok", "Manque le reste de la saison", "Se pierde el resto de la temporada"],
        "Unlikely to play": ["مشاركته غير مرجّحة", "Oynaması zor", "Peu probable qu'il joue", "Difícil que juegue"],
        "May or may not play": ["قد يشارك وقد لا يشارك", "Oynayabilir de oynamayabilir de", "Peut jouer ou non", "Puede jugar o no"],
        "Checked day by day": ["تُقيَّم حالته يوماً بيوم", "Her gün kontrol ediliyor", "Évalué au jour le jour", "Se evalúa día a día"],
        "Likely to play": ["مرجّح أن يلعب", "Oynaması bekleniyor", "Devrait jouer", "Probablemente juegue"],
        "Banned for this game": ["موقوف في هذه المباراة", "Bu maçta cezalı", "Suspendu pour ce match", "Sancionado para este partido"],
        // injury parts (the feed's words)
        "inj.Hamstring": ["أوتار الركبة", "Arka adale", "Ischio-jambiers", "Isquiotibiales"],
        "inj.Knee": ["الركبة", "Diz", "Genou", "Rodilla"],
        "inj.Ankle": ["الكاحل", "Ayak bileği", "Cheville", "Tobillo"],
        "inj.Achilles": ["وتر أخيل", "Aşil", "Achille", "Aquiles"],
        "inj.Shoulder": ["الكتف", "Omuz", "Épaule", "Hombro"],
        "inj.Foot": ["القدم", "Ayak", "Pied", "Pie"],
        "inj.Back": ["الظهر", "Sırt", "Dos", "Espalda"],
        "inj.Concussion": ["ارتجاج", "Beyin sarsıntısı", "Commotion cérébrale", "Conmoción"],
        "inj.Hip": ["الورك", "Kalça", "Hanche", "Cadera"],
        "inj.Groin": ["الفخذ الداخلي", "Kasık", "Aine", "Ingle"],
        "inj.Calf": ["ربلة الساق", "Baldır", "Mollet", "Gemelo"],
        "inj.Illness": ["مرض", "Hastalık", "Maladie", "Enfermedad"],
        "inj.Wrist": ["الرسغ", "Bilek", "Poignet", "Muñeca"],
        "inj.Hand": ["اليد", "El", "Main", "Mano"],
        "inj.Elbow": ["المرفق", "Dirsek", "Coude", "Codo"],
        "inj.Neck": ["الرقبة", "Boyun", "Cou", "Cuello"],
        "inj.Quadriceps": ["عضلة الفخذ الأمامية", "Ön adale", "Quadriceps", "Cuádriceps"],
        "inj.Thigh": ["الفخذ", "Uyluk", "Cuisse", "Muslo"],
        "inj.Toe": ["إصبع القدم", "Ayak parmağı", "Orteil", "Dedo del pie"],
        "inj.Ribs": ["الأضلاع", "Kaburgalar", "Côtes", "Costillas"],
        "inj.Finger": ["الإصبع", "Parmak", "Doigt", "Dedo"],
        "inj.Chest": ["الصدر", "Göğüs", "Poitrine", "Pecho"],
        "inj.Abdomen": ["البطن", "Karın", "Abdomen", "Abdomen"],
        "inj.Personal": ["أسباب شخصية", "Kişisel", "Raisons personnelles", "Motivos personales"],
        "inj.Sprain": ["التواء", "Burkulma", "Entorse", "Esguince"],
        "inj.Strain": ["شد عضلي", "Zorlanma", "Élongation", "Distensión"],
        "inj.Fracture": ["كسر", "Kırık", "Fracture", "Fractura"],
        "inj.Torn": ["تمزق", "Yırtık", "Déchirure", "Rotura"],
        "inj.Surgery": ["جراحة", "Ameliyat", "Opération", "Cirugía"],
        "inj.Left": ["يسار", "Sol", "Gauche", "Izquierda"],
        "inj.Right": ["يمين", "Sağ", "Droite", "Derecha"],
        "inj.Leg": ["الساق", "Bacak", "Jambe", "Pierna"],
        "inj.Arm": ["الذراع", "Kol", "Bras", "Brazo"],
        // leaders (Leaders42.swift) — short stat units
        "unit.comp": ["إكمال", "isabet", "réussies", "completos"],
        "unit.yds": ["ياردة", "yarda", "yds", "yds"],
        "unit.TD": ["تاتشداون", "TD", "TD", "TD"],
        "unit.INT": ["اعتراض", "INT", "INT", "INT"],
        "unit.car": ["ركضة", "koşu", "courses", "acarreos"],
        "unit.rec": ["استلام", "yakalama", "récept.", "recep."],
        "unit.pts": ["نقطة", "sayı", "pts", "pts"],
        "unit.reb": ["متابعة", "ribaund", "rebonds", "rebotes"],
        "unit.ast": ["تمريرة", "asist", "passes", "asist."],
        "unit.stl": ["قطع", "top çalma", "interc.", "robos"],
        "unit.blk": ["صد", "blok", "contres", "tapones"],
        "unit.sacks": ["إسقاط", "sack", "sacks", "capturas"],
        "unit.tkl": ["تدخل", "müdahale", "plaquages", "placajes"],
        "unit.min": ["د", "dk", "min", "min"],
        // basketball box score headers (b42, owner 16:30)
        "bx.MIN": ["د", "DK", "MIN", "MIN"],
        "bx.PTS": ["نقاط", "SAY", "PTS", "PTS"],
        "bx.REB": ["ريباوند", "RİB", "REB", "REB"],
        "bx.AST": ["تمريرات", "AST", "PD", "AST"],
        "bx.STL": ["قطع", "TÇ", "INT", "ROB"],
        "bx.BLK": ["صد", "BLK", "CTR", "TAP"],
        "bx.FGM": ["رميات ناجحة", "İSB", "TR", "TCA"],
        "bx.FGA": ["رميات", "DEN", "TT", "TCI"],
        "bx.FG%": ["نسبة الرميات", "İS%", "TR%", "TC%"],
        "bx.3PM": ["ثلاثيات ناجحة", "3SB", "3PR", "T3A"],
        "bx.3PA": ["ثلاثيات", "3DN", "3PT", "T3I"],
        "bx.3P%": ["نسبة الثلاثيات", "3S%", "3P%", "T3%"],
        "bx.FTM": ["رميات حرة ناجحة", "SAB", "LFR", "TLA"],
        "bx.FTA": ["رميات حرة", "SAD", "LFT", "TLI"],
        "bx.FT%": ["نسبة الحرة", "SA%", "LF%", "TL%"],
        "bx.OREB": ["ريباوند هجومي", "HRİB", "RO", "REBO"],
        "bx.DREB": ["ريباوند دفاعي", "SRİB", "RD", "REBD"],
        "bx.TOV": ["كرات ضائعة", "TK", "BP", "PÉR"],
        "bx.PF": ["أخطاء", "FAUL", "FP", "FP"],
        "bx.+/-": ["+/-", "+/-", "+/-", "+/-"],
        // box score (b42, owner IMG_9207)
        "Totals": ["المجموع", "Toplam", "Totaux", "Totales"],
        // insights / split / clips
        "Before the match": ["قبل المباراة", "Maç öncesi", "Avant le match", "Antes del partido"],
        "Pick a game to see it here": ["اختر مباراة لتظهر هنا", "Burada görmek için bir maç seç", "Choisis un match pour l'afficher ici", "Elige un partido para verlo aquí"],
        "Video soon": ["الفيديو قريباً", "Video yakında", "Vidéo bientôt", "Vídeo pronto"],
        // standings column headers (StandingsCard.header) — short forms
        "col.GP": ["لعب", "O", "J", "PJ"],
        "col.MP": ["لعب", "O", "J", "PJ"],
        "col.W": ["ف", "G", "V", "G"],
        "col.D": ["ت", "B", "N", "E"],
        "col.T": ["ت", "B", "N", "E"],
        "col.L": ["خ", "M", "D", "P"],
        "col.GD": ["فارق", "AV", "Diff", "DG"],
        "col.F": ["له", "AG", "BP", "GF"],
        "col.A": ["عليه", "YG", "BC", "GC"],
        "col.GF": ["له", "AG", "BP", "GF"],
        "col.GA": ["عليه", "YG", "BC", "GC"],
        "col.PTS": ["نقاط", "P", "Pts", "Pts"],
        "col.P": ["نقاط", "P", "Pts", "Pts"],
        "col.PCT": ["نسبة", "Yzd", "%V", "%V"],
        "col.GB": ["فارق", "Fark", "Écart", "Dif"],
        "col.L10": ["آخر 10", "Son 10", "10 der.", "Últ. 10"],
        "col.STRK": ["سلسلة", "Seri", "Série", "Racha"],
        "col.HOME": ["أرضه", "İç", "Dom.", "Local"],
        "col.AWAY": ["خارجه", "Dış", "Ext.", "Visit."],
        "col.OTL": ["خ.إض", "UM", "DP", "PP"],
        "col.OT": ["إضافي", "Uzt", "Prol.", "Prór."],
        "col.ROW": ["ف.أص", "NG", "VR", "VR"],
        "col.RW": ["ف.أص", "NG", "VR", "VR"],
        "col.SOW": ["ف.تر", "PG", "VTB", "VP"],
        "col.SOL": ["خ.تر", "PM", "DTB", "DP"],
        "col.PF": ["له", "AS", "PP", "PF"],
        "col.PA": ["عليه", "YS", "PC", "PC"],
        "col.DIFF": ["فارق", "Fark", "Diff", "Dif"],
        "col.PD": ["فارق", "Fark", "Diff", "Dif"],
        "col.CONF": ["المؤتمر", "Konf.", "Conf.", "Conf."],
        "col.DIV": ["القسم", "Div.", "Div.", "Div."],
        "col.FORM": ["المستوى", "Form", "Forme", "Forma"],
        "col.NRR": ["NRR", "NRR", "NRR", "NRR"],
    ]
    /// A word looked up under its own namespace ("inj.Back" = the body part, not the Back button); English and any
    /// untranslated word come back as the word itself.
    public static func prefixed(_ ns: String, _ word: String) -> String {
        b42(ns + word) ?? word
    }

    static func b42(_ key: String) -> String? {
        guard let row = b42T[key] else { return nil }
        switch language.resolved {
        case .arabic: return row[0]
        case .turkish: return row[1]
        case .french: return row[2]
        case .spanish: return row[3]
        default: return nil
        }
    }
}
