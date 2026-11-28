#!/usr/bin/env python3
"""Builds App/Resources/legends.json from figures researched on 2026-11-28.

Every number below was read from the cited source on 2026-11-28 (Wikipedia article at the
revision id in revs.json, plus the official/public API named). Nothing is rounded: the app shows
exact values only. Live legends (Ovechkin, Ohtani, LeBron, Messi, Ronaldo) carry a documented
base + a `live` block the app uses to fetch current production.

Run:  python3 Scripts/gen_legends.py   (writes ../App/Resources/legends.json)
"""
import json, os, re

HERE = os.path.dirname(os.path.abspath(__file__))
IMAGES = json.load(open(os.path.join(HERE, "images.json")))
REVS = json.load(open(os.path.join(HERE, "revs.json")))
AS_OF = "2026-11-28"

def wiki(title):
    rev = REVS.get(title, {}).get("revid")
    url = f"https://en.wikipedia.org/w/index.php?oldid={rev}" if rev else "https://en.wikipedia.org/wiki/" + title.replace(" ", "_")
    return {"name": "Wikipedia", "url": url}

ESPN = lambda path: {"name": "ESPN", "url": f"https://site.web.api.espn.com/apis/common/v3/sports/{path}/stats"}
NHL = lambda pid: {"name": "NHL API", "url": f"https://api-web.nhle.com/v1/player/{pid}/landing"}
MLB = lambda pid: {"name": "MLB Stats API", "url": f"https://statsapi.mlb.com/api/v1/people/{pid}/stats?stats=career&group=hitting,pitching"}

def photo(title):
    i = IMAGES[title]
    artist = re.sub(r"(Unknown author)+", "Unknown author", i.get("artist") or "Unknown author")
    return {"url": i["thumb"], "author": artist[:80], "license": i["license"],
            "licenseUrl": i.get("licenseUrl"), "page": i["page"]}

def st(key, en, ar, value, src, as_of=AS_OF, note=None, disputed=False, snapshot=False, unit=None):
    d = {"key": key, "labelEn": en, "labelAr": ar, "value": value, "asOf": as_of, "sources": src}
    if note: d["note"] = note
    if disputed: d["disputed"] = True
    if snapshot: d["snapshot"] = True
    if unit: d["unit"] = unit
    return d

def T(en, ar, items):  # title group
    return {"groupEn": en, "groupAr": ar, "items": [{"nameEn": a, "nameAr": b, "count": c, "years": y} for a, b, c, y in items]}

L = []
def legend(id, title, sport, nameAr, country, countryAr, born, died, status, bioEn, bioAr, career, titles, stats, records, live=None, espn=None, milestones=None, name_en=None):
    L.append({"id": id, "sport": sport, "nameEn": name_en or title, "nameAr": nameAr, "country": country, "countryAr": countryAr,
              "born": born, "died": died, "status": status, "photo": photo(title), "wiki": wiki(title)["url"],
              "bioEn": bioEn, "bioAr": bioAr, "career": [{"years": y, "team": t} for y, t in career],
              "titles": titles, "stats": stats, "records": [{"en": e, "ar": a} for e, a in records],
              **({"live": live} if live else {}), **({"espnAthleteId": espn} if espn else {}),
              "milestones": [{"date": d, "en": e, "ar": a} for d, e, a in (milestones or [])]})

# ---------------------------------------------------------------- SOCCER
W = wiki("Lionel Messi")
legend("messi", "Lionel Messi", "soccer", "ليونيل ميسي", "Argentina", "الأرجنتين", "1987-06-24", None, "active",
  "Argentine forward, the most decorated player in professional football with 47 team trophies and a record eight Ballons d'Or. Won the 2022 World Cup and plays for Inter Miami.",
  "مهاجم أرجنتيني، أكثر لاعب تتويجاً في تاريخ كرة القدم الاحترافية بـ47 لقباً جماعياً ورقم قياسي من 8 كرات ذهبية. فاز بكأس العالم 2022 ويلعب لإنتر ميامي.",
  [("2003–2004", "Barcelona C"), ("2004–2005", "Barcelona B"), ("2004–2021", "Barcelona"), ("2021–2023", "Paris Saint-Germain"), ("2023–", "Inter Miami"), ("2005–2026", "Argentina")],
  [T("International", "دولية", [("FIFA World Cup", "كأس العالم", 1, "2022"), ("Copa América", "كوبا أمريكا", 2, "2021, 2024"), ("Finalissima", "الفيناليسيما", 1, "2022"), ("Olympic gold", "ذهبية أولمبية", 1, "2008")]),
   T("Club", "الأندية", [("UEFA Champions League", "دوري أبطال أوروبا", 4, "with Barcelona"), ("La Liga", "الدوري الإسباني", 10, "with Barcelona"), ("Ligue 1", "الدوري الفرنسي", 2, "with PSG"), ("All team trophies", "مجموع الألقاب الجماعية", 47, "career")]),
   T("Individual", "فردية", [("Ballon d'Or", "الكرة الذهبية", 8, ""), ("European Golden Shoe", "الحذاء الذهبي الأوروبي", 6, ""), ("FIFA best player", "أفضل لاعب من فيفا", 8, "")])],
  [st("goals", "Senior goals (club + Argentina)", "الأهداف (أندية + منتخب)", 948, [W],
      note="Club 822 (incl. Barcelona B/C, as of match of 2026-11-21) + Argentina 126.", as_of="2026-11-21"),
   st("apps", "Senior appearances", "المباريات", 1218, [W], note="Club 1,010 + Argentina 208.", as_of="2026-11-21"),
   st("clubGoals", "Club goals", "أهداف الأندية", 822, [W], as_of="2026-11-21"),
   st("intlGoals", "International goals", "الأهداف الدولية", 126, [W]),
   st("intlCaps", "International caps", "المباريات الدولية", 208, [W]),
   st("ballonDor", "Ballons d'Or", "الكرات الذهبية", 8, [W]),
   st("trophies", "Team trophies", "الألقاب الجماعية", 47, [W]),
   st("worldCups", "World Cups won", "كؤوس العالم", 1, [W])],
  [("Most Ballons d'Or (8)", "أكثر لاعب فوزاً بالكرة الذهبية (8)"), ("Most goals for a single club: 672 for Barcelona", "أكثر أهداف لنادٍ واحد: 672 لبرشلونة"),
   ("Most La Liga goals: 474", "الهداف التاريخي للدوري الإسباني: 474"), ("Argentina's top scorer (126) and most-capped player (208)", "هداف الأرجنتين التاريخي (126) والأكثر مشاركة (208)")],
  live={"provider": "espnSoccer", "baseKeys": ["goals", "apps", "clubGoals"], "since": "2026-11-21",
        "teams": [{"league": "usa.1", "teamId": "20232"}]}, espn="45843")

W = wiki("Cristiano Ronaldo")
legend("ronaldo", "Cristiano Ronaldo", "soccer", "كريستيانو رونالدو", "Portugal", "البرتغال", "1985-02-05", None, "active",
  "Portuguese forward and the top goalscorer in football history, with records for most international caps and goals. Won five Champions Leagues and plays for Al-Nassr.",
  "مهاجم برتغالي وهداف كرة القدم التاريخي، يحمل أرقام أكثر المباريات والأهداف الدولية. فاز بدوري الأبطال 5 مرات ويلعب للنصر.",
  [("2002–2003", "Sporting CP"), ("2003–2009", "Manchester United"), ("2009–2018", "Real Madrid"), ("2018–2021", "Juventus"), ("2021–2022", "Manchester United"), ("2023–", "Al-Nassr"), ("2003–2026", "Portugal")],
  [T("International", "دولية", [("UEFA European Championship", "كأس أمم أوروبا", 1, "2016"), ("UEFA Nations League", "دوري الأمم الأوروبية", 2, "2019, 2025")]),
   T("Club", "الأندية", [("UEFA Champions League", "دوري أبطال أوروبا", 5, "1 Man Utd, 4 Real Madrid"), ("Premier League", "الدوري الإنجليزي", 3, "2007–2009"), ("La Liga", "الدوري الإسباني", 2, ""), ("Serie A", "الدوري الإيطالي", 2, ""), ("Saudi Pro League", "الدوري السعودي", 1, "2026"), ("All trophies", "مجموع الألقاب", 35, "career")]),
   T("Individual", "فردية", [("Ballon d'Or", "الكرة الذهبية", 5, ""), ("European Golden Shoe", "الحذاء الذهبي الأوروبي", 4, ""), ("UEFA Player of the Year", "أفضل لاعب في أوروبا", 3, "")])],
  [st("goals", "Senior goals (club + Portugal)", "الأهداف (أندية + منتخب)", 987, [W],
      note="Club 841 (as of match of 2026-11-24) + Portugal 146.", as_of="2026-11-24"),
   st("apps", "Senior appearances", "المباريات", 1347, [W], note="Club 1,113 + Portugal 234.", as_of="2026-11-24"),
   st("clubGoals", "Club goals", "أهداف الأندية", 841, [W], as_of="2026-11-24"),
   st("intlGoals", "International goals", "الأهداف الدولية", 146, [W]),
   st("intlCaps", "International caps", "المباريات الدولية", 234, [W]),
   st("ballonDor", "Ballons d'Or", "الكرات الذهبية", 5, [W]),
   st("trophies", "Trophies", "الألقاب", 35, [W]),
   st("worldCups", "World Cups won", "كؤوس العالم", 0, [W])],
  [("Most men's international goals (146)", "أكثر أهداف دولية للرجال (146)"), ("Most international appearances (234)", "أكثر مباريات دولية (234)"),
   ("Most international victories (141)", "أكثر انتصارات دولية (141)"), ("Only player with 100 goals for four clubs", "اللاعب الوحيد الذي سجّل 100 هدف مع أربعة أندية")],
  live={"provider": "espnSoccer", "baseKeys": ["goals", "apps", "clubGoals"], "since": "2026-11-24",
        "teams": [{"league": "ksa.1", "teamId": "817"}]}, espn="22774")

W = wiki("Pelé")
legend("pele", "Pelé", "soccer", "بيليه", "Brazil", "البرازيل", "1940-10-23", "2022-12-29", "retired",
  "Brazilian forward, the only player to win three World Cups (1958, 1962, 1970). Named Athlete of the Century by the IOC in 1999.",
  "مهاجم برازيلي، اللاعب الوحيد الذي فاز بثلاث كؤوس عالم (1958 و1962 و1970). اختارته اللجنة الأولمبية رياضي القرن عام 1999.",
  [("1956–1974", "Santos"), ("1975–1977", "New York Cosmos"), ("1957–1971", "Brazil")],
  [T("International", "دولية", [("FIFA World Cup", "كأس العالم", 3, "1958, 1962, 1970")]),
   T("Club", "الأندية", [("Copa Libertadores", "كأس ليبرتادوريس", 2, "1962, 1963"), ("Intercontinental Cup", "كأس الإنتركونتيننتال", 2, "1962, 1963")])],
  [st("goals", "Goals incl. friendlies (Guinness)", "الأهداف مع الودية (غينيس)", 1279, [W], disputed=True,
      note="1,279 in 1,363 games includes exhibition games. League + state-league goals: 606 in 647."),
   st("leagueGoals", "League goals", "أهداف الدوري", 606, [W]),
   st("intlGoals", "International goals", "الأهداف الدولية", 77, [W]),
   st("intlCaps", "International caps", "المباريات الدولية", 92, [W]),
   st("worldCups", "World Cups won", "كؤوس العالم", 3, [W]),
   st("santosGoals", "Santos goals (club record)", "أهداف سانتوس", 643, [W])],
  [("Only player with three World Cups", "اللاعب الوحيد المتوج بثلاث كؤوس عالم"), ("Youngest World Cup winner (17)", "أصغر فائز بكأس العالم (17 عاماً)")])

W = wiki("Diego Maradona")
legend("maradona", "Diego Maradona", "soccer", "دييغو مارادونا", "Argentina", "الأرجنتين", "1960-10-30", "2020-11-25", "retired",
  "Argentine playmaker who captained Argentina to the 1986 World Cup and won the Golden Ball. Led Napoli to its first two Serie A titles.",
  "صانع ألعاب أرجنتيني قاد منتخب بلاده للفوز بكأس العالم 1986 ونال الكرة الذهبية للبطولة. قاد نابولي لأول لقبين في الدوري الإيطالي.",
  [("1976–1981", "Argentinos Juniors"), ("1981–1982", "Boca Juniors"), ("1982–1984", "Barcelona"), ("1984–1991", "Napoli"), ("1992–1993", "Sevilla"), ("1993–1994", "Newell's Old Boys"), ("1995–1997", "Boca Juniors"), ("1977–1994", "Argentina")],
  [T("International", "دولية", [("FIFA World Cup", "كأس العالم", 1, "1986"), ("FIFA World Youth Championship", "كأس العالم للشباب", 1, "1979")]),
   T("Club", "الأندية", [("Serie A", "الدوري الإيطالي", 2, "1987, 1990"), ("UEFA Cup", "كأس الاتحاد الأوروبي", 1, "1988–89"), ("Coppa Italia", "كأس إيطاليا", 1, "1987"), ("Copa del Rey", "كأس ملك إسبانيا", 1, "1983")])],
  [st("goals", "League goals", "أهداف الدوري", 259, [W], note="League goals only (491 apps)."),
   st("intlGoals", "International goals", "الأهداف الدولية", 34, [W]),
   st("intlCaps", "International caps", "المباريات الدولية", 91, [W]),
   st("worldCups", "World Cups won", "كؤوس العالم", 1, [W])],
  [("1986 World Cup Golden Ball", "الكرة الذهبية لكأس العالم 1986"), ("Twice world-record transfer (1982, 1984)", "رقم قياسي عالمي للانتقال مرتين (1982 و1984)")])

# ---------------------------------------------------------------- NBA
W = wiki("Michael Jordan"); E = ESPN("basketball/nba/athletes/1035")
legend("jordan", "Michael Jordan", "basketball", "مايكل جوردن", "United States", "الولايات المتحدة", "1963-02-17", None, "retired",
  "Six-time NBA champion and six-time Finals MVP with the Chicago Bulls, holder of the highest career scoring average in NBA history.",
  "بطل الدوري الأمريكي 6 مرات وأفضل لاعب في النهائيات 6 مرات مع شيكاغو بولز.",
  [("1984–1993", "Chicago Bulls"), ("1995–1998", "Chicago Bulls"), ("2001–2003", "Washington Wizards")],
  [T("NBA", "الدوري الأمريكي", [("NBA championship", "بطولة الدوري", 6, "1991–93, 1996–98")]), T("Olympics", "الأولمبياد", [("Olympic gold", "ذهبية أولمبية", 2, "1984, 1992")])],
  [st("points", "Career points", "النقاط", 32292, [W, E]), st("ppg", "Points per game", "معدل النقاط", 30.1, [W]),
   st("rebounds", "Rebounds", "المتابعات", 6672, [W, E]), st("assists", "Assists", "التمريرات الحاسمة", 5633, [W, E]),
   st("games", "Games", "المباريات", 1072, [E]), st("titles", "NBA titles", "ألقاب الدوري", 6, [W])],
  [("Highest career scoring average: 30.1 ppg", "أعلى معدل تهديف في المسيرة: 30.1 نقطة")])

W = wiki("LeBron James"); E = ESPN("basketball/nba/athletes/1966")
legend("lebron", "LeBron James", "basketball", "ليبرون جيمس", "United States", "الولايات المتحدة", "1984-12-30", None, "active",
  "The NBA's all-time leading scorer, a four-time champion and four-time MVP, now in a record 24th season with the Philadelphia 76ers.",
  "الهداف التاريخي للدوري الأمريكي، بطل 4 مرات وأفضل لاعب 4 مرات، ويلعب موسمه الـ24 القياسي مع فيلادلفيا سفنتي سيكسرز.",
  [("2003–2010", "Cleveland Cavaliers"), ("2010–2014", "Miami Heat"), ("2014–2018", "Cleveland Cavaliers"), ("2018–2026", "Los Angeles Lakers"), ("2026–", "Philadelphia 76ers")],
  [T("NBA", "الدوري الأمريكي", [("NBA championship", "بطولة الدوري", 4, "2012, 2013, 2016, 2020"), ("NBA MVP", "أفضل لاعب", 4, ""), ("Finals MVP", "أفضل لاعب في النهائيات", 4, ""), ("All-Star selections", "اختيارات كل النجوم", 22, "")]),
   T("Olympics", "الأولمبياد", [("Olympic gold", "ذهبية أولمبية", 3, "2008, 2012, 2024")])],
  [st("points", "Career points", "النقاط", 43718, [E], note="Regular-season career totals."),
   st("ppg", "Points per game", "معدل النقاط", 26.7, [E]),
   st("rebounds", "Rebounds", "المتابعات", 12206, [E]), st("assists", "Assists", "التمريرات الحاسمة", 12125, [E]),
   st("games", "Games", "المباريات", 1638, [E]), st("titles", "NBA titles", "ألقاب الدوري", 4, [W])],
  [("NBA all-time leading scorer", "الهداف التاريخي للدوري"), ("Most All-Star selections (22)", "أكثر اختيارات لمباراة كل النجوم (22)"), ("Most seasons played (24)", "أكثر المواسم لعباً (24)")],
  live={"provider": "espnNBA", "athleteId": "1966", "map": {"PTS": "points", "REB": "rebounds", "AST": "assists"}, "gamesKey": "games"})

W = wiki("Kareem Abdul-Jabbar"); E = ESPN("basketball/nba/athletes/4145")
legend("kareem", "Kareem Abdul-Jabbar", "basketball", "كريم عبد الجبار", "United States", "الولايات المتحدة", "1947-04-16", None, "retired",
  "Six-time NBA champion and record six-time MVP who held the career scoring record from 1984 until 2023.",
  "بطل الدوري 6 مرات وصاحب الرقم القياسي بـ6 جوائز أفضل لاعب، احتفظ بالرقم القياسي للنقاط من 1984 حتى 2023.",
  [("1969–1975", "Milwaukee Bucks"), ("1975–1989", "Los Angeles Lakers")],
  [T("NBA", "الدوري الأمريكي", [("NBA championship", "بطولة الدوري", 6, "1971, 1980, 1982, 1985, 1987, 1988"), ("NBA MVP", "أفضل لاعب", 6, ""), ("Finals MVP", "أفضل لاعب في النهائيات", 2, "")])],
  [st("points", "Career points", "النقاط", 38387, [W, E]), st("ppg", "Points per game", "معدل النقاط", 24.6, [W]),
   st("rebounds", "Rebounds", "المتابعات", 17440, [W], disputed=True,
      note="Official total 17,440. Some records list 12,369 because offensive/defensive rebounds were only split from 1973–74."),
   st("assists", "Assists", "التمريرات الحاسمة", 5660, [W, E]), st("games", "Games", "المباريات", 1560, [E]),
   st("titles", "NBA titles", "ألقاب الدوري", 6, [W])],
  [("Record six NBA MVP awards", "رقم قياسي: 6 جوائز أفضل لاعب")])

# ---------------------------------------------------------------- NFL
W = wiki("Tom Brady"); E = ESPN("football/nfl/athletes/2330")
legend("brady", "Tom Brady", "football", "توم برادي", "United States", "الولايات المتحدة", "1977-08-03", None, "retired",
  "Quarterback with a record seven Super Bowl wins and five Super Bowl MVPs, for New England and Tampa Bay.",
  "لاعب وسط ميدان (كوارترباك) فاز بالسوبر بول 7 مرات (رقم قياسي) مع نيو إنغلاند وتامبا باي.",
  [("2000–2019", "New England Patriots"), ("2020–2022", "Tampa Bay Buccaneers")],
  [T("NFL", "الدوري", [("Super Bowl", "السوبر بول", 7, "XXXVI, XXXVIII, XXXIX, XLIX, LI, LIII, LV"), ("Super Bowl appearances", "مشاركات في السوبر بول", 10, "")])],
  [st("passYards", "Passing yards", "ياردات التمرير", 89214, [W, E]), st("passTD", "Passing TDs", "تمريرات الهبوط", 649, [W, E]),
   st("int", "Interceptions", "الاعتراضات", 212, [W, E]), st("rating", "Passer rating", "تقييم التمرير", 97.2, [W, E]),
   st("superBowls", "Super Bowl wins", "ألقاب السوبر بول", 7, [W]), st("games", "Games", "المباريات", 335, [E])],
  [("Most Super Bowl wins (7) and appearances (10)", "أكثر فوز بالسوبر بول (7) ومشاركة (10)"), ("Oldest NFL MVP (40)", "أكبر أفضل لاعب سناً (40)")])

W = wiki("Peyton Manning"); E = ESPN("football/nfl/athletes/1428")
legend("manning", "Peyton Manning", "football", "بايتون مانينغ", "United States", "الولايات المتحدة", "1976-03-24", None, "retired",
  "Quarterback who won Super Bowls with Indianapolis and Denver and holds the record for most NFL MVP awards.",
  "كوارترباك فاز بالسوبر بول مع إنديانابوليس ودنفر ويحمل الرقم القياسي لأكثر جوائز أفضل لاعب.",
  [("1998–2011", "Indianapolis Colts"), ("2012–2015", "Denver Broncos")],
  [T("NFL", "الدوري", [("Super Bowl", "السوبر بول", 2, "XLI, 50")])],
  [st("passYards", "Passing yards", "ياردات التمرير", 71940, [W, E]), st("passTD", "Passing TDs", "تمريرات الهبوط", 539, [W, E]),
   st("int", "Interceptions", "الاعتراضات", 251, [W, E]), st("rating", "Passer rating", "تقييم التمرير", 96.5, [W, E]),
   st("superBowls", "Super Bowl wins", "ألقاب السوبر بول", 2, [W]), st("games", "Games", "المباريات", 266, [E])],
  [("Most NFL MVP awards", "أكثر جوائز أفضل لاعب"), ("First starting QB to win the Super Bowl with two franchises", "أول كوارترباك أساسي يفوز بالسوبر بول مع فريقين")])

# ---------------------------------------------------------------- NHL
W = wiki("Wayne Gretzky"); N = NHL(8447400)
legend("gretzky", "Wayne Gretzky", "hockey", "واين غريتسكي", "Canada", "كندا", "1961-01-26", None, "retired",
  "'The Great One' — four Stanley Cups with Edmonton and 61 NHL records at retirement in 1999.",
  "«العظيم» — 4 كؤوس ستانلي مع إدمونتون و61 رقماً قياسياً عند اعتزاله عام 1999.",
  [("1978–1979", "Indianapolis Racers"), ("1979–1988", "Edmonton Oilers"), ("1988–1996", "Los Angeles Kings"), ("1996", "St. Louis Blues"), ("1996–1999", "New York Rangers")],
  [T("NHL", "الدوري", [("Stanley Cup", "كأس ستانلي", 4, "Edmonton"), ("Hart Trophy (MVP)", "جائزة هارت (أفضل لاعب)", 9, ""), ("Art Ross Trophy", "جائزة آرت روس", 10, ""), ("Conn Smythe Trophy", "جائزة كون سمايث", 2, "")])],
  [st("goals", "Regular-season goals", "الأهداف", 894, [N, W]), st("assists", "Assists", "التمريرات الحاسمة", 1963, [N]),
   st("points", "Points", "النقاط", 2857, [N]), st("games", "Games", "المباريات", 1487, [N]),
   st("playoffPoints", "Playoff points", "نقاط الأدوار الإقصائية", 382, [N]), st("cups", "Stanley Cups", "كؤوس ستانلي", 4, [W])],
  [("Only player with a 200-point season (four times)", "اللاعب الوحيد بموسم 200 نقطة (4 مرات)"), ("61 NHL records at retirement", "61 رقماً قياسياً عند الاعتزال")])

W = wiki("Alexander Ovechkin"); N = NHL(8471214)
legend("ovechkin", "Alexander Ovechkin", "hockey", "ألكسندر أوفيتشكين", "Russia", "روسيا", "1985-09-17", None, "active",
  "Washington Capitals captain and the NHL's all-time regular-season goals leader, the only player with 900 goals.",
  "قائد واشنطن كابيتالز والهداف التاريخي للموسم العادي في الدوري، اللاعب الوحيد الذي سجل 900 هدف.",
  [("2001–2005", "Dynamo Moscow"), ("2005–", "Washington Capitals")],
  [T("NHL", "الدوري", [("Stanley Cup", "كأس ستانلي", 1, "2018"), ("Conn Smythe Trophy", "جائزة كون سمايث", 1, "2018"), ("Hart Trophy (MVP)", "جائزة هارت (أفضل لاعب)", 3, "2008, 2009, 2013")])],
  [st("goals", "Regular-season goals", "الأهداف", 930, [N, W]), st("assists", "Assists", "التمريرات الحاسمة", 764, [N]),
   st("points", "Points", "النقاط", 1694, [N]), st("games", "Games", "المباريات", 1596, [N]),
   st("playoffPoints", "Playoff points", "نقاط الأدوار الإقصائية", 147, [N]), st("cups", "Stanley Cups", "كؤوس ستانلي", 1, [W])],
  [("Most NHL regular-season goals", "أكثر أهداف في الموسم العادي"), ("Most 40-goal seasons (14)", "أكثر مواسم بـ40 هدفاً (14)")],
  live={"provider": "nhl", "playerId": "8471214", "map": {"goals": "goals", "assists": "assists", "points": "points", "gamesPlayed": "games"}, "playoffPointsKey": "playoffPoints"})

# ---------------------------------------------------------------- MLB
W = wiki("Babe Ruth"); M = MLB(121578)
legend("ruth", "Babe Ruth", "baseball", "بيب روث", "United States", "الولايات المتحدة", "1895-02-06", "1948-08-16", "retired",
  "'The Bambino' — 714 home runs and seven World Series titles; an elite pitcher before becoming baseball's greatest slugger.",
  "«البامبينو» — 714 ضربة كاملة و7 ألقاب في السلسلة العالمية؛ كان رامياً مميزاً قبل أن يصبح أعظم ضارب.",
  [("1914–1919", "Boston Red Sox"), ("1920–1934", "New York Yankees"), ("1935", "Boston Braves")],
  [T("MLB", "الدوري", [("World Series", "السلسلة العالمية", 7, "3 Red Sox, 4 Yankees")])],
  [st("hr", "Home runs", "الضربات الكاملة", 714, [W, M]), st("hits", "Hits", "الضربات", 2873, [W, M]),
   st("rbi", "Runs batted in", "النقاط المسجلة", 2214, [W, M], disputed=True, note="Records differ by one: 2,214 vs 2,213."),
   st("avg", "Batting average", "معدل الضرب", 0.342, [W, M]),
   st("wins", "Pitching wins", "انتصارات الرمي", 94, [W, M]), st("era", "ERA", "معدل الأشواط المكتسبة", 2.28, [W, M]),
   st("pitchK", "Strikeouts (pitching)", "الإقصاءات (رمي)", 488, [W, M]), st("ws", "World Series", "السلسلة العالمية", 7, [W])],
  [("60 home runs in 1927 (then a record)", "60 ضربة كاملة عام 1927 (رقم قياسي حينها)"), ("Led the AL in home runs 12 times", "تصدر الدوري الأمريكي في الضربات الكاملة 12 مرة")])

W = wiki("Shohei Ohtani"); M = MLB(660271)
legend("ohtani", "Shohei Ohtani", "baseball", "شوهي أوتاني", "Japan", "اليابان", "1994-07-05", None, "active",
  "Two-way superstar for the Los Angeles Dodgers: four MVPs, the first 50/50 season, and back-to-back World Series titles (2024, 2025).",
  "نجم ثنائي الدور مع لوس أنجلوس دودجرز: 4 جوائز أفضل لاعب، أول موسم 50/50، ولقبان متتاليان في السلسلة العالمية (2024 و2025).",
  [("2013–2017", "Hokkaido Nippon-Ham Fighters"), ("2018–2023", "Los Angeles Angels"), ("2024–", "Los Angeles Dodgers")],
  [T("MLB", "الدوري", [("World Series", "السلسلة العالمية", 2, "2024, 2025"), ("MVP", "أفضل لاعب", 4, "2021, 2023, 2024, 2025")]),
   T("International", "دولية", [("World Baseball Classic", "كلاسيكو البيسبول العالمي", 1, "2023 (MVP)")])],
  [st("hr", "Home runs", "الضربات الكاملة", 310, [M, W]), st("hits", "Hits", "الضربات", 1194, [M, W]),
   st("rbi", "Runs batted in", "النقاط المسجلة", 750, [M, W]), st("avg", "Batting average", "معدل الضرب", 0.281, [M, W]),
   st("wins", "Pitching wins", "انتصارات الرمي", 47, [M, W]), st("era", "ERA", "معدل الأشواط المكتسبة", 2.83, [M, W]),
   st("pitchK", "Strikeouts (pitching)", "الإقصاءات (رمي)", 765, [M, W]), st("ws", "World Series", "السلسلة العالمية", 2, [W]),
   st("sb", "Stolen bases", "القواعد المسروقة", 176, [M])],
  [("First 50 HR / 50 SB season (2024)", "أول موسم 50 ضربة كاملة و50 قاعدة مسروقة (2024)"), ("Only player with multiple MVPs in each league", "الوحيد بعدة جوائز أفضل لاعب في كل دوري")],
  live={"provider": "mlb", "playerId": "660271",
        "hitting": {"homeRuns": "hr", "hits": "hits", "rbi": "rbi", "avg": "avg", "stolenBases": "sb"},
        "pitching": {"wins": "wins", "era": "era", "strikeOuts": "pitchK"}})

# ---------------------------------------------------------------- UFC
W = wiki("Jon Jones")
legend("jones", "Jon Jones", "mma", "جون جونز", "United States", "الولايات المتحدة", "1987-07-19", None, "retired",
  "Two-time UFC light heavyweight champion and former heavyweight champion; youngest champion in UFC history at 23.",
  "بطل الوزن الخفيف الثقيل في UFC مرتين وبطل الوزن الثقيل سابقاً؛ أصغر بطل في تاريخ UFC بعمر 23.",
  [("2008–2024", "UFC / pro MMA")],
  [T("UFC", "UFC", [("Light heavyweight title reigns", "فترات لقب الوزن الخفيف الثقيل", 2, "2011–2015, 2018–2020"), ("Heavyweight title", "لقب الوزن الثقيل", 1, "2023–2025")])],
  [st("wins", "Wins", "الانتصارات", 28, [W]), st("losses", "Losses", "الهزائم", 1, [W], note="Only loss is a disqualification."),
   st("ko", "Wins by KO/TKO", "بالضربة القاضية", 11, [W]), st("sub", "Wins by submission", "بالخضوع", 7, [W]),
   st("nc", "No contests", "بلا نتيجة", 1, [W]), st("p4pDays", "Days as UFC #1 P4P", "أيام في صدارة التصنيف", 1743, [W])],
  [("Record 1,743 days as UFC #1 pound-for-pound", "رقم قياسي: 1743 يوماً في صدارة التصنيف المطلق")])

W = wiki("Anderson Silva")
legend("silva", "Anderson Silva", "mma", "أندرسون سيلفا", "Brazil", "البرازيل", "1975-04-14", None, "retired",
  "Former UFC middleweight champion with the longest title reign in UFC history (2,457 days).",
  "بطل الوزن المتوسط السابق في UFC وصاحب أطول فترة احتفاظ باللقب في تاريخ UFC (2457 يوماً).",
  [("1997–2020", "Pro MMA (UFC 2006–2020)"), ("2021–", "Pro boxing")],
  [T("UFC", "UFC", [("UFC middleweight title", "لقب الوزن المتوسط", 1, "2006–2013")])],
  [st("wins", "MMA wins", "الانتصارات", 34, [W]), st("losses", "MMA losses", "الهزائم", 11, [W]),
   st("ko", "Wins by KO/TKO", "بالضربة القاضية", 23, [W]), st("sub", "Wins by submission", "بالخضوع", 3, [W]),
   st("nc", "No contests", "بلا نتيجة", 1, [W]), st("reignDays", "Longest UFC title reign (days)", "أطول فترة باللقب (أيام)", 2457, [W])],
  [("Longest title reign in UFC history (2,457 days)", "أطول فترة احتفاظ باللقب في UFC (2457 يوماً)")])

W = wiki("Khabib Nurmagomedov")
legend("khabib", "Khabib Nurmagomedov", "mma", "حبيب نورمحمدوف", "Russia", "روسيا", "1988-09-20", None, "retired",
  "Retired undefeated at 29–0 as UFC lightweight champion; the longest-reigning lightweight champion (1,134 days).",
  "اعتزل دون هزيمة بسجل 29–0 بطلاً للوزن الخفيف في UFC، وأطول من احتفظ بلقب الوزن الخفيف (1134 يوماً).",
  [("2008–2020", "Pro MMA (UFC 2012–2020)")],
  [T("UFC", "UFC", [("UFC lightweight title", "لقب الوزن الخفيف", 1, "2018–2021")])],
  [st("wins", "Wins", "الانتصارات", 29, [W]), st("losses", "Losses", "الهزائم", 0, [W]),
   st("ko", "Wins by KO/TKO", "بالضربة القاضية", 8, [W]), st("sub", "Wins by submission", "بالخضوع", 11, [W]),
   st("dec", "Wins by decision", "بالنقاط", 10, [W]), st("reignDays", "Title reign (days)", "فترة اللقب (أيام)", 1134, [W])],
  [("Undefeated career: 29–0", "مسيرة بلا هزيمة: 29–0")])

# ---------------------------------------------------------------- BOXING (documented snapshots, no live feed)
W = wiki("Muhammad Ali")
legend("ali", "Muhammad Ali", "boxing", "محمد علي", "United States", "الولايات المتحدة", "1942-01-17", "2016-06-03", "retired",
  "'The Greatest' — Olympic gold in 1960 and three-time world heavyweight champion.",
  "«الأعظم» — ذهبية أولمبية عام 1960 وبطل العالم للوزن الثقيل ثلاث مرات.",
  [("1960–1981", "Professional boxing")],
  [T("Boxing", "الملاكمة", [("World heavyweight title reigns", "فترات لقب العالم للوزن الثقيل", 3, "1964, 1974, 1978"), ("Olympic gold", "ذهبية أولمبية", 1, "1960")])],
  [st("wins", "Wins", "الانتصارات", 56, [W], snapshot=True, as_of="1981-12-11"), st("losses", "Losses", "الهزائم", 5, [W], snapshot=True, as_of="1981-12-11"),
   st("ko", "Wins by KO", "بالضربة القاضية", 37, [W], snapshot=True, as_of="1981-12-11"), st("fights", "Total fights", "مجموع النزالات", 61, [W], snapshot=True, as_of="1981-12-11")],
  [("Beat Sonny Liston for the world title at 22 (1964)", "فاز على سوني ليستون باللقب العالمي بعمر 22 (1964)")])

W = wiki("Mike Tyson")
legend("tyson", "Mike Tyson", "boxing", "مايك تايسون", "United States", "الولايات المتحدة", "1966-06-30", None, "retired",
  "Undisputed heavyweight champion 1987–1990 and the youngest heavyweight titleholder ever, at 20.",
  "بطل الوزن الثقيل بلا منازع من 1987 إلى 1990 وأصغر بطل للوزن الثقيل على الإطلاق بعمر 20.",
  [("1985–2005", "Professional boxing"), ("2024", "Professional return bout")],
  [T("Boxing", "الملاكمة", [("Undisputed heavyweight champion", "بطل الوزن الثقيل بلا منازع", 1, "1987–1990"), ("Regained WBA/WBC titles", "استعاد لقبي WBA وWBC", 1, "1996")])],
  [st("wins", "Wins", "الانتصارات", 50, [W], snapshot=True), st("losses", "Losses", "الهزائم", 7, [W], snapshot=True),
   st("ko", "Wins by KO", "بالضربة القاضية", 44, [W], snapshot=True), st("nc", "No contests", "بلا نتيجة", 2, [W], snapshot=True),
   st("fights", "Total fights", "مجموع النزالات", 59, [W], snapshot=True)],
  [("Youngest heavyweight champion (20)", "أصغر بطل للوزن الثقيل (20 عاماً)"), ("Won his first 19 fights by knockout", "فاز بأول 19 نزالاً بالضربة القاضية")])

W = wiki("Floyd Mayweather Jr.")
legend("mayweather", "Floyd Mayweather Jr.", "boxing", "فلويد مايويذر", "United States", "الولايات المتحدة", "1977-02-24", None, "retired",
  "Retired undefeated at 50–0 with 15 major world titles across five weight classes.",
  "اعتزل دون هزيمة بسجل 50–0 و15 لقباً عالمياً كبيراً في خمس فئات وزن.",
  [("1996–2017", "Professional boxing")],
  [T("Boxing", "الملاكمة", [("Major world championships", "ألقاب عالمية كبرى", 15, "five weight classes"), ("Olympic bronze", "برونزية أولمبية", 1, "1996")])],
  [st("wins", "Wins", "الانتصارات", 50, [W], snapshot=True, as_of="2017-08-26"), st("losses", "Losses", "الهزائم", 0, [W], snapshot=True, as_of="2017-08-26"),
   st("ko", "Wins by KO", "بالضربة القاضية", 27, [W], snapshot=True, as_of="2017-08-26"), st("fights", "Total fights", "مجموع النزالات", 50, [W], snapshot=True, as_of="2017-08-26"),
   st("worldTitles", "Major world titles", "الألقاب العالمية", 15, [W], snapshot=True),
   st("h2hMayweather", "Result vs Pacquiao (2015)", "النتيجة ضد باكياو (2015)", 1, [wiki("Floyd Mayweather Jr. vs. Manny Pacquiao")], as_of="2015-05-02",
      note="Won by unanimous decision, 116–112, 116–112, 118–110 (MGM Grand, 2 May 2015).")],
  [("Undefeated 50–0", "سجل خالٍ من الهزائم 50–0"), ("26 consecutive world-title wins (tied with Joe Louis)", "26 فوزاً متتالياً في نزالات اللقب العالمي (معادلاً جو لويس)")])

# ---------------------------------------------------------------- F1
W = wiki("Lewis Hamilton")
legend("hamilton", "Lewis Hamilton", "racing", "لويس هاميلتون", "United Kingdom", "المملكة المتحدة", "1985-01-07", None, "active",
  "Seven-time world champion, record holder for wins, poles and podiums; drives for Ferrari since 2025.",
  "بطل العالم 7 مرات وصاحب الأرقام القياسية في الانتصارات وأول خط الانطلاق والمنصات؛ يقود لفيراري منذ 2025.",
  [("2007–2012", "McLaren"), ("2013–2024", "Mercedes"), ("2025–", "Ferrari")],
  [T("Formula 1", "الفورمولا 1", [("World Drivers' Championship", "بطولة العالم للسائقين", 7, "2008, 2014, 2015, 2017, 2018, 2019, 2020")])],
  [st("titles", "World titles", "ألقاب العالم", 7, [W]), st("wins", "Race wins", "الانتصارات", 106, [W], as_of="2026-11-28", note="As of the 2026 Las Vegas Grand Prix."),
   st("poles", "Pole positions", "أول خط الانطلاق", 105, [W], as_of="2026-11-28"), st("podiums", "Podiums", "المنصات", 209, [W], as_of="2026-11-28"),
   st("starts", "Starts", "السباقات", 401, [W], as_of="2026-11-28"), st("fastestLaps", "Fastest laps", "أسرع لفة", 70, [W], as_of="2026-11-28")],
  [("Most wins (106), poles (105) and podiums (209)", "أكثر انتصارات (106) وأول خط انطلاق (105) ومنصات (209)")])

W = wiki("Michael Schumacher")
legend("schumacher", "Michael Schumacher", "racing", "مايكل شوماخر", "Germany", "ألمانيا", "1969-01-03", None, "retired",
  "Seven-time world champion, five of them consecutively with Ferrari (2000–2004).",
  "بطل العالم 7 مرات، منها 5 متتالية مع فيراري (2000–2004).",
  [("1991", "Jordan"), ("1991–1995", "Benetton"), ("1996–2006", "Ferrari"), ("2010–2012", "Mercedes")],
  [T("Formula 1", "الفورمولا 1", [("World Drivers' Championship", "بطولة العالم للسائقين", 7, "1994, 1995, 2000, 2001, 2002, 2003, 2004")])],
  [st("titles", "World titles", "ألقاب العالم", 7, [W]), st("wins", "Race wins", "الانتصارات", 91, [W]),
   st("poles", "Pole positions", "أول خط الانطلاق", 68, [W]), st("podiums", "Podiums", "المنصات", 155, [W]),
   st("starts", "Starts", "السباقات", 306, [W]), st("fastestLaps", "Fastest laps", "أسرع لفة", 77, [W])],
  [("13 wins from 18 races in 2004", "13 فوزاً من 18 سباقاً عام 2004")])

W = wiki("Max Verstappen")
legend("verstappen", "Max Verstappen", "racing", "ماكس فيرستابن", "Netherlands", "هولندا", "1997-09-30", None, "active",
  "Four consecutive world titles (2021–2024) with Red Bull; youngest Grand Prix winner and record 19 wins in one season.",
  "4 ألقاب عالمية متتالية (2021–2024) مع ريد بول؛ أصغر فائز بسباق جائزة كبرى ورقم قياسي بـ19 فوزاً في موسم واحد.",
  [("2015–2016", "Toro Rosso"), ("2016–", "Red Bull Racing")],
  [T("Formula 1", "الفورمولا 1", [("World Drivers' Championship", "بطولة العالم للسائقين", 4, "2021, 2022, 2023, 2024")])],
  [st("titles", "World titles", "ألقاب العالم", 4, [W]), st("wins", "Race wins", "الانتصارات", 75, [W], as_of="2026-11-28", note="As of the 2026 Las Vegas Grand Prix."),
   st("poles", "Pole positions", "أول خط الانطلاق", 51, [W], as_of="2026-11-28"), st("podiums", "Podiums", "المنصات", 140, [W], as_of="2026-11-28"),
   st("starts", "Starts", "السباقات", 254, [W], as_of="2026-11-28"), st("fastestLaps", "Fastest laps", "أسرع لفة", 38, [W], as_of="2026-11-28")],
  [("Most wins in a season (19)", "أكثر انتصارات في موسم (19)"), ("Youngest Grand Prix winner", "أصغر فائز بسباق جائزة كبرى")])

# ---------------------------------------------------------------- TENNIS
W = wiki("Novak Djokovic")
legend("djokovic", "Novak Djokovic", "tennis", "نوفاك ديوكوفيتش", "Serbia", "صربيا", "1987-05-22", None, "active",
  "Record 24 major singles titles and a record 428 weeks at world No. 1; Olympic champion in 2024.",
  "رقم قياسي بـ24 لقباً كبيراً و428 أسبوعاً في صدارة التصنيف العالمي؛ بطل أولمبي عام 2024.",
  [("2003–", "ATP Tour")],
  [T("Grand Slams", "البطولات الكبرى", [("Australian Open", "أستراليا المفتوحة", 10, ""), ("French Open", "رولان غاروس", 3, "2016, 2021, 2023"), ("Wimbledon", "ويمبلدون", 7, ""), ("US Open", "أمريكا المفتوحة", 4, "2011, 2015, 2018, 2023")]),
   T("Other", "أخرى", [("ATP Finals", "نهائيات الموسم", 7, ""), ("Masters 1000", "ماسترز 1000", 40, ""), ("Olympic gold", "ذهبية أولمبية", 1, "2024")])],
  [st("slams", "Grand Slam titles", "البطولات الكبرى", 24, [W], as_of="2026-11-09"), st("titles", "ATP titles", "ألقاب ATP", 102, [W], as_of="2026-11-09"),
   st("wins", "Match wins", "انتصارات المباريات", 1184, [W], as_of="2026-11-09"), st("losses", "Match losses", "الهزائم", 243, [W], as_of="2026-11-09"),
   st("weeksNo1", "Weeks at No. 1", "أسابيع في الصدارة", 428, [W]), st("masters", "Masters 1000 titles", "ألقاب الماسترز", 40, [W])],
  [("Most major titles (24)", "أكثر ألقاب كبرى (24)"), ("Most weeks at No. 1 (428)", "أكثر أسابيع في الصدارة (428)"), ("Only man with a triple Career Grand Slam", "الوحيد بثلاثية الغراند سلام في المسيرة")])

W = wiki("Rafael Nadal")
legend("nadal", "Rafael Nadal", "tennis", "رافائيل نادال", "Spain", "إسبانيا", "1986-06-03", None, "retired",
  "22 major titles including a record 14 French Opens; retired in November 2024.",
  "22 لقباً كبيراً منها رقم قياسي بـ14 لقباً في رولان غاروس؛ اعتزل في نوفمبر 2024.",
  [("2001–2024", "ATP Tour")],
  [T("Grand Slams", "البطولات الكبرى", [("Australian Open", "أستراليا المفتوحة", 2, "2009, 2022"), ("French Open", "رولان غاروس", 14, ""), ("Wimbledon", "ويمبلدون", 2, "2008, 2010"), ("US Open", "أمريكا المفتوحة", 4, "2010, 2013, 2017, 2019")]),
   T("Other", "أخرى", [("Masters 1000", "ماسترز 1000", 36, ""), ("Olympic gold", "ذهبية أولمبية", 2, "2008 singles, 2016 doubles"), ("Davis Cup", "كأس ديفيز", 5, "")])],
  [st("slams", "Grand Slam titles", "البطولات الكبرى", 22, [W]), st("titles", "ATP titles", "ألقاب ATP", 92, [W]),
   st("wins", "Match wins", "انتصارات المباريات", 1080, [W]), st("losses", "Match losses", "الهزائم", 228, [W]),
   st("masters", "Masters 1000 titles", "ألقاب الماسترز", 36, [W])],
  [("Record 14 French Open titles", "رقم قياسي: 14 لقباً في رولان غاروس")])

W = wiki("Roger Federer")
legend("federer", "Roger Federer", "tennis", "روجيه فيدرر", "Switzerland", "سويسرا", "1981-08-08", None, "retired",
  "20 major titles including a record eight Wimbledons and 103 ATP titles; retired in 2022.",
  "20 لقباً كبيراً منها رقم قياسي بـ8 ألقاب في ويمبلدون و103 ألقاب ATP؛ اعتزل عام 2022.",
  [("1998–2022", "ATP Tour")],
  [T("Grand Slams", "البطولات الكبرى", [("Australian Open", "أستراليا المفتوحة", 6, ""), ("French Open", "رولان غاروس", 1, "2009"), ("Wimbledon", "ويمبلدون", 8, ""), ("US Open", "أمريكا المفتوحة", 5, "2004–2008")]),
   T("Other", "أخرى", [("ATP Finals", "نهائيات الموسم", 6, ""), ("Olympic gold (doubles)", "ذهبية أولمبية (زوجي)", 1, "2008"), ("Davis Cup", "كأس ديفيز", 1, "2014")])],
  [st("slams", "Grand Slam titles", "البطولات الكبرى", 20, [W]), st("titles", "ATP titles", "ألقاب ATP", 103, [W]),
   st("wins", "Match wins", "انتصارات المباريات", 1251, [W]), st("losses", "Match losses", "الهزائم", 275, [W])],
  [("Record eight Wimbledon titles", "رقم قياسي: 8 ألقاب في ويمبلدون"), ("First man to 20 majors (2018)", "أول رجل يصل إلى 20 لقباً كبيراً (2018)")])

# ---------------------------------------------------------------- GOLF
W = wiki("Tiger Woods")
legend("woods", "Tiger Woods", "golf", "تايغر وودز", "United States", "الولايات المتحدة", "1975-12-30", None, "active",
  "15 major championships and a tied-record 82 PGA Tour wins; the only player to hold all four majors at once (the 'Tiger Slam').",
  "15 بطولة كبرى و82 فوزاً في جولة PGA (رقم قياسي مشترك)؛ الوحيد الذي حمل البطولات الكبرى الأربع في وقت واحد.",
  [("1996–", "PGA Tour")],
  [T("Majors", "البطولات الكبرى", [("Masters", "الماسترز", 5, "1997, 2001, 2002, 2005, 2019"), ("PGA Championship", "بطولة PGA", 4, "1999, 2000, 2006, 2007"), ("U.S. Open", "أمريكا المفتوحة", 3, "2000, 2002, 2008"), ("The Open", "البريطانية المفتوحة", 3, "2000, 2005, 2006")])],
  [st("majors", "Major titles", "البطولات الكبرى", 15, [W]), st("pgaWins", "PGA Tour wins", "انتصارات جولة PGA", 82, [W]),
   st("proWins", "Professional wins", "الانتصارات الاحترافية", 110, [W]), st("weeksNo1", "Weeks at world No. 1", "أسابيع في الصدارة", 683, [W])],
  [("Tied-record 82 PGA Tour wins", "رقم قياسي مشترك: 82 فوزاً في جولة PGA"), ("Won the 2000 U.S. Open by 15 strokes", "فاز ببطولة أمريكا المفتوحة 2000 بفارق 15 ضربة")])

W = wiki("Jack Nicklaus")
legend("nicklaus", "Jack Nicklaus", "golf", "جاك نيكلاوس", "United States", "الولايات المتحدة", "1940-01-21", None, "retired",
  "'The Golden Bear' — a record 18 major championships, including six Masters.",
  "«الدب الذهبي» — رقم قياسي بـ18 بطولة كبرى منها 6 ألقاب في الماسترز.",
  [("1961–2005", "PGA Tour / Champions Tour")],
  [T("Majors", "البطولات الكبرى", [("Masters", "الماسترز", 6, "1963, 1965, 1966, 1972, 1975, 1986"), ("PGA Championship", "بطولة PGA", 5, "1963, 1971, 1973, 1975, 1980"), ("U.S. Open", "أمريكا المفتوحة", 4, "1962, 1967, 1972, 1980"), ("The Open", "البريطانية المفتوحة", 3, "1966, 1970, 1978")])],
  [st("majors", "Major titles", "البطولات الكبرى", 18, [W]), st("pgaWins", "PGA Tour wins", "انتصارات جولة PGA", 73, [W]),
   st("proWins", "Professional wins", "الانتصارات الاحترافية", 117, [W])],
  [("Record 18 major championships", "رقم قياسي: 18 بطولة كبرى"), ("Record six Masters titles", "رقم قياسي: 6 ألقاب في الماسترز")])

# ================================================================ BATCH 2 (added 2026-11-28)
W = wiki("Zinedine Zidane")
legend("zidane", "Zinedine Zidane", "soccer", "زين الدين زيدان", "France", "فرنسا", "1972-06-23", None, "retired",
  "French playmaker who won the 1998 World Cup (two goals in the final), Euro 2000 and the 2002 Champions League; 1998 Ballon d'Or.",
  "صانع ألعاب فرنسي فاز بكأس العالم 1998 (هدفان في النهائي) وأمم أوروبا 2000 ودوري الأبطال 2002؛ الكرة الذهبية 1998.",
  [("1989–1992", "Cannes"), ("1992–1996", "Bordeaux"), ("1996–2001", "Juventus"), ("2001–2006", "Real Madrid"), ("1994–2006", "France")],
  [T("International", "دولية", [("FIFA World Cup", "كأس العالم", 1, "1998"), ("UEFA European Championship", "كأس أمم أوروبا", 1, "2000")]),
   T("Club", "الأندية", [("UEFA Champions League", "دوري أبطال أوروبا", 1, "2002"), ("Serie A", "الدوري الإيطالي", 2, "with Juventus")]),
   T("Individual", "فردية", [("Ballon d'Or", "الكرة الذهبية", 1, "1998"), ("FIFA World Player of the Year", "أفضل لاعب في العالم", 3, "1998, 2000, 2003"), ("World Cup Golden Ball", "الكرة الذهبية لكأس العالم", 1, "2006")])],
  [st("goals", "League goals", "أهداف الدوري", 95, [W], note="League only (506 apps)."), st("intlGoals", "International goals", "الأهداف الدولية", 31, [W]),
   st("intlCaps", "International caps", "المباريات الدولية", 108, [W]), st("ballonDor", "Ballons d'Or", "الكرات الذهبية", 1, [W]),
   st("worldCups", "World Cups won", "كؤوس العالم", 1, [W])],
  [("Two headed goals in the 1998 World Cup final", "هدفان بالرأس في نهائي كأس العالم 1998")],
  milestones=[("1998-07-12", "Scores twice in the World Cup final", "يسجل هدفين في نهائي كأس العالم"), ("2002-05-15", "Volleyed Champions League final winner", "هدف الفوز الطائر في نهائي دوري الأبطال")])

W = wiki("Johan Cruyff")
legend("cruyff", "Johan Cruyff", "soccer", "يوهان كرويف", "Netherlands", "هولندا", "1947-04-25", "2016-03-24", "retired",
  "Total Football's leader: three Ballons d'Or and three European Cups with Ajax, then a revolutionary coach at Barcelona.",
  "قائد الكرة الشاملة: ثلاث كرات ذهبية وثلاث كؤوس أوروبية مع أياكس، ثم مدرب ثوري في برشلونة.",
  [("1964–1973", "Ajax"), ("1973–1978", "Barcelona"), ("1979", "Los Angeles Aztecs"), ("1980–1981", "Washington Diplomats"), ("1981", "Levante (loan)"), ("1981–1983", "Ajax"), ("1983–1984", "Feyenoord"), ("1966–1977", "Netherlands")],
  [T("Club", "الأندية", [("European Cup", "كأس أوروبا", 3, "with Ajax"), ("Eredivisie", "الدوري الهولندي", 9, "6 + 2 Ajax, 1 Feyenoord"), ("Intercontinental Cup", "كأس الإنتركونتيننتال", 1, "")]),
   T("Individual", "فردية", [("Ballon d'Or", "الكرة الذهبية", 3, "1971, 1973, 1974")])],
  [st("goals", "League goals", "أهداف الدوري", 294, [W], note="League only (518 apps)."), st("intlGoals", "International goals", "الأهداف الدولية", 33, [W]),
   st("intlCaps", "International caps", "المباريات الدولية", 48, [W]), st("ballonDor", "Ballons d'Or", "الكرات الذهبية", 3, [W]),
   st("worldCups", "World Cups won", "كؤوس العالم", 0, [W])],
  [("Three Ballons d'Or (1971, 1973, 1974)", "ثلاث كرات ذهبية (1971 و1973 و1974)")])

W = wiki("Ronaldo (Brazilian footballer)")
legend("r9", "Ronaldo (Brazilian footballer)", "soccer", "رونالدو نازاريو", "Brazil", "البرازيل", "1976-09-18", None, "retired",
  "'O Fenômeno' — two World Cups (1994, 2002), two Ballons d'Or and the youngest Ballon d'Or winner at 21.",
  "«الظاهرة» — كأسا عالم (1994 و2002) وكرتان ذهبيتان وأصغر فائز بالكرة الذهبية بعمر 21.",
  [("1993–1994", "Cruzeiro"), ("1994–1996", "PSV"), ("1996–1997", "Barcelona"), ("1997–2002", "Inter Milan"), ("2002–2007", "Real Madrid"), ("2007–2008", "AC Milan"), ("2009–2011", "Corinthians"), ("1994–2011", "Brazil")],
  [T("International", "دولية", [("FIFA World Cup", "كأس العالم", 2, "1994, 2002"), ("Copa América", "كوبا أمريكا", 2, "1997, 1999"), ("Confederations Cup", "كأس القارات", 1, "1997")]),
   T("Individual", "فردية", [("Ballon d'Or", "الكرة الذهبية", 2, "1997, 2002"), ("FIFA World Player of the Year", "أفضل لاعب في العالم", 2, "1996, 2002")])],
  [st("goals", "League goals", "أهداف الدوري", 280, [W], note="League only (384 apps)."), st("intlGoals", "International goals", "الأهداف الدولية", 62, [W]),
   st("intlCaps", "International caps", "المباريات الدولية", 98, [W]), st("ballonDor", "Ballons d'Or", "الكرات الذهبية", 2, [W]),
   st("worldCups", "World Cups won", "كؤوس العالم", 2, [W]), st("wcGoals", "World Cup goals", "أهداف كأس العالم", 15, [W])],
  [("Youngest Ballon d'Or winner (21)", "أصغر فائز بالكرة الذهبية (21)")], name_en="Ronaldo Nazário")

W = wiki("Kobe Bryant"); E = ESPN("basketball/nba/athletes/110")
legend("kobe", "Kobe Bryant", "basketball", "كوبي براينت", "United States", "الولايات المتحدة", "1978-08-23", "2020-01-26", "retired",
  "Five-time NBA champion in 20 seasons with the Lakers; scored 81 points in one game and was 2008 MVP.",
  "بطل الدوري 5 مرات في 20 موسماً مع ليكرز؛ سجل 81 نقطة في مباراة واحدة وأفضل لاعب 2008.",
  [("1996–2016", "Los Angeles Lakers")],
  [T("NBA", "الدوري الأمريكي", [("NBA championship", "بطولة الدوري", 5, "2000, 2001, 2002, 2009, 2010"), ("Finals MVP", "أفضل لاعب في النهائيات", 2, "2009, 2010"), ("NBA MVP", "أفضل لاعب", 1, "2008"), ("All-Star selections", "اختيارات كل النجوم", 18, "")]),
   T("Olympics", "الأولمبياد", [("Olympic gold", "ذهبية أولمبية", 2, "2008, 2012")])],
  [st("points", "Career points", "النقاط", 33643, [W, E]), st("ppg", "Points per game", "معدل النقاط", 25.0, [W, E]),
   st("rebounds", "Rebounds", "المتابعات", 7047, [W, E]), st("assists", "Assists", "التمريرات الحاسمة", 6306, [W, E]),
   st("games", "Games", "المباريات", 1346, [E]), st("titles", "NBA titles", "ألقاب الدوري", 5, [W])],
  [("81 points vs Toronto (2006)", "81 نقطة ضد تورونتو (2006)")],
  milestones=[("2006-01-22", "Scores 81 points against Toronto", "يسجل 81 نقطة ضد تورونتو")])

W = wiki("Stephen Curry"); E = ESPN("basketball/nba/athletes/3975")
legend("curry", "Stephen Curry", "basketball", "ستيفن كاري", "United States", "الولايات المتحدة", "1988-03-14", None, "active",
  "Golden State's four-time champion and two-time MVP (the first unanimous one); the NBA's greatest three-point shooter.",
  "بطل غولدن ستايت 4 مرات وأفضل لاعب مرتين (أول فوز بالإجماع)؛ أعظم مسدد للثلاثيات.",
  [("2009–", "Golden State Warriors")],
  [T("NBA", "الدوري الأمريكي", [("NBA championship", "بطولة الدوري", 4, "2015, 2017, 2018, 2022"), ("NBA MVP", "أفضل لاعب", 2, "2015, 2016"), ("Finals MVP", "أفضل لاعب في النهائيات", 1, "2022")]),
   T("Olympics", "الأولمبياد", [("Olympic gold", "ذهبية أولمبية", 1, "2024")])],
  [st("points", "Career points", "النقاط", 26806, [E]), st("ppg", "Points per game", "معدل النقاط", 24.8, [E]),
   st("threes", "Three-pointers made", "الثلاثيات", 4291, [E]), st("rebounds", "Rebounds", "المتابعات", 5010, [E]),
   st("assists", "Assists", "التمريرات الحاسمة", 6782, [E]), st("games", "Games", "المباريات", 1079, [E]), st("titles", "NBA titles", "ألقاب الدوري", 4, [W])],
  [("First unanimous NBA MVP (2016)", "أول أفضل لاعب بالإجماع (2016)")],
  live={"provider": "espnNBA", "athleteId": "3975", "map": {"PTS": "points", "REB": "rebounds", "AST": "assists"}, "gamesKey": "games"})

W = wiki("Jerry Rice")
legend("rice", "Jerry Rice", "football", "جيري رايس", "United States", "الولايات المتحدة", "1962-10-13", None, "retired",
  "The NFL's all-time leader in receptions, receiving yards and receiving touchdowns; three Super Bowls with San Francisco.",
  "متصدر الدوري تاريخياً في الاستقبالات وياردات الاستقبال وأهداف الاستقبال؛ ثلاثة ألقاب سوبر بول مع سان فرانسيسكو.",
  [("1985–2000", "San Francisco 49ers"), ("2001–2004", "Oakland Raiders"), ("2004", "Seattle Seahawks")],
  [T("NFL", "الدوري", [("Super Bowl", "السوبر بول", 3, "with the 49ers")])],
  [st("receptions", "Receptions", "الاستقبالات", 1549, [W]), st("recYards", "Receiving yards", "ياردات الاستقبال", 22895, [W]),
   st("recTD", "Receiving TDs", "أهداف الاستقبال", 197, [W]), st("superBowls", "Super Bowl wins", "ألقاب السوبر بول", 3, [W])],
  [("22 receiving TDs in the 12-game 1987 season", "22 هدف استقبال في موسم 1987 المختصر")])

W = wiki("Patrick Mahomes"); E = ESPN("football/nfl/athletes/3139477")
legend("mahomes", "Patrick Mahomes", "football", "باتريك ماهومز", "United States", "الولايات المتحدة", "1995-09-17", None, "active",
  "Kansas City quarterback: three Super Bowl wins from five appearances and seven straight AFC Championship Games.",
  "كوارترباك كانساس سيتي: ثلاثة ألقاب سوبر بول من خمس مشاركات وسبع مباريات متتالية في نهائي AFC.",
  [("2017–", "Kansas City Chiefs")],
  [T("NFL", "الدوري", [("Super Bowl", "السوبر بول", 3, "LIV, LVII, LVIII"), ("Super Bowl appearances", "مشاركات في السوبر بول", 5, "")])],
  [st("passYards", "Passing yards", "ياردات التمرير", 38822, [W, E]), st("passTD", "Passing TDs", "تمريرات الهبوط", 289, [W, E]),
   st("int", "Interceptions", "الاعتراضات", 89, [W, E]), st("rating", "Passer rating", "تقييم التمرير", 101.1, [W, E]),
   st("superBowls", "Super Bowl wins", "ألقاب السوبر بول", 3, [W]), st("games", "Games", "المباريات", 137, [E])],
  [("Youngest QB to win Super Bowl MVP (LIV)", "أصغر كوارترباك يفوز بأفضل لاعب في السوبر بول")],
  live={"provider": "espnNFL", "athleteId": "3139477", "map": {"YDS": "passYards", "TD": "passTD", "INT": "int", "RTG": "rating", "GP": "games"}})

W = wiki("Serena Williams")
legend("serena", "Serena Williams", "tennis", "سيرينا ويليامز", "United States", "الولايات المتحدة", "1981-09-26", None, "retired",
  "23 major singles titles — the most in the Open Era — plus 14 major doubles titles with Venus and four Olympic golds.",
  "23 لقباً كبيراً في الفردي — الأكثر في العصر المفتوح — و14 لقباً في الزوجي مع فينوس وأربع ذهبيات أولمبية.",
  [("1995–2022", "WTA Tour")],
  [T("Grand Slams", "البطولات الكبرى", [("Australian Open", "أستراليا المفتوحة", 7, ""), ("French Open", "رولان غاروس", 3, "2002, 2013, 2015"), ("Wimbledon", "ويمبلدون", 7, ""), ("US Open", "أمريكا المفتوحة", 6, "")]),
   T("Other", "أخرى", [("WTA Finals", "نهائيات الموسم", 5, ""), ("Olympic gold", "ذهبية أولمبية", 4, "2012 singles; 2000, 2008, 2012 doubles")])],
  [st("slams", "Grand Slam titles", "البطولات الكبرى", 23, [W]), st("titles", "WTA titles", "ألقاب WTA", 73, [W]),
   st("wins", "Match wins", "انتصارات المباريات", 858, [W]), st("losses", "Match losses", "الهزائم", 156, [W]),
   st("weeksNo1", "Weeks at No. 1", "أسابيع في الصدارة", 319, [W])],
  [("Most Open Era major singles titles (23)", "أكثر ألقاب كبرى في العصر المفتوح (23)")],
  milestones=[("2002-07-08", "First reaches world No. 1", "تصل إلى صدارة التصنيف العالمي لأول مرة")])

W = wiki("Manny Pacquiao"); WF = wiki("Floyd Mayweather Jr. vs. Manny Pacquiao")
legend("pacquiao", "Manny Pacquiao", "boxing", "ماني باكياو", "Philippines", "الفلبين", "1978-12-17", None, "active",
  "The only boxer with world titles in four decades and the first with major titles in four of the eight glamour divisions.",
  "الملاكم الوحيد بألقاب عالمية في أربعة عقود، وأول من حقق ألقاباً كبرى في أربع من الفئات الثماني الكلاسيكية.",
  [("1995–", "Professional boxing")],
  [T("Boxing", "الملاكمة", [("Welterweight world title reigns", "فترات لقب العالم للوزن الويلتر", 4, "record")])],
  [st("wins", "Wins", "الانتصارات", 62, [W], snapshot=True), st("losses", "Losses", "الهزائم", 8, [W], snapshot=True),
   st("ko", "Wins by KO", "بالضربة القاضية", 39, [W], snapshot=True), st("draws", "Draws", "التعادلات", 3, [W], snapshot=True),
   st("fights", "Total fights", "مجموع النزالات", 73, [W], snapshot=True),
   st("h2hMayweather", "Result vs Mayweather (2015)", "النتيجة ضد مايويذر (2015)", 0, [WF], as_of="2015-05-02",
      note="Lost by unanimous decision, 116–112, 116–112, 118–110 (MGM Grand, 2 May 2015).")],
  [("World titles across four decades", "ألقاب عالمية في أربعة عقود"), ("Oldest welterweight world champion (40, 2019)", "أكبر بطل عالم للوزن الويلتر سناً (40 عاماً، 2019)")],
  milestones=[("2015-05-02", "Loses to Mayweather on points in the 'Fight of the Century'", "يخسر أمام مايويذر بالنقاط في «نزال القرن»")])

W = wiki("Canelo Álvarez")
legend("canelo", "Canelo Álvarez", "boxing", "كانيلو ألفاريز", "Mexico", "المكسيك", "1990-07-18", None, "active",
  "First undisputed super middleweight champion in history (2021), and undisputed again in 2025.",
  "أول بطل بلا منازع للوزن فوق المتوسط في التاريخ (2021)، وبطل بلا منازع مجدداً عام 2025.",
  [("2005–", "Professional boxing")],
  [T("Boxing", "الملاكمة", [("Undisputed super middleweight champion", "بطل الوزن فوق المتوسط بلا منازع", 2, "2021, 2025")])],
  [st("wins", "Wins", "الانتصارات", 64, [W], snapshot=True), st("losses", "Losses", "الهزائم", 3, [W], snapshot=True),
   st("ko", "Wins by KO", "بالضربة القاضية", 39, [W], snapshot=True), st("draws", "Draws", "التعادلات", 2, [W], snapshot=True),
   st("fights", "Total fights", "مجموع النزالات", 69, [W], snapshot=True)],
  [("First undisputed super middleweight champion", "أول بطل بلا منازع للوزن فوق المتوسط")])

W = wiki("Oleksandr Usyk")
legend("usyk", "Oleksandr Usyk", "boxing", "أولكسندر أوسيك", "Ukraine", "أوكرانيا", "1987-01-17", None, "active",
  "Undefeated: undisputed at cruiserweight (2018) and twice undisputed heavyweight champion (2024, 2025); 2012 Olympic champion.",
  "لم يُهزم: بطل بلا منازع في الوزن فوق المتوسط الثقيل (2018) ومرتين في الوزن الثقيل (2024 و2025)؛ بطل أولمبي 2012.",
  [("2013–", "Professional boxing")],
  [T("Boxing", "الملاكمة", [("Undisputed heavyweight champion", "بطل الوزن الثقيل بلا منازع", 2, "2024, 2025"), ("Undisputed cruiserweight champion", "بطل الوزن الطراد بلا منازع", 1, "2018"), ("Olympic gold", "ذهبية أولمبية", 1, "2012")])],
  [st("wins", "Wins", "الانتصارات", 25, [W], snapshot=True), st("losses", "Losses", "الهزائم", 0, [W], snapshot=True),
   st("ko", "Wins by KO", "بالضربة القاضية", 16, [W], snapshot=True), st("fights", "Total fights", "مجموع النزالات", 25, [W], snapshot=True)],
  [("Second man to be undisputed heavyweight champion twice (after Ali)", "ثاني ملاكم يصبح بطل الوزن الثقيل بلا منازع مرتين (بعد علي)")])

W = wiki("Ayrton Senna")
legend("senna", "Ayrton Senna", "racing", "آيرتون سينا", "Brazil", "البرازيل", "1960-03-21", "1994-05-01", "retired",
  "Three-time world champion with McLaren (1988, 1990, 1991), 65 poles and a record six Monaco wins.",
  "بطل العالم ثلاث مرات مع مكلارين (1988 و1990 و1991)، 65 مركز أول في الانطلاق ورقم قياسي بستة انتصارات في موناكو.",
  [("1984", "Toleman"), ("1985–1987", "Lotus"), ("1988–1993", "McLaren"), ("1994", "Williams")],
  [T("Formula 1", "الفورمولا 1", [("World Drivers' Championship", "بطولة العالم للسائقين", 3, "1988, 1990, 1991")])],
  [st("titles", "World titles", "ألقاب العالم", 3, [W]), st("wins", "Race wins", "الانتصارات", 41, [W]),
   st("poles", "Pole positions", "أول خط الانطلاق", 65, [W]), st("podiums", "Podiums", "المنصات", 80, [W]),
   st("starts", "Starts", "السباقات", 161, [W]), st("fastestLaps", "Fastest laps", "أسرع لفة", 19, [W])],
  [("Record six Monaco Grand Prix wins", "رقم قياسي: ستة انتصارات في موناكو")])

W = wiki("Alain Prost")
legend("prost", "Alain Prost", "racing", "آلان بروست", "France", "فرنسا", "1955-02-24", None, "retired",
  "'The Professor' — four world titles (1985, 1986, 1989, 1993) and, at his retirement, the record for wins (51).",
  "«البروفيسور» — أربعة ألقاب عالمية (1985 و1986 و1989 و1993) وصاحب الرقم القياسي للانتصارات (51) عند اعتزاله.",
  [("1980", "McLaren"), ("1981–1983", "Renault"), ("1984–1989", "McLaren"), ("1990–1991", "Ferrari"), ("1993", "Williams")],
  [T("Formula 1", "الفورمولا 1", [("World Drivers' Championship", "بطولة العالم للسائقين", 4, "1985, 1986, 1989, 1993")])],
  [st("titles", "World titles", "ألقاب العالم", 4, [W]), st("wins", "Race wins", "الانتصارات", 51, [W]),
   st("poles", "Pole positions", "أول خط الانطلاق", 33, [W]), st("podiums", "Podiums", "المنصات", 106, [W]),
   st("starts", "Starts", "السباقات", 199, [W]), st("fastestLaps", "Fastest laps", "أسرع لفة", 41, [W])],
  [("Record 51 wins at retirement (1993)", "رقم قياسي بـ51 فوزاً عند اعتزاله (1993)")])

W = wiki("Usain Bolt")
legend("bolt", "Usain Bolt", "athletics", "يوسين بولت", "Jamaica", "جامايكا", "1986-08-21", None, "retired",
  "World record holder at 100 m (9.58) and 200 m (19.19); the only sprinter to win both Olympic titles at three Games.",
  "صاحب الرقم القياسي العالمي في 100 م (9.58) و200 م (19.19)؛ العداء الوحيد الفائز باللقبين الأولمبيين في ثلاث دورات.",
  [("2002–2017", "Racers Track Club / Jamaica")],
  [T("Major golds", "الذهبيات الكبرى", [("Olympic gold", "ذهبية أولمبية", 8, "2008, 2012, 2016"), ("World Championships gold", "ذهبية بطولة العالم", 11, "")])],
  [st("olyGold", "Olympic golds", "ذهبيات أولمبية", 8, [W]), st("worldGold", "World Championship golds", "ذهبيات بطولة العالم", 11, [W]),
   st("majorGold", "Major golds (all listed events)", "مجموع الذهبيات الكبرى", 23, [W], note="Total golds at all major championships listed in the medal table."),
   st("pb100", "100 m best (s)", "أفضل 100 م (ث)", 9.58, [W], as_of="2009-08-16"), st("pb200", "200 m best (s)", "أفضل 200 م (ث)", 19.19, [W], as_of="2009-08-20")],
  [("100 m world record 9.58 (2009)", "الرقم العالمي لسباق 100 م: 9.58 (2009)"), ("200 m world record 19.19 (2009)", "الرقم العالمي لسباق 200 م: 19.19 (2009)")],
  milestones=[("2009-08-16", "Runs 9.58 for the 100 m world record in Berlin", "يسجل 9.58 رقماً عالمياً في 100 م ببرلين"), ("2009-08-20", "Runs 19.19 for the 200 m world record", "يسجل 19.19 رقماً عالمياً في 200 م")])

W = wiki("Carl Lewis")
legend("lewis", "Carl Lewis", "athletics", "كارل لويس", "United States", "الولايات المتحدة", "1961-07-01", None, "retired",
  "Nine Olympic golds across sprints and long jump, voted IAAF World Athlete of the Century.",
  "تسع ذهبيات أولمبية في السرعة والوثب الطويل، واختير رياضي القرن من الاتحاد الدولي لألعاب القوى.",
  [("1979–1997", "Santa Monica Track Club / USA")],
  [T("Major golds", "الذهبيات الكبرى", [("Olympic gold", "ذهبية أولمبية", 9, "1984–1996"), ("World Championships gold", "ذهبية بطولة العالم", 8, "")])],
  [st("olyGold", "Olympic golds", "ذهبيات أولمبية", 9, [W]), st("worldGold", "World Championship golds", "ذهبيات بطولة العالم", 8, [W]),
   st("majorGold", "Major golds (all listed events)", "مجموع الذهبيات الكبرى", 22, [W], note="Total golds at all major championships listed in the medal table."),
   st("pb100", "100 m best (s)", "أفضل 100 م (ث)", 9.86, [W], as_of="1991-08-25"), st("pb200", "200 m best (s)", "أفضل 200 م (ث)", 19.75, [W], as_of="1983-06-19")],
  [("Won the Olympic long jump four times in a row (1984–1996)", "فاز بالوثب الطويل الأولمبي أربع مرات متتالية (1984–1996)")])

W = wiki("Michael Phelps")
legend("phelps", "Michael Phelps", "swimming", "مايكل فيلبس", "United States", "الولايات المتحدة", "1985-06-30", None, "retired",
  "The most decorated Olympian ever: 28 medals, 23 of them gold, including eight golds at Beijing 2008.",
  "أكثر رياضي أولمبي تتويجاً: 28 ميدالية منها 23 ذهبية، بينها ثماني ذهبيات في بكين 2008.",
  [("2000–2016", "North Baltimore Aquatic Club / USA")],
  [T("Olympics", "الأولمبياد", [("Olympic gold", "ذهبية أولمبية", 23, "2004–2016"), ("Olympic medals", "ميداليات أولمبية", 28, "")]),
   T("World Championships", "بطولة العالم", [("Long-course world golds", "ذهبيات بطولة العالم", 26, "")])],
  [st("olyGold", "Olympic golds", "ذهبيات أولمبية", 23, [W]), st("olyMedals", "Olympic medals", "ميداليات أولمبية", 28, [W]),
   st("worldGold", "World Championship golds (LC)", "ذهبيات بطولة العالم", 26, [W]), st("majorGold", "Major golds", "مجموع الذهبيات الكبرى", 66, [W], note="Total golds at major championships incl. short course and Pan Pacific.")],
  [("Eight golds at one Games (2008)", "ثماني ذهبيات في دورة واحدة (2008)")])

W = wiki("Simone Biles")
legend("biles", "Simone Biles", "gymnastics", "سيمون بايلز", "United States", "الولايات المتحدة", "1997-03-14", None, "active",
  "The most decorated gymnast in history: 11 Olympic and 30 World Championship medals.",
  "أكثر لاعبة جمباز تتويجاً في التاريخ: 11 ميدالية أولمبية و30 ميدالية في بطولة العالم.",
  [("2011–", "World Champions Centre / USA")],
  [T("Olympics", "الأولمبياد", [("Olympic gold", "ذهبية أولمبية", 7, "2016, 2024"), ("Olympic medals", "ميداليات أولمبية", 11, "")]),
   T("World Championships", "بطولة العالم", [("World golds", "ذهبيات بطولة العالم", 23, ""), ("World medals", "ميداليات بطولة العالم", 30, "")])],
  [st("olyGold", "Olympic golds", "ذهبيات أولمبية", 7, [W]), st("olyMedals", "Olympic medals", "ميداليات أولمبية", 11, [W]),
   st("worldGold", "World Championship golds", "ذهبيات بطولة العالم", 23, [W]), st("worldMedals", "World Championship medals", "ميداليات بطولة العالم", 30, [W])],
  [("Most World Championship medals (30)", "أكثر ميداليات في بطولة العالم (30)")])

W = wiki("Sachin Tendulkar")
legend("tendulkar", "Sachin Tendulkar", "cricket", "ساشين تيندولكار", "India", "الهند", "1973-04-24", None, "retired",
  "International cricket's all-time top run-scorer (34,357) and the only batter with 100 international centuries.",
  "الهداف التاريخي للكريكيت الدولي (34357 نقطة) واللاعب الوحيد بمئة قرن دولي.",
  [("1989–2013", "India"), ("1988–2013", "Mumbai"), ("2008–2013", "Mumbai Indians")],
  [T("International", "دولية", [("International centuries", "القرون الدولية", 100, "51 Test + 49 ODI")])],
  [st("intlRuns", "International runs", "النقاط الدولية", 34357, [W]), st("testRuns", "Test runs", "نقاط الاختبار", 15921, [W]),
   st("odiRuns", "ODI runs", "نقاط ODI", 18426, [W]), st("tons", "International centuries", "القرون الدولية", 100, [W]),
   st("intlMatches", "International matches", "المباريات الدولية", 664, [W])],
  [("Only batter with 100 international centuries", "الوحيد بمئة قرن دولي")],
  milestones=[("1989-11-15", "Test debut v Pakistan", "أول مباراة اختبار ضد باكستان"), ("2013-11-14", "Last Test v West Indies", "آخر مباراة اختبار ضد جزر الهند الغربية")])

# ---------------------------------------------------------------- MATCHUPS (12)
def row(en, ar, key, higher=True, bkey=None):
    return {"labelEn": en, "labelAr": ar, "aKey": key, "bKey": bkey or key, "higherWins": higher}

MATCHUPS_EXTRA = [
  {"id": "jordan-kobe", "a": "jordan", "b": "kobe", "titleEn": "Jordan vs Kobe", "titleAr": "جوردن ضد كوبي",
   "rows": [row("NBA titles", "ألقاب الدوري", "titles"), row("Points per game", "معدل النقاط", "ppg"), row("Career points", "النقاط", "points"), row("Rebounds", "المتابعات", "rebounds"), row("Assists", "التمريرات الحاسمة", "assists")]},
  {"id": "mayweather-pacquiao", "a": "mayweather", "b": "pacquiao", "snapshot": True, "titleEn": "Mayweather vs Pacquiao", "titleAr": "مايويذر ضد باكياو",
   "rows": [row("Their 2015 fight", "نزالهما 2015", "h2hMayweather"), row("Wins", "الانتصارات", "wins"), row("Losses", "الهزائم", "losses", higher=False), row("KO wins", "بالضربة القاضية", "ko")]},
  {"id": "senna-prost", "a": "senna", "b": "prost", "titleEn": "Senna vs Prost", "titleAr": "سينا ضد بروست",
   "rows": [row("World titles", "ألقاب العالم", "titles"), row("Wins", "الانتصارات", "wins"), row("Poles", "أول خط الانطلاق", "poles"), row("Podiums", "المنصات", "podiums")]},
  {"id": "bolt-lewis", "a": "bolt", "b": "lewis", "titleEn": "Bolt vs Lewis", "titleAr": "بولت ضد لويس",
   "rows": [row("Olympic golds", "ذهبيات أولمبية", "olyGold"), row("World Championship golds", "ذهبيات بطولة العالم", "worldGold"), row("100 m best", "أفضل 100 م", "pb100", higher=False), row("200 m best", "أفضل 200 م", "pb200", higher=False)]},
  {"id": "zidane-cruyff", "a": "zidane", "b": "cruyff", "titleEn": "Zidane vs Cruyff", "titleAr": "زيدان ضد كرويف",
   "rows": [row("Ballons d'Or", "الكرات الذهبية", "ballonDor"), row("World Cups", "كؤوس العالم", "worldCups"), row("International goals", "الأهداف الدولية", "intlGoals"), row("International caps", "المباريات الدولية", "intlCaps")]},
  {"id": "brady-mahomes", "a": "brady", "b": "mahomes", "live": True, "titleEn": "Brady vs Mahomes", "titleAr": "برادي ضد ماهومز",
   "rows": [row("Super Bowl wins", "السوبر بول", "superBowls"), row("Passing yards", "ياردات التمرير", "passYards"), row("Passing TDs", "تمريرات الهبوط", "passTD"), row("Interceptions", "الاعتراضات", "int", higher=False), row("Passer rating", "تقييم التمرير", "rating")]},
]

MATCHUPS = [
  {"id": "messi-ronaldo", "a": "messi", "b": "ronaldo", "pinned": True, "live": True, "titleEn": "Messi vs Ronaldo", "titleAr": "ميسي ضد رونالدو",
   "rows": [row("Senior goals", "الأهداف", "goals"), row("Appearances", "المباريات", "apps"), row("International goals", "الأهداف الدولية", "intlGoals"),
            row("Ballons d'Or", "الكرات الذهبية", "ballonDor"), row("Team trophies", "الألقاب", "trophies"), row("World Cups", "كؤوس العالم", "worldCups")]},
  {"id": "pele-maradona", "a": "pele", "b": "maradona", "titleEn": "Pelé vs Maradona", "titleAr": "بيليه ضد مارادونا",
   "rows": [row("International goals", "الأهداف الدولية", "intlGoals"), row("International caps", "المباريات الدولية", "intlCaps"), row("World Cups", "كؤوس العالم", "worldCups"), row("League goals", "أهداف الدوري", "leagueGoals", bkey="goals")]},
  {"id": "jordan-lebron", "a": "jordan", "b": "lebron", "titleEn": "Jordan vs LeBron", "titleAr": "جوردن ضد ليبرون",
   "rows": [row("NBA titles", "ألقاب الدوري", "titles"), row("Points per game", "معدل النقاط", "ppg"), row("Career points", "النقاط", "points"), row("Rebounds", "المتابعات", "rebounds"), row("Assists", "التمريرات الحاسمة", "assists")]},
  {"id": "lebron-kareem", "a": "lebron", "b": "kareem", "titleEn": "LeBron vs Kareem", "titleAr": "ليبرون ضد كريم",
   "rows": [row("Career points", "النقاط", "points"), row("NBA titles", "ألقاب الدوري", "titles"), row("Assists", "التمريرات الحاسمة", "assists"), row("Games", "المباريات", "games")]},
  {"id": "brady-manning", "a": "brady", "b": "manning", "titleEn": "Brady vs Manning", "titleAr": "برادي ضد مانينغ",
   "rows": [row("Super Bowl wins", "السوبر بول", "superBowls"), row("Passing yards", "ياردات التمرير", "passYards"), row("Passing TDs", "تمريرات الهبوط", "passTD"), row("Interceptions", "الاعتراضات", "int", higher=False), row("Passer rating", "تقييم التمرير", "rating")]},
  {"id": "gretzky-ovechkin", "a": "gretzky", "b": "ovechkin", "live": True, "titleEn": "Gretzky vs Ovechkin", "titleAr": "غريتسكي ضد أوفيتشكين",
   "rows": [row("Goals", "الأهداف", "goals"), row("Assists", "التمريرات الحاسمة", "assists"), row("Points", "النقاط", "points"), row("Stanley Cups", "كؤوس ستانلي", "cups")]},
  {"id": "ruth-ohtani", "a": "ruth", "b": "ohtani", "live": True, "titleEn": "Ruth vs Ohtani", "titleAr": "روث ضد أوتاني",
   "rows": [row("Home runs", "الضربات الكاملة", "hr"), row("Batting average", "معدل الضرب", "avg"), row("Pitching wins", "انتصارات الرمي", "wins"), row("ERA", "معدل الأشواط", "era", higher=False), row("World Series", "السلسلة العالمية", "ws")]},
  {"id": "jones-silva", "a": "jones", "b": "silva", "titleEn": "Jones vs Silva", "titleAr": "جونز ضد سيلفا",
   "rows": [row("Wins", "الانتصارات", "wins"), row("Losses", "الهزائم", "losses", higher=False), row("KO/TKO wins", "بالضربة القاضية", "ko"), row("Submission wins", "بالخضوع", "sub")]},
  {"id": "ali-tyson", "a": "ali", "b": "tyson", "snapshot": True, "titleEn": "Ali vs Tyson", "titleAr": "علي ضد تايسون",
   "rows": [row("Wins", "الانتصارات", "wins"), row("Losses", "الهزائم", "losses", higher=False), row("KO wins", "بالضربة القاضية", "ko")]},
  {"id": "hamilton-schumacher", "a": "hamilton", "b": "schumacher", "titleEn": "Hamilton vs Schumacher", "titleAr": "هاميلتون ضد شوماخر",
   "rows": [row("World titles", "ألقاب العالم", "titles"), row("Wins", "الانتصارات", "wins"), row("Poles", "أول خط الانطلاق", "poles"), row("Podiums", "المنصات", "podiums")]},
  {"id": "djokovic-federer", "a": "djokovic", "b": "federer", "titleEn": "Djokovic vs Federer", "titleAr": "ديوكوفيتش ضد فيدرر",
   "rows": [row("Grand Slams", "البطولات الكبرى", "slams"), row("ATP titles", "ألقاب ATP", "titles"), row("Match wins", "الانتصارات", "wins")]},
  {"id": "woods-nicklaus", "a": "woods", "b": "nicklaus", "titleEn": "Woods vs Nicklaus", "titleAr": "وودز ضد نيكلاوس",
   "rows": [row("Majors", "البطولات الكبرى", "majors"), row("PGA Tour wins", "انتصارات PGA", "pgaWins"), row("Professional wins", "الانتصارات الاحترافية", "proWins")]},
]

MATCHUPS += MATCHUPS_EXTRA

SPORTS = [  # 10 sports for the filter chips
  {"id": "soccer", "en": "Soccer", "ar": "كرة القدم"}, {"id": "basketball", "en": "NBA", "ar": "كرة السلة"},
  {"id": "football", "en": "NFL", "ar": "كرة القدم الأمريكية"}, {"id": "hockey", "en": "NHL", "ar": "الهوكي"},
  {"id": "baseball", "en": "MLB", "ar": "البيسبول"}, {"id": "mma", "en": "UFC", "ar": "الفنون القتالية"},
  {"id": "boxing", "en": "Boxing", "ar": "الملاكمة"}, {"id": "racing", "en": "F1", "ar": "الفورمولا 1"},
  {"id": "tennis", "en": "Tennis", "ar": "التنس"}, {"id": "golf", "en": "Golf", "ar": "الغولف"},
  {"id": "athletics", "en": "Athletics", "ar": "ألعاب القوى"}, {"id": "swimming", "en": "Swimming", "ar": "السباحة"},
  {"id": "gymnastics", "en": "Gymnastics", "ar": "الجمباز"}, {"id": "cricket", "en": "Cricket", "ar": "الكريكيت"},
]

ids = {l["id"] for l in L}
for m in MATCHUPS:
    assert m["a"] in ids and m["b"] in ids, m
    keys_a = {s["key"] for s in next(l for l in L if l["id"] == m["a"])["stats"]}
    keys_b = {s["key"] for s in next(l for l in L if l["id"] == m["b"])["stats"]}
    for r in m["rows"]:
        assert r["aKey"] in keys_a and r["bKey"] in keys_b, (m["id"], r)
assert len(L) == 45, len(L)
assert len(MATCHUPS) == 18
assert len({l["sport"] for l in L}) == 14
assert {l['sport'] for l in L} <= {s['id'] for s in SPORTS}

out = {"version": 1, "researchedOn": AS_OF, "sports": SPORTS, "legends": L, "matchups": MATCHUPS}
dst = os.path.join(HERE, "..", "App", "Resources", "legends.json")
json.dump(out, open(dst, "w"), ensure_ascii=False, indent=1)
print("wrote", dst, len(L), "legends", len(MATCHUPS), "matchups")
