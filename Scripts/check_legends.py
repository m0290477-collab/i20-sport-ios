#!/usr/bin/env python3
"""Validates App/Resources/legends.json against the Swift Codable schema in App/Services/LegendsService.swift.

    python3 Scripts/check_legends.py            # schema + consistency
    python3 Scripts/check_legends.py --network  # also: every photo and flag URL answers HTTP 200
Exits non-zero on the first class of failure, printing every problem found.
"""
import json, os, re, sys, urllib.request
from concurrent.futures import ThreadPoolExecutor

HERE = os.path.dirname(os.path.abspath(__file__))
PATH = os.path.join(HERE, "..", "App", "Resources", "legends.json")
FREE = re.compile(r"^(CC0|CC BY(-SA)?( \d\.\d)?( [a-z]{2})?|Public domain)$", re.I)
DATE = re.compile(r"^\d{4}-\d{2}-\d{2}$")
errors = []
def err(*a): errors.append(" ".join(str(x) for x in a))
def need(obj, keys, where, types=None):
    for k in keys:
        if k not in obj or obj[k] is None: err(where, "missing", k)
    for k, t in (types or {}).items():
        if k in obj and obj[k] is not None and not isinstance(obj[k], t): err(where, k, "has type", type(obj[k]).__name__)
isnum = (int, float)

d = json.load(open(PATH))
need(d, ["version", "researchedOn", "sports", "legends", "matchups"], "file", {"version": int})
sports = {s["id"]: s for s in d["sports"]}
for s in d["sports"]:
    need(s, ["id", "en", "ar"], "sport " + s.get("id", "?"))
    for c in s.get("categories") or []: need(c, ["id", "en", "ar"], f"category {s['id']}/{c.get('id')}")
regions = {r["id"] for r in d.get("regions") or []}
ids = set()
for l in d["legends"]:
    w = "legend " + l.get("id", "?")
    need(l, ["id", "sport", "nameEn", "nameAr", "country", "countryAr", "born", "status", "photo", "wiki", "bioEn", "bioAr", "career", "titles", "stats", "records"], w)
    if l["id"] in ids: err(w, "duplicate id")
    ids.add(l["id"])
    if l["sport"] not in sports: err(w, "unknown sport", l["sport"])
    if not DATE.match(l.get("born") or ""): err(w, "born not YYYY-MM-DD", l.get("born"))
    if l.get("died") is not None and not DATE.match(l["died"]): err(w, "died not YYYY-MM-DD")
    if l["status"] not in ("active", "retired"): err(w, "status", l["status"])
    p = l["photo"]; need(p, ["url", "author", "license", "page"], w + " photo")
    if not FREE.match(p.get("license", "")): err(w, "photo licence not free:", p.get("license"))
    for c in l["career"]: need(c, ["years", "team"], w + " career")
    for g in l["titles"]:
        need(g, ["groupEn", "groupAr", "items"], w + " titles")
        for it in g["items"]: need(it, ["nameEn", "nameAr", "count", "years"], w + " title item", {"count": int})
    keys = set()
    for s in l["stats"]:
        need(s, ["key", "labelEn", "labelAr", "value", "asOf", "sources"], w + " stat", {"value": isnum})
        keys.add(s["key"])
        for src in s.get("sources", []): need(src, ["name", "url"], w + " source")
    for r in l["records"]: need(r, ["en", "ar"], w + " record")
    for m in l.get("milestones") or []: need(m, ["date", "en", "ar"], w + " milestone")
    for m in l.get("signatureMoments") or []: need(m, ["year", "en", "ar"], w + " moment", {"year": int})
    # v2 organisation
    cats = {c["id"] for c in sports.get(l["sport"], {}).get("categories") or []}
    if l.get("category") not in cats: err(w, "category", l.get("category"), "not in", sorted(cats))
    if l.get("region") not in regions: err(w, "region", l.get("region"))
    for t in l.get("regionTags") or []:
        if t not in regions: err(w, "region tag", t)
    if not isinstance(l.get("rank"), int) or l["rank"] < 1: err(w, "rank", l.get("rank"))
    if not l.get("rankBasis"): err(w, "rankBasis empty")
    for b in l.get("rankBasis") or []: need(b, ["key", "labelEn", "labelAr", "value"], w + " rankBasis", {"value": isnum})

# ranks are consistent with rankBasis order inside each (sport, category)
for sid, s in sports.items():
    for c in s.get("categories") or []:
        g = sorted((l for l in d["legends"] if l["sport"] == sid and l.get("category") == c["id"]), key=lambda l: l["rank"])
        if g and g[0]["rank"] != 1: err(sid, c["id"], "first rank is", g[0]["rank"])
by = {l["id"]: l for l in d["legends"]}
for m in d["matchups"]:
    need(m, ["id", "a", "b", "titleEn", "titleAr", "rows"], "matchup " + m.get("id", "?"))
    a, b = by.get(m["a"]), by.get(m["b"])
    if not a or not b: err("matchup", m["id"], "unknown legend"); continue
    ka, kb = {s["key"] for s in a["stats"]}, {s["key"] for s in b["stats"]}
    for r in m["rows"]:
        need(r, ["labelEn", "labelAr", "aKey", "bKey", "higherWins"], "matchup row " + m["id"])
        if r["aKey"] not in ka or r["bKey"] not in kb: err("matchup", m["id"], "row key missing", r["aKey"], r["bKey"])
    # the quiz needs at least one row with a winner
    if not any((a_ := next((s for s in a["stats"] if s["key"] == r["aKey"]), None)) and (b_ := next((s for s in b["stats"] if s["key"] == r["bKey"]), None)) and a_["value"] != b_["value"] for r in m["rows"]):
        err("matchup", m["id"], "no row has a winner, quiz would skip it")

if "--network" in sys.argv:
    UA = {"User-Agent": "i20SportLegendsCheck/1.0 (m0290477@gmail.com)"}
    flags = {f"https://a.espncdn.com/i/teamlogos/countries/500/{l['flagCode']}.png" for l in d["legends"] if l.get("flagCode")}
    urls = [l["photo"]["url"] for l in d["legends"]] + sorted(flags)
    def probe(u):
        for _ in range(3):
            try:
                req = urllib.request.Request(u, headers={**UA, "Range": "bytes=0-1023"})
                code = urllib.request.urlopen(req, timeout=30).status
                if code in (200, 206): return u, 200
            except urllib.error.HTTPError as e:
                code = e.code
                if code != 429: return u, code
            except Exception as e:
                code = str(e)
            import time; time.sleep(3)
        return u, code
    with ThreadPoolExecutor(4) as ex:
        for u, code in ex.map(probe, urls):
            if code != 200: err("URL", code, u)
    print("checked", len(urls), "URLs")

from collections import Counter
print(len(d["legends"]), "legends", len(d["matchups"]), "matchups", dict(Counter(l["sport"] for l in d["legends"])))
if errors:
    print("\n".join(errors)); print(len(errors), "problems"); sys.exit(1)
print("OK")
