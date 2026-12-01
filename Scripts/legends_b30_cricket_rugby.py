#!/usr/bin/env python3
"""Build 30 (owner-approved): Cricket and Rugby Legends in the Hall-of-Fame style, plus one data fix.

Adds to App/Resources/legends.json (idempotent — re-running replaces the same ids):
  • sports `cricket` and `rugby` (names + categories in en / ar / tr / fr / es)
  • 10 legends with bio, career path, trophy cabinet, career numbers, records, signature moments, epithet
  • two published lists:
      cricket-men — Wisden Cricketers' Almanack 2000, "Wisden Cricketers of the Century" (100-member panel,
                    shown in vote order: Bradman, Sobers, Hobbs, Warne, Richards)
      rugby-men   — Radio Times, 23 Feb 2023, "Best rugby players of all time ranked" (top 5 of its 10)
  • fixes `sunwen`: the entry carried Sun Yat-sen (the politician) instead of footballer Sun Wen; now Sun Wen with no
    photo (no free photo on Commons/Wikidata → our monogram).

Facts: English Wikipedia (revision ids below, read 2026-12-01) and the two list articles. Photos: Wikimedia Commons free
licences only (already the app's photo source); every URL answered HTTP 200 on 2026-12-01.
"""
import json, os

HERE = os.path.dirname(os.path.abspath(__file__))
PATH = os.path.join(HERE, "..", "App", "Resources", "legends.json")
AS_OF = "2026-12-01"

def T(en, ar, tr, fr, es):
    return {"en": en, "ar": ar, "tr": tr, "fr": fr, "es": es}

def wiki(rev): return f"https://en.wikipedia.org/w/index.php?oldid={rev}"

def stat(key, label, value, rev, note=None):
    s = {"key": key, "labelEn": label["en"], "labelAr": label["ar"], "labelT": {k: label[k] for k in ("tr", "fr", "es")},
         "value": value, "asOf": AS_OF, "sources": [{"name": "Wikipedia", "url": wiki(rev)}]}
    if note: s["note"] = note
    return s

def item(name, count, years):
    return {"nameEn": name["en"], "nameAr": name["ar"], "t": {k: name[k] for k in ("tr", "fr", "es")}, "count": count, "years": years}

def group(name, items):
    return {"groupEn": name["en"], "groupAr": name["ar"], "t": {k: name[k] for k in ("tr", "fr", "es")}, "items": items}

def line(t): return {"en": t["en"], "ar": t["ar"], "t": {k: t[k] for k in ("tr", "fr", "es")}}

def moment(year, t): return {"year": year, "en": t["en"], "ar": t["ar"], "t": {k: t[k] for k in ("tr", "fr", "es")}}

def photo(url, author, lic, lic_url, page, w=None):
    p = {"url": url, "author": author, "license": lic, "licenseUrl": lic_url, "page": page}
    if w: p["w"] = w
    return p

def tri(t): return {k: t[k] for k in ("tr", "fr", "es")}

# ---- shared labels ----------------------------------------------------------------------------------------------
L_TESTS = T("Tests", "مباريات اختبار", "Test maçı", "Tests", "Tests")
L_TRUNS = T("Test runs", "نقاط الاختبار", "Test koşusu", "Points en Test", "Carreras en Test")
L_TAVG = T("Test batting average", "معدل الضرب في الاختبار", "Test vuruş ortalaması", "Moyenne au bâton en Test", "Promedio de bateo en Test")
L_TWK = T("Test wickets", "ويكت الاختبار", "Test wicket'ı", "Guichets en Test", "Wickets en Test")
L_ODIRUNS = T("ODI runs", "نقاط ODI", "ODI koşusu", "Points en ODI", "Carreras en ODI")
L_ODIWK = T("ODI wickets", "ويكت ODI", "ODI wicket'ı", "Guichets en ODI", "Wickets en ODI")
L_FCRUNS = T("First-class runs", "نقاط الدرجة الأولى", "Birinci sınıf koşu", "Points en first-class", "Carreras de primera clase")
L_FCTONS = T("First-class centuries", "قرون الدرجة الأولى", "Birinci sınıf century", "Centuries en first-class", "Centurias de primera clase")
L_CAPS = T("Test caps", "المباريات الدولية", "Test maçı", "Sélections", "Partidos internacionales")
L_TPTS = T("Test points", "النقاط الدولية", "Test sayısı", "Points internationaux", "Puntos internacionales")
L_TTRIES = T("Test tries", "المحاولات الدولية", "Test try'ı", "Essais internationaux", "Ensayos internacionales")
L_RWC = T("Rugby World Cups", "كؤوس العالم للرغبي", "Rugby Dünya Kupası", "Coupes du monde de rugby", "Copas del Mundo de rugby")

N_CWC = T("Cricket World Cup", "كأس العالم للكريكيت", "Kriket Dünya Kupası", "Coupe du monde de cricket", "Copa del Mundo de críquet")
N_RWC = T("Rugby World Cup", "كأس العالم للرغبي", "Rugby Dünya Kupası", "Coupe du monde de rugby", "Copa del Mundo de rugby")
N_WRPOY = T("World Rugby Player of the Year", "أفضل لاعب رغبي في العالم", "Yılın Dünya Rugby Oyuncusu", "Meilleur joueur World Rugby de l'année", "Mejor jugador del año de World Rugby")
N_ICCHOF = T("ICC Hall of Fame", "قاعة مشاهير ICC", "ICC Onur Listesi", "Temple de la renommée de l'ICC", "Salón de la Fama de la ICC")
N_WRHOF = T("World Rugby Hall of Fame", "قاعة مشاهير الرغبي العالمي", "World Rugby Onur Listesi", "Temple de la renommée World Rugby", "Salón de la Fama de World Rugby")
N_WCOC = T("Wisden Cricketer of the Century", "لاعب القرن حسب ويزدن", "Wisden Yüzyılın Kriketçisi", "Joueur du siècle selon Wisden", "Jugador del siglo de Wisden")
N_WCOY = T("Wisden Cricketer of the Year", "لاعب العام حسب ويزدن", "Wisden Yılın Kriketçisi", "Joueur de l'année selon Wisden", "Jugador del año de Wisden")
G_ICC = T("International", "دولية", "Uluslararası", "International", "Internacional")
G_HON = T("Honours", "التكريمات", "Onurlar", "Distinctions", "Distinciones")
G_WC = T("World Cup", "كأس العالم", "Dünya Kupası", "Coupe du monde", "Copa del Mundo")
G_IND = T("Individual", "فردية", "Bireysel", "Individuel", "Individual")
G_CLUB = T("Club", "الأندية", "Kulüp", "Club", "Club")

C_AUS = T("Australia", "أستراليا", "Avustralya", "Australie", "Australia")
C_WI = T("Barbados", "باربادوس", "Barbados", "Barbade", "Barbados")
C_ENG = T("England", "إنجلترا", "İngiltere", "Angleterre", "Inglaterra")
C_ANT = T("Antigua and Barbuda", "أنتيغوا وباربودا", "Antigua ve Barbuda", "Antigua-et-Barbuda", "Antigua y Barbuda")
C_NZ = T("New Zealand", "نيوزيلندا", "Yeni Zelanda", "Nouvelle-Zélande", "Nueva Zelanda")
C_IRL = T("Ireland", "أيرلندا", "İrlanda", "Irlande", "Irlanda")

P_BAT = T("Batter", "ضارب", "Vurucu", "Batteur", "Bateador")
P_ALL = T("All-rounder", "لاعب شامل", "Çok yönlü oyuncu", "Polyvalent", "Todoterreno")
P_LEG = T("Leg-spin bowler", "رامٍ دوّار", "Bacak spin atıcısı", "Lanceur leg-spin", "Lanzador de leg-spin")
P_WING = T("Wing", "جناح", "Kanat", "Ailier", "Ala")
P_FLANK = T("Flanker", "مهاجم جانبي", "Flanker", "Troisième ligne aile", "Flanker")
P_FLY = T("Fly-half", "نصف الطيران", "Fly-half", "Demi d'ouverture", "Apertura")
P_CTR = T("Centre", "لاعب الوسط", "Orta", "Centre", "Centro")


def legend(**k):
    """Assemble one legend in the file's schema (en / ar in the base fields, tr / fr / es in the *T maps)."""
    bio, country, pos, nick = k["bio"], k["country"], k["position"], k.get("nickname")
    out = {
        "id": k["id"], "sport": k["sport"], "nameEn": k["name"]["en"], "nameAr": k["name"]["ar"],
        "country": country["en"], "countryAr": country["ar"], "countryT": tri(country),
        "born": k["born"], "died": k.get("died"), "status": "retired",
        "photo": k["photo"], "wiki": wiki(k["rev"]),
        "bioEn": bio["en"], "bioAr": bio["ar"], "bioT": tri(bio),
        "career": [{"years": y, "team": t} for y, t in k["career"]],
        "titles": k["titles"], "stats": k["stats"], "records": [line(r) for r in k["records"]],
        "milestones": [], "category": k["category"], "region": k["region"], "regionTags": [k["region"]],
        "rank": k["rank"], "positionEn": pos["en"], "positionAr": pos["ar"], "positionT": tri(pos),
        "signatureMoments": [moment(y, t) for y, t in k["moments"]],
        "flagCode": k.get("flag"), "names": k["name"],
    }
    if nick:
        out.update({"nicknameEn": nick["en"], "nicknameAr": nick["ar"], "nicknameT": tri(nick)})
    return out


LEGENDS = [
    # ---------------------------------------------------------------- cricket (Wisden Cricketers of the Century)
    legend(id="bradman", sport="cricket", rank=1, category="bat", region="oceania", flag="aus", rev=1388951226,
        name=T("Don Bradman", "دون برادمان", "Don Bradman", "Don Bradman", "Don Bradman"),
        nickname=T("The Don", "الدون", "The Don", "The Don", "The Don"),
        country=C_AUS, born="1908-08-27", died="2001-02-25", position=P_BAT,
        photo=photo("https://thumb.wikimedia.org/wikipedia/commons/thumb/b/b7/Donald_Bradman_Sam_Hood_1932_%28retouched%29.jpg/1920px-Donald_Bradman_Sam_Hood_1932_%28retouched%29.jpg",
                    "Sam Hood (derivative work: Begoon)", "CC BY-SA 3.0 au", "https://creativecommons.org/licenses/by-sa/3.0/au/deed.en",
                    "https://commons.wikimedia.org/wiki/File:Donald_Bradman_Sam_Hood_1932_(retouched).jpg"),
        bio=T("Australian batter whose Test average of 99.94 is widely called the greatest achievement in any major sport. He captained the 1948 'Invincibles' through an unbeaten tour of England.",
              "ضارب أسترالي يُعدّ معدّله في مباريات الاختبار (99.94) أعظم إنجاز في أي رياضة كبرى. قاد فريق «الذين لا يُقهرون» في جولة إنجلترا عام 1948 دون أي خسارة.",
              "Test ortalaması 99,94 ile büyük sporlardaki en büyük başarı sayılan Avustralyalı vurucu. 1948'de 'Yenilmezler'e kaptanlık yaparak İngiltere turunu yenilgisiz tamamladı.",
              "Batteur australien dont la moyenne de 99,94 en Test passe pour le plus grand exploit de l'histoire du sport. Il mena les « Invincibles » lors d'une tournée invaincue en Angleterre en 1948.",
              "Bateador australiano cuyo promedio de 99,94 en Test se considera la mayor hazaña de cualquier gran deporte. Capitaneó a los «Invencibles» en una gira invicta por Inglaterra en 1948."),
        career=[("1927–1934", "New South Wales"), ("1935–1949", "South Australia"), ("1928–1948", "Australia")],
        titles=[group(G_HON, [
            item(N_WCOC, 1, "2000"),
            item(N_ICCHOF, 1, "2009"),
            item(T("Knighthood", "لقب فارس", "Şövalyelik", "Anobli", "Caballero"), 1, "1949"),
        ])],
        stats=[stat("testRuns", L_TRUNS, 6996, 1388951226), stat("testAvg", L_TAVG, 99.94, 1388951226),
               stat("tons", T("Test centuries", "قرون الاختبار", "Test century'si", "Centuries en Test", "Centurias en Test"), 29, 1388951226)],
        records=[T("Highest career Test batting average: 99.94", "أعلى معدل ضرب في مسيرة الاختبار: 99.94", "Kariyer boyu en yüksek Test vuruş ortalaması: 99,94", "Meilleure moyenne en carrière en Test : 99,94", "Mejor promedio de bateo en Test de una carrera: 99,94"),
                 T("Most runs in one Test series: 974 (1930)", "أكثر النقاط في سلسلة اختبار واحدة: 974 (1930)", "Tek Test serisinde en çok koşu: 974 (1930)", "Plus de points en une série de Tests : 974 (1930)", "Más carreras en una serie de Test: 974 (1930)"),
                 T("Only Test player to pass 300 in one day's play", "اللاعب الوحيد الذي تجاوز 300 نقطة في يوم واحد في الاختبار", "Tek günde 300'ü geçen tek Test oyuncusu", "Seul joueur à dépasser 300 points en une journée de Test", "Único jugador en superar 300 carreras en un día de Test")],
        moments=[(1930, T("334 at Headingley, then a world-record Test score", "334 نقطة في هيدينغلي، رقم قياسي عالمي آنذاك", "Headingley'de 334 koşu, o dönemin dünya rekoru", "334 points à Headingley, record du monde en Test à l'époque", "334 carreras en Headingley, récord mundial en Test entonces")),
                 (1930, T("974 runs in the Ashes series in England", "974 نقطة في سلسلة الآشز في إنجلترا", "İngiltere'deki Ashes serisinde 974 koşu", "974 points lors des Ashes en Angleterre", "974 carreras en las Ashes en Inglaterra")),
                 (1948, T("Captains the 'Invincibles', unbeaten on tour in England", "يقود «الذين لا يُقهرون» دون خسارة في جولة إنجلترا", "'Yenilmezler'e kaptanlık eder, İngiltere turunda yenilmez", "Capitaine des « Invincibles », invaincus en Angleterre", "Capitanea a los «Invencibles», invictos en Inglaterra")),
                 (1948, T("Out for a duck in his last Test innings, four short of a 100 average", "يخرج دون نقاط في آخر جولة له، وكان يحتاج أربعاً لمعدل 100", "Son Test vuruşunda sıfırla döner, 100 ortalamaya dört koşu kala", "Éliminé sans marquer à sa dernière manche, à quatre points d'une moyenne de 100", "Eliminado sin anotar en su última entrada, a cuatro de un promedio de 100")),
                 (1949, T("Knighted, the only Australian cricketer to be so honoured", "يُمنح لقب فارس، الكريكيتي الأسترالي الوحيد الذي نال ذلك", "Şövalye ilan edilir; bu onuru alan tek Avustralyalı kriketçi", "Anobli, seul joueur de cricket australien à l'être", "Nombrado caballero, el único jugador de críquet australiano con ese honor"))]),

    legend(id="sobers", sport="cricket", rank=2, category="allround", region="caribbean", flag=None, rev=1387642737,
        name=T("Garfield Sobers", "غارفيلد سوبرز", "Garfield Sobers", "Garfield Sobers", "Garfield Sobers"),
        country=C_WI, born="1936-07-28", died="2026-07-17", position=P_ALL,
        photo=photo("https://upload.wikimedia.org/wikipedia/commons/6/66/Sir_Garry_Sobers_2012_%283x4_close_up_cropped%29.jpg",
                    "The Madras", "CC BY 3.0", "https://creativecommons.org/licenses/by/3.0",
                    "https://commons.wikimedia.org/wiki/File:Sir_Garry_Sobers_2012_(3x4_close_up_cropped).jpg", 345),
        bio=T("Barbadian all-rounder for the West Indies (1954–1974), widely considered cricket's greatest ever all-rounder: 8,032 Test runs at 57.78 and 235 Test wickets.",
              "لاعب شامل من باربادوس مع جزر الهند الغربية (1954–1974)، يُعدّ أعظم لاعب شامل في تاريخ الكريكيت: 8032 نقطة في الاختبار بمعدل 57.78 و235 ويكت.",
              "Batı Hint Adaları'nda oynayan (1954–1974) Barbadoslu çok yönlü oyuncu; kriket tarihinin en büyük çok yönlüsü sayılır: 57,78 ortalamayla 8.032 Test koşusu ve 235 Test wicket'ı.",
              "Polyvalent barbadien des Antilles (1954–1974), considéré comme le plus grand polyvalent de l'histoire du cricket : 8 032 points en Test à 57,78 de moyenne et 235 guichets.",
              "Todoterreno de Barbados con las Indias Occidentales (1954–1974), considerado el mejor todoterreno de la historia del críquet: 8.032 carreras en Test con promedio de 57,78 y 235 wickets."),
        career=[("1953–1974", "Barbados"), ("1961–1964", "South Australia"), ("1968–1974", "Nottinghamshire"), ("1954–1974", "West Indies")],
        titles=[group(G_HON, [
            item(N_WCOC, 1, "2000"),
            item(N_WCOY, 1, "1964"),
            item(N_ICCHOF, 1, "2009"),
            item(T("Knighthood", "لقب فارس", "Şövalyelik", "Anobli", "Caballero"), 1, "1975"),
        ])],
        stats=[stat("tests", L_TESTS, 93, 1387642737), stat("testRuns", L_TRUNS, 8032, 1387642737),
               stat("testAvg", L_TAVG, 57.78, 1387642737), stat("testWkts", L_TWK, 235, 1387642737)],
        records=[T("First to hit six sixes in an over in first-class cricket (1968)", "أول من ضرب ست ستّات في أوفر واحد في الدرجة الأولى (1968)", "Birinci sınıf krikette bir overda altı altılık vuran ilk oyuncu (1968)", "Premier à frapper six six en un over en first-class (1968)", "Primero en pegar seis seises en un over en primera clase (1968)"),
                 T("365 not out, the highest Test score from 1958 to 1994", "365 دون إقصاء، أعلى نتيجة في الاختبار من 1958 إلى 1994", "365* — 1958'den 1994'e kadar en yüksek Test skoru", "365 non éliminé, meilleur score en Test de 1958 à 1994", "365 sin eliminar, la mayor anotación en Test de 1958 a 1994")],
        moments=[(1954, T("Test debut for the West Indies", "أول مباراة اختبار مع جزر الهند الغربية", "Batı Hint Adaları formasıyla ilk Test", "Premier Test avec les Antilles", "Debut en Test con las Indias Occidentales")),
                 (1958, T("365 not out against Pakistan, his first Test century", "365 دون إقصاء ضد باكستان، أول قرن له في الاختبار", "Pakistan'a karşı 365*, ilk Test century'si", "365 non éliminé contre le Pakistan, sa première century en Test", "365 sin eliminar ante Pakistán, su primera centuria en Test")),
                 (1965, T("Becomes West Indies captain", "يصبح قائد جزر الهند الغربية", "Batı Hint Adaları kaptanı olur", "Devient capitaine des Antilles", "Se convierte en capitán de las Indias Occidentales")),
                 (1968, T("Six sixes in one over for Nottinghamshire at Swansea", "ست ستّات في أوفر واحد مع نوتنغهامشير في سوانزي", "Swansea'de Nottinghamshire için bir overda altı altılık", "Six six en un over pour Nottinghamshire à Swansea", "Seis seises en un over con Nottinghamshire en Swansea")),
                 (1975, T("Knighted for services to cricket", "يُمنح لقب فارس لخدماته للكريكيت", "Krikete hizmetleri için şövalye ilan edilir", "Anobli pour services rendus au cricket", "Nombrado caballero por sus servicios al críquet"))]),

    legend(id="hobbs", sport="cricket", rank=3, category="bat", region="europe", flag=None, rev=1385117094,
        name=T("Jack Hobbs", "جاك هوبز", "Jack Hobbs", "Jack Hobbs", "Jack Hobbs"),
        nickname=T("The Master", "المعلّم", "The Master", "The Master", "The Master"),
        country=C_ENG, born="1882-12-16", died="1963-12-21", position=P_BAT,
        photo=photo("https://upload.wikimedia.org/wikipedia/commons/7/7f/Jack_Hobbs_c1920.jpg",
                    "Unknown author", "Public domain", None, "https://commons.wikimedia.org/wiki/File:Jack_Hobbs_c1920.jpg", 681),
        bio=T("England and Surrey opening batter, the leading run-scorer and century-maker in first-class cricket: 61,760 runs and 199 centuries.",
              "ضارب افتتاحي لإنجلترا وساري، صاحب أكثر النقاط والقرون في تاريخ كريكيت الدرجة الأولى: 61760 نقطة و199 قرناً.",
              "İngiltere ve Surrey'in açılış vurucusu; birinci sınıf kriketin en çok koşu ve century yapan oyuncusu: 61.760 koşu ve 199 century.",
              "Batteur d'ouverture de l'Angleterre et du Surrey, meilleur marqueur de points et de centuries de l'histoire du first-class : 61 760 points et 199 centuries.",
              "Bateador abridor de Inglaterra y Surrey, máximo anotador de carreras y de centurias de la primera clase: 61.760 carreras y 199 centurias."),
        career=[("1905–1934", "Surrey"), ("1908–1930", "England")],
        titles=[group(G_HON, [
            item(N_WCOC, 1, "2000"),
            item(N_WCOY, 2, "1909, 1926"),
            item(T("Knighthood", "لقب فارس", "Şövalyelik", "Anobli", "Caballero"), 1, "1953"),
        ])],
        stats=[stat("fcRuns", L_FCRUNS, 61760, 1385117094), stat("fcTons", L_FCTONS, 199, 1385117094),
               stat("testRuns", L_TRUNS, 5410, 1385117094), stat("testAvg", L_TAVG, 56.94, 1385117094)],
        records=[T("Most first-class runs: 61,760", "أكثر النقاط في الدرجة الأولى: 61760", "En çok birinci sınıf koşusu: 61.760", "Plus de points en first-class : 61 760", "Más carreras de primera clase: 61.760"),
                 T("Most first-class centuries: 199", "أكثر القرون في الدرجة الأولى: 199", "En çok birinci sınıf century: 199", "Plus de centuries en first-class : 199", "Más centurias de primera clase: 199")],
        moments=[(1905, T("Joins Surrey and scores a century in his second match", "ينضم إلى ساري ويسجّل قرناً في مباراته الثانية", "Surrey'e katılır, ikinci maçında century yapar", "Rejoint le Surrey et marque une century dès son deuxième match", "Llega a Surrey y logra una centuria en su segundo partido")),
                 (1908, T("Test debut for England with 83", "أول مباراة اختبار مع إنجلترا بـ83 نقطة", "İngiltere formasıyla 83 koşuyla ilk Test", "Premier Test pour l'Angleterre avec 83 points", "Debut en Test con Inglaterra con 83 carreras")),
                 (1912, T("Three centuries in the Test series in Australia", "ثلاثة قرون في سلسلة الاختبار في أستراليا", "Avustralya'daki Test serisinde üç century", "Trois centuries lors de la série de Tests en Australie", "Tres centurias en la serie de Test en Australia")),
                 (1953, T("First professional cricketer to be knighted", "أول لاعب كريكيت محترف يُمنح لقب فارس", "Şövalye ilan edilen ilk profesyonel kriketçi", "Premier joueur de cricket professionnel anobli", "Primer jugador de críquet profesional nombrado caballero"))]),

    legend(id="warne", sport="cricket", rank=4, category="bowl", region="oceania", flag="aus", rev=1388541245,
        name=T("Shane Warne", "شين وارن", "Shane Warne", "Shane Warne", "Shane Warne"),
        nickname=T("Warnie", "وارني", "Warnie", "Warnie", "Warnie"),
        country=C_AUS, born="1969-09-13", died="2022-03-04", position=P_LEG,
        photo=photo("https://upload.wikimedia.org/wikipedia/commons/f/ff/Shane_Warne_February_2015.jpg",
                    "Tourism Victoria from Australia", "CC BY 2.0", "https://creativecommons.org/licenses/by/2.0",
                    "https://commons.wikimedia.org/wiki/File:Shane_Warne_February_2015.jpg"),
        bio=T("Australian leg-spinner who revived a dying art: 708 Test wickets in 145 Tests, the 'Ball of the Century' in 1993 and the 1999 World Cup.",
              "رامٍ أسترالي دوّار أحيا فناً كان يحتضر: 708 ويكت في 145 مباراة اختبار، و«كرة القرن» عام 1993، وكأس العالم 1999.",
              "Ölmekte olan bir sanatı yeniden canlandıran Avustralyalı bacak spin atıcısı: 145 Test'te 708 wicket, 1993'te 'Yüzyılın Topu' ve 1999 Dünya Kupası.",
              "Lanceur australien de leg-spin qui ressuscita un art mourant : 708 guichets en 145 Tests, la « balle du siècle » en 1993 et la Coupe du monde 1999.",
              "Lanzador australiano de leg-spin que revivió un arte moribundo: 708 wickets en 145 Test, la «bola del siglo» en 1993 y la Copa del Mundo de 1999."),
        career=[("1991–2007", "Victoria"), ("2000–2007", "Hampshire"), ("2008–2011", "Rajasthan Royals"), ("1992–2007", "Australia")],
        titles=[group(G_ICC, [item(N_CWC, 1, "1999")]),
                group(G_CLUB, [item(T("Indian Premier League", "الدوري الهندي الممتاز", "Hindistan Premier Ligi", "Indian Premier League", "Indian Premier League"), 1, "2008")]),
                group(G_HON, [item(N_WCOC, 1, "2000")])],
        stats=[stat("tests", L_TESTS, 145, 1388541245), stat("testWkts", L_TWK, 708, 1388541245), stat("odiWkts", L_ODIWK, 293, 1388541245)],
        records=[T("First bowler to 700 Test wickets (2006)", "أول رامٍ يصل إلى 700 ويكت في الاختبار (2006)", "700 Test wicket'ına ulaşan ilk atıcı (2006)", "Premier lanceur à 700 guichets en Test (2006)", "Primer lanzador en llegar a 700 wickets en Test (2006)"),
                 T("Man of the match in the 1999 World Cup final", "رجل مباراة نهائي كأس العالم 1999", "1999 Dünya Kupası finalinin maçın adamı", "Homme du match de la finale de la Coupe du monde 1999", "Jugador del partido en la final de la Copa del Mundo de 1999")],
        moments=[(1993, T("The 'Ball of the Century' bowls Mike Gatting at Old Trafford", "«كرة القرن» تُسقط مايك غاتينغ في أولد ترافورد", "'Yüzyılın Topu' Old Trafford'da Mike Gatting'i oyun dışı bırakır", "La « balle du siècle » élimine Mike Gatting à Old Trafford", "La «bola del siglo» elimina a Mike Gatting en Old Trafford")),
                 (1999, T("4/33 and man of the match as Australia win the World Cup final", "4/33 ورجل المباراة وأستراليا تفوز بنهائي كأس العالم", "4/33 ve maçın adamı; Avustralya Dünya Kupası finalini kazanır", "4/33 et homme du match, l'Australie gagne la finale de la Coupe du monde", "4/33 y jugador del partido; Australia gana la final de la Copa del Mundo")),
                 (2006, T("700th Test wicket in front of his home crowd at the MCG", "الويكت رقم 700 أمام جمهوره في ملعب ملبورن", "Melbourne'de kendi seyircisi önünde 700. Test wicket'ı", "700e guichet en Test devant son public au MCG", "Wicket 700 en Test ante su público en el MCG")),
                 (2008, T("Captains Rajasthan Royals to the first IPL title", "يقود راجستان رويالز إلى لقب أول نسخة من IPL", "Rajasthan Royals'ı ilk IPL şampiyonluğuna taşır", "Mène les Rajasthan Royals au premier titre de l'IPL", "Capitanea a Rajasthan Royals al primer título de la IPL"))]),

    legend(id="vivrichards", sport="cricket", rank=5, category="bat", region="caribbean", flag=None, rev=1388109766,
        name=T("Viv Richards", "فيف ريتشاردز", "Viv Richards", "Viv Richards", "Viv Richards"),
        country=C_ANT, born="1952-03-07", died=None, position=P_BAT,
        photo=photo("https://upload.wikimedia.org/wikipedia/commons/3/3c/Vivian_richards_crop.jpg",
                    "Pamri", "Public domain", None, "https://commons.wikimedia.org/wiki/File:Vivian_richards_crop.jpg"),
        bio=T("Antiguan batter for the West Indies (1974–1991) who won the 1975 and 1979 World Cups: 8,540 Test runs at 50.23 and the fastest Test century of his time, from 56 balls.",
              "ضارب من أنتيغوا مع جزر الهند الغربية (1974–1991) فاز بكأس العالم 1975 و1979: 8540 نقطة في الاختبار بمعدل 50.23 وأسرع قرن في عصره من 56 كرة.",
              "Batı Hint Adaları'nda oynayan (1974–1991) Antiguali vurucu; 1975 ve 1979 Dünya Kupalarını kazandı: 50,23 ortalamayla 8.540 Test koşusu ve 56 topta döneminin en hızlı Test century'si.",
              "Batteur antiguais des Antilles (1974–1991), vainqueur des Coupes du monde 1975 et 1979 : 8 540 points en Test à 50,23 et la century la plus rapide de son époque, en 56 balles.",
              "Bateador antiguano de las Indias Occidentales (1974–1991), campeón de las Copas del Mundo de 1975 y 1979: 8.540 carreras en Test con promedio de 50,23 y la centuria más rápida de su época, en 56 bolas."),
        career=[("1974–1986", "Somerset"), ("1990–1993", "Glamorgan"), ("1974–1991", "West Indies")],
        titles=[group(G_ICC, [item(N_CWC, 2, "1975, 1979")]),
                group(G_HON, [item(N_WCOC, 1, "2000"), item(N_ICCHOF, 1, "2009"),
                              item(T("Knighthood", "لقب فارس", "Şövalyelik", "Anobli", "Caballero"), 1, "1999")])],
        stats=[stat("tests", L_TESTS, 121, 1388109766), stat("testRuns", L_TRUNS, 8540, 1388109766),
               stat("testAvg", L_TAVG, 50.23, 1388109766), stat("odiRuns", L_ODIRUNS, 6721, 1388109766)],
        records=[T("Test century from 56 balls (1986), the fastest at the time", "قرن في الاختبار من 56 كرة (1986)، الأسرع آنذاك", "56 topta Test century'si (1986), o dönemin en hızlısı", "Century en Test en 56 balles (1986), la plus rapide à l'époque", "Centuria en Test en 56 bolas (1986), la más rápida entonces"),
                 T("Won 27 of his 50 Tests as captain, lost 8", "فاز بـ27 من 50 مباراة اختبار قائداً وخسر 8", "Kaptan olarak 50 Test'in 27'sini kazandı, 8'ini kaybetti", "27 victoires et 8 défaites en 50 Tests comme capitaine", "Ganó 27 de sus 50 Test como capitán y perdió 8")],
        moments=[(1974, T("Test debut against India", "أول مباراة اختبار ضد الهند", "Hindistan'a karşı ilk Test", "Premier Test contre l'Inde", "Debut en Test ante India")),
                 (1979, T("Unbeaten 138 in the World Cup final at Lord's", "138 دون إقصاء في نهائي كأس العالم في لوردز", "Lord's'taki Dünya Kupası finalinde 138*", "138 non éliminé en finale de la Coupe du monde à Lord's", "138 sin eliminar en la final de la Copa del Mundo en Lord's")),
                 (1984, T("189 not out against England at Old Trafford, one of the great ODI innings", "189 دون إقصاء ضد إنجلترا في أولد ترافورد، من أعظم جولات ODI", "Old Trafford'da İngiltere'ye karşı 189*, en büyük ODI vuruşlarından", "189 non éliminé contre l'Angleterre à Old Trafford, une des plus grandes manches en ODI", "189 sin eliminar ante Inglaterra en Old Trafford, una de las grandes entradas de ODI")),
                 (1986, T("56-ball Test century against England in Antigua", "قرن في 56 كرة ضد إنجلترا في أنتيغوا", "Antigua'da İngiltere'ye karşı 56 topta Test century'si", "Century en 56 balles contre l'Angleterre à Antigua", "Centuria en 56 bolas ante Inglaterra en Antigua"))]),

    # ---------------------------------------------------------------- rugby (Radio Times, 2023)
    legend(id="lomu", sport="rugby", rank=1, category="backs", region="oceania", flag="nzl", rev=1388839035,
        name=T("Jonah Lomu", "جونا لومو", "Jonah Lomu", "Jonah Lomu", "Jonah Lomu"),
        nickname=T("Freight train in ballet shoes", "قطار شحن بحذاء باليه", "Bale ayakkabılı yük treni", "Un train de marchandises en chaussons de danse", "Un tren de carga con zapatillas de ballet"),
        country=C_NZ, born="1975-05-12", died="2015-11-18", position=P_WING,
        photo=photo("https://upload.wikimedia.org/wikipedia/commons/c/c6/Jonah_Lomu_%28cropped%29.jpg",
                    "Bjorn Bednarek from Brisbane, Australia", "CC BY-SA 2.0", "https://creativecommons.org/licenses/by-sa/2.0",
                    "https://commons.wikimedia.org/wiki/File:Jonah_Lomu_(cropped).jpg"),
        bio=T("All Blacks wing, rugby's first true global superstar. The youngest All Black ever at 19, he shares the Rugby World Cup try record (15) and scored 37 tries in 63 Tests.",
              "جناح الأول بلاكس وأول نجم عالمي حقيقي في الرغبي. أصغر لاعب في تاريخ الأول بلاكس بعمر 19، ويتقاسم رقم محاولات كأس العالم (15)، وسجّل 37 محاولة في 63 مباراة دولية.",
              "Ragbinin ilk gerçek küresel süperstarı olan All Blacks kanadı. 19 yaşında tarihin en genç All Black'i oldu, Dünya Kupası try rekorunu (15) paylaşıyor ve 63 Test'te 37 try attı.",
              "Ailier des All Blacks, première vraie superstar mondiale du rugby. Plus jeune All Black de l'histoire à 19 ans, il partage le record d'essais en Coupe du monde (15) et a marqué 37 essais en 63 Tests.",
              "Ala de los All Blacks, primera gran superestrella mundial del rugby. El All Black más joven de la historia a los 19 años, comparte el récord de ensayos en Mundiales (15) y anotó 37 ensayos en 63 partidos."),
        career=[("1994–1999", "Counties Manukau"), ("1996–1999", "Blues"), ("2000–2003", "Hurricanes"), ("2005–2006", "Cardiff Blues"), ("1994–2002", "New Zealand")],
        titles=[group(G_IND, [item(T("Commonwealth Games sevens gold", "ذهبية السباعيات في ألعاب الكومنولث", "Commonwealth Oyunları yediler altını", "Or en rugby à sept aux Jeux du Commonwealth", "Oro de rugby a siete en los Juegos de la Mancomunidad"), 1, "1998"),
                                  item(N_WRHOF, 1, "2011")])],
        stats=[stat("caps", L_CAPS, 63, 1388839035), stat("tries", L_TTRIES, 37, 1388839035),
               stat("rwcTries", T("World Cup tries", "محاولات كأس العالم", "Dünya Kupası try'ı", "Essais en Coupe du monde", "Ensayos en Mundiales"), 15, 1388839035)],
        records=[T("Joint record 15 Rugby World Cup tries", "الرقم القياسي المشترك: 15 محاولة في كأس العالم", "Ortak rekor: 15 Dünya Kupası try'ı", "Record partagé : 15 essais en Coupe du monde", "Récord compartido: 15 ensayos en Mundiales"),
                 T("Youngest All Black: 19 years 45 days (1994)", "أصغر لاعب في الأول بلاكس: 19 عاماً و45 يوماً (1994)", "En genç All Black: 19 yıl 45 gün (1994)", "Plus jeune All Black : 19 ans et 45 jours (1994)", "All Black más joven: 19 años y 45 días (1994)")],
        moments=[(1994, T("Becomes the youngest All Black ever", "يصبح أصغر لاعب في تاريخ الأول بلاكس", "Tarihin en genç All Black'i olur", "Devient le plus jeune All Black de l'histoire", "Se convierte en el All Black más joven de la historia")),
                 (1995, T("Four tries against England in the World Cup semi-final", "أربع محاولات ضد إنجلترا في نصف نهائي كأس العالم", "Dünya Kupası yarı finalinde İngiltere'ye dört try", "Quatre essais contre l'Angleterre en demi-finale de la Coupe du monde", "Cuatro ensayos ante Inglaterra en la semifinal del Mundial")),
                 (1998, T("Sevens gold at the Commonwealth Games in Kuala Lumpur", "ذهبية السباعيات في ألعاب الكومنولث في كوالالمبور", "Kuala Lumpur'daki Commonwealth Oyunları'nda yediler altını", "Or en rugby à sept aux Jeux du Commonwealth de Kuala Lumpur", "Oro de rugby a siete en los Juegos de la Mancomunidad de Kuala Lumpur")),
                 (1999, T("Reaches 15 World Cup tries in his second tournament", "يصل إلى 15 محاولة في كأس العالم في بطولته الثانية", "İkinci turnuvasında 15 Dünya Kupası try'ına ulaşır", "Atteint 15 essais en Coupe du monde dès son deuxième tournoi", "Llega a 15 ensayos mundialistas en su segundo torneo"))]),

    legend(id="mccaw", sport="rugby", rank=2, category="forwards", region="oceania", flag="nzl", rev=1388034190,
        name=T("Richie McCaw", "ريتشي مكاو", "Richie McCaw", "Richie McCaw", "Richie McCaw"),
        country=C_NZ, born="1980-12-31", died=None, position=P_FLANK,
        photo=photo("https://upload.wikimedia.org/wikipedia/commons/0/00/Richie_McCaw_ONZ_%28cropped%29.jpg",
                    "New Zealand Government, Office of the Governor-General", "CC BY 4.0", "https://creativecommons.org/licenses/by/4.0",
                    "https://commons.wikimedia.org/wiki/File:Richie_McCaw_ONZ_(cropped).jpg"),
        bio=T("All Blacks openside flanker who captained New Zealand in 110 of his 148 Tests and lifted the 2011 and 2015 World Cups; a joint-record three-time World Rugby Player of the Year.",
              "مهاجم جانبي في الأول بلاكس قاد نيوزيلندا في 110 من مبارياته الدولية الـ148 ورفع كأس العالم 2011 و2015؛ أفضل لاعب في العالم ثلاث مرات (رقم قياسي مشترك).",
              "148 Test'inin 110'unda Yeni Zelanda'ya kaptanlık eden ve 2011 ile 2015 Dünya Kupalarını kaldıran All Blacks flanker'ı; ortak rekorla üç kez Yılın Dünya Rugby Oyuncusu.",
              "Troisième ligne aile des All Blacks, capitaine de la Nouvelle-Zélande lors de 110 de ses 148 Tests, vainqueur des Coupes du monde 2011 et 2015 ; trois fois meilleur joueur World Rugby de l'année, record partagé.",
              "Flanker de los All Blacks que capitaneó a Nueva Zelanda en 110 de sus 148 partidos y levantó los Mundiales de 2011 y 2015; tres veces mejor jugador del año de World Rugby, récord compartido."),
        career=[("2001–2015", "Crusaders"), ("2001–2015", "New Zealand")],
        titles=[group(G_WC, [item(N_RWC, 2, "2011, 2015")]),
                group(G_CLUB, [item(T("Super Rugby", "سوبر رغبي", "Super Rugby", "Super Rugby", "Super Rugby"), 4, "with the Crusaders")]),
                group(G_IND, [item(N_WRPOY, 3, "2006, 2009, 2010"),
                              item(T("World Rugby Player of the Decade", "أفضل لاعب في العقد", "World Rugby On Yılın Oyuncusu", "Joueur de la décennie World Rugby", "Jugador de la década de World Rugby"), 1, "2011–2020"),
                              item(N_WRHOF, 1, "2019")])],
        stats=[stat("caps", L_CAPS, 148, 1388034190),
               stat("captain", T("Tests as captain", "مباريات قائداً", "Kaptan olarak Test", "Tests comme capitaine", "Partidos como capitán"), 110, 1388034190),
               stat("worldCups", L_RWC, 2, 1388034190)],
        records=[T("First rugby union player to win 100 Tests", "أول لاعب رغبي يفوز بـ100 مباراة دولية", "100 Test kazanan ilk ragbi oyuncusu", "Premier joueur de rugby à XV à gagner 100 Tests", "Primer jugador de rugby en ganar 100 partidos internacionales"),
                 T("First All Black to reach 100 caps", "أول لاعب في الأول بلاكس يصل إلى 100 مباراة دولية", "100 maça ulaşan ilk All Black", "Premier All Black à 100 sélections", "Primer All Black en llegar a 100 partidos")],
        moments=[(2001, T("Test debut against Ireland at Lansdowne Road, named man of the match", "أول مباراة دولية ضد أيرلندا في لانسداون رود ورجل المباراة", "Lansdowne Road'da İrlanda'ya karşı ilk Test, maçın adamı", "Premier Test contre l'Irlande à Lansdowne Road, homme du match", "Debut ante Irlanda en Lansdowne Road, jugador del partido")),
                 (2006, T("First World Rugby Player of the Year award", "أول جائزة لأفضل لاعب في العالم", "İlk Yılın Dünya Rugby Oyuncusu ödülü", "Premier titre de meilleur joueur World Rugby de l'année", "Primer premio al mejor jugador del año de World Rugby")),
                 (2011, T("Captains New Zealand to the World Cup at Eden Park", "يقود نيوزيلندا إلى لقب كأس العالم في إيدن بارك", "Eden Park'ta Yeni Zelanda'yı Dünya Kupası'na taşır", "Mène la Nouvelle-Zélande au titre mondial à Eden Park", "Capitanea a Nueva Zelanda al título mundial en Eden Park")),
                 (2015, T("Second World Cup as captain, then retires", "كأس العالم الثانية قائداً ثم الاعتزال", "Kaptan olarak ikinci Dünya Kupası, ardından emeklilik", "Deuxième Coupe du monde comme capitaine, puis retraite", "Segundo Mundial como capitán y luego la retirada"))]),

    legend(id="dcarter", sport="rugby", rank=3, category="backs", region="oceania", flag="nzl", rev=1387644090,
        name=T("Dan Carter", "دان كارتر", "Dan Carter", "Dan Carter", "Dan Carter"),
        country=C_NZ, born="1982-03-05", died=None, position=P_FLY,
        photo=photo("https://upload.wikimedia.org/wikipedia/commons/f/f9/Dan_Carter_ONZM_%28cropped%29.jpg",
                    "New Zealand Government, Office of the Governor-General", "CC BY 4.0", "https://creativecommons.org/licenses/by/4.0",
                    "https://commons.wikimedia.org/wiki/File:Dan_Carter_ONZM_(cropped).jpg"),
        bio=T("All Blacks fly-half and the highest points scorer in Test rugby (1,598). He won the 2011 and 2015 World Cups and was named World Rugby Player of the Year three times.",
              "نصف طيران الأول بلاكس وأكثر لاعب تسجيلاً للنقاط في تاريخ الرغبي الدولي (1598). فاز بكأس العالم 2011 و2015 ونال جائزة أفضل لاعب في العالم ثلاث مرات.",
              "All Blacks'in fly-half'ı ve Test ragbisinin en skorer oyuncusu (1.598 sayı). 2011 ve 2015 Dünya Kupalarını kazandı, üç kez Yılın Dünya Rugby Oyuncusu seçildi.",
              "Demi d'ouverture des All Blacks et meilleur marqueur de l'histoire des Tests (1 598 points). Vainqueur des Coupes du monde 2011 et 2015, trois fois meilleur joueur World Rugby de l'année.",
              "Apertura de los All Blacks y máximo anotador de la historia de los partidos internacionales (1.598 puntos). Ganó los Mundiales de 2011 y 2015 y fue tres veces mejor jugador del año de World Rugby."),
        career=[("2003–2015", "Crusaders"), ("2008–2009", "Perpignan"), ("2015–2018", "Racing 92"), ("2018–2020", "Kobelco Steelers"), ("2003–2015", "New Zealand")],
        titles=[group(G_WC, [item(N_RWC, 2, "2011, 2015")]),
                group(G_CLUB, [item(T("Super Rugby", "سوبر رغبي", "Super Rugby", "Super Rugby", "Super Rugby"), 3, "with the Crusaders")]),
                group(G_IND, [item(N_WRPOY, 3, "2005, 2012, 2015"), item(N_WRHOF, 1, "2023")])],
        stats=[stat("caps", L_CAPS, 112, 1387644090), stat("testPoints", L_TPTS, 1598, 1387644090), stat("worldCups", L_RWC, 2, 1387644090)],
        records=[T("Most points in Test rugby: 1,598", "أكثر النقاط في الرغبي الدولي: 1598", "Test ragbisinde en çok sayı: 1.598", "Plus de points en Test : 1 598", "Más puntos en partidos internacionales: 1.598")],
        moments=[(2005, T("33 points against the British & Irish Lions in Wellington", "33 نقطة ضد الأسود البريطانية والأيرلندية في ويلينغتون", "Wellington'da British & Irish Lions'a karşı 33 sayı", "33 points contre les Lions britanniques et irlandais à Wellington", "33 puntos ante los British & Irish Lions en Wellington")),
                 (2011, T("World champion on home soil", "بطل العالم على أرضه", "Kendi ülkesinde dünya şampiyonu", "Champion du monde à domicile", "Campeón del mundo en casa")),
                 (2015, T("Man of the match in the World Cup final against Australia", "رجل مباراة نهائي كأس العالم ضد أستراليا", "Avustralya'ya karşı Dünya Kupası finalinde maçın adamı", "Homme du match de la finale de la Coupe du monde contre l'Australie", "Jugador del partido en la final del Mundial ante Australia"))]),

    legend(id="wilkinson", sport="rugby", rank=4, category="backs", region="europe", flag=None, rev=1385408301,
        name=T("Jonny Wilkinson", "جوني ويلكينسون", "Jonny Wilkinson", "Jonny Wilkinson", "Jonny Wilkinson"),
        country=C_ENG, born="1979-05-25", died=None, position=P_FLY,
        photo=photo("https://thumb.wikimedia.org/wikipedia/commons/thumb/e/e7/Guinness_6_Nazioni_2026-_Italia_vs_Inghilterra-5_%28cropped%29.jpg/1280px-Guinness_6_Nazioni_2026-_Italia_vs_Inghilterra-5_%28cropped%29.jpg",
                    "Stefano Delfrate", "CC BY-SA 4.0", "https://creativecommons.org/licenses/by-sa/4.0",
                    "https://commons.wikimedia.org/wiki/File:Guinness_6_Nazioni_2026-_Italia_vs_Inghilterra-5_(cropped).jpg", 1968),
        bio=T("England fly-half whose extra-time drop goal won the 2003 World Cup final against Australia. 91 England caps, two Heineken Cups and a Top 14 title with Toulon.",
              "نصف طيران إنجلترا الذي حسمت ركلته الإسقاطية في الوقت الإضافي نهائي كأس العالم 2003 ضد أستراليا. 91 مباراة دولية مع إنجلترا، ولقبان في كأس هاينكن ولقب الدوري الفرنسي مع تولون.",
              "2003 Dünya Kupası finalini uzatmadaki drop goal'üyle Avustralya'ya karşı kazandıran İngiltere fly-half'ı. 91 İngiltere maçı, Toulon ile iki Heineken Kupası ve bir Top 14 şampiyonluğu.",
              "Demi d'ouverture anglais dont le drop en prolongation offrit la finale de la Coupe du monde 2003 face à l'Australie. 91 sélections, deux Coupes d'Europe et un Top 14 avec Toulon.",
              "Apertura inglés cuyo drop en la prórroga ganó la final del Mundial de 2003 ante Australia. 91 partidos con Inglaterra, dos Copas Heineken y un Top 14 con Toulon."),
        career=[("1997–2009", "Newcastle Falcons"), ("2009–2014", "Toulon"), ("1998–2011", "England")],
        titles=[group(G_WC, [item(N_RWC, 1, "2003")]),
                group(G_CLUB, [item(T("Heineken Cup", "كأس هاينكن", "Heineken Kupası", "Coupe d'Europe (Heineken Cup)", "Copa Heineken"), 2, "2013, 2014"),
                               item(T("Top 14", "الدوري الفرنسي Top 14", "Top 14", "Top 14", "Top 14"), 1, "2014")]),
                group(G_IND, [item(N_WRPOY, 1, "2003"), item(N_WRHOF, 1, "2016")])],
        stats=[stat("caps", T("England caps", "مباريات مع إنجلترا", "İngiltere maçı", "Sélections anglaises", "Partidos con Inglaterra"), 91, 1385408301),
               stat("lionsCaps", T("Lions caps", "مباريات مع الأسود", "Lions maçı", "Sélections avec les Lions", "Partidos con los Lions"), 6, 1385408301),
               stat("worldCups", L_RWC, 1, 1385408301)],
        records=[T("Winning drop goal in the last minute of extra time, 2003 World Cup final", "ركلة الإسقاط الحاسمة في الدقيقة الأخيرة من الوقت الإضافي في نهائي 2003", "2003 Dünya Kupası finalinde uzatmanın son dakikasında galibiyet drop goal'ü", "Drop de la victoire à la dernière minute de la prolongation, finale 2003", "Drop de la victoria en el último minuto de la prórroga, final de 2003"),
                 T("Top points scorer in the history of both his clubs", "الهداف التاريخي للنقاط في ناديَيه كليهما", "Her iki kulübünün de tarihi en skorer oyuncusu", "Meilleur marqueur de l'histoire de ses deux clubs", "Máximo anotador histórico de sus dos clubes")],
        moments=[(2003, T("Drop goal in extra time wins the World Cup final in Sydney", "ركلة إسقاط في الوقت الإضافي تحسم نهائي كأس العالم في سيدني", "Sidney'de uzatmadaki drop goal Dünya Kupası finalini kazandırır", "Le drop en prolongation offre la finale de la Coupe du monde à Sydney", "Un drop en la prórroga gana la final del Mundial en Sídney")),
                 (2003, T("World Rugby Player of the Year", "أفضل لاعب رغبي في العالم", "Yılın Dünya Rugby Oyuncusu", "Meilleur joueur World Rugby de l'année", "Mejor jugador del año de World Rugby")),
                 (2007, T("Back from injuries to reach another World Cup final", "يعود من الإصابات ويبلغ نهائي كأس عالم آخر", "Sakatlıklardan dönüp bir Dünya Kupası finaline daha çıkar", "Revient de blessures pour une nouvelle finale de Coupe du monde", "Vuelve de las lesiones y alcanza otra final mundialista")),
                 (2013, T("Wins the Heineken Cup with Toulon, 17 kicks from 17 in the knockouts", "يفوز بكأس هاينكن مع تولون، 17 ركلة ناجحة من 17 في الأدوار الإقصائية", "Toulon ile Heineken Kupası; eleme turlarında 17'de 17 vuruş", "Gagne la Coupe d'Europe avec Toulon, 17 tirs réussis sur 17 en phase finale", "Gana la Copa Heineken con Toulon, 17 de 17 patadas en eliminatorias")),
                 (2014, T("Signs off with the Heineken Cup and Top 14 double", "يختم مسيرته بثنائية كأس هاينكن والدوري الفرنسي", "Kariyerini Heineken Kupası ve Top 14 çiftiyle noktalar", "Termine par le doublé Coupe d'Europe – Top 14", "Se despide con el doblete Copa Heineken y Top 14"))]),

    legend(id="odriscoll", sport="rugby", rank=5, category="backs", region="europe", flag="irl", rev=1388001752,
        name=T("Brian O'Driscoll", "برايان أودريسكول", "Brian O'Driscoll", "Brian O'Driscoll", "Brian O'Driscoll"),
        nickname=T("BOD", "BOD", "BOD", "BOD", "BOD"),
        country=C_IRL, born="1979-01-21", died=None, position=P_CTR,
        photo=photo("https://thumb.wikimedia.org/wikipedia/commons/thumb/5/58/Brian_O%27Driscoll_2.jpg/1280px-Brian_O%27Driscoll_2.jpg",
                    "Paul Walsh from Dublin, Ireland", "CC BY 2.0", "https://creativecommons.org/licenses/by/2.0",
                    "https://commons.wikimedia.org/wiki/File:Brian_O'Driscoll_2.jpg", 1400),
        bio=T("Ireland and Leinster outside centre who captained Ireland to the 2009 Grand Slam and the Lions in 2005. 141 Tests, Ireland's record try scorer (46) and the Six Nations record holder (26 tries).",
              "لاعب وسط خارجي لأيرلندا ولينستر قاد أيرلندا إلى الغراند سلام 2009 والأسود البريطانية عام 2005. 141 مباراة دولية، والهداف التاريخي لأيرلندا بالمحاولات (46) وصاحب الرقم القياسي في الأمم الست (26 محاولة).",
              "İrlanda'yı 2009 Grand Slam'ine, Lions'u 2005'te yöneten İrlanda ve Leinster dış orta oyuncusu. 141 Test, İrlanda'nın rekor try sahibi (46) ve Altı Uluslar rekortmeni (26 try).",
              "Centre de l'Irlande et du Leinster, capitaine de l'Irlande pour le Grand Chelem 2009 et des Lions en 2005. 141 Tests, meilleur marqueur d'essais de l'Irlande (46) et recordman du Tournoi des Six Nations (26 essais).",
              "Centro de Irlanda y Leinster que capitaneó a Irlanda al Grand Slam de 2009 y a los Lions en 2005. 141 partidos, máximo anotador de ensayos de Irlanda (46) y récord del Seis Naciones (26 ensayos)."),
        career=[("1999–2014", "Leinster"), ("1999–2014", "Ireland")],
        titles=[group(G_ICC, [item(T("Six Nations", "بطولة الأمم الست", "Altı Uluslar", "Tournoi des Six Nations", "Seis Naciones"), 2, "2009, 2014"),
                              item(T("Grand Slam", "الغراند سلام", "Grand Slam", "Grand Chelem", "Grand Slam"), 1, "2009")]),
                group(G_CLUB, [item(T("Heineken Cup", "كأس هاينكن", "Heineken Kupası", "Coupe d'Europe (Heineken Cup)", "Copa Heineken"), 3, "2009, 2011, 2012")]),
                group(G_IND, [item(T("Six Nations Player of the Tournament", "أفضل لاعب في بطولة الأمم الست", "Altı Uluslar Turnuvanın Oyuncusu", "Meilleur joueur du Tournoi des Six Nations", "Mejor jugador del Seis Naciones"), 3, "2006, 2007, 2009"),
                              item(N_WRHOF, 1, "2016")])],
        stats=[stat("caps", L_CAPS, 141, 1388001752, "133 Ireland + 8 British & Irish Lions."),
               stat("tries", T("Ireland tries", "المحاولات مع أيرلندا", "İrlanda try'ı", "Essais avec l'Irlande", "Ensayos con Irlanda"), 46, 1388001752),
               stat("sixNationsTries", T("Six Nations tries", "محاولات الأمم الست", "Altı Uluslar try'ı", "Essais dans le Tournoi", "Ensayos en el Seis Naciones"), 26, 1388001752)],
        records=[T("Most Six Nations tries: 26", "أكثر المحاولات في بطولة الأمم الست: 26", "Altı Uluslar'da en çok try: 26", "Plus d'essais dans le Tournoi des Six Nations : 26", "Más ensayos en el Seis Naciones: 26"),
                 T("Ireland's record try scorer: 46", "الهداف التاريخي لأيرلندا بالمحاولات: 46", "İrlanda'nın rekor try sahibi: 46", "Meilleur marqueur d'essais de l'Irlande : 46", "Máximo anotador de ensayos de Irlanda: 46")],
        moments=[(2000, T("Hat-trick of tries in Paris, Ireland's first win there since 1972", "ثلاثية محاولات في باريس، أول فوز لأيرلندا هناك منذ 1972", "Paris'te üç try; İrlanda'nın 1972'den beri orada ilk galibiyeti", "Triplé d'essais à Paris, première victoire irlandaise là-bas depuis 1972", "Triplete de ensayos en París, la primera victoria de Irlanda allí desde 1972")),
                 (2005, T("Captains the British & Irish Lions in New Zealand", "يقود الأسود البريطانية والأيرلندية في نيوزيلندا", "British & Irish Lions'a Yeni Zelanda'da kaptanlık eder", "Capitaine des Lions britanniques et irlandais en Nouvelle-Zélande", "Capitanea a los British & Irish Lions en Nueva Zelanda")),
                 (2009, T("Grand Slam with Ireland, the first in 61 years, and the Heineken Cup with Leinster", "الغراند سلام مع أيرلندا لأول مرة منذ 61 عاماً وكأس هاينكن مع لينستر", "İrlanda ile 61 yıl sonra ilk Grand Slam ve Leinster ile Heineken Kupası", "Grand Chelem avec l'Irlande, le premier en 61 ans, et Coupe d'Europe avec le Leinster", "Grand Slam con Irlanda, el primero en 61 años, y Copa Heineken con Leinster")),
                 (2014, T("Final season ends with the Six Nations title won in Paris", "يختم موسمه الأخير بلقب الأمم الست في باريس", "Son sezonu Paris'te kazanılan Altı Uluslar şampiyonluğuyla biter", "Sa dernière saison s'achève sur le titre des Six Nations gagné à Paris", "Su última temporada termina con el Seis Naciones ganado en París"))]),
]

SPORTS = [
    {"id": "cricket", "en": "Cricket", "ar": "الكريكيت", "t": {"tr": "Kriket", "fr": "Cricket", "es": "Críquet"},
     "categories": [
        {"id": "bat", "en": "Batters", "ar": "الضاربون", "t": {"tr": "Vurucular", "fr": "Batteurs", "es": "Bateadores"}},
        {"id": "allround", "en": "All-rounders", "ar": "اللاعبون الشاملون", "t": {"tr": "Çok yönlüler", "fr": "Polyvalents", "es": "Todoterrenos"}},
        {"id": "bowl", "en": "Bowlers", "ar": "الرماة", "t": {"tr": "Atıcılar", "fr": "Lanceurs", "es": "Lanzadores"}}]},
    {"id": "rugby", "en": "Rugby", "ar": "الرغبي", "t": {"tr": "Ragbi", "fr": "Rugby", "es": "Rugby"},
     "categories": [
        {"id": "forwards", "en": "Forwards", "ar": "المهاجمون", "t": {"tr": "Forvetler", "fr": "Avants", "es": "Delanteros"}},
        {"id": "backs", "en": "Backs", "ar": "الخط الخلفي", "t": {"tr": "Arkalar", "fr": "Trois-quarts", "es": "Tres cuartos"}}]},
]

LISTS = [
    {"id": "cricket-men", "sport": "cricket", "gender": "men", "leagues": ["cricket/8044", "cricket/20921"],
     "titleEn": "Cricket", "titleAr": "الكريكيت", "titleT": {"tr": "Kriket", "fr": "Cricket", "es": "Críquet"},
     "publication": "Wisden Cricketers' Almanack", "publicationAr": "تقويم ويزدن للكريكيت", "year": 2000, "date": "2000 edition",
     "article": "Wisden Cricketers of the Century", "url": "https://en.wikipedia.org/w/index.php?oldid=1364737527", "ranked": True,
     "noteEn": "Five players chosen by a 100-member panel; shown in order of votes.", "fallbackEn": None,
     "statsSite": "Wikipedia", "entries": [{"id": i, "rank": n} for n, i in enumerate(["bradman", "sobers", "hobbs", "warne", "vivrichards"], 1)]},
    {"id": "rugby-men", "sport": "rugby", "gender": "men",
     "leagues": ["rugby/180659", "rugby/244293", "rugby/267979", "rugby/270557", "rugby/242041", "rugby/164205", "rugby/289234"],
     "titleEn": "Rugby", "titleAr": "الرغبي", "titleT": {"tr": "Ragbi", "fr": "Rugby", "es": "Rugby"},
     "publication": "Radio Times", "publicationAr": "راديو تايمز", "year": 2023, "date": "published 23 February 2023",
     "article": "Best rugby players of all time ranked", "url": "https://www.radiotimes.com/tv/sport/rugby-union/best-rugby-players-all-time/",
     "ranked": True, "noteEn": "Top 5 of the article's 10.", "fallbackEn": None, "statsSite": "Wikipedia",
     "entries": [{"id": i, "rank": n} for n, i in enumerate(["lomu", "mccaw", "dcarter", "wilkinson", "odriscoll"], 1)]},
]

SUNWEN = {
    "nameEn": "Sun Wen", "nameAr": "سن وين", "country": "China", "countryAr": "الصين", "born": "1973-04-06", "died": None,
    "status": "retired", "photo": {"url": "", "author": "", "license": "", "licenseUrl": None, "page": ""},
    "wiki": "https://en.wikipedia.org/w/index.php?oldid=1381981785",
    "bioEn": "Chinese forward and former China captain, named FIFA Female Player of the Century in 2000 jointly with Michelle Akers. Golden Ball and Golden Boot at the 1999 Women's World Cup.",
    "bioAr": "مهاجمة صينية وقائدة سابقة لمنتخب الصين، اختيرت أفضل لاعبة في القرن من فيفا عام 2000 مناصفة مع ميشيل أكرز. نالت الكرة الذهبية والحذاء الذهبي في كأس العالم للسيدات 1999.",
    "bioT": {"tr": "Çinli forvet ve eski Çin kaptanı; 2000'de Michelle Akers ile birlikte FIFA Yüzyılın Kadın Oyuncusu seçildi. 1999 Kadınlar Dünya Kupası'nda Altın Top ve Altın Ayakkabı.",
             "fr": "Attaquante et ancienne capitaine de la Chine, élue joueuse du siècle par la FIFA en 2000 avec Michelle Akers. Ballon d'or et Soulier d'or de la Coupe du monde féminine 1999.",
             "es": "Delantera y excapitana de China, elegida por la FIFA jugadora del siglo en 2000 junto a Michelle Akers. Balón de Oro y Bota de Oro del Mundial femenino de 1999."},
    "countryT": {"tr": "Çin", "fr": "Chine", "es": "China"},
    "names": {"en": "Sun Wen", "ar": "سن وين", "tr": "Sun Wen", "fr": "Sun Wen", "es": "Sun Wen"},
    "flagCode": "chn",
}


def main():
    d = json.load(open(PATH))
    ids = {l["id"] for l in LEGENDS}
    d["legends"] = [l for l in d["legends"] if l["id"] not in ids] + LEGENDS
    sids = {s["id"] for s in SPORTS}
    d["sports"] = [s for s in d["sports"] if s["id"] not in sids] + SPORTS
    lids = {l["id"] for l in LISTS}
    d["lists"] = [l for l in d["lists"] if l["id"] not in lids] + LISTS
    for l in d["legends"]:
        if l["id"] == "sunwen":
            l.update(SUNWEN)
    d["researchedOn"] = AS_OF
    d["version"] = max(d.get("version", 6), 7)
    with open(PATH, "w") as f:
        json.dump(d, f, ensure_ascii=False, separators=(",", ":"))
    print(len(d["legends"]), "legends;", len(d["lists"]), "lists")


if __name__ == "__main__":
    main()
