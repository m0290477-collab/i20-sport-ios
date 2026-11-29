#!/usr/bin/env python3
"""Expands App/Resources/legends.json from 45 to ~170 legends and organises them by sport and category.

Run after gen_legends.py (which writes the original 45):
    python3 Scripts/gen_legends.py && python3 Scripts/gen_legends_more.py && python3 Scripts/check_legends.py

Inputs (all researched on 2026-11-29 from Wikipedia/Wikimedia Commons; nothing is invented):
  legends_more_sources.json  per article: revision id, birth/death dates (Wikidata), free-licence photo (Commons),
                             football club path + league totals + national-team caps/goals (infobox)
  legends_more_football.py   curated football legends (category, region, honours, bio, records, moments)
  legends_more_other.py      curated legends for the other sports + categories/honours for the original 45

Ordering inside a category is objective: honours compared in the sport's basis order (see SPORTS[..]["categories"]
basis text), ties share a rank. The honours that justify the order are stored on each legend as `rankBasis`.
The script is idempotent: it strips previously added legends/matchups before re-adding them.
"""
import json, os, re, sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from legends_more_football import FOOTBALL, EXISTING_SOCCER  # noqa: E402
from legends_more_other import OTHER, EXISTING_OTHER  # noqa: E402

DST = os.path.join(HERE, "..", "App", "Resources", "legends.json")
SRC = json.load(open(os.path.join(HERE, "legends_more_sources.json")))
AS_OF = "2026-11-29"

def C(id, en, ar): return {"id": id, "en": en, "ar": ar}

REGIONS = [C("europe", "Europe", "أوروبا"), C("southAmerica", "South America", "أمريكا الجنوبية"), C("africa", "Africa", "أفريقيا"),
           C("arab", "Arab world", "العرب"), C("asia", "Asia", "آسيا"), C("northAmerica", "North America", "أمريكا الشمالية"),
           C("caribbean", "Caribbean", "الكاريبي"), C("oceania", "Oceania", "أوقيانوسيا")]

FOOT_BASIS = ("World Cups, then Ballons d'Or, continental club cups, continental national titles, league titles",
              "كؤوس العالم ثم الكرات الذهبية ثم الكؤوس القارية للأندية ثم الألقاب القارية للمنتخبات ثم ألقاب الدوري")

def cat(id, en, ar, basis): return {"id": id, "en": en, "ar": ar, "basisEn": basis[0], "basisAr": basis[1]}

B_NBA = ("NBA titles, then MVP awards, then Finals MVPs", "ألقاب الدوري ثم جوائز أفضل لاعب ثم جوائز أفضل لاعب في النهائيات")
B_NFL = ("Super Bowl / NFL titles, then MVP awards, then Super Bowl MVPs", "ألقاب السوبر بول/الدوري ثم جوائز أفضل لاعب ثم أفضل لاعب في السوبر بول")
B_NHL = ("Stanley Cups, then Hart Trophies, then Conn Smythe Trophies", "كؤوس ستانلي ثم جوائز هارت ثم جوائز كون سمايث")
B_MLB = ("World Series titles, then MVP awards", "ألقاب السلسلة العالمية ثم جوائز أفضل لاعب")
B_FIGHT = ("Weight divisions with world titles, then professional wins", "عدد الأوزان بألقاب عالمية ثم الانتصارات")
B_RACE = ("World titles, then race wins", "ألقاب العالم ثم الانتصارات")
B_TEN = ("Grand Slam singles titles, then weeks at No. 1", "الألقاب الكبرى ثم الأسابيع في صدارة التصنيف")
B_GOLF = ("Major titles, then tour wins", "البطولات الكبرى ثم انتصارات الجولة")
B_OLY = ("Olympic golds, then World Championship golds, then Olympic medals", "الذهبيات الأولمبية ثم ذهبيات بطولة العالم ثم الميداليات الأولمبية")
B_CRI = ("ICC global titles, then international centuries / wickets", "ألقاب ICC العالمية ثم القرون/الويكت الدولية")
B_CYC = ("Grand Tour wins, then road world titles", "الطوافات الكبرى ثم ألقاب العالم على الطريق")
B_RUG = ("Rugby World Cups, then World Rugby Player of the Year awards", "كؤوس العالم للرغبي ثم جوائز أفضل لاعب في العالم")

SPORTS = [
  {"id": "soccer", "en": "Soccer", "ar": "كرة القدم", "categories": [cat("gk", "Goalkeepers", "حراس المرمى", FOOT_BASIS), cat("def", "Defenders", "المدافعون", FOOT_BASIS), cat("mid", "Midfielders", "لاعبو الوسط", FOOT_BASIS), cat("fwd", "Forwards", "المهاجمون", FOOT_BASIS)]},
  {"id": "basketball", "en": "NBA", "ar": "كرة السلة", "categories": [cat("guard", "Guards", "لاعبو الخط الخلفي", B_NBA), cat("forward", "Forwards", "الأجنحة", B_NBA), cat("center", "Centers", "لاعبو الارتكاز", B_NBA)]},
  {"id": "football", "en": "NFL", "ar": "كرة القدم الأمريكية", "categories": [cat("qb", "Quarterbacks", "الظهير الرباعي", B_NFL), cat("rb", "Running backs", "الراكضون", B_NFL), cat("receiver", "Receivers", "المستقبلون", B_NFL), cat("defense", "Defense", "الدفاع", B_NFL)]},
  {"id": "hockey", "en": "NHL", "ar": "الهوكي", "categories": [cat("centre", "Centres", "لاعبو الوسط", B_NHL), cat("wing", "Wingers", "الأجنحة", B_NHL), cat("defence", "Defencemen", "المدافعون", B_NHL)]},
  {"id": "baseball", "en": "MLB", "ar": "البيسبول", "categories": [cat("hitter", "Position players", "الضاربون", B_MLB), cat("pitcher", "Pitchers", "الرماة", B_MLB), cat("twoway", "Two-way players", "الضاربون والرماة", B_MLB)]},
  {"id": "mma", "en": "UFC", "ar": "الفنون القتالية", "categories": [cat("lightheavy", "Light heavyweight", "الوزن الخفيف الثقيل", B_FIGHT), cat("middle", "Middleweight", "الوزن المتوسط", B_FIGHT), cat("welter", "Welterweight", "وزن الوسط", B_FIGHT), cat("light", "Lightweight", "الوزن الخفيف", B_FIGHT), cat("women", "Women", "السيدات", B_FIGHT)]},
  {"id": "boxing", "en": "Boxing", "ar": "الملاكمة", "categories": [cat("heavy", "Heavyweight", "الوزن الثقيل", B_FIGHT), cat("middle", "Middleweight & super middleweight", "الوزن المتوسط وفوق المتوسط", B_FIGHT), cat("welter", "Welterweight", "وزن الوسط", B_FIGHT)]},
  {"id": "racing", "en": "Motorsport", "ar": "رياضة المحركات", "categories": [cat("f1", "Formula One", "الفورمولا 1", B_RACE), cat("motogp", "MotoGP", "موتو جي بي", B_RACE)]},
  {"id": "tennis", "en": "Tennis", "ar": "التنس", "categories": [cat("men", "Men", "الرجال", B_TEN), cat("women", "Women", "السيدات", B_TEN)]},
  {"id": "golf", "en": "Golf", "ar": "الغولف", "categories": [cat("men", "Men", "الرجال", B_GOLF), cat("women", "Women", "السيدات", B_GOLF)]},
  {"id": "athletics", "en": "Athletics", "ar": "ألعاب القوى", "categories": [cat("sprint", "Sprints & jumps", "السرعة والوثب", B_OLY), cat("distance", "Middle & long distance", "المسافات المتوسطة والطويلة", B_OLY)]},
  {"id": "swimming", "en": "Swimming", "ar": "السباحة", "categories": [cat("men", "Men", "الرجال", B_OLY), cat("women", "Women", "السيدات", B_OLY)]},
  {"id": "gymnastics", "en": "Gymnastics", "ar": "الجمباز", "categories": [cat("women", "Women", "السيدات", B_OLY)]},
  {"id": "cricket", "en": "Cricket", "ar": "الكريكيت", "categories": [cat("bat", "Batters", "الضاربون", B_CRI), cat("bowl", "Bowlers", "الرماة", B_CRI)]},
  {"id": "cycling", "en": "Cycling", "ar": "الدراجات", "categories": [cat("road", "Road racing", "سباقات الطريق", B_CYC)]},
  {"id": "rugby", "en": "Rugby", "ar": "الرغبي", "categories": [cat("forwards", "Forwards", "المهاجمون", B_RUG), cat("backs", "Backs", "الخط الخلفي", B_RUG)]},
]

# Honours keys in ranking order per sport (missing = not applicable, sorts below any value).
BASIS_KEYS = {
  "soccer": ["worldCups", "ballonDor", "continentalClub", "continentalNational", "leagueTitles"],
  "basketball": ["titles", "mvp", "fmvp"], "football": ["superBowls", "mvp", "sbMvp"], "hockey": ["cups", "hart", "connSmythe"],
  "baseball": ["ws", "mvp", "cy"], "mma": ["divisions", "wins"], "boxing": ["divisions", "wins"], "racing": ["titles", "wins"],
  "tennis": ["slams", "weeksNo1"], "golf": ["majors", "pgaWins"], "athletics": ["olyGold", "worldGold", "olyMedals"],
  "swimming": ["olyGold", "worldGold", "olyMedals"], "gymnastics": ["olyGold", "worldGold", "olyMedals"],
  "cricket": ["iccTitles", "tons", "intlWickets"], "cycling": ["grandTours", "worldTitles"], "rugby": ["worldCups", "poty"],
}
FOOT_HON = [("worldCups", "World Cups", "كؤوس العالم"), ("ballonDor", "Ballons d'Or", "الكرات الذهبية"),
            ("continentalClub", "Continental club cups", "الكؤوس القارية للأندية"), ("continentalNational", "Continental titles with the national team", "الألقاب القارية مع المنتخب"),
            ("leagueTitles", "League titles", "ألقاب الدوري")]

STAT_LABELS = {
  "points": ("Career points", "النقاط"), "ppg": ("Points per game", "معدل النقاط"), "rebounds": ("Rebounds", "المتابعات"), "assists": ("Assists", "التمريرات الحاسمة"),
  "passYards": ("Passing yards", "ياردات التمرير"), "passTD": ("Passing TDs", "تمريرات الهبوط"), "int": ("Interceptions", "الاعتراضات"), "rating": ("Passer rating", "تقييم التمرير"),
  "superBowls": ("Super Bowl wins", "ألقاب السوبر بول"), "rushYards": ("Rushing yards", "ياردات الركض"), "rushTD": ("Rushing TDs", "أهداف الركض"), "receptions": ("Receptions", "الاستقبالات"),
  "sacks": ("Sacks", "الإسقاطات"), "tackles": ("Tackles", "الاعتراضات الجسدية"),
  "hr": ("Home runs", "الضربات الكاملة"), "hits": ("Hits", "الضربات"), "rbi": ("RBIs", "الأشواط المحتسبة"), "avg": ("Batting average", "معدل الضرب"),
  "wins_baseball": ("Pitching wins", "انتصارات الرمي"), "era": ("ERA", "معدل الأشواط المكتسبة"), "pitchK": ("Strikeouts (pitching)", "الإقصاءات"), "ws": ("World Series titles", "ألقاب السلسلة العالمية"),
  "goals": ("Goals", "الأهداف"), "games": ("Games", "المباريات"), "cups": ("Stanley Cups", "كؤوس ستانلي"),
  "slams": ("Grand Slam titles", "البطولات الكبرى"), "titles_tennis": ("Singles titles", "الألقاب الفردية"), "wins_tennis": ("Match wins", "انتصارات المباريات"), "losses_tennis": ("Match losses", "الهزائم"), "weeksNo1": ("Weeks at No. 1", "أسابيع في الصدارة"),
  "wins": ("Wins", "الانتصارات"), "losses": ("Losses", "الهزائم"), "ko": ("Wins by KO", "بالضربة القاضية"), "draws": ("Draws", "التعادلات"),
  "titles_racing": ("World titles", "ألقاب العالم"), "wins_racing": ("Race wins", "الانتصارات"), "poles": ("Pole positions", "أول خط الانطلاق"), "podiums": ("Podiums", "المنصات"), "starts": ("Starts", "السباقات"), "fastestLaps": ("Fastest laps", "أسرع لفة"),
  "majors": ("Major titles", "البطولات الكبرى"), "pgaWins": ("Tour wins", "انتصارات الجولة"), "proWins": ("Professional wins", "الانتصارات الاحترافية"),
  "olyGold": ("Olympic golds", "ذهبيات أولمبية"), "olyMedals": ("Olympic medals", "ميداليات أولمبية"), "worldGold": ("World Championship golds", "ذهبيات بطولة العالم"),
  "testRuns": ("Test runs", "نقاط الاختبار"), "odiRuns": ("ODI runs", "نقاط ODI"), "tons": ("International centuries", "القرون الدولية"), "testAvg": ("Test batting average", "معدل الضرب في الاختبار"),
  "testWkts": ("Test wickets", "ويكت الاختبار"), "odiWkts": ("ODI wickets", "ويكت ODI"), "intlWickets": ("International wickets", "الويكت الدولية"),
  "grandTours": ("Grand Tour wins", "الطوافات الكبرى"), "tdf": ("Tour de France wins", "ألقاب طواف فرنسا"), "worldTitles": ("Road world titles", "ألقاب العالم على الطريق"),
  "caps": ("Test caps", "المباريات الدولية"), "testPoints": ("Test points", "النقاط الدولية"), "worldCups": ("World Cups", "كؤوس العالم"),
  "titles": ("NBA titles", "ألقاب الدوري"),
}
SPORT_SPECIFIC = {("baseball", "wins"): "wins_baseball", ("tennis", "titles"): "titles_tennis", ("tennis", "wins"): "wins_tennis", ("tennis", "losses"): "losses_tennis",
                  ("racing", "titles"): "titles_racing", ("racing", "wins"): "wins_racing", ("mma", "wins"): "wins"}

def wiki_url(title): return f"https://en.wikipedia.org/w/index.php?oldid={SRC[title]['revid']}"

def stat(key, en, ar, value, url, note=None, as_of=AS_OF):
    d = {"key": key, "labelEn": en, "labelAr": ar, "value": value, "asOf": as_of, "sources": [{"name": "Wikipedia", "url": url}]}
    if note: d["note"] = note
    return d

def photo(title):
    p = SRC[title]["photo"] if title in SRC else SRC["_photoOverrides"][title]
    author = re.sub(r"(Unknown author)+", "Unknown author", re.sub(r"\s+", " ", p["author"] or "Unknown author")).strip() or "Unknown author"
    return {"url": p["url"], "author": author[:80], "license": p["license"], "licenseUrl": p.get("licenseUrl"), "page": p["page"]}

def tags(region, country):
    t = [region]
    if region == "arab":
        t.append("africa" if country in ("Egypt", "Algeria", "Morocco", "Tunisia", "Libya", "Sudan") else "asia")
    return t

def base(id, title, sport, nameEn, nameAr, country, countryAr, flag, status, bioEn, bioAr, career, titles, stats, records, cat_, region, nick, pos, moments, honours):
    s = SRC[title]
    d = {"id": id, "sport": sport, "nameEn": nameEn, "nameAr": nameAr, "country": country, "countryAr": countryAr,
         "born": s["born"], "died": s["died"], "status": status, "photo": photo(title), "wiki": wiki_url(title),
         "bioEn": bioEn, "bioAr": bioAr, "career": [{"years": y, "team": t} for y, t in career],
         "titles": titles, "stats": stats, "records": [{"en": e, "ar": a} for e, a in records], "milestones": [],
         "category": cat_, "region": region, "regionTags": tags(region, country),
         "rankBasis": [{"key": k, "labelEn": e, "labelAr": a, "value": v} for k, e, a, v in honours]}
    if flag: d["flagCode"] = flag
    if nick: d["nicknameEn"], d["nicknameAr"] = nick
    if pos: d["positionEn"], d["positionAr"] = pos
    if moments: d["signatureMoments"] = [{"year": y, "en": e, "ar": a} for y, e, a in moments]
    return d

ACTIVE = {"neuer", "lewandowski", "salah", "kohli", "kipchoge", "ledecky", "nunes"}
POS = {"gk": ("Goalkeeper", "حارس مرمى"), "def": ("Defender", "مدافع"), "mid": ("Midfielder", "لاعب وسط"), "fwd": ("Forward", "مهاجم")}

def T(groups): return [{"groupEn": g, "groupAr": ga, "items": [{"nameEn": a, "nameAr": b, "count": c, "years": y} for a, b, c, y in items]} for g, ga, items in groups]

def football(f):
    id, title, nameAr, country, countryAr, flag, cat_, region, nick, hon, bioEn, bioAr, records, moments = f
    s, url = SRC[title], wiki_url(title)
    nat = s["national"]
    career = list(s["clubs"]) + [(n["years"], n["team"]) for n in nat]
    wc, bd, cc, cn, lg = hon
    stats = []
    if s.get("league") and cat_ != "gk":
        stats.append(stat("leagueGoals", "League goals", "أهداف الدوري", s["league"]["goals"], url, note=f"League only ({s['league']['apps']} apps), from the infobox club totals."))
    if s.get("league"):
        stats.append(stat("leagueApps", "League appearances", "مباريات الدوري", s["league"]["apps"], url))
    if nat:
        caps = sum(n["caps"] or 0 for n in nat); goals = sum(n["goals"] or 0 for n in nat)
        note = " + ".join(f"{n['team']} {n['goals']} in {n['caps']}" for n in nat) if len(nat) > 1 else None
        if cat_ != "gk": stats.append(stat("intlGoals", "International goals", "الأهداف الدولية", goals, url, note=note))
        stats.append(stat("intlCaps", "International caps", "المباريات الدولية", caps, url, note=note))
    stats.append(stat("worldCups", "World Cups won", "كؤوس العالم", wc, url))
    stats.append(stat("ballonDor", "Ballons d'Or", "الكرات الذهبية", bd, url))
    if id == "klose": stats.append(stat("wcGoals", "World Cup goals", "أهداف كأس العالم", 16, url))
    groups = []
    intl = [x for x in [("FIFA World Cup", "كأس العالم", wc, ""), ("Continental titles (national team)", "ألقاب قارية مع المنتخب", cn, "")] if x[2]]
    club = [x for x in [("Continental club cups", "الكؤوس القارية للأندية", cc, ""), ("League titles", "ألقاب الدوري", lg, "")] if x[2]]
    ind = [x for x in [("Ballon d'Or", "الكرة الذهبية", bd, "")] if x[2]]
    for g, ga, items in [("International", "دولية", intl), ("Club", "الأندية", club), ("Individual", "فردية", ind)]:
        if items: groups.append((g, ga, items))
    honours = [(k, e, a, v) for (k, e, a), v in zip(FOOT_HON, hon)]
    return base(id, title, "soccer", re.sub(r" \(.*\)$", "", title), nameAr, country, countryAr, flag, "active" if id in ACTIVE else "retired",
                bioEn, bioAr, career, T(groups), stats, records, cat_, region, nick, POS[cat_], moments, honours)

def other(o):
    url = wiki_url(o["title"])
    stats = []
    for st in o["stats"]:
        key, value = st[0], st[1]
        note = st[2] if len(st) > 2 else None
        lk = SPORT_SPECIFIC.get((o["sport"], key), key)
        if o["sport"] == "hockey" and key == "assists": lk = "assists"
        en, ar = STAT_LABELS.get(lk, STAT_LABELS.get(key))
        if o["sport"] == "football" and key == "tackles": en, ar = "Tackles", "التدخلات"
        if o["sport"] == "rugby" and key == "worldCups": en, ar = "Rugby World Cups", "كؤوس العالم للرغبي"
        if o["sport"] == "golf" and o["cat"] == "women" and key == "pgaWins": en, ar = "LPGA Tour wins", "انتصارات جولة LPGA"
        if o["sport"] == "football" and key == "superBowls" and o["id"] == "jimbrown": en, ar = "NFL titles", "ألقاب الدوري"
        stats.append(stat(key, en, ar, value, url, note=note))
    return base(o["id"], o["title"], o["sport"], re.sub(r" \(.*\)$", "", o["title"]), o["nameAr"], o["country"], o["countryAr"], o.get("flag"),
                "active" if o["id"] in ACTIVE else "retired", o["bioEn"], o["bioAr"], o["career"], T(o["titles"]), stats,
                o["records"], o["cat"], o["region"], o.get("nick"), o.get("pos"), o["moments"], o["honours"])

NEW = [football(f) for f in FOOTBALL] + [other(o) for o in OTHER]
NEW_IDS = {l["id"] for l in NEW}

data = json.load(open(DST))
legends = [l for l in data["legends"] if l["id"] not in NEW_IDS]
assert len(legends) == 45, len(legends)
for l in legends:
    if l["sport"] == "soccer":
        c, r, hon = EXISTING_SOCCER[l["id"]]
        honours = [(k, e, a, v) for (k, e, a), v in zip(FOOT_HON, hon)]
    else:
        c, r, honours = EXISTING_OTHER[l["id"]]
    l["category"], l["region"], l["regionTags"] = c, r, tags(r, l["country"])
    l["rankBasis"] = [{"key": k, "labelEn": e, "labelAr": a, "value": v} for k, e, a, v in honours]
    if l["id"] in SRC["_photoOverrides"]:  # original photo was OGL/GFDL; replaced with a CC BY / CC BY-SA one
        l["photo"] = photo(l["id"])
legends += NEW

# ---- objective rank inside (sport, category); ties share a rank
for sp in SPORTS:
    keys = BASIS_KEYS[sp["id"]]
    for c in sp["categories"]:
        group = [l for l in legends if l["sport"] == sp["id"] and l["category"] == c["id"]]
        def score(l):
            v = {b["key"]: b["value"] for b in l["rankBasis"]}
            return tuple(v.get(k, -1) for k in keys)
        group.sort(key=score, reverse=True)
        prev, rank = None, 0
        for i, l in enumerate(group):
            if score(l) != prev: rank, prev = i + 1, score(l)
            l["rank"] = rank

sport_order = {s["id"]: i for i, s in enumerate(SPORTS)}
cat_order = {(s["id"], c["id"]): i for s in SPORTS for i, c in enumerate(s["categories"])}
legends.sort(key=lambda l: (sport_order[l["sport"]], cat_order[(l["sport"], l["category"])], l["rank"], l["nameEn"]))

# ---- new head-to-heads (quiz questions come from matchups)
def row(en, ar, key, higher=True, bkey=None): return {"labelEn": en, "labelAr": ar, "aKey": key, "bKey": bkey or key, "higherWins": higher}
FOOT_ROWS = [row("World Cups", "كؤوس العالم", "worldCups"), row("Ballons d'Or", "الكرات الذهبية", "ballonDor"), row("International goals", "الأهداف الدولية", "intlGoals"), row("International caps", "المباريات الدولية", "intlCaps")]
NEW_MATCHUPS = [
  {"id": "magic-bird", "a": "magic", "b": "bird", "titleEn": "Magic vs Bird", "titleAr": "ماجيك ضد بيرد",
   "rows": [row("NBA titles", "ألقاب الدوري", "titles"), row("Career points", "النقاط", "points"), row("Points per game", "معدل النقاط", "ppg"), row("Rebounds", "المتابعات", "rebounds"), row("Assists", "التمريرات الحاسمة", "assists")]},
  {"id": "russell-wilt", "a": "russell", "b": "wilt", "titleEn": "Russell vs Chamberlain", "titleAr": "راسل ضد تشامبرلين",
   "rows": [row("NBA titles", "ألقاب الدوري", "titles"), row("Career points", "النقاط", "points"), row("Rebounds", "المتابعات", "rebounds"), row("Assists", "التمريرات الحاسمة", "assists")]},
  {"id": "gretzky-lemieux", "a": "gretzky", "b": "lemieux", "titleEn": "Gretzky vs Lemieux", "titleAr": "غريتسكي ضد لوميو",
   "rows": [row("Goals", "الأهداف", "goals"), row("Assists", "التمريرات الحاسمة", "assists"), row("Points", "النقاط", "points"), row("Stanley Cups", "كؤوس ستانلي", "cups")]},
  {"id": "aaron-ruth", "a": "aaron", "b": "ruth", "titleEn": "Aaron vs Ruth", "titleAr": "آرون ضد روث",
   "rows": [row("Home runs", "الضربات الكاملة", "hr"), row("Hits", "الضربات", "hits"), row("RBIs", "الأشواط المحتسبة", "rbi"), row("Batting average", "معدل الضرب", "avg"), row("World Series", "السلسلة العالمية", "ws")]},
  {"id": "nicklaus-palmer", "a": "nicklaus", "b": "palmer", "titleEn": "Nicklaus vs Palmer", "titleAr": "نيكلاوس ضد بالمر",
   "rows": [row("Majors", "البطولات الكبرى", "majors"), row("PGA Tour wins", "انتصارات PGA", "pgaWins"), row("Professional wins", "الانتصارات الاحترافية", "proWins")]},
  {"id": "graf-serena", "a": "graf", "b": "serena", "titleEn": "Graf vs Serena", "titleAr": "غراف ضد سيرينا",
   "rows": [row("Grand Slams", "البطولات الكبرى", "slams"), row("Singles titles", "الألقاب الفردية", "titles"), row("Match wins", "الانتصارات", "wins"), row("Weeks at No. 1", "أسابيع في الصدارة", "weeksNo1")]},
  {"id": "warne-murali", "a": "warne", "b": "murali", "titleEn": "Warne vs Muralitharan", "titleAr": "وارن ضد موراليثاران",
   "rows": [row("Test wickets", "ويكت الاختبار", "testWkts"), row("ODI wickets", "ويكت ODI", "odiWkts"), row("International wickets", "الويكت الدولية", "intlWickets")]},
  {"id": "merckx-hinault", "a": "merckx", "b": "hinault", "titleEn": "Merckx vs Hinault", "titleAr": "ميركس ضد إينو",
   "rows": [row("Grand Tours", "الطوافات الكبرى", "grandTours"), row("Tours de France", "طواف فرنسا", "tdf"), row("Road world titles", "ألقاب العالم على الطريق", "worldTitles")]},
  {"id": "fangio-schumacher", "a": "fangio", "b": "schumacher", "titleEn": "Fangio vs Schumacher", "titleAr": "فانجيو ضد شوماخر",
   "rows": [row("World titles", "ألقاب العالم", "titles"), row("Wins", "الانتصارات", "wins"), row("Poles", "أول خط الانطلاق", "poles"), row("Podiums", "المنصات", "podiums")]},
  {"id": "beckenbauer-maldini", "a": "beckenbauer", "b": "maldini", "titleEn": "Beckenbauer vs Maldini", "titleAr": "بكنباور ضد مالديني", "rows": FOOT_ROWS},
  {"id": "buffon-yashin", "a": "buffon", "b": "yashin", "titleEn": "Buffon vs Yashin", "titleAr": "بوفون ضد ياشين",
   "rows": [row("World Cups", "كؤوس العالم", "worldCups"), row("Ballons d'Or", "الكرات الذهبية", "ballonDor"), row("International caps", "المباريات الدولية", "intlCaps")]},
  {"id": "xavi-iniesta", "a": "xavi", "b": "iniesta", "titleEn": "Xavi vs Iniesta", "titleAr": "تشافي ضد إنييستا", "rows": FOOT_ROWS},
  {"id": "klose-r9", "a": "klose", "b": "r9", "titleEn": "Klose vs Ronaldo", "titleAr": "كلوزه ضد رونالدو",
   "rows": [row("World Cup goals", "أهداف كأس العالم", "wcGoals"), row("World Cups", "كؤوس العالم", "worldCups"), row("International goals", "الأهداف الدولية", "intlGoals"), row("International caps", "المباريات الدولية", "intlCaps")]},
  {"id": "radhi-hsaeed", "a": "radhi", "b": "hsaeed", "titleEn": "Ahmed Radhi vs Hussein Saeed", "titleAr": "أحمد راضي ضد حسين سعيد",
   "rows": [row("International goals", "الأهداف الدولية", "intlGoals"), row("International caps", "المباريات الدولية", "intlCaps")]},
  {"id": "aboutrika-salah", "a": "aboutrika", "b": "salah", "titleEn": "Aboutrika vs Salah", "titleAr": "أبو تريكة ضد صلاح",
   "rows": [row("International goals", "الأهداف الدولية", "intlGoals"), row("International caps", "المباريات الدولية", "intlCaps"), row("League goals", "أهداف الدوري", "leagueGoals")]},
  {"id": "majed-aljaber", "a": "majed", "b": "aljaber", "titleEn": "Majed Abdullah vs Sami Al-Jaber", "titleAr": "ماجد عبد الله ضد سامي الجابر",
   "rows": [row("International goals", "الأهداف الدولية", "intlGoals"), row("International caps", "المباريات الدولية", "intlCaps"), row("League goals", "أهداف الدوري", "leagueGoals")]},
  {"id": "madjer-belloumi", "a": "madjer", "b": "belloumi", "titleEn": "Madjer vs Belloumi", "titleAr": "ماجر ضد بلومي",
   "rows": [row("International goals", "الأهداف الدولية", "intlGoals"), row("International caps", "المباريات الدولية", "intlCaps"), row("League goals", "أهداف الدوري", "leagueGoals")]},
  {"id": "hossamhassan-younis", "a": "hossamhassan", "b": "younis", "titleEn": "Hossam Hassan vs Younis Mahmoud", "titleAr": "حسام حسن ضد يونس محمود",
   "rows": [row("International goals", "الأهداف الدولية", "intlGoals"), row("International caps", "المباريات الدولية", "intlCaps")]},
]
NEW_MID = {m["id"] for m in NEW_MATCHUPS}
matchups = [m for m in data["matchups"] if m["id"] not in NEW_MID] + NEW_MATCHUPS

by_id = {l["id"]: l for l in legends}
assert len(by_id) == len(legends), "duplicate ids"
for m in matchups:
    a, b = by_id[m["a"]], by_id[m["b"]]
    ka, kb = {s["key"] for s in a["stats"]}, {s["key"] for s in b["stats"]}
    for r in m["rows"]:
        assert r["aKey"] in ka and r["bKey"] in kb, (m["id"], r)

data.update({"version": 2, "researchedOn": AS_OF, "sports": SPORTS, "regions": REGIONS, "legends": legends, "matchups": matchups})
json.dump(data, open(DST, "w"), ensure_ascii=False, indent=1)
from collections import Counter
print("wrote", DST, len(legends), "legends", len(matchups), "matchups", dict(Counter(l["sport"] for l in legends)))

# ---- photo credits record (the app shows the same author + licence on its Photo credits screen)
lines = ["# Legend photo credits", "", f"Generated by Scripts/gen_legends_more.py on {AS_OF}. Every photo is from Wikimedia Commons under a free licence",
         "(CC0, CC BY, CC BY-SA or public domain). Shown in-app on Settings → Photo credits.", "",
         "| Legend | Author | Licence | Source |", "|---|---|---|---|"]
for l in legends:
    p = l["photo"]
    lic = f"[{p['license']}]({p['licenseUrl']})" if p.get("licenseUrl") else p["license"]
    lines.append(f"| {l['nameEn']} | {p['author'].replace('|', '/')} | {lic} | [Commons]({p['page']}) |")
open(os.path.join(HERE, "LEGENDS_PHOTO_CREDITS.md"), "w").write("\n".join(lines) + "\n")
